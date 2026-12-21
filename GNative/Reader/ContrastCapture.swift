#if DEBUG
// The fixtures embed small base64 SVG images as data: URIs, which cannot be wrapped.
// swiftlint:disable line_length
import AppKit
import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// Debug-only: with GN_CONTRAST_CAPTURE_DIR set, the app renders the SW-78 true-dark-adaptation cases (dark and light, Automatic mode)
/// as PNG into that directory with fictitious HTML and quits. Used for docs/evidence/SW-78.
@MainActor
enum ContrastCapture {
    private struct Case {
        let name: String
        let subject: String
        let html: String
    }

    private static let cases = [
        Case(name: "x-like", subject: "Confirm your address", html: """
            <table width="100%" bgcolor="#000000" cellpadding="24"><tr><td style="background-color:#000000;font-family:sans-serif">
            <h1 style="color:#ffffff">Confirm your address</h1><p style="color:#2f3336">Your confirmation code is</p>
            <p style="color:#ffffff;font-size:28px">123456</p>
            <a style="background:#000000;border:1px solid #eff3f4;color:#ffffff;padding:8px 16px;display:inline-block">Confirm</a>
            </td></tr></table>
            """),
        Case(name: "openai-like", subject: "Your plan", html: """
            <table width="100%" bgcolor="#ffffff" cellpadding="24"><tr><td style="background-color:#ffffff;font-family:sans-serif">
            <img src="data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSI0OCIgaGVpZ2h0PSI0OCIgdmlld0JveD0iMCAwIDQ4IDQ4Ij48cmVjdCB3aWR0aD0iNDgiIGhlaWdodD0iNDgiIHJ4PSI4IiBmaWxsPSIjZmZmZmZmIiBzdHJva2U9IiNkZGRkZGQiLz48Y2lyY2xlIGN4PSIyNCIgY3k9IjI0IiByPSIxMiIgZmlsbD0iIzEwYTM3ZiIvPjwvc3ZnPg==" width="48" height="48"><h1 style="color:#202123">Your plan is active</h1>
            <p style="color:#353740">Thanks for subscribing. Your receipt is below.</p><p style="color:#6e6e80">Receipt 0001, $20.00</p>
            <a href="https://example.com/a" style="background-color:#10a37f;color:#ffffff;padding:8px 16px;display:inline-block">Open dashboard</a>
            </td></tr></table>
            """),
        Case(name: "github-like", subject: "Pull request merged", html: """
            <style>.card { background: #f6f8fa; border: 1px solid #d0d7de; border-radius: 6px; padding: 16px; color: #24292f; font-family: sans-serif }
            a.link { color: #0969da } .m { color: #57606a }</style>
            <div class="card"><p>Pull request #12 was merged into main.</p><p class="m">fictional-repo</p>
            <a class="link" href="https://example.com/pr">View it on GitHub</a></div>
            """),
        Case(name: "betterstack-like", subject: "Incident resolved", html: """
            <table width="100%" bgcolor="#0e1116" cellpadding="24"><tr><td style="background:#0e1116;color:#e6edf3;font-family:sans-serif">
            <h2 style="color:#ffffff">Incident resolved</h2><p style="color:#9da7b3">Fictional monitor is up again after 4 minutes.</p>
            <a style="background:#2f81f7;color:#ffffff;padding:8px 16px;display:inline-block">View incident</a></td></tr></table>
            """),
        Case(name: "actions-table", subject: "Run failed: CI", html: """
            <table width="560" style="width:560px;font-family:sans-serif;border-collapse:collapse">
            <tr><th width="120" align="left" style="border-bottom:1px solid #d0d7de;color:#24292f">Status</th>
            <th align="left" style="border-bottom:1px solid #d0d7de;color:#24292f">Job</th><th align="left" style="border-bottom:1px solid #d0d7de;color:#24292f">Time</th></tr>
            <tr><td width="120" style="color:#24292f"><img src="data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSIxNiIgaGVpZ2h0PSIxNiIgdmlld0JveD0iMCAwIDE2IDE2Ij48Y2lyY2xlIGN4PSI4IiBjeT0iOCIgcj0iNyIgZmlsbD0iI2NmMjIyZSIvPjwvc3ZnPg==" width="16" height="16"> Failed</td><td style="color:#24292f">build</td><td style="color:#57606a">41s</td></tr>
            <tr><td width="120" style="color:#24292f"><img src="data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSIxNiIgaGVpZ2h0PSIxNiIgdmlld0JveD0iMCAwIDE2IDE2Ij48Y2lyY2xlIGN4PSI4IiBjeT0iOCIgcj0iNyIgZmlsbD0iI2NmMjIyZSIvPjwvc3ZnPg==" width="16" height="16"> Failed</td><td style="color:#24292f">lint</td><td style="color:#57606a">12s</td></tr>
            <tr><td width="120" style="color:#24292f"><img src="data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSIxNiIgaGVpZ2h0PSIxNiIgdmlld0JveD0iMCAwIDE2IDE2Ij48Y2lyY2xlIGN4PSI4IiBjeT0iOCIgcj0iNyIgZmlsbD0iIzFhN2YzNyIvPjwvc3ZnPg==" width="16" height="16"> Passed</td><td style="color:#24292f">docs</td><td style="color:#57606a">9s</td></tr>
            </table>
            """),
        Case(name: "image-only-mailer", subject: "Spring catalogue", html: """
            <table width="560" align="center"><tr><td><a href="https://click.example/c/1"><img src="data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSI1NjAiIGhlaWdodD0iMTIwIiB2aWV3Qm94PSIwIDAgNTYwIDEyMCI+PHJlY3Qgd2lkdGg9IjU2MCIgaGVpZ2h0PSIxMjAiIHJ4PSIzIiBmaWxsPSIjZmY5MGU4Ii8+PC9zdmc+" width="560" height="120"></a></td></tr>
            <tr><td><a href="https://click.example/c/2"><img src="data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSI1NjAiIGhlaWdodD0iOTAiIHZpZXdCb3g9IjAgMCA1NjAgOTAiPjxyZWN0IHdpZHRoPSI1NjAiIGhlaWdodD0iOTAiIHJ4PSIzIiBmaWxsPSIjN2FkMGZmIi8+PC9zdmc+" width="560" height="90"></a></td></tr></table>
            """),
    ]

