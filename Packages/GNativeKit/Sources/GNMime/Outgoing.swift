import Foundation

public struct OutgoingAttachment: Equatable, Sendable {
    public var filename: String
    public var contentType: String
    public var data: [UInt8]

    public init(filename: String, contentType: String, data: [UInt8]) {
        self.filename = filename
        self.contentType = contentType
        self.data = data
    }
}

/// An image the HTML references with `cid:`.
public struct OutgoingInlineImage: Equatable, Sendable {
    public var contentID: String
    public var contentType: String
    public var filename: String?
    public var data: [UInt8]

    public init(contentID: String, contentType: String, filename: String? = nil, data: [UInt8]) {
        self.contentID = contentID
        self.contentType = contentType
        self.filename = filename
        self.data = data
    }
}

/// What the composer produces; `MessageBuilder` turns it into RFC 5322.
public struct OutgoingMessage: Equatable, Sendable {
    public var from: Mailbox
    public var to: [Mailbox] = []
    public var cc: [Mailbox] = []
    public var bcc: [Mailbox] = []
    public var replyTo: Mailbox?
    public var subject = ""
    public var html = ""
    /// Text alternative; when nil it is derived from the HTML.
    public var text: String?
    /// Message-ID of the message being answered, without brackets.
    public var inReplyTo: String?
    public var references: [String] = []
    public var attachments: [OutgoingAttachment] = []
    public var inlineImages: [OutgoingInlineImage] = []
    /// Fixed Message-ID (without brackets); generated when nil.
    public var messageID: String?
    /// Fixed Date (Unix seconds); now when nil.
    public var date: Int64?

    public init(from: Mailbox) {
        self.from = from
    }
}

public struct BuiltMessage: Equatable, Sendable {
    public var raw: [UInt8]
    /// Message-ID in the header, without brackets.
    public var messageID: String

    /// The `raw` field of `messages.send` and `drafts.create`.
    public var base64URL: String { MessageReader.encodeBase64URL(raw) }
}

/// Builds RFC 5322 messages: multipart/mixed > multipart/alternative > (text/plain, multipart/related > (text/html, images)).
public enum MessageBuilder {
    public static func build(_ message: OutgoingMessage) throws -> BuiltMessage {
        let addresses = [message.from] + message.to + message.cc + message.bcc + (message.replyTo.map { [$0] } ?? [])
        for mailbox in addresses { try mailbox.validate() }

        let messageID = cleanID(message.messageID) ?? generateID(domain: message.from.domain)
        let unix = message.date ?? Int64(Date().timeIntervalSince1970)
        let boundaries = Boundaries(seed: messageID)
        var out = Writer()

        out.header("MIME-Version", "1.0")
        out.header("Date", formatDate(unix))
        out.header("Message-ID", "<\(messageID)>")
        out.header("Subject", subjectValue(message.subject))
        out.header("From", addressList([message.from]))
        if !message.to.isEmpty { out.header("To", addressList(message.to)) }
        if !message.cc.isEmpty { out.header("Cc", addressList(message.cc)) }
        if !message.bcc.isEmpty { out.header("Bcc", addressList(message.bcc)) }
        if let replyTo = message.replyTo { out.header("Reply-To", addressList([replyTo])) }
        if let parent = validReference(message.inReplyTo) { out.header("In-Reply-To", "<\(parent)>") }
        let references = message.references.compactMap { validReference($0) }
        if !references.isEmpty { out.header("References", references.map { "<\($0)>" }.joined(separator: " ")) }

        let text = message.text ?? HTMLText.toText(message.html)
        let hasAttachments = !message.attachments.isEmpty
        let alternative = alternativeBody(message, text: text, boundaries: boundaries)
        if hasAttachments {
            out.header("Content-Type", "multipart/mixed; boundary=\"\(boundaries.mixed)\"")
            out.blank()
            out.line("--\(boundaries.mixed)")
            out.raw(alternative)
            for attachment in message.attachments {
                out.line("--\(boundaries.mixed)")
                out.raw(attachmentPart(attachment))
            }
            out.line("--\(boundaries.mixed)--")
        } else {
            out.raw(alternative)
        }
        return BuiltMessage(raw: out.bytes, messageID: messageID)
    }

    // MARK: - Structure

    private struct Boundaries {
        var alternative: String
        var related: String
        var mixed: String

        init(seed: String) {
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in seed.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
            let hex = String(format: "%016llx", hash)
            alternative = "=_gn_\(hex)_alt"
            related = "=_gn_\(hex)_rel"
            mixed = "=_gn_\(hex)_mixed"
        }
    }

