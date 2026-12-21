import Foundation
@testable import GNMime
import Testing

// MARK: - Mailbox

@Suite("GNMime address")
struct AddressTests {
    @Test func parseListReadsNamesAndBareAddresses() {
        let list = Mailbox.parseList("Ana Beltrão <ana@example.com>, bob@example.org")
        #expect(list == [Mailbox(name: "Ana Beltrão", address: "ana@example.com"), Mailbox("bob@example.org")])
    }

    @Test func parseListHandlesQuotesEncodedWordsAndGroups() {
        let list = Mailbox.parseList("\"Doe, Jane\" <jane@example.com>, =?UTF-8?B?Sm9zw6k=?= <jose@example.com>")
        #expect(list == [Mailbox(name: "Doe, Jane", address: "jane@example.com"), Mailbox(name: "José", address: "jose@example.com")])
        let group = Mailbox.parseList("Team: a@example.com, Bob <b@example.com>;, c@example.com")
        #expect(group.map(\.address) == ["a@example.com", "b@example.com", "c@example.com"])
    }

    @Test func parseListIgnoresGarbageAndNewlines() {
        #expect(Mailbox.parseList("").isEmpty)
        #expect(Mailbox.parseList("not an address").isEmpty)
        let list = Mailbox.parseList("a@example.com,\r\nBcc: evil@example.com\r\n b@example.com")
        // A line break must not create a new header.
        #expect(list.allSatisfy { $0.address != "evil@example.com" || $0.name == nil })
        #expect(list.contains { $0.address == "a@example.com" })
    }

    @Test func validateAcceptsNormalAndRejectsDangerousAddresses() throws {
        try Mailbox("ana@example.com").validate()
        try Mailbox("ana+tag@sub.example.com").validate()
        for bad in ["", "ana", "@example.com", "ana@", "a b@example.com", "ana@example.com\r\nBcc: x@y.z", "ana@exam@ple.com",
                    "<ana@example.com>", "ana@example.com,bob@example.com", "a;b@example.com", "a\"b@example.com"] {
            #expect(throws: MimeError.invalidAddress(bad), "\(bad.debugDescription)") { try Mailbox(bad).validate() }
        }
    }

    @Test func displayQuotesNamesWithSpecials() {
        #expect(Mailbox(name: "Ana", address: "ana@example.com").description == "Ana <ana@example.com>")
        #expect(Mailbox(name: "Doe, Jane", address: "jane@example.com").description == "\"Doe, Jane\" <jane@example.com>")
        #expect(Mailbox("ana@example.com").description == "ana@example.com")
    }

    @Test func helpers() {
        let mailbox = Mailbox(name: "Ana", address: "Ana@Example.COM")
        #expect(mailbox.domain == "example.com")
        #expect(mailbox.sameAddress("ana@example.com"))
        #expect(mailbox.displayName == "Ana")
        #expect(Mailbox("x@y.z").displayName == "x@y.z")
        #expect(Mailbox(name: "  ", address: "x@y.z").name == nil)
    }
}

// MARK: - Content

@Suite("GNMime content")
struct ContentTests {
    @Test func plainTextPrefersTextThenHTML() {
        var content = MessageContent()
        #expect(content.plainText == "")
        content.html = "<div>Hello<br>World</div>"
        #expect(content.plainText == "Hello\nWorld")
        content.text = "From text"
        #expect(content.plainText == "From text")
        content.text = "   "
        #expect(content.plainText == "Hello\nWorld")
    }

    @Test func inlineImageLookupIgnoresBracketsAndCase() {
        var content = MessageContent()
        content.inlineImages = [
            InlineImage(contentID: "Logo@Example", contentType: "image/png", filename: nil, size: 3, partID: "1", data: .embedded([1, 2, 3])),
        ]
        #expect(content.inlineImage(contentID: "<logo@example>") != nil)
        #expect(content.inlineImage(contentID: "LOGO@EXAMPLE") != nil)
        #expect(content.inlineImage(contentID: "other") == nil)
    }

    @Test func snippetSkipsQuotesAndSignature() {
        var content = MessageContent()
        content.text = "Hello there,\n\nSee you at   noon.\n> quoted line\n-- \nSig"
        #expect(content.snippet() == "Hello there, See you at noon.")
        #expect(content.snippet(limit: 5) == "Hello")
        #expect(content.searchText == content.plainText)
    }

