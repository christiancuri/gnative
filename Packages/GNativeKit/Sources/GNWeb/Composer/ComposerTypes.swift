import Foundation
import GNCore

/// Composer helpers on the shared mailbox type.
extension EmailAddress {
    public var id: String { email.lowercased() }
    public var displayName: String { (name?.isEmpty == false ? name : nil) ?? email }
    public var firstName: String { String(displayName.split(whereSeparator: { $0 == " " || $0 == "@" }).first ?? "") }
    public var lastName: String {
        let words = (name ?? "").split(separator: " ")
        return words.count > 1 ? String(words.last ?? "") : ""
    }

    public var initials: String {
        let words = displayName.split(separator: " ").filter { $0.first?.isLetter == true }
        return String(words.prefix(2).compactMap(\.first)).uppercased()
    }

    /// `Name <address>` or the bare address.
    public var formatted: String { name?.isEmpty == false ? "\(name ?? "") <\(email)>" : email }

    /// Plain address check: one `@`, a dot in the domain, no spaces or list separators.
    public var isValid: Bool { Self.isValid(email) }

    public static func isValid(_ text: String) -> Bool {
        let pattern = #"^[^\s@<>,;"()]+@[^\s@<>,;"()]+\.[^\s@<>,;"()]{2,}$"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    /// Reads `a@b.example`, `Name <a@b.example>` or `"Name" <a@b.example>`. `nil` when there is no address.
    public static func parse(_ text: String) -> EmailAddress? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let open = trimmed.lastIndex(of: "<"), let close = trimmed.lastIndex(of: ">"), open < close {
            let address = String(trimmed[trimmed.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            let name = String(trimmed[..<open]).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            return address.contains("@") ? EmailAddress(name: name.isEmpty ? nil : name, email: address) : nil
        }
        return trimmed.contains("@") && !trimmed.contains(" ") ? EmailAddress(email: trimmed) : nil
    }

    /// Splits "a@x.example, Name <b@y.example>; c@z.example" into addresses (invalid pieces are kept: the model flags them).
    public static func parseList(_ text: String) -> [EmailAddress] {
        var pieces: [String] = []
        var current = ""
        var depth = 0
        var quoted = false
        for character in text {
            if character == "\"" { quoted.toggle() }
            if !quoted && character == "<" { depth += 1 }
            if !quoted && character == ">" { depth = max(depth - 1, 0) }
            if !quoted && depth == 0 && (character == "," || character == ";" || character == "\n") {
                pieces.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        pieces.append(current)
        return pieces.compactMap(parse)
    }
}

/// Where the recipient fields get suggestions from (the contact store arrives with SW-33b).
public protocol ContactSuggesting: Sendable {
    func suggestions(matching query: String, limit: Int) async -> [ContactSuggestion]
}

/// One way to send: an account, with its main address or an alias.
public struct ComposerSender: Hashable, Sendable, Identifiable {
    public var accountID: AccountID
    public var accountName: String
    public var name: String
    public var email: String
    public var isAlias: Bool

    public init(accountID: AccountID, accountName: String, name: String, email: String, isAlias: Bool = false) {
        self.accountID = accountID
        self.accountName = accountName
        self.name = name
        self.email = email
        self.isAlias = isAlias
    }

    public var id: String { "\(accountID.rawValue)/\(email.lowercased())" }
    public var address: EmailAddress { EmailAddress(name: name.isEmpty ? nil : name, email: email) }
}

public struct ComposerSignature: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var html: String

    public init(id: String, name: String, html: String) {
        self.id = id
        self.name = name
        self.html = html
    }
}

public struct ComposerTemplate: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var subject: String?
    public var bodyHTML: String

    public init(id: String, name: String, subject: String? = nil, bodyHTML: String) {
        self.id = id
        self.name = name
        self.subject = subject
        self.bodyHTML = bodyHTML
    }
}

public struct ComposerAttachment: Hashable, Sendable, Identifiable {
    public var id: String
    public var filename: String
    public var byteCount: Int
    public var mimeType: String
    /// The file the bytes are read from when the message is sent.
    public var fileURL: URL?

    public init(id: String = UUID().uuidString, filename: String, byteCount: Int, mimeType: String, fileURL: URL? = nil) {
        self.id = id
        self.filename = filename
        self.byteCount = byteCount
        self.mimeType = mimeType
        self.fileURL = fileURL
    }

    public var isImage: Bool { mimeType.hasPrefix("image/") }
    public var sizeText: String { ConversationFormatting.size(byteCount) }
}

public enum ComposerMode: Hashable, Sendable {
    case new
    case reply
    case replyAll
    case forward

    public var isReply: Bool { self == .reply || self == .replyAll }
}

/// The message being answered or forwarded.
public struct ReplySource: Hashable, Sendable {
    public var threadKey: ThreadKey
    public var messageID: String
    public var sender: EmailAddress
    public var replyTo: EmailAddress?
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    public var subject: String
    public var date: Date
    public var html: String?
    public var plainText: String

    public init(
        threadKey: ThreadKey, messageID: String, sender: EmailAddress, replyTo: EmailAddress? = nil, to: [EmailAddress] = [],
        cc: [EmailAddress] = [], subject: String, date: Date, html: String? = nil, plainText: String = ""
    ) {
        self.threadKey = threadKey
        self.messageID = messageID
        self.sender = sender
        self.replyTo = replyTo
        self.to = to
        self.cc = cc
        self.subject = subject
        self.date = date
        self.html = html
        self.plainText = plainText
    }
}

/// What the composer hands to the domain to send (MIME assembly lives in GNMime/GNSync, SW-33b).
public struct OutgoingDraft: Hashable, Sendable {
    public var draftID: UUID
    public var from: ComposerSender
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    public var bcc: [EmailAddress]
    public var subject: String
    public var html: String
    public var plainText: String
    public var attachments: [ComposerAttachment]
    public var signatureID: String?
    public var mode: ComposerMode
    public var inReplyTo: ThreadKey?
    public var inReplyToMessageID: String?
    /// `nil`: send now (after the undo window).
    public var scheduledAt: Date?
}

public enum DraftState: Hashable, Sendable {
    case unsaved
    case saving
    case saved(Date)
    case failed
}

/// Everything the composer asks of the app. Typed; the domain acts on them in SW-33b.
public enum ComposerIntent: Hashable, Sendable {
    case send(OutgoingDraft)
    case saveDraft(OutgoingDraft)
    case discard(draftID: UUID)
    case popOut(draftID: UUID)
    case pickAttachment(draftID: UUID)
    case pickImage(draftID: UUID)
    case removeAttachment(draftID: UUID, attachmentID: String)
}
