import Foundation
import GNCore

/// What the app services read from the user defaults (`gn.pref.*`): the rail order, label favourites and, through GNCore's
/// `PreferencesStorage`, the notification settings.
public struct DomainPreferences: Sendable {
    public static let accountOrderKey = "gn.pref.account-order"
    public static let favoriteLabelsKey = "gn.pref.favorite-labels"

    // UserDefaults is documented as thread-safe but is not marked Sendable in this SDK, hence the opt-out.
    private nonisolated(unsafe) let defaults: UserDefaults

    private let storage: PreferencesStorage

    /// The saved views of the rail (`gn.pref.views`).
    public let views: AccountViewStore

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        storage = PreferencesStorage(defaults: defaults)
        views = AccountViewStore(defaults: defaults)
    }

    // MARK: Account order

    public var accountOrder: [AccountID] {
        get { (defaults.stringArray(forKey: Self.accountOrderKey) ?? []).map { AccountID($0) } }
        nonmutating set { defaults.set(newValue.map(\.rawValue), forKey: Self.accountOrderKey) }
    }

    /// `accounts` in the saved order; accounts the order does not know come last, in their own order.
    public func ordered<T>(_ accounts: [T], id: (T) -> AccountID) -> [T] {
        let saved = accountOrder
        let rank = Dictionary(saved.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return accounts.enumerated().sorted { lhs, rhs in
            let left = rank[id(lhs.element)] ?? Int.max
            let right = rank[id(rhs.element)] ?? Int.max
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)
    }

    // MARK: Background downloads

    /// "Download messages in the background" (Settings › Advanced); on by default.
    public var downloadInBackground: Bool { storage.loadApp().advanced.downloadInBackground }

    // MARK: Notifications

    /// Whether a new message of `account` may notify now: the global switch, the account's "Notify me about" and the schedule.
    public func notificationsAllowed(for account: AccountID, at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        let global = storage.loadApp().notifications
        guard global.enabled, storage.account(account).notify != .none else { return false }
        guard global.schedule.enabled else { return true }
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return global.schedule.weekdays.contains(parts.weekday ?? 1) && minute >= global.schedule.startMinute && minute < global.schedule.endMinute
    }

    /// The account's own switch: off is "Notify me about: None", on goes back to Inbox.
    public func setNotificationsEnabled(_ enabled: Bool, for account: AccountID) {
        var value = storage.account(account)
        if !enabled { value.notify = .none } else if value.notify == .none { value.notify = .inbox }
        storage.save(value, for: account)
    }

    public func forgetNotificationSetting(for account: AccountID) {
        storage.forgetAccount(account)
    }

    // MARK: Favourite labels

    public func isFavorite(label: String, account: AccountID) -> Bool {
        (defaults.stringArray(forKey: Self.favoriteLabelsKey) ?? []).contains("\(account.rawValue)/\(label)")
    }

    public func setFavorite(_ favorite: Bool, label: String, account: AccountID) {
        var set = Set(defaults.stringArray(forKey: Self.favoriteLabelsKey) ?? [])
        if favorite { set.insert("\(account.rawValue)/\(label)") } else { set.remove("\(account.rawValue)/\(label)") }
        defaults.set(set.sorted(), forKey: Self.favoriteLabelsKey)
    }
}