    @Test func attachmentDisplayHelpers() {
        let named = Attachment(
            partID: "1", filename: "a.png", contentType: "image/png", size: 1, disposition: .attachment, contentID: nil, attachmentID: nil
        )
        #expect(named.displayName == "a.png")
        #expect(named.isImage)
        let anonymous = Attachment(
            partID: "2", filename: nil, contentType: "application/pdf", size: 1, disposition: .unspecified, contentID: nil, attachmentID: nil
        )
        #expect(anonymous.displayName == "attachment.pdf")
        #expect(!anonymous.isImage)
    }
}

// MARK: - Part tree

@Suite("GNMime part tree")
struct TreeTests {
    private func part(_ id: String, _ type: String) -> Part {
        var part = Part()
        part.id = id
        part.contentType = type
        return part
    }

    private func text(_ id: String, _ type: String, _ body: String) -> Part {
        var result = part(id, type)
        result.data = .text(body)
        result.size = body.utf8.count
        return result
    }

    private func container(_ type: String, _ children: [Part]) -> Part {
        var result = part("", type)
        result.children = children
        return result
    }

    private func image(_ id: String, _ cid: String) -> Part {
        var result = part(id, "image/png")
        result.contentID = cid
        result.size = 3
        result.data = .bytes([1, 2, 3])
        return result
    }

    @Test func childIDsFollowTheGmailScheme() {
        #expect(childID("", 0) == "0")
        #expect(childID("", 2) == "2")
        #expect(childID("1", 0) == "1.0")
        #expect(childID("1.2", 3) == "1.2.3")
    }

    @Test func singleTextPart() {
        let classified = classify(text("", "text/plain", "hello"))
        #expect(classified.text == "hello")
        #expect(classified.html == nil)
        #expect(classified.attachments.isEmpty)
    }

    @Test func alternativeKeepsBothBodies() {
        let classified = classify(container("multipart/alternative", [text("0", "text/plain", "plain"), text("1", "text/html", "<b>rich</b>")]))
        #expect(classified.text == "plain")
        #expect(classified.html == "<b>rich</b>")
    }

    @Test func attachmentDispositionKeepsTextOutOfTheBody() {
        var notes = text("1", "text/plain", "notes")
        notes.disposition = .attachment
        notes.filename = "notes.txt"
        let classified = classify(container("multipart/mixed", [text("0", "text/plain", "body"), notes]))
        #expect(classified.text == "body")
        #expect(classified.attachments.count == 1)
        #expect(classified.attachments[0].filename == "notes.txt")
        #expect(classified.attachments[0].partID == "1")
    }

    @Test func namedTextIsABodyOnlyWhenItIsTheFirstPart() {
        var first = text("0", "text/plain", "first")
        first.filename = "a.txt"
        var second = text("1", "text/plain", "second")
        second.filename = "b.txt"
        let classified = classify(container("multipart/mixed", [first, second]))
        #expect(classified.text == "first")
        #expect(classified.attachments.count == 1)
        #expect(classified.attachments[0].partID == "1")
    }

    @Test func severalInlineBodiesAreJoined() {
        let classified = classify(container("multipart/mixed", [
            text("0", "text/plain", "one"), text("1", "text/plain", "two"), text("2", "text/html", "<p>a</p>"), text("3", "text/html", "<p>b</p>"),
        ]))
        #expect(classified.text == "one\n\ntwo")
        #expect(classified.html == "<p>a</p>\n<p>b</p>")
    }

    @Test func referencedCIDImagesAreInlineAndTheRestAreAttachments() {
        let classified = classify(container("multipart/related", [
            text("0", "text/html", "<img src=\"cid:Logo@x\"> <img src=\"cid:missing\">"), image("1", "logo@x"), image("2", "unused@x"),
        ]))
        #expect(classified.inlineImages.count == 1)
        #expect(classified.inlineImages[0].contentID == "logo@x")
        #expect(classified.inlineImages[0].data == .embedded([1, 2, 3]))
        #expect(classified.attachments.count == 1)
        #expect(classified.attachments[0].partID == "2")
        #expect(classified.attachments[0].contentID == "unused@x")
    }

    @Test func imagesAreAttachmentsWhenThereIsNoHTML() {
        let classified = classify(container("multipart/mixed", [text("0", "text/plain", "see image"), image("1", "pic@x")]))
        #expect(classified.inlineImages.isEmpty)
        #expect(classified.attachments.count == 1)
    }

    @Test func remoteInlineImageKeepsTheAttachmentID() {
        var remote = part("1", "image/png")
        remote.contentID = "pic@x"
        remote.attachmentID = "ANGjdJ8"
        remote.size = 90_000
        let classified = classify(container("multipart/related", [text("0", "text/html", "<img src=\"cid:pic@x\">"), remote]))
        #expect(classified.inlineImages[0].data == .remote(attachmentID: "ANGjdJ8"))
    }

