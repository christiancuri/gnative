import Foundation
import GNCore
import GNMime

/// What the composer hands over to be sent, free of any UI type. Attachments carry their bytes.
public struct ComposedMessage: Sendable {
    public struct File: Sendable {
        public var filename: String
        public var mimeType: String
        public var data: Data

        public init(filename: String, mimeType: String, data: Data) {
            self.filename = filename
            self.mimeType = mimeType
            self.data = data
        }
    }

    public var from: EmailAddress
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    public var bcc: [EmailAddress]
    public var subject: String
    public var html: String
    public var text: String
    public var files: [File]
    /// The Gmail message being answered (for `In-Reply-To` and `References`), and the thread it goes in.
    public var replyToMessageID: String?
    public var threadID: String?
    /// The local draft this message comes from (it goes away once sent).
    public var draftID: String?

    public init(
        from: EmailAddress, to: [EmailAddress] = [], cc: [EmailAddress] = [], bcc: [EmailAddress] = [], subject: String = "", html: String = "",
        text: String = "", files: [File] = [], replyToMessageID: String? = nil, threadID: String? = nil, draftID: String? = nil
    ) {
        self.from = from
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.subject = subject
        self.html = html
        self.text = text
        self.files = files
        self.replyToMessageID = replyToMessageID
        self.threadID = threadID
        self.draftID = draftID
    }
}

/// Builds the `OutgoingMessage` of a composed message.
public enum OutgoingFactory {
    public static func make(_ message: ComposedMessage, replyingTo original: Message?) -> OutgoingMessage {
        func mailbox(_ address: EmailAddress) -> GNMime.Mailbox {
            address.name.map { GNMime.Mailbox(name: $0, address: address.email) } ?? GNMime.Mailbox(address.email)
        }
        var outgoing = OutgoingMessage(from: mailbox(message.from))
        outgoing.to = message.to.map(mailbox)
        outgoing.cc = message.cc.map(mailbox)
        outgoing.bcc = message.bcc.map(mailbox)
        outgoing.subject = message.subject
        outgoing.text = message.text.isEmpty ? nil : message.text
        let extracted = extractInlineImages(message.html)
        outgoing.html = extracted.html
        outgoing.inlineImages = extracted.images
        outgoing.attachments = message.files.map { OutgoingAttachment(filename: $0.filename, contentType: $0.mimeType, data: [UInt8]($0.data)) }
        if let original, let id = original.rfcMessageID {
            outgoing.inReplyTo = id.trimmingCharacters(in: CharacterSet(charactersIn: "<> "))
            outgoing.references = (original.references + [id]).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) }
        }
        return outgoing
    }

    /// `<img src="data:image/png;base64,…">` becomes `cid:` plus an inline part: mail clients drop data URLs.
    static func extractInlineImages(_ html: String) -> (html: String, images: [OutgoingInlineImage]) {
        guard html.contains("data:image/"),
              let expression = try? NSRegularExpression(pattern: #"src="data:(image/[a-zA-Z0-9.+-]+);base64,([A-Za-z0-9+/=]+)""#) else { return (html, []) }
        var images: [OutgoingInlineImage] = []
        var result = ""
        var cursor = html.startIndex
        let whole = NSRange(html.startIndex..., in: html)
        for match in expression.matches(in: html, range: whole) {
            guard let full = Range(match.range, in: html), let type = Range(match.range(at: 1), in: html), let payload = Range(match.range(at: 2), in: html),
                  let data = Data(base64Encoded: String(html[payload])) else { continue }
            let id = "gn-inline-\(images.count + 1)@gnative"
            let ext = String(html[type]).split(separator: "/").last.map(String.init) ?? "png"
            let name = "image-\(images.count + 1).\(ext)"
            images.append(OutgoingInlineImage(contentID: id, contentType: String(html[type]), filename: name, data: [UInt8](data)))
            result += html[cursor..<full.lowerBound] + "src=\"cid:\(id)\""
            cursor = full.upperBound
        }
        result += html[cursor...]
        return (result, images)
    }
}
