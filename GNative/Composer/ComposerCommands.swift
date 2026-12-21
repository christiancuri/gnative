import SwiftUI

/// ⇧⌘N: a new message in its own window. (⌘N, the Compose button, opens the panel.)
struct ComposerCommands: Commands {
    let hub: ComposerHub
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Message in Window") { openWindow(id: ComposerHub.windowSceneID, value: hub.newWindowModel()) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
    }
}
