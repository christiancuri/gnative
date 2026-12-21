import Foundation
import GNCore

extension FilterDraft {
    /// "Filter Messages Like These…": a filter that matches the sender and the subject of a message. Prefixes like "Re:" and "Fwd:"
    /// are dropped (they change from reply to reply), and quotes are removed so the Gmail search stays valid.
    public static func matching(senderEmail: String?, subject: String?) -> FilterDraft {
        var draft = FilterDraft()
        draft.from = (senderEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        draft.subject = cleanSubject(subject ?? "")
        return draft
    }

    static func cleanSubject(_ subject: String) -> String {
        var text = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        while let range = text.range(of: #"^(re|fwd?|enc|res|aw|tr)\s*:\s*"#, options: [.regularExpression, .caseInsensitive]) {
            text.removeSubrange(range)
        }
        return text.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
