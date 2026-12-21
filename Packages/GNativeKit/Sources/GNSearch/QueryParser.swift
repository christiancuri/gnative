import Foundation

/// A problem the parser recovered from. Gmail never rejects a search, and neither does this parser.
public struct ParseDiagnostic: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// `)` or `}` with no opener (ignored).
        case strayClose(Character)
        /// Group never closed (closed at the end of the input); carries the expected closer.
        case unclosedGroup(Character)
        /// Quote never closed (the phrase runs to the end of the input).
        case unterminatedQuote
        /// Operator with no value (ignored).
        case emptyOperatorValue(String)
        /// Value the operator does not accept (kept as a raw operator).
        case invalidOperatorValue(name: String, value: String)
        /// `OR` with nothing on one side (ignored).
        case danglingOr
    }

    public var kind: Kind
    /// Position in UTF-8 bytes.
    public var offset: Int
}

/// Parses the Gmail search syntax: `from:`, `to:`, `cc:`, `bcc:`, `subject:`, `label:`, `in:`, `is:`, `has:`, `filename:`,
/// `category:`, `before:`/`after:`, `older_than:`/`newer_than:`, `larger:`/`smaller:`, `OR`, `AND`, `-`, quotes,
/// parentheses and `{}`.
///
/// `OR` binds tighter than the implicit AND (`a b OR c` is `a AND (b OR c)`); `-` binds to the next item; `OR`/`AND` only
/// count in capitals; `op:(a b)` distributes the operator over the group.
public enum QueryParser {
    public static func parse(_ input: String) -> Query {
        parseWithDiagnostics(input).query
    }

    public static func parseWithDiagnostics(_ input: String) -> (query: Query, diagnostics: [ParseDiagnostic]) {
        var parser = Parser(input)
        let items = parser.parseSequence(close: nil)
        let expr = parser.combine(items, end: parser.offset(parser.chars.count))
        return (Query(expr), parser.diagnostics)
    }

    static let knownOperators: Set<String> = [
        "from", "to", "cc", "bcc", "subject", "label", "in", "is", "has", "filename", "category", "before", "after",
        "older_than", "newer_than", "larger", "smaller", "list", "deliveredto", "rfc822msgid", "older", "newer", "size",
    ]

    /// True when `word` would be read back as an operator (the serializer then quotes it).
    static func looksLikeOperator(_ word: String) -> Bool {
        guard let colon = word.firstIndex(of: ":") else { return false }
        let value = word[word.index(after: colon)...]
        return !value.isEmpty && knownOperators.contains(word[..<colon].lowercased())
    }

    /// Straight quotes and the curly ones macOS substitutes in text fields.
    static func isQuote(_ character: Character) -> Bool {
        character == "\"" || character == "\u{201C}" || character == "\u{201D}"
    }

    static func isWordBoundary(_ character: Character) -> Bool {
        character.isWhitespace || "(){}".contains(character) || isQuote(character)
    }

    private enum Item {
        case expr(QueryExpr)
        case or(offset: Int)
        case and
    }

    private struct Parser {
        let chars: [Character]
        var pos = 0
        var diagnostics: [ParseDiagnostic] = []
        private let byteOffsets: [Int]

        init(_ input: String) {
            chars = Array(input)
            var offsets = [0]
            for character in chars { offsets.append(offsets[offsets.count - 1] + String(character).utf8.count) }
            byteOffsets = offsets
        }

        func offset(_ index: Int) -> Int { byteOffsets[min(index, chars.count)] }
        var peek: Character? { pos < chars.count ? chars[pos] : nil }
        mutating func bump() { pos += 1 }

        mutating func report(_ kind: ParseDiagnostic.Kind, at index: Int) {
            diagnostics.append(ParseDiagnostic(kind: kind, offset: offset(index)))
        }

        mutating func skipWhitespace() {
            while let character = peek, character.isWhitespace { bump() }
        }

        mutating func parseSequence(close: Character?) -> [Item] {
            var items: [Item] = []
            while true {
                skipWhitespace()
                guard let character = peek else { break }
                if character == close { break }
                if character == ")" || character == "}" {
                    report(.strayClose(character), at: pos)
                    bump()
                } else if let item = parseItem() {
                    items.append(item)
                }
            }
            return items
        }

