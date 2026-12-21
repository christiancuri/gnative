import Foundation
import GNCore
import GRDB

/// What one account takes on disk. `databaseBytes` is an estimate (the text of its threads and messages plus a fixed cost per row):
/// SQLite does not keep sizes per owner.
public struct AccountCacheUsage: Hashable, Sendable {
    public var accountID: AccountID
    /// Message bodies and attachment content kept for reading offline.
    public var blobBytes: Int64
    public var databaseBytes: Int64

    public var totalBytes: Int64 { blobBytes + databaseBytes }
}

extension MailStore {
    private static let rowOverhead: Int64 = 64

    /// The cache use of every account, in account order (the Advanced panel's bars).
    public func cacheUsage() async throws -> [AccountCacheUsage] {
        try await writer.read { db in
            try String.fetchAll(db, sql: "SELECT id FROM accounts ORDER BY position, created_at").map { id in
                try Self.fetchCacheUsage(db, accountID: AccountID(id))
            }
        }
    }

    public func cacheUsage(accountID: AccountID) async throws -> AccountCacheUsage {
        try await writer.read { db in try Self.fetchCacheUsage(db, accountID: accountID) }
    }

    static func fetchCacheUsage(_ db: Database, accountID: AccountID) throws -> AccountCacheUsage {
        let id = accountID.rawValue
        // Blob keys start with "body:<account>:" or "att:<account>:"; compare the prefix as text, not as a LIKE pattern.
        let blobs = try Int64.fetchOne(
            db,
            sql: """
            SELECT COALESCE(SUM(size), 0) FROM blobs
            WHERE substr(key, 1, length(?)) = ? OR substr(key, 1, length(?)) = ?
            """,
            arguments: ["body:\(id):", "body:\(id):", "att:\(id):", "att:\(id):"]
        ) ?? 0
        let messages = try Row.fetchOne(
            db,
            sql: """
            SELECT COUNT(*) AS n, COALESCE(SUM(length(subject) + length(snippet) + COALESCE(length(from_name), 0) + COALESCE(length(from_email), 0)
                + length(to_json) + length(cc_json) + length(bcc_json) + length(references_json)), 0) AS bytes
            FROM messages WHERE account_id = ?
            """,
            arguments: [id]
        )
        let threads = try Row.fetchOne(
            db,
            sql: """
            SELECT COUNT(*) AS n, COALESCE(SUM(length(subject) + length(snippet) + length(participants_json)), 0) AS bytes
            FROM threads WHERE account_id = ?
            """,
            arguments: [id]
        )
        let rows = ((messages?["n"] as Int64?) ?? 0) + ((threads?["n"] as Int64?) ?? 0)
        let text = ((messages?["bytes"] as Int64?) ?? 0) + ((threads?["bytes"] as Int64?) ?? 0)
        return AccountCacheUsage(accountID: accountID, blobBytes: blobs, databaseBytes: text + rows * rowOverhead)
    }
}
