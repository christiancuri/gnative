import AppIntents
import Foundation
import GNCore

/// An account the Focus filter can pick.
struct FocusAccountEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Account"
    static let defaultQuery = FocusAccountQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

/// The accounts the system offers while the user sets the filter up. The app keeps the list in step with its accounts.
struct FocusAccountQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [FocusAccountEntity] {
        FocusAccountDirectory.accounts.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [FocusAccountEntity] { FocusAccountDirectory.accounts }
}

/// "Filter Accounts": while the Focus is on, the window and the notifications show only the chosen accounts.
/// No account chosen means the Focus does not filter.
struct FilterAccountsIntent: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Filter Accounts"
    static let description = IntentDescription("Shows only the chosen accounts, and notifies only for them, while this Focus is on.")

    @Parameter(title: "Accounts")
    var accounts: [FocusAccountEntity]?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "Filter Accounts") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let chosen: [AccountID] = (accounts ?? []).map { AccountID($0.id) }
        FocusFilterBridge.apply(chosen.isEmpty ? nil : Set(chosen))
        return .result()
    }
}

/// The accounts offered to the filter, kept in the app's own defaults (names the user gave their accounts; they stay on this Mac).
enum FocusAccountDirectory {
    private static let key = "gn.focus.accounts"

    static var accounts: [FocusAccountEntity] {
        let stored = UserDefaults.standard.array(forKey: key) as? [[String: String]] ?? []
        return stored.compactMap { item in
            guard let id = item["id"], let name = item["name"] else { return nil }
            return FocusAccountEntity(id: id, name: name)
        }
    }

    static func update(_ accounts: [RailAccount]) {
        let items: [[String: String]] = accounts.map { account in ["id": account.id.rawValue, "name": account.name] }
        UserDefaults.standard.set(items, forKey: key)
    }
}

/// From the intent (which the system creates, not the app) to the app. A filter that arrives before the app listens (the Focus turned on
/// with gnative closed) waits and is delivered once.
@MainActor
enum FocusFilterBridge {
    private static var handler: (@MainActor (Set<AccountID>?) -> Void)?
    private static var pending: Set<AccountID>??

    static func install(_ newHandler: @escaping @MainActor (Set<AccountID>?) -> Void) {
        handler = newHandler
        if let waiting = pending {
            pending = nil
            newHandler(waiting)
        }
    }

    static func apply(_ visible: Set<AccountID>?) {
        guard let handler else {
            pending = .some(visible)
            return
        }
        handler(visible)
    }
}
