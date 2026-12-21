import Foundation
@testable import GNMime
import Testing

private func sam() -> Mailbox { Mailbox(name: "Sam Tester", address: "sam@example.com") }
private func ana() -> Mailbox { Mailbox(name: "Ana Beltrão", address: "ana@example.org") }
private let myAddresses = ["sam@example.com", "sam.alias@example.com"]

/// A message ready to build, with fixed Message-ID and date (deterministic output).
private func simpleMessage() -> OutgoingMessage {
    var message = OutgoingMessage(from: sam())
    message.to = [ana()]
    message.subject = "Almoço amanhã?"
    message.html = "<div dir=\"ltr\">Oi Ana, vamos almoçar amanhã às 12h?</div>"
    message.messageID = "fixed-1@example.com"
    message.date = 1_696_354_200
    return message
}

private func pngBytes() -> [UInt8] { Fixtures.pngMagic + (0..<200).map { UInt8($0) } }

/// Every line break is CRLF, no line passes 998 bytes and the headers are ASCII.
private func assertWellFormed(_ raw: [UInt8], sourceLocation: SourceLocation = #_sourceLocation) {
    var lonely = false
    for (index, byte) in raw.enumerated() where byte == 0x0A && (index == 0 || raw[index - 1] != 0x0D) { lonely = true }
    #expect(!lonely, "LF without CR", sourceLocation: sourceLocation)
    let tooLong = raw.split(separator: 0x0A, omittingEmptySubsequences: false).contains { $0.count > 999 }
    #expect(!tooLong, "line too long", sourceLocation: sourceLocation)
    let separator: [UInt8] = [0x0D, 0x0A, 0x0D, 0x0A]
    var headerEnd: Int?
    var index = 0
    while index + 4 <= raw.count {
        if raw[index..<(index + 4)].elementsEqual(separator) { headerEnd = index; break }
        index += 1
    }
    guard let headerEnd else {
        Issue.record("no header separator", sourceLocation: sourceLocation)
        return
    }
    #expect(raw[..<headerEnd].allSatisfy { $0 < 0x80 }, "non-ASCII header", sourceLocation: sourceLocation)
}

/// The tree of Content-Types, one per line, indented by depth.
private func structure(_ raw: [UInt8]) throws -> [String] {
    func walk(_ part: Part, _ depth: Int, _ out: inout [String]) {
        out.append(String(repeating: "  ", count: depth) + part.contentType)
        for child in part.children { walk(child, depth + 1, &out) }
    }
    var out: [String] = []
    walk(try RawParser.parse(raw).root, 0, &out)
    return out
}

private func original(_ name: String) throws -> MessageContent { try Fixtures.parse(name) }

private func context(signature: Signature? = nil, selection: String? = nil) -> ComposeContext {
    var context = ComposeContext(from: sam(), myAddresses: myAddresses)
    // The user is in UTC-3.
    context.utcOffsetSeconds = -3 * 3_600
    context.signature = signature
    context.selection = selection
    return context
}

private func asText(_ raw: [UInt8]) -> String { lossyUTF8(raw) }

