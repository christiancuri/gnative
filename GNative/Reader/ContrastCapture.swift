#if DEBUG
import AppKit
import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// Debug-only: with GN_CONTRAST_CAPTURE_DIR set, the app renders the SW-77 message-contrast cases (dark and light, Automatic mode)
/// as PNG into that directory with fictitious HTML and quits. Used for docs/evidence/SW-77.
@MainActor
enum ContrastCapture {
    private struct Case {
        let name: String
        let subject: String
        let html: String
    }

    private static let cases = [
        Case(name: "github-like", subject: "Run failed: CI", html: """
            <style>.h { color: #24292f } .m { color: #57606a }</style>
            <div style="font-family:sans-serif"><h2 class="h">Run failed: CI - main (fictional-repo)</h2><p class="m">2 jobs failed</p>
            <table><tr><td class="h">build</td><td class="m">failed in 41s</td></tr>
            <tr><td class="h">lint</td><td class="m">failed in 12s</td></tr></table></div>
            """),
        Case(name: "x-like", subject: "Confirm your address", html: """
            <table width="100%" bgcolor="#0b0b0b" cellpadding="24"><tr><td style="background-color:#0b0b0b;font-family:sans-serif">
            <h1 style="color:#2a2a2a">Confirm your address</h1><p style="color:#3a3a3a">Your confirmation code is</p>
            <p style="color:#444444;font-size:28px">123456</p><p style="color:#3a3a3a">If you did not request this, ignore it.</p></td></tr></table>
            """),
        Case(name: "linkedin-like", subject: "Your weekly digest", html: """
            <table width="100%" bgcolor="#1b1f23" cellpadding="20"><tr><td style="font-family:sans-serif;color:#e6e6e6">
            <p style="color:#e6e6e6">Hi Lia, here is what you missed.</p><p style="color:#4a4a4a">You have 3 new messages</p>
            <p style="color:#e6e6e6">5 people viewed your profile</p></td></tr></table>
            """),
        Case(name: "gumroad-like", subject: "Your receipt", html: """
            <table width="100%" bgcolor="#f4f4f0" cellpadding="24"><tr><td><table width="480" bgcolor="#ffffff" cellpadding="20" align="center">
            <tr><td style="background-color:#ff90e8;color:#000000;font-family:sans-serif"><b>Thanks for your purchase</b></td></tr>
            <tr><td style="color:#222222;font-family:sans-serif">Sketch brushes pack<br>
            <span style="color:#6b6b6b">Order 1234, $12.00</span></td></tr></table></td></tr></table>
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
#endif
