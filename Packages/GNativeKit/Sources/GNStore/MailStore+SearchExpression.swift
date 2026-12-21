import Foundation
import GNCore
import GRDB

/// A structured condition on a message, in SQL terms (what FTS cannot express).
public enum SearchCondition: Hashable, Sendable {
    case label(String)
    /// At least one non-inline attachment.
    case hasAttachment
    /// An attachment whose file name contains the text (case-insensitive).
    case filename(String)
    /// `internalDate < date`
    case before(Date)
    /// `internalDate >= date`
    case after(Date)
    /// `sizeEstimate > bytes`
    case larger(Int)
    /// `sizeEstimate < bytes`
    case smaller(Int)
}

/// A boolean search expression over messages. A thread matches when one of its messages does.
public indirect enum SearchExpression: Hashable, Sendable {
    /// Matches everything.
    case all
    case and([SearchExpression])
    case or([SearchExpression])
    case not(SearchExpression)
    case text(SearchTerm)
    case condition(SearchCondition)
}

public struct SearchRequest: Hashable, Sendable {
    public var expression: SearchExpression
    /// `nil`: every account.
    public var accountIDs: [AccountID]?
    public var limit: Int

    public init(expression: SearchExpression, accountIDs: [AccountID]? = nil, limit: Int = 200) {
        self.expression = expression
        self.accountIDs = accountIDs
        self.limit = limit
    }
}

extension MailStore {
    /// Thread hits for the expression, newest first. User text never reaches FTS5 as syntax (every term is quoted).
    public func search(_ request: SearchRequest) async throws -> [SearchHit] {
        try await writer.read { db in try Self.runSearch(db, request: request) }
    }

    private struct Compiled {
        var sql: String
        var arguments: [(any DatabaseValueConvertible)?]
    }

    /// `nil` means "neutral" (a term with no letter or digit): it is skipped inside and/or/not.
    private static func compile(_ expression: SearchExpression) -> Compiled? {
        switch expression {
        case .all:
            return nil
        case let .and(items):
            return join(items.compactMap(compile), with: " AND ")
        case let .or(items):
            return join(items.compactMap(compile), with: " OR ")
        case let .not(inner):
            return compile(inner).map { Compiled(sql: "NOT (\($0.sql))", arguments: $0.arguments) }
        case let .text(term):
            return compileText(term)
        case let .condition(condition):
            return compileCondition(condition)
        }
    }

    private static func join(_ parts: [Compiled], with separator: String) -> Compiled? {
        guard !parts.isEmpty else { return nil }
        return Compiled(sql: "(" + parts.map(\.sql).joined(separator: separator) + ")", arguments: parts.flatMap(\.arguments))
    }

    private static func compileText(_ term: SearchTerm) -> Compiled? {
        guard term.text.contains(where: \.isLetter) || term.text.contains(where: \.isNumber) else { return nil }
        let trigram = containsCJK(term.text)
        let table = trigram ? "messages_trigram" : "messages_fts"
        if trigram && term.text.count < 3 {
            // No trigram exists for terms shorter than 3 characters: LIKE over the (CJK-only) trigram table.
            var arguments: [(any DatabaseValueConvertible)?] = []
            let like = likeCondition(table: table, term: term, arguments: &arguments)
            return Compiled(sql: "m.pk IN (SELECT rowid FROM \(table) WHERE \(like))", arguments: arguments)
        }
        return Compiled(
            sql: "m.pk IN (SELECT rowid FROM \(table) WHERE \(table) MATCH ?)",
            arguments: [match(term, prefixAllowed: !trigram)]
        )
    }

    private static func compileCondition(_ condition: SearchCondition) -> Compiled {
        switch condition {
        case let .label(label):
            return Compiled(sql: "EXISTS (SELECT 1 FROM message_labels ml WHERE ml.message_pk = m.pk AND ml.label_id = ?)", arguments: [label])
        case .hasAttachment:
            return Compiled(sql: "EXISTS (SELECT 1 FROM attachments a WHERE a.message_pk = m.pk AND a.inline = 0)", arguments: [])
        case let .filename(text):
            var escaped = ""
            for character in text {
                if "%_\\".contains(character) { escaped.append("\\") }
                escaped.append(character)
            }
            return Compiled(
                sql: "EXISTS (SELECT 1 FROM attachments a WHERE a.message_pk = m.pk AND a.filename LIKE ? ESCAPE '\\')",
                arguments: ["%" + escaped + "%"]
            )
        case let .before(date):
            return Compiled(sql: "m.internal_date < ?", arguments: [ms(date)])
        case let .after(date):
            return Compiled(sql: "m.internal_date >= ?", arguments: [ms(date)])
        case let .larger(bytes):
            return Compiled(sql: "m.size_estimate > ?", arguments: [bytes])
        case let .smaller(bytes):
            return Compiled(sql: "m.size_estimate < ?", arguments: [bytes])
        }
    }

    fileprivate static func runSearch(_ db: Database, request: SearchRequest) throws -> [SearchHit] {
        guard request.limit > 0 else { return [] }
        var conditions: [String] = []
        var arguments: [(any DatabaseValueConvertible)?] = []
        if let compiled = compile(request.expression) {
            conditions.append(compiled.sql)
            arguments.append(contentsOf: compiled.arguments)
        }
        if let accounts = request.accountIDs {
            guard !accounts.isEmpty else { return [] }
            conditions.append("m.account_id IN (\(databaseQuestionMarks(count: accounts.count)))")
            arguments.append(contentsOf: accounts.map(\.rawValue))
        }
        arguments.append(request.limit)
        let sql = """
        SELECT m.account_id AS account_id, t.id AS thread_id, MAX(m.internal_date) AS date
        FROM messages m JOIN threads t ON t.pk = m.thread_pk
        \(conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND "))
        GROUP BY m.thread_pk ORDER BY date DESC, m.thread_pk DESC LIMIT ?
        """
        return try Row.fetchAll(db, sql: sql, arguments: makeArguments(arguments)).map { row in
            SearchHit(accountID: AccountID(row["account_id"] as String), threadID: row["thread_id"], date: date(row["date"]))
        }
    }
}