    private struct Provider: ConversationProviding {
        let content: ConversationContent
        func conversation(for key: ThreadKey) async throws -> ConversationContent { content }
    }

    static func runIfRequested() {
        guard let directory = ProcessInfo.processInfo.environment["GN_CONTRAST_CAPTURE_DIR"] else { return }
        Task { @MainActor in
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            for item in cases {
                for dark in [true, false] { await capture(item, dark: dark, directory: directory) }
            }
            NSApp.terminate(nil)
        }
    }

    private static func capture(_ item: Case, dark: Bool, directory: String) async {
        let key = ThreadKey(accountID: FixtureDataSource.personal, threadID: "c-\(item.name)")
        let sender = ConversationParticipant(name: "Fictional Sender", email: "no-reply@sender.example")
        let me = ConversationParticipant(name: "Lia Duarte", email: "lia@personal.example", isMe: true)
        let date = FixtureData.date(daysAgo: 0, hour: 9, minute: 30)
        let message = ConversationMessage(id: "m-\(item.name)", sender: sender, to: [me], date: date, html: item.html)
        let content = ConversationContent(key: key, subject: item.subject, accountName: "Personal", messages: [message], meName: me.name, meEmail: me.email)
        let model = ConversationViewModel(provider: Provider(content: content), calendar: FixtureDataSource.calendar, clock: { FixtureDataSource.now })
        await model.load(key)
        let size = CGSize(width: 760, height: 560)
        let root = ConversationView(model: model, tint: AccountPalette.entries[0].tint, fromOptions: []).frame(width: size.width, height: size.height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: root)
        window.titlebarAppearsTransparent = true
        window.setFrame(NSRect(origin: .zero, size: size), display: true)
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(2500))
        if let frameView = window.contentView?.superview, let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) {
            frameView.cacheDisplay(in: frameView.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(
                to: URL(fileURLWithPath: directory).appendingPathComponent("\(item.name)-\(dark ? "dark" : "light").png"))
        }
        window.close()
    }
}
// swiftlint:enable line_length
#endif