    /// Headers and body of the `multipart/alternative` part (with its blank line).
    private static func alternativeBody(_ message: OutgoingMessage, text: String, boundaries: Boundaries) -> [UInt8] {
        var out = Writer()
        out.header("Content-Type", "multipart/alternative; boundary=\"\(boundaries.alternative)\"")
        out.blank()
        out.line("--\(boundaries.alternative)")
        out.raw(textPart("text/plain", text))
        out.line("--\(boundaries.alternative)")
        if message.inlineImages.isEmpty {
            out.raw(textPart("text/html", message.html))
        } else {
            out.header("Content-Type", "multipart/related; type=\"text/html\"; boundary=\"\(boundaries.related)\"")
            out.blank()
            out.line("--\(boundaries.related)")
            out.raw(textPart("text/html", message.html))
            for image in message.inlineImages {
                out.line("--\(boundaries.related)")
                out.raw(inlinePart(image))
            }
            out.line("--\(boundaries.related)--")
        }
        out.line("--\(boundaries.alternative)--")
        return out.bytes
    }

    private static func textPart(_ type: String, _ body: String) -> [UInt8] {
        var out = Writer()
        let normalized = crlf(body)
        out.header("Content-Type", "\(type); charset=\"utf-8\"")
        if isSevenBit(normalized) {
            out.header("Content-Transfer-Encoding", "7bit")
            out.blank()
            out.line(normalized)
        } else {
            out.header("Content-Transfer-Encoding", "quoted-printable")
            out.blank()
            out.line(quotedPrintable(Array(normalized.utf8)))
        }
        return out.bytes
    }

    private static func attachmentPart(_ attachment: OutgoingAttachment) -> [UInt8] {
        var out = Writer()
        let type = sanitizeContentType(attachment.contentType)
        let name = attachment.filename.isEmpty ? "attachment" : singleLine(attachment.filename)
        out.header("Content-Type", "\(type);\r\n \(parameter("name", name))")
        out.header("Content-Disposition", "attachment;\r\n \(parameter("filename", name))")
        if type == "message/rfc822", attachment.data.allSatisfy({ $0 < 0x80 && $0 != 0 }) {
            out.header("Content-Transfer-Encoding", "7bit")
            out.blank()
            out.raw(normalizeLineBreaks(attachment.data))
            out.crlf()
        } else {
            out.header("Content-Transfer-Encoding", "base64")
            out.blank()
            out.line(base64Lines(attachment.data))
        }
        return out.bytes
    }

    private static func inlinePart(_ image: OutgoingInlineImage) -> [UInt8] {
        var out = Writer()
        let type = sanitizeContentType(image.contentType)
        let identifier = cleanID(image.contentID) ?? "image"
        let name = image.filename.map(singleLine).flatMap { $0.isEmpty ? nil : $0 }
        out.header("Content-Type", name.map { "\(type);\r\n \(parameter("name", $0))" } ?? type)
        out.header("Content-ID", "<\(identifier)>")
        out.header("Content-Disposition", name.map { "inline;\r\n \(parameter("filename", $0))" } ?? "inline")
        out.header("X-Attachment-Id", identifier)
        out.header("Content-Transfer-Encoding", "base64")
        out.blank()
        out.line(base64Lines(image.data))
        return out.bytes
    }

    // MARK: - Header values

