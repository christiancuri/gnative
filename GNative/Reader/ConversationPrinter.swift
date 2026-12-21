import AppKit
import GNWeb
import WebKit

/// Prints or saves a conversation as PDF. The page comes from `ConversationPrintDocument` and is drawn by an offscreen web view with
/// JavaScript off, so nothing in a message runs and nothing is fetched.
@MainActor
final class ConversationPrinter: NSObject, WKNavigationDelegate {
    private static var running: Set<ConversationPrinter> = []

    private let webView: WKWebView
    private let host: NSWindow
    private var loaded: CheckedContinuation<Void, Never>?

    private init(content: ConversationContent) {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 540, height: 720), configuration: configuration)
        host = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 540, height: 720), styleMask: [.borderless], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.contentView = webView
        super.init()
        webView.navigationDelegate = self
        webView.loadHTMLString(ConversationPrintDocument.html(content), baseURL: nil)
    }

    /// Saves the conversation as a paginated PDF.
    static func exportPDF(_ content: ConversationContent, to url: URL) {
        let printer = ConversationPrinter(content: content)
        running.insert(printer)
        Task { await printer.run(saveTo: url) }
    }

    /// Opens the system print panel for the conversation.
    static func print(_ content: ConversationContent) {
        let printer = ConversationPrinter(content: content)
        running.insert(printer)
        Task { await printer.run(saveTo: nil) }
    }

    /// The name suggested in the save panel.
    static func fileName(for content: ConversationContent) -> String {
        let cleaned = content.subject.map { "/:\\".contains($0) ? "-" : $0 }
        let name = String(cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
        return (name.isEmpty ? "Conversation" : String(name.prefix(100))) + ".pdf"
    }

    private func run(saveTo url: URL?) async {
        await withCheckedContinuation { loaded = $0 }
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.topMargin = 36
        info.bottomMargin = 36
        info.leftMargin = 36
        info.rightMargin = 36
        if let url {
            info.jobDisposition = .save
            info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        }
        let operation = webView.printOperation(with: info)
        operation.showsPrintPanel = url == nil
        operation.showsProgressPanel = false
        operation.view?.frame = NSRect(x: 0, y: 0, width: info.paperSize.width - 72, height: info.paperSize.height - 72)
        let window = url == nil ? (NSApp.keyWindow ?? host) : host
        operation.runModal(for: window, delegate: self, didRun: #selector(printFinished(_:success:contextInfo:)), contextInfo: nil)
    }

    @objc private func printFinished(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        host.close()
        Self.running.remove(self)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            loaded?.resume()
            loaded = nil
        }
    }
}
