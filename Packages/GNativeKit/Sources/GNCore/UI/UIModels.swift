import Foundation

/// Stable identity of a conversation across accounts.
public struct ThreadKey: Hashable, Sendable, Codable {
    public var accountID: AccountID
    public var threadID: String

    public init(accountID: AccountID, threadID: String) {
        self.accountID = accountID
        self.threadID = threadID
    }
}

/// Which accounts the main window shows.
public enum AccountScope: Hashable, Sendable {
    case all
    case account(AccountID)
    /// A saved view: a unified mailbox of its members. Membership is resolved from the saved views.
    case view(AccountViewID)

    /// Whether `id` is in this scope. `views` is the saved views (only read for `.view`; an unknown view includes nothing).
    public func includes(_ id: AccountID, views: [AccountView]) -> Bool {
        switch self {
        case .all: true
        case let .account(selected): selected == id
        case let .view(viewID): views.first { $0.id == viewID }?.contains(id) ?? false
        }
    }
}

/// Connection state of one account, as the rail shows it.
public enum AccountConnection: Hashable, Sendable {
    case normal
    /// First sync of a new account.
    case syncing
    case offline
    case signInExpired
}

public struct RailAccount: Hashable, Sendable, Identifiable {
    public var id: AccountID
    public var name: String
    public var email: String
    public var unread: Int
    public var connection: AccountConnection

    public init(id: AccountID, name: String, email: String, unread: Int = 0, connection: AccountConnection = .normal) {
        self.id = id
        self.name = name
        self.email = email
        self.unread = unread
        self.connection = connection
    }

    /// First letter of the account name, upper case.
    public var initial: String { String(name.prefix(1)).uppercased() }
}

/// The system mailboxes of the sidebar, in display order.
public enum SystemMailbox: String, CaseIterable, Hashable, Sendable, Codable {
    case inbox
    case starred
    case snoozed
    case sent
    case drafts
    case allMail
    case spam
    case trash

    public var title: String {
        switch self {
        case .inbox: "Inbox"
        case .starred: "Starred"
        case .snoozed: "Snoozed"
        case .sent: "Sent"
        case .drafts: "Drafts"
        case .allMail: "All Mail"
        case .spam: "Spam"
        case .trash: "Trash"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .inbox: "tray"
        case .starred: "star"
        case .snoozed: "alarm"
        case .sent: "paperplane"
        case .drafts: "square.and.pencil"
        case .allMail: "archivebox"
        case .spam: "exclamationmark.octagon"
        case .trash: "trash"
        }
    }

    /// Mailboxes whose counts are shown per account, in the account colour, in the "all accounts" scope.
    public var showsPerAccountCounts: Bool { self == .inbox || self == .drafts }
}

public enum MailboxSelection: Hashable, Sendable {
    case system(SystemMailbox)
    case label(AccountID, String)
}

public struct AccountCount: Hashable, Sendable {
    public var accountID: AccountID
    public var count: Int

    public init(accountID: AccountID, count: Int) {
        self.accountID = accountID
        self.count = count
    }
}

public struct MailboxItem: Hashable, Sendable, Identifiable {
    public var mailbox: SystemMailbox
    public var counts: [AccountCount]

    public init(mailbox: SystemMailbox, counts: [AccountCount]) {
        self.mailbox = mailbox
        self.counts = counts
    }

    public var id: SystemMailbox { mailbox }
    public var total: Int { counts.reduce(0) { $0 + $1.count } }

    /// The item with only the counts of `accounts` (a view's mailbox list).
    public func restricted(to accounts: Set<AccountID>) -> MailboxItem {
        MailboxItem(mailbox: mailbox, counts: counts.filter { accounts.contains($0.accountID) })
    }
}

public struct SidebarLabel: Hashable, Sendable, Identifiable {
    public var id: String
    public var accountID: AccountID
    public var name: String
    /// `#RRGGBB` of the label colour, if it has one.
    public var colorHex: String?
    public var unread: Int
    /// 0 for top-level labels, 1 for nested ones.
    public var depth: Int
    public var isFavorite: Bool

    public init(id: String, accountID: AccountID, name: String, colorHex: String? = nil, unread: Int = 0, depth: Int = 0, isFavorite: Bool = false) {
        self.id = id
        self.accountID = accountID
        self.name = name
        self.colorHex = colorHex
        self.unread = unread
        self.depth = depth
        self.isFavorite = isFavorite
    }
}

