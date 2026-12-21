import Foundation

/// What the starting points need to know about the user.
public struct ComposeContext: Sendable {
    /// The chosen sender (the account or a "Send mail as" alias).
    public var from: Mailbox
    /// The user's own addresses: the account and all aliases.
    public var myAddresses: [String]
    /// The user's zone (seconds east of UTC), for the attribution date.
    public var utcOffsetSeconds: Int32 = 0
    public var signature: Signature?
    /// HTML fragment to quote instead of the whole message ("Selection Quoting: Selected").
    public var selection: String?

    public init(from: Mailbox, myAddresses: [String]) {
        self.from = from
        self.myAddresses = myAddresses
    }

    func isMine(_ mailbox: Mailbox) -> Bool {
        myAddresses.contains { mailbox.sameAddress($0) } || mailbox.sameAddress(from.address)
    }
}

/// Starting points of the composer: new message, reply, reply all, forward, forward as attachment.
public enum Compose {
    private static let maxReferences = 25
    private static let emptyLine = "<div dir=\"ltr\"><br></div>"

    static func editorHTML(quote: String?, signature: Signature?) -> String {
        let sig = signature.map(GmailHTML.signatureBlock) ?? ""
        guard let quote else { return emptyLine + sig }
        if signature?.placement == .beforeQuote { return "\(emptyLine)\(sig)<br>\(quote)" }
        return "\(emptyLine)<br>\(quote)\(sig)"
    }

    public static func newMessage(_ context: ComposeContext) -> OutgoingMessage {
        var message = OutgoingMessage(from: context.from)
        message.html = editorHTML(quote: nil, signature: context.signature)
        return message
    }

    // MARK: - Subject and thread

    public static func replySubject(_ subject: String) -> String {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.lowercased().hasPrefix("re:") ? trimmed : "Re: \(trimmed)"
    }

    public static func forwardSubject(_ subject: String) -> String {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        return lower.hasPrefix("fwd:") || lower.hasPrefix("fw:") ? trimmed : "Fwd: \(trimmed)"
    }

    /// `In-Reply-To` and `References` of a reply: the original's references (else its In-Reply-To) plus its own id; no repeats; 25 at most
    /// (the first and the last 24).
    public static func threadHeaders(_ original: MessageHeaders) -> (inReplyTo: String?, references: [String]) {
        let parent = original.messageID.flatMap { $0.isEmpty ? nil : $0 }
        var references = original.references.isEmpty ? original.inReplyTo : original.references
        if let parent, references.last != parent { references.append(parent) }
        var seen = Set<String>()
        references = references.filter { seen.insert($0).inserted }
        if references.count > maxReferences, let first = references.first {
            references = [first] + references.suffix(maxReferences - 1)
        }
        return (parent, references)
    }

    // MARK: - Recipients

    private static func appendUnique(_ list: inout [Mailbox], _ mailbox: Mailbox) {
        if !list.contains(where: { $0.sameAddress(mailbox.address) }) { list.append(mailbox) }
    }

    /// (To, Cc) of a reply (`replyAll`: to everyone).
    public static func replyRecipients(_ original: MessageHeaders, _ context: ComposeContext, replyAll: Bool) -> (to: [Mailbox], cc: [Mailbox]) {
        let fromMe = original.from.contains(where: context.isMine)
        let primary: [Mailbox]
        if fromMe, !original.to.isEmpty {
            primary = original.to
        } else if !original.replyTo.isEmpty {
            primary = original.replyTo
        } else {
            primary = original.from
        }
        var to: [Mailbox] = []
        for mailbox in primary { appendUnique(&to, mailbox) }
        guard replyAll else { return (to, []) }
        let withoutMe = to.filter { !context.isMine($0) }
        if !withoutMe.isEmpty { to = withoutMe }
        var cc: [Mailbox] = []
        for mailbox in original.to + original.cc where !context.isMine(mailbox) && !to.contains(where: { $0.sameAddress(mailbox.address) }) {
            appendUnique(&cc, mailbox)
        }
        return (to, cc)
    }

    /// The alias that received the message: the first of To and Cc that is one of `aliases`; otherwise `defaultSender`.
    public static func replyFromAlias(_ original: MessageHeaders, aliases: [Mailbox], defaultSender: Mailbox) -> Mailbox {
        for recipient in original.to + original.cc {
            if let alias = aliases.first(where: { $0.sameAddress(recipient.address) }) { return alias }
        }
        return defaultSender
    }

