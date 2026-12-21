import Foundation
import GNCore
import GRDB

extension MailStore {
    // MARK: Recording

    /// Applies `changes` to the local store now and records what actually changed as a pending journal entry.
    /// Returns `nil` when nothing changed (everything was already in effect): no entry is written.
    public func record(accountID: AccountID, kind: OperationKind, changes: [OperationChange], now: Date = Date()) async throws -> MailOperation? {
        try await writer.write { db in
            try Self.requireAccount(db, accountID)
            let effective = try Self.applyLabelChanges(db, accountID: accountID, changes: changes)
            guard !effective.isEmpty else { return nil }
            return try Self.insert(db, MailOperation(id: 0, accountID: accountID, kind: kind, changes: effective, createdAt: now, updatedAt: now))
        }
    }

    /// Inserts a pending entry (`entry.id` is ignored) and returns it with its row id.
    private static func insert(_ db: Database, _ entry: MailOperation) throws -> MailOperation {
        try db.execute(
            sql: """
            INSERT INTO operations (account_id, kind, changes_json, status, inverse_of, created_at, updated_at)
            VALUES (?, ?, ?, 'pending', ?, ?, ?)
            """,
            arguments: [entry.accountID.rawValue, entry.kind.rawValue, encode(entry.changes), entry.inverseOf, ms(entry.createdAt), ms(entry.updatedAt)]
        )
        var stored = entry
        stored.id = db.lastInsertedRowID
        return stored
    }

    // MARK: Undo

    /// Undoes an entry (⌘Z). A still-pending entry never reached Gmail: it is cancelled and its local effect reverted,
    /// and `undo` returns it (status `cancelled`). An entry already sent gets an inverse entry, which is returned and
    /// goes through the queue. `nil` when the inverse had nothing left to change.
    public func undo(operationID: Int64, now: Date = Date()) async throws -> MailOperation? {
        try await writer.write { db in
            guard let original = try Self.fetchOperation(db, id: operationID) else { throw StoreError.notFound("operation \(operationID)") }
            guard !original.isUndone, original.status != .reverted, original.status != .cancelled else {
                throw StoreError.invalidState("operation \(operationID) cannot be undone")
            }
            let inverse = try Self.applyLabelChanges(db, accountID: original.accountID, changes: original.changes.map(\.inverted))
            try db.execute(sql: "UPDATE operations SET undone = 1, updated_at = ? WHERE id = ?", arguments: [Self.ms(now), operationID])
            if original.status == .pending {
                try db.execute(sql: "UPDATE operations SET status = 'cancelled' WHERE id = ?", arguments: [operationID])
                return try Self.fetchOperation(db, id: operationID)
            }
            guard !inverse.isEmpty else { return nil }
            return try Self.insert(
                db,
                MailOperation(
                    id: 0, accountID: original.accountID, kind: original.kind, changes: inverse, inverseOf: operationID, createdAt: now, updatedAt: now
                )
            )
        }
    }

    // MARK: Queue

    public func markInFlight(operationID: Int64, now: Date = Date()) async throws {
        try await setStatus(operationID, from: ["pending"], to: .inFlight, now: now)
    }

    public func markApplied(operationID: Int64, now: Date = Date()) async throws {
        try await setStatus(operationID, from: ["pending", "in_flight"], to: .applied, now: now)
    }

    /// A replay failed. `giveUp: false` puts it back in the queue (one more attempt); `giveUp: true` reverts its local effect.
    public func markFailed(operationID: Int64, error: String, giveUp: Bool, now: Date = Date()) async throws {
        try await writer.write { db in
            guard let operation = try Self.fetchOperation(db, id: operationID) else { throw StoreError.notFound("operation \(operationID)") }
            if giveUp {
                if !operation.isUndone {
                    _ = try Self.applyLabelChanges(db, accountID: operation.accountID, changes: operation.changes.map(\.inverted))
                }
                try db.execute(
                    sql: "UPDATE operations SET status = 'reverted', attempts = attempts + 1, last_error = ?, updated_at = ? WHERE id = ?",
                    arguments: [error, Self.ms(now), operationID]
                )
            } else {
                try db.execute(
                    sql: "UPDATE operations SET status = 'pending', attempts = attempts + 1, last_error = ?, updated_at = ? WHERE id = ?",
                    arguments: [error, Self.ms(now), operationID]
                )
            }
        }
    }

    private func setStatus(_ id: Int64, from allowed: [String], to status: MailOperation.Status, now: Date) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE operations SET status = ?, updated_at = ? WHERE id = ? AND status IN (\(databaseQuestionMarks(count: allowed.count)))",
                arguments: makeArguments([status.rawValue, Self.ms(now), id] + allowed.map { Optional($0) })
            )
            guard db.changesCount > 0 else { throw StoreError.invalidState("operation \(id) is not in a state that allows this") }
        }
    }

    /// After a crash: entries left `in_flight` go back to `pending` (the replay is idempotent).
    public func recoverInFlightOperations() async throws {
        try await writer.write { db in try db.execute(sql: "UPDATE operations SET status = 'pending' WHERE status = 'in_flight'") }
    }

    /// Entries waiting to be replayed to Gmail, oldest first.
    public func pendingOperations(accountID: AccountID? = nil) async throws -> [MailOperation] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM operations WHERE status = 'pending' ORDER BY id")
                .map(Self.operation(from:))
                .filter { accountID == nil || $0.accountID == accountID }
        }
    }

    public func operation(id: Int64) async throws -> MailOperation? {
        try await writer.read { db in try Self.fetchOperation(db, id: id) }
    }

    /// The entry ⌘Z would undo: the newest one of the account that is neither undone nor an inverse.
    public func latestUndoableOperation(accountID: AccountID) async throws -> MailOperation? {
        try await writer.read { db in
            try Row.fetchOne(
                db,
                sql: """
                SELECT * FROM operations WHERE account_id = ? AND undone = 0 AND inverse_of IS NULL
                AND status IN ('pending', 'in_flight', 'applied') ORDER BY id DESC LIMIT 1
                """,
                arguments: [accountID.rawValue]
            ).map(Self.operation(from:))
        }
    }

    /// Deletes finished entries (applied, reverted, cancelled) last touched before `date`.
    @discardableResult
    public func pruneJournal(before date: Date) async throws -> Int {
        try await writer.write { db in
            try db.execute(
                sql: "DELETE FROM operations WHERE status IN ('applied', 'reverted', 'cancelled') AND updated_at < ?",
                arguments: [Self.ms(date)]
            )
            return db.changesCount
        }
    }

    private static func fetchOperation(_ db: Database, id: Int64) throws -> MailOperation? {
        try Row.fetchOne(db, sql: "SELECT * FROM operations WHERE id = ?", arguments: [id]).map(operation(from:))
    }

    private static func operation(from row: Row) -> MailOperation {
        MailOperation(
            id: row["id"],
            accountID: AccountID(row["account_id"] as String),
            kind: OperationKind(rawValue: row["kind"]),
            changes: decode([OperationChange].self, from: row["changes_json"], default: []),
            status: MailOperation.Status(rawValue: row["status"]) ?? .pending,
            attempts: row["attempts"],
            lastError: row["last_error"],
            inverseOf: row["inverse_of"],
            isUndone: row["undone"],
            createdAt: date(row["created_at"]),
            updatedAt: date(row["updated_at"])
        )
    }
}
