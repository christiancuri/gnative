import AppKit
import WebKit

/// A `WKWebView` that hands the wheel to its parent: each message body is as tall as its content and lives inside the
/// conversation's own scroll view.
final class MessageWebView: WKWebView {
    override func scrollWheel(with event: NSEvent) {
        if let next = nextResponder { next.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }
}

/// Compiled content rule lists, shared by every message view.
@MainActor
enum ContentRuleCache {
    private static var lists: [String: WKContentRuleList] = [:]

    static func list(id: String, json: String) async -> WKContentRuleList? {
        if let cached = lists[id] { return cached }
        let compiled = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: id, encodedContentRuleList: json)
        if let compiled { lists[id] = compiled }
        return compiled
    }
}

/// Owns the web view of one message body: configuration (JavaScript off for the page, our scheme, content rules),
/// navigation policy, height reporting, zoom and find. The SwiftUI side only hosts `webView`.
@MainActor
public final class MessageWebController: NSObject {
    public let webView: WKWebView
    /// Content height in points, whenever it changes.
    public var onHeight: (@MainActor (CGFloat) -> Void)?
    public var onOpenLink: @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }
    public var onMailto: @MainActor (String) -> Void = { _ in }

    private let handler = MessageSchemeHandler()
    private var loadToken = 0
    private static let world = WKContentWorld.world(name: "gn-app")
    private static let heightMessage = "gnHeight"

    /// Reports the body height from the app's own content world (page JavaScript stays off).
    private static let heightScript = """
    (function () {
      var last = -1;
      function report() {
        var h = Math.ceil(document.body.getBoundingClientRect().height);
        if (h !== last) { last = h; window.webkit.messageHandlers.gnHeight.postMessage(h); }
      }
      new ResizeObserver(report).observe(document.body);
      window.addEventListener('load', report);
      report();
    })();
    """

    public override init() {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(handler, forURLScheme: GNScheme.name)
        // The message cannot run script: no JavaScript from the page. The app's own scripts (in an isolated content
        // world) still run, which is how the height is measured.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        configuration.suppressesIncrementalRendering = false
        webView = MessageWebView(frame: .zero, configuration: configuration)
        super.init()
        let proxy = HeightProxy(owner: self)
        configuration.userContentController.add(proxy, contentWorld: Self.world, name: Self.heightMessage)
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.heightScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world)
        )
        // The contrast safety net: reads the real cascade and fixes text that does not read (see MessageContrastScript).
        configuration.userContentController.addUserScript(
            WKUserScript(source: MessageContrastScript.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world)
        )
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        // Transparent background so the card shows through. `drawsBackground` is the long-standing WebKit key for it
        // on macOS (there is no public API); the page paints its own background when it needs one.
        webView.setValue(false, forKey: "drawsBackground")
    }

    isolated deinit {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.heightMessage, contentWorld: Self.world)
    }

    public var pageZoom: CGFloat {
        get { webView.pageZoom }
        set { webView.pageZoom = newValue }
    }

    /// Installs the content rules for the mode and loads the message.
    public func load(_ served: ServedMessage) async {
        loadToken += 1
        let token = loadToken
        var compiled: [WKContentRuleList] = []
        for entry in ContentRules.lists(for: served.remote) {
            if let list = await ContentRuleCache.list(id: entry.id, json: entry.json) { compiled.append(list) }
        }
        guard token == loadToken else { return }
        let controller = webView.configuration.userContentController
        controller.removeAllContentRuleLists()
        for list in compiled { controller.add(list) }
        handler.served = served
        let url = GNScheme.messageURL(generation: served.generation, index: served.index, revision: token)
        if let url = URL(string: url) { webView.load(URLRequest(url: url)) }
    }

    /// Finds `text` in this message and selects it; `false` when there is no match.
    public func find(_ text: String, backwards: Bool = false, wraps: Bool = true) async -> Bool {
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.caseSensitive = false
        configuration.wraps = wraps
        return await (try? webView.find(text, configuration: configuration))?.matchFound ?? false
    }

    fileprivate func heightChanged(_ value: CGFloat) { onHeight?(value) }

    private func perform(_ decision: NavigationDecision) {
        switch decision {
        case let .openExternally(text): if let url = URL(string: text) { onOpenLink(url) }
        case let .mailto(text): onMailto(text)
        case .allow, .cancel: break
        }
    }
}

extension MessageWebController: WKNavigationDelegate {
    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let kind: NavigationKind = switch navigationAction.navigationType {
        case .linkActivated: .linkActivated
        case .formSubmitted: .formSubmitted
        case .backForward: .backForward
        case .reload: .reload
        case .formResubmitted: .formResubmitted
        default: .other
        }
        let text = navigationAction.request.url?.absoluteString ?? ""
        let decision = NavigationPolicy.decide(text, kind: kind)
        perform(decision)
        return decision == .allow ? .allow : .cancel
    }
}

extension MessageWebController: WKUIDelegate {
    /// `target=_blank` links: never a new web view; the same policy as a click.
    public func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        perform(NavigationPolicy.decide(navigationAction.request.url?.absoluteString ?? "", kind: .linkActivated))
        return nil
    }
}

/// Forwards the height message without retaining the controller.
@MainActor
private final class HeightProxy: NSObject, WKScriptMessageHandler {
    weak var owner: MessageWebController?

    init(owner: MessageWebController) { self.owner = owner }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let number = (message.body as? NSNumber)?.doubleValue
        if let number { owner?.heightChanged(CGFloat(number)) }
    }
}
