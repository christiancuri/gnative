import Foundation
import GNCore
import enum GNMime.HTMLText
import GNSearch
import GNStore
import GNSync
import Synchronization

/// What to call to take an action back. Operations undo through the journal; pins flip back.
public struct UndoToken: Hashable, Sendable {
    public var id = UUID()
    public var operations: [AccountID: [Int64]]
    public var pinned: [ThreadKey]
    public var unpinned: [ThreadKey]
}

/// The main window's data, read from the store and written through each account's `AccountSync` journal.
/// Account-scoped on every path: a list of account A only ever reads A's rows, and an update names the accounts that changed.
public final class LiveMainWindowDataSource: MainWindowDataSource, Sendable {
    static let pageSize = 50

    let services: AppServices
    let store: MailStore
    let hub: UpdateHub
    let preferences: DomainPreferences
    private let limits = Mutex<[String: Int]>([:])
    private let undoStack = Mutex<UndoToken?>(nil)

    init(services: AppServices, store: MailStore, hub: UpdateHub, preferences: DomainPreferences) {
        self.services = services
        self.store = store
        self.hub = hub
        self.preferences = preferences
    }

    public func updates() -> AsyncStream<DataSourceUpdate> { hub.stream() }

    func publish(_ accounts: Set<AccountID>) { hub.publish(accounts) }
    func setLastUndo(_ token: UndoToken?) { undoStack.withLock { $0 = token } }
    func takeLastUndo() -> UndoToken? { undoStack.withLock { token in defer { token = nil }; return token } }

    // MARK: Rail, sidebar, footer

    public func accounts() async -> [RailAccount] { await services.railAccounts() }

    public func syncStatus() async -> SyncStatus { await services.aggregateStatus() }

    public func mailboxes() async -> [MailboxItem] {
        let accounts = await services.orderedAccounts()
        var items: [MailboxItem] = []
        for mailbox in SystemMailbox.allCases {
            var counts: [AccountCount] = []
            for account in accounts where mailbox.showsPerAccountCounts {
                counts.append(AccountCount(accountID: account.id, count: await count(of: mailbox, account: account.id)))
            }
            items.append(MailboxItem(mailbox: mailbox, counts: counts))
        }
        return items
    }

    private func count(of mailbox: SystemMailbox, account: AccountID) async -> Int {
        switch mailbox {
        case .inbox: (try? await store.unreadCounts(accountID: account))?[SystemLabel.inbox] ?? 0
        case .drafts: (try? await store.drafts(accountID: account))?.count ?? 0
        default: 0
        }
    }

    public func labels(for account: AccountID) async -> [SidebarLabel] {
        let unread = (try? await store.unreadCounts(accountID: account)) ?? [:]
        let user = ((try? await store.labels(accountID: account)) ?? []).filter { $0.kind == .user }.sorted { $0.name < $1.name }
        return user.map { label in
            let parts = label.name.split(separator: "/")
            return SidebarLabel(
                id: label.id, accountID: account, name: parts.last.map(String.init) ?? label.name, colorHex: label.colorBackground,
                unread: unread[label.id] ?? 0, depth: parts.count > 1 ? 1 : 0,
                isFavorite: preferences.isFavorite(label: label.id, account: account)
            )
        }
    }

    public func setFavorite(_ favorite: Bool, label: String, account: AccountID) {
        preferences.setFavorite(favorite, label: label, account: account)
        hub.publish([account])
    }

    // MARK: Lists

    public func threads(for query: ThreadQuery) async -> [ThreadRow] {
        let accounts = await scopeAccounts(query.scope)
        let pins = await pinnedKeys(accounts)
        let snoozes = await snoozeDates(accounts)
        let found: [MailThread]
        var chips = false
        if query.isSearch {
            found = await search(query, accounts: accounts)
            chips = true
        } else {
            found = await mailboxThreads(query, accounts: accounts, snoozes: snoozes)
        }
        let shown = found.filter { Self.passes($0, filter: query.filter) }
        let ends = await threadEnds(of: shown)
        let context = RowContext(query: query, pins: pins, snoozes: snoozes, chip: chips)
        let rows = shown.map { row($0, ends: ends[ThreadKey(accountID: $0.accountID, threadID: $0.id)], context: context) }
        let oldestFirst = query.sort == .oldest
        return rows.sorted { MailSelectionModel.listOrder($0, $1, oldestFirst: oldestFirst) }
    }

