import SwiftUI

@main
struct GNativeApp: App {
    @State private var updater = Updater()
    private let environment: AppEnvironment
    @State private var model: MainWindowModel
    @State private var composer: ComposerHub

    init() {
        #if DEBUG
        MainWindowCapture.runIfRequested()
        ReaderCapture.runIfRequested()
        ContrastCapture.runIfRequested()
        ComposerCapture.runIfRequested()
        NoAccountsCapture.runIfRequested()
        ParityCapture.runIfRequested()
        #endif
        let environment = AppEnvironment()
        self.environment = environment
        _model = State(initialValue: environment.main)
        _composer = State(initialValue: environment.composer)
    }

    var body: some Scene {
        WindowGroup {
            MainWindowView(model: model)
                .environment(\.composerHub, composer)
                .task { await environment.start() }
        }
        .defaultSize(width: 1440, height: 900)
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .commands {
            // ⌘O: open the conversation in its own window.
            MessageWindowCommands(model: model)
            // ⇧⌘N: new message in its own window.
            ComposerCommands(hub: composer)
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.isAvailable)
            }
            #if DEBUG
            KitCatalogCommands()
            #endif
        }
        WindowGroup("Message", id: MessageWindowCommands.windowID, for: ConversationWindowID.self) { $id in
            if let id { MessageWindowView(model: model, id: id).environment(\.composerHub, composer) }
        }
        .defaultSize(width: 760, height: 860)
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        WindowGroup("Raw Source", id: RawSourceView.windowID, for: RawSourceID.self) { $id in
            if let id { RawSourceView(model: model, id: id) }
        }
        .defaultSize(width: 760, height: 640)
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        WindowGroup("New Message", id: ComposerHub.windowSceneID, for: ComposerWindowID.self) { $id in
            if let id { ComposerWindowHost(hub: composer, id: id) }
        }
        .defaultSize(width: 780, height: 680)
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        SettingsScene(main: model, updater: updater)
        SystemScenes(main: model, composer: composer)
        #if DEBUG
        KitCatalogScene()
        #endif
    }
}
