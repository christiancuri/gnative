import Foundation

/// HTML and text utilities: escaping, HTML to plain text, `cid:` references and a tolerant tag scanner.
/// E-mail HTML is hostile and rarely well formed, so nothing here builds a tree: a scanner feeds functions that only
/// need to know "text or tag". Sanitizing for display belongs to another layer.
public enum HTMLText {
    // MARK: - Escaping

    /// Escapes element content (`&`, `<`, `>`).
    public static func escapeText(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.utf8.count + 8)
        for char in text.unicodeScalars {
            switch char {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            default: out.unicodeScalars.append(char)
            }
        }
        return out
    }

    /// Escapes a double-quoted attribute value.
    public static func escapeAttribute(_ text: String) -> String {
        var out = ""
        for char in text.unicodeScalars {
            switch char {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.unicodeScalars.append(char)
            }
        }
        return out
    }

    /// Plain text as HTML: escaped, each line break as `<br>` (Gmail's format).
    public static func plainTextToHTML(_ text: String) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return normalized.split(separator: "\n", omittingEmptySubsequences: false).map { escapeText(String($0)) }.joined(separator: "<br>")
    }

    // MARK: - Scanner

    enum Token {
        case text(String)
        case open(name: String, attributes: String, selfClosing: Bool, closed: Bool)
        case close(name: String)
        case ignored
    }

    /// Tokenizes tolerantly; never fails and never reads out of bounds, whatever the input.
    static func scan(_ html: String) -> [Token] {
        scanWithOffsets(Array(html.utf8)).map(\.token)
    }

    /// Like `scan`, with the UTF-8 offset where each token starts.
    static func scanWithOffsets(_ bytes: [UInt8]) -> [(token: Token, start: Int)] {
        var scanner = TagScanner(bytes: bytes)
        while scanner.position < scanner.bytes.count { scanner.step() }
        return Array(zip(scanner.tokens, scanner.starts)).map { (token: $0, start: $1) }
    }

    private struct TagScanner {
        let bytes: [UInt8]
        var position = 0
        var tokens: [Token] = []
        var starts: [Int] = []
        var rawUntil: String?

        init(bytes: [UInt8]) { self.bytes = bytes }

        private static func isNameByte(_ byte: UInt8) -> Bool {
            (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
                || byte == 0x2D || byte == 0x3A || byte == 0x5F
        }

        private static func isAlpha(_ byte: UInt8) -> Bool {
            (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
        }

        private func text(_ from: Int, _ to: Int) -> Token { .text(lossyUTF8(bytes[from..<to])) }

        private func indexOf(_ byte: UInt8, from: Int) -> Int? {
            var cursor = from
            while cursor < bytes.count {
                if bytes[cursor] == byte { return cursor }
                cursor += 1
            }
            return nil
        }

        private func hasPrefix(_ prefix: String, at index: Int) -> Bool {
            let pattern = Array(prefix.utf8)
            return index + pattern.count <= bytes.count && bytes[index..<(index + pattern.count)].elementsEqual(pattern)
        }

        private func nameEnd(from start: Int) -> Int {
            var end = start
            while end < bytes.count, Self.isNameByte(bytes[end]) { end += 1 }
            return end
        }

        mutating func step() {
            let before = position
            advance()
            // Every step emits exactly one token.
            while starts.count < tokens.count { starts.append(before) }
        }

        private mutating func advance() {
            if let name = rawUntil {
                rawUntil = nil
                if scanRawText(until: name) { return }
            }
            guard bytes[position] == 0x3C else {
                let end = indexOf(0x3C, from: position) ?? bytes.count
                tokens.append(text(position, end))
                position = end
                return
            }
            if hasPrefix("<!--", at: position) {
                scanComment()
            } else if hasPrefix("<!", at: position) || hasPrefix("<?", at: position) {
                position = (indexOf(0x3E, from: position).map { $0 + 1 }) ?? bytes.count
                tokens.append(.ignored)
            } else if position + 2 < bytes.count, bytes[position + 1] == 0x2F, Self.isAlpha(bytes[position + 2]) {
                scanClosingTag()
            } else if position + 1 < bytes.count, Self.isAlpha(bytes[position + 1]) {
                scanOpeningTag()
            } else {
                // A "<" that does not open a tag is text.
                tokens.append(.text("<"))
                position += 1
            }
        }

        /// Text of `script`/`style` up to the closing tag; false when there is none to emit.
        private mutating func scanRawText(until name: String) -> Bool {
            let needle = Array("</\(name)".utf8)
            var end = bytes.count
            var cursor = position
            while cursor + needle.count <= bytes.count {
                if zip(bytes[cursor..<(cursor + needle.count)], needle).allSatisfy({ HTMLText.lowercase($0) == $1 }) {
                    end = cursor
                    break
                }
                cursor += 1
            }
            guard end > position else { return false }
            tokens.append(text(position, end))
            position = end
            return true
        }

        private mutating func scanComment() {
            var cursor = position + 4
            var end = bytes.count
            while cursor + 2 < bytes.count {
                if bytes[cursor] == 0x2D, bytes[cursor + 1] == 0x2D, bytes[cursor + 2] == 0x3E {
                    end = cursor + 3
                    break
                }
                cursor += 1
            }
            tokens.append(.ignored)
            position = end
        }

        private mutating func scanClosingTag() {
            let end = nameEnd(from: position + 2)
            let name = lossyUTF8(bytes[(position + 2)..<end]).lowercased()
            position = (indexOf(0x3E, from: end).map { $0 + 1 }) ?? bytes.count
            tokens.append(.close(name: name))
        }

        private mutating func scanOpeningTag() {
            let end = nameEnd(from: position + 1)
            let name = lossyUTF8(bytes[(position + 1)..<end]).lowercased()
            var quote: UInt8?
            var cursor = end
            var closedAt: Int?
            while cursor < bytes.count {
                let byte = bytes[cursor]
                if let open = quote {
                    if byte == open { quote = nil }
                } else if byte == 0x22 || byte == 0x27 {
                    quote = byte
                } else if byte == 0x3E {
                    closedAt = cursor
                    break
                }
                cursor += 1
            }
            var attributes = lossyUTF8(bytes[end..<(closedAt ?? bytes.count)])
            while attributes.last?.isWhitespace == true { attributes.removeLast() }
            let selfClosing = attributes.hasSuffix("/")
            while attributes.hasSuffix("/") { attributes.removeLast() }
            position = closedAt.map { $0 + 1 } ?? bytes.count
            if name == "script" || name == "style", !selfClosing { rawUntil = name }
            tokens.append(.open(name: name, attributes: attributes, selfClosing: selfClosing, closed: closedAt != nil))
        }
    }

    static func lowercase(_ byte: UInt8) -> UInt8 {
        byte >= 0x41 && byte <= 0x5A ? byte + 32 : byte
    }

    // MARK: - Attributes and links

    /// Value of an attribute (name case-insensitive), entities decoded.
    static func attribute(_ attributes: String, _ wanted: String) -> String? {
        parseAttributes(attributes).first { $0.name == wanted.lowercased() }?.value
    }

    /// All attributes as (name, value) in source order; a valueless attribute has an empty value.
    static func parseAttributes(_ text: String) -> [(name: String, value: String)] {
        let bytes = Array(text.utf8)
        var result: [(String, String)] = []
        var index = 0
        func space(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C }
        while index < bytes.count {
            while index < bytes.count, space(bytes[index]) || bytes[index] == 0x2F { index += 1 }
            let nameStart = index
            while index < bytes.count, !space(bytes[index]), ![0x3D, 0x2F].contains(bytes[index]) { index += 1 }
            let name = lossyUTF8(bytes[nameStart..<index]).lowercased()
            while index < bytes.count, space(bytes[index]) { index += 1 }
            var value = ""
            if index < bytes.count, bytes[index] == 0x3D {
                index += 1
                while index < bytes.count, space(bytes[index]) { index += 1 }
                if index < bytes.count, bytes[index] == 0x22 || bytes[index] == 0x27 {
                    let quote = bytes[index]
                    let start = index + 1
                    index = start
                    while index < bytes.count, bytes[index] != quote { index += 1 }
                    value = lossyUTF8(bytes[start..<index])
                    index = min(index + 1, bytes.count)
                } else {
                    let start = index
                    while index < bytes.count, !space(bytes[index]) { index += 1 }
                    value = lossyUTF8(bytes[start..<index])
                }
            }
            if !name.isEmpty { result.append((name, HTMLText.decodeEntities(value))) }
        }
        return result
    }

    /// The http(s) `href` of the anchors, in document order, without repeats.
    public static func links(_ html: String) -> [String] {
        var out: [String] = []
        for case let .open(name, attributes, _, _) in scan(html) where name == "a" {
            guard let href = attribute(attributes, "href")?.trimmingCharacters(in: .whitespacesAndNewlines) else { continue }
            let lower = href.lowercased()
            if lower.hasPrefix("http://") || lower.hasPrefix("https://"), !out.contains(href) { out.append(href) }
        }
        return out
    }

    // MARK: - Entities

    private static let latin1Entities = [
        "nbsp", "iexcl", "cent", "pound", "curren", "yen", "brvbar", "sect", "uml", "copy", "ordf", "laquo", "not", "shy", "reg",
        "macr", "deg", "plusmn", "sup2", "sup3", "acute", "micro", "para", "middot", "cedil", "sup1", "ordm", "raquo", "frac14",
        "frac12", "frac34", "iquest", "Agrave", "Aacute", "Acirc", "Atilde", "Auml", "Aring", "AElig", "Ccedil", "Egrave", "Eacute",
        "Ecirc", "Euml", "Igrave", "Iacute", "Icirc", "Iuml", "ETH", "Ntilde", "Ograve", "Oacute", "Ocirc", "Otilde", "Ouml", "times",
        "Oslash", "Ugrave", "Uacute", "Ucirc", "Uuml", "Yacute", "THORN", "szlig", "agrave", "aacute", "acirc", "atilde", "auml",
        "aring", "aelig", "ccedil", "egrave", "eacute", "ecirc", "euml", "igrave", "iacute", "icirc", "iuml", "eth", "ntilde", "ograve",
        "oacute", "ocirc", "otilde", "ouml", "divide", "oslash", "ugrave", "uacute", "ucirc", "uuml", "yacute", "thorn", "yuml",
    ]

    private static let otherEntities: [String: UInt32] = [
        "quot": 0x22, "amp": 0x26, "apos": 0x27, "lt": 0x3C, "gt": 0x3E, "OElig": 0x152, "oelig": 0x153, "Scaron": 0x160,
        "scaron": 0x161, "Yuml": 0x178, "circ": 0x2C6, "tilde": 0x2DC, "ensp": 0x2002, "emsp": 0x2003, "thinsp": 0x2009,
        "zwnj": 0x200C, "zwj": 0x200D, "lrm": 0x200E, "rlm": 0x200F, "ndash": 0x2013, "mdash": 0x2014, "lsquo": 0x2018,
        "rsquo": 0x2019, "sbquo": 0x201A, "ldquo": 0x201C, "rdquo": 0x201D, "bdquo": 0x201E, "dagger": 0x2020, "Dagger": 0x2021,
        "bull": 0x2022, "hellip": 0x2026, "permil": 0x2030, "prime": 0x2032, "Prime": 0x2033, "lsaquo": 0x2039, "rsaquo": 0x203A,
        "euro": 0x20AC, "trade": 0x2122, "larr": 0x2190, "uarr": 0x2191, "rarr": 0x2192, "darr": 0x2193, "harr": 0x2194,
        "minus": 0x2212, "infin": 0x221E, "ne": 0x2260, "le": 0x2264, "ge": 0x2265, "hearts": 0x2665,
    ]

    static func namedEntity(_ name: String) -> Unicode.Scalar? {
        if let index = latin1Entities.firstIndex(of: name) { return Unicode.Scalar(UInt32(0xA0 + index)) }
        return otherEntities[name].flatMap(Unicode.Scalar.init)
    }

    private static func decodeEntity(_ body: Substring) -> Unicode.Scalar? {
        if body.hasPrefix("#") {
            let number = body.dropFirst()
            let code: UInt32?
            if number.hasPrefix("x") || number.hasPrefix("X") {
                code = UInt32(number.dropFirst(), radix: 16)
            } else {
                code = UInt32(number)
            }
            guard let code else { return nil }
            // Invalid references (surrogates, zero, beyond Unicode) become the replacement character.
            return Unicode.Scalar(code).flatMap { $0.value == 0 ? nil : $0 } ?? "\u{FFFD}"
        }
        return namedEntity(String(body))
    }

    /// Gmail's `snippet` field arrives HTML-escaped (`We&#39;re`): the text to show.
    public static func decodeSnippet(_ snippet: String) -> String { decodeEntities(snippet) }

    /// Decodes HTML entities; unknown ones stay as they are.
    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var rest = Substring(text)
        while let at = rest.firstIndex(of: "&") {
            out += rest[..<at]
            let tail = rest[rest.index(after: at)...]
            var decoded: (Unicode.Scalar, Substring)?
            if let semicolon = tail.prefix(33).firstIndex(of: ";"), let scalar = decodeEntity(tail[..<semicolon]) {
                decoded = (scalar, tail[tail.index(after: semicolon)...])
            }
            if let (scalar, remainder) = decoded {
                out.unicodeScalars.append(scalar)
                rest = remainder
            } else {
                out += "&"
                rest = tail
            }
        }
        out += rest
        return out
    }

    // MARK: - cid references

    /// The `cid:` ids the HTML references (`src="cid:abc"`, `url(cid:abc)`), decoded, lower case, sorted, unique.
    static func cidReferences(_ html: String) -> [String] {
        var found = Set<String>()
        let lower = html.lowercased()
        var search = lower.startIndex
        // Offsets map 1:1 only when lowercasing preserves the character count, which it does for ASCII-insensitive "cid:".
        let source = html
        while let range = lower.range(of: "cid:", range: search..<lower.endIndex) {
            let offset = lower.distance(from: lower.startIndex, to: range.upperBound)
            guard offset <= source.count else { break }
            let start = source.index(source.startIndex, offsetBy: offset)
            let end = source[start...].firstIndex { $0.isWhitespace || "\"')<>".contains($0) } ?? source.endIndex
            let identifier = percentDecode(decodeEntities(String(source[start..<end])))
            if !identifier.isEmpty { found.insert(identifier.lowercased()) }
            search = range.upperBound
        }
        return found.sorted()
    }

    private static func percentDecode(_ text: String) -> String {
        lossyUTF8(HeaderCodec.percentDecode(text))
    }
}
