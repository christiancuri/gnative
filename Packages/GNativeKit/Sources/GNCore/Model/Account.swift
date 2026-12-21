import Foundation

public struct Account: Hashable, Sendable, Codable, Identifiable {
    public var id: AccountID
    public var email: String
    public var name: String
    /// Order in the account bar.
    public var position: Int
    public var createdAt: Date

    public init(id: AccountID = .generate(), email: String, name: String, position: Int = 0, createdAt: Date = Date()) {
        self.id = id
        self.email = email
        self.name = name
        self.position = position
        self.createdAt = createdAt
    }
}

/// Per-account sync cursor.
public struct SyncState: Hashable, Sendable, Codable {
    public var accountID: AccountID
    public var historyID: UInt64?
    public var updatedAt: Date

    public init(accountID: AccountID, historyID: UInt64?, updatedAt: Date = Date()) {
        self.accountID = accountID
        self.historyID = historyID
        self.updatedAt = updatedAt
    }
}

/// Where the next page of a mailbox starts (Gmail `nextPageToken`); `nil` token: no more pages.
public struct MailboxSyncPage: Hashable, Sendable, Codable {
    public var accountID: AccountID
    public var labelID: String
    public var nextPageToken: String?
    public var updatedAt: Date

    public init(accountID: AccountID, labelID: String, nextPageToken: String?, updatedAt: Date = Date()) {
        self.accountID = accountID
        self.labelID = labelID
        self.nextPageToken = nextPageToken
        self.updatedAt = updatedAt
    }
}

/// Cached copy of a Gmail filter. Criteria and action stay opaque JSON owned by GNGmail.
public struct MailFilter: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var accountID: AccountID
    public var criteriaJSON: String
    public var actionJSON: String

    public init(id: String, accountID: AccountID, criteriaJSON: String, actionJSON: String) {
        self.id = id
        self.accountID = accountID
        self.criteriaJSON = criteriaJSON
        self.actionJSON = actionJSON
    }
}
