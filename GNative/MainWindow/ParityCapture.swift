#if DEBUG
import AppKit
import GNCore
import GNDesign
import GNWeb
import SwiftUI
import WebKit

/// Debug-only: with `GN_PARITY_CAPTURE_DIR` set, renders the label sheets, the Raw Source window and the printed page (fictional data)
/// and quits. Used for docs/evidence/SW-54. The system print panel is not drawn by the app, so the page it prints is captured.
@MainActor
enum ParityCapture {
    private static let rawText = """
    Delivered-To: lia@atelier.example
    Received: by 2002:a05:6000:1 with SMTP id x1; Mon, 7 Dec 2026 09:12:03 -0800 (PST)
    From: Marina Sales <marina@harmoniaimoveis.example>
    To: Lia Duarte <lia@atelier.example>
    Subject: Viewing on Thursday
    Date: Mon, 7 Dec 2026 09:12:00 -0800
    Message-ID: <fixture-1@harmoniaimoveis.example>
    MIME-Version: 1.0
    Content-Type: text/plain; charset="UTF-8"

    Hi Lia, Thursday at 16:40 works for the viewing. See you there.
    """

    static func runIfRequested() {
        guard let directory = ProcessInfo.processInfo.environment["GN_PARITY_CAPTURE_DIR"] else { return }
        Task { @MainActor in
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            let model = MainWindowModel.fixture()
            await model.loadAll()
            let label = model.labels.values.flatMap { $0 }.first
            for dark in [true, false] {
                let suffix = dark ? "dark" : "light"
                let account = model.accounts.first?.id
                let create = LabelSheetView(model: model, sheet: .create(account: account, parent: nil))
                await shot(create, CGSize(width: 400, height: 280), dark, "label-new-\(suffix)", directory)
                if let label {
                    await shot(LabelSheetView(model: model, sheet: .rename(label)), CGSize(width: 400, height: 200), dark, "label-rename-\(suffix)", directory)
                    await shot(LabelSheetView(model: model, sheet: .delete(label)), CGSize(width: 400, height: 200), dark, "label-delete-\(suffix)", directory)
                }
                let key = ThreadKey(accountID: account ?? AccountID("a"), threadID: "p-viewing")
                let raw = RawSourceID(key: key, messageID: "m1", subject: "Viewing on Thursday")
                await shot(RawSourceView(model: model, id: raw, previewText: rawText), CGSize(width: 760, height: 440), dark, "raw-source-\(suffix)", directory)
            }
            await printedPage(directory)
            NSApp.terminate(nil)
        }
    }

    private static func shot<Content: View>(_ view: Content, _ size: CGSize, _ dark: Bool, _ name: String, _ directory: String) async {
        let (width, height) = (size.width, size.height)
        let hosting = NSHostingView(rootView: view.frame(width: width, height: height))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(700))
        if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
        window.close()
    }

    private static func printedPage(_ directory: String) async {
        let key = ThreadKey(accountID: FixtureDataSource.atelier, threadID: "a-logo")
        let html = ConversationPrintDocument.html(FixtureConversations.content(for: key), timeZone: TimeZone(identifier: "UTC") ?? .current)
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 540, height: 720), configuration: configuration)
        let window = NSWindow(contentRect: webView.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.orderFrontRegardless()
        webView.loadHTMLString(html, baseURL: nil)
        try? await Task.sleep(for: .milliseconds(1200))
        if let image = try? await webView.takeSnapshot(configuration: nil), let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("print-page.png"))
        }
        window.close()
    }
}
#endif
