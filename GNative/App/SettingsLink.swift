import SwiftUI

/// "Set up AI…": opens Settings on the AI panel.
@MainActor
func openAISettings(_ openWindow: OpenWindowAction) {
    SettingsRouter.model?.scope = .all
    SettingsRouter.model?.appPane = .ai
    openWindow(id: SettingsScene.windowID)
}
