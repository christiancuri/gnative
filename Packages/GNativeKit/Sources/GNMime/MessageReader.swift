import Foundation

/// Entry points for reading messages: Gmail's `raw` format (RFC 5322 bytes) and `full` format (JSON payload).
public enum MessageReader {
    /// Reads RFC 5322 bytes.
    public static func parseRaw(_ raw: [UInt8]) throws -> MessageContent {
        guard !raw.isEmpty else { throw MimeError.notAMessage }
        let (headers, root) = try RawParser.parse(raw)
        return build(headers: parseHeaders(headers), root: root)
    }

    /// Reads the `raw` field of the Gmail API (base64url, padding optional).
    public static func parseRawBase64URL(_ text: String) throws -> MessageContent {
        try parseRaw(decodeBase64URL(text))
    }

    /// The bytes of one part (transfer encoding undone, charset intact). `message/rfc822` returns the nested message.
    public static func extractPart(_ raw: [UInt8], partID: String) throws -> [UInt8] {
        try RawParser.extract(raw, partID: partID)
    }

    /// Tolerant base64url: padding optional, `+/` accepted, whitespace ignored.
    public static func decodeBase64URL(_ text: String) throws -> [UInt8] {
        let allowed = text.utf8.filter { byte in
            !(byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09)
        }
        for byte in allowed {
            let valid = (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x30 && byte <= 0x39)
                || byte == 0x2B || byte == 0x2F || byte == 0x2D || byte == 0x5F || byte == 0x3D
            if !valid { throw MimeError.invalidBase64 }
        }
        return RawParser.base64Decode(allowed)
    }

    /// Encodes for the Gmail API (`raw` of `messages.send`): base64url without padding.
    public static func encodeBase64URL(_ bytes: [UInt8]) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func build(headers: MessageHeaders, root: Part) -> MessageContent {
        var content = MessageContent()
        content.headers = headers
        let classified = classify(root)
        content.text = classified.text
        content.html = classified.html
        content.inlineImages = classified.inlineImages
        content.attachments = classified.attachments
        content.calendars = classified.calendars
        return content
    }

    // MARK: - Headers

    static func parseHeaders(_ fields: HeaderFields) -> MessageHeaders {
        var headers = MessageHeaders()
        headers.messageID = fields.first("Message-ID").flatMap { ids($0).first }
        headers.inReplyTo = fields.first("In-Reply-To").map(ids) ?? []
        headers.references = fields.all("References").flatMap(ids)
        headers.subject = fields.first("Subject").map { HeaderCodec.collapseWhitespace(HeaderCodec.decodeEncodedWords(HeaderCodec.unfold($0))) }
        headers.from = mailboxes(fields, "From")
        headers.sender = mailboxes(fields, "Sender")
        headers.replyTo = mailboxes(fields, "Reply-To")
        headers.to = mailboxes(fields, "To")
        headers.cc = mailboxes(fields, "Cc")
        headers.bcc = mailboxes(fields, "Bcc")
        headers.date = fields.first("Date").flatMap { HeaderCodec.parseDate(HeaderCodec.unfold($0)) }
        headers.listID = fields.first("List-Id").map { HeaderCodec.collapseWhitespace(HeaderCodec.unfold($0)) }
        headers.listUnsubscribe = fields.first("List-Unsubscribe").map { HeaderCodec.collapseWhitespace(HeaderCodec.unfold($0)) }
        headers.listUnsubscribePost = fields.first("List-Unsubscribe-Post").map { HeaderCodec.collapseWhitespace(HeaderCodec.unfold($0)) }
        return headers
    }

    private static func mailboxes(_ fields: HeaderFields, _ name: String) -> [Mailbox] {
        fields.all(name).flatMap { Mailbox.parseList(HeaderCodec.unfold($0)) }
    }

    /// Message ids in `<a@b> <c@d>` (brackets removed).
    static func ids(_ value: String) -> [String] {
        var out: [String] = []
        var rest = Substring(value)
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            let id = rest[rest.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
            if !id.isEmpty { out.append(id) }
            rest = rest[rest.index(after: close)...]
        }
        if out.isEmpty {
            out = value.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," }).map(String.init).filter { $0.contains("@") }
        }
        return out
    }
}