    private func scopeAccounts(_ scope: AccountScope) async -> [AccountID] {
        let all = await services.orderedAccounts().map(\.id)
        switch scope {
        case .all: return all
        case let .account(id): return all.contains(id) ? [id] : []
        case let .view(id):
            // The members that still exist, in rail order. An unknown view is an empty list.
            let members = Set(preferences.views.view(id)?.accountIDs ?? [])
            return all.filter { members.contains($0) }
        }
    }

    private func limit(for query: ThreadQuery) -> Int {
        limits.withLock { $0[Self.limitKey(query)] ?? Self.pageSize }
    }

    private static func limitKey(_ query: ThreadQuery) -> String { "\(query.scope)|\(query.mailbox)" }

    private func mailboxThreads(_ query: ThreadQuery, accounts: [AccountID], snoozes: [ThreadKey: Date]) async -> [MailThread] {
        let limit = limit(for: query)
        guard !accounts.isEmpty else { return [] }
        switch query.mailbox {
        case let .label(account, labelID):
            guard accounts.contains(account) else { return [] }
            return (try? await store.threads(in: .label(account, labelID), limit: limit).threads) ?? []
        case let .system(mailbox):
            if mailbox == .snoozed { return await snoozedThreads(snoozes) }
            if let labelID = MailboxLabels.labelID(of: mailbox) {
                // One query over every account in scope: the unified mailbox receives all of them.
                let target: Mailbox = accounts.count == 1 ? .label(accounts[0], labelID) : .unified(accounts: accounts, labelID: labelID)
                return (try? await store.threads(in: target, limit: limit).threads) ?? []
            }
            var merged: [MailThread] = []
            for account in accounts { merged += (try? await store.threads(in: .allMail(account), limit: limit).threads) ?? [] }
            return merged
        }
    }

    private func snoozedThreads(_ snoozes: [ThreadKey: Date]) async -> [MailThread] {
        var found: [MailThread] = []
        for key in snoozes.keys {
            if let thread = try? await store.thread(accountID: key.accountID, id: key.threadID) { found.append(thread) }
        }
        return found
    }

    private func search(_ query: ThreadQuery, accounts: [AccountID]) async -> [MailThread] {
        let selection: AccountSelection
        switch query.scope {
        case .all: selection = .all
        case let .account(id): selection = .account(id)
        case .view: selection = .accounts(Set(accounts))
        }
        let mailbox: SearchMailbox = query.searchScope == .inbox ? .inbox : .allMail
        let outcome = try? await services.searchService().search(query.search, scope: SearchScope(mailbox: mailbox, accounts: selection))
        return (outcome?.results.map(\.thread) ?? []).filter { accounts.contains($0.accountID) }
    }

    static func passes(_ thread: MailThread, filter: ListFilter) -> Bool {
        switch filter {
        case .all: true
        case .unread: thread.isUnread
        case .starred: thread.labelIDs.contains(SystemLabel.starred)
        case .hasFiles: thread.hasAttachments
        }
    }

    /// The list is being scrolled: the background prefetch makes room.
    public func noteListActivity() async {
        await services.noteUserActivity()
    }

    /// A mailbox or label was opened: fetches the first page of each account in scope that never read it. Returns whether anything came.
    @discardableResult
    public func openMailbox(for query: ThreadQuery) async -> Bool {
        guard !query.isSearch, let labelID = Self.labelID(of: query.mailbox) else { return false }
        var changed = false
        for account in await scopeAccounts(query.scope) {
            if let page = try? await services.sync(for: account)?.openMailbox(labelID), !page.threadIDs.isEmpty {
                changed = true
                hub.publish([account])
            }
        }
        return changed
    }

    /// Asks for one more page: raises this list's limit and, when the store has run out, downloads the next page of the mailbox
    /// for each account in scope. Returns whether there may be more.
    @discardableResult
    public func loadMore(for query: ThreadQuery) async -> Bool {
        let key = Self.limitKey(query)
        let newLimit = limits.withLock { limits in
            let next = (limits[key] ?? Self.pageSize) + Self.pageSize
            limits[key] = next
            return next
        }
        guard !query.isSearch else { return false }
        let accounts = await scopeAccounts(query.scope)
        var more = false
        for account in accounts {
            guard let labelID = Self.labelID(of: query.mailbox) else { continue }
            let local = (try? await store.threads(in: Self.storeMailbox(account, labelID), limit: newLimit).threads.count) ?? 0
            if local >= newLimit { more = true; continue }
            if let page = try? await services.sync(for: account)?.loadMore(mailbox: labelID) {
                more = more || page.hasMore
                // An exhausted mailbox loads nothing: no update, or the list would reload for nothing every time it is scrolled to the end.
                if !page.threadIDs.isEmpty { hub.publish([account]) }
            } else {
                more = true
            }
        }
        return more
    }

