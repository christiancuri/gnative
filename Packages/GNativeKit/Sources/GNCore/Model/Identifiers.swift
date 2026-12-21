import Foundation

/// Stable identifier of an account. Generated once (UUID) and never derived from the email, so it
/// survives an address rename and is what notifications, selection and the store key off.
public struct AccountID: Hashable, Sendable, Codable, RawRepresentable, CustomStringConvertible, Comparable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    /// A fresh random identifier.
    public static func generate() -> AccountID {
        AccountID(UUID().uuidString)
    }

    public var description: String { rawValue }

    public static func < (lhs: AccountID, rhs: AccountID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Gmail system label identifiers used across the app.
public enum SystemLabel {
    public static let inbox = "INBOX"
    public static let sent = "SENT"
    public static let draft = "DRAFT"
    public static let trash = "TRASH"
    public static let spam = "SPAM"
    public static let unread = "UNREAD"
    public static let starred = "STARRED"
    public static let important = "IMPORTANT"
}
