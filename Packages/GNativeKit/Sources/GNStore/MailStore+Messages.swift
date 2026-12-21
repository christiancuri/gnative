import Foundation
import GNCore
import GRDB

extension MailStore {
    // MARK: Upsert

    /// Stores a thread as the sync read it: upserts every message (labels and attachments included), and, when
    /// `replacing` is true, deletes local messages of that thread that `messages` no longer lists.
    public func upsertThread(
        accountID: AccountID,
        threadID: String,
        historyID: UInt64? = nil,
        messages: [Message],
        replacing: Bool = true
    ) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, accountID)
            let pk = try Self.ensureThread(db, accountID: accountID, threadID: threadID, historyID: historyID)
            var touched: Set<Int64> = [pk]
            for message in messages {
                guard message.accountID == accountID, message.threadID == threadID else {
                    throw StoreError.invalidState("message \(message.id) does not belong to thread \(threadID) of this account")
                }
                if let moved = try Self.storeMessage(db, message: message, threadPK: pk), moved != pk { touched.insert(moved) }
            }
            if replacing {
                let keep = Set(messages.map(\.id))
                let existing = try String.fetchAll(db, sql: "SELECT id FROM messages WHERE thread_pk = ?", arguments: [pk])
                for id in existing where !keep.contains(id) {
                    try db.execute(sql: "DELETE FROM messages WHERE account_id = ? AND id = ?", arguments: [accountID.rawValue, id])
                }
            }
            for thread in touched { try Self.refreshThread(db, pk: thread) }
        }
    }

    /// Upserts loose messages (grouping them by thread), without deleting anything.
    public func upsert(messages: [Message]) async throws {
        let grouped = Dictionary(grouping: messages) { "\($0.accountID.rawValue)\u{1F}\($0.threadID)" }
        for group in grouped.values {
            guard let first = group.first else { continue }
            try await upsertThread(accountID: first.accountID, threadID: first.threadID, messages: group, replacing: false)
        }
    }

    static func ensureThread(_ db: Database, accountID: AccountID, threadID: String, historyID: UInt64?) throws -> Int64 {
        try db.execute(
            sql: """
            INSERT INTO threads (account_id, id, history_id) VALUES (?, ?, ?)
            ON CONFLICT(account_id, id) DO UPDATE SET history_id = COALESCE(excluded.history_id, history_id)
            """,
            arguments: [accountID.rawValue, threadID, historyID.map { Int64(bitPattern: $0) }]
        )
        guard let pk = try Int64.fetchOne(db, sql: "SELECT pk FROM threads WHERE account_id = ? AND id = ?", arguments: [accountID.rawValue, threadID])
        else { throw StoreError.notFound("thread \(threadID)") }
        return pk
    }

    /// Writes one message; returns the thread pk it used to belong to (when it differs from `threadPK`).
    @discardableResult
    static func storeMessage(_ db: Database, message: Message, threadPK: Int64) throws -> Int64? {
        let previousThread = try Int64.fetchOne(
            db,
            sql: "SELECT thread_pk FROM messages WHERE account_id = ? AND id = ?",
            arguments: [message.accountID.rawValue, message.id]
        )
        let arguments: StatementArguments = [
            message.accountID.rawValue, message.id, threadPK, ms(message.internalDate), message.historyID.map { Int64(bitPattern: $0) },
            message.sizeEstimate, message.snippet, message.subject, message.from?.name, message.from?.email,
            encode(message.to), encode(message.cc), encode(message.bcc), encode(message.replyTo),
            message.dateHeader.map(ms), message.rfcMessageID, message.inReplyTo, encode(message.references), message.listID,
        ]
        try db.execute(
            sql: """
            INSERT INTO messages (account_id, id, thread_pk, internal_date, history_id, size_estimate, snippet, subject, from_name, from_email,
                to_json, cc_json, bcc_json, reply_to_json, date_header, rfc_message_id, in_reply_to, references_json, list_id)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(account_id, id) DO UPDATE SET
                thread_pk = excluded.thread_pk, internal_date = excluded.internal_date, history_id = excluded.history_id,
                size_estimate = excluded.size_estimate, snippet = excluded.snippet, subject = excluded.subject,
                from_name = excluded.from_name, from_email = excluded.from_email, to_json = excluded.to_json,
                cc_json = excluded.cc_json, bcc_json = excluded.bcc_json, reply_to_json = excluded.reply_to_json,
                date_header = excluded.date_header, rfc_message_id = excluded.rfc_message_id, in_reply_to = excluded.in_reply_to,
                references_json = excluded.references_json, list_id = excluded.list_id
            """,
            arguments: arguments
        )
        guard let pk = try Int64.fetchOne(
            db,
            sql: "SELECT pk FROM messages WHERE account_id = ? AND id = ?",
            arguments: [message.accountID.rawValue, message.id]
        ) else { throw StoreError.notFound("message \(message.id)") }

        try db.execute(sql: "DELETE FROM message_labels WHERE message_pk = ?", arguments: [pk])
        for label in Set(message.labelIDs) {
            try db.execute(
                sql: "INSERT INTO message_labels (message_pk, label_id, account_id, internal_date) VALUES (?, ?, ?, ?)",
                arguments: [pk, label, message.accountID.rawValue, ms(message.internalDate)]
            )
        }
        try storeAttachments(db, messagePK: pk, attachments: message.attachments)
        try indexMessage(db, pk: pk, message: message, bodyText: nil)
        return previousThread
    }

    private static func storeAttachments(_ db: Database, messagePK: Int64, attachments: [Attachment]) throws {
        let keep = Set(attachments.map(\.partID))
        for part in try String.fetchAll(db, sql: "SELECT part_id FROM attachments WHERE message_pk = ?", arguments: [messagePK])
        where !keep.contains(part) {
            try db.execute(sql: "DELETE FROM attachments WHERE message_pk = ? AND part_id = ?", arguments: [messagePK, part])
        }
        for item in attachments {
            try db.execute(
                sql: """
                INSERT INTO attachments (message_pk, part_id, attachment_id, filename, mime_type, size, content_id, inline)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(message_pk, part_id) DO UPDATE SET attachment_id = excluded.attachment_id, filename = excluded.filename,
                    mime_type = excluded.mime_type, size = excluded.size, content_id = excluded.content_id, inline = excluded.inline
                """,
                arguments: [messagePK, item.partID, item.attachmentID, item.filename, item.mimeType, item.size, item.contentID, item.isInline]
            )
        }
    }

    // MARK: Derived thread data

    /// Recomputes the thread summary and `thread_labels` from its messages; deletes the thread if it has none.
    static func refreshThread(_ db: Database, pk: Int64) throws {
        let rows = try Row.fetchAll(
            db,
            sql: "SELECT pk, subject, snippet, internal_date, from_name, from_email FROM messages WHERE thread_pk = ? ORDER BY internal_date, pk",
            arguments: [pk]
        )
        guard let first = rows.first, let last = rows.last else {
            try db.execute(sql: "DELETE FROM threads WHERE pk = ?", arguments: [pk])
            return
        }
        var seen = Set<String>()
        var participants: [EmailAddress] = []
        for row in rows {
            guard let email: String = row["from_email"], seen.insert(email.lowercased()).inserted else { continue }
            participants.append(EmailAddress(name: row["from_name"], email: email))
        }
        let hasAttachments = try Bool.fetchOne(
            db,
            sql: """
            SELECT EXISTS (SELECT 1 FROM attachments a JOIN messages m ON m.pk = a.message_pk WHERE m.thread_pk = ? AND a.inline = 0)
            """,
            arguments: [pk]
        ) ?? false
        let firstDate: Int64 = first["internal_date"]
        let lastDate: Int64 = last["internal_date"]
        try db.execute(
            sql: """
            UPDATE threads SET subject = ?, snippet = ?, first_date = ?, last_date = ?, message_count = ?,
                participants_json = ?, has_attachments = ? WHERE pk = ?
            """,
            arguments: [first["subject"] as String, last["snippet"] as String, firstDate, lastDate, rows.count, encode(participants), hasAttachments, pk]
        )
        try db.execute(sql: "DELETE FROM thread_labels WHERE thread_pk = ?", arguments: [pk])
        try db.execute(
            sql: """
            INSERT INTO thread_labels (thread_pk, label_id, account_id, last_date, message_count, unread_count)
            SELECT m.thread_pk, ml.label_id, ml.account_id, MAX(ml.internal_date), COUNT(*), SUM(u.message_pk IS NOT NULL)
            FROM messages m
            JOIN message_labels ml ON ml.message_pk = m.pk
            LEFT JOIN message_labels u ON u.message_pk = m.pk AND u.label_id = 'UNREAD'
            WHERE m.thread_pk = ?
            GROUP BY ml.label_id
            """,
            arguments: [pk]
        )
    }

    // MARK: Label mutations

    /// Applies a label delta to the given messages (what history or a local action says). Returns the deltas that
    /// actually changed something.
    @discardableResult
    public func modifyLabels(accountID: AccountID, messageIDs: [String], add: [String], remove: [String]) async throws -> [OperationChange] {
        try await writer.write { db in
            try Self.applyLabelChanges(db, accountID: accountID, changes: messageIDs.map { OperationChange(messageID: $0, add: add, remove: remove) })
        }
    }

    /// Applies each delta, skipping label changes that are already in effect, refreshes the threads and returns the effective deltas.
    static func applyLabelChanges(_ db: Database, accountID: AccountID, changes: [OperationChange]) throws -> [OperationChange] {
        var effective: [OperationChange] = []
        var threads: Set<Int64> = []
        for change in changes {
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT pk, thread_pk, internal_date FROM messages WHERE account_id = ? AND id = ?",
                arguments: [accountID.rawValue, change.messageID]
            ) else { continue }
            let pk: Int64 = row["pk"]
            let current = Set(try String.fetchAll(db, sql: "SELECT label_id FROM message_labels WHERE message_pk = ?", arguments: [pk]))
            let toAdd = Self.unique(change.add).filter { !current.contains($0) }
            let toRemove = Self.unique(change.remove).filter { current.contains($0) }
            guard !toAdd.isEmpty || !toRemove.isEmpty else { continue }
            for label in toAdd {
                try db.execute(
                    sql: "INSERT INTO message_labels (message_pk, label_id, account_id, internal_date) VALUES (?, ?, ?, ?)",
                    arguments: [pk, label, accountID.rawValue, row["internal_date"] as Int64]
                )
            }
            for label in toRemove {
                try db.execute(sql: "DELETE FROM message_labels WHERE message_pk = ? AND label_id = ?", arguments: [pk, label])
            }
            threads.insert(row["thread_pk"])
            effective.append(OperationChange(messageID: change.messageID, add: toAdd, remove: toRemove))
        }
        for thread in threads { try refreshThread(db, pk: thread) }
        return effective
    }

    private static func unique(_ labels: [String]) -> [String] {
        var seen = Set<String>()
        return labels.filter { seen.insert($0).inserted }
    }

    // MARK: Deletion

    public func deleteMessages(accountID: AccountID, messageIDs: [String]) async throws {
        try await writer.write { db in
            var threads: Set<Int64> = []
            for id in messageIDs {
                if let thread = try Int64.fetchOne(
                    db,
                    sql: "SELECT thread_pk FROM messages WHERE account_id = ? AND id = ?",
                    arguments: [accountID.rawValue, id]
                ) {
                    threads.insert(thread)
                    try db.execute(sql: "DELETE FROM messages WHERE account_id = ? AND id = ?", arguments: [accountID.rawValue, id])
                }
            }
            for thread in threads { try Self.refreshThread(db, pk: thread) }
        }
        try await purgeTrashedBlobs()
    }

    public func deleteThread(accountID: AccountID, threadID: String) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM threads WHERE account_id = ? AND id = ?", arguments: [accountID.rawValue, threadID])
        }
        try await purgeTrashedBlobs()
    }

    // MARK: Reading

    public func thread(accountID: AccountID, id: String) async throws -> MailThread? {
        try await writer.read { db in try Self.fetchThread(db, accountID: accountID, id: id) }
    }

    public func messageIDs(accountID: AccountID, threadID: String) async throws -> [String] {
        try await writer.read { db in
            try String.fetchAll(
                db,
                sql: """
                SELECT m.id FROM messages m JOIN threads t ON t.pk = m.thread_pk
                WHERE t.account_id = ? AND t.id = ? ORDER BY m.internal_date, m.pk
                """,
                arguments: [accountID.rawValue, threadID]
            )
        }
    }

    /// The messages of a thread, oldest first, with labels and attachments.
    public func messages(accountID: AccountID, threadID: String) async throws -> [Message] {
        try await writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT m.* FROM messages m JOIN threads t ON t.pk = m.thread_pk
                WHERE t.account_id = ? AND t.id = ? ORDER BY m.internal_date, m.pk
                """,
                arguments: [accountID.rawValue, threadID]
            )
            return try rows.map { try Self.message(db, row: $0, accountID: accountID, threadID: threadID) }
        }
    }

    public func message(accountID: AccountID, id: String) async throws -> Message? {
        try await writer.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT m.*, t.id AS thread_id FROM messages m JOIN threads t ON t.pk = m.thread_pk WHERE m.account_id = ? AND m.id = ?",
                arguments: [accountID.rawValue, id]
            ) else { return nil }
            return try Self.message(db, row: row, accountID: accountID, threadID: row["thread_id"])
        }
    }

    /// Looks a message up by its RFC 5322 Message-ID header.
    public func message(accountID: AccountID, rfcMessageID: String) async throws -> Message? {
        let id: String? = try await writer.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT id FROM messages WHERE account_id = ? AND rfc_message_id = ? LIMIT 1",
                arguments: [accountID.rawValue, rfcMessageID]
            )
        }
        guard let id else { return nil }
        return try await message(accountID: accountID, id: id)
    }

    private static func message(_ db: Database, row: Row, accountID: AccountID, threadID: String) throws -> Message {
        let pk: Int64 = row["pk"]
        let labels = try String.fetchAll(db, sql: "SELECT label_id FROM message_labels WHERE message_pk = ? ORDER BY label_id", arguments: [pk])
        let attachments = try Row.fetchAll(db, sql: "SELECT * FROM attachments WHERE message_pk = ? ORDER BY pk", arguments: [pk]).map { item in
            Attachment(
                partID: item["part_id"],
                attachmentID: item["attachment_id"],
                filename: item["filename"],
                mimeType: item["mime_type"],
                size: item["size"],
                contentID: item["content_id"],
                isInline: item["inline"]
            )
        }
        let fromEmail: String? = row["from_email"]
        let history: Int64? = row["history_id"]
        let dateHeader: Int64? = row["date_header"]
        return Message(
            id: row["id"],
            accountID: accountID,
            threadID: threadID,
            internalDate: date(row["internal_date"]),
            historyID: history.map { UInt64(bitPattern: $0) },
            sizeEstimate: row["size_estimate"],
            snippet: row["snippet"],
            subject: row["subject"],
            from: fromEmail.map { EmailAddress(name: row["from_name"], email: $0) },
            to: decode([EmailAddress].self, from: row["to_json"], default: []),
            cc: decode([EmailAddress].self, from: row["cc_json"], default: []),
            bcc: decode([EmailAddress].self, from: row["bcc_json"], default: []),
            replyTo: decode([EmailAddress].self, from: row["reply_to_json"], default: []),
            dateHeader: dateHeader.map(date),
            rfcMessageID: row["rfc_message_id"],
            inReplyTo: row["in_reply_to"],
            references: decode([String].self, from: row["references_json"], default: []),
            listID: row["list_id"],
            labelIDs: labels,
            attachments: attachments
        )
    }
}
