import Foundation
import GNCore
import GRDB

extension MailStore {
    // MARK: Accounts

    /// Inserts or updates an account (matched by its stable id).
    public func save(account: Account) async throws {
        try await writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO accounts (id, email, name, position, created_at) VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET email = excluded.email, name = excluded.name, position = excluded.position
                """,
                arguments: [account.id.rawValue, account.email, account.name, account.position, Self.ms(account.createdAt)]
            )
        }
    }

    public func accounts() async throws -> [Account] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM accounts ORDER BY position, created_at, id").map(Self.account(from:))
        }
    }

    public func account(id: AccountID) async throws -> Account? {
        try await writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM accounts WHERE id = ?", arguments: [id.rawValue]).map(Self.account(from:))
        }
    }

    /// Deletes the account and everything that belongs to it (mail, bodies, drafts, journal...) in one transaction,
    /// then unlinks the cached blob files.
    public func removeAccount(id: AccountID) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM accounts WHERE id = ?", arguments: [id.rawValue])
        }
        try await purgeBlobTrash()
    }

    static func account(from row: Row) -> Account {
        Account(
            id: AccountID(row["id"] as String),
            email: row["email"],
            name: row["name"],
            position: row["position"],
            createdAt: date(row["created_at"])
        )
    }

    static func requireAccount(_ db: Database, _ id: AccountID) throws {
        let exists = try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM accounts WHERE id = ?)", arguments: [id.rawValue]) ?? false
        guard exists else { throw StoreError.accountNotFound(id) }
    }

    // MARK: Sync state

    public func setSyncState(_ state: SyncState) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, state.accountID)
            try db.execute(
                sql: """
                INSERT INTO sync_state (account_id, history_id, updated_at) VALUES (?, ?, ?)
                ON CONFLICT(account_id) DO UPDATE SET history_id = excluded.history_id, updated_at = excluded.updated_at
                """,
                arguments: [state.accountID.rawValue, state.historyID.map { Int64(bitPattern: $0) }, Self.ms(state.updatedAt)]
            )
        }
    }

    public func syncState(accountID: AccountID) async throws -> SyncState? {
        try await writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM sync_state WHERE account_id = ?", arguments: [accountID.rawValue]).map { row in
                let history: Int64? = row["history_id"]
                return SyncState(accountID: accountID, historyID: history.map { UInt64(bitPattern: $0) }, updatedAt: Self.date(row["updated_at"]))
            }
        }
    }

    // MARK: Labels

    /// Replaces the account's label list with `labels` (what `labels.list` returned).
    public func replaceLabels(accountID: AccountID, labels: [Label]) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, accountID)
            try db.execute(sql: "DELETE FROM labels WHERE account_id = ?", arguments: [accountID.rawValue])
            for label in labels {
                try db.execute(
                    sql: """
                    INSERT OR REPLACE INTO labels (account_id, id, name, kind, color_background, color_text, list_visibility, message_list_visibility)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    arguments: [
                        accountID.rawValue, label.id, label.name, label.kind.rawValue, label.colorBackground, label.colorText,
                        label.listVisibility.rawValue, label.messageListVisibility.rawValue,
                    ]
                )
            }
        }
    }

    public func labels(accountID: AccountID) async throws -> [Label] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM labels WHERE account_id = ? ORDER BY kind DESC, name COLLATE NOCASE", arguments: [accountID.rawValue])
                .map { row in
                    Label(
                        id: row["id"],
                        accountID: accountID,
                        name: row["name"],
                        kind: Label.Kind(rawValue: row["kind"]) ?? .user,
                        colorBackground: row["color_background"],
                        colorText: row["color_text"],
                        listVisibility: Label.ListVisibility(rawValue: row["list_visibility"]) ?? .show,
                        messageListVisibility: Label.MessageListVisibility(rawValue: row["message_list_visibility"]) ?? .show
                    )
                }
        }
    }

    // MARK: Filters (cache)

    public func replaceFilters(accountID: AccountID, filters: [MailFilter]) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, accountID)
            try db.execute(sql: "DELETE FROM filters WHERE account_id = ?", arguments: [accountID.rawValue])
            for filter in filters {
                try db.execute(
                    sql: "INSERT OR REPLACE INTO filters (account_id, id, criteria_json, action_json) VALUES (?, ?, ?, ?)",
                    arguments: [accountID.rawValue, filter.id, filter.criteriaJSON, filter.actionJSON]
                )
            }
        }
    }

    public func filters(accountID: AccountID) async throws -> [MailFilter] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM filters WHERE account_id = ? ORDER BY id", arguments: [accountID.rawValue]).map { row in
                MailFilter(id: row["id"], accountID: accountID, criteriaJSON: row["criteria_json"], actionJSON: row["action_json"])
            }
        }
    }

    // MARK: Mailbox pages

    public func setMailboxPage(_ page: MailboxSyncPage) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, page.accountID)
            try db.execute(
                sql: """
                INSERT INTO mailbox_pages (account_id, label_id, next_page_token, updated_at) VALUES (?, ?, ?, ?)
                ON CONFLICT(account_id, label_id) DO UPDATE SET next_page_token = excluded.next_page_token, updated_at = excluded.updated_at
                """,
                arguments: [page.accountID.rawValue, page.labelID, page.nextPageToken, Self.ms(page.updatedAt)]
            )
        }
    }

    public func mailboxPage(accountID: AccountID, labelID: String) async throws -> MailboxSyncPage? {
        try await writer.read { db in
            try Row.fetchOne(
                db,
                sql: "SELECT * FROM mailbox_pages WHERE account_id = ? AND label_id = ?",
                arguments: [accountID.rawValue, labelID]
            ).map { row in
                MailboxSyncPage(accountID: accountID, labelID: labelID, nextPageToken: row["next_page_token"], updatedAt: Self.date(row["updated_at"]))
            }
        }
    }
}
