import Foundation
import GNCore
import GRDB

/// The indexed columns. Names are the contract with GNSearch.
public enum SearchField: String, Sendable, CaseIterable {
    case subject
    case sender
    case recipients
    case snippet
    case body
}

public struct SearchTerm: Hashable, Sendable {
    public var text: String
    public var field: SearchField?
    /// Match word beginnings (typing as you go). Only the word index; the trigram index already matches substrings.
    public var isPrefix: Bool
    public var isNegated: Bool

    public init(_ text: String, field: SearchField? = nil, isPrefix: Bool = false, isNegated: Bool = false) {
        self.text = text
        self.field = field
        self.isPrefix = isPrefix
        self.isNegated = isNegated
    }
}

/// A local search. Operator parsing lives in GNSearch; the store takes already-split terms (all must match).
public struct SearchQuery: Hashable, Sendable {
    public var terms: [SearchTerm]
    /// `nil`: every account.
    public var accountIDs: [AccountID]?
    public var labelID: String?
    public var limit: Int

    public init(terms: [SearchTerm], accountIDs: [AccountID]? = nil, labelID: String? = nil, limit: Int = 200) {
        self.terms = terms
        self.accountIDs = accountIDs
        self.labelID = labelID
        self.limit = limit
    }
}

extension MailStore {
    static let maxIndexedBodyCharacters = 200_000

    // MARK: Indexing

    static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x2E80...0x2FDF, 0x3040...0x30FF, 0x31F0...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF,
             0xF900...0xFAFF, 0xFF66...0xFF9F, 0x20000...0x323AF:
            return true
        default:
            return false
        }
    }

    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isCJK)
    }

    static func indexMessage(_ db: Database, pk: Int64, message: Message, bodyText: String?) throws {
        let sender = [message.from?.name, message.from?.email].compactMap { $0 }.joined(separator: " ")
        let recipients = (message.to + message.cc + message.bcc).map { [$0.name, $0.email].compactMap { $0 }.joined(separator: " ") }.joined(separator: " ")
        try indexRow(db, pk: pk, columns: [message.subject, sender, recipients, message.snippet], bodyText: bodyText)
    }

    /// Replaces the index rows of message `pk`. `columns`: subject, sender, recipients, snippet. A `nil` body keeps the indexed one.
    static func indexRow(_ db: Database, pk: Int64, columns: [String], bodyText: String?) throws {
        let body: String
        if let bodyText {
            body = String(bodyText.prefix(maxIndexedBodyCharacters))
        } else {
            body = try String.fetchOne(db, sql: "SELECT body FROM messages_fts WHERE rowid = ?", arguments: [pk]) ?? ""
        }
        let values = columns + [body]
        try db.execute(sql: "DELETE FROM messages_fts WHERE rowid = ?", arguments: [pk])
        try db.execute(sql: "DELETE FROM messages_trigram WHERE rowid = ?", arguments: [pk])
        let insert = "(rowid, subject, sender, recipients, snippet, body) VALUES (?, ?, ?, ?, ?, ?)"
        let arguments = makeArguments([pk] + values.map { Optional($0) as (any DatabaseValueConvertible)? })
        try db.execute(sql: "INSERT INTO messages_fts \(insert)", arguments: arguments)
        if values.contains(where: containsCJK) {
            try db.execute(sql: "INSERT INTO messages_trigram \(insert)", arguments: arguments)
        }
    }

    /// Indexes the plain text of a message body (extracted from the MIME by GNMime), keeping the metadata as is.
    /// The text lives only in the index; the body itself is in the disposable blob cache.
    public func indexBodyText(accountID: AccountID, messageID: String, text: String) async throws {
        try await writer.write { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT * FROM messages WHERE account_id = ? AND id = ?",
                arguments: [accountID.rawValue, messageID]
            ) else { throw StoreError.notFound("message \(messageID)") }
            let pk: Int64 = row["pk"]
            let from: String = [row["from_name"] as String?, row["from_email"] as String?].compactMap { $0 }.joined(separator: " ")
            let recipients = ["to_json", "cc_json", "bcc_json"]
                .flatMap { Self.decode([EmailAddress].self, from: row[$0] as String, default: []) }
                .map { [$0.name, $0.email].compactMap { $0 }.joined(separator: " ") }
                .joined(separator: " ")
            try Self.indexRow(db, pk: pk, columns: [row["subject"], from, recipients, row["snippet"]], bodyText: text)
        }
    }

    /// Messages currently in the trigram (CJK) index. For diagnostics and tests.
    public func trigramIndexedCount() async throws -> Int {
        try await writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM messages_trigram") ?? 0 }
    }

    // MARK: Query

    /// Thread hits, newest first (date of the newest matching message), like Gmail. All terms must match; a query
    /// with no positive term finds nothing. For OR, grouping and structured conditions use `search(_: SearchRequest)`.
    public func search(_ query: SearchQuery) async throws -> [SearchHit] {
        guard query.terms.contains(where: { !$0.isNegated }) else { return [] }
        var parts = query.terms.map { $0.isNegated ? SearchExpression.not(.text($0)) : .text($0) }
        if let label = query.labelID { parts.append(.condition(.label(label))) }
        return try await search(SearchRequest(expression: .and(parts), accountIDs: query.accountIDs, limit: query.limit))
    }

    static func quote(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\0", with: "").replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func match(_ term: SearchTerm, prefixAllowed: Bool) -> String {
        let quoted = term.isPrefix && prefixAllowed ? "\(quote(term.text)) *" : quote(term.text)
        guard let field = term.field else { return "(\(quoted))" }
        return "(\(field.rawValue) : \(quoted))"
    }

    static func likeCondition(table: String, term: SearchTerm, arguments: inout [(any DatabaseValueConvertible)?]) -> String {
        var escaped = ""
        for character in term.text {
            if "%_\\".contains(character) { escaped.append("\\") }
            escaped.append(character)
        }
        let columns = term.field.map { [$0] } ?? SearchField.allCases
        let parts = columns.map { field -> String in
            arguments.append("%" + escaped + "%")
            return "\(table).\(field.rawValue) LIKE ? ESCAPE '\\'"
        }
        return "(" + parts.joined(separator: " OR ") + ")"
    }
}
