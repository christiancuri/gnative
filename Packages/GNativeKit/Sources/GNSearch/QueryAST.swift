import Foundation

/// Operator field of `from:`, `to:`, `cc:` and `bcc:`.
public enum AddressField: String, Hashable, Sendable, CaseIterable {
    case from
    case to
    case cc
    case bcc
}

/// A value of a keyword operator (`in:`, `is:`, `has:`, `category:`): the known ones, or `other` with the text as typed
/// (Gmail decides what to do with it).
protocol KeywordValue: Hashable, Sendable {
    static var known: [(text: String, value: Self)] { get }
    static func makeOther(_ text: String) -> Self
    var otherText: String? { get }
}

extension KeywordValue {
    /// Case-insensitive; unknown values keep their original text.
    init(parsing text: String) {
        let lower = text.lowercased()
        self = Self.known.first { $0.text == lower }?.value ?? Self.makeOther(text)
    }

    /// The value as Gmail writes it.
    public var text: String {
        if let other = otherText { return other }
        return Self.known.first { $0.value == self }?.text ?? ""
    }

    public var isKnown: Bool { otherText == nil }
}

public enum Folder: KeywordValue {
    case inbox, sent, drafts, trash, spam, starred, snoozed, important, chats, scheduled, anywhere
    case other(String)

    static let known: [(text: String, value: Folder)] = [
        ("inbox", .inbox), ("sent", .sent), ("drafts", .drafts), ("trash", .trash), ("spam", .spam), ("starred", .starred),
        ("snoozed", .snoozed), ("important", .important), ("chats", .chats), ("scheduled", .scheduled), ("anywhere", .anywhere),
    ]
    static func makeOther(_ text: String) -> Folder { .other(text) }
    var otherText: String? { if case let .other(text) = self { text } else { nil } }
}

public enum Flag: KeywordValue {
    case unread, read, starred, important, snoozed, muted, chat
    case other(String)

    static let known: [(text: String, value: Flag)] = [
        ("unread", .unread), ("read", .read), ("starred", .starred), ("important", .important),
        ("snoozed", .snoozed), ("muted", .muted), ("chat", .chat),
    ]
    static func makeOther(_ text: String) -> Flag { .other(text) }
    var otherText: String? { if case let .other(text) = self { text } else { nil } }
}

public enum HasKind: KeywordValue {
    case attachment, drive, document, spreadsheet, presentation, youtube, userLabels, noUserLabels
    case other(String)

    static let known: [(text: String, value: HasKind)] = [
        ("attachment", .attachment), ("drive", .drive), ("document", .document), ("spreadsheet", .spreadsheet),
        ("presentation", .presentation), ("youtube", .youtube), ("userlabels", .userLabels), ("nouserlabels", .noUserLabels),
    ]
    static func makeOther(_ text: String) -> HasKind { .other(text) }
    var otherText: String? { if case let .other(text) = self { text } else { nil } }
}

public enum Category: KeywordValue {
    case primary, social, promotions, updates, forums, reservations, purchases
    case other(String)

    static let known: [(text: String, value: Category)] = [
        ("primary", .primary), ("social", .social), ("promotions", .promotions), ("updates", .updates),
        ("forums", .forums), ("reservations", .reservations), ("purchases", .purchases),
    ]
    static func makeOther(_ text: String) -> Category { .other(text) }
    var otherText: String? { if case let .other(text) = self { text } else { nil } }
}

public enum DateOp: String, Hashable, Sendable {
    case before
    case after
}

public enum DateValue: Hashable, Sendable {
    case ymd(year: Int, month: Int, day: Int)
    /// Seconds since the Unix epoch.
    case epoch(Int64)
}

public enum RelativeOp: String, Hashable, Sendable {
    case olderThan = "older_than"
    case newerThan = "newer_than"
}

public enum TimeUnit: Hashable, Sendable {
    case day, month, year

    public var suffix: Character {
        switch self {
        case .day: "d"
        case .month: "m"
        case .year: "y"
        }
    }
}

public enum SizeOp: String, Hashable, Sendable {
    case larger
    case smaller
}

public enum SizeUnit: Hashable, Sendable {
    case bytes, kilobytes, megabytes, gigabytes
}

public struct Size: Hashable, Sendable {
    public var amount: UInt64
    public var unit: SizeUnit

    public init(amount: UInt64, unit: SizeUnit) {
        self.amount = amount
        self.unit = unit
    }

    /// 1024-based, saturating.
    public var bytes: UInt64 {
        let factor: UInt64 = switch unit {
        case .bytes: 1
        case .kilobytes: 1 << 10
        case .megabytes: 1 << 20
        case .gigabytes: 1 << 30
        }
        let (product, overflow) = amount.multipliedReportingOverflow(by: factor)
        return overflow ? UInt64.max : product
    }
}

public enum QueryTerm: Hashable, Sendable {
    case word(String)
    case phrase(String)
    case address(AddressField, String)
    case subject(String)
    case label(String)
    case folder(Folder)
    case flag(Flag)
    case has(HasKind)
    case filename(String)
    case category(Category)
    case date(DateOp, DateValue)
    case relative(RelativeOp, amount: Int, unit: TimeUnit)
    case size(SizeOp, Size)
    /// An operator this model does not interpret, kept as typed and sent to the server untouched.
    case other(name: String, value: String)
}

/// Boolean tree of a Gmail search: `and` (juxtaposition), `or` (`OR`, `{}`), `not` (prefix `-`) and terms. Build it with
/// the static constructors, which flatten nested groups of the same kind and drop empty items.
public indirect enum QueryExpr: Hashable, Sendable {
    case and([QueryExpr])
    case or([QueryExpr])
    case not(QueryExpr)
    case term(QueryTerm)

    public static var empty: QueryExpr { .and([]) }

    public var isEmpty: Bool {
        if case let .and(items) = self { items.isEmpty } else { false }
    }

    public static func conjunction(_ items: [QueryExpr]) -> QueryExpr {
        var flat: [QueryExpr] = []
        for item in items {
            if case let .and(inner) = item { flat += inner } else { flat.append(item) }
        }
        switch flat.count {
        case 0: return .empty
        case 1: return flat[0]
        default: return .and(flat)
        }
    }

    public static func disjunction(_ items: [QueryExpr]) -> QueryExpr {
        var flat: [QueryExpr] = []
        for item in items where !item.isEmpty {
            if case let .or(inner) = item { flat += inner } else { flat.append(item) }
        }
        switch flat.count {
        case 0: return .empty
        case 1: return flat[0]
        default: return .or(flat)
        }
    }

    /// `-(-x)` is `x`; negating nothing is nothing.
    public static func negation(_ expr: QueryExpr) -> QueryExpr {
        if case let .not(inner) = expr { return inner }
        return expr.isEmpty ? expr : .not(expr)
    }
}

/// A parsed search. An empty query matches everything.
public struct Query: Hashable, Sendable {
    public var expression: QueryExpr

    public init(_ expression: QueryExpr = .empty) {
        self.expression = expression
    }

    public var isEmpty: Bool { expression.isEmpty }
}
