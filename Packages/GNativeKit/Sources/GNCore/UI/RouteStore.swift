import Foundation

/// Where the user was in one rail entry (an account, or the unified "All accounts" view): mailbox or label, the open conversation,
/// the list filter and sort, and the search text. All by stable ids, so a refresh never moves it.
public struct AccountRoute: Hashable, Sendable, Codable {
    public enum Mailbox: Hashable, Sendable, Codable {
        case system(SystemMailbox)
        /// A label of an account (the account is the route's own, or the owner of the label in the unified view).
        case label(account: AccountID, id: String)

        public init(_ selection: MailboxSelection) {
            switch selection {
            case let .system(mailbox): self = .system(mailbox)
            case let .label(account, id): self = .label(account: account, id: id)
            }
        }

        public var selection: MailboxSelection {
            switch self {
            case let .system(mailbox): .system(mailbox)
            case let .label(account, id): .label(account, id)
            }
        }
    }

    public var mailbox: Mailbox
    public var thread: ThreadKey?
    public var filter: ListFilter
    public var sort: ListSort
    public var search: String

    public init(
        mailbox: MailboxSelection = .system(.inbox), thread: ThreadKey? = nil, filter: ListFilter = .all, sort: ListSort = .newest, search: String = ""
    ) {
        self.mailbox = Mailbox(mailbox)
        self.thread = thread
        self.filter = filter
        self.sort = sort
        self.search = search
    }

    /// The first visit to an entry: Inbox, nothing selected.
    public static let inbox = AccountRoute()
}

/// The route of every rail entry and which one was active. Pure value: the window model keeps one, saves it in the preferences
/// (`gn.pref.routes`, small JSON) and restores from it.
public struct RouteStore: Hashable, Sendable, Codable {
    public static let defaultsKey = "gn.pref.routes"
    private static let allKey = "all"

    private var routes: [String: AccountRoute] = [:]
    private var activeKey: String?

    public init() {}

    private static let viewPrefix = "view:"

    private static func key(_ scope: AccountScope) -> String {
        switch scope {
        case .all: allKey
        case let .account(id): id.rawValue
        case let .view(id): viewPrefix + id.rawValue
        }
    }

    /// The saved route of `scope`, or Inbox on a first visit.
    public func route(for scope: AccountScope) -> AccountRoute { routes[Self.key(scope)] ?? .inbox }

    public mutating func save(_ route: AccountRoute, for scope: AccountScope) {
        routes[Self.key(scope)] = route
    }

    /// The entry the user was on when the app last ran.
    public var activeScope: AccountScope? {
        guard let activeKey else { return nil }
        if activeKey == Self.allKey { return .all }
        if activeKey.hasPrefix(Self.viewPrefix) { return .view(AccountViewID(String(activeKey.dropFirst(Self.viewPrefix.count)))) }
        return .account(AccountID(activeKey))
    }

    public mutating func setActive(_ scope: AccountScope) { activeKey = Self.key(scope) }

    /// Drops the routes of accounts and views that are gone (and the active entry if it was one of them).
    public mutating func prune(keeping accounts: [AccountID], views: [AccountViewID]) {
        let live = Set(accounts.map(\.rawValue)).union(views.map { Self.viewPrefix + $0.rawValue }).union([Self.allKey])
        routes = routes.filter { live.contains($0.key) }
        if let activeKey, !live.contains(activeKey) { self.activeKey = nil }
    }

    /// `route` with a deleted label replaced by Inbox. `labelExists` answers for an account and a label id.
    public func validated(_ route: AccountRoute, labelExists: (AccountID, String) -> Bool) -> AccountRoute {
        guard case let .label(account, id) = route.mailbox, !labelExists(account, id) else { return route }
        var fixed = route
        fixed.mailbox = AccountRoute.Mailbox(.system(.inbox))
        fixed.thread = nil
        return fixed
    }

    // MARK: Persistence

    public init(data: Data?) {
        guard let data, let decoded = try? JSONDecoder().decode(Self.self, from: data) else { return }
        self = decoded
    }

    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }
}
