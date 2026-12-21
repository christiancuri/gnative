import Foundation

/// A parsed header block of a (sub)message: fields in order, values unfolded and still RFC 2047-encoded.
struct HeaderFields {
    var fields: [(name: String, value: String)] = []

    func first(_ name: String) -> String? {
        fields.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    func all(_ name: String) -> [String] {
        fields.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }.map(\.value)
    }
}

/// Reads RFC 5322 bytes into the internal part tree. Tolerant: broken MIME is read as well as possible.
enum RawParser {
    private static let knownHeaders: Set<String> = [
        "from", "to", "cc", "bcc", "subject", "date", "message-id", "content-type", "mime-version", "reply-to", "sender",
        "in-reply-to", "references", "received", "return-path", "content-transfer-encoding", "content-disposition",
        "content-id", "content-description", "delivered-to", "list-id", "list-unsubscribe", "x-mailer", "user-agent",
    ]

    static func parse(_ raw: [UInt8]) throws -> (headers: HeaderFields, root: Part) {
        let block = readHeaders(raw, from: 0, to: raw.count)
        guard block.fields.fields.contains(where: { knownHeaders.contains($0.name.lowercased()) }) else {
            throw MimeError.notAMessage
        }
        let root = parsePart(raw, headers: block.fields, body: block.bodyStart..<raw.count, id: "", depth: 0)
        return (block.fields, root)
    }

    // MARK: - Headers

    /// Reads header lines from `start` until the blank line (or a line that is not a header).
    static func readHeaders(_ bytes: [UInt8], from start: Int, to end: Int) -> (fields: HeaderFields, bodyStart: Int) {
        var result = HeaderFields()
        var position = start
        var currentName: String?
        var currentValue: [UInt8] = []

        func flush() {
            if let name = currentName {
                result.fields.append((name, HeaderCodec.decodeHeaderBytes(currentValue).trimmingCharacters(in: .whitespaces)))
            }
            currentName = nil
            currentValue = []
        }

        while position < end {
            var lineEnd = position
            while lineEnd < end, bytes[lineEnd] != 0x0A { lineEnd += 1 }
            let next = min(lineEnd + 1, end)
            var content = lineEnd
            if content > position, bytes[content - 1] == 0x0D { content -= 1 }
            if content == position {
                flush()
                return (result, next)
            }
            if bytes[position] == 0x20 || bytes[position] == 0x09 {
                if currentName != nil { currentValue += Array(bytes[position..<content]) }
            } else if let colon = bytes[position..<content].firstIndex(of: 0x3A), colon > position,
                      !bytes[position..<colon].contains(where: { $0 == 0x20 || $0 == 0x09 }) {
                flush()
                currentName = lossyUTF8(bytes[position..<colon])
                currentValue = Array(bytes[(colon + 1)..<content])
            } else {
                flush()
                return (result, position)
            }
            position = next
        }
        flush()
        return (result, end)
    }

    // MARK: - Parts

    static func parsePart(_ bytes: [UInt8], headers: HeaderFields, body: Range<Int>, id: String, depth: Int) -> Part {
        let bodyStart = body.lowerBound
        let end = body.upperBound
        var part = Part()
        part.id = id
        let typeHeader = headers.first("Content-Type").map(HeaderCodec.parseStructured)
        let (contentType, params) = normalizedType(typeHeader)
        part.contentType = contentType
        part.params = params
        let dispositionHeader = headers.first("Content-Disposition").map(HeaderCodec.parseStructured)
        switch dispositionHeader?.value {
        case "attachment": part.disposition = .attachment
        case "inline": part.disposition = .inline
        default: part.disposition = .unspecified
        }
        let name = dispositionHeader?.param("filename") ?? typeHeader?.param("name")
        part.filename = name.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        part.contentID = headers.first("Content-ID").map(cleanID).flatMap { $0.isEmpty ? nil : $0 }
        part.transferEncoding = (headers.first("Content-Transfer-Encoding") ?? "7bit")
            .trimmingCharacters(in: .whitespaces).lowercased()
        part.rawBody = bodyStart..<end

        if part.isMultipart, depth < maxPartDepth, let boundary = part.param("boundary"), !boundary.isEmpty {
            let ranges = splitMultipart(bytes, from: bodyStart, to: end, boundary: boundary)
            for (index, range) in ranges.enumerated() {
                let block = readHeaders(bytes, from: range.lowerBound, to: range.upperBound)
                part.children.append(parsePart(
                    bytes, headers: block.fields, body: block.bodyStart..<max(block.bodyStart, range.upperBound),
                    id: childID(id, index), depth: depth + 1
                ))
            }
            return part
        }

        let decoded = transferDecode(Array(bytes[bodyStart..<end]), encoding: part.transferEncoding)
        part.size = decoded.count
        if part.mainType == "text" {
            part.data = .text(HeaderCodec.decodeText(decoded, charset: part.param("charset")))
        } else if part.contentID != nil {
            part.data = .bytes(decoded)
        }
        return part
    }