        mutating func parseItem() -> Item? {
            guard let character = peek else { return nil }
            if character == "-" {
                let after = pos + 1 < chars.count ? chars[pos + 1] : nil
                if after == nil || after?.isWhitespace == true || after == ")" || after == "}" {
                    bump() // a lone hyphen: Gmail ignores it
                    return nil
                }
                bump()
                return .expr(.negation(parsePrimary()))
            }
            if character == "(" || character == "{" || QueryParser.isQuote(character) { return .expr(parsePrimary()) }
            let start = pos
            let token = readBare()
            switch token {
            case "OR": return .or(offset: start)
            case "AND": return .and
            default: return .expr(finishBare(start: start, token: token))
            }
        }

        mutating func parsePrimary() -> QueryExpr {
            switch peek {
            case nil, ")", "}":
                return .empty
            case "(":
                return parseGroup()
            case "{":
                return parseOrGroup()
            case let character? where QueryParser.isQuote(character):
                let text = readQuoted().trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? .empty : .term(.phrase(text))
            default:
                let start = pos
                return finishBare(start: start, token: readBare())
            }
        }

        /// A bare word: up to whitespace, parenthesis, brace or quote. Always consumes at least one character.
        mutating func readBare() -> String {
            let start = pos
            while let character = peek, !QueryParser.isWordBoundary(character) { bump() }
            if pos == start { bump() }
            return String(chars[start..<pos])
        }

        /// Reads `"..."` (cursor on the opener). Without a closer it runs to the end of the input.
        mutating func readQuoted() -> String {
            let open = pos
            bump()
            let start = pos
            while let character = peek {
                if QueryParser.isQuote(character) {
                    let text = String(chars[start..<pos])
                    bump()
                    return text
                }
                bump()
            }
            report(.unterminatedQuote, at: open)
            return String(chars[start...])
        }

        mutating func parseGroup() -> QueryExpr {
            let open = pos
            bump()
            let items = parseSequence(close: ")")
            if peek == ")" { bump() } else { report(.unclosedGroup(")"), at: open) }
            return combine(items, end: offset(open))
        }

        mutating func parseOrGroup() -> QueryExpr {
            let open = pos
            bump()
            let items = parseSequence(close: "}")
            if peek == "}" { bump() } else { report(.unclosedGroup("}"), at: open) }
            // Inside `{}` every item is an alternative; loose OR and AND change nothing.
            return .disjunction(items.compactMap { if case let .expr(expr) = $0 { expr } else { nil } })
        }

        /// `OR` groups its neighbours, and the groups join with AND.
        mutating func combine(_ items: [Item], end: Int) -> QueryExpr {
            var conjuncts: [QueryExpr] = []
            var group: [QueryExpr] = []
            var pendingOr = false
            func flush() {
                if !group.isEmpty { conjuncts.append(.disjunction(group)) }
                group = []
            }
            for item in items {
                switch item {
                case let .expr(expr):
                    if !(pendingOr && !group.isEmpty) { flush() }
                    group.append(expr)
                    pendingOr = false
                case let .or(offset):
                    if group.isEmpty || pendingOr { diagnostics.append(ParseDiagnostic(kind: .danglingOr, offset: offset)) }
                    if !group.isEmpty { pendingOr = true }
                case .and:
                    pendingOr = false
                    flush()
                }
            }
            if pendingOr { diagnostics.append(ParseDiagnostic(kind: .danglingOr, offset: end)) }
            flush()
            return .conjunction(conjuncts)
        }

        mutating func finishBare(start: Int, token: String) -> QueryExpr {
            if let colon = token.firstIndex(of: ":") {
                let name = token[..<colon].lowercased()
                if QueryParser.knownOperators.contains(name) {
                    return parseOperator(start: start, name: name, rest: String(token[token.index(after: colon)...]))
                }
            }
            return .term(.word(token))
        }

        mutating func parseOperator(start: Int, name: String, rest: String) -> QueryExpr {
            if !rest.isEmpty { return buildTerm(start: start, name: name, value: rest) }
            switch peek {
            case let character? where QueryParser.isQuote(character):
                return buildTerm(start: start, name: name, value: readQuoted())
            case "(":
                return distribute(start: start, name: name, parseGroup())
            case "{":
                return distribute(start: start, name: name, parseOrGroup())
            default:
                report(.emptyOperatorValue(name), at: start)
                return .empty
            }
        }

