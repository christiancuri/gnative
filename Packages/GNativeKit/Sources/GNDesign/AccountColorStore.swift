import Foundation
import Observation

/// Account colour per account id, persisted in `UserDefaults` under `gn.pref.account-colors`
/// as `[accountId: "#DARK|#LIGHT"]`. No schema migration is needed: a missing key means "not assigned".
@MainActor
@Observable
public final class AccountColorStore {
    public static let defaultsKey = "gn.pref.account-colors"

    @ObservationIgnored private let defaults: UserDefaults
    public private(set) var colors: [String: AccountTint]

    @ObservationIgnored private var generator: any RandomNumberGenerator

    public init(defaults: UserDefaults = .standard, generator: any RandomNumberGenerator = SystemRandomNumberGenerator()) {
        self.defaults = defaults
        self.generator = generator
        let stored = defaults.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
        colors = stored.compactMapValues { AccountTint(storageValue: $0) }
    }

    public func tint(for accountID: String) -> AccountTint? { colors[accountID] }

    public func setTint(_ tint: AccountTint, for accountID: String) {
        colors[accountID] = tint
        persist()
    }

    /// Custom colour: stores the pair derived from `hex`. Returns it, or `nil` when `hex` is invalid.
    @discardableResult
    public func setCustomColor(hex: String, for accountID: String) -> AccountTint? {
        guard let tint = AccountTint.derived(fromHex: hex) else { return nil }
        setTint(tint, for: accountID)
        return tint
    }

    public func removeTint(for accountID: String) {
        guard colors.removeValue(forKey: accountID) != nil else { return }
        persist()
    }

    /// The colour of `accountID`; a new account gets a random palette colour no other account uses.
    @discardableResult
    public func ensureTint(for accountID: String) -> AccountTint {
        if let existing = colors[accountID] { return existing }
        let others = colors.filter { $0.key != accountID }.map(\.value)
        let tint = AccountPalette.assign(excluding: others, using: &generator)
        setTint(tint, for: accountID)
        return tint
    }

    private func persist() {
        defaults.set(colors.mapValues(\.storageValue), forKey: Self.defaultsKey)
    }
}
