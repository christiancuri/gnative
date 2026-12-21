import Foundation
import GNCore

/// "Narrow it down": up to three operators that would cut the current results, picked from what they contain.
enum NarrowIt {
    static let maxSuggestions = 3

    /// `labelNames` maps (account, label id) to the user label name; system labels are left out.
    static func suggestions(
        for query: Query,
        results: [MailThread],
        labelNames: [AccountID: [String: String]]
    ) -> [NarrowSuggestion] {
        guard results.count > 1 else { return [] }
        let present = operatorsPresent(in: query.expression)
        var out: [NarrowSuggestion] = []
        if !present.contains("from"), let sender = topSender(results) { out.append(sender) }
        if !present.contains("has") {
            let withAttachments = results.filter(\.hasAttachments).count
            if withAttachments > 0, withAttachments < results.count {
                out.append(NarrowSuggestion(kind: .attachment, operatorText: "has:attachment", title: "Has attachment", matchCount: withAttachments))
            }
        }
        if !present.contains("label"), let label = topLabel(results, names: labelNames) { out.append(label) }
        if !present.contains("is") {
            let unread = results.filter(\.isUnread).count
            if unread > 0, unread < results.count {
                out.append(NarrowSuggestion(kind: .unread, operatorText: "is:unread", title: "Unread", matchCount: unread))
            }
        }
        return Array(out.prefix(maxSuggestions))
    }

    private static func topSender(_ results: [MailThread]) -> NarrowSuggestion? {
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        for thread in results {
            for email in Set(thread.participants.map { $0.email.lowercased() }) { counts[email, default: 0] += 1 }
            for person in thread.participants { names[person.email.lowercased()] = person.name }
        }
        guard let best = counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), best.value >= 2 else { return nil }
        return NarrowSuggestion(
            kind: .sender,
            operatorText: QueryTerm.address(.from, best.key).gmailString,
            title: names[best.key].flatMap { $0 } ?? best.key,
            matchCount: best.value
        )
    }

    private static func topLabel(_ results: [MailThread], names: [AccountID: [String: String]]) -> NarrowSuggestion? {
        var counts: [String: Int] = [:]
        for thread in results {
            let userLabels = thread.labelIDs.compactMap { names[thread.accountID]?[$0] }
            for name in Set(userLabels) { counts[name, default: 0] += 1 }
        }
        guard let best = counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), best.value >= 1, best.value < results.count else { return nil }
        let value = LocalTranslator.normalize(best.key)
        return NarrowSuggestion(kind: .label, operatorText: QueryTerm.label(value).gmailString, title: best.key, matchCount: best.value)
    }

    private static func operatorsPresent(in expr: QueryExpr) -> Set<String> {
        switch expr {
        case let .and(items), let .or(items):
            return items.reduce(into: Set<String>()) { $0.formUnion(operatorsPresent(in: $1)) }
        case let .not(inner):
            return operatorsPresent(in: inner)
        case let .term(term):
            switch term {
            case .address(.from, _): return ["from"]
            case .has: return ["has"]
            case .label: return ["label"]
            case .flag: return ["is"]
            default: return []
            }
        }
    }
}
