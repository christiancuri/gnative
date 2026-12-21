import Foundation
import GNCore
import GRDB

/// Who wrote and who received the newest message of a thread: what a list row shows, without loading the thread's messages.
public struct ThreadEnds: Hashable, Sendable {
    public var from: EmailAddress?
    public var firstRecipient: EmailAddress?
}

extension MailStore {
    // MARK: Mailbox lists

    /// The sender and first recipient of the newest message of each thread, in one query per 500 threads (a list of 1 000 rows used
    /// to read each thread's messages one by one). Threads that are not in the store are left out.
    public func threadEnds(accountID: AccountID, threadIDs: [String]) async throws -> [String: ThreadEnds] {
        try await writer.read { db in
            var found: [String: ThreadEnds] = [:]
            for start in stride(from: 0, to: threadIDs.count, by: 500) {
                let chunk = Array(threadIDs[start..<min(start + 500, threadIDs.count)])
                let rows = try Row.fetchAll(
                    db,
                    sql: """
                    SELECT t.id AS thread_id, m.from_name AS from_name, m.from_email AS from_email, m.to_json AS to_json
                    FROM threads t JOIN messages m ON m.pk = (
                        SELECT m2.pk FROM messages m2 WHERE m2.thread_pk = t.pk ORDER BY m2.internal_date DESC, m2.pk DESC LIMIT 1
                    )
                    WHERE t.account_id = ? AND t.id IN (\(databaseQuestionMarks(count: chunk.count)))
                    """,
                    arguments: StatementArguments([accountID.rawValue] + chunk)
                )
                for row in rows {
                    let fromEmail: String? = row["from_email"]
                    let recipients = Self.decode([EmailAddress].self, from: row["to_json"], default: [])
                    found[row["thread_id"]] = ThreadEnds(
                        from: fromEmail.map { EmailAddress(name: row["from_name"], email: $0) }, firstRecipient: recipients.first
                    )
                }
            }
            return found
        }
    }

    private static let threadColumns = """
    t.pk AS pk, t.id AS id, t.account_id AS account_id, t.history_id AS history_id, t.subject AS subject, t.snippet AS snippet,
    t.first_date AS first_date, t.last_date AS last_date, t.message_count AS message_count,
    t.participants_json AS participants_json, t.has_attachments AS has_attachments,
    (SELECT message_count FROM thread_labels u WHERE u.thread_pk = t.pk AND u.label_id = 'UNREAD') AS unread,
    (SELECT group_concat(label_id, char(31)) FROM thread_labels l WHERE l.thread_pk = t.pk) AS labels
    """

    /// One page of a mailbox, newest first. Pass the previous page's `nextCursor` to continue.
    public func threads(in mailbox: Mailbox, limit: Int = 50, after cursor: MailboxCursor? = nil) async throws -> ThreadPage {
        try await writer.read { db in try Self.fetchPage(db, mailbox: mailbox, limit: limit, after: cursor) }
    }

    static func fetchPage(_ db: Database, mailbox: Mailbox, limit: Int, after cursor: MailboxCursor?) throws -> ThreadPage {
        var arguments: [(any DatabaseValueConvertible)?] = []
        let source: String
        let sortColumn: String
        let sortPK: String
        let accountsIn: [AccountID]
        var extraCondition: String?
        switch mailbox {
        case let .label(account, label):
            accountsIn = [account]
            source = "thread_labels tl JOIN threads t ON t.pk = tl.thread_pk"
            sortColumn = "tl.last_date"
            sortPK = "tl.thread_pk"
            arguments = [label]
        case let .unified(accounts, label):
            accountsIn = accounts
            source = "thread_labels tl JOIN threads t ON t.pk = tl.thread_pk"
            sortColumn = "tl.last_date"
            sortPK = "tl.thread_pk"
            arguments = [label]
        case let .allMail(account):
            accountsIn = [account]
            source = "threads t"
            sortColumn = "t.last_date"
            sortPK = "t.pk"
            // Gmail's All Mail leaves Spam and Trash out.
            extraCondition = "NOT EXISTS (SELECT 1 FROM thread_labels x WHERE x.thread_pk = t.pk AND x.label_id IN ('TRASH', 'SPAM'))"
        }
        guard !accountsIn.isEmpty, limit > 0 else { return ThreadPage(threads: [], nextCursor: nil) }
        let accountColumn = source.hasPrefix("thread_labels") ? "tl.account_id" : "t.account_id"
        var conditions = ["\(accountColumn) IN (\(databaseQuestionMarks(count: accountsIn.count)))"]
        var all: [(any DatabaseValueConvertible)?] = accountsIn.map(\.rawValue)
        if source.hasPrefix("thread_labels") {
            conditions.append("tl.label_id = ?")
            all.append(contentsOf: arguments)
        }
        if let extraCondition { conditions.append(extraCondition) }
        if let cursor {
            conditions.append("(\(sortColumn), \(sortPK)) < (?, ?)")
            all.append(ms(cursor.date))
            all.append(cursor.rowID)
        }
        all.append(limit)
        let sql = """
        SELECT \(threadColumns), \(sortColumn) AS sort_date FROM \(source)
        WHERE \(conditions.joined(separator: " AND "))
        ORDER BY \(sortColumn) DESC, \(sortPK) DESC LIMIT ?
        """
        let rows = try Row.fetchAll(db, sql: sql, arguments: makeArguments(all))
        let threads = rows.map(thread(from:))
        var next: MailboxCursor?
        if rows.count == limit, let last = rows.last {
            next = MailboxCursor(date: date(last["sort_date"]), rowID: last["pk"])
        }
        return ThreadPage(threads: threads, nextCursor: next)
    }