    @Test func calendarPartsAreCollectedWithTheirMethod() {
        var invite = text("1", "text/calendar", "BEGIN:VCALENDAR\nEND:VCALENDAR")
        invite.params = [(name: "method", value: "request")]
        let classified = classify(container("multipart/alternative", [text("0", "text/plain", "invite"), invite]))
        #expect(classified.calendars.count == 1)
        #expect(classified.calendars[0].method == "REQUEST")
        #expect(classified.calendars[0].text.hasPrefix("BEGIN:VCALENDAR"))
        // Inline in the alternative: not an attachment.
        #expect(classified.attachments.isEmpty)
    }

    @Test func calendarSentAsAFileIsAlsoAnAttachment() {
        var invite = text("1", "text/calendar", "BEGIN:VCALENDAR\nEND:VCALENDAR")
        invite.disposition = .attachment
        invite.filename = "invite.ics"
        let classified = classify(container("multipart/mixed", [text("0", "text/plain", "x"), invite]))
        #expect(classified.calendars.count == 1)
        #expect(classified.attachments.count == 1)
        #expect(classified.attachments[0].filename == "invite.ics")
    }

    @Test func ampHTMLIsDropped() {
        let classified = classify(container("multipart/alternative", [
            text("0", "text/plain", "p"), text("1", "text/x-amp-html", "<html amp4email>"), text("2", "text/html", "<b>h</b>"),
        ]))
        #expect(classified.attachments.isEmpty)
        #expect(classified.html == "<b>h</b>")
    }

    @Test func bodiesWithoutDataStayVisibleAsAttachments() {
        var big = part("0", "text/html")
        big.attachmentID = "ID"
        let classified = classify(big)
        #expect(classified.html == nil)
        #expect(classified.attachments.count == 1)
        #expect(classified.attachments[0].attachmentID == "ID")
    }

    @Test func veryDeepNestingDoesNotOverflowTheStack() {
        var node = text("", "text/plain", "deep")
        for _ in 0..<1_000 { node = container("multipart/mixed", [node]) }
        let classified = classify(node)
        // Past the limit the core becomes a leaf (not a body): it only must not overflow the stack.
        #expect(classified.text == nil)
        // The recursive destructor of the tree must cope too: empty it bit by bit.
        var current = node
        while let child = current.children.popLast() { current = child }
    }
}

// MARK: - Parser pieces

@Suite("GNMime parser pieces")
struct ParserPieceTests {
    @Test func cleanIDStripsBracketsAndSpaces() {
        #expect(MessageBuilder.cleanID(" <abc@x.y> ") == "abc@x.y")
        #expect(MessageBuilder.cleanID("abc@x.y") == "abc@x.y")
        #expect(MessageBuilder.cleanID("<>") == nil)
        #expect(MessageReader.ids(" <abc@x.y> ") == ["abc@x.y"])
        #expect(RawParser.cleanID(" <abc@x.y> ") == "abc@x.y")
        #expect(RawParser.cleanID("<>") == "")
    }

    @Test func garbageIsNotAMessage() {
        #expect(throws: MimeError.notAMessage) { try RawParser.parse([]) }
        #expect(throws: MimeError.notAMessage) { try RawParser.parse(bytes("just some words")) }
        #expect(throws: MimeError.notAMessage) { try RawParser.parse(bytes("no headers here\r\n\r\nbody here")) }
        #expect(throws: MimeError.notAMessage) { try RawParser.parse(bytes("X-Only: custom\r\n\r\nbody")) }
    }

    @Test func headersAreRead() throws {
        let raw = bytes("From: Ana <ana@example.com>\r\nTo: bob@example.org, Carol <carol@example.net>\r\nCc: dave@example.com\r\n"
            + "Reply-To: replies@example.com\r\nSubject: =?UTF-8?Q?Reuni=C3=A3o?=\r\nDate: Tue, 3 Oct 2023 14:30:00 -0300\r\n"
            + "Message-ID: <m1@example.com>\r\nIn-Reply-To: <m0@example.com>\r\nReferences: <r1@example.com> <m0@example.com>\r\n\r\nbody\r\n")
        let (fields, root) = try RawParser.parse(raw)
        let headers = MessageReader.parseHeaders(fields)
        #expect(headers.subject == "Reunião")
        #expect(headers.from == [Mailbox(name: "Ana", address: "ana@example.com")])
        #expect(headers.to.count == 2)
        #expect(headers.cc == [Mailbox("dave@example.com")])
        #expect(headers.replyTo == [Mailbox("replies@example.com")])
        #expect(headers.messageID == "m1@example.com")
        #expect(headers.inReplyTo == ["m0@example.com"])
        #expect(headers.references == ["r1@example.com", "m0@example.com"])
        // 2023-10-03T17:30:00Z.
        #expect(headers.date == MessageDate(unix: 1_696_354_200, offsetMinutes: -180))
        #expect(root.contentType == "text/plain")
    }

