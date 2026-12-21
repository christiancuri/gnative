import Foundation
import GNCore
import GRDB

extension MailStore {
    // MARK: Writing

    /// Caches the body of a message (replacing the previous one of that format).
    public func storeBody(accountID: AccountID, messageID: String, format: BodyFormat, data: Data, fetchedAt: Date = Date()) async throws {
        try await writer.write { db in
            let pk = try Self.messagePK(db, accountID: accountID, messageID: messageID)
            try db.execute(sql: "DELETE FROM bodies WHERE message_pk = ? AND format = ?", arguments: [pk, format.rawValue])
            let blob = try self.putBlob(db, key: "body:\(accountID.rawValue):\(messageID):\(format.rawValue)", data: data)
            try db.execute(
                sql: "INSERT INTO bodies (message_pk, format, blob_id, size, fetched_at) VALUES (?, ?, ?, ?, ?)",
                arguments: [pk, format.rawValue, blob, data.count, Self.ms(fetchedAt)]
            )
        }
        try await purgeTrashedBlobs()
    }

    /// Caches the downloaded content of an attachment part.
    public func storeAttachmentData(accountID: AccountID, messageID: String, partID: String, data: Data) async throws {
        try await writer.write { db in
            let pk = try Self.messagePK(db, accountID: accountID, messageID: messageID)
            guard try Bool.fetchOne(
                db,
                sql: "SELECT EXISTS (SELECT 1 FROM attachments WHERE message_pk = ? AND part_id = ?)",
                arguments: [pk, partID]
            ) == true else { throw StoreError.notFound("attachment \(partID) of \(messageID)") }
            // Drop the previous blob first (the trigger trashes it), then link the new one.
            try db.execute(
                sql: "DELETE FROM blobs WHERE id = (SELECT blob_id FROM attachments WHERE message_pk = ? AND part_id = ?)",
                arguments: [pk, partID]
            )
            let blob = try self.putBlob(db, key: "att:\(accountID.rawValue):\(messageID):\(partID)", data: data)
            try db.execute(sql: "UPDATE attachments SET blob_id = ? WHERE message_pk = ? AND part_id = ?", arguments: [blob, pk, partID])
        }
        try await purgeTrashedBlobs()
    }

    private static func messagePK(_ db: Database, accountID: AccountID, messageID: String) throws -> Int64 {
        guard let pk = try Int64.fetchOne(
            db,
            sql: "SELECT pk FROM messages WHERE account_id = ? AND id = ?",
            arguments: [accountID.rawValue, messageID]
        ) else { throw StoreError.notFound("message \(messageID)") }
        return pk
    }

    /// Inserts the blob row and writes its file. If the write fails the transaction rolls back.
    private func putBlob(_ db: Database, key: String, data: Data) throws -> Int64 {
        try db.execute(sql: "DELETE FROM blobs WHERE key = ?", arguments: [key])
        try db.execute(
            sql: """
            INSERT INTO blobs (key, size, last_access, created_at)
            VALUES (?, ?, (SELECT COALESCE(MAX(last_access), 0) + 1 FROM blobs), ?)
            """,
            arguments: [key, data.count, Self.ms(Date())]
        )
        let id = db.lastInsertedRowID
        do {
            try data.write(to: blobURL(id), options: .atomic)
        } catch {
            throw StoreError.blobIO("write \(id): \(error.localizedDescription)")
        }
        return id
    }

    func blobURL(_ id: Int64) -> URL {
        blobDirectory.appending(path: String(id), directoryHint: .notDirectory)
    }

    // MARK: Reading

    /// The cached body, or `nil` when it was never fetched or the cache evicted it.
    public func body(accountID: AccountID, messageID: String, format: BodyFormat) async throws -> Data? {
        try await writer.write { db in
            guard let id = try Int64.fetchOne(
                db,
                sql: """
                SELECT b.blob_id FROM bodies b JOIN messages m ON m.pk = b.message_pk
                WHERE m.account_id = ? AND m.id = ? AND b.format = ?
                """,
                arguments: [accountID.rawValue, messageID, format.rawValue]
            ) else { return nil }
            return try self.readBlob(db, id: id)
        }
    }

