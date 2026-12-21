import GNCore

// The words Settings uses for each preference value (the labels of the app, in English).

extension AppTheme {
    var settingsTitle: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

extension DeleteKeyAction {
    var settingsTitle: String {
        switch self {
        case .promptForPreference: "Prompt for Preference"
        case .archiveRemovingCurrentLabel: "Archive (Remove Current Label)"
        case .archiveRemovingFromInbox: "Archive (Remove from Inbox)"
        case .trash: "Move to Trash"
        }
    }
}

extension ShortcutSet {
    var settingsTitle: String {
        switch self {
        case .gnative: "gnative"
        case .appleMail: "Apple Mail"
        case .gmail: "Gmail"
        }
    }
}

extension UpdateChannel {
    var settingsTitle: String { self == .stable ? "Stable" : "Latest" }
}

extension ConversationOrder {
    var settingsTitle: String { self == .oldestFirst ? "Oldest to Newest" : "Newest to Oldest" }
}

extension AttachmentOpener {
    var settingsTitle: String { self == .internalFolder ? "Internal Folder (like Apple Mail)" : "Downloads Folder" }
}

extension MessageDarkMode {
    var settingsTitle: String {
        switch self {
        case .automatic: "Automatic"
        case .alwaysLight: "Always light"
        case .matchApp: "Match app theme"
        }
    }
}

extension MarkReadPolicy {
    var settingsTitle: String {
        switch self {
        case .immediately: "Immediately"
        case .afterDelay: "After a Delay"
        case .manually: "Manually"
        case .onlyInWindow: "Only in the Message Window"
        }
    }
}

extension NextSelection {
    var settingsTitle: String {
        switch self {
        case .rowBelow: "Row Below"
        case .rowAbove: "Row Above"
        case .none: "None"
        }
    }
}

extension ListDensity {
    var settingsTitle: String {
        switch self {
        case .dense: "Dense"
        case .compact: "Compact"
        case .standard: "Default"
        case .expanded: "Expanded"
        }
    }
}

extension SwipeKind {
    var settingsTitle: String {
        switch self {
        case .markUnread: "Unread"
        case .star: "Star"
        case .archive: "Archive"
        case .trash: "Trash"
        }
    }

    var symbol: String {
        switch self {
        case .markUnread: "envelope"
        case .star: "star"
        case .archive: "archivebox"
        case .trash: "trash"
        }
    }
}

extension ComposeFrom {
    var settingsTitle: String {
        switch self {
        case .automatic: "Automatically select best account"
        case .selectedAccount: "Selected account"
        case .fixed: "Always the same address"
        }
    }
}

extension UndoSendDelay {
    var settingsTitle: String { self == .disabled ? "Off" : "\(seconds) seconds" }
}

extension ComposeFormat {
    var settingsTitle: String { self == .richText ? "Rich Text" : "Plain Text" }
}

extension DefaultFont {
    var settingsTitle: String {
        switch self {
        case .sansSerif: "Sans Serif"
        case .serif: "Serif"
        case .monospace: "Monospace"
        case .wide: "Wide"
        case .narrow: "Narrow"
        }
    }
}

extension SelectionQuoting {
    var settingsTitle: String {
        switch self {
        case .askMe: "Ask me"
        case .entireMessage: "Quote the entire message"
        case .selectedText: "Quote the selected text"
        }
    }
}

extension BannerAction {
    var settingsTitle: String { self == .archive ? "Archive" : "Move to Trash" }
    var symbol: String { self == .archive ? "archivebox" : "trash" }
}

extension NotificationSound {
    var settingsTitle: String { self == .standard ? "Default" : "None" }
}

extension NotifyScope {
    var settingsTitle: String {
        switch self {
        case .all: "All new mail"
        case .inbox: "Inbox only"
        case .important: "Important only"
        case .none: "Off"
        }
    }
}

extension ShortcutCommand {
    /// The name in the shortcut list; `nil` for the account keys (always on, not listed).
    var settingsTitle: String? {
        switch self {
        case .newMessage: "New Message"
        case .reply: "Reply"
        case .replyAll: "Reply All"
        case .forward: "Forward"
        case .archive: "Archive"
        case .trash: "Move to Trash"
        case .markUnread: "Mark as Unread"
        case .star: "Add Star"
        case .moveTo: "Move To…"
        case .editLabels: "Edit Labels…"
        case .nextConversation: "Next Conversation"
        case .previousConversation: "Previous Conversation"
        case .messageSearch: "Message Search"
        case .goToFolder: "Go to Folder…"
        case .goInbox: "Go to Inbox"
        case .goStarred: "Go to Starred"
        case .goDrafts: "Go to Drafts"
        case .goSent: "Go to Sent"
        case .goAllMail: "Go to All Mail"
        case .goSpam: "Go to Spam"
        case .goTrash: "Go to Trash"
        case .switchAccount, .showAllAccounts: nil
        }
    }
}
