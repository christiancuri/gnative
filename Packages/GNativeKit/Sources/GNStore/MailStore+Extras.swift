import Foundation
import GNCore
import GRDB

extension MailStore {
    // MARK: Signatures

    public func save(signature: Signature) async throws {
        try await writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO signatures (id, name, body_html, position) VALUES (?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET name = excluded.name, body_html = excluded.body_html, position = excluded.position
                """,
                arguments: [signature.id, signature.name, signature.bodyHTML, signature.position]
            )
        }
    }

    public func signatures() async throws -> [Signature] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM signatures ORDER BY position, id").map {
                Signature(id: $0["id"], name: $0["name"], bodyHTML: $0["body_html"], position: $0["position"])
            }
        }
    }

    /// Deletes the signature and clears the assignments that pointed to it.
    public func deleteSignature(id: String) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM signatures WHERE id = ?", arguments: [id])
            try db.execute(sql: "UPDATE signature_assignments SET new_message_id = NULL WHERE new_message_id = ?", arguments: [id])
            try db.execute(sql: "UPDATE signature_assignments SET reply_id = NULL WHERE reply_id = ?", arguments: [id])
        }
    }

    public func assign(_ assignment: SignatureAssignment) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, assignment.accountID)
            try db.execute(
                sql: """
                INSERT INTO signature_assignments (account_id, address, new_message_id, reply_id) VALUES (?, ?, ?, ?)
                ON CONFLICT(account_id, address) DO UPDATE SET new_message_id = excluded.new_message_id, reply_id = excluded.reply_id
                """,
                arguments: [assignment.accountID.rawValue, assignment.address, assignment.newMessageSignatureID, assignment.replySignatureID]
            )
        }
    }

    public func signatureAssignment(accountID: AccountID, address: String) async throws -> SignatureAssignment? {
        try await writer.read { db in
            try Row.fetchOne(
                db,
                sql: "SELECT * FROM signature_assignments WHERE account_id = ? AND address = ?",
                arguments: [accountID.rawValue, address]
            ).map {
                SignatureAssignment(
                    accountID: accountID,
                    address: $0["address"],
                    newMessageSignatureID: $0["new_message_id"],
                    replySignatureID: $0["reply_id"]
                )
            }
        }
    }

    // MARK: Templates

    public func save(template: Template) async throws {
        try await writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO templates (id, name, subject, body_html, to_json, cc_json, bcc_json, position) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET name = excluded.name, subject = excluded.subject, body_html = excluded.body_html,
                    to_json = excluded.to_json, cc_json = excluded.cc_json, bcc_json = excluded.bcc_json, position = excluded.position
                """,
                arguments: [
                    template.id, template.name, template.subject, template.bodyHTML,
                    Self.encode(template.to), Self.encode(template.cc), Self.encode(template.bcc), template.position,
                ]
            )
        }
    }

    public func templates() async throws -> [Template] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM templates ORDER BY position, id").map { row in
                Template(
                    id: row["id"],
                    name: row["name"],
                    subject: row["subject"],
                    bodyHTML: row["body_html"],
                    to: Self.decode([EmailAddress].self, from: row["to_json"], default: []),
                    cc: Self.decode([EmailAddress].self, from: row["cc_json"], default: []),
                    bcc: Self.decode([EmailAddress].self, from: row["bcc_json"], default: []),
                    position: row["position"]
                )
            }
        }
    }

    public func deleteTemplate(id: String) async throws {
        try await writer.write { db in try db.execute(sql: "DELETE FROM templates WHERE id = ?", arguments: [id]) }
    }

    // MARK: Snoozes

    public func save(snooze: Snooze) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, snooze.accountID)
            try db.execute(
                sql: """
                INSERT OR REPLACE INTO snoozes (account_id, thread_id, until_at, created_at, restore_labels_json, operation_id, remote_label_id)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    snooze.accountID.rawValue, snooze.threadID, Self.ms(snooze.until), Self.ms(snooze.createdAt),
                    Self.encode(snooze.restoreLabelIDs), snooze.operationID, snooze.remoteLabelID,
                ]
            )
        }
    }

    public func snooze(accountID: AccountID, threadID: String) async throws -> Snooze? {
        try await writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM snoozes WHERE account_id = ? AND thread_id = ?", arguments: [accountID.rawValue, threadID])
                .map(Self.snooze(from:))
        }
    }

    public func snoozes(accountID: AccountID) async throws -> [Snooze] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM snoozes WHERE account_id = ? ORDER BY until_at, thread_id", arguments: [accountID.rawValue])
                .map(Self.snooze(from:))
        }
    }

    /// Snoozes whose time has come, across accounts, oldest first.
    public func dueSnoozes(now: Date = Date()) async throws -> [Snooze] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM snoozes WHERE until_at <= ? ORDER BY until_at, thread_id", arguments: [Self.ms(now)])
                .map(Self.snooze(from:))
        }
    }

    public func removeSnooze(accountID: AccountID, threadID: String) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM snoozes WHERE account_id = ? AND thread_id = ?", arguments: [accountID.rawValue, threadID])
        }
    }

    private static func snooze(from row: Row) -> Snooze {
        Snooze(
            accountID: AccountID(row["account_id"] as String),
            threadID: row["thread_id"],
            until: date(row["until_at"]),
            createdAt: date(row["created_at"]),
            restoreLabelIDs: decode([String].self, from: row["restore_labels_json"], default: []),
            operationID: row["operation_id"],
            remoteLabelID: row["remote_label_id"]
        )
    }

    // MARK: Pins

    public func pin(accountID: AccountID, threadID: String, at date: Date = Date()) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, accountID)
            try db.execute(
                sql: "INSERT OR REPLACE INTO pins (account_id, thread_id, pinned_at) VALUES (?, ?, ?)",
                arguments: [accountID.rawValue, threadID, Self.ms(date)]
            )
        }
    }

    public func unpin(accountID: AccountID, threadID: String) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM pins WHERE account_id = ? AND thread_id = ?", arguments: [accountID.rawValue, threadID])
        }
    }

    /// Pinned threads of the account, most recently pinned first.
    public func pins(accountID: AccountID) async throws -> [Pin] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM pins WHERE account_id = ? ORDER BY pinned_at DESC, thread_id", arguments: [accountID.rawValue])
                .map { Pin(accountID: accountID, threadID: $0["thread_id"], pinnedAt: Self.date($0["pinned_at"])) }
        }
    }

    public func isPinned(accountID: AccountID, threadID: String) async throws -> Bool {
        try await writer.read { db in
            try Bool.fetchOne(
                db,
                sql: "SELECT EXISTS (SELECT 1 FROM pins WHERE account_id = ? AND thread_id = ?)",
                arguments: [accountID.rawValue, threadID]
            ) ?? false
        }
    }
}
