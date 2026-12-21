import Foundation

/// The words and numbers of the menu bar item.
public enum MenuBarText {
    /// The counter stops here: more than this reads "50+".
    public static let maxShown = 50
    public static let codesHeader = "Codes from the last 15 minutes"
    public static let noCodes = "No recent codes"
    public static let signInLink = "Sign-in link"

    /// Next to the icon: nothing without unread mail.
    public static func count(_ unread: Int) -> String {
        switch unread {
        case ...0: ""
        case ...maxShown: String(unread)
        default: "\(maxShown)+"
        }
    }

    /// The first line of the menu.
    public static func title(_ unread: Int) -> String {
        switch unread {
        case ...0: "No Unread Messages"
        case 1: "1 Unread Message"
        default: "\(count(unread)) Unread Messages"
        }
    }
}

/// A sign-in code or link that arrived in a message.
public struct LoginCodeArrival: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case code(String)
        case link(URL)
    }

    public var accountID: AccountID
    public var threadID: String
    public var messageID: String
    public var sender: String
    /// The sender's address, to look its logo up; `nil` when unknown.
    public var senderAddress: String?
    public var kind: Kind
    public var receivedAt: Date

    public init(
        accountID: AccountID, threadID: String, messageID: String, sender: String, senderAddress: String? = nil, kind: Kind, receivedAt: Date
    ) {
        self.accountID = accountID
        self.threadID = threadID
        self.messageID = messageID
        self.sender = sender
        self.senderAddress = senderAddress
        self.kind = kind
        self.receivedAt = receivedAt
    }

    /// "482 913": a code of six digits is shown in two groups of three; other lengths as they are.
    public var displayCode: String? {
        guard case let .code(value) = kind else { return nil }
        guard value.count == 6, value.allSatisfy(\.isNumber) else { return value }
        return "\(value.prefix(3)) \(value.suffix(3))"
    }
}

/// The codes the menu bar item lists: the last 15 minutes, newest first, at most eight, one per message.
public struct RecentCodes: Sendable {
    public static let window: TimeInterval = 15 * 60
    public static let limit = 8

    private var items: [LoginCodeArrival] = []

    public init() {}

    public mutating func record(_ arrival: LoginCodeArrival) {
        items.removeAll { $0.messageID == arrival.messageID && $0.accountID == arrival.accountID }
        items.append(arrival)
        items.sort { $0.receivedAt > $1.receivedAt }
        if items.count > Self.limit * 2 { items.removeLast(items.count - Self.limit * 2) }
    }

    public func current(now: Date) -> [LoginCodeArrival] {
        Array(items.filter { now.timeIntervalSince($0.receivedAt) <= Self.window }.prefix(Self.limit))
    }
}
