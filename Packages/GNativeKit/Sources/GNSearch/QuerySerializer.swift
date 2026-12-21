import Foundation

extension QueryExpr {
    /// The Gmail search string for this tree (canonical form, not what the user typed): `{a b}` becomes `a OR b`,
    /// `op:(a b)` becomes `op:a op:b`, operators are lowercase, and mixed AND/OR always get parentheses. Parsing the
    /// output gives the same tree.
    public var gmailString: String {
        var out = ""
        QuerySerializer.write(self, context: .top, into: &out)
        return out
    }
}

extension Query {
    /// The `q` for `threads.list`.
    public var gmailString: String { expression.gmailString }
}

extension QueryTerm {
    public var gmailString: String {
        var out = ""
        QuerySerializer.write(self, into: &out)
        return out
    }
}

enum QuerySerializer {
    enum Context { case top, inAnd, inOr }

    static func write(_ expr: QueryExpr, context: Context, into out: inout String) {
        switch expr {
        case let .term(term):
            write(term, into: &out)
        case let .not(inner):
            out += "-"
            if case let .term(term) = inner {
                write(term, into: &out)
            } else {
                out += "("
                write(inner, context: .top, into: &out)
                out += ")"
            }
        case let .and(items):
            writeGroup(items, separator: " ", context: .inAnd, parenthesize: context == .inOr, into: &out)
        case let .or(items):
            writeGroup(items, separator: " OR ", context: .inOr, parenthesize: context == .inAnd, into: &out)
        }
    }

    private static func writeGroup(_ items: [QueryExpr], separator: String, context: Context, parenthesize: Bool, into out: inout String) {
        let items = items.filter { !$0.isEmpty }
        let wrap = items.count > 1 && parenthesize
        if wrap { out += "(" }
        for (index, item) in items.enumerated() {
            if index > 0 { out += separator }
            write(item, context: context, into: &out)
        }
        if wrap { out += ")" }
    }

    static func write(_ term: QueryTerm, into out: inout String) {
        switch term {
        case let .word(word): writeWord(word, into: &out)
        case let .phrase(phrase): writeQuoted(phrase, into: &out)
        case let .address(field, value): writeOperator(field.rawValue, value, into: &out)
        case let .subject(value): writeOperator("subject", value, into: &out)
        case let .label(value): writeOperator("label", value, into: &out)
        case let .folder(folder): writeOperator("in", folder.text, into: &out)
        case let .flag(flag): writeOperator("is", flag.text, into: &out)
        case let .has(kind): writeOperator("has", kind.text, into: &out)
        case let .filename(value): writeOperator("filename", value, into: &out)
        case let .category(category): writeOperator("category", category.text, into: &out)
        case let .date(op, value): writeOperator(op.rawValue, format(value), into: &out)
        case let .relative(op, amount, unit): writeOperator(op.rawValue, "\(amount)\(unit.suffix)", into: &out)
        case let .size(op, size): writeOperator(op.rawValue, format(size), into: &out)
        case let .other(name, value): writeOperator(name, value, into: &out)
        }
    }

    private static func pad(_ number: Int, _ width: Int) -> String {
        String(repeating: "0", count: max(0, width - String(number).count)) + String(number)
    }

    private static func format(_ value: DateValue) -> String {
        switch value {
        case let .ymd(year, month, day): "\(pad(year, 4))/\(pad(month, 2))/\(pad(day, 2))"
        case let .epoch(seconds): String(seconds)
        }
    }

    private static func format(_ size: Size) -> String {
        let suffix = switch size.unit {
        case .bytes: ""
        case .kilobytes: "K"
        case .megabytes: "M"
        case .gigabytes: "G"
        }
        return "\(size.amount)\(suffix)"
    }

    /// Quoted when, bare, it would be read as something else.
    private static func writeWord(_ word: String, into out: inout String) {
        let needsQuotes = word.isEmpty || word.hasPrefix("-") || word == "OR" || word == "AND"
            || word.contains(where: QueryParser.isWordBoundary) || QueryParser.looksLikeOperator(word)
        if needsQuotes { writeQuoted(word, into: &out) } else { out += word }
    }

    /// Gmail has no escape for quotes: the ones inside the text are dropped.
    private static func writeQuoted(_ text: String, into out: inout String) {
        out += "\"" + String(text.filter { !QueryParser.isQuote($0) }) + "\""
    }

    private static func writeOperator(_ name: String, _ value: String, into out: inout String) {
        out += name + ":"
        if value.isEmpty || value.contains(where: QueryParser.isWordBoundary) { writeQuoted(value, into: &out) } else { out += value }
    }
}
