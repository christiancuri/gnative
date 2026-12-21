import Foundation
import GNCore
import GNStore

/// What the local store can evaluate of a query.
struct LocalTranslation {
    var expression: SearchExpression
    /// False when something was ignored (unsupported operator) or approximated (To/Cc/Bcc against the combined recipients
    /// column): the server answer then matters more than the local one.
    var isExact: Bool
}

/// Account facts the translation needs.
struct TranslationContext {
    /// The account's own address, for `from:me` and `to:me`.
    var me: String?
    var labels: [GNCore.Label]
    var now: Date
    var calendar: Calendar
}

/// Maps the Gmail query tree to a store expression (FTS for text, SQL conditions for the rest).
struct LocalTranslator {
    let context: TranslationContext
    private(set) var isExact = true

    static func translate(_ query: Query, context: TranslationContext) -> LocalTranslation {
        var translator = LocalTranslator(context: context)
        let expression = translator.expression(query.expression)
        return LocalTranslation(expression: expression, isExact: translator.isExact)
    }

    private mutating func expression(_ expr: QueryExpr) -> SearchExpression {
        switch expr {
        case let .and(items): return .and(items.map { expression($0) })
        case let .or(items): return .or(items.map { expression($0) })
        case let .not(inner): return .not(expression(inner))
        case let .term(term): return translate(term) ?? unsupported()
        }
    }

    /// An ignored condition matches everything locally (and flags the result as not exact).
    private mutating func unsupported() -> SearchExpression {
        isExact = false
        return .all
    }

    private mutating func translate(_ term: QueryTerm) -> SearchExpression? {
        switch term {
        case let .word(value), let .phrase(value):
            return textTerm(String(value.drop { $0 == "+" }), field: nil)
        case let .subject(value):
            return textTerm(value, field: .subject)
        case let .address(field, value):
            return address(field, value)
        case let .label(value):
            return .condition(.label(resolveLabel(value)))
        case let .folder(folder):
            return translate(folder)
        case let .flag(flag):
            return translate(flag)
        case let .has(kind):
            return kind == .attachment ? .condition(.hasAttachment) : nil
        case let .filename(value):
            return .condition(.filename(value))
        case let .category(category):
            return .condition(.label("CATEGORY_" + categoryLabel(category)))
        case let .date(op, value):
            return date(value).map { op == .before ? .condition(.before($0)) : .condition(.after($0)) }
        case let .relative(op, amount, unit):
            return relative(op, amount: amount, unit: unit)
        case let .size(op, size):
            let bytes = Int(clamping: size.bytes)
            return op == .larger ? .condition(.larger(bytes)) : .condition(.smaller(bytes))
        case .other:
            return nil
        }
    }

    private func textTerm(_ value: String, field: SearchField?) -> SearchExpression {
        .text(SearchTerm(value, field: field))
    }

    private mutating func address(_ field: AddressField, _ value: String) -> SearchExpression? {
        var address = value
        if value.caseInsensitiveCompare("me") == .orderedSame {
            guard let me = context.me else { return nil }
            address = me
        }
        if field == .from { return textTerm(address, field: .sender) }
        isExact = false // To, Cc and Bcc share one indexed column
        return textTerm(address, field: .recipients)
    }

    private func translate(_ folder: Folder) -> SearchExpression? {
        switch folder {
        case .inbox: .condition(.label(SystemLabel.inbox))
        case .sent: .condition(.label(SystemLabel.sent))
        case .drafts: .condition(.label(SystemLabel.draft))
        case .trash: .condition(.label(SystemLabel.trash))
        case .spam: .condition(.label(SystemLabel.spam))
        case .starred: .condition(.label(SystemLabel.starred))
        case .important: .condition(.label(SystemLabel.important))
        case .chats: .condition(.label("CHAT"))
        case .anywhere: SearchExpression.all
        case .snoozed, .scheduled: nil
        case let .other(name): .condition(.label(resolveLabel(name)))
        }
    }

    private func translate(_ flag: Flag) -> SearchExpression? {
        switch flag {
        case .unread: .condition(.label(SystemLabel.unread))
        case .read: .not(.condition(.label(SystemLabel.unread)))
        case .starred: .condition(.label(SystemLabel.starred))
        case .important: .condition(.label(SystemLabel.important))
        case .snoozed, .muted, .chat, .other: nil
        }
    }

    private func categoryLabel(_ category: Category) -> String {
        category == .primary ? "PERSONAL" : category.text.uppercased()
    }

    private func date(_ value: DateValue) -> Date? {
        switch value {
        case let .epoch(seconds):
            return Date(timeIntervalSince1970: TimeInterval(seconds))
        case let .ymd(year, month, day):
            return context.calendar.date(from: DateComponents(year: year, month: month, day: day))
        }
    }

    private func relative(_ op: RelativeOp, amount: Int, unit: TimeUnit) -> SearchExpression? {
        let component: Calendar.Component = switch unit {
        case .day: .day
        case .month: .month
        case .year: .year
        }
        guard let boundary = context.calendar.date(byAdding: component, value: -amount, to: context.now) else { return nil }
        return op == .olderThan ? .condition(.before(boundary)) : .condition(.after(boundary))
    }

    /// `label:` takes a name with spaces written as hyphens (or an id): find the label id.
    func resolveLabel(_ value: String) -> String {
        let normalized = Self.normalize(value)
        let system = [
            "inbox": SystemLabel.inbox, "sent": SystemLabel.sent, "drafts": SystemLabel.draft, "draft": SystemLabel.draft,
            "trash": SystemLabel.trash, "spam": SystemLabel.spam, "starred": SystemLabel.starred,
            "important": SystemLabel.important, "unread": SystemLabel.unread,
        ]
        if let id = system[normalized] { return id }
        if let match = context.labels.first(where: { $0.id == value || Self.normalize($0.name) == normalized }) { return match.id }
        return value
    }

    static func normalize(_ name: String) -> String {
        name.lowercased().map { $0.isWhitespace || $0 == "/" ? "-" : $0 }.reduce(into: "") { $0.append($1) }
    }
}

extension QueryExpr {
    /// True when the query has an `in:` term anywhere (it then decides the folder, not the scope).
    var hasFolderTerm: Bool {
        switch self {
        case let .and(items), let .or(items): items.contains { $0.hasFolderTerm }
        case let .not(inner): inner.hasFolderTerm
        case let .term(term): if case .folder = term { true } else { false }
        }
    }

    /// Terms that should be highlighted in the subject: plain text and subject values, outside negations.
    var highlightTerms: [String] {
        var seen = Set<String>()
        var out: [String] = []
        collectHighlights(negated: false, into: &out)
        return out.filter { seen.insert($0.lowercased()).inserted }
    }

    private func collectHighlights(negated: Bool, into out: inout [String]) {
        switch self {
        case let .and(items), let .or(items):
            for item in items { item.collectHighlights(negated: negated, into: &out) }
        case let .not(inner):
            inner.collectHighlights(negated: !negated, into: &out)
        case let .term(term):
            guard !negated else { return }
            switch term {
            case let .word(text): out.append(String(text.drop { $0 == "+" }))
            case let .phrase(text), let .subject(text): out.append(text)
            default: break
            }
        }
    }
}
