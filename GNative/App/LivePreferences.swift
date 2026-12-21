import AppKit
import Foundation
import GNCore
import Observation

/// The preferences the main window follows. Settings writes them to `UserDefaults` (`PreferencesStore`); this reads them back and
/// tells the window the moment any of them changes, so a switch in Settings shows at once without a restart.
@MainActor
@Observable
final class LivePreferences {
    private(set) var app: AppPreferences
    @ObservationIgnored private let storage: PreferencesStorage
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    /// Called with the new values after every change.
    @ObservationIgnored var onChange: (AppPreferences) -> Void = { _ in }

    init(defaults: UserDefaults = .standard) {
        storage = PreferencesStorage(defaults: defaults)
        app = storage.loadApp()
        observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: defaults, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func account(_ id: AccountID) -> AccountPreferences { storage.account(id) }

    func reload() {
        let fresh = storage.loadApp()
        guard fresh != app else { return }
        app = fresh
        onChange(fresh)
    }

    /// The scale of message text for the Text Size slider (step 1 is the standard size).
    static func zoom(for size: TextSize) -> CGFloat { 0.9 + 0.1 * CGFloat(size.step) }

    func applyTheme() {
        switch app.appearance.theme {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