    /// Where the store lists `labelID` (All Mail is every thread).
    static func storeMailbox(_ account: AccountID, _ labelID: String) -> Mailbox {
        labelID == SyntheticMailbox.allMail ? .allMail(account) : .label(account, labelID)
    }

    /// The key a mailbox is paged under: its Gmail label, or the synthetic key of All Mail. Snoozed is local and has none.
    static func labelID(of mailbox: MailboxSelection) -> String? {
        switch mailbox {
        case .system(.allMail): SyntheticMailbox.allMail
        case let .system(system): MailboxLabels.labelID(of: system)
        case let .label(_, id): id
        }
    }

    // MARK: Rows

    private func pinnedKeys(_ accounts: [AccountID]) async -> Set<ThreadKey> {
        var keys = Set<ThreadKey>()
        for account in accounts {
            for pin in (try? await store.pins(accountID: account)) ?? [] { keys.insert(ThreadKey(accountID: account, threadID: pin.threadID)) }
        }
        return keys
    }

    private func snoozeDates(_ accounts: [AccountID]) async -> [ThreadKey: Date] {
        var dates: [ThreadKey: Date] = [:]
        for account in accounts {
            for snooze in (try? await store.snoozes(accountID: account)) ?? [] {
                dates[ThreadKey(accountID: account, threadID: snooze.threadID)] = snooze.until
            }
        }
        return dates
    }

    /// The newest message's sender and recipient of each thread, one query per account.
    private func threadEnds(of threads: [MailThread]) async -> [ThreadKey: ThreadEnds] {
        var byAccount: [AccountID: [String]] = [:]
        for thread in threads { byAccount[thread.accountID, default: []].append(thread.id) }
        var result: [ThreadKey: ThreadEnds] = [:]
        for (account, ids) in byAccount {
            for (id, ends) in (try? await store.threadEnds(accountID: account, threadIDs: ids)) ?? [:] {
                result[ThreadKey(accountID: account, threadID: id)] = ends
            }
        }
        return result
    }

    /// What every row of one list shares.
    private struct RowContext {
        var query: ThreadQuery
        var pins: Set<ThreadKey>
        var snoozes: [ThreadKey: Date]
        var chip: Bool
    }

    private func row(_ thread: MailThread, ends: ThreadEnds?, context: RowContext) -> ThreadRow {
        let (query, pins, snoozes, chip) = (context.query, context.pins, context.snoozes, context.chip)
        let key = ThreadKey(accountID: thread.accountID, threadID: thread.id)
        let isDraft = thread.labelIDs.contains(SystemLabel.draft)
        let showsRecipient = isDraft || (Self.labelID(of: query.mailbox) == SystemLabel.sent)
        let person = showsRecipient ? ends?.firstRecipient : (ends?.from ?? thread.participants.first)
        return ThreadRow(
            key: key,
            senderName: person.map { $0.name ?? $0.email } ?? "",
            subject: thread.subject,
            snippet: HTMLText.decodeSnippet(thread.snippet),
            date: thread.lastDate,
            messageCount: thread.messageCount,
            hasAttachment: thread.hasAttachments,
            isUnread: thread.isUnread,
            isStarred: thread.labelIDs.contains(SystemLabel.starred),
            isPinned: pins.contains(key),
            snoozedUntil: snoozes[key],
            isDraft: isDraft,
            mailboxChip: chip ? Self.chip(for: thread) : nil
        )
    }

    private static func chip(for thread: MailThread) -> String? {
        let order: [(String, String)] = [(SystemLabel.inbox, "Inbox"), (SystemLabel.sent, "Sent"), (SystemLabel.draft, "Drafts"),
                                         (SystemLabel.trash, "Trash"), (SystemLabel.spam, "Spam")]
        return order.first { thread.labelIDs.contains($0.0) }?.1 ?? "All Mail"
    }
}
