import AppKit
import Foundation
import GNAppCore
import GNCore
import GNDesign
import GNWeb
import Observation
import WebKit

/// Starts the app: the real services (Keychain, store, sync) or, with `GN_FIXTURES=1`, the fictional data of the design.
/// It owns what the scenes share: the main window model, the composer hub and the preferences the window follows.
@MainActor
final class AppEnvironment {
    /// `GN_FIXTURES=1` runs on the fixtures (captures, design review). Anything else is real data.
    static var usesFixtures: Bool {
        let environment = ProcessInfo.processInfo.environment
        // The debug captures draw fictional data and must never touch the Keychain or the network.
        let captures = [
            "GN_CAPTURE_DIR", "GN_READER_CAPTURE_DIR", "GN_COMPOSER_CAPTURE_DIR", "GN_SETTINGS_CAPTURE_DIR", "GN_APP_CAPTURE_DIR", "GN_PARITY_CAPTURE_DIR",
        ]
        return environment["GN_FIXTURES"] == "1" || captures.contains { environment[$0] != nil }
    }

    let main: MainWindowModel
    let composer: ComposerHub
    let preferences = LivePreferences()
    private var notifications: NotificationCoordinator?
    private var keyMonitor: Any?
    private var started = false

    init() {
        if Self.usesFixtures {
            main = .fixture()
            composer = ComposerHub(main: main)
        } else {
            main = .live(colors: AccountColorStore())
            let prefs = preferences
            composer = ComposerHub(
                main: main, ai: LiveAIComposeService(preferences: { prefs.app.ai }), contacts: NoContacts()
            )
            main.assistant = LiveAIComposeService(preferences: { prefs.app.ai })
        }
        preferences.onChange = { [weak self] _ in self?.applyPreferences() }
        applyPreferences()
    }

    /// Everything that follows a preference, at once.
    func applyPreferences() {
        let app = preferences.app
        preferences.applyTheme()
        main.nextSelection = app.list.nextSelection
        main.swipes = app.list
        main.applyReading(app.reading)
        main.darkMessageBackgrounds = app.appearance.useDarkBackgroundsForMessages
        main.messageZoom = LivePreferences.zoom(for: app.appearance.textSize)
        main.shortcutSet = app.shortcuts.set
        composer.undoSeconds = app.writing.undoSend.seconds
    }

    func start() async {
        guard !started else { return }
        started = true
        installUndoShortcut()
        guard !Self.usesFixtures else { return }
        do {
            let configuration = try AppServicesConfiguration.live(colors: main.colors)
            let services = AppServices(configuration: configuration)
            try await services.start()
            composer.attach(
                services: services, ai: LiveAIComposeService(preferences: { [preferences] in preferences.app.ai }), preferences: preferences
            )
            let coordinator = NotificationCoordinator(services: services) { [main] intent in await main.open(intent) }
            coordinator.install()
            notifications = coordinator
            Task { await SystemNotificationCenter().prepare() }
            await main.attach(services: services)
        } catch {
            main.fail(startup: Self.explain(error))
        }
    }

    /// What to tell the user when the services could not start; never a secret or a path to one.
    private static func explain(_: any Error) -> String {
        "gnative can’t sign in to Google yet: the OAuth client is not configured. "
            + "Set GNATIVE_OAUTH_CLIENT_ID and GNATIVE_OAUTH_CLIENT_SECRET or place the client file where the README says, then reopen the app."
    }

    /// ⌘Z takes back the last archive, trash or spam, unless a text field or a web view is editing (then ⌘Z is its own undo).
    private func installUndoShortcut() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let isUndo = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command && event.charactersIgnoringModifiers == "z"
            guard isUndo else { return event }
            let handled = MainActor.assumeIsolated { self?.undoIfPossible() ?? false }
            return handled ? nil : event
        }
    }

    private func undoIfPossible() -> Bool {
        let responder = NSApp.keyWindow?.firstResponder
        guard !(responder is NSText), !(responder is WKWebView), main.canUndo else { return false }
        main.undoLastAction()
        return true
    }
}

/// No address book (real data before the services start, or when they could not).
struct NoContacts: ContactSuggesting {
    func suggestions(matching query: String, limit: Int) async -> [ContactSuggestion] { [] }
}
