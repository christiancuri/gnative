import AppKit
import WebKit

/// Where the editor page lives in the package bundle.
enum ComposerPage {
    static func resource(_ name: String, _ ext: String) -> String? {
        guard let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "web"),
              let data = try? Data(contentsOf: url) else { return nil }
        return String(bytes: data, encoding: .utf8)
    }

    /// `composer.html` with `composer.css` inlined (the page's CSP allows inline style only).
    static func html(placeholder: String) -> String? {
        guard let page = resource("composer", "html"), let css = resource("composer", "css") else { return nil }
        let safe = placeholder.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
        return page
            .replacingOccurrences(of: "/*GN_CSS*/", with: css)
            .replacingOccurrences(of: "id=\"editor\"", with: "id=\"editor\" data-placeholder=\"\(safe)\"")
    }
}

/// Owns the editor web view: the page with JavaScript off, `serializer.js` and `editor.js` in an isolated content
/// world, the `gnComposer` message handler and the calls into `window.gnComposer`. Page content is untrusted (a quoted
/// message can be hostile): navigations leave the page only through the same policy as the reader.
@MainActor
public final class ComposerEditorController: NSObject {
    public let webView: WKWebView
    public private(set) var isReady = false
    public private(set) var format = EditorFormatState()

    public var onReady: @MainActor () -> Void = {}
    public var onChange: @MainActor () -> Void = {}
    public var onEmpty: @MainActor (Bool) -> Void = { _ in }
    public var onFormat: @MainActor (EditorFormatState) -> Void = { _ in }
    public var onImageBytes: @MainActor (Int) -> Void = { _ in }
    /// The user typed "/" in an empty body, or pressed ⌘J: open the AI bar.
    public var onAIBar: @MainActor () -> Void = {}
    public var onOpenLink: @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }

    private static let world = WKContentWorld.world(name: "gn-composer")
    private static let handlerName = "gnComposer"
    private var pending: [@MainActor () -> Void] = []
    private var theme: ComposerTheme?

    public init(placeholder: String = "", theme: ComposerTheme? = nil) {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        webView = ComposerWebView(frame: .zero, configuration: configuration)
        self.theme = theme
        super.init()
        let controller = configuration.userContentController
        controller.add(ComposerMessageProxy(owner: self), contentWorld: Self.world, name: Self.handlerName)
        for script in ["serializer", "editor"] {
            if let source = ComposerPage.resource(script, "js") {
                controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world))
            }
        }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        if let html = ComposerPage.html(placeholder: placeholder) {
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    isolated deinit {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName, contentWorld: Self.world)
    }

    // MARK: Calls

    /// Runs `window.gnComposer.<function>(...)` once the page is ready.
    private func call(_ function: String, _ arguments: [Any] = []) {
        let run: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            let names = arguments.indices.map { "a\($0)" }
            var values: [String: Any] = [:]
            for (index, value) in arguments.enumerated() { values["a\(index)"] = value }
            let body = "return window.gnComposer.\(function)(\(names.joined(separator: ", ")));"
            webView.callAsyncJavaScript(body, arguments: values, in: nil, in: Self.world, completionHandler: nil)
        }
        if isReady { run() } else { pending.append(run) }
    }

    private func value(_ function: String, _ arguments: [Any] = []) async -> Any? {
        guard await waitUntilReady() else { return nil }
        let names = arguments.indices.map { "a\($0)" }
        var values: [String: Any] = [:]
        for (index, value) in arguments.enumerated() { values["a\(index)"] = value }
        let body = "return window.gnComposer.\(function)(\(names.joined(separator: ", ")));"
        return try? await webView.callAsyncJavaScript(body, arguments: values, in: nil, contentWorld: Self.world)
    }

    private var readyWaiters: [CheckedContinuation<Bool, Never>] = []

    private func waitUntilReady() async -> Bool {
        if isReady { return true }
        return await withCheckedContinuation { readyWaiters.append($0) }
    }

    public func setContent(_ html: String) { call("setContent", [html]) }
    public func focus() { call("focus") }
    public func focusStart() { call("focusStart") }

    public func exec(_ command: EditorCommand, argument: String? = nil) {
        call("exec", argument.map { [command.rawValue, $0] } ?? [command.rawValue])
    }

    /// Swaps the signature in the body; an empty `html` removes it.
    public func setSignature(_ html: String, dashes: Bool = true, beforeQuote: Bool = true) {
        call("setSignature", [html, dashes, beforeQuote])
    }

    public func insertHTML(_ html: String) { exec(.insertHTML, argument: html) }

    /// Starts an AI run: a shimmering placeholder where the text will go, or, when `refine`, the user's text dimmed in place.
    /// Returns the text to refine (empty for a new draft).
    @discardableResult
    public func aiBegin(refine: Bool) async -> String { await value("aiBegin", [refine]) as? String ?? "" }
    public func aiDraftChunk(_ text: String) { call("aiDraftChunk", [text]) }
    /// Ends the run: the text becomes the body lines and joins the AI history. `false` when nothing was written.
    @discardableResult
    public func aiDraftFinish() async -> Bool { await value("aiDraftFinish") as? Bool ?? false }
    /// Ends the run without keeping anything: the placeholder goes and the text it replaced comes back.
    public func aiDraftCancel() { call("aiDraftCancel") }
    /// Steps through the AI changes of the body. `false` when there is nothing to step to (or the text was removed).
    public func aiUndo() async -> Bool { await value("aiUndo") as? Bool ?? false }
    public func aiRedo() async -> Bool { await value("aiRedo") as? Bool ?? false }
    /// What the user wrote above the signature and the quote, as plain text with line breaks.
    public func userText() async -> String { await value("userText") as? String ?? "" }

    /// The body HTML as the editor holds it (for the draft and for the model).
    public func html() async -> String { await value("html") as? String ?? "" }
    public func plainText() async -> String { await value("plainText") as? String ?? "" }

    /// The final HTML (body, signature, quote), serialized by `serializer.js`.
    public func serialize(_ options: SerializeOptions = SerializeOptions()) async -> String {
        var dictionary: [String: Any] = ["signatureAfterQuote": options.signatureAfterQuote]
        if let signature = options.signatureHTML { dictionary["signature"] = signature }
        return await value("serialize", [dictionary]) as? String ?? ""
    }

    /// Applies the colours of the appearance as CSS variables on the page.
    public func apply(theme: ComposerTheme) {
        self.theme = theme
        pushTheme()
    }

    private func pushTheme() {
        guard let theme else { return }
        webView.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        let declarations = theme.declarations
        let script = "for (const [k, v] of Object.entries(vars)) document.documentElement.style.setProperty(k, v);"
        webView.callAsyncJavaScript(script, arguments: ["vars": declarations], in: nil, in: Self.world, completionHandler: nil)
    }

    // MARK: Messages

    fileprivate func receive(_ body: Any) {
        guard let message = ComposerBridgeMessage.parse(body) else { return }
        switch message {
        case .ready:
            isReady = true
            pushTheme()
            let work = pending
            pending = []
            for item in work { item() }
            let waiters = readyWaiters
            readyWaiters = []
            for waiter in waiters { waiter.resume(returning: true) }
            onReady()
        case .aiBar: onAIBar()
        case .change: onChange()
        case let .empty(empty): onEmpty(empty)
        case let .state(state):
            format = state
            onFormat(state)
        case let .images(bytes): onImageBytes(bytes)
        }
    }
}

/// Plain AppKit web view; the context menu keeps the system items (spelling, look up, paste).
final class ComposerWebView: WKWebView {}

extension ComposerEditorController: WKNavigationDelegate {
    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let text = navigationAction.request.url?.absoluteString ?? ""
        // The page itself (`about:blank` from `loadHTMLString`) loads; anything else is a link the user clicked.
        if navigationAction.navigationType == .other || text == "about:blank" { return .allow }
        if navigationAction.navigationType == .linkActivated, case let .openExternally(link) = NavigationPolicy.decide(text, kind: .linkActivated),
           let url = URL(string: link) {
            onOpenLink(url)
        }
        return .cancel
    }
}

extension ComposerEditorController: WKUIDelegate {
    public func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? { nil }
}

/// Forwards bridge messages without retaining the controller.
@MainActor
private final class ComposerMessageProxy: NSObject, WKScriptMessageHandler {
    weak var owner: ComposerEditorController?

    init(owner: ComposerEditorController) { self.owner = owner }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        owner?.receive(message.body)
    }
}