// MARK: - Gmail "full" format

/// `users.messages.get?format=full` payload.
struct GmailPayload: Codable {
    struct Header: Codable { var name = ""; var value = "" }
    struct Body: Codable {
        var size: Int?
        var data: String?
        var attachmentId: String?
    }
    var partId: String?
    var mimeType: String?
    var filename: String?
    var headers: [Header]?
    var body: Body?
    var parts: [GmailPayload]?
}

extension MessageReader {
    /// Reads Gmail's `full` format: the message object (with `payload`) or just the payload, as JSON.
    public static func parseFull(json: [UInt8]) throws -> MessageContent {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: Data(json))
        } catch {
            throw MimeError.invalidPayload("not JSON")
        }
        guard var dictionary = object as? [String: Any] else { throw MimeError.invalidPayload("not an object") }
        if let payload = dictionary["payload"] as? [String: Any] { dictionary = payload }
        let data: Data
        let payload: GmailPayload
        do {
            data = try JSONSerialization.data(withJSONObject: dictionary)
            payload = try JSONDecoder().decode(GmailPayload.self, from: data)
        } catch {
            throw MimeError.invalidPayload("unexpected shape")
        }
        return try parseFull(payload: payload)
    }

    static func parseFull(payload: GmailPayload) throws -> MessageContent {
        var fields = HeaderFields()
        for header in payload.headers ?? [] {
            let bad = header.name.isEmpty || header.name.contains(where: { $0 == ":" || $0 == "\r" || $0 == "\n" })
            if !bad { fields.fields.append((header.name, header.value)) }
        }
        let root = try convert(payload, id: "", depth: 0, fields: fields)
        return build(headers: parseHeaders(fields), root: root)
    }

    private static func convert(_ payload: GmailPayload, id: String, depth: Int, fields: HeaderFields) throws -> Part {
        var part = Part()
        part.id = id
        var own = HeaderFields()
        for header in payload.headers ?? [] where !header.name.isEmpty { own.fields.append((header.name, header.value)) }
        let typeHeader = own.first("Content-Type").map(HeaderCodec.parseStructured)
        if let typeHeader, !typeHeader.value.isEmpty {
            part.contentType = typeHeader.value
            part.params = typeHeader.params
        } else if let mime = payload.mimeType, !mime.isEmpty {
            part.contentType = mime.lowercased()
        } else {
            part.contentType = "application/octet-stream"
        }
        let disposition = own.first("Content-Disposition").map(HeaderCodec.parseStructured)
        switch disposition?.value {
        case "attachment": part.disposition = .attachment
        case "inline": part.disposition = .inline
        default: part.disposition = .unspecified
        }
        let name = payload.filename.flatMap { $0.isEmpty ? nil : $0 } ?? disposition?.param("filename") ?? typeHeader?.param("name")
        part.filename = name.flatMap { $0.isEmpty ? nil : $0 }
        part.contentID = own.first("Content-ID").map(RawParser.cleanID).flatMap { $0.isEmpty ? nil : $0 }
        part.attachmentID = payload.body?.attachmentId
        let encoding = (own.first("Content-Transfer-Encoding") ?? "").lowercased()

        if part.isMultipart, depth < maxPartDepth, let children = payload.parts {
            for (index, child) in children.enumerated() {
                let childPart = try convert(child, id: child.partId ?? childID(id, index), depth: depth + 1, fields: fields)
                part.children.append(childPart)
            }
            return part
        }

        var bytes: [UInt8]?
        if let text = payload.body?.data, !text.isEmpty { bytes = try decodeBase64URL(text) }
        if let decoded = bytes, encoding == "quoted-printable" || encoding == "base64" {
            // Gmail already undid the transfer encoding; nothing to do. Kept explicit so it is not "fixed" later.
            bytes = decoded
        }
        let declared = payload.body?.size ?? 0
        part.size = declared > 0 ? declared : (bytes?.count ?? 0)
        if let bytes {
            if part.mainType == "text" {
                part.data = .text(HeaderCodec.decodeText(bytes, charset: part.param("charset")))
            } else {
                part.data = .bytes(bytes)
            }
        }
        return part
    }
}
