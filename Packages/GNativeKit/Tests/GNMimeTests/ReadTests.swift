import Foundation
@testable import GNMime
import Testing

@Suite("GNMime read (raw)")
struct ReadRawTests {
    @Test func plainTextMessage() throws {
        let message = try Fixtures.parse("plain.eml")
        #expect(message.subject == "Plain greeting")
        #expect(try #require(message.text).contains("Just checking in about lunch"))
        #expect(message.html == nil)
        #expect(message.attachments.isEmpty)
        #expect(message.inlineImages.isEmpty)
        #expect(message.calendars.isEmpty)

        let headers = message.headers
        #expect(headers.messageID == "plain-1@example.org")
        #expect(headers.from[0].name == "Ana Beltrão")
        #expect(headers.from[0].address == "ana@example.org")
        #expect(headers.to[0].address == "sam@example.com")
        let date = try #require(headers.date)
        #expect(date.unix == 1_696_354_200)
        #expect(date.offsetMinutes == -180)
    }

    @Test func alternativeWithEncodedHeadersAndQuotedPrintable() throws {
        let message = try Fixtures.parse("alternative_pt.eml")
        let headers = message.headers
        #expect(message.subject == "Reunião de planejamento")
        #expect(headers.from[0].name == "Ana Beltrão")
        #expect(headers.to.count == 2)
        #expect(headers.to[1].name == "José Silva")
        #expect(headers.to[1].address == "jose@example.net")
        #expect(headers.cc[0].address == "carol@example.net")
        #expect(headers.replyTo[0].address == "replies@example.org")
        #expect(headers.inReplyTo == ["thread-0@example.org"])
        #expect(headers.references == ["thread-0@example.org", "thread-1@example.org"])

        #expect(try #require(message.text).contains("A reunião de planejamento será na sexta às 15h. Ação necessária"))
        #expect(try #require(message.html).contains("<b>sexta</b> às 15h"))
        #expect(message.attachments.isEmpty)
    }

    @Test func inlineImagesAreTheOnesTheHTMLReferences() throws {
        let message = try Fixtures.parse("related_cid.eml")
        #expect(try #require(message.html).contains("cid:logo123@example.org"))
        #expect(try #require(message.text).contains("[image: Logo]"))

        #expect(message.inlineImages.count == 1)
        let logo = message.inlineImages[0]
        #expect(logo.contentID == "logo123@example.org")
        #expect(logo.contentType == "image/png")
        #expect(logo.filename == "logo.png")
        #expect(logo.partID == "1.1")
        guard case let .embedded(data) = logo.data else {
            Issue.record("the image of a raw message comes embedded")
            return
        }
        #expect(data.starts(with: Fixtures.pngMagic))
        #expect(logo.size == data.count)
        #expect(message.inlineImage(contentID: "<LOGO123@example.org>")?.partID == "1.1")

        // The one nobody references is a plain attachment (with its Content-ID kept).
        #expect(message.attachments.count == 1)
        let unused = message.attachments[0]
        #expect(unused.filename == "unused.png")
        #expect(unused.contentID == "unused456@example.org")
        #expect(unused.partID == "1.2")
        #expect(unused.disposition == .inline)
    }

    @Test func attachmentMetadataNamesTypesSizesAndPartIDs() throws {
        let raw = try Fixtures.data("attachments.eml")
        let message = try MessageReader.parseRaw(raw)
        #expect(message.text?.trimmingCharacters(in: .whitespacesAndNewlines) == "Please see the attached files.")
        #expect(try #require(message.html).contains("<div dir=\"ltr\">Please see"))
        #expect(message.inlineImages.isEmpty)

        let attachments = message.attachments
        #expect(attachments.count == 3)

        let pdf = attachments[0]
        #expect(pdf.filename == "report.pdf")
        #expect(pdf.contentType == "application/pdf")
        #expect(pdf.partID == "1")
        #expect(pdf.disposition == .attachment)
        let pdfBytes = try MessageReader.extractPart(raw, partID: pdf.partID)
        #expect(pdfBytes.starts(with: "%PDF-1.4"))
        #expect(pdf.size == pdfBytes.count)

        // ISO-8859-1 text: the size is that of the original bytes, and extraction returns those bytes.
        let notes = attachments[1]
        #expect(notes.filename == "notas.txt")
        #expect(notes.contentType == "text/plain")
        #expect(notes.partID == "2")
        let notesBytes = try MessageReader.extractPart(raw, partID: notes.partID)
        #expect(notes.size == notesBytes.count)
        #expect(notesBytes.contains(0xE7))
        #expect(String(validating: notesBytes, as: UTF8.self) == nil)

        // RFC 2231 / RFC 2047 name.
        let photo = attachments[2]
        #expect(photo.filename == "relatório final.png")
        #expect(photo.contentType == "image/png")
        #expect(try MessageReader.extractPart(raw, partID: "3").starts(with: Fixtures.pngMagic))
    }