/// One row of the thread list, ready to draw.
public struct ThreadRow: Hashable, Sendable, Identifiable {
    public var key: ThreadKey
    /// Sender, or "To Name" in Sent, Drafts and Scheduled.
    public var senderName: String
    public var subject: String
    public var snippet: String
    public var date: Date
    public var messageCount: Int
    public var hasAttachment: Bool
    public var isUnread: Bool
    public var isStarred: Bool
    public var isPinned: Bool
    /// Sign-in code detected in the message.
    public var code: String?
    public var snoozedUntil: Date?
    public var scheduledAt: Date?
    public var isDraft: Bool
    /// Automatic sender without a logo: neutral avatar icon.
    public var isAutomatic: Bool
    /// Mailbox or label chip shown in search results.
    public var mailboxChip: String?

    public var id: ThreadKey { key }

    public init(
        key: ThreadKey,
        senderName: String,
        subject: String,
        snippet: String = "",
        date: Date,
        messageCount: Int = 1,
        hasAttachment: Bool = false,
        isUnread: Bool = false,
        isStarred: Bool = false,
        isPinned: Bool = false,
        code: String? = nil,
        snoozedUntil: Date? = nil,
        scheduledAt: Date? = nil,
        isDraft: Bool = false,
        isAutomatic: Bool = false,
        mailboxChip: String? = nil
    ) {
        self.key = key
        self.senderName = senderName
        self.subject = subject
        self.snippet = snippet
        self.date = date
        self.messageCount = messageCount
        self.hasAttachment = hasAttachment
        self.isUnread = isUnread
        self.isStarred = isStarred
        self.isPinned = isPinned
        self.code = code
        self.snoozedUntil = snoozedUntil
        self.scheduledAt = scheduledAt
        self.isDraft = isDraft
        self.isAutomatic = isAutomatic
        self.mailboxChip = mailboxChip
    }

    /// Up to two initials of the sender name.
    public var initials: String {
        let words = senderName.split(separator: " ").filter { $0.first?.isLetter == true }
        return String(words.prefix(2).compactMap(\.first)).uppercased()
    }
}

/// Sort order of the list ("Newest ↓" / "Oldest ↑"). Pinned rows stay first in both.
public enum ListSort: String, CaseIterable, Hashable, Sendable, Codable {
    case newest
    case oldest

    public var title: String { self == .newest ? "Newest" : "Oldest" }
    public var arrow: String { self == .newest ? "↓" : "↑" }
}

public enum ListFilter: String, CaseIterable, Hashable, Sendable, Codable {
    case all
    case unread
    case starred
    case hasFiles

    public var title: String {
        switch self {
        case .all: "All"
        case .unread: "Unread"
        case .starred: "Starred"
        case .hasFiles: "Has files"
        }
    }
}

/// Where a search looks (the `Search: Inbox | All Mail` scope).
public enum SearchMailboxScope: Hashable, Sendable {
    case inbox
    case allMail
}

public struct ThreadQuery: Hashable, Sendable {
    public var scope: AccountScope
    public var mailbox: MailboxSelection
    public var filter: ListFilter
    public var sort: ListSort
    /// Non-empty search text turns the query into a search.
    public var search: String
    public var searchScope: SearchMailboxScope

    public init(
        scope: AccountScope,
        mailbox: MailboxSelection,
        filter: ListFilter = .all,
        sort: ListSort = .newest,
        search: String = "",
        searchScope: SearchMailboxScope = .allMail
    ) {
        self.scope = scope
        self.mailbox = mailbox
        self.filter = filter
        self.sort = sort
        self.search = search
        self.searchScope = searchScope
    }

    public var isSearch: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }
}

/// Sidebar footer status.
public enum SyncStatus: Hashable, Sendable {
    case synced(at: Date)
    case syncing(done: Int, total: Int)
    case offline(lastSynced: Date?)
    case failed(message: String)
    /// Calls are held back: Gmail's rate limit (`until` is when they go again) or a long wait for the quota (`until` is `nil`).
    case waiting(until: Date?)
}

public enum ThreadAction: Hashable, Sendable {
    case archive
    case trash
    case snooze(until: Date)
    case markRead
    case markUnread
    case star
    case unstar
    case pin
    case unpin
    case reportSpam
    case unsnooze
    /// Undo of archive, trash and spam: puts the conversation back in the Inbox.
    case restoreToInbox
}

/// "Right Edge Swipe" and the first hover quick action follow this setting (SW-60 wires it).
public enum SwipeAction: String, Hashable, Sendable {
    case archive
    case trash
    case snooze
    case markUnread
}
