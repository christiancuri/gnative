import Foundation
import GNCore

/// Presentation models of the conversation reader. They know nothing about GNStore: SW-33 maps the store and
/// GNMime types into them.

public struct ConversationParticipant: Hashable, Sendable {
    public var name: String
    public var email: String
    public var isMe: Bool

    public init(name: String, email: String, isMe: Bool = false) {
        self.name = name
        self.email = email
        self.isMe = isMe
    }

    /// Name to show: "You" for the account owner, else the name, else the address.
    public var displayName: String { isMe ? "You" : (name.isEmpty ? email : name) }

    public var firstName: String {
        isMe ? "you" : String((name.isEmpty ? email : name).split(whereSeparator: { $0 == " " || $0 == "@" }).first ?? "")
    }

    /// Up to two initials.
    public var initials: String {
        let source = name.isEmpty ? email : name
        let words = source.split(separator: " ").filter { $0.first?.isLetter == true }
        return String(words.prefix(2).compactMap(\.first)).uppercased()
    }
}

public struct ConversationAttachment: Hashable, Sendable, Identifiable {
    public var id: String
    public var filename: String
    public var byteCount: Int
    public var mimeType: String
    /// Image bytes for the thumbnail and Quick Look (images only).
    public var previewData: Data?

    public init(id: String, filename: String, byteCount: Int, mimeType: String, previewData: Data? = nil) {
        self.id = id
        self.filename = filename
        self.byteCount = byteCount
        self.mimeType = mimeType
        self.previewData = previewData
    }

    public var isImage: Bool { mimeType.hasPrefix("image/") }

    /// "212 KB", "3.1 MB".
    public var sizeText: String { ConversationFormatting.size(byteCount) }
}

/// How a mailing-list message can be left (RFC 8058 / 2369), strongest first.
public enum ConversationUnsubscribe: Hashable, Sendable {
    /// POST `List-Unsubscribe=One-Click`: no page to open.
    case oneClick(URL)
    case web(URL)
    case mailto(address: String, subject: String?)
}

public struct ConversationMessage: Hashable, Sendable, Identifiable {
    public var id: String
    public var sender: ConversationParticipant
    public var to: [ConversationParticipant]
    public var cc: [ConversationParticipant]
    public var date: Date
    public var snippet: String
    public var html: String?
    public var plainText: String
    public var attachments: [ConversationAttachment]
    /// Inline parts by Content-ID (`cid:`).
    public var inline: [String: InlineResource]
    public var isStarred: Bool
    public var isUnread: Bool
    public var isDraft: Bool
    /// The part of the body the sender quoted ("On … wrote:"), kept apart so the reader can collapse it.
    public var quotedHTML: String?
    public var quotedText: String?
    public var unsubscribe: ConversationUnsubscribe?
    /// A sign-in code found in the message, for the "Copy code" pill.
    public var loginCode: String?
    /// A magic sign-in link found in the message (when it has no code), for the "Open Sign-in Link" banner.
    public var loginLink: URL?
    /// A cached sender photo or logo (GNAvatar), a file on disk.
    public var avatarURL: URL?

    public init(
        id: String,
        sender: ConversationParticipant,
        to: [ConversationParticipant] = [],
        cc: [ConversationParticipant] = [],
        date: Date,
        html: String? = nil,
        plainText: String = "",
        snippet: String? = nil,
        attachments: [ConversationAttachment] = [],
        inline: [String: InlineResource] = [:],
        isStarred: Bool = false,
        isUnread: Bool = false,
        isDraft: Bool = false,
        quotedHTML: String? = nil,
        quotedText: String? = nil,
        unsubscribe: ConversationUnsubscribe? = nil,
        loginCode: String? = nil,
        loginLink: URL? = nil,
        avatarURL: URL? = nil
    ) {
        self.quotedHTML = quotedHTML
        self.quotedText = quotedText
        self.unsubscribe = unsubscribe
        self.loginCode = loginCode
        self.loginLink = loginLink
        self.avatarURL = avatarURL
        self.id = id
        self.sender = sender
        self.to = to
        self.cc = cc
        self.date = date
        self.snippet = snippet ?? String(plainText.split(whereSeparator: \.isNewline).first ?? "")
        self.html = html
        self.plainText = plainText
        self.attachments = attachments
        self.inline = inline
        self.isStarred = isStarred
        self.isUnread = isUnread
        self.isDraft = isDraft
    }
}