    static func singleLine(_ text: String) -> String {
        let cleaned = String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            scalar.properties.generalCategory == .control || scalar == "\u{2028}" || scalar == "\u{2029}" ? " " : scalar
        }))
        return cleaned.trimmingCharacters(in: .whitespaces)
    }

    private static func subjectValue(_ subject: String) -> String {
        encodeText(singleLine(subject))
    }

    /// ASCII text goes as is (folded at spaces); anything else, or tokens too long to fold, as encoded words.
    private static func encodeText(_ text: String) -> String {
        let longToken = text.split(separator: " ").contains { $0.count > 60 }
        if text.allSatisfy(\.isASCII), !text.contains("=?"), !longToken { return fold(text) }
        return HeaderCodec.encodeHeaderText(text)
    }

    /// Breaks an ASCII value at spaces so no line passes ~76 characters.
    private static func fold(_ text: String) -> String {
        var lines: [String] = []
        var current = ""
        for word in text.split(separator: " ", omittingEmptySubsequences: false) {
            if !current.isEmpty, current.count + 1 + word.count > 70 {
                lines.append(current)
                current = " " + word
            } else {
                current += current.isEmpty ? String(word) : " " + word
            }
        }
        lines.append(current)
        return lines.joined(separator: "\r\n")
    }

    private static func addressList(_ mailboxes: [Mailbox]) -> String {
        mailboxes.map(addressText).joined(separator: ",\r\n ")
    }

    private static func addressText(_ mailbox: Mailbox) -> String {
        guard let name = mailbox.name.map(singleLine), !name.isEmpty else { return mailbox.address }
        if name.allSatisfy(\.isASCII) {
            let plain = name.allSatisfy { $0.isLetter || $0.isNumber || $0 == " " || "!#$%&'*+-/=?^_`{|}~".contains($0) }
            if plain, !name.contains("=?") { return "\(name) <\(mailbox.address)>" }
            let escaped = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\" <\(mailbox.address)>"
        }
        return "\(HeaderCodec.encodeHeaderText(name)) <\(mailbox.address)>"
    }

    /// `name="value"` for ASCII, `name*=UTF-8''percent` (RFC 2231) otherwise.
    private static func parameter(_ name: String, _ value: String) -> String {
        if value.allSatisfy({ $0.isASCII }) {
            let escaped = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return "\(name)=\"\(escaped)\""
        }
        let unreserved = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~".utf8)
        var encoded = ""
        for byte in value.utf8 {
            encoded += unreserved.contains(byte) ? String(UnicodeScalar(byte)) : String(format: "%%%02X", byte)
        }
        return "\(name)*=UTF-8''\(encoded)"
    }

    static func sanitizeContentType(_ type: String) -> String {
        let pieces = type.trimmingCharacters(in: .whitespaces).lowercased()
        let parts = pieces.split(separator: "/", omittingEmptySubsequences: false)
        let token: (Substring) -> Bool = { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-.+_".contains($0)) }
        }
        guard parts.count == 2, token(parts[0]), token(parts[1]) else { return "application/octet-stream" }
        return pieces
    }

    /// A Message-ID or Content-ID without its brackets; nil when it is not a plausible id (spaces, controls, empty).
    static func cleanID(_ id: String?) -> String? { validReference(id) }

    /// A reference id (`In-Reply-To`, `References`) without its brackets, or nil when it is not a plausible id: those are dropped, not repaired.
    static func validReference(_ id: String?) -> String? {
        guard let id else { return nil }
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
        let bad = trimmed.unicodeScalars.contains { scalar in
            scalar == "<" || scalar == ">" || scalar.properties.isWhitespace || scalar.properties.generalCategory == .control
        }
        return trimmed.isEmpty || bad ? nil : trimmed
    }

    private static func generateID(domain: String?) -> String {
        var generator = SystemRandomNumberGenerator()
        let value = (UInt64.random(in: .min ... .max, using: &generator), UInt64.random(in: .min ... .max, using: &generator))
        let host = (domain.flatMap { $0.isEmpty ? nil : $0 } ?? "gnative.invalid")
        return String(format: "%016llx%016llx", value.0, value.1) + "@" + host
    }

    // MARK: - Date

    private static let weekdays = ["Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed"]
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func formatDate(_ unix: Int64) -> String {
        let seconds = Int(clamping: unix)
        let days = Int((Double(seconds) / 86_400).rounded(.down))
        let remainder = seconds - days * 86_400
        let civil = HeaderCodec.civilFromDays(days)
        let weekday = weekdays[((days % 7) + 7) % 7]
        return String(
            format: "%@, %02d %@ %04d %02d:%02d:%02d +0000",
            weekday, civil.day, months[civil.month - 1], civil.year, remainder / 3_600, remainder % 3_600 / 60, remainder % 60
        )
    }

    // MARK: - Body encodings

    /// Every style of line break (`\n`, `\r\n`, `\r`) as CRLF.
    static func crlf(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        var previousCR = false
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                if !previousCR { out.append(contentsOf: "\r\n".unicodeScalars) }
            } else {
                if previousCR { /* the CR already wrote its CRLF */ }
                if scalar == "\r" { out.append(contentsOf: "\r\n".unicodeScalars) } else { out.append(scalar) }
            }
            previousCR = scalar == "\r"
        }
        return String(out)
    }

    private static func normalizeLineBreaks(_ bytes: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count + bytes.count / 40)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x0D {
                out += [0x0D, 0x0A]
                if index + 1 < bytes.count, bytes[index + 1] == 0x0A { index += 1 }
            } else if byte == 0x0A {
                out += [0x0D, 0x0A]
            } else {
                out.append(byte)
            }
            index += 1
        }
        while out.suffix(2).elementsEqual([0x0D, 0x0A]) { out.removeLast(2) }
        return out
    }

    private static func isSevenBit(_ text: String) -> Bool {
        guard text.utf8.allSatisfy({ $0 < 0x80 && $0 != 0 }) else { return false }
        return text.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 76 } && !text.hasPrefix("From ")
    }

    private static func base64Lines(_ data: [UInt8]) -> String {
        Data(data).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
    }

    /// Quoted-printable (RFC 2045) with CRLF hard breaks and soft breaks at 76 columns.
    static func quotedPrintable(_ bytes: [UInt8]) -> String {
        var out = ""
        var lineLength = 0
        let hex = Array("0123456789ABCDEF")
        var index = 0
        func emit(_ piece: String) {
            if lineLength + piece.count > 75 {
                out += "=\r\n"
                lineLength = 0
            }
            out += piece
            lineLength += piece.count
        }
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x0D, index + 1 < bytes.count, bytes[index + 1] == 0x0A {
                out += "\r\n"
                lineLength = 0
                index += 2
                continue
            }
            let nextIsBreak = index + 1 >= bytes.count || bytes[index + 1] == 0x0D
            let literal = (byte >= 33 && byte <= 126 && byte != 0x3D) || ((byte == 0x20 || byte == 0x09) && !nextIsBreak)
            if literal {
                emit(String(UnicodeScalar(byte)))
            } else {
                emit("=" + String(hex[Int(byte >> 4)]) + String(hex[Int(byte & 0xF)]))
            }
            index += 1
        }
        return out
    }

    private struct Writer {
        var bytes: [UInt8] = []

        mutating func line(_ text: String) {
            bytes += Array(text.utf8)
            crlf()
        }

        mutating func header(_ name: String, _ value: String) { line("\(name): \(value)") }
        mutating func blank() { crlf() }
        mutating func crlf() { bytes += [0x0D, 0x0A] }
        mutating func raw(_ data: [UInt8]) { bytes += data }
    }
}