    @Test func base64URLWithAndWithoutPadding() throws {
        let expected = bytes("hello?>")
        #expect(try MessageReader.decodeBase64URL("aGVsbG8_Pg") == expected)
        #expect(try MessageReader.decodeBase64URL("aGVsbG8_Pg==") == expected)
        #expect(try MessageReader.decodeBase64URL("aGVsbG8/Pg==") == expected)
        #expect(try MessageReader.decodeBase64URL("aGVs\r\nbG8_Pg") == expected)
        #expect(try MessageReader.decodeBase64URL("").isEmpty)
        #expect(throws: MimeError.invalidBase64) { try MessageReader.decodeBase64URL("!!!") }
        #expect(MessageReader.encodeBase64URL(expected) == "aGVsbG8_Pg")
    }

    @Test func textCharsets() {
        #expect(HeaderCodec.decodeText(bytes("plain"), charset: nil) == "plain")
        #expect(HeaderCodec.decodeText(bytes("ação"), charset: "utf-8") == "ação")
        // ISO-8859-1 declared and really ISO-8859-1 bytes.
        #expect(HeaderCodec.decodeText([0x61, 0xE7, 0xE3, 0x6F], charset: "iso-8859-1") == "ação")
        // windows-1252 with curly quotes.
        #expect(HeaderCodec.decodeText([0x93, 0x68, 0x69, 0x94], charset: "windows-1252") == "\u{201c}hi\u{201d}")
        // No charset and not UTF-8: windows-1252.
        #expect(HeaderCodec.decodeText([0x63, 0x61, 0x66, 0xE9], charset: nil) == "café")
        // Wrong declared charset: the bytes are valid UTF-8.
        #expect(HeaderCodec.decodeText(bytes("ação"), charset: "iso-8859-1") == "ação")
        // Real Shift_JIS.
        #expect(HeaderCodec.decodeText([0x83, 0x6E, 0x83, 0x8D, 0x81, 0x5B], charset: "shift_jis") == "ハロー")
        // Invalid UTF-8 declared: replaces.
        #expect(HeaderCodec.decodeText([0x61, 0xFF, 0x62], charset: "utf-8").contains("\u{FFFD}"))
        // Unknown charset: does not fail.
        #expect(HeaderCodec.decodeText(bytes("abc"), charset: "x-unknown") == "abc")
        // GBK, Big5, EUC-KR, ISO-2022-JP.
        #expect(HeaderCodec.decodeText([0xC4, 0xE3, 0xBA, 0xC3], charset: "gbk") == "你好")
        #expect(HeaderCodec.decodeText([0xA7, 0x41, 0xA6, 0x6E], charset: "big5") == "你好")
        #expect(HeaderCodec.decodeText([0xBE, 0xC8, 0xB3, 0xE7], charset: "euc-kr") == "안녕")
        #expect(HeaderCodec.decodeText(bytes("\u{1B}$B$3$s$K$A$O\u{1B}(B"), charset: "iso-2022-jp") == "こんにちは")
    }

