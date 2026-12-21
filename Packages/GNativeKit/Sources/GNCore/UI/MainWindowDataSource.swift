import Foundation

/// What changed in the data source: the accounts whose data moved.
public struct DataSourceUpdate: Hashable, Sendable {
    public var changedAccounts: Set<AccountID>

    public init(changedAccounts: Set<AccountID>) {
        self.changedAccounts = changedAccounts
    }
}

/// Data the main window needs. SW-31 drives it with fixtures; SW-33 binds it to GNStore and GNSync.
public protocol MainWindowDataSource: Sendable {
    func accounts() async -> [RailAccount]
    func mailboxes() async -> [MailboxItem]
    func labels(for account: AccountID) async -> [SidebarLabel]
    func threads(for query: ThreadQuery) async -> [ThreadRow]
    func syncStatus() async -> SyncStatus
    func perform(_ action: ThreadAction, on keys: [ThreadKey]) async
    /// Emits whenever data of some accounts changed.
    func updates() -> AsyncStream<DataSourceUpdate>
}
