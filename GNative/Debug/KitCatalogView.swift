#if DEBUG
import GNDesign
import SwiftUI

/// Debug-only window with the GNDesign kit catalog (tokens, account colours and every component,
/// in the current appearance). Open it from Debug > Design Kit Catalog.
struct KitCatalogView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            KitCatalogContent(scheme: colorScheme)
        }
        .frame(minWidth: 900, minHeight: 600)
    }
}

/// Scene for the catalog window. Add `KitCatalogScene()` to the app's `body` and
/// `KitCatalogCommands()` to its `.commands`; both only exist in Debug builds.
struct KitCatalogScene: Scene {
    static let windowID = "gn.debug.kit-catalog"

    var body: some Scene {
        Window("Design Kit Catalog", id: Self.windowID) {
            KitCatalogView()
        }
        .defaultSize(width: 1440, height: 900)
    }
}

/// The Debug menu entry that opens the catalog.
struct KitCatalogCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Debug") {
            Button("Design Kit Catalog") { openWindow(id: KitCatalogScene.windowID) }
        }
    }
}

#Preview("Kit catalog · dark") { KitCatalogView().preferredColorScheme(.dark) }
#Preview("Kit catalog · light") { KitCatalogView().preferredColorScheme(.light) }
#endif
