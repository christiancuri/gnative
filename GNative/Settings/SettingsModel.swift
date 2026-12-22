import AppKit
import GNCore
import GNDesign
import Observation
import SwiftUI

/// The panels of "All accounts" (HANDOFF §6), in menu order.
enum AppPane: String, CaseIterable, Identifiable {
    case general, appearance, list, reading, writing, notifications, ai, shortcuts, advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .list: "List & Swipes"
        case .reading: "Reading & Privacy"
        case .writing: "Writing"
        case .notifications: "Notifications"
        case .ai: "AI"
        case .shortcuts: "Shortcuts"
        case .advanced: "Advanced"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .list: "sidebar.left"
        case .reading: "book"
        case .writing: "square.and.pencil"
        case .notifications: "bell"
        case .ai: "sparkles"
        case .shortcuts: "keyboard"
        case .advanced: "wrench.and.screwdriver"
        }
    }

    /// Words the "Search settings" field matches, besides the title.
    var keywords: [String] {
        switch self {
        case .general: ["delete key", "sound", "dock", "menu bar", "default email reader", "sign-in code", "clipboard", "updates"]
        case .appearance: ["theme", "dark", "light", "text size", "sidebar", "message background"]
        case .list: ["swipe", "next selection", "list style", "density", "badge", "more sections", "favorites"]
        case .reading: ["mark read", "conversation", "order", "attachments", "remote images", "tracking", "trackers", "sender logos"]
        case .writing: ["compose from", "undo send", "templates", "signatures", "address suggestions", "format", "font"]
        case .notifications: ["banner", "sound", "alerts", "menu bar", "unread count", "dock badge"]
        case .ai: ["provider", "claude", "codex", "openai", "anthropic", "key", "model", "writing instructions", "privacy"]
        case .shortcuts: ["keys", "gmail", "apple mail", "keyboard"]
        case .advanced: ["cache", "snoozing", "labs", "push", "reset", "favorites", "failed actions", "storage"]
        }
    }

    func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return true }
        return title.lowercased().contains(needle) || keywords.contains { $0.contains(needle) }
    }
}

/// The pages of one account.
enum AccountPage: String, CaseIterable, Identifiable {
    case account, filters

    var id: String { rawValue }
    var title: String { self == .account ? "Account" : "Filters" }
    var symbol: String { self == .account ? "at" : "line.3.horizontal.decrease" }
}

/// Settings state: which panel is open and the preferences it edits. The account bar defines the scope; every control writes to
/// `PreferencesStore` (or the account's colour) at once, so the main window follows without a "Save".
@MainActor
@Observable
final class SettingsModel {
    let preferences: PreferencesStore
    let colors: AccountColorStore
    let services: SettingsServices
    @ObservationIgnored private let accountList: @MainActor () -> [RailAccount]
    @ObservationIgnored private var observer: Task<Void, Never>?

    var scope: AccountScope = .all
    var appPane = AppPane.general
    var accountPage = AccountPage.account
    var search = ""
    /// Number of filters per account, shown beside "Filters" once loaded.
    var filterCounts: [AccountID: Int] = [:]
    var onAddAccount: @MainActor () -> Void = {}

    init(preferences: PreferencesStore, colors: AccountColorStore, services: SettingsServices, accounts: @escaping @MainActor () -> [RailAccount]) {
        self.preferences = preferences
        self.colors = colors
        self.services = services
        accountList = accounts
        applyTheme()
        observer = Task { [weak self] in
            guard let stream = self?.preferences.changes() else { return }
            for await change in stream where change == .appearance { self?.applyTheme() }
        }
    }

    deinit { observer?.cancel() }

    var accounts: [RailAccount] { accountList() }

    var selectedAccount: RailAccount? {
        guard case let .account(id) = scope else { return nil }
        return accounts.first { $0.id == id }
    }

    func tint(for id: AccountID) -> AccountTint {
        colors.tint(for: id.rawValue) ?? colors.ensureTint(for: id.rawValue)
    }

    func select(_ scope: AccountScope) {
        self.scope = scope
        search = ""
    }

    /// Theme: the whole app follows (the main window too), not only this window.
    func applyTheme() {
        switch preferences.app.appearance.theme {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func binding<Value>(_ keyPath: WritableKeyPath<AppPreferences, Value>) -> Binding<Value> {
        Binding(get: { self.preferences.app[keyPath: keyPath] }, set: { self.preferences.app[keyPath: keyPath] = $0 })
    }

    func binding<Value>(_ id: AccountID, _ keyPath: WritableKeyPath<AccountPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { self.preferences.account(id)[keyPath: keyPath] },
            set: { value in self.preferences.setAccount(id) { $0[keyPath: keyPath] = value } }
        )
    }

    var visiblePanes: [AppPane] { AppPane.allCases.filter { $0.matches(search) } }

    func removeSelectedAccount(revokeAccess: Bool = false) async throws {
        guard case let .account(id) = scope else { return }
        try await services.accounts.removeAccount(id, revokeAccess: revokeAccess)
        preferences.forgetAccount(id)
        colors.removeTint(for: id.rawValue)
        scope = .all
    }
}

/// Opens Settings on a scope from elsewhere (the account's context menu: "Account Settings…").
@MainActor
enum SettingsRouter {
    static weak var model: SettingsModel?

    /// Selects the scope; the caller then opens the window (`openWindow(id: SettingsScene.windowID)`).
    static func show(scope: AccountScope, page: AccountPage = .account) {
        model?.scope = scope
        model?.accountPage = page
    }
}

/// Set by the debug capture before it renders the colour page (the custom colour editor open). Always false in normal use.
@MainActor
enum SettingsCaptureFlags {
    static var customColourOpen = false
}
