import Foundation
import GNCore
import Synchronization

/// Hides the accounts a Focus filter leaves out: the rail, the lists and the unified box show only the chosen accounts.
final class VisibleAccountsDataSource: MainWindowDataSource {
    private let base: any MainWindowDataSource
    private let visible = Mutex<Set<AccountID>?>(nil)

    init(_ base: any MainWindowDataSource) { self.base = base }

    func setVisible(_ accounts: Set<AccountID>?) { visible.withLock { $0 = accounts } }

    private func allows(_ id: AccountID) -> Bool { visible.withLock { $0?.contains(id) ?? true } }

    func accounts() async -> [RailAccount] { await base.accounts().filter { allows($0.id) } }
    /// The sidebar counters leave out the accounts the Focus filter hides.
    func mailboxes() async -> [MailboxItem] {
        await base.mailboxes().map { item in
            var item = item
            item.counts = item.counts.filter { allows($0.accountID) }
            return item
        }
    }
    func labels(for account: AccountID) async -> [SidebarLabel] { await base.labels(for: account) }
    func syncStatus() async -> SyncStatus { await base.syncStatus() }
    func perform(_ action: ThreadAction, on keys: [ThreadKey]) async { await base.perform(action, on: keys) }
    func updates() -> AsyncStream<DataSourceUpdate> { base.updates() }

    func threads(for query: ThreadQuery) async -> [ThreadRow] {
        if case let .account(id) = query.scope, !allows(id) { return [] }
        return await base.threads(for: query).filter { allows($0.key.accountID) }
    }
}
