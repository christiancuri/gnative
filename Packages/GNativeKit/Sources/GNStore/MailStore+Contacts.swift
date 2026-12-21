import Foundation
import GNCore
import GRDB

extension MailStore {
    static func sourceRank(_ source: ContactSource) -> Int {
        switch source {
        case .contacts: 0
        case .sent: 1
        case .otherContacts: 2
        case .directory: 3
        }
    }

    // MARK: Writing

    /// Replaces all contacts of one source with `contacts` (a full list sync) and stores the People API sync token.
    public func replaceContacts(accountID: AccountID, source: ContactSource, contacts: [Contact], syncToken: String?, now: Date = Date()) async throws {
        guard source != .sent else { throw StoreError.invalidState("sent is not a People API source") }
        try await writer.write { db in
            try Self.requireAccount(db, accountID)
            try db.execute(sql: "DELETE FROM contacts WHERE account_id = ? AND source = ?", arguments: [accountID.rawValue, source.rawValue])
            for contact in contacts {
                try db.execute(
                    sql: """
                    INSERT INTO contacts (account_id, source, resource_name, display_name, given_name, family_name, photo_url)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                    arguments: [
                        accountID.rawValue, source.rawValue, contact.resourceName, contact.displayName, contact.givenName,
                        contact.familyName, contact.photoURL,
                    ]
                )
                let pk = db.lastInsertedRowID
                for email in Set(contact.emails.map { $0.lowercased() }) {
                    try db.execute(
                        sql: "INSERT OR IGNORE INTO contact_emails (contact_pk, account_id, email) VALUES (?, ?, ?)",
                        arguments: [pk, accountID.rawValue, email]
                    )
                }
            }
            try db.execute(
                sql: """
                INSERT INTO contact_sync (account_id, source, sync_token, synced_at) VALUES (?, ?, ?, ?)
                ON CONFLICT(account_id, source) DO UPDATE SET sync_token = excluded.sync_token, synced_at = excluded.synced_at
                """,
                arguments: [accountID.rawValue, source.rawValue, syncToken, Self.ms(now)]
            )
        }
    }

    public func contactSyncToken(accountID: AccountID, source: ContactSource) async throws -> String? {
        try await writer.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT sync_token FROM contact_sync WHERE account_id = ? AND source = ?",
                arguments: [accountID.rawValue, source.rawValue]
            )
        }
    }

    /// Counts people the user wrote to (recipients of sent messages): each call adds one to each address.
    public func recordSentRecipients(accountID: AccountID, recipients: [EmailAddress], at date: Date = Date()) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, accountID)
            for recipient in recipients {
                try db.execute(
                    sql: """
                    INSERT INTO sent_recipients (account_id, email, name, count, last_sent) VALUES (?, ?, ?, 1, ?)
                    ON CONFLICT(account_id, email) DO UPDATE SET count = count + 1,
                        name = COALESCE(excluded.name, name), last_sent = MAX(last_sent, excluded.last_sent)
                    """,
                    arguments: [accountID.rawValue, recipient.email, recipient.name, Self.ms(date)]
                )
            }
        }
    }

    public func block(email: String, accountID: AccountID) async throws {
        try await writer.write { db in
            try Self.requireAccount(db, accountID)
            try db.execute(sql: "INSERT OR IGNORE INTO contact_blocklist (account_id, email) VALUES (?, ?)", arguments: [accountID.rawValue, email])
        }
    }

    public func unblock(email: String, accountID: AccountID) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM contact_blocklist WHERE account_id = ? AND email = ?", arguments: [accountID.rawValue, email])
        }
    }

    // MARK: Suggestions

    /// Autocomplete: every word typed must be the beginning of a word of the name or of the address (or the
    /// address as a whole). Ranked by how often and how recently the user wrote to the address, then by source
    /// (contacts, sent, other contacts, directory), then by name.
    public func suggestions(accountID: AccountID, prefix: String, limit: Int = 8) async throws -> [ContactSuggestion] {
        let words = prefix.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty, limit > 0 else { return [] }
        return try await writer.read { db in
            try Self.rankSuggestions(db, accountID: accountID, words: words, limit: limit)
        }
    }

    private struct Candidate {
        var email: String
        var names: [String] = []
        var name: String?
        var source: ContactSource
        var sentCount: Int64 = 0
        var lastSent: Int64 = 0

        mutating func consider(source newSource: ContactSource, name newName: String?) {
            if let newName, !newName.isEmpty {
                names.append(newName)
                if name == nil || MailStore.sourceRank(newSource) < MailStore.sourceRank(source) { name = newName }
            }
            if MailStore.sourceRank(newSource) < MailStore.sourceRank(source) { source = newSource }
        }

        func matches(_ words: [String]) -> Bool {
            let haystack = (names + [email, email.split(separator: "@").first.map(String.init) ?? ""])
                .flatMap { $0.lowercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init) }
            let domain = email.split(separator: "@").dropFirst().first.map { $0.lowercased() } ?? ""
            return words.allSatisfy { word in
                email.lowercased().hasPrefix(word) || domain.hasPrefix(word) || haystack.contains { $0.hasPrefix(word) }
            }
        }
    }

    private static func rankSuggestions(_ db: Database, accountID: AccountID, words: [String], limit: Int) throws -> [ContactSuggestion] {
        let blockedRows = try String.fetchAll(db, sql: "SELECT email FROM contact_blocklist WHERE account_id = ?", arguments: [accountID.rawValue])
        let blocked = Set(blockedRows.map { $0.lowercased() })
        let like = "%" + (words.map { $0.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "_", with: "") }.first ?? "") + "%"
        var found: [String: Candidate] = [:]
        let contacts = try Row.fetchAll(
            db,
            sql: """
            SELECT e.email, c.source, c.display_name, c.given_name, c.family_name FROM contact_emails e JOIN contacts c ON c.pk = e.contact_pk
            WHERE e.account_id = ?1 AND (e.email LIKE ?2 OR c.display_name LIKE ?2 OR c.given_name LIKE ?2 OR c.family_name LIKE ?2)
            LIMIT 2000
            """,
            arguments: [accountID.rawValue, like]
        )
        for row in contacts {
            let email: String = row["email"]
            let source = ContactSource(rawValue: row["source"]) ?? .contacts
            var candidate = found[email] ?? Candidate(email: email, source: source)
            candidate.consider(source: source, name: row["display_name"])
            candidate.names.append(contentsOf: [row["given_name"] as String?, row["family_name"] as String?].compactMap { $0 })
            found[email] = candidate
        }
        let sent = try Row.fetchAll(
            db,
            sql: "SELECT email, name, count, last_sent FROM sent_recipients WHERE account_id = ?1 AND (email LIKE ?2 OR name LIKE ?2) LIMIT 2000",
            arguments: [accountID.rawValue, like]
        )
        for row in sent {
            let email = (row["email"] as String).lowercased()
            var candidate = found[email] ?? Candidate(email: email, source: .sent)
            candidate.sentCount = row["count"]
            candidate.lastSent = row["last_sent"]
            candidate.consider(source: .sent, name: row["name"])
            found[email] = candidate
        }
        let ranked = found.values.filter { !blocked.contains($0.email.lowercased()) && $0.matches(words) }.sorted { lhs, rhs in
            if lhs.sentCount != rhs.sentCount { return lhs.sentCount > rhs.sentCount }
            if lhs.lastSent != rhs.lastSent { return lhs.lastSent > rhs.lastSent }
            if sourceRank(lhs.source) != sourceRank(rhs.source) { return sourceRank(lhs.source) < sourceRank(rhs.source) }
            let (lname, rname) = ((lhs.name ?? "").lowercased(), (rhs.name ?? "").lowercased())
            return lname != rname ? lname < rname : lhs.email.lowercased() < rhs.email.lowercased()
        }
        return ranked.prefix(limit).map { candidate in
            let score = (min(candidate.sentCount, 1 << 20) << 40) | (max(candidate.lastSent, 0) / 1000 << 8) | Int64(3 - sourceRank(candidate.source))
            return ContactSuggestion(name: candidate.name, email: candidate.email, source: candidate.source, score: score)
        }
    }
}
