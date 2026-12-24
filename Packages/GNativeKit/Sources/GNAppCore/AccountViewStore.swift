import Foundation
import GNCore
import Synchronization

/// The saved views (`gn.pref.views`): a JSON array of `AccountView` in rail order.
///
/// Reading never writes. Unknown or corrupt data reads as no views (all or nothing, see `AccountViewRules.decode`); the next change
/// saves the complete new list over it, never a half-read one. Every change is validated by `AccountViewRules`.
public final class AccountViewStore: Sendable {
    public static let defaultsKey = "gn.pref.views"

    // UserDefaults is documented as thread-safe but is not marked Sendable in this SDK, hence the opt-out (same as DomainPreferences).
    private nonisolated(unsafe) let defaults: UserDefaults
    /// Serialises read-modify-write cycles.
    private let lock = Mutex<Void>(())

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// The saved views, in rail order.
    public var views: [AccountView] { AccountViewRules.decode(defaults.data(forKey: Self.defaultsKey)) }

    public func view(_ id: AccountViewID) -> AccountView? { views.first { $0.id == id } }

    /// Creates a view. `railOrder` is the accounts of the window in rail order: members must be in it and are saved in that order.
    @discardableResult
    public func create(name: String, accountIDs: [AccountID], railOrder: [AccountID]) throws -> AccountView {
        let name = try AccountViewRules.validatedName(name)
        let members = try AccountViewRules.normalizedMembers(accountIDs, railOrder: railOrder)
        let view = AccountView(name: name, accountIDs: members)
        lock.withLock { _ in save(views + [view]) }
        GNLog.ui.info("view created, members \(members.count, privacy: .public)")
        return view
    }

    /// Renames a view and/or changes its members.
    @discardableResult
    public func update(_ id: AccountViewID, name: String, accountIDs: [AccountID], railOrder: [AccountID]) throws -> AccountView {
        let name = try AccountViewRules.validatedName(name)
        let members = try AccountViewRules.normalizedMembers(accountIDs, railOrder: railOrder)
        return try lock.withLock { _ in
            var all = views
            guard let index = all.firstIndex(where: { $0.id == id }) else { throw AccountViewError.unknownView }
            all[index].name = name
            all[index].accountIDs = members
            save(all)
            GNLog.ui.info("view updated, members \(members.count, privacy: .public)")
            return all[index]
        }
    }

    /// Deletes a view (no mail is touched). Returns whether it existed.
    @discardableResult
    public func delete(_ id: AccountViewID) -> Bool {
        lock.withLock { _ in
            var all = views
            guard all.contains(where: { $0.id == id }) else { return false }
            all.removeAll { $0.id == id }
            save(all)
            GNLog.ui.info("view deleted")
            return true
        }
    }

    /// Moves a view to `index` among the views (clamped).
    public func move(_ id: AccountViewID, to index: Int) throws {
        try lock.withLock { _ in
            var all = views
            guard let from = all.firstIndex(where: { $0.id == id }) else { throw AccountViewError.unknownView }
            let view = all.remove(at: from)
            all.insert(view, at: min(max(index, 0), all.count))
            save(all)
        }
    }

    /// Saves a new order. `ids` must be exactly the existing views.
    public func reorder(_ ids: [AccountViewID]) throws {
        try lock.withLock { _ in
            let all = views
            guard ids.count == all.count, Set(ids) == Set(all.map(\.id)) else { throw AccountViewError.invalidOrder }
            save(ids.compactMap { id in all.first { $0.id == id } })
        }
    }

    /// Removes from every view the accounts not in `accounts`; a view left with fewer than two is deleted. Returns the deleted ones.
    @discardableResult
    public func prune(keeping accounts: [AccountID]) -> [AccountViewID] {
        lock.withLock { _ in
            let result = AccountViewRules.prune(views, keeping: accounts)
            guard result.changed else { return [] }
            save(result.views)
            GNLog.ui.info("views pruned, deleted \(result.deleted.count, privacy: .public)")
            return result.deleted
        }
    }

    private func save(_ views: [AccountView]) {
        guard let data = AccountViewRules.encode(views) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