    @Test func charsetsAreDecoded() throws {
        let latin1 = try Fixtures.parse("latin1.eml").text?.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(latin1 == "Olá, ação! Reunião às 15h - não falte.")
        let windows = try Fixtures.parse("windows1252.eml").text?.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(windows == "\u{201c}Smart quotes\u{201d} and a price: 5\u{20ac}")
        let sjis = try Fixtures.parse("shift_jis.eml")
        #expect(sjis.text?.trimmingCharacters(in: .whitespacesAndNewlines) == "こんにちは、世界。会議は金曜日です。")
        #expect(sjis.subject == "こんにちは")
        #expect(try Fixtures.parse("utf16.eml").text?.trimmingCharacters(in: .whitespacesAndNewlines) == "Hello, ☃ and åäö")
    }

    @Test func calendarInviteParts() throws {
        let message = try Fixtures.parse("calendar_invite.eml")
        #expect(message.calendars.count == 1)
        let invite = message.calendars[0]
        #expect(invite.method == "REQUEST")
        #expect(invite.partID == "0.2")
        #expect(invite.text.contains("SUMMARY:Planning meeting"))
        #expect(invite.text.contains("ORGANIZER;CN=Ana Beltrão"))
        #expect(invite.text.contains("METHOD:REQUEST"))
        // The inline invite is not an attachment; the invite.ics that comes with it is.
        #expect(message.attachments.count == 1)
        #expect(message.attachments[0].filename == "invite.ics")
        #expect(message.attachments[0].contentType == "application/ics")
        #expect(try #require(message.html).contains("<b>Planning meeting</b>"))
    }

    @Test func forwardedMessageIsAnAttachmentThatCanBeExtracted() throws {
        let raw = try Fixtures.data("forwarded_message.eml")
        let message = try MessageReader.parseRaw(raw)
        #expect(message.text?.trimmingCharacters(in: .whitespacesAndNewlines) == "FYI, see the attached message.")
        #expect(message.attachments.count == 1)
        let attached = message.attachments[0]
        #expect(attached.contentType == "message/rfc822")
        #expect(attached.filename == "Original subject.eml")
        let inner = try MessageReader.parseRaw(MessageReader.extractPart(raw, partID: attached.partID))
        #expect(inner.subject == "Original subject")
        #expect(try #require(inner.text).contains("The original message body."))
    }

    @Test func htmlOnlyMessageDerivesItsPlainText() throws {
        let message = try Fixtures.parse("html_only.eml")
        #expect(message.text == nil)
        #expect(try #require(message.html).contains("<p>Big <b>sale</b> today &amp; tomorrow!</p>"))
        #expect(message.plainText == "Big sale today & tomorrow!\n\nCafé discounts.")
    }

    @Test func brokenMIMEIsReadAsWellAsPossible() throws {
        let message = try Fixtures.parse("malformed.eml")
        #expect(try #require(message.text).contains("The first part is fine."))
        #expect(try #require(message.html).contains("The second part never ends"))
    }

    @Test func rawFieldFromTheGmailAPIIsBase64URL() throws {
        let raw = try Fixtures.data("alternative_pt.eml")
        let encoded = MessageReader.encodeBase64URL(raw)
        let fromAPI = try MessageReader.parseRawBase64URL(encoded)
        #expect(fromAPI == (try MessageReader.parseRaw(raw)))
        // With padding too.
        let padded = encoded + String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        #expect(try MessageReader.parseRawBase64URL(padded) == fromAPI)
        #expect(throws: MimeError.invalidBase64) { try MessageReader.parseRawBase64URL("***") }
    }

    @Test func errorsAreTyped() throws {
        #expect(throws: MimeError.notAMessage) { try MessageReader.parseRaw([]) }
        #expect(throws: MimeError.notAMessage) { try MessageReader.parseRaw(bytes("hello world")) }
        let raw = try Fixtures.data("attachments.eml")
        for part in ["9", "x", "1.0", "0.9", "-1", "0.0.0", "1.", ".1", "0", ""] {
            #expect(throws: MimeError.partNotFound(part), "part \(part)") { try MessageReader.extractPart(raw, partID: part) }
        }
    }
}

