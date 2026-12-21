#if DEBUG
import AppKit
import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// Debug-only: with GN_CONTRAST_CAPTURE_DIR set, the app renders the SW-80 runtime contrast cases (dark and light, Automatic mode)
/// as PNG into that directory with fictitious HTML and quits. Used for docs/evidence/SW-80.
@MainActor
enum ContrastCapture {
    private struct Case {
        let name: String
        let subject: String
        let html: String
    }

    private static let cases = [
        Case(name: "google-like", subject: "Security alert", html: """
            <style>:root { --ink: #202124; } .shell { background: #f1f3f4; padding: 24px; font-family: sans-serif }
            .card { background: #ffffff; border: 1px solid #dadce0; border-radius: 8px; padding: 24px }
            .h { color: rgba(0, 0, 0, 0.87); font-size: 24px } .acct { color: hsl(0, 0%, 38%) } .p { color: var(--ink) }
            .foot { color: #5f6368; font-size: 12px } .btn { background: #1a73e8; color: #ffffff; padding: 10px 18px; display: inline-block }</style>
            <div class="shell"><div class="card"><h1 class="h">Security alert</h1><p class="acct">lia@example.test</p>
            <p class="p">A fictional sign-in was detected on a new device. If this was you, no action is needed.</p>
            <a class="btn" href="https://example.com/a">Check activity</a><p class="foot">You received this email to let you know about important changes.</p></div></div>
            """),
        Case(name: "linkedin-like", subject: "Your weekly digest", html: """
            <style>.band { background: #f3f2ef; padding: 16px; font-family: sans-serif } .lab { color: #000000 !important; font-size: 11px }
            .tt { color: rgba(0, 0, 0, 0.9); font-size: 18px } .row { color: var(--missing, #1f1f1f) }</style>
            <table width="100%" bgcolor="#ffffff"><tr><td style="font-family:sans-serif;color:#191919">Hi Lia, here is what you missed.</td></tr>
            <tr><td class="band"><div class="lab">DIGEST</div><div class="tt">Stay updated at a glance</div>
            <div class="row">5 people viewed your profile</div></td></tr></table>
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
