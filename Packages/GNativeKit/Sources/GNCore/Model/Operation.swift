import Foundation

/// What a journal entry does. Open set: the sync layer decides how to replay each kind remotely.
public struct OperationKind: RawRepresentable, Hashable, Sendable, Codable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let archive = OperationKind(rawValue: "archive")
    public static let trash = OperationKind(rawValue: "trash")
    public static let spam = OperationKind(rawValue: "spam")
    public static let markRead = OperationKind(rawValue: "mark_read")
    public static let markUnread = OperationKind(rawValue: "mark_unread")
    public static let star = OperationKind(rawValue: "star")
    public static let unstar = OperationKind(rawValue: "unstar")
    public static let move = OperationKind(rawValue: "move")
    public static let label = OperationKind(rawValue: "label")
    public static let snooze = OperationKind(rawValue: "snooze")
}

/// Label delta of one message.
public struct OperationChange: Hashable, Sendable, Codable {
    public var messageID: String
    public var add: [String]
    public var remove: [String]

    public init(messageID: String, add: [String] = [], remove: [String] = []) {
        self.messageID = messageID
        self.add = add
        self.remove = remove
    }

    public var isEmpty: Bool { add.isEmpty && remove.isEmpty }

    /// The delta that undoes this one.
    public var inverted: OperationChange {
        OperationChange(messageID: messageID, add: remove, remove: add)
    }
}

/// A durable journal entry: applied to the local store at once, replayed to Gmail later, undoable.
public struct MailOperation: Hashable, Sendable, Codable, Identifiable {
    public enum Status: String, Sendable, Codable {
        case pending
        case inFlight = "in_flight"
        case applied
        case reverted
        case cancelled
    }

    public var id: Int64
    public var accountID: AccountID
    public var kind: OperationKind
    /// The deltas that actually changed local state (what makes the inverse exact).
    public var changes: [OperationChange]
    public var status: Status
    public var attempts: Int
    public var lastError: String?
    /// The entry this one reverses.
    public var inverseOf: Int64?
    /// Already undone by the user.
    public var isUndone: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: Int64,
        accountID: AccountID,
        kind: OperationKind,
        changes: [OperationChange],
        status: Status = .pending,
        attempts: Int = 0,
        lastError: String? = nil,
        inverseOf: Int64? = nil,
        isUndone: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.accountID = accountID
        self.kind = kind
        self.changes = changes
        self.status = status
        self.attempts = attempts
        self.lastError = lastError
        self.inverseOf = inverseOf
        self.isUndone = isUndone
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
