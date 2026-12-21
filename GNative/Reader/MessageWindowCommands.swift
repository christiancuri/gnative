import SwiftUI

/// File ▸ Open in New Window (⌘O): opens the focused conversation in a message window.
struct MessageWindowCommands: Commands {
    static let windowID = "message"
    let model: MainWindowModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open in New Window") {
                if let key = model.selection.focused { openWindow(id: Self.windowID, value: ConversationWindowID(key)) }
            }
            .keyboardShortcut("o", modifiers: .command)
            .disabled(model.selection.focused == nil)
        }
    }
}
