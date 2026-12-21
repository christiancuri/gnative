import Foundation

public struct Draft: Hashable, Sendable, Codable, Identifiable {
    public enum SyncState: String, Sendable, Codable {
        case localOnly = "local_only"
        case synced
        case dirty
    }

    /// Local id, stable for the UI.
    public var id: String
    public var accountID: AccountID
    /// Gmail draft id, once it exists remotely.
    public var remoteID: String?
    public var messageID: String?
    public var threadID: String?
    public var subject: String
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    public var bcc: [EmailAddress]
    public var bodyHTML: String
    public var syncState: SyncState
    /// The user discarded it; the remote delete has not run yet.
    public var isDiscarded: Bool
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        accountID: AccountID,
        remoteID: String? = nil,
        messageID: String? = nil,
        threadID: String? = nil,
        subject: String = "",
        to: [EmailAddress] = [],
        cc: [EmailAddress] = [],
        bcc: [EmailAddress] = [],
        bodyHTML: String = "",
        syncState: SyncState = .localOnly,
        isDiscarded: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.accountID = accountID
        self.remoteID = remoteID
        self.messageID = messageID
        self.threadID = threadID
        self.subject = subject
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.bodyHTML = bodyHTML
        self.syncState = syncState
        self.isDiscarded = isDiscarded
        self.updatedAt = updatedAt
    }
}

/// A queued send. `pending` waits out the undo window; `sending` was attempted (maybe with an
/// uncertain result); `failed` waits for the user; `sent` and `cancelled` are final.
public struct OutboxSend: Hashable, Sendable, Codable, Identifiable {
    public enum State: String, Sendable, Codable {
        case pending
        case sending
        case sent
        case failed
        case cancelled
    }

    public var id: Int64
    public var accountID: AccountID
    public var draftID: String
    public var messageIDHeader: String
    /// Value of the X-Gnative-Send-Id header, to look the message up in Sent after an ambiguous send.
    public var token: String
    public var mime: Data
    public var threadID: String?
    public var state: State
    public var attempts: Int
    /// The last attempt may have reached Gmail: check before retrying.
    public var isUncertain: Bool
    public var sendAt: Date
    public var lastError: String?
    public var sentMessageID: String?
    public var sentThreadID: String?
    public var firstAttemptAt: Date?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: Int64 = 0,
        accountID: AccountID,
        draftID: String,
        messageIDHeader: String,
        token: String,
        mime: Data,
        threadID: String? = nil,
        state: State = .pending,
        attempts: Int = 0,
        isUncertain: Bool = false,
        sendAt: Date,
        lastError: String? = nil,
        sentMessageID: String? = nil,
        sentThreadID: String? = nil,
        firstAttemptAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.accountID = accountID
        self.draftID = draftID
        self.messageIDHeader = messageIDHeader
        self.token = token
        self.mime = mime
        self.threadID = threadID
        self.state = state
        self.attempts = attempts
        self.isUncertain = isUncertain
        self.sendAt = sendAt
        self.lastError = lastError
        self.sentMessageID = sentMessageID
        self.sentThreadID = sentThreadID
        self.firstAttemptAt = firstAttemptAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
