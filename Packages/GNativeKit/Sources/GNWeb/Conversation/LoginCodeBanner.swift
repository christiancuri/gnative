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
    /// How many messages of the thread carry a code or link; the caption only names "the latest email" when there are several.
    public var codeMessageCount: Int

    public init(kind: Kind, messageID: String, receivedAt: Date, senderName: String, codeMessageCount: Int = 1) {
        self.kind = kind
        self.messageID = messageID
        self.receivedAt = receivedAt
        self.senderName = senderName
        self.codeMessageCount = codeMessageCount
    }

    /// The code or link of the newest message that has one. Drafts do not count. Nil when no message has one.
    public static func latest(in messages: [ConversationMessage]) -> LoginCodeBanner? {
        var best: LoginCodeBanner?
        var count = 0
        for message in messages where !message.isDraft && !message.sender.isMe {
            let kind: Kind
            if let code = message.loginCode { kind = .code(code) } else if let link = message.loginLink { kind = .link(link) } else { continue }
            count += 1
            if let current = best, current.receivedAt > message.date { continue }
            best = LoginCodeBanner(kind: kind, messageID: message.id, receivedAt: message.date, senderName: message.sender.displayName)
        }
        best?.codeMessageCount = count
        return best
    }

    /// "from the latest email" when the thread has several code emails; nothing when there is one.
    public var caption: String? { codeMessageCount > 1 ? "from the latest email" : nil }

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