    public func attachmentData(accountID: AccountID, messageID: String, partID: String) async throws -> Data? {
        try await writer.write { db in
            guard let id = try Int64.fetchOne(
                db,
                sql: """
                SELECT a.blob_id FROM attachments a JOIN messages m ON m.pk = a.message_pk
                WHERE m.account_id = ? AND m.id = ? AND a.part_id = ?
                """,
                arguments: [accountID.rawValue, messageID, partID]
            ) else { return nil }
            return try self.readBlob(db, id: id)
        }
    }

    /// Reads a blob file and bumps its LRU tick. A missing file drops the stale row (the body becomes "not available").
    private func readBlob(_ db: Database, id: Int64) throws -> Data? {
        guard let data = try? Data(contentsOf: blobURL(id)) else {
            try db.execute(sql: "DELETE FROM blobs WHERE id = ?", arguments: [id])
            return nil
        }
        try db.execute(sql: "UPDATE blobs SET last_access = (SELECT MAX(last_access) + 1 FROM blobs) WHERE id = ?", arguments: [id])
        return data
    }

    // MARK: Cleanup

    public func blobBytes() async throws -> Int64 {
        try await writer.read { db in try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(size), 0) FROM blobs") ?? 0 }
    }

    /// Evicts least-recently-used blobs until the cache fits `maxBytes`. Bodies and attachment content go back to
    /// "not downloaded"; the messages stay. Returns how many blobs were evicted.
    @discardableResult
    public func evictBlobs(maxBytes: Int64) async throws -> Int {
        let evicted: Int = try await writer.write { db in
            var total = try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(size), 0) FROM blobs") ?? 0
            var count = 0
            let rows = try Row.fetchAll(db, sql: "SELECT id, size FROM blobs ORDER BY last_access, id")
            for row in rows where total > maxBytes {
                try db.execute(sql: "DELETE FROM blobs WHERE id = ?", arguments: [row["id"] as Int64])
                total -= row["size"] as Int64
                count += 1
            }
            return count
        }
        try await purgeBlobTrash()
        return evicted
    }

    /// The cheap half of `purgeBlobTrash`, run after every ordinary write: unlinks the files of the blobs that write deleted. It reads
    /// only the trash list. Listing the blob folder after every stored body made a 50-thread page load cost thousands of directory scans
    /// inside write transactions.
    public func purgeTrashedBlobs() async throws {
        try await writer.write { db in
            for id in try Int64.fetchAll(db, sql: "SELECT id FROM blob_trash") { try? FileManager.default.removeItem(at: self.blobURL(id)) }
            try db.execute(sql: "DELETE FROM blob_trash")
        }
    }

    /// Unlinks the files of deleted blobs (after the commit that deleted them), then clears the trash list.
    /// Also removes files no blob row points to (leftovers of a crash). Runs as a write so no half-written blob
    /// (file on disk, row not yet committed) can be mistaken for an orphan.
    public func purgeBlobTrash() async throws {
        try await writer.write { db in
            for id in try Int64.fetchAll(db, sql: "SELECT id FROM blob_trash") { try? FileManager.default.removeItem(at: self.blobURL(id)) }
            try db.execute(sql: "DELETE FROM blob_trash")
            let live = Set(try Int64.fetchAll(db, sql: "SELECT id FROM blobs").map(String.init))
            let files = (try? FileManager.default.contentsOfDirectory(atPath: self.blobDirectory.path(percentEncoded: false))) ?? []
            for name in files where !live.contains(name) {
                try? FileManager.default.removeItem(at: self.blobDirectory.appending(path: name, directoryHint: .notDirectory))
            }
        }
    }
}