/// The app's own headers on queued messages (`X-Gnative-Send-Id`, `X-Gnative-Send-At`), and edits of a header block.
public enum MessageHeaderEditor {
    public static let sendIDHeader = "X-Gnative-Send-Id"
    public static let sendAtHeader = "X-Gnative-Send-At"

    private static func headerEnd(_ mime: [UInt8]) -> Int {
        var index = 0
        while index < mime.count {
            if mime[index] == 0x0A, index + 1 < mime.count, mime[index + 1] == 0x0A { return index + 1 }
            if mime[index] == 0x0A, index + 2 < mime.count, mime[index + 1] == 0x0D, mime[index + 2] == 0x0A { return index + 1 }
            index += 1
        }
        return mime.count
    }

    /// Splits the header block into lines (with terminators) grouped by field (continuations included).
    private static func fields(_ mime: [UInt8]) -> [Range<Int>] {
        let end = headerEnd(mime)
        var result: [Range<Int>] = []
        var start = 0
        var position = 0
        while position < end {
            var lineEnd = position
            while lineEnd < end, mime[lineEnd] != 0x0A { lineEnd += 1 }
            let next = min(lineEnd + 1, mime.count)
            let continuation = mime[position] == 0x20 || mime[position] == 0x09
            if !continuation, position > start {
                result.append(start..<position)
                start = position
            }
            position = next
        }
        if end > start { result.append(start..<end) }
        return result
    }

    private static func name(of field: Range<Int>, in mime: [UInt8]) -> String? {
        guard let colon = mime[field].firstIndex(of: 0x3A) else { return nil }
        return lossyUTF8(mime[field.lowerBound..<colon])
    }

    /// Value of the first header with this name (case-insensitive), unfolded.
    public static func value(_ mime: [UInt8], name: String) -> String? {
        for field in fields(mime) where Self.name(of: field, in: mime)?.caseInsensitiveCompare(name) == .orderedSame {
            guard let colon = mime[field].firstIndex(of: 0x3A) else { continue }
            let text = lossyUTF8(mime[(colon + 1)..<field.upperBound])
            return HeaderCodec.unfold(text).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// Adds `name: value` at the top when the header is absent.
    public static func adding(_ mime: [UInt8], name: String, value: String) -> [UInt8] {
        if self.value(mime, name: name) != nil { return mime }
        return Array("\(name): \(value)\r\n".utf8) + mime
    }

    /// Removes the header (and its continuation lines); the same bytes when absent.
    public static func removing(_ mime: [UInt8], name: String) -> [UInt8] {
        var out = mime
        for field in fields(mime).reversed() where Self.name(of: field, in: mime)?.caseInsensitiveCompare(name) == .orderedSame {
            out.removeSubrange(field)
        }
        return out
    }

    public static func setting(_ mime: [UInt8], name: String, value: String) -> [UInt8] {
        adding(removing(mime, name: name), name: name, value: value)
    }
}