    // MARK: - Quote

    private static func quotedHTML(_ original: MessageContent, selection: String?) -> String {
        if let selection {
            let fragment = QuotedHTMLSanitizer.sanitize(selection)
            if !fragment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return fragment }
        }
        if let html = original.html {
            let fragment = QuotedHTMLSanitizer.sanitize(html)
            if !fragment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return fragment }
        }
        return original.text.map(HTMLText.plainTextToHTML) ?? ""
    }

    private static func quotedImages(_ original: MessageContent, quoted: String) -> [OutgoingInlineImage] {
        let referenced = Set(HTMLText.cidReferences(quoted))
        return original.inlineImages.compactMap { image in
            guard referenced.contains(image.contentID.lowercased()), case let .embedded(bytes) = image.data, !bytes.isEmpty else { return nil }
            return OutgoingInlineImage(contentID: image.contentID, contentType: image.contentType, filename: image.filename, data: bytes)
        }
    }

    private static func originalDate(_ original: MessageContent, _ context: ComposeContext) -> String? {
        original.headers.date.map { GmailHTML.formatQuoteDate(unix: $0.unix, utcOffsetSeconds: context.utcOffsetSeconds) }
    }

    private static func originalSender(_ original: MessageContent) -> Mailbox {
        original.headers.from.first ?? original.headers.sender.first ?? Mailbox("unknown@invalid")
    }

    // MARK: - Starting points

    private static func reply(_ original: MessageContent, _ context: ComposeContext, replyAll: Bool) -> OutgoingMessage {
        let recipients = replyRecipients(original.headers, context, replyAll: replyAll)
        let thread = threadHeaders(original.headers)
        let quoted = quotedHTML(original, selection: context.selection)
        let attribution = GmailHTML.attribution(date: originalDate(original, context), from: originalSender(original))
        let quote = GmailHTML.quoteBlock(attribution: attribution, quoted: quoted)
        var message = OutgoingMessage(from: context.from)
        message.to = recipients.to
        message.cc = recipients.cc
        message.subject = replySubject(original.subject)
        message.inReplyTo = thread.inReplyTo
        message.references = thread.references
        message.html = editorHTML(quote: quote, signature: context.signature)
        message.inlineImages = quotedImages(original, quoted: quoted)
        return message
    }

    public static func reply(_ original: MessageContent, _ context: ComposeContext) -> OutgoingMessage {
        reply(original, context, replyAll: false)
    }

    public static func replyAll(_ original: MessageContent, _ context: ComposeContext) -> OutgoingMessage {
        reply(original, context, replyAll: true)
    }

    /// The original comes in the body after the "Forwarded message" header. The original's attachments are the caller's: it downloads
    /// them and adds them to `attachments`.
    public static func forward(_ original: MessageContent, _ context: ComposeContext) -> OutgoingMessage {
        let quoted = quotedHTML(original, selection: context.selection)
        let header = GmailHTML.ForwardHeader(
            from: original.headers.from.first, date: originalDate(original, context), subject: original.subject,
            to: original.headers.to, cc: original.headers.cc
        )
        let block = GmailHTML.forwardBlock(header, original: quoted)
        var message = OutgoingMessage(from: context.from)
        message.subject = forwardSubject(original.subject)
        message.html = editorHTML(quote: block, signature: context.signature)
        message.inlineImages = quotedImages(original, quoted: quoted)
        return message
    }

    /// A safe file name for the forward's `.eml`: the subject without characters file systems reject.
    public static func emlFilename(_ subject: String) -> String {
        let forbidden: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]
        let mapped = String(subject.map { char in
            char.unicodeScalars.contains { $0.properties.generalCategory == .control } || forbidden.contains(char) ? "-" : char
        })
        let cut = String(mapped.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        let dotless = cut.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let cleaned = dotless.trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "message.eml" : "\(cleaned).eml"
    }

    /// Forward as attachment: the body has only the signature and the original (`raw`) goes as `message/rfc822`.
    public static func forwardAsAttachment(_ original: MessageContent, raw: [UInt8], _ context: ComposeContext) -> OutgoingMessage {
        var message = OutgoingMessage(from: context.from)
        message.subject = forwardSubject(original.subject)
        message.html = editorHTML(quote: nil, signature: context.signature)
        message.attachments = [OutgoingAttachment(filename: emlFilename(original.subject), contentType: "message/rfc822", data: raw)]
        return message
    }
}
