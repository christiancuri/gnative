#if DEBUG
import AppKit
import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// Debug-only: with `GN_COMPOSER_CAPTURE_DIR` set, the app renders the SW-40 scenarios (dark and light) as PNG into that
/// directory with fictional data and quits. Used for docs/evidence/SW-40. `GN_COMPOSER_CAPTURE_ONLY=<name>` runs one.
@MainActor
enum ComposerCapture {
    private struct Scenario {
        let name: String
        let size: CGSize
        let make: @MainActor () async -> AnyView
    }

    private static func hub(
        scope: AccountScope = .account(FixtureDataSource.atelier), ai: FakeAIComposeService = FakeAIComposeService(delay: .zero)
    ) async -> ComposerHub {
        let model = MainWindowModel.fixture()
        await model.loadAll()
        if case .account = scope {
            model.select(scope: scope)
            await model.reloadRows()
        }
        return ComposerHub(main: model, ai: ai)
    }

    private static func filled(_ model: ComposerModel) {
        model.addRecipient(EmailAddress(name: "Marta Lins", email: "marta@prado.example"), to: .to)
        model.subject = "Prado logo, round 3"
        model.bodyHTML = "<div>Hi Marta,</div><div><br></div>"
            + "<div>Attached is the third round of the logo. The stamp is proofed at 18 mm. Can you confirm the pantone before Friday?</div>"
        model.bodyIsEmpty = false
        for attachment in FixtureComposer.attachments { model.addAttachment(attachment) }
        model.draftSaved(at: model.now)
    }

    private static func mainWindow(_ hub: ComposerHub) -> AnyView {
        AnyView(MainWindowView(model: hub.main).environment(\.composerHub, hub).frame(width: 1440, height: 900))
    }

    private static var scenarios: [Scenario] {
        [
            Scenario(name: "panel-new", size: CGSize(width: 1440, height: 900)) {
                let hub = await hub()
                hub.compose()
                if let panel = hub.panel { filled(panel) }
                return mainWindow(hub)
            },
            Scenario(name: "window", size: CGSize(width: 780, height: 680)) {
                let hub = await hub()
                let id = hub.newWindowModel()
                guard let model = hub.windows[id.id] else { return AnyView(EmptyView()) }
                model.from = hub.senders.first { $0.accountID == FixtureDataSource.atelier && !$0.isAlias } ?? model.from
                filled(model)
                model.isAIBarOpen = true
                let window = ComposerWindowView(model: model, session: hub.session(for: model), hub: hub)
                return AnyView(window.environment(\.composerHub, hub).frame(width: 780, height: 680))
            },
            Scenario(name: "ai-home-empty", size: CGSize(width: 1440, height: 900)) { await aiHome { _ in } },
            Scenario(name: "ai-home-writing", size: CGSize(width: 1440, height: 900)) {
                await aiHome { home in
                    home.prompt = "Ask Tomás for the Q1 roadmap deck and propose Thursday 3pm."
                    home.phase = .writing
                }
            },
            Scenario(name: "ai-home-typed", size: CGSize(width: 1440, height: 900)) {
                await aiHome { home in home.prompt = "Ask Tomás for the Q1 roadmap deck and propose Thursday 3pm." }
            },
            Scenario(name: "ai-home-unconfigured", size: CGSize(width: 1440, height: 900)) {
                await aiHome(service: FakeAIComposeService(state: .notConfigured, delay: .zero)) { home in home.availability = .notConfigured }
            },
            Scenario(name: "send-later", size: CGSize(width: 400, height: 330)) {
                let hub = await hub()
                let model = hub.makeModel()
                return AnyView(
                    SendLaterPopover(model: model, tint: hub.tint(of: model)) {}.frame(width: 400, height: 330).background(GNToken.bgSurface.color)
                )
            },
            Scenario(name: "send-toast", size: CGSize(width: 1440, height: 900)) {
                let hub = await hub()
                let toast = ToastRequest(kind: .sending, message: "Sending in 4 s", accountID: FixtureDataSource.atelier, actionTitle: "Undo", duration: 120)
                hub.main.toasts.show(toast)
                return mainWindow(hub)
            },
        ]
    }

    private static func aiHome(service: FakeAIComposeService = FakeAIComposeService(delay: .zero), prepare: @MainActor (AIHomeModel) -> Void) async -> AnyView {
        let hub = await hub(scope: .all, ai: service)
        hub.openAIHome()
        if let home = hub.aiHome {
            prepare(home)
            if home.prompt.isEmpty == false, home.availability == .ready {
                let senders = hub.senders.filter { !$0.isAlias }
                home.pick = await service.pickSender(for: home.prompt, among: senders)
            }
        }
        return mainWindow(hub)
    }

    static func runIfRequested() {
        guard let directory = ProcessInfo.processInfo.environment["GN_COMPOSER_CAPTURE_DIR"] else { return }
        let only = ProcessInfo.processInfo.environment["GN_COMPOSER_CAPTURE_ONLY"]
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
        window.ignoresMouseEvents = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        window.titlebarAppearsTransparent = true
        window.setFrame(NSRect(origin: .zero, size: scenario.size), display: true)
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(3000))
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