    @Test func gmailPayloadShape() throws {
        let json = #"""
        {"partId": "", "mimeType": "multipart/mixed", "filename": "",
         "headers": [{"name": "Subject", "value": "Hi"}], "body": {"size": 0},
         "parts": [
           {"partId": "0", "mimeType": "text/plain", "filename": "",
            "headers": [{"name": "Content-Type", "value": "text/plain; charset=\"UTF-8\""}],
            "body": {"size": 5, "data": "aGVsbG8"}},
           {"partId": "1", "mimeType": "application/pdf", "filename": "a.pdf", "body": {"size": 1234, "attachmentId": "ANGjdJ"}}
         ]}
        """#
        let message = try MessageReader.parseFull(json: bytes(json))
        #expect(message.subject == "Hi")
        #expect(message.text == "hello")
        #expect(message.attachments.count == 1)
        #expect(message.attachments[0].partID == "1")
        #expect(message.attachments[0].attachmentID == "ANGjdJ")
        #expect(message.attachments[0].size == 1234)
    }

    @Test func missingFieldsDefault() throws {
        let message = try MessageReader.parseFull(json: bytes("{}"))
        #expect(message.headers == MessageHeaders())
        #expect(message.text == nil)
        #expect(message.html == nil)
    }

    @Test func encodedWordsAndParameters() {
        #expect(HeaderCodec.decodeEncodedWords("=?UTF-8?Q?a_b?= =?UTF-8?B?w6k=?= tail") == "a bé tail")
        #expect(HeaderCodec.decodeEncodedWords("plain =? not encoded") == "plain =? not encoded")
        #expect(HeaderCodec.decodeEncodedWords("=?iso-8859-1?Q?Andr=E9?=") == "André")
        let continued = HeaderCodec.parseStructured("attachment; filename*0*=UTF-8''relat%C3%B3rio; filename*1*=%20final.png")
        #expect(continued.param("filename") == "relatório final.png")
        let plain = HeaderCodec.parseStructured("text/plain; charset=\"utf-8\"; name=x.txt")
        #expect(plain.value == "text/plain")
        #expect(plain.param("charset") == "utf-8")
        #expect(plain.param("name") == "x.txt")
    }

    @Test func rfc5322Dates() {
        #expect(HeaderCodec.parseDate("Tue, 3 Oct 2023 14:30:00 -0300") == MessageDate(unix: 1_696_354_200, offsetMinutes: -180))
        #expect(HeaderCodec.parseDate("3 Oct 2023 17:30 GMT") == MessageDate(unix: 1_696_354_200, offsetMinutes: 0))
        #expect(HeaderCodec.parseDate("Tue, 03 Oct 23 17:30:00 +0000 (UTC)")?.unix == 1_696_354_200)
        #expect(HeaderCodec.parseDate("Tue, 3 Oct 2023 10:30:00 PDT")?.unix == 1_696_354_200)
        #expect(HeaderCodec.parseDate("garbage") == nil)
    }

    @Test func quotedPrintableAndTransferEncodings() {
        #expect(RawParser.quotedPrintableDecode(bytes("a=C3=A7=\r\n=C3=A3o =3D")) == bytes("açã" + "o ="))
        #expect(RawParser.base64Decode(bytes("aGVs\r\nbG8=")) == bytes("hello"))
        #expect(MessageBuilder.quotedPrintable(bytes("a=b \r\nç")) == "a=3Db=20\r\n=C3=A7")
    }
}

// MARK: - Builder pieces

@Suite("GNMime builder pieces")
struct BuilderPieceTests {
    @Test func crlfNormalizesEveryStyleOfNewline() {
        #expect(MessageBuilder.crlf("a\nb\r\nc\rd") == "a\r\nb\r\nc\r\nd")
    }

    @Test func singleLineRemovesControlCharacters() {
        #expect(MessageBuilder.singleLine("Hello\r\nBcc: evil@example.com") == "Hello  Bcc: evil@example.com")
        #expect(MessageBuilder.singleLine("  tab\there ") == "tab here")
    }

    @Test func messageIDsAreUniqueAndUseTheSenderDomain() throws {
        var message = OutgoingMessage(from: Mailbox("ana@Example.COM"))
        message.date = 0
        let first = try MessageBuilder.build(message).messageID
        let second = try MessageBuilder.build(message).messageID
        #expect(first != second)
        #expect(first.hasSuffix("@example.com"))
        #expect(first.split(separator: "@")[0].count == 32)
    }

    @Test func messageIDCleaning() {
        #expect(MessageBuilder.cleanID(" <abc@x.y> ") == "abc@x.y")
        #expect(MessageBuilder.cleanID("a b@x.y") == nil)
        #expect(MessageBuilder.cleanID("a\r\nb@x.y") == nil)
        #expect(MessageBuilder.cleanID("<>") == nil)
    }

    @Test func contentTypesAreSanitized() {
        #expect(MessageBuilder.sanitizeContentType("Application/PDF") == "application/pdf")
        #expect(MessageBuilder.sanitizeContentType("image/svg+xml") == "image/svg+xml")
        #expect(MessageBuilder.sanitizeContentType("text/plain; charset=x") == "application/octet-stream")
        #expect(MessageBuilder.sanitizeContentType("nonsense") == "application/octet-stream")
        #expect(MessageBuilder.sanitizeContentType("a/b\r\nBcc: x") == "application/octet-stream")
        #expect(MessageBuilder.sanitizeContentType("") == "application/octet-stream")
    }

    @Test func dateHeaderIsRFC5322() {
        #expect(MessageBuilder.formatDate(1_696_354_200) == "Tue, 03 Oct 2023 17:30:00 +0000")
        #expect(MessageBuilder.formatDate(0) == "Thu, 01 Jan 1970 00:00:00 +0000")
    }
}
