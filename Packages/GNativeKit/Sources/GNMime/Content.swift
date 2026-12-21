import Foundation

/// A message date: Unix seconds (UTC) and the zone offset the sender used.
public struct MessageDate: Hashable, Sendable {
    public var unix: Int64
    /// Minutes east of UTC (`-180` is UTC-3).
    public var offsetMinutes: Int

    public init(unix: Int64, offsetMinutes: Int) {
        self.unix = unix
        self.offsetMinutes = offsetMinutes
    }
}

/// The headers the app uses (reading, replying, forwarding).
public struct MessageHeaders: Equatable, Sendable {
    /// `Message-ID` without the angle brackets.
    public var messageID: String?
    public var inReplyTo: [String] = []
    /// `References`, oldest first.
    public var references: [String] = []
    public var subject: String?
    public var from: [Mailbox] = []
    public var sender: [Mailbox] = []
    public var replyTo: [Mailbox] = []
    public var to: [Mailbox] = []
    public var cc: [Mailbox] = []
    public var bcc: [Mailbox] = []
    public var date: MessageDate?
    /// Raw `List-Id`, unfolded.
    public var listID: String?
    /// Raw `List-Unsubscribe` (RFC 2369).
    public var listUnsubscribe: String?
    /// Raw `List-Unsubscribe-Post` (RFC 8058).
    public var listUnsubscribePost: String?

    public init() {}
}

/// Where the bytes of an inline image are.
public enum ImageData: Equatable, Sendable {
    case embedded([UInt8])
    /// Must be downloaded with Gmail's `attachments.get`.
    case remote(attachmentID: String)
}

/// An image the HTML references with `cid:`.
public struct InlineImage: Equatable, Sendable {
    /// `Content-ID` without brackets: what follows `cid:` in the HTML.
    public var contentID: String
    public var contentType: String
    public var filename: String?
    public var size: Int
    public var partID: String
    public var data: ImageData

    public init(contentID: String, contentType: String, filename: String?, size: Int, partID: String, data: ImageData) {
        self.contentID = contentID
        self.contentType = contentType
        self.filename = filename
        self.size = size
        self.partID = partID
        self.data = data
    }
}

public enum Disposition: Equatable, Sendable {
    case attachment
    case inline
    case unspecified
}

/// Attachment metadata (the content stays out, so 25 MB files are not duplicated in memory).
public struct Attachment: Equatable, Sendable {
    /// Gmail's scheme: `""` is the root, `"0"` its first child, `"1.0"` the first child of the second child. Feeds `extractPart`.
    public var partID: String
    public var filename: String?
    public var contentType: String
    public var size: Int
    public var disposition: Disposition
    public var contentID: String?
    /// Gmail's `attachmentId` (only on messages read from the `full` format).
    public var attachmentID: String?

    public init(
        partID: String, filename: String?, contentType: String, size: Int,
        disposition: Disposition, contentID: String?, attachmentID: String?
    ) {
        self.partID = partID
        self.filename = filename
        self.contentType = contentType
        self.size = size
        self.disposition = disposition
        self.contentID = contentID
        self.attachmentID = attachmentID
    }
}

/// A `text/calendar` part (invite, reply, cancellation).
public struct CalendarPart: Equatable, Sendable {
    public var partID: String
    /// The `method` parameter in upper case.
    public var method: String?
    public var text: String
    public var filename: String?

    /// The basic invite fields (title, when, organizer).
    public var invite: CalendarInvite? { CalendarInvite(parsing: text) }
}

/// A message read and normalized; identical for `raw` and `full`.
public struct MessageContent: Equatable, Sendable {
    public var headers = MessageHeaders()
    public var text: String?
    public var html: String?
    public var inlineImages: [InlineImage] = []
    public var attachments: [Attachment] = []
    public var calendars: [CalendarPart] = []

    public init() {}

    public var subject: String { headers.subject ?? "" }

    /// The body as text: `text/plain` if there is one, else the HTML converted. Empty without a body.
    public var plainText: String {
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return text }
        if let html { return HTMLText.toText(html) }
        return ""
    }

    public var hasAttachments: Bool { !attachments.isEmpty }

    /// The inline image with this Content-ID (brackets and case ignored).
    public func inlineImage(contentID: String) -> InlineImage? {
        let wanted = contentID.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t\r\n"))
        return inlineImages.first { $0.contentID.caseInsensitiveCompare(wanted) == .orderedSame }
    }
}
