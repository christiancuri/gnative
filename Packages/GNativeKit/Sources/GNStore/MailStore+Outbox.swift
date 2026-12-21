import Foundation
import GNCore
import GRDB

extension MailStore {
    // MARK: Drafts

    public func save(draft: Draft) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, draft.accountID)
            try db.execute(
                sql: """
                INSERT INTO drafts (account_id, id, remote_id, message_id, thread_id, subject, to_json, cc_json, bcc_json,
                    body_html, sync_state, discarded, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(account_id, id) DO UPDATE SET remote_id = excluded.remote_id, message_id = excluded.message_id,
                    thread_id = excluded.thread_id, subject = excluded.subject, to_json = excluded.to_json, cc_json = excluded.cc_json,
                    bcc_json = excluded.bcc_json, body_html = excluded.body_html, sync_state = excluded.sync_state,
                    discarded = excluded.discarded, updated_at = excluded.updated_at
                """,
                arguments: [
                    draft.accountID.rawValue, draft.id, draft.remoteID, draft.messageID, draft.threadID, draft.subject,
                    Self.encode(draft.to), Self.encode(draft.cc), Self.encode(draft.bcc), draft.bodyHTML,
                    draft.syncState.rawValue, draft.isDiscarded, Self.ms(draft.updatedAt),
                ]
            )
        }
    }

    public func draft(accountID: AccountID, id: String) async throws -> Draft? {
        try await writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM drafts WHERE account_id = ? AND id = ?", arguments: [accountID.rawValue, id])
                .map(Self.draft(from:))
        }
    }

    /// The account's live drafts (not discarded), most recently edited first.
    public func drafts(accountID: AccountID) async throws -> [Draft] {
        try await writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT * FROM drafts WHERE account_id = ? AND discarded = 0 ORDER BY updated_at DESC, id",
                arguments: [accountID.rawValue]
            ).map(Self.draft(from:))
        }
    }

    public func deleteDraft(accountID: AccountID, id: String) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM drafts WHERE account_id = ? AND id = ?", arguments: [accountID.rawValue, id])
        }
    }

    static func draft(from row: Row) -> Draft {
        Draft(
            id: row["id"],
            accountID: AccountID(row["account_id"] as String),
            remoteID: row["remote_id"],
            messageID: row["message_id"],
            threadID: row["thread_id"],
            subject: row["subject"],
            to: decode([EmailAddress].self, from: row["to_json"], default: []),
            cc: decode([EmailAddress].self, from: row["cc_json"], default: []),
            bcc: decode([EmailAddress].self, from: row["bcc_json"], default: []),
            bodyHTML: row["body_html"],
            syncState: Draft.SyncState(rawValue: row["sync_state"]) ?? .localOnly,
            isDiscarded: row["discarded"],
            updatedAt: date(row["updated_at"])
        )
    }

    // MARK: Outbox

    /// Queues a send; returns it with its id.
    @discardableResult
    public func enqueue(send: OutboxSend) async throws -> OutboxSend {
        try await writer.write { db in
            try Self.requireAccount(db, send.accountID)
            try db.execute(
                sql: """
                INSERT INTO sends (account_id, draft_id, message_id_header, token, mime, thread_id, state, attempts, uncertain,
                    send_at, last_error, sent_message_id, sent_thread_id, first_attempt_at, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    send.accountID.rawValue, send.draftID, send.messageIDHeader, send.token, send.mime, send.threadID, send.state.rawValue,
                    send.attempts, send.isUncertain, Self.ms(send.sendAt), send.lastError, send.sentMessageID, send.sentThreadID,
                    send.firstAttemptAt.map(Self.ms), Self.ms(send.createdAt), Self.ms(send.updatedAt),
                ]
            )
            var stored = send
            stored.id = db.lastInsertedRowID
            return stored
        }
    }

    public func send(id: Int64) async throws -> OutboxSend? {
        try await writer.read { db in try Row.fetchOne(db, sql: "SELECT * FROM sends WHERE id = ?", arguments: [id]).map(Self.send(from:)) }
    }

    public func sends(accountID: AccountID, states: [OutboxSend.State]? = nil) async throws -> [OutboxSend] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM sends WHERE account_id = ? ORDER BY id", arguments: [accountID.rawValue])
                .map(Self.send(from:))
                .filter { states?.contains($0.state) ?? true }
        }
    }

    /// Pending sends whose undo window has passed, oldest first.
    public func dueSends(now: Date = Date()) async throws -> [OutboxSend] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM sends WHERE state = 'pending' AND send_at <= ? ORDER BY send_at, id", arguments: [Self.ms(now)])
                .map(Self.send(from:))
        }
    }

    /// Undo send: only a still-pending send can be cancelled. Returns whether it was.
    @discardableResult
    public func cancelSend(id: Int64, now: Date = Date()) async throws -> Bool {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE sends SET state = 'cancelled', updated_at = ? WHERE id = ? AND state = 'pending'",
                arguments: [Self.ms(now), id]
            )
            return db.changesCount > 0
        }
    }

    /// Marks a send as attempted. From here on the outcome may be unknown (`isUncertain`) until it is resolved.
    public func beginAttempt(sendID: Int64, now: Date = Date()) async throws {
        try await updateSend(
            sendID,
            sql: """
            state = 'sending', attempts = attempts + 1, uncertain = 1, first_attempt_at = COALESCE(first_attempt_at, ?2), updated_at = ?2
            """,
            extra: [Self.ms(now)]
        )
    }

    public func markSent(sendID: Int64, messageID: String, threadID: String, now: Date = Date()) async throws {
        try await updateSend(
            sendID,
            sql: "state = 'sent', uncertain = 0, last_error = NULL, sent_message_id = ?2, sent_thread_id = ?3, updated_at = ?4",
            extra: [messageID, threadID, Self.ms(now)]
        )
    }

    /// `uncertain`: the request may have reached Gmail, so look in Sent before retrying.
    public func markFailed(sendID: Int64, error: String, uncertain: Bool, now: Date = Date()) async throws {
        try await updateSend(
            sendID,
            sql: "state = 'failed', uncertain = ?2, last_error = ?3, updated_at = ?4",
            extra: [uncertain, error, Self.ms(now)]
        )
    }

    /// Puts a failed send back in the queue.
    public func retrySend(id: Int64, sendAt: Date, now: Date = Date()) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE sends SET state = 'pending', send_at = ?, updated_at = ? WHERE id = ? AND state = 'failed'",
                arguments: [Self.ms(sendAt), Self.ms(now), id]
            )
        }
    }

    /// `sql` is a fixed SET clause with positional parameters `?2...` (`?1` is the send id).
    private func updateSend(_ id: Int64, sql: String, extra: [(any DatabaseValueConvertible)?]) async throws {
        let arguments = makeArguments([id] + extra)
        try await writer.write { db in
            try db.execute(sql: "UPDATE sends SET \(sql) WHERE id = ?1", arguments: arguments)
            guard db.changesCount > 0 else { throw StoreError.notFound("send \(id)") }
        }
    }

    private static func send(from row: Row) -> OutboxSend {
        let first: Int64? = row["first_attempt_at"]
        return OutboxSend(
            id: row["id"],
            accountID: AccountID(row["account_id"] as String),
            draftID: row["draft_id"],
            messageIDHeader: row["message_id_header"],
            token: row["token"],
            mime: row["mime"],
            threadID: row["thread_id"],
            state: OutboxSend.State(rawValue: row["state"]) ?? .failed,
            attempts: row["attempts"],
            isUncertain: row["uncertain"],
            sendAt: date(row["send_at"]),
            lastError: row["last_error"],
            sentMessageID: row["sent_message_id"],
            sentThreadID: row["sent_thread_id"],
            firstAttemptAt: first.map(date),
            createdAt: date(row["created_at"]),
            updatedAt: date(row["updated_at"])
        )
    }

    // MARK: Scheduled sends

    public func schedule(_ item: ScheduledSend) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, item.accountID)
            try db.execute(
                sql: """
                INSERT INTO scheduled (account_id, draft_id, send_at, created_at, send_id, late) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(account_id, draft_id) DO UPDATE SET send_at = excluded.send_at, send_id = excluded.send_id, late = excluded.late
                """,
                arguments: [item.accountID.rawValue, item.draftID, Self.ms(item.sendAt), Self.ms(item.createdAt), item.sendID, item.isLate]
            )
        }
    }

    public func scheduledSends(accountID: AccountID? = nil) async throws -> [ScheduledSend] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM scheduled ORDER BY send_at, draft_id").map(Self.scheduled(from:))
                .filter { accountID == nil || $0.accountID == accountID }
        }
    }

    /// Scheduled drafts whose time has come and that were not handed to the outbox yet.
    public func dueScheduledSends(now: Date = Date()) async throws -> [ScheduledSend] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM scheduled WHERE send_id IS NULL AND send_at <= ? ORDER BY send_at, draft_id", arguments: [Self.ms(now)])
                .map(Self.scheduled(from:))
        }
    }

    /// Records the outbox entry a scheduled draft turned into.
    public func linkScheduled(accountID: AccountID, draftID: String, sendID: Int64, isLate: Bool) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE scheduled SET send_id = ?, late = ? WHERE account_id = ? AND draft_id = ?",
                arguments: [sendID, isLate, accountID.rawValue, draftID]
            )
        }
    }

    public func removeScheduled(accountID: AccountID, draftID: String) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM scheduled WHERE account_id = ? AND draft_id = ?", arguments: [accountID.rawValue, draftID])
        }
    }

    private static func scheduled(from row: Row) -> ScheduledSend {
        ScheduledSend(
            accountID: AccountID(row["account_id"] as String),
            draftID: row["draft_id"],
            sendAt: date(row["send_at"]),
            createdAt: date(row["created_at"]),
            sendID: row["send_id"],
            isLate: row["late"]
        )
    }
}