@Suite("GNMime build")
struct BuildTests {
    @Test func newMessageIsAlternativeTextAndHTML() throws {
        let built = try MessageBuilder.build(simpleMessage())
        assertWellFormed(built.raw)
        #expect(built.messageID == "fixed-1@example.com")
        #expect(try structure(built.raw) == ["multipart/alternative", "  text/plain", "  text/html"])

        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.subject == "Almoço amanhã?")
        #expect(read.headers.from == [sam()])
        #expect(read.headers.to == [ana()])
        #expect(read.headers.messageID == "fixed-1@example.com")
        #expect(read.headers.date?.unix == 1_696_354_200)
        #expect(read.html?.trimmingCharacters(in: .whitespacesAndNewlines) == "<div dir=\"ltr\">Oi Ana, vamos almoçar amanhã às 12h?</div>")
        // The text alternative is derived from the HTML.
        #expect(read.text?.trimmingCharacters(in: .whitespacesAndNewlines) == "Oi Ana, vamos almoçar amanhã às 12h?")
        #expect(asText(built.raw).contains("MIME-Version: 1.0\r\n"))
    }

    @Test func outputIsDeterministicWhenIDAndDateAreGiven() throws {
        let first = try MessageBuilder.build(simpleMessage())
        let second = try MessageBuilder.build(simpleMessage())
        #expect(first.raw == second.raw)
        var other = simpleMessage()
        other.messageID = "fixed-2@example.com"
        // Another Message-ID, other boundaries.
        #expect(try MessageBuilder.build(other).raw != first.raw)
    }

    @Test func missingIDAndDateAreGenerated() throws {
        var message = simpleMessage()
        message.messageID = nil
        message.date = nil
        let one = try MessageBuilder.build(message)
        let two = try MessageBuilder.build(message)
        #expect(one.messageID != two.messageID)
        #expect(one.messageID.hasSuffix("@example.com"))
        #expect(!one.messageID.contains { "< >".contains($0) })
        let read = try MessageReader.parseRaw(one.raw)
        #expect(read.headers.messageID == one.messageID)
        #expect(read.headers.date != nil)
    }

    @Test func explicitTextAlternativeWinsOverTheDerivedOne() throws {
        var message = simpleMessage()
        message.text = "Versão em texto.\nSegunda linha."
        let built = try MessageBuilder.build(message)
        assertWellFormed(built.raw)
        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.text?.trimmingCharacters(in: .whitespacesAndNewlines) == "Versão em texto.\r\nSegunda linha.")
    }

    @Test func recipientsAliasAndReplyToHeaders() throws {
        var message = simpleMessage()
        message.from = Mailbox(name: "Sam (work)", address: "sam@work.example.com")
        message.cc = [Mailbox("carol@example.net")]
        message.bcc = [Mailbox(name: "Dave, Jr.", address: "dave@example.net")]
        message.replyTo = Mailbox("replies@example.com")
        let built = try MessageBuilder.build(message)
        assertWellFormed(built.raw)
        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.headers.from == [Mailbox(name: "Sam (work)", address: "sam@work.example.com")])
        #expect(read.headers.cc == [Mailbox("carol@example.net")])
        #expect(read.headers.bcc == [Mailbox(name: "Dave, Jr.", address: "dave@example.net")])
        #expect(read.headers.replyTo == [Mailbox("replies@example.com")])
    }

    @Test func threadHeadersAreWritten() throws {
        var message = simpleMessage()
        message.inReplyTo = "<parent@example.org>"
        message.references = ["root@example.org", "parent@example.org"]
        let read = try MessageReader.parseRaw(MessageBuilder.build(message).raw)
        #expect(read.headers.inReplyTo == ["parent@example.org"])
        #expect(read.headers.references == ["root@example.org", "parent@example.org"])
    }

    @Test func aDraftWithoutRecipientsOrBodyStillBuilds() throws {
        var message = OutgoingMessage(from: sam())
        message.messageID = "draft-1@example.com"
        message.date = 0
        let built = try MessageBuilder.build(message)
        assertWellFormed(built.raw)
        #expect(try MessageReader.parseRaw(built.raw).headers.to.isEmpty)
    }

    @Test func attachmentsAndInlineImagesFollowTheGmailStructure() throws {
        let pdf = bytes("%PDF-1.4\nfake pdf content\n")
        var message = simpleMessage()
        message.html = "<div dir=\"ltr\">Veja <img src=\"cid:logo@example.com\"> e o anexo.</div>"
        message.inlineImages = [OutgoingInlineImage(contentID: "logo@example.com", contentType: "image/png", filename: "logo.png", data: pngBytes())]
        message.attachments = [
            OutgoingAttachment(filename: "relatório final.pdf", contentType: "application/pdf", data: pdf),
            OutgoingAttachment(filename: "notes.txt", contentType: "text/plain", data: bytes("Notas: ação\n")),
        ]
        let built = try MessageBuilder.build(message)
        assertWellFormed(built.raw)
        #expect(try structure(built.raw) == [
            "multipart/mixed", "  multipart/alternative", "    text/plain", "    multipart/related", "      text/html", "      image/png",
            "  application/pdf", "  text/plain",
        ])

        let read = try MessageReader.parseRaw(built.raw)
        // The inline image is the one the HTML references, with the bytes intact.
        #expect(read.inlineImages.count == 1)
        let logo = read.inlineImages[0]
        #expect(logo.contentID == "logo@example.com")
        #expect(logo.filename == "logo.png")
        #expect(logo.data == .embedded(pngBytes()))

        // The attachments, with names (RFC 2231) and content intact.
        #expect(read.attachments.count == 2)
        #expect(read.attachments[0].filename == "relatório final.pdf")
        #expect(read.attachments[0].contentType == "application/pdf")
        #expect(read.attachments[0].disposition == .attachment)
        #expect(try MessageReader.extractPart(built.raw, partID: read.attachments[0].partID) == pdf)
        #expect(read.attachments[1].filename == "notes.txt")
        let notes = lossyUTF8(try MessageReader.extractPart(built.raw, partID: read.attachments[1].partID))
        #expect(notes.trimmingCharacters(in: .whitespacesAndNewlines) == "Notas: ação")

        // Inline image headers.
        let text = asText(built.raw)
        #expect(text.contains("Content-ID: <logo@example.com>"))
        #expect(text.contains("Content-Disposition: inline"))
        #expect(text.contains("Content-Disposition: attachment"))
    }

    @Test func inlineImagesWithoutAttachmentsUseRelatedInsideAlternative() throws {
        var message = simpleMessage()
        message.html = "<img src=\"cid:a@example.com\">"
        message.inlineImages = [OutgoingInlineImage(contentID: "a@example.com", contentType: "image/png", data: pngBytes())]
        let built = try MessageBuilder.build(message)
        #expect(try structure(built.raw) == ["multipart/alternative", "  text/plain", "  multipart/related", "    text/html", "    image/png"])
        // Without a file name the image is still read as inline.
        #expect(try MessageReader.parseRaw(built.raw).inlineImages.count == 1)
    }

    @Test func attachmentsOnlyGoInAMixedWrapper() throws {
        var message = simpleMessage()
        let data = (0...255).map { UInt8($0) }
        message.attachments = [OutgoingAttachment(filename: "a.bin", contentType: "application/octet-stream", data: data)]
        let built = try MessageBuilder.build(message)
        assertWellFormed(built.raw)
        #expect(try structure(built.raw) == [
            "multipart/mixed", "  multipart/alternative", "    text/plain", "    text/html", "  application/octet-stream",
        ])
        let read = try MessageReader.parseRaw(built.raw)
        #expect(try MessageReader.extractPart(built.raw, partID: read.attachments[0].partID) == data)
    }

    @Test func aLargeAttachmentRoundTrips() throws {
        let data = (0..<3_000_000).map { UInt8(truncatingIfNeeded: (UInt32(truncatingIfNeeded: $0) &* 2_654_435_761) >> 13) }
        var message = simpleMessage()
        message.attachments = [OutgoingAttachment(filename: "big.bin", contentType: "application/octet-stream", data: data)]
        let built = try MessageBuilder.build(message)
        assertWellFormed(built.raw)
        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.attachments[0].size == data.count)
        #expect(try MessageReader.extractPart(built.raw, partID: read.attachments[0].partID) == data)
    }

    @Test func badContentTypesBecomeOctetStream() throws {
        var message = simpleMessage()
        message.attachments = [OutgoingAttachment(filename: "x.dat", contentType: "not a type\r\nBcc: evil@example.com", data: [1, 2, 3])]
        let built = try MessageBuilder.build(message)
        assertWellFormed(built.raw)
        #expect(!asText(built.raw).contains("evil@example.com"))
        #expect(try MessageReader.parseRaw(built.raw).attachments[0].contentType == "application/octet-stream")
    }

    @Test func headerInjectionIsNeutralized() throws {
        var message = simpleMessage()
        message.subject = "Hello\r\nBcc: evil@example.com\r\n\r\nInjected body"
        message.to = [Mailbox(name: "Ana\r\nBcc: evil@example.com", address: "ana@example.org")]
        message.inReplyTo = "a@x>\r\nBcc: evil@example.com"
        message.references = ["ok@example.org", "bad id@example.org"]
        message.attachments = [OutgoingAttachment(filename: "a\r\nBcc: evil@example.com.txt", contentType: "text/plain", data: bytes("x"))]
        let built = try MessageBuilder.build(message)
        assertWellFormed(built.raw)
        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.headers.bcc.isEmpty)
        #expect(read.subject.hasPrefix("Hello"))
        #expect(read.headers.references == ["ok@example.org"])
        #expect(read.headers.inReplyTo.isEmpty)
        // The body is what was asked for, not the injected text.
        #expect(!read.plainText.contains("Injected body"))
    }

    @Test func invalidAddressesAreRejected() {
        for bad in ["", "no-at-sign", "a@b@c", "a b@example.com", "x@y.z\r\nBcc: e@e.e", "<a@b.c>", "a@b.c,d@e.f"] {
            var message = simpleMessage()
            message.to = [Mailbox(bad)]
            #expect(throws: MimeError.invalidAddress(bad), "to: \(bad)") { try MessageBuilder.build(message) }
        }
        var message = simpleMessage()
        message.from = Mailbox("broken")
        #expect(throws: MimeError.invalidAddress("broken")) { try MessageBuilder.build(message) }
        message = simpleMessage()
        message.cc = [Mailbox("broken")]
        #expect(throws: MimeError.invalidAddress("broken")) { try MessageBuilder.build(message) }
        message = simpleMessage()
        message.replyTo = Mailbox("broken")
        #expect(throws: MimeError.invalidAddress("broken")) { try MessageBuilder.build(message) }
    }

    @Test func unicodeSurvivesEverywhere() throws {
        var message = simpleMessage()
        message.subject = "日本語の件名 — ✓ 😀"
        message.to = [Mailbox(name: "山田 太郎", address: "taro@example.net")]
        message.html = "<p>こんにちは世界 😀 Привет</p>"
        message.attachments = [OutgoingAttachment(filename: "資料 😀.pdf", contentType: "application/pdf", data: bytes("%PDF"))]
        let built = try MessageBuilder.build(message)
        assertWellFormed(built.raw)
        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.subject == "日本語の件名 — ✓ 😀")
        #expect(read.headers.to[0].name == "山田 太郎")
        #expect(read.html?.trimmingCharacters(in: .whitespacesAndNewlines) == "<p>こんにちは世界 😀 Привет</p>")
        #expect(read.attachments[0].filename == "資料 😀.pdf")
    }

    @Test func longLinesAreWrappedSafely() throws {
        var message = simpleMessage()
        message.html = "<p>" + String(repeating: "palavra ", count: 5_000) + "</p>"
        message.subject = String(repeating: "assunto ", count: 200)
        let built = try MessageBuilder.build(message)
        assertWellFormed(built.raw)
        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.html?.trimmingCharacters(in: .whitespacesAndNewlines) == message.html)
        #expect(read.subject.trimmingCharacters(in: .whitespaces) == message.subject.trimmingCharacters(in: .whitespaces))
    }

    @Test func boundariesAreDeterministicFromTheMessageID() throws {
        let text = asText(try MessageBuilder.build(simpleMessage()).raw)
        // FNV-1a 64 of "fixed-1@example.com".
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "fixed-1@example.com".utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        #expect(text.contains("=_gn_\(String(format: "%016llx", hash))_alt"))
    }

    @Test func buildThenReadRoundTrip() throws {
        var message = simpleMessage()
        message.cc = [Mailbox("carol@example.net")]
        message.attachments = [OutgoingAttachment(filename: "a.txt", contentType: "text/plain", data: bytes("hello"))]
        let built = try MessageBuilder.build(message)
        let decoded = try MessageReader.decodeBase64URL(built.base64URL)
        #expect(decoded == built.raw)
        #expect(!built.base64URL.contains("=") && !built.base64URL.contains("+") && !built.base64URL.contains("/"))
        let read = try MessageReader.parseRawBase64URL(built.base64URL)
        #expect(read.headers.cc == message.cc)
        #expect(read.attachments.count == 1)
        #expect(read.hasAttachments)
    }
}

