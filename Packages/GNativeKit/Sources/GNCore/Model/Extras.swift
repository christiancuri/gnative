import Foundation

/// A local signature ("On My Mac"). Global to the app.
public struct Signature: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var bodyHTML: String
    public var position: Int

    public init(id: String = UUID().uuidString, name: String, bodyHTML: String = "", position: Int = 0) {
        self.id = id
        self.name = name
        self.bodyHTML = bodyHTML
        self.position = position
    }
}

/// Which signature applies to a sending address: one for new messages, one for replies.
public struct SignatureAssignment: Hashable, Sendable, Codable {
    public var accountID: AccountID
    public var address: String
    public var newMessageSignatureID: String?
    public var replySignatureID: String?

    public init(accountID: AccountID, address: String, newMessageSignatureID: String? = nil, replySignatureID: String? = nil) {
        self.accountID = accountID
        self.address = address
        self.newMessageSignatureID = newMessageSignatureID
        self.replySignatureID = replySignatureID
    }
}

/// A local message template. Global to the app.
public struct Template: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var subject: String?
    public var bodyHTML: String
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    public var bcc: [EmailAddress]
    public var position: Int

    public init(
        id: String = UUID().uuidString,
        name: String,
        subject: String? = nil,
        bodyHTML: String = "",
        to: [EmailAddress] = [],
        cc: [EmailAddress] = [],
        bcc: [EmailAddress] = [],
        position: Int = 0
    ) {
        self.id = id
        self.name = name
        self.subject = subject
        self.bodyHTML = bodyHTML
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.position = position
    }
}

/// The thread left the Inbox and comes back at `until`.
public struct Snooze: Hashable, Sendable, Codable {
    public var accountID: AccountID
    public var threadID: String
    public var until: Date
    public var createdAt: Date
    /// Labels to put back when it wakes up.
    public var restoreLabelIDs: [String]
    /// The journal entry that archived it: undoing that entry cancels the snooze.
    public var operationID: Int64?
    /// Gmail label `gnative/Snoozed/<epoch>` that carries the time on the server.
    public var remoteLabelID: String?

    public init(
        accountID: AccountID,
        threadID: String,
        until: Date,
        createdAt: Date = Date(),
        restoreLabelIDs: [String] = [SystemLabel.inbox],
        operationID: Int64? = nil,
        remoteLabelID: String? = nil
    ) {
        self.accountID = accountID
        self.threadID = threadID
        self.until = until
        self.createdAt = createdAt
        self.restoreLabelIDs = restoreLabelIDs
        self.operationID = operationID
        self.remoteLabelID = remoteLabelID
    }
}

/// Pin to Top: local metadata, Gmail has no such thing.
public struct Pin: Hashable, Sendable, Codable {
    public var accountID: AccountID
    public var threadID: String
    public var pinnedAt: Date

    public init(accountID: AccountID, threadID: String, pinnedAt: Date = Date()) {
        self.accountID = accountID
        self.threadID = threadID
        self.pinnedAt = pinnedAt
    }
}

/// Send Later: the draft goes out at `sendAt`.
public struct ScheduledSend: Hashable, Sendable, Codable {
    public var accountID: AccountID
    public var draftID: String
    public var sendAt: Date
    public var createdAt: Date
    /// Outbox entry created when the time came, until it finishes.
    public var sendID: Int64?
    /// It left long after the scheduled time (the Mac was off).
    public var isLate: Bool

    public init(accountID: AccountID, draftID: String, sendAt: Date, createdAt: Date = Date(), sendID: Int64? = nil, isLate: Bool = false) {
        self.accountID = accountID
        self.draftID = draftID
        self.sendAt = sendAt
        self.createdAt = createdAt
        self.sendID = sendID
        self.isLate = isLate
    }
}
