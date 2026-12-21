import Foundation

/// A conversation as the list shows it: a summary derived from its messages.
public struct MailThread: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var accountID: AccountID
    public var historyID: UInt64?
    public var subject: String
    public var snippet: String
    public var firstDate: Date
    public var lastDate: Date
    public var messageCount: Int
    public var participants: [EmailAddress]
    public var hasAttachments: Bool
    /// Messages in the thread that are unread.
    public var unreadCount: Int
    /// Every label carried by at least one message of the thread.
    public var labelIDs: [String]

    public var isUnread: Bool { unreadCount > 0 }

    public init(
        id: String,
        accountID: AccountID,
        historyID: UInt64? = nil,
        subject: String = "",
        snippet: String = "",
        firstDate: Date = Date(timeIntervalSince1970: 0),
        lastDate: Date = Date(timeIntervalSince1970: 0),
        messageCount: Int = 0,
        participants: [EmailAddress] = [],
        hasAttachments: Bool = false,
        unreadCount: Int = 0,
        labelIDs: [String] = []
    ) {
        self.id = id
        self.accountID = accountID
        self.historyID = historyID
        self.subject = subject
        self.snippet = snippet
        self.firstDate = firstDate
        self.lastDate = lastDate
        self.messageCount = messageCount
        self.participants = participants
        self.hasAttachments = hasAttachments
        self.unreadCount = unreadCount
        self.labelIDs = labelIDs
    }
}

/// What a mailbox list shows.
public enum Mailbox: Hashable, Sendable {
    /// One account's label (Inbox, Sent, a user label...).
    case label(AccountID, String)
    /// Every thread of the account, regardless of label ("All Mail" without the Gmail label).
    case allMail(AccountID)
    /// The same label across several accounts (unified inbox), newest first.
    case unified(accounts: [AccountID], labelID: String)
}

/// Keyset cursor of a mailbox page: the sort key of the last thread already shown.
public struct MailboxCursor: Hashable, Sendable {
    public var date: Date
    public var rowID: Int64

    public init(date: Date, rowID: Int64) {
        self.date = date
        self.rowID = rowID
    }
}

public struct ThreadPage: Hashable, Sendable {
    public var threads: [MailThread]
    /// Pass to the next call to continue; `nil` when there is nothing more.
    public var nextCursor: MailboxCursor?

    public init(threads: [MailThread], nextCursor: MailboxCursor?) {
        self.threads = threads
        self.nextCursor = nextCursor
    }
}

/// A search result: threads come back ranked by relevance, then by date.
public struct SearchHit: Hashable, Sendable {
    public var accountID: AccountID
    public var threadID: String
    public var date: Date

    public init(accountID: AccountID, threadID: String, date: Date) {
        self.accountID = accountID
        self.threadID = threadID
        self.date = date
    }
}
