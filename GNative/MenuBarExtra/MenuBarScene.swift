import AppKit
import SwiftUI

/// The registration point of everything SW-53 adds to the app: the menu bar item, the app menus and the system integration.
/// `GNativeApp` has one line for it.
struct SystemScenes: Scene {
    private let integration: SystemIntegration

    @MainActor
    init(main: MainWindowModel, composer: ComposerHub) {
        if let existing = SystemIntegration.shared {
            integration = existing
        } else {
            let made = SystemIntegration(main: main, composer: composer)
            SystemIntegration.shared = made
            integration = made
            made.start()
            #if DEBUG
            SystemCapture.runIfRequested()
            SystemCapture.dumpMenusIfRequested()
            #endif
        }
    }

    var body: some Scene {
        MenuBarExtra(isInserted: Binding(get: { integration.menuBarVisible }, set: { _ in })) {
            MenuBarHost(integration: integration)
        } label: {
            MenuBarLabel(integration: integration)
        }
        .menuBarExtraStyle(.window)
        .commands { AppMenuCommands(center: integration.center, main: integration.main, composer: integration.composer) }
    }
}

/// The content of the menu bar item with the actions wired to the app.
private struct MenuBarHost: View {
    let integration: SystemIntegration
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MenuBarContent(integration: integration) { action in
            switch action {
            case let .copy(arrival): integration.activate(arrival)
            case .newMessage:
                integration.composer.compose()
                integration.showMainWindow()
            case .checkMail: Task { await integration.main.refresh() }
            case .openApp: integration.showMainWindow()
            case .settings:
                NSApp.activate()
                openWindow(id: SettingsScene.windowID)
            case .quit: NSApp.terminate(nil)
            case let .openAccount(id):
                integration.main.select(scope: .account(id))
                integration.showMainWindow()
            }
        }
    }
}
