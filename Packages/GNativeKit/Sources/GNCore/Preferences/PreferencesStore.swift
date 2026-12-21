import Foundation
import Observation

/// What changed, for the domain to react to (undo send in the sync, notifications in the app services).
public enum PreferenceChange: Equatable, Sendable {
    case general, appearance, list, reading, writing, notifications, ai, shortcuts, advanced
    case account(AccountID)
}

/// Reads and writes the preferences in `UserDefaults` under `gn.pref.*`. Safe from any thread: domain code that is not on the main actor
/// (the app services) uses this directly; Settings uses `PreferencesStore`.
public struct PreferencesStorage: Sendable {
    public static let prefix = "gn.pref."

    // UserDefaults is documented as thread-safe but is not marked Sendable in this SDK, hence the opt-out.
    private nonisolated(unsafe) let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func key(_ panel: String) -> String { prefix + "panel." + panel }
    static func key(account: AccountID) -> String { prefix + "account." + account.rawValue }

    private func read<T: Codable>(_ panel: String, default value: T) -> T {
        TolerantCoding.decode(default: value, from: defaults.data(forKey: Self.key(panel)))
    }

    private func write(_ value: some Encodable, _ key: String) {
        if let data = TolerantCoding.encode(value) { defaults.set(data, forKey: key) }
    }

    public func loadApp() -> AppPreferences {
        var all = AppPreferences()
        all.general = read("general", default: all.general)
        all.appearance = read("appearance", default: all.appearance)
        all.list = read("list", default: all.list)
        all.reading = read("reading", default: all.reading)
        all.writing = read("writing", default: all.writing)
        all.notifications = read("notifications", default: all.notifications)
        all.ai = read("ai", default: all.ai)
        all.shortcuts = read("shortcuts", default: all.shortcuts)
        all.advanced = read("advanced", default: all.advanced)
        return all
    }

    /// Just the Reading panel (cheap enough to read per message).
    public func loadReading() -> ReadingPreferences {
        read("reading", default: ReadingPreferences())
    }

    /// Writes only the panels that differ from `old` and returns which ones.
    @discardableResult
    public func saveApp(_ new: AppPreferences, replacing old: AppPreferences?) -> [PreferenceChange] {
        var changes: [PreferenceChange] = []
        func put<T: Codable & Equatable>(_ keyPath: KeyPath<AppPreferences, T>, _ name: String, _ change: PreferenceChange) {
            guard old?[keyPath: keyPath] != new[keyPath: keyPath] else { return }
            write(new[keyPath: keyPath], Self.key(name))
            changes.append(change)
        }
        put(\.general, "general", .general)
        put(\.appearance, "appearance", .appearance)
        put(\.list, "list", .list)
        put(\.reading, "reading", .reading)
        put(\.writing, "writing", .writing)
        put(\.notifications, "notifications", .notifications)
        put(\.ai, "ai", .ai)
        put(\.shortcuts, "shortcuts", .shortcuts)
        put(\.advanced, "advanced", .advanced)
        return changes
    }

    public func account(_ id: AccountID) -> AccountPreferences {
        TolerantCoding.decode(default: AccountPreferences(), from: defaults.data(forKey: Self.key(account: id)))
    }

    public func save(_ preferences: AccountPreferences, for id: AccountID) {
        write(preferences, Self.key(account: id))
    }

    public func forgetAccount(_ id: AccountID) {
        defaults.removeObject(forKey: Self.key(account: id))
    }
}

/// The observable model Settings edits. Changing `app` or an account's preferences saves it and tells `changes`.
@MainActor
@Observable
public final class PreferencesStore {
    @ObservationIgnored private let storage: PreferencesStorage
    @ObservationIgnored private var subscribers: [UUID: AsyncStream<PreferenceChange>.Continuation] = [:]
    @ObservationIgnored private var loadedAccounts: Set<AccountID> = []
    private var accountValues: [AccountID: AccountPreferences] = [:]

    public var app: AppPreferences {
        didSet {
            for change in storage.saveApp(app, replacing: oldValue) { publish(change) }
        }
    }

    public init(defaults: UserDefaults = .standard) {
        storage = PreferencesStorage(defaults: defaults)
        app = storage.loadApp()
    }

    public func account(_ id: AccountID) -> AccountPreferences {
        if let value = accountValues[id] { return value }
        let value = storage.account(id)
        accountValues[id] = value
        return value
    }

    public func setAccount(_ id: AccountID, _ body: (inout AccountPreferences) -> Void) {
        var value = account(id)
        let before = value
        body(&value)
        guard value != before else { return }
        accountValues[id] = value
        storage.save(value, for: id)
        publish(.account(id))
    }

    /// Drops an account's preferences (the account was removed).
    public func forgetAccount(_ id: AccountID) {
        accountValues[id] = nil
        storage.forgetAccount(id)
        publish(.account(id))
    }

    /// Every change from now on. Each call gets its own stream.
    public func changes() -> AsyncStream<PreferenceChange> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<PreferenceChange>.makeStream()
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.subscribers[id] = nil }
        }
        return stream
    }

    private func publish(_ change: PreferenceChange) {
        for continuation in subscribers.values { continuation.yield(change) }
    }
}