    static func fetchThread(_ db: Database, accountID: AccountID, id: String) throws -> MailThread? {
        try Row.fetchOne(
            db,
            sql: "SELECT \(threadColumns) FROM threads t WHERE t.account_id = ? AND t.id = ?",
            arguments: [accountID.rawValue, id]
        ).map(thread(from:))
    }

    private static func thread(from row: Row) -> MailThread {
        let history: Int64? = row["history_id"]
        let labels: String? = row["labels"]
        let unread: Int? = row["unread"]
        return MailThread(
            id: row["id"],
            accountID: AccountID(row["account_id"] as String),
            historyID: history.map { UInt64(bitPattern: $0) },
            subject: row["subject"],
            snippet: row["snippet"],
            firstDate: date(row["first_date"]),
            lastDate: date(row["last_date"]),
            messageCount: row["message_count"],
            participants: decode([EmailAddress].self, from: row["participants_json"], default: []),
            hasAttachments: row["has_attachments"],
            unreadCount: unread ?? 0,
            labelIDs: (labels?.split(separator: "\u{1F}").map(String.init) ?? []).sorted()
        )
    }

    // MARK: Counters

    /// Threads with unread messages, per label of the account.
    public func unreadCounts(accountID: AccountID) async throws -> [String: Int] {
        try await writer.read { db in try Self.fetchUnreadCounts(db, accountID: accountID) }
    }

    /// Threads with unread messages in `labelID`, summed over `accounts` (a unified mailbox badge).
    public func unreadCount(accounts: [AccountID], labelID: String) async throws -> Int {
        try await writer.read { db in try Self.fetchUnreadCount(db, accounts: accounts, labelID: labelID) }
    }

    /// Unread thread count of `labelID` for each account (the account bar badges).
    public func unreadCountsByAccount(labelID: String) async throws -> [AccountID: Int] {
        try await writer.read { db in try Self.fetchUnreadByAccount(db, labelID: labelID) }
    }

    static func fetchUnreadCounts(_ db: Database, accountID: AccountID) throws -> [String: Int] {
        let rows = try Row.fetchAll(
            db,
            sql: "SELECT label_id, COUNT(*) AS n FROM thread_labels WHERE account_id = ? AND unread_count > 0 GROUP BY label_id",
            arguments: [accountID.rawValue]
        )
        return Dictionary(uniqueKeysWithValues: rows.map { ($0["label_id"] as String, $0["n"] as Int) })
    }

    static func fetchUnreadCount(_ db: Database, accounts: [AccountID], labelID: String) throws -> Int {
        guard !accounts.isEmpty else { return 0 }
        var arguments: [(any DatabaseValueConvertible)?] = [labelID]
        arguments.append(contentsOf: accounts.map(\.rawValue))
        return try Int.fetchOne(
            db,
            sql: """
            SELECT COUNT(*) FROM thread_labels
            WHERE label_id = ? AND unread_count > 0 AND account_id IN (\(databaseQuestionMarks(count: accounts.count)))
            """,
            arguments: makeArguments(arguments)
        ) ?? 0
    }

    static func fetchUnreadByAccount(_ db: Database, labelID: String) throws -> [AccountID: Int] {
        let rows = try Row.fetchAll(
            db,
            sql: "SELECT account_id, COUNT(*) AS n FROM thread_labels WHERE label_id = ? AND unread_count > 0 GROUP BY account_id",
            arguments: [labelID]
        )
        return Dictionary(uniqueKeysWithValues: rows.map { (AccountID($0["account_id"] as String), $0["n"] as Int) })
    }

    // MARK: Observation

    /// The first `limit` threads of a mailbox, re-emitted when they change. A change that leaves this list's
    /// value untouched (for instance, mail of another account) does not emit.
    public func observeThreads(in mailbox: Mailbox, limit: Int = 50) -> AsyncThrowingStream<[MailThread], any Error> {
        values { db in try Self.fetchPage(db, mailbox: mailbox, limit: limit, after: nil).threads }
    }

    public func observeUnreadCounts(accountID: AccountID) -> AsyncThrowingStream<[String: Int], any Error> {
        values { db in try Self.fetchUnreadCounts(db, accountID: accountID) }
    }

    public func observeUnreadCount(accounts: [AccountID], labelID: String) -> AsyncThrowingStream<Int, any Error> {
        values { db in try Self.fetchUnreadCount(db, accounts: accounts, labelID: labelID) }
    }

    public func observeAccounts() -> AsyncThrowingStream<[Account], any Error> {
        values { db in try Row.fetchAll(db, sql: "SELECT * FROM accounts ORDER BY position, created_at, id").map(Self.account(from:)) }
    }

    func values<T: Sendable & Equatable>(_ fetch: @escaping @Sendable (Database) throws -> T) -> AsyncThrowingStream<T, any Error> {
        let observation = ValueObservation.tracking(fetch).removeDuplicates()
        let writer = self.writer
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await value in observation.values(in: writer) { continuation.yield(value) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
