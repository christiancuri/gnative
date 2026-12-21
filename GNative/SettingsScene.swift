import GNCore
import GNDesign
import GNStore
import SwiftUI

/// The Settings window (⌘,). One `Window` scene; it owns the settings model, which follows the main window's accounts and colours.
struct SettingsScene: Scene {
    static let windowID = "gn.settings"

    @State private var model: SettingsModel
    private let updater: Updater

    /// The App's `body` can run more than once and rebuilds its scenes each time: the model (and its observers) is made once.
    @MainActor private static var shared: SettingsModel?

    @MainActor
    init(main: MainWindowModel, updater: Updater) {
        self.updater = updater
        if let existing = Self.shared {
            _model = State(initialValue: existing)
            return
        }
        let store = (try? MailStore.open()) ?? (try? MailStore.inMemory())
        let library: any SettingsLibrary = store.map(StoreLibrary.init(store:)) ?? SettingsScene.emptyLibrary
        let admin: any AccountAdmin = main.isLive ? LiveAccountAdmin(main: main) : FixtureAccountAdmin()
        let services = SettingsServices(library: library, accounts: admin, ai: LiveAISettings())
        let settings = SettingsModel(preferences: PreferencesStore(), colors: main.colors, services: services) { main.accounts }
        Self.shared = settings
        SettingsRouter.model = settings
        _model = State(initialValue: settings)
        #if DEBUG
        SettingsCapture.runIfRequested()
        #endif
    }

    private static var emptyLibrary: any SettingsLibrary { EmptyLibrary() }

    var body: some Scene {
        Window("Settings", id: Self.windowID) {
            SettingsView(model: model).environment(updater)
        }
        .defaultSize(width: 1160, height: 800)
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .windowResizability(.contentMinSize)
        .commands { SettingsCommands() }
    }
}

/// ⌘, opens the window (the app menu's "Settings…").
struct SettingsCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { openWindow(id: SettingsScene.windowID) }
                .keyboardShortcut(",", modifiers: .command)
        }
    }
}

/// Used only when no database can be opened at all: lists stay empty and nothing is saved.
@MainActor
private final class EmptyLibrary: SettingsLibrary {
    func signatures() async -> [Signature] { [] }
    func save(_ signature: Signature) async {}
    func deleteSignature(id: String) async {}
    func templates() async -> [Template] { [] }
    func save(_ template: Template) async {}
    func deleteTemplate(id: String) async {}
}