@Suite("GNMime read (full)")
struct ReadFullTests {
    /// The fields raw and full must have equal for the same message.
    private struct Comparable: Equatable {
        var subject: String?
        var from: [Mailbox]
        var to: [Mailbox]
        var date: MessageDate?
        var messageID: String?
        var text: String?
        var html: String?
        var attachments: [String]
        var inline: [String]

        init(_ message: MessageContent) {
            subject = message.headers.subject
            from = message.headers.from
            to = message.headers.to
            date = message.headers.date
            messageID = message.headers.messageID
            text = message.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            html = message.html?.trimmingCharacters(in: .whitespacesAndNewlines)
            attachments = message.attachments.map { "\($0.partID)|\($0.filename ?? "")|\($0.contentType)|\($0.size)|\($0.disposition)" }
            inline = message.inlineImages.map { "\($0.partID)|\($0.contentID)|\($0.contentType)|\($0.size)" }
        }
    }

    @Test func fullAndRawGiveTheSameContentForTheAttachmentsMessage() throws {
        let fromRaw = try Fixtures.parse("attachments.eml")
        let fromFull = try MessageReader.parseFull(json: Fixtures.data("gmail_full_attachments.json"))
        #expect(Comparable(fromRaw) == Comparable(fromFull))

        // What only full knows: each attachment's attachmentId.
        let ids = fromFull.attachments.compactMap(\.attachmentID)
        #expect(ids == ["ANGjdJ_pdf_attachment_id", "ANGjdJ_txt_attachment_id", "ANGjdJ_png_attachment_id"])
        #expect(fromRaw.attachments.allSatisfy { $0.attachmentID == nil })
    }

    @Test func fullRelatedHasEmbeddedAndRemoteInlineImages() throws {
        let message = try MessageReader.parseFull(json: Fixtures.data("gmail_full_related.json"))
        #expect(try #require(message.html).contains("cid:logo123@example.org"))
        #expect(message.inlineImages.count == 1)
        let logo = message.inlineImages[0]
        #expect(logo.contentID == "logo123@example.org")
        #expect(logo.partID == "1.1")
        guard case let .embedded(data) = logo.data else {
            Issue.record("the small image comes in data")
            return
        }
        #expect(data.starts(with: Fixtures.pngMagic))

        // The image the HTML does not use stays an attachment, by reference.
        #expect(message.attachments.count == 1)
        #expect(message.attachments[0].filename == "unused.png")
        #expect(message.attachments[0].attachmentID == "ANGjdJ_unused_id")
        #expect(message.attachments[0].partID == "1.2")

        // Same content as reading the raw of the same message.
        #expect(Comparable(try Fixtures.parse("related_cid.eml")) == Comparable(message))
    }

    @Test func fullRemoteInlineImageWhenTheImageIsReferenced() throws {
        var json = try #require(JSONSerialization.jsonObject(with: Data(Fixtures.data("gmail_full_related.json"))) as? [String: Any])
        var parts = try #require(json["parts"] as? [[String: Any]])
        var inner = try #require(parts[1]["parts"] as? [[String: Any]])
        var body = try #require(inner[0]["body"] as? [String: Any])
        // The HTML now references the image that came by attachmentId too.
        body["data"] = MessageReader.encodeBase64URL(bytes("<img src=\"cid:unused456@example.org\">"))
        inner[0]["body"] = body
        parts[1]["parts"] = inner
        json["parts"] = parts
        let message = try MessageReader.parseFull(json: [UInt8](JSONSerialization.data(withJSONObject: json)))
        let remote = try #require(message.inlineImages.first { $0.contentID == "unused456@example.org" })
        #expect(remote.data == .remote(attachmentID: "ANGjdJ_unused_id"))
    }

    @Test func fullCharsetBytesAreDecodedWithTheDeclaredCharset() throws {
        let fromFull = try MessageReader.parseFull(json: Fixtures.data("gmail_full_latin1.json"))
        let fromRaw = try Fixtures.parse("latin1.eml")
        #expect(fromFull.text?.trimmingCharacters(in: .whitespacesAndNewlines) == fromRaw.text?.trimmingCharacters(in: .whitespacesAndNewlines))
        #expect(fromFull.text?.trimmingCharacters(in: .whitespacesAndNewlines) == "Olá, ação! Reunião às 15h - não falte.")
    }

