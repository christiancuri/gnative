#if DEBUG
import AppKit
import GNCore
import GNDesign
import SwiftUI

/// Debug-only: with `GN_CAPTURE_DIR` set, the app renders the main window scenarios (dark and light) as PNG
/// into that directory with fictional data and quits. Used for docs/evidence/SW-31.
@MainActor
enum MainWindowCapture {
    private struct Scenario {
        let name: String
        let fixture: FixtureDataSource.Scenario
        let configure: @MainActor (MainWindowModel) async -> Void
        /// Popovers and sheets are windows of their own that an off-screen capture would miss: they are drawn over the window instead.
        var overlay: (@MainActor (MainWindowModel) -> AnyView)?
    }

    private static let work: [AccountID] = [FixtureDataSource.personal, FixtureDataSource.nodo]

    /// A saved view of two of the three fixture accounts, selected.
    private static func openWorkView(_ model: MainWindowModel) async {
        try? await model.createView(name: "Work", accountIDs: work)
        await model.reloadRows()
        if let first = model.selection.rows.first?.key { model.selection.selectOnly(first) }
    }

    private static var scenarios: [Scenario] {
        [
            Scenario(name: "unified", fixture: .normal) { model in
                model.selection.selectOnly(ThreadKey(accountID: FixtureDataSource.personal, threadID: "p-viewing"))
            },
            Scenario(name: "nodo", fixture: .normal) { model in
                model.select(scope: .account(FixtureDataSource.nodo))
                await model.reloadRows()
                model.selection.selectOnly(ThreadKey(accountID: FixtureDataSource.nodo, threadID: "n-incident"))
            },
            Scenario(name: "search", fixture: .normal) { model in
                model.searchText = "harmonia"
                await model.reloadRows()
                model.selection.selectOnly(ThreadKey(accountID: FixtureDataSource.personal, threadID: "p-viewing"))
            },
            Scenario(name: "empty", fixture: .empty) { model in
                model.select(scope: .account(FixtureDataSource.nodo))
                await model.reloadRows()
            },
            Scenario(name: "offline", fixture: .offline) { _ in },
            Scenario(name: "rail-many-accounts", fixture: .manyAccounts) { model in
                model.toasts.show(.archived("Viewing confirmed: Rua Harmonia 412", account: FixtureDataSource.nodo)) {}
            },
            Scenario(name: "view-selected", fixture: .normal, configure: { model in await openWorkView(model) }),
            Scenario(name: "view-add-menu", fixture: .normal, configure: { model in await openWorkView(model) }, overlay: { _ in
                AnyView(
                    AddMenuCard(addViewDisabledReason: nil, onAddAccount: {}, onAddView: {})
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(radius: 12, y: 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.leading, 84)
                        .padding(.top, 352)
                )
            }),
            Scenario(name: "view-sheet", fixture: .normal, configure: { model in await openWorkView(model) }, overlay: { model in
                AnyView(
                    ZStack {
                        Color.black.opacity(0.35)
                        ViewSheetView(model: model, sheet: .create, preset: ("Work", Set(work)))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .shadow(radius: 24, y: 8)
                    }
                )
            }),
        ]
    }

    static func runIfRequested() {
        guard let directory = ProcessInfo.processInfo.environment["GN_CAPTURE_DIR"] else { return }
        Task { @MainActor in
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            for scenario in scenarios {
                for dark in [true, false] {
                    await capture(scenario, dark: dark, directory: directory)
                }
            }
            NSApp.terminate(nil)
        }
    }

    private static func capture(_ scenario: Scenario, dark: Bool, directory: String) async {
        let model = MainWindowModel.fixture(scenario.fixture)
        await model.loadAll()
        await scenario.configure(model)
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let root = MainWindowView(model: model).overlay { scenario.overlay?(model) }.frame(width: 1440, height: 900)
        let hosting = NSHostingView(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.appearance = appearance
        window.contentView = hosting
        window.titlebarAppearsTransparent = true
        window.setFrame(NSRect(x: 0, y: 0, width: 1440, height: 900), display: true)
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(1200))
        guard let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(scenario.name)-\(dark ? "dark" : "light").png"))
        }
        model.stop()
        window.close()
    }
}
#endif