@Suite("GNMime compose seeds")
struct SeedTests {
    @Test func replySeedHasRecipientsSubjectThreadAndAGmailQuote() throws {
        let seed = Compose.reply(try original("alternative_pt.eml"), context())
        // The original's Reply-To rules.
        #expect(seed.to == [Mailbox(name: "Ana Replies", address: "replies@example.org")])
        #expect(seed.cc.isEmpty)
        #expect(seed.from == sam())
        #expect(seed.subject == "Re: Reunião de planejamento")
        #expect(seed.inReplyTo == "alt-pt-1@example.org")
        #expect(seed.references == ["thread-0@example.org", "thread-1@example.org", "alt-pt-1@example.org"])

        // Attribution in the user's time (09:00 UTC = 06:00).
        #expect(seed.html.hasPrefix("<div dir=\"ltr\"><br></div><br><div class=\"gmail_quote\">"))
        #expect(seed.html.contains(
            "<div dir=\"ltr\" class=\"gmail_attr\">On 4 Oct 2023 at 06:00:00, Ana Beltrão "
                + "&lt;<a href=\"mailto:ana@example.org\">ana@example.org</a>&gt; wrote:<br></div>"
        ), Comment(rawValue: seed.html))
        #expect(seed.html.contains(
            "<blockquote class=\"gmail_quote\" style=\"margin:0px 0px 0px 0.8ex;border-left:1px solid rgb(204,204,204);padding-left:1ex\">"
        ))
        // The original's HTML body, without the document wrapper.
        #expect(seed.html.contains("<div dir=\"ltr\">Olá Sam,<br><br>A reunião de planejamento será na <b>sexta</b>"))
        #expect(seed.html.hasSuffix("</blockquote></div>"))
        #expect(seed.attachments.isEmpty)
    }

    @Test func theBuiltReplyIsAValidMessageAndTheQuoteIsThere() throws {
        var seed = Compose.reply(try original("alternative_pt.eml"), context())
        let empty = "<div dir=\"ltr\"><br></div>"
        let range = try #require(seed.html.range(of: empty))
        seed.html.replaceSubrange(range, with: "<div dir=\"ltr\">Confirmado!</div>")
        seed.messageID = "reply-1@example.com"
        seed.date = 1_696_500_000
        let built = try MessageBuilder.build(seed)
        assertWellFormed(built.raw)
        #expect(try structure(built.raw) == ["multipart/alternative", "  text/plain", "  text/html"])

        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.subject == "Re: Reunião de planejamento")
        #expect(read.headers.to[0].address == "replies@example.org")
        #expect(read.headers.inReplyTo == ["alt-pt-1@example.org"])
        #expect(read.headers.references.last == "alt-pt-1@example.org")

        // The new body comes before the quote Gmail's markup carries.
        let html = try #require(read.html)
        let confirmed = try #require(html.range(of: "Confirmado!"))
        let quote = try #require(html.range(of: "class=\"gmail_quote\""))
        #expect(confirmed.lowerBound < quote.lowerBound)

        // In the text alternative the quote has "> " and the attribution line comes before.
        let text = try #require(read.text).replacingOccurrences(of: "\r\n", with: "\n")
        #expect(text.hasPrefix("Confirmado!"), Comment(rawValue: text))
        #expect(text.contains("wrote:\n\n> Olá Sam,"), Comment(rawValue: text))
    }

    @Test func replyAllIncludesEveryoneButMe() throws {
        let seed = Compose.replyAll(try original("alternative_pt.eml"), context())
        #expect(seed.to == [Mailbox(name: "Ana Replies", address: "replies@example.org")])
        #expect(seed.cc == [Mailbox(name: "José Silva", address: "jose@example.net"), Mailbox("carol@example.net")])
        #expect(seed.subject == "Re: Reunião de planejamento")
    }

    @Test func replyToAPlainTextMessageQuotesTheText() throws {
        let seed = Compose.reply(try original("plain.eml"), context())
        #expect(seed.to == [Mailbox(name: "Ana Beltrão", address: "ana@example.org")])
        #expect(seed.html.contains("Hello Sam,<br>"), Comment(rawValue: seed.html))
        #expect(seed.html.contains("Just checking in about lunch tomorrow."))
        #expect(seed.html.contains("On 3 Oct 2023 at 14:30:00, Ana Beltrão"))
        #expect(seed.inReplyTo == "plain-1@example.org")
        #expect(seed.references == ["plain-1@example.org"])
    }

    @Test func theInlineImagesOfTheOriginalTravelWithTheReply() throws {
        var seed = Compose.reply(try original("related_cid.eml"), context())
        #expect(seed.inlineImages.count == 1)
        #expect(seed.inlineImages[0].contentID == "logo123@example.org")
        #expect(seed.inlineImages[0].data.starts(with: Fixtures.pngMagic))
        #expect(seed.html.contains("cid:logo123@example.org"))

        seed.messageID = "reply-img@example.com"
        seed.date = 1
        let built = try MessageBuilder.build(seed)
        assertWellFormed(built.raw)
        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.inlineImages.count == 1)
        #expect(read.inlineImages[0].contentID == "logo123@example.org")
    }

    @Test func selectionQuotingQuotesOnlyTheSelectedHTML() throws {
        let seed = Compose.reply(try original("alternative_pt.eml"), context(selection: "<b>only this part</b>"))
        #expect(seed.html.contains("<blockquote class=\"gmail_quote\""))
        #expect(seed.html.contains("<b>only this part</b></blockquote>"))
        #expect(!seed.html.contains("planejamento"))
    }

    @Test func hostileOriginalHTMLDoesNotBringScriptsIntoTheReply() throws {
        let raw = "From: Mallory <mallory@example.net>\r\nSubject: x\r\nMessage-ID: <m@example.net>\r\nContent-Type: text/html\r\n\r\n"
            + "<html><head><script>steal()</script><style>p{}</style></head><body><p>hi</p><script>evil()</script></body></html>"
        let hostile = try MessageReader.parseRaw(bytes(raw))
        let seed = Compose.reply(hostile, context())
        #expect(!seed.html.contains("<script"), Comment(rawValue: seed.html))
        #expect(!seed.html.contains("<style"))
        #expect(seed.html.contains("<p>hi</p>"))
    }

    @Test func forwardSeedInlinesTheOriginalWithoutABlockquote() throws {
        let seed = Compose.forward(try original("alternative_pt.eml"), context())
        #expect(seed.subject == "Fwd: Reunião de planejamento")
        #expect(seed.to.isEmpty && seed.cc.isEmpty)
        // A forward carries no thread headers.
        #expect(seed.inReplyTo == nil)
        #expect(seed.references.isEmpty)

        let html = seed.html
        #expect(
            html.contains("---------- Forwarded message ---------<br>From: <strong class=\"gmail_sendername\" dir=\"auto\">Ana Beltrão</strong>"),
            Comment(rawValue: html)
        )
        #expect(html.contains("Date: 4 Oct 2023 at 06:00:00<br>"))
        #expect(html.contains("Subject: Reunião de planejamento<br>"))
        #expect(html.contains(
            "To: <span dir=\"auto\">Sam Tester &lt;<a href=\"mailto:sam@example.com\">sam@example.com</a>&gt;</span>, <span dir=\"auto\">José Silva"
        ))
        #expect(html.contains("Cc: <span dir=\"auto\">&lt;<a href=\"mailto:carol@example.net\">carol@example.net</a>&gt;</span><br>"))
        #expect(html.contains("<div dir=\"ltr\">Olá Sam,<br><br>A reunião"))
        #expect(!html.contains("<blockquote"))
    }

    @Test func aForwardIsNotTakenForAQuote() throws {
        var seed = Compose.forward(try original("alternative_pt.eml"), context())
        let range = try #require(seed.html.range(of: "<div dir=\"ltr\"><br></div>"))
        seed.html.replaceSubrange(range, with: "<div dir=\"ltr\">FYI</div>")
        #expect(!seed.html.contains("<blockquote"))

        seed.messageID = "fwd-1@example.com"
        seed.to = [Mailbox("bob@example.net")]
        seed.date = 5
        let built = try MessageBuilder.build(seed)
        assertWellFormed(built.raw)
        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.subject == "Fwd: Reunião de planejamento")
        #expect(read.plainText.contains("---------- Forwarded message ---------"))
        #expect(!read.plainText.contains("\n> "))
    }

    @Test func forwardAsAttachmentAttachesTheOriginalMessage() throws {
        let raw = try Fixtures.data("plain.eml")
        let source = try MessageReader.parseRaw(raw)
        var seed = Compose.forwardAsAttachment(source, raw: raw, context())
        #expect(seed.subject == "Fwd: Plain greeting")
        #expect(seed.attachments.count == 1)
        #expect(seed.attachments[0].filename == "Plain greeting.eml")
        #expect(seed.attachments[0].contentType == "message/rfc822")
        #expect(seed.attachments[0].data == raw)
        // The body has only the empty line (and the signature, if any).
        #expect(seed.html == "<div dir=\"ltr\"><br></div>")

        seed.to = [Mailbox("bob@example.net")]
        seed.messageID = "fwd-att-1@example.com"
        seed.date = 7
        let built = try MessageBuilder.build(seed)
        assertWellFormed(built.raw)
        #expect(try structure(built.raw) == [
            "multipart/mixed", "  multipart/alternative", "    text/plain", "    text/html", "  message/rfc822",
        ])
        // message/rfc822 goes without base64 (only 7bit, 8bit or binary are allowed).
        let text = asText(built.raw)
        #expect(text.contains("Content-Type: message/rfc822;"))
        #expect(text.contains("Content-Transfer-Encoding: 7bit"))
        let read = try MessageReader.parseRaw(built.raw)
        #expect(read.attachments[0].contentType == "message/rfc822")
        #expect(read.attachments[0].filename == "Plain greeting.eml")
        let inner = try MessageReader.parseRaw(MessageReader.extractPart(built.raw, partID: read.attachments[0].partID))
        #expect(inner.subject == "Plain greeting")
        #expect(inner.headers.messageID == "plain-1@example.org")
    }

    @Test func forwardAsAttachmentOfANonASCIIMessageStillRoundTrips() throws {
        let raw = try Fixtures.data("alternative_pt.eml")
        let source = try MessageReader.parseRaw(raw)
        var seed = Compose.forwardAsAttachment(source, raw: raw, context())
        seed.messageID = "fwd-att-2@example.com"
        seed.date = 7
        let built = try MessageBuilder.build(seed)
        assertWellFormed(built.raw)
        let read = try MessageReader.parseRaw(built.raw)
        let inner = try MessageReader.parseRaw(MessageReader.extractPart(built.raw, partID: read.attachments[0].partID))
        #expect(inner.subject == "Reunião de planejamento")
        #expect(read.attachments[0].filename == "Reunião de planejamento.eml")
    }

    @Test func newMessageGetsTheSignatureWithTheDashesLine() throws {
        let signature = Signature(html: "<div>Sam Tester<br>Example Corp</div>")
        var seed = Compose.newMessage(context(signature: signature))
        #expect(seed.html == "<div dir=\"ltr\"><br></div><div><br></div><span class=\"gmail_signature_prefix\">-- </span><br>"
            + "<div dir=\"ltr\" class=\"gmail_signature\" data-smartmail=\"gmail_signature\"><div>Sam Tester<br>Example Corp</div></div>")
        seed.to = [Mailbox("ana@example.org")]
        seed.messageID = "sig-1@example.com"
        seed.date = 9
        let built = try MessageBuilder.build(seed)
        assertWellFormed(built.raw)
        // The plain text has the signature separator "-- " (with the space), then the signature.
        let text = try #require(try MessageReader.parseRaw(built.raw).text).replacingOccurrences(of: "\r\n", with: "\n")
        #expect(text.contains("\n-- \nSam Tester\nExample Corp"), Comment(rawValue: text))
    }

    @Test func signatureBeforeTheQuoteHasNoDashes() throws {
        let seed = Compose.reply(try original("alternative_pt.eml"), context(signature: .beforeQuote(html: "<div>Sam</div>")))
        let html = seed.html
        #expect(!html.contains("gmail_signature_prefix"))
        let signatureAt = try #require(html.range(of: "class=\"gmail_signature\""))
        let quoteAt = try #require(html.range(of: "class=\"gmail_quote\""))
        #expect(signatureAt.lowerBound < quoteAt.lowerBound)
    }

    @Test func signatureAfterTheQuoteIsTheDefaultForReplies() throws {
        let seed = Compose.reply(try original("alternative_pt.eml"), context(signature: Signature(html: "<div>Sam</div>")))
        let html = seed.html
        #expect(html.contains("gmail_signature_prefix"))
        let signatureAt = try #require(html.range(of: "class=\"gmail_signature\""))
        let quoteEnd = try #require(html.range(of: "</blockquote>", options: .backwards))
        #expect(signatureAt.lowerBound > quoteEnd.lowerBound)
        #expect(html.hasSuffix("</div></div>"))
    }

    @Test func theSignatureSitsOnTheExpectedSideOfTheQuote() throws {
        let after = Compose.reply(try original("alternative_pt.eml"), context(signature: Signature(html: "<div>Sam</div>")))
        let before = Compose.reply(try original("alternative_pt.eml"), context(signature: .beforeQuote(html: "<div>Sam</div>")))
        let afterHTML = after.html
        let beforeHTML = before.html
        let afterSignature = try #require(afterHTML.range(of: "gmail_signature\""))
        let afterQuote = try #require(afterHTML.range(of: "class=\"gmail_quote\""))
        #expect(afterSignature.lowerBound > afterQuote.lowerBound)
        let beforeSignature = try #require(beforeHTML.range(of: "gmail_signature\""))
        let beforeQuote = try #require(beforeHTML.range(of: "class=\"gmail_quote\""))
        #expect(beforeSignature.lowerBound < beforeQuote.lowerBound)
    }
}
