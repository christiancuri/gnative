#if DEBUG
import AppKit
import GNCore
import GNDesign
import SwiftUI

/// Debug-only: with `GN_READER_CAPTURE_DIR` set, the app renders the SW-32 conversation scenarios (dark and light) as PNG
/// into that directory with fictional data and quits. Used for docs/evidence/SW-32.
@MainActor
enum ReaderCapture {
    private struct Scenario {
        let name: String
        let size: CGSize
        let make: @MainActor () async -> AnyView
    }

    private static let personalViewing = ThreadKey(accountID: FixtureDataSource.personal, threadID: "p-viewing")

    private static func viewModel(failing: Set<String> = [], model: MainWindowModel) -> ConversationViewModel {
        ConversationViewModel(
            provider: FixtureConversationProvider(failing: failing, delay: .zero), calendar: model.calendar, clock: { [model] in model.now }
        )
    }

    private static func mainWindow(
        key: ThreadKey, scope: AccountScope = .all, failing: Set<String> = [], prepare: @MainActor (ConversationViewModel) async -> Void = { _ in }
    ) async -> AnyView {
        let model = MainWindowModel.fixture()
        await model.loadAll()
        if case let .account(id) = scope {
            model.select(scope: .account(id))
            await model.reloadRows()
        }
        model.selection.selectOnly(key)
        let conversation = viewModel(failing: failing, model: model)
        await conversation.load(key)
        await prepare(conversation)
        return AnyView(MainWindowView(model: model).environment(\.conversationModel, conversation).frame(width: 1440, height: 900))
    }

    /// The conversation column alone (SW-81): a thread of sign-in codes.
    private static func bannerView(thread: String) async -> AnyView {
        let model = MainWindowModel.fixture()
        let conversation = viewModel(model: model)
        await conversation.load(ThreadKey(accountID: FixtureDataSource.personal, threadID: thread))
        return AnyView(ConversationView(model: conversation, tint: AccountPalette.entries[0].tint, fromOptions: []))
    }

    private static var scenarios: [Scenario] {
        [
            Scenario(name: "unified", size: CGSize(width: 1440, height: 900)) { await mainWindow(key: personalViewing) },
            Scenario(name: "nodo-reply", size: CGSize(width: 1440, height: 900)) {
                await mainWindow(key: ThreadKey(accountID: FixtureDataSource.nodo, threadID: "n-contract"), scope: .account(FixtureDataSource.nodo)) { vm in
                    vm.replyAll = true
                    vm.replyText = "Looks right. One correction: 60 days only if both sides sign by Friday. I will send it tonight."
                    vm.isReplyFocused = true
                }
            },
            Scenario(name: "long", size: CGSize(width: 1440, height: 900)) {
                await mainWindow(key: ThreadKey(accountID: FixtureDataSource.nodo, threadID: "n-incident"), scope: .account(FixtureDataSource.nodo)) { vm in
                    vm.replyAll = true
                    vm.replyText = "Looks right. One correction: the first delayed delivery was at 14:02, not 14:05, per the Sentry breadcrumb."
                    vm.isReplyFocused = true
                }
            },
            Scenario(name: "images-blocked", size: CGSize(width: 1440, height: 900)) {
                await mainWindow(key: ThreadKey(accountID: FixtureDataSource.atelier, threadID: "a-spam"), scope: .account(FixtureDataSource.atelier))
            },
            Scenario(name: "error", size: CGSize(width: 1440, height: 900)) {
                await mainWindow(key: personalViewing, failing: ["p-viewing"])
            },
            Scenario(name: "reply-failed", size: CGSize(width: 1440, height: 900)) {
                await mainWindow(key: ThreadKey(accountID: FixtureDataSource.nodo, threadID: "n-contract"), scope: .account(FixtureDataSource.nodo)) { vm in
                    vm.replyText = "60 days is fine, thanks."
                    vm.sendReply()
                    vm.replyDidFinish(success: false)
                }
            },
            Scenario(name: "code-banner", size: CGSize(width: 760, height: 520)) {
                await bannerView(thread: "p-code")
            },
            Scenario(name: "code-banner-thread", size: CGSize(width: 760, height: 620)) {
                await bannerView(thread: "p-codes")
            },
            Scenario(name: "window", size: CGSize(width: 760, height: 860)) {
                let model = MainWindowModel.fixture()
                await model.loadAll()
                let conversation = viewModel(model: model)
                await conversation.load(personalViewing)
                let window = MessageWindowView(model: model, id: ConversationWindowID(personalViewing), conversation: conversation)
                return AnyView(window.frame(width: 760, height: 860))
            },
        ]
    }

    static func runIfRequested() {
        guard let directory = ProcessInfo.processInfo.environment["GN_READER_CAPTURE_DIR"] else { return }
        let only = ProcessInfo.processInfo.environment["GN_READER_CAPTURE_ONLY"]
        Task { @MainActor in
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            for scenario in scenarios where only == nil || only == scenario.name {
                for dark in [true, false] { await capture(scenario, dark: dark, directory: directory) }
            }
            NSApp.terminate(nil)
        }
    }

    private static func capture(_ scenario: Scenario, dark: Bool, directory: String) async {
        let root = await scenario.make()
        let hosting = NSHostingView(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: scenario.size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        // No hover state from wherever the real pointer happens to be.
        window.ignoresMouseEvents = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        window.titlebarAppearsTransparent = true
        window.setFrame(NSRect(origin: .zero, size: scenario.size), display: true)
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(2500))
        guard let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(scenario.name)-\(dark ? "dark" : "light").png"))
        }
        window.close()
    }
}
#endif
