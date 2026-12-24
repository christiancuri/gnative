import Foundation
import GNAppCore
import GNCore

extension AccountViewStore {
    /// A store over a fresh, empty defaults suite (fixtures, captures and previews).
    static func fixture() -> AccountViewStore {
        let suite = "gn.fixture.views.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return AccountViewStore(defaults: defaults)
    }
}

/// In-memory fictional mailbox for the main window (SW-31). People, companies and addresses are made up;
/// `.example` is a reserved domain. SW-33 replaces this with GNStore and GNSync.
actor FixtureDataSource: MainWindowDataSource {
    enum Scenario {
        case normal
        case offline
        case manyAccounts
        case empty
    }

    static let personal = AccountID("fixture-personal")
    static let nodo = AccountID("fixture-nodo")
    static let atelier = AccountID("fixture-atelier")

    /// Fixed "now" (Friday, Dec 18 2026, 10:00 UTC) so every capture looks the same.
    static let now = Date(timeIntervalSince1970: 1_797_588_000)

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.firstWeekday = 2
        return calendar
    }

    struct Record {
        var row: ThreadRow
        var boxes: Set<SystemMailbox>
        var labelIDs: Set<String> = []
        var isImportant = false
    }

    private let scenario: Scenario
    private var records: [Record]
    private let accountList: [RailAccount]
    private let labelList: [AccountID: [SidebarLabel]]
    /// The saved views of the fixtures, over throwaway defaults: a view created in a capture never reaches the real preferences.
    nonisolated let viewStore: AccountViewStore
    nonisolated let stream: AsyncStream<DataSourceUpdate>
    private nonisolated let continuation: AsyncStream<DataSourceUpdate>.Continuation

    init(scenario: Scenario = .normal, viewStore: AccountViewStore = AccountViewStore.fixture()) {
        self.scenario = scenario
        self.viewStore = viewStore
        var made = FixtureData.accounts(for: scenario)
        let limit = scenario == .manyAccounts ? made.count : 3
        made = Array(made.prefix(limit))
        accountList = made
        records = scenario == .empty ? [] : FixtureData.records()
        labelList = FixtureData.labels()
        (stream, continuation) = AsyncStream.makeStream(of: DataSourceUpdate.self)
    }

    nonisolated func updates() -> AsyncStream<DataSourceUpdate> { stream }

    func accounts() async -> [RailAccount] {
        accountList.map { account in
            var copy = account
            if scenario != .manyAccounts {
                copy.unread = unreadInbox(account.id)
                if scenario == .offline { copy.connection = .offline }
            }
            return copy
        }
    }

    func mailboxes() async -> [MailboxItem] {
        let ids = accountList.map(\.id)
        return SystemMailbox.allCases.map { box in
            MailboxItem(mailbox: box, counts: ids.map { AccountCount(accountID: $0, count: count(box, account: $0)) })
        }
    }

    func labels(for account: AccountID) async -> [SidebarLabel] {
        (labelList[account] ?? []).map { label in
            var copy = label
            copy.unread = records.filter { $0.row.key.accountID == account && $0.labelIDs.contains(label.id) && $0.row.isUnread }.count
            return copy
        }
    }

    func threads(for query: ThreadQuery) async -> [ThreadRow] {
        let text = query.search.trimmingCharacters(in: .whitespaces).lowercased()
        let names = Dictionary(uniqueKeysWithValues: (labelList.values.flatMap { $0 }).map { ($0.accountID.rawValue + "/" + $0.id, $0.name) })
        var rows: [ThreadRow] = []
        let views = viewStore.views
        for record in records where query.scope.includes(record.row.key.accountID, views: views) {
            var row = record.row
            if query.isSearch {
                guard matches(record, text: text, scope: query.searchScope) else { continue }
                row.mailboxChip = chip(for: record, names: names)
            } else {
                guard belongs(record, to: query.mailbox) else { continue }
                switch query.filter {
                case .all: break
                case .unread where !row.isUnread: continue
                case .starred where !row.isStarred: continue
                case .hasFiles where !row.hasAttachment: continue
                default: break
                }
            }
            rows.append(row)
        }
        let oldest = query.sort == .oldest
        return rows.sorted { MailSelectionModel.listOrder($0, $1, oldestFirst: oldest) }
    }

    func syncStatus() async -> SyncStatus {
        switch scenario {
        case .offline: .offline(lastSynced: FixtureData.date(daysAgo: 0, hour: 9, minute: 14))
        case .manyAccounts: .syncing(done: 120, total: 500)
        default: .synced(at: Self.now)
        }
    }

    func perform(_ action: ThreadAction, on keys: [ThreadKey]) async {
        let wanted = Set(keys)
        for index in records.indices where wanted.contains(records[index].row.key) {
            switch action {
            case .archive: records[index].boxes.remove(.inbox)
            case .trash: records[index].boxes = [.trash]
            case .reportSpam: records[index].boxes = [.spam]
            case let .snooze(until): records[index].row.snoozedUntil = until; records[index].boxes.remove(.inbox); records[index].boxes.insert(.snoozed)
            case .unsnooze: records[index].row.snoozedUntil = nil; records[index].boxes.remove(.snoozed); records[index].boxes.insert(.inbox)
            case .restoreToInbox: records[index].boxes.remove(.trash); records[index].boxes.remove(.spam); records[index].boxes.insert(.inbox)
            case .markRead: records[index].row.isUnread = false
            case .markUnread: records[index].row.isUnread = true
            case .star: records[index].row.isStarred = true; records[index].boxes.insert(.starred)
            case .unstar: records[index].row.isStarred = false; records[index].boxes.remove(.starred)
            case .pin: records[index].row.isPinned = true
            case .unpin: records[index].row.isPinned = false
            }
        }
        continuation.yield(DataSourceUpdate(changedAccounts: Set(keys.map(\.accountID))))
    }

    // MARK: Helpers

    private func unreadInbox(_ account: AccountID) -> Int {
        records.filter { $0.row.key.accountID == account && $0.boxes.contains(.inbox) && $0.row.isUnread }.count
    }

    private func count(_ box: SystemMailbox, account: AccountID) -> Int {
        let mine = records.filter { $0.row.key.accountID == account && $0.boxes.contains(box) }
        switch box {
        case .inbox: return mine.filter(\.row.isUnread).count
        case .spam: return mine.count
        case .starred, .snoozed, .drafts: return mine.count
        default: return 0
        }
    }

    private func belongs(_ record: Record, to mailbox: MailboxSelection) -> Bool {
        switch mailbox {
        case let .system(box):
            if box == .allMail { return !record.boxes.contains(.spam) && !record.boxes.contains(.trash) }
            return record.boxes.contains(box)
        case let .label(account, labelID):
            return record.row.key.accountID == account && record.labelIDs.contains(labelID)
        }
    }

    private func matches(_ record: Record, text: String, scope: SearchMailboxScope) -> Bool {
        if scope == .inbox, !record.boxes.contains(.inbox) { return false }
        if record.boxes.contains(.trash) || record.boxes.contains(.spam) { return false }
        let haystack = (record.row.senderName + " " + record.row.subject + " " + record.row.snippet).lowercased()
        return text.split(separator: " ").allSatisfy { token in
            if token == "is:important" { return record.isImportant }
            if token == "has:attachment" { return record.row.hasAttachment }
            if token.hasPrefix("from:") { return record.row.senderName.lowercased().contains(token.dropFirst(5)) }
            if token.hasPrefix("label:") { return record.labelIDs.contains { $0.contains(token.dropFirst(6).replacingOccurrences(of: "-", with: "")) } }
            return haystack.contains(token)
        }
    }

    private func chip(for record: Record, names: [String: String]) -> String? {
        if record.boxes.contains(.inbox) { return "Inbox" }
        if record.boxes.contains(.sent) { return "Sent" }
        if let label = record.labelIDs.sorted().first, let name = names[record.row.key.accountID.rawValue + "/" + label] { return name }
        return "All Mail"
    }
}