    @Test func fullAcceptsTheMessageObjectOrJustThePayload() throws {
        let wrapped = try Fixtures.data("gmail_full_attachments.json")
        let value = try #require(JSONSerialization.jsonObject(with: Data(wrapped)) as? [String: Any])
        let payload = try #require(value["payload"])
        let fromWrapped = try MessageReader.parseFull(json: wrapped)
        let fromPayload = try MessageReader.parseFull(json: [UInt8](JSONSerialization.data(withJSONObject: payload)))
        #expect(fromWrapped == fromPayload)
    }

    @Test func fullErrorsAreTyped() throws {
        func isInvalidPayload(_ text: String) -> Bool {
            do {
                _ = try MessageReader.parseFull(json: bytes(text))
                return false
            } catch MimeError.invalidPayload {
                return true
            } catch {
                return false
            }
        }
        #expect(isInvalidPayload("not json"))
        #expect(isInvalidPayload("[1,2]"))
        let badData = #"{"mimeType":"text/plain","body":{"size":3,"data":"@@@"}}"#
        #expect(throws: MimeError.invalidBase64) { try MessageReader.parseFull(json: bytes(badData)) }
        // An empty object is an empty message, not an error.
        let empty = try MessageReader.parseFull(json: bytes("{}"))
        #expect(empty.text == nil)
        #expect(empty.html == nil)
    }

    @Test func headerNamesWithInjectionAreSkipped() throws {
        let json = #"{"headers":[{"name":"X-Bad: y","value":"1"},{"name":"","value":"2"},{"name":"Subject","value":"ok"}],"mimeType":"text/plain"}"#
        let message = try MessageReader.parseFull(json: bytes(json))
        #expect(message.subject == "ok")
    }
}

@Suite("GNMime robustness")
struct RobustnessTests {
    static let fixtures = [
        "plain.eml", "alternative_pt.eml", "related_cid.eml", "attachments.eml", "latin1.eml", "windows1252.eml", "shift_jis.eml",
        "utf16.eml", "calendar_invite.eml", "forwarded_message.eml", "html_only.eml", "malformed.eml",
    ]

    @Test func truncatedMessagesNeverCrash() throws {
        for name in Self.fixtures {
            let data = try Fixtures.data(name)
            for end in stride(from: 0, through: data.count, by: 5) {
                _ = try? MessageReader.parseRaw(Array(data[..<end]))
            }
        }
    }

    @Test func corruptedMessagesNeverCrash() throws {
        var state: UInt64 = 0x1234_5678_9abc_def0
        func next() -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33)
        }
        for name in Self.fixtures {
            let original = try Fixtures.data(name)
            for _ in 0..<60 {
                var data = original
                for _ in 0..<8 { data[next() % data.count] = UInt8(next() % 256) }
                if let message = try? MessageReader.parseRaw(data) {
                    _ = message.plainText
                    for attachment in message.attachments { _ = try? MessageReader.extractPart(data, partID: attachment.partID) }
                }
            }
        }
    }

    @Test func deeplyNestedMultipartsDoNotOverflowTheStack() throws {
        let depth = 300
        var raw = "From: a@example.com\r\nSubject: deep\r\nMIME-Version: 1.0\r\n"
        raw += "Content-Type: multipart/mixed; boundary=\"b0\"\r\n\r\n"
        for level in 0..<depth {
            raw += "--b\(level)\r\nContent-Type: multipart/mixed; boundary=\"b\(level + 1)\"\r\n\r\n"
        }
        raw += "--b\(depth)\r\nContent-Type: text/plain\r\n\r\ndeep text\r\n"
        for level in (0...depth).reversed() { raw += "--b\(level)--\r\n" }
        // Must not overflow the stack; what passes the depth limit is ignored.
        let message = try MessageReader.parseRaw(bytes(raw))
        #expect(message.subject == "deep")
    }

    @Test func hostileHTMLInTheBodyIsReturnedUntouched() throws {
        let raw = "From: a@example.com\r\nSubject: x\r\nContent-Type: text/html\r\n\r\n<script>alert(1)</script><img src=x onerror=alert(2)>"
        let message = try MessageReader.parseRaw(bytes(raw))
        #expect(try #require(message.html).contains("<script>alert(1)</script>"))
    }

    @Test func theListIDHeaderIsReadUnfoldedAndAbsentWhenMissing() throws {
        let raw = bytes("From: lista@example.org\r\nList-Id: Lista de Dev\r\n <dev.example.org>\r\nSubject: oi\r\n\r\ncorpo")
        #expect(try MessageReader.parseRaw(raw).headers.listID == "Lista de Dev <dev.example.org>")
        #expect(try MessageReader.parseRaw(bytes("From: a@example.com\r\n\r\ncorpo")).headers.listID == nil)
    }
}
