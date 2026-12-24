import Foundation

/// Stable identity of a saved view (a UUID string, never derived from the name).
public struct AccountViewID: Hashable, Sendable, Codable, RawRepresentable, CustomStringConvertible, Comparable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }

    /// A fresh random identifier.
    public static func generate() -> AccountViewID { AccountViewID(UUID().uuidString) }

    public var description: String { rawValue }
    public static func < (lhs: AccountViewID, rhs: AccountViewID) -> Bool { lhs.rawValue < rhs.rawValue }

    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A named group of two or more accounts that gets its own circle in the rail and shows a unified mailbox of its members.
public struct AccountView: Hashable, Sendable, Identifiable, Codable {
    public static let maxNameLength = 40
    public static let minMembers = 2

    public var id: AccountViewID
    public var name: String
    /// The members, in rail order.
    public var accountIDs: [AccountID]

    public init(id: AccountViewID = .generate(), name: String, accountIDs: [AccountID]) {
        self.id = id
        self.name = name
        self.accountIDs = accountIDs
    }

    /// First letter of the name, upper case (the circle's letter).
    public var initial: String { String(name.prefix(1)).uppercased() }

    public func contains(_ account: AccountID) -> Bool { accountIDs.contains(account) }

    /// The members that exist in `accounts` (rail order of `accounts`).
    public func members(among accounts: [AccountID]) -> [AccountID] {
        let own = Set(accountIDs)
        return accounts.filter { own.contains($0) }
    }

    /// The badge of the view circle: the sum of the members' inbox unread counts (the number their own circles show).
    public func unread(in accounts: [RailAccount]) -> Int {
        let own = Set(accountIDs)
        return accounts.reduce(0) { $0 + (own.contains($1.id) ? $1.unread : 0) }
    }
}

public enum AccountViewError: Error, Equatable, Sendable {
    case emptyName
    case nameTooLong
    case tooFewAccounts
    case duplicateAccounts
    /// A member is not one of the accounts of the window.
    case unknownAccount
    case unknownView
    /// `reorder` must name exactly the existing views.
    case invalidOrder
}

/// Pure rules for views: validation, pruning, focus filtering, fallback and the JSON the preferences hold.
public enum AccountViewRules {
    /// The name without surrounding whitespace, 1 to 40 characters.
    public static func validatedName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AccountViewError.emptyName }
        guard trimmed.count <= AccountView.maxNameLength else { throw AccountViewError.nameTooLong }
        return trimmed
    }

    /// `ids` in the order of `railOrder`. Throws for duplicates, accounts `railOrder` does not know, and fewer than two members.
    public static func normalizedMembers(_ ids: [AccountID], railOrder: [AccountID]) throws -> [AccountID] {
        guard Set(ids).count == ids.count else { throw AccountViewError.duplicateAccounts }
        let known = Set(railOrder)
        guard ids.allSatisfy(known.contains) else { throw AccountViewError.unknownAccount }
        guard ids.count >= AccountView.minMembers else { throw AccountViewError.tooFewAccounts }
        let own = Set(ids)
        return railOrder.filter { own.contains($0) }
    }

    /// Whether a stored view obeys every rule (used when reading, where there is no rail order to check against).
    static func isValid(_ view: AccountView) -> Bool {
        guard let name = try? validatedName(view.name), name == view.name else { return false }
        return Set(view.accountIDs).count == view.accountIDs.count && view.accountIDs.count >= AccountView.minMembers
    }

    public struct PruneResult: Equatable, Sendable {
        public var views: [AccountView]
        /// The views deleted because fewer than two members were left.
        public var deleted: [AccountViewID]
        public var changed: Bool { !deleted.isEmpty || membersDropped }
        var membersDropped = false
    }

    /// Removes from every view the accounts that are not in `accounts`; a view left with fewer than two is deleted.
    public static func prune(_ views: [AccountView], keeping accounts: [AccountID]) -> PruneResult {
        let live = Set(accounts)
        var kept: [AccountView] = []
        var deleted: [AccountViewID] = []
        var dropped = false
        for view in views {
            var copy = view
            copy.accountIDs = view.accountIDs.filter(live.contains)
            if copy.accountIDs.count != view.accountIDs.count { dropped = true }
            if copy.accountIDs.count >= AccountView.minMembers { kept.append(copy) } else { deleted.append(view.id) }
        }
        return PruneResult(views: kept, deleted: deleted, membersDropped: dropped)
    }

    /// The views as the rail shows them under the focus filter: only the visible members, and no view without one.
    /// The result is a display value; never save it.
    public static func applyingFocus(_ views: [AccountView], visible: Set<AccountID>) -> [AccountView] {
        views.compactMap { view in
            var copy = view
            copy.accountIDs = view.accountIDs.filter(visible.contains)
            return copy.accountIDs.isEmpty ? nil : copy
        }
    }

    /// Where the window goes when its view is gone: the single remaining account, or "All accounts".
    public static func fallbackScope(accountIDs: [AccountID]) -> AccountScope {
        accountIDs.count == 1 ? .account(accountIDs[0]) : .all
    }

    // MARK: JSON

    /// The saved views. Unknown or corrupt data reads as no views: it is all-or-nothing, a view never survives partly.
    public static func decode(_ data: Data?) -> [AccountView] {
        guard let data, let views = try? JSONDecoder().decode([AccountView].self, from: data) else { return [] }
        guard views.allSatisfy(isValid), Set(views.map(\.id)).count == views.count else { return [] }
        return views
    }

    public static func encode(_ views: [AccountView]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(views)
    }
}
