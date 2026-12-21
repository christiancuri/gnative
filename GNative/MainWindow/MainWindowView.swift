import GNCore
import GNDesign
import SwiftUI

/// The main window: rail 76, sidebar 216, list 440 (resizable) and the reader in the rest. The content fills the
/// whole window (hidden title bar): traffic lights sit over the rail, every column has a 52 pt header, and the
/// reader header carries the conversation actions. The window drags by any header.
struct MainWindowView: View {
    @Bindable var model: MainWindowModel
    @Environment(\.composerHub) private var composer
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 0) {
            AccountRailView(
                model: model, onAddAccount: { model.addAccount() }, onDraftWithAI: { composer?.openAIHome() },
                onOpenSettings: { openWindow(id: SettingsScene.windowID) }, onSignIn: { model.reauthenticate($0) }
            )
            divider
            if model.needsAccount {
                NoAccountsView(model: model)
            } else {
                if !model.sidebarHidden {
                    SidebarView(model: model, onCompose: { composer?.compose() })
                    divider
                }
                HSplitView {
                    ThreadListColumn(model: model)
                        .frame(minWidth: 340, idealWidth: 440, maxWidth: model.readerHidden ? .infinity : 640)
                    if !model.readerHidden {
                        ReaderColumn(model: model)
                            .frame(minWidth: 420)
                    }
                }
            }
        }
        .frame(minWidth: 1100, minHeight: 640)
        .background(GNToken.bgSurface.color)
        .ignoresSafeArea()
        .sheet(item: $model.labelSheet) { LabelSheetView(model: model, sheet: $0) }
        .onAppear {
            model.openRawSource = { openWindow(id: RawSourceView.windowID, value: $0) }
            model.openSettingsWindow = { openWindow(id: SettingsScene.windowID) }
        }
        .task { await model.start() }
        .onDisappear { model.stop() }
    }

    private var divider: some View { Rectangle().fill(GNToken.border.color).frame(width: 1).frame(maxHeight: .infinity) }
}