    private static func normalizedType(_ header: HeaderCodec.Structured?) -> (String, [(name: String, value: String)]) {
        guard let header, !header.value.isEmpty else { return ("text/plain", []) }
        let pieces = header.value.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        let main = pieces[0]
        let sub: String
        if pieces.count > 1, !pieces[1].isEmpty {
            sub = pieces[1]
        } else {
            sub = main == "text" ? "plain" : (main == "multipart" ? "mixed" : "octet-stream")
        }
        return ("\(main)/\(sub)", header.params)
    }

    static func cleanID(_ id: String) -> String {
        id.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "<>")).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Multipart

    /// Ranges of the parts between delimiter lines; an unterminated last part runs to the end.
    static func splitMultipart(_ bytes: [UInt8], from start: Int, to end: Int, boundary: String) -> [Range<Int>] {
        let delimiter = Array(("--" + boundary).utf8)
        var ranges: [Range<Int>] = []
        var partStart: Int?
        var position = start
        while position < end {
            var lineEnd = position
            while lineEnd < end, bytes[lineEnd] != 0x0A { lineEnd += 1 }
            let next = min(lineEnd + 1, end)
            if isDelimiter(bytes, at: position, lineEnd: lineEnd, delimiter: delimiter) {
                if let from = partStart {
                    var upper = position
                    // The line break before a delimiter belongs to the delimiter.
                    if upper > from, bytes[upper - 1] == 0x0A { upper -= 1 }
                    if upper > from, bytes[upper - 1] == 0x0D { upper -= 1 }
                    ranges.append(from..<max(upper, from))
                }
                let closing = lineEnd - position >= delimiter.count + 2
                    && bytes[position + delimiter.count] == 0x2D && bytes[position + delimiter.count + 1] == 0x2D
                if closing { return ranges }
                partStart = next
            }
            position = next
        }
        if let from = partStart, from <= end { ranges.append(from..<end) }
        return ranges
    }

    private static func isDelimiter(_ bytes: [UInt8], at position: Int, lineEnd: Int, delimiter: [UInt8]) -> Bool {
        guard lineEnd - position >= delimiter.count, bytes[position..<(position + delimiter.count)].elementsEqual(delimiter) else {
            return false
        }
        var index = position + delimiter.count
        if index + 1 < lineEnd, bytes[index] == 0x2D, bytes[index + 1] == 0x2D { index += 2 }
        while index < lineEnd {
            let byte = bytes[index]
            if byte != 0x20, byte != 0x09, byte != 0x0D { return false }
            index += 1
        }
        return true
    }

    // MARK: - Transfer encodings

    static func transferDecode(_ body: [UInt8], encoding: String) -> [UInt8] {
        switch encoding {
        case "base64": return base64Decode(body)
        case "quoted-printable": return quotedPrintableDecode(body)
        default: return body
        }
    }

    static func base64Decode(_ input: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(input.count * 3 / 4)
        var accumulator: UInt32 = 0
        var bits = 0
        for byte in input {
            let value: UInt32
            switch byte {
            case 0x41...0x5A: value = UInt32(byte - 0x41)
            case 0x61...0x7A: value = UInt32(byte - 0x61 + 26)
            case 0x30...0x39: value = UInt32(byte - 0x30 + 52)
            case 0x2B, 0x2D: value = 62
            case 0x2F, 0x5F: value = 63
            case 0x3D: continue
            default: continue
            }
            accumulator = (accumulator << 6) | value
            bits += 6
            if bits >= 8 {
                bits -= 8
                out.append(UInt8((accumulator >> UInt32(bits)) & 0xFF))
            }
        }
        return out
    }

    static func quotedPrintableDecode(_ input: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(input.count)
        var index = 0
        while index < input.count {
            let byte = input[index]
            if byte == 0x3D {
                if index + 2 < input.count, let high = HeaderCodec.hexValue(input[index + 1]), let low = HeaderCodec.hexValue(input[index + 2]) {
                    out.append(high << 4 | low)
                    index += 3
                    continue
                }
                // Soft line break: "=" then optional spaces, then CRLF or LF.
                var cursor = index + 1
                while cursor < input.count, input[cursor] == 0x20 || input[cursor] == 0x09 { cursor += 1 }
                if cursor < input.count, input[cursor] == 0x0D { cursor += 1 }
                if cursor < input.count, input[cursor] == 0x0A {
                    index = cursor + 1
                    continue
                }
                if cursor >= input.count {
                    // A dangling "=" at the end of the data.
                    index = input.count
                    continue
                }
            }
            out.append(byte)
            index += 1
        }
        return out
    }

    // MARK: - Extraction

    /// The bytes of a part as the sender sent them: transfer encoding undone, charset intact.
    static func extract(_ raw: [UInt8], partID: String) throws -> [UInt8] {
        let notFound = MimeError.partNotFound(partID)
        let (_, root) = try parse(raw)
        var current = root
        if !partID.isEmpty {
            for step in partID.split(separator: ".", omittingEmptySubsequences: false) {
                guard !step.isEmpty, step.allSatisfy(\.isASCIIDigit), let position = Int(step),
                      current.isMultipart, position < current.children.count else { throw notFound }
                current = current.children[position]
            }
        }
        guard !current.isMultipart, let range = current.rawBody else {
            throw notFound
        }
        return transferDecode(Array(raw[range]), encoding: current.transferEncoding)
    }
}

extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