        /// `op:(a b)` becomes `op:a op:b`; what already is an operator stays.
        mutating func distribute(start: Int, name: String, _ expr: QueryExpr) -> QueryExpr {
            switch expr {
            case let .and(items): .conjunction(items.map { distribute(start: start, name: name, $0) })
            case let .or(items): .disjunction(items.map { distribute(start: start, name: name, $0) })
            case let .not(inner): .negation(distribute(start: start, name: name, inner))
            case let .term(.word(value)), let .term(.phrase(value)): buildTerm(start: start, name: name, value: value)
            case .term: expr
            }
        }

        mutating func buildTerm(start: Int, name: String, value rawValue: String) -> QueryExpr {
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else {
                report(.emptyOperatorValue(name), at: start)
                return .empty
            }
            if let simple = QueryParser.simpleOperators[name] { return .term(simple(value)) }
            let term: QueryTerm? = switch name {
            case "before", "after": QueryParser.parseDate(value).map { .date(name == "before" ? .before : .after, $0) }
            case "older_than", "newer_than": QueryParser.parseRelative(value).map {
                .relative(name == "older_than" ? .olderThan : .newerThan, amount: $0.amount, unit: $0.unit)
            }
            case "larger", "smaller": QueryParser.parseSize(value).map { .size(name == "larger" ? .larger : .smaller, $0) }
            default: .other(name: name, value: value)
            }
            if let term { return .term(term) }
            report(.invalidOperatorValue(name: name, value: value), at: start)
            return .term(.other(name: name, value: value))
        }
    }

    private static let simpleOperators: [String: @Sendable (String) -> QueryTerm] = [
        "from": { .address(.from, $0) },
        "to": { .address(.to, $0) },
        "cc": { .address(.cc, $0) },
        "bcc": { .address(.bcc, $0) },
        "subject": { .subject($0) },
        "label": { .label($0) },
        "in": { .folder(Folder(parsing: $0)) },
        "is": { .flag(Flag(parsing: $0)) },
        "has": { .has(HasKind(parsing: $0)) },
        "filename": { .filename($0) },
        "category": { .category(Category(parsing: $0)) },
    ]

    private static func allDigits(_ text: some StringProtocol) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// `2024/03/31`, `2024-03-31`, `03/31/2024` (month first) or Unix seconds (9+ digits).
    static func parseDate(_ value: String) -> DateValue? {
        if allDigits(value) { return value.count >= 9 ? Int64(value).map(DateValue.epoch) : nil }
        let parts = value.split(omittingEmptySubsequences: false) { $0 == "/" || $0 == "-" }.map(String.init)
        guard parts.count == 3, parts.allSatisfy(allDigits) else { return nil }
        let ordered: [String]
        if parts[0].count == 4 {
            ordered = [parts[0], parts[1], parts[2]]
        } else if parts[2].count == 4 {
            ordered = [parts[2], parts[0], parts[1]]
        } else {
            return nil
        }
        guard let year = Int(ordered[0]), let month = Int(ordered[1]), let day = Int(ordered[2]),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        return .ymd(year: year, month: month, day: day)
    }

    /// `7d`, `2m`, `1y`.
    static func parseRelative(_ value: String) -> (amount: Int, unit: TimeUnit)? {
        guard let last = value.last?.lowercased().first else { return nil }
        let unit: TimeUnit
        switch last {
        case "d": unit = .day
        case "m": unit = .month
        case "y": unit = .year
        default: return nil
        }
        let digits = value.dropLast()
        guard allDigits(digits), let amount = Int(digits) else { return nil }
        return (amount, unit)
    }

    /// `1000000`, `500K`, `10M`, `1G`.
    static func parseSize(_ value: String) -> Size? {
        guard let last = value.last?.lowercased().first else { return nil }
        let (digits, unit): (Substring, SizeUnit) = switch last {
        case "k": (value.dropLast(), .kilobytes)
        case "m": (value.dropLast(), .megabytes)
        case "g": (value.dropLast(), .gigabytes)
        default: (value[...], .bytes)
        }
        guard allDigits(digits), let amount = UInt64(digits) else { return nil }
        return Size(amount: amount, unit: unit)
    }
}
