#if DEBUG
import AppKit
import GNDesign
import SwiftUI

/// Debug-only: with `GN_APP_CAPTURE_DIR` set, renders the real-data window with no account (dark and light) and quits.
/// Used for docs/evidence/SW-33b.
@MainActor
enum NoAccountsCapture {
    static func runIfRequested() {
        guard let directory = ProcessInfo.processInfo.environment["GN_APP_CAPTURE_DIR"] else { return }
        Task { @MainActor in
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            for dark in [true, false] {
                let model = MainWindowModel.live(colors: AccountColorStore(defaults: UserDefaults(suiteName: "gn.capture.\(UUID().uuidString)") ?? .standard))
                model.showNoAccounts()
                await capture(model, dark: dark, directory: directory)
            }
            NSApp.terminate(nil)
        }
    }

    private static func capture(_ model: MainWindowModel, dark: Bool, directory: String) async {
        let hosting = NSHostingView(rootView: MainWindowView(model: model).frame(width: 1440, height: 900))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900), styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        window.titlebarAppearsTransparent = true
        window.ignoresMouseEvents = true
        window.setFrame(NSRect(x: 0, y: 0, width: 1440, height: 900), display: true)
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(1200))
        if let frameView = window.contentView?.superview, let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) {
            frameView.cacheDisplay(in: frameView.bounds, to: rep)
            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("no-accounts-\(dark ? "dark" : "light").png"))
            }
        }
        window.close()
    }
}
#endif
