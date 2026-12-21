import Foundation

/// The "Code Requested" banner at the top of a conversation: the sign-in code (or magic link) of the newest message that has one.
public struct LoginCodeBanner: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case code(String)
        case link(URL)
    }

    public var kind: Kind
    public var messageID: String
    public var receivedAt: Date
    public var senderName: String

    /// After this many seconds a code is shown with a "May have expired" hint.
    public static let expiryAge: TimeInterval = 15 * 60

    public init(kind: Kind, messageID: String, receivedAt: Date, senderName: String) {
        self.kind = kind
        self.messageID = messageID
        self.receivedAt = receivedAt
        self.senderName = senderName
    }

    /// The code or link of the newest message that has one. Drafts do not count. Nil when no message has one.
    public static func latest(in messages: [ConversationMessage]) -> LoginCodeBanner? {
        var best: LoginCodeBanner?
        for message in messages where !message.isDraft && !message.sender.isMe {
            let kind: Kind
            if let code = message.loginCode { kind = .code(code) } else if let link = message.loginLink { kind = .link(link) } else { continue }
            if let current = best, current.receivedAt > message.date { continue }
            best = LoginCodeBanner(kind: kind, messageID: message.id, receivedAt: message.date, senderName: message.sender.displayName)
        }
        return best
    }

    public func age(now: Date) -> TimeInterval { max(0, now.timeIntervalSince(receivedAt)) }

    public func isLikelyExpired(now: Date) -> Bool { age(now: now) > Self.expiryAge }

    /// "just now", "2 min ago", "1 hr ago", "3 days ago".
    public static func relativeText(age: TimeInterval) -> String {
        let seconds = max(0, Int(age))
        switch seconds {
        case ..<60: return "just now"
        case ..<3600: return "\(seconds / 60) min ago"
        case ..<86400:
            let hours = seconds / 3600
            return "\(hours) hr ago"
        default:
            let days = seconds / 86400
            return days == 1 ? "1 day ago" : "\(days) days ago"
        }
    }

    /// "from the latest email · 2 min ago".
    public func caption(now: Date) -> String { "from the latest email · \(Self.relativeText(age: age(now: now)))" }

    /// The characters of a code in groups for display: six digits show as 3 + 3, eight as 4 + 4, anything else in one group.
    public static func groups(of code: String) -> [[Character]] {
        let chars = Array(code)
        switch chars.count {
        case 6: return [Array(chars[0..<3]), Array(chars[3...])]
        case 8: return [Array(chars[0..<4]), Array(chars[4...])]
        default: return [chars]
        }
    }

    /// "Login code 8 1 1 5 2 3".
    public static func accessibilityLabel(code: String) -> String {
        "Login code " + code.map(String.init).joined(separator: " ")
    }
}