public struct ConversationChip: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// `#RRGGBB` of the label colour; `nil` for the plain mailbox chip.
    public var colorHex: String?

    public init(id: String, title: String, colorHex: String? = nil) {
        self.id = id
        self.title = title
        self.colorHex = colorHex
    }
}

public struct ConversationContent: Hashable, Sendable {
    public var key: ThreadKey
    public var subject: String
    public var accountName: String
    public var mailbox: String
    /// Gmail label ids of the thread (`SPAM` decides whether remote images load). Empty when the provider does not know them.
    public var labelIDs: Set<String>
    public var labels: [ConversationChip]
    public var messages: [ConversationMessage]
    public var snoozedUntil: Date?
    /// Quick replies (from GNAI later; fixtures for now).
    public var suggestions: [String]
    /// The account's own name and address, for "to me" and the From picker.
    public var meName: String
    public var meEmail: String

    public init(
        key: ThreadKey, subject: String, accountName: String, mailbox: String = "Inbox", labelIDs: Set<String> = [],
        labels: [ConversationChip] = [], messages: [ConversationMessage], snoozedUntil: Date? = nil, suggestions: [String] = [],
        meName: String = "", meEmail: String = ""
    ) {
        self.key = key
        self.subject = subject
        self.accountName = accountName
        self.mailbox = mailbox
        self.labelIDs = labelIDs
        self.labels = labels
        self.messages = messages
        self.snoozedUntil = snoozedUntil
        self.suggestions = suggestions
        self.meName = meName
        self.meEmail = meEmail
    }

    /// Whom a reply goes to: the sender of the last message that is not mine, else of the last one.
    public var replyTarget: ConversationParticipant? {
        (messages.last { !$0.sender.isMe } ?? messages.last)?.sender
    }

    /// Everyone else on the last message, for Reply all.
    public var replyAllNames: [String] {
        guard let last = messages.last else { return [] }
        var seen = Set<String>()
        var names: [String] = []
        for person in [last.sender] + last.to + last.cc where !person.isMe && seen.insert(person.email.lowercased()).inserted {
            names.append(person.name.isEmpty ? person.email : person.name)
        }
        return names
    }
}

/// Everything the reader can ask the app to do. Typed, with the conversation and, when it applies, the message.
public enum ConversationIntent: Hashable, Sendable {
    case reply(ThreadKey, messageID: String)
    case replyAll(ThreadKey, messageID: String)
    case forward(ThreadKey, messageID: String)
    case setStarred(ThreadKey, messageID: String, starred: Bool)
    case markUnreadFromHere(ThreadKey, messageID: String)
    case showOriginal(ThreadKey, messageID: String)
    case printMessage(ThreadKey, messageID: String)
    case downloadAttachments(ThreadKey, messageID: String)
    case trashMessage(ThreadKey, messageID: String)
    case saveAttachment(ThreadKey, messageID: String, attachmentID: String)
    case openAttachment(ThreadKey, messageID: String, attachmentID: String)
    case unsnooze(ThreadKey)
    case sendReply(ThreadKey, text: String, fromAccount: AccountID)
    case popOutReply(ThreadKey, text: String)
    case draftWithAI(ThreadKey)
    case moreIdeas(ThreadKey)
    case composeTo(String)
    case retryLoad(ThreadKey)
    case unsubscribe(ThreadKey, messageID: String)
    case copyCode(String)
    case openSignInLink(ThreadKey, URL)
    case summarize(ThreadKey)
}
