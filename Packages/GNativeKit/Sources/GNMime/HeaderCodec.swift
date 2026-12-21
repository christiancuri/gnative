import Foundation

/// Header-level codecs: RFC 2047 encoded words, charsets, RFC 2231 parameters and RFC 5322 dates.
enum HeaderCodec {
    // MARK: - Charsets

    static func stringEncoding(forCharset name: String) -> String.Encoding? {
        let cleaned = name.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).lowercased()
        let cfName = cleaned == "utf8" ? "utf-8" : cleaned
        let cf = CFStringConvertIANACharSetNameToEncoding(cfName as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    private static func decodeUTF16(_ bytes: [UInt8], littleEndianDefault: Bool) -> String {
        var data = bytes
        var little = littleEndianDefault
        if data.count >= 2, data[0] == 0xFF, data[1] == 0xFE {
            little = true
            data.removeFirst(2)
        } else if data.count >= 2, data[0] == 0xFE, data[1] == 0xFF {
            little = false
            data.removeFirst(2)
        }
        var units: [UInt16] = []
        units.reserveCapacity(data.count / 2)
        var index = 0
        while index + 1 < data.count {
            let pair = (UInt16(data[index]), UInt16(data[index + 1]))
            units.append(little ? pair.0 | (pair.1 << 8) : (pair.0 << 8) | pair.1)
            index += 2
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// windows-1252 for bytes Foundation refuses (unassigned slots become Latin-1).
    private static func decodeWindows1252(_ bytes: [UInt8]) -> String {
        if let text = String(bytes: bytes, encoding: .windowsCP1252) { return text }
        return String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) }))
    }

    private static func validUTF8(_ bytes: [UInt8]) -> String? {
        String(validating: bytes, as: UTF8.self)
    }

    /// Bytes of a text part to UTF-8, by the declared charset (with the legacy's fallbacks).
    static func decodeText(_ bytes: [UInt8], charset: String?) -> String {
        let label = charset?.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).lowercased() ?? "utf-8"
        if ["utf-8", "utf8", "us-ascii", "ascii"].contains(label) {
            if let text = validUTF8(bytes) { return text }
            // No charset and not UTF-8: in the real world it is almost always windows-1252.
            return charset == nil ? decodeWindows1252(bytes) : lossyUTF8(bytes)
        }
        // Valid UTF-8 with non-ASCII bytes and no NUL is UTF-8, whatever the label says.
        if !bytes.contains(0), bytes.contains(where: { $0 >= 0x80 }), let text = validUTF8(bytes) {
            return text
        }
        switch label {
        case "utf-16", "utf-16le", "utf16": return decodeUTF16(bytes, littleEndianDefault: true)
        case "utf-16be": return decodeUTF16(bytes, littleEndianDefault: false)
        case "windows-1252", "cp1252", "x-cp1252": return decodeWindows1252(bytes)
        default: break
        }
        if let encoding = stringEncoding(forCharset: label), let text = String(bytes: bytes, encoding: encoding) {
            return text
        }
        if ["iso-8859-1", "latin1", "latin-1", "l1"].contains(label) {
            return String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) }))
        }
        return lossyUTF8(bytes)
    }

    /// Header bytes: UTF-8 when valid, else Latin-1/windows-1252.
    static func decodeHeaderBytes(_ bytes: [UInt8]) -> String {
        validUTF8(bytes) ?? decodeWindows1252(bytes)
    }

    // MARK: - RFC 2047

    /// Decodes every `=?charset?B|Q?text?=` word; whitespace between two adjacent words is dropped.
    static func decodeEncodedWords(_ text: String) -> String {
        guard text.contains("=?") else { return text }
        var out = ""
        var rest = Substring(text)
        var previousWasEncoded = false
        var pendingSpace = ""
        while !rest.isEmpty {
            guard let start = rest.range(of: "=?") else {
                out += pendingSpace + rest
                break
            }
            let before = rest[..<start.lowerBound]
            if let (decoded, length) = decodeWord(rest[start.lowerBound...]) {
                let whitespaceOnly = before.allSatisfy { $0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\n" }
                if previousWasEncoded, whitespaceOnly {
                    // Drop the separator between encoded words.
                } else {
                    out += pendingSpace + before
                }
                pendingSpace = ""
                out += decoded
                previousWasEncoded = true
                rest = rest[start.lowerBound...].dropFirst(length)
            } else {
                out += pendingSpace + before + "=?"
                pendingSpace = ""
                previousWasEncoded = false
                rest = rest[start.upperBound...]
            }
        }
        return out
    }

    /// Parses an encoded word at the start of `text`; returns the decoded text and the characters consumed.
    private static func decodeWord(_ text: Substring) -> (String, Int)? {
        let body = text.dropFirst(2)
        let pieces = body.split(separator: "?", maxSplits: 3, omittingEmptySubsequences: false)
        guard pieces.count == 4, pieces[3].hasPrefix("=") else { return nil }
        let charsetPart = pieces[0]
        let encoding = pieces[1].lowercased()
        let payload = pieces[2]
        guard encoding == "b" || encoding == "q", !payload.contains(" ") else { return nil }
        let charset = String(charsetPart.split(separator: "*", maxSplits: 1).first ?? "utf-8")
        let bytes: [UInt8]
        if encoding == "b" {
            guard let data = Data(base64Encoded: padded(String(payload))) else { return nil }
            bytes = [UInt8](data)
        } else {
            bytes = decodeQ(String(payload))
        }
        let length = 2 + pieces[0].count + 1 + 1 + 1 + payload.count + 2
        return (decodeText(bytes, charset: charset), length)
    }

    private static func padded(_ text: String) -> String {
        let remainder = text.count % 4
        return remainder == 0 ? text : text + String(repeating: "=", count: 4 - remainder)
    }

    private static func decodeQ(_ text: String) -> [UInt8] {
        var out: [UInt8] = []
        let bytes = Array(text.utf8)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == UInt8(ascii: "_") {
                out.append(0x20)
            } else if byte == UInt8(ascii: "="), index + 2 < bytes.count,
                      let high = hexValue(bytes[index + 1]), let low = hexValue(bytes[index + 2]) {
                out.append(high << 4 | low)
                index += 2
            } else {
                out.append(byte)
            }
            index += 1
        }
        return out
    }

    static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: byte - 0x30
        case 0x61...0x66: byte - 0x61 + 10
        case 0x41...0x46: byte - 0x41 + 10
        default: nil
        }
    }

    /// Encodes header text. ASCII passes through; anything else becomes UTF-8 encoded words of at most 75 characters.
    static func encodeHeaderText(_ text: String) -> String {
        if text.allSatisfy(\.isASCII) { return text }
        var words: [String] = []
        var chunk: [UInt8] = []
        for scalar in text.unicodeScalars {
            let bytes = Array(String(scalar).utf8)
            if chunk.count + bytes.count > 42 {
                words.append(encodedWord(chunk))
                chunk = []
            }
            chunk += bytes
        }
        if !chunk.isEmpty { words.append(encodedWord(chunk)) }
        return words.joined(separator: "\r\n ")
    }

    private static func encodedWord(_ bytes: [UInt8]) -> String {
        "=?UTF-8?B?" + Data(bytes).base64EncodedString() + "?="
    }

    // MARK: - Unfolding and structured values

    /// Removes the line breaks of a folded header, keeping the whitespace that follows them.
    static func unfold(_ value: String) -> String {
        value.replacingOccurrences(of: "\r\n", with: "").replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
    }

    static func collapseWhitespace(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    struct Structured {
        var value: String
        var params: [(name: String, value: String)]

        func param(_ name: String) -> String? {
            params.first { $0.name == name }?.value
        }
    }

    /// Parses `value; name=token; name="quoted"; name*=utf-8''enc; name*0=...` (RFC 2045 and RFC 2231).
    static func parseStructured(_ header: String) -> Structured {
        let pieces = splitTopLevel(header, separator: ";")
        let value = (pieces.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var simple: [(String, String)] = []
        var segments: [String: [(index: Int, encoded: Bool, text: String)]] = [:]
        var order: [String] = []
        for piece in pieces.dropFirst() {
            guard let equals = piece.firstIndex(of: "=") else { continue }
            var name = piece[..<equals].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let text = unquote(String(piece[piece.index(after: equals)...]).trimmingCharacters(in: .whitespacesAndNewlines))
            var encoded = false
            if name.hasSuffix("*") { encoded = true; name.removeLast() }
            var index = -1
            if let star = name.lastIndex(of: "*"), let number = Int(name[name.index(after: star)...]) {
                index = number
                name = String(name[..<star])
            }
            if index < 0, !encoded {
                simple.append((name, decodeEncodedWords(text)))
                continue
            }
            if segments[name] == nil { order.append(name) }
            segments[name, default: []].append((max(index, 0), encoded, text))
        }
        var params = simple
        for name in order {
            let sorted = (segments[name] ?? []).sorted { $0.index < $1.index }
            params.append((name, joinExtended(sorted)))
        }
        return Structured(value: value, params: params)
    }

    private static func joinExtended(_ sorted: [(index: Int, encoded: Bool, text: String)]) -> String {
        var charset = "utf-8"
        var bytes: [UInt8] = []
        for (position, segment) in sorted.enumerated() {
            var text = segment.text
            if segment.encoded {
                if position == 0, let first = text.firstIndex(of: "'"), let second = text[text.index(after: first)...].firstIndex(of: "'") {
                    charset = String(text[..<first])
                    text = String(text[text.index(after: second)...])
                }
                bytes += percentDecode(text)
            } else {
                bytes += Array(text.utf8)
            }
        }
        return decodeText(bytes, charset: charset.isEmpty ? "utf-8" : charset)
    }

    static func percentDecode(_ text: String) -> [UInt8] {
        let input = Array(text.utf8)
        var out: [UInt8] = []
        var index = 0
        while index < input.count {
            if input[index] == UInt8(ascii: "%"), index + 2 < input.count,
               let high = hexValue(input[index + 1]), let low = hexValue(input[index + 2]) {
                out.append(high << 4 | low)
                index += 3
            } else {
                out.append(input[index])
                index += 1
            }
        }
        return out
    }

    static func splitTopLevel(_ text: String, separator: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var quoted = false
        var escaped = false
        for char in text {
            if escaped { current.append(char); escaped = false; continue }
            if quoted, char == "\\" { current.append(char); escaped = true; continue }
            if char == "\"" { quoted.toggle() }
            if char == separator, !quoted {
                result.append(current)
                current = ""
            } else {
                current.append(char)
            }
        }
        result.append(current)
        return result
    }

    static func unquote(_ text: String) -> String {
        guard text.hasPrefix("\""), text.count >= 1 else { return text }
        var out = ""
        var escaped = false
        for char in text.dropFirst() {
            if escaped { out.append(char); escaped = false; continue }
            if char == "\\" { escaped = true; continue }
            if char == "\"" { break }
            out.append(char)
        }
        return out
    }

    // MARK: - Dates

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// RFC 5322 date (with the obsolete zone names) to Unix seconds and the zone offset in minutes.
    static func parseDate(_ text: String) -> MessageDate? {
        var cleaned = text
        if let open = cleaned.firstIndex(of: "(") { cleaned = String(cleaned[..<open]) }
        let tokens = cleaned.replacingOccurrences(of: ",", with: " ").split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        var items = tokens
        if let first = items.first, first.rangeOfCharacter(from: .decimalDigits) == nil { items.removeFirst() }
        guard items.count >= 4, let day = Int(items[0]),
              let month = months.firstIndex(of: items[1].prefix(3).lowercased()), var year = Int(items[2]) else { return nil }
        if year < 50 { year += 2000 } else if year < 100 { year += 1900 }
        let time = items[3].split(separator: ":").compactMap { Int($0) }
        guard time.count >= 2, (1...31).contains(day) else { return nil }
        let seconds = time.count > 2 ? time[2] : 0
        let offset = items.count > 4 ? zoneOffset(items[4]) : 0
        let days = daysFromCivil(year: year, month: month + 1, day: day)
        let local = days * 86_400 + time[0] * 3_600 + time[1] * 60 + seconds
        return MessageDate(unix: Int64(local - offset * 60), offsetMinutes: offset)
    }

    private static func zoneOffset(_ zone: String) -> Int {
        let named = ["ut": 0, "utc": 0, "gmt": 0, "z": 0, "est": -300, "edt": -240, "cst": -360, "cdt": -300,
                     "mst": -420, "mdt": -360, "pst": -480, "pdt": -420]
        if let offset = named[zone.lowercased()] { return offset }
        guard let sign = zone.first, sign == "+" || sign == "-", zone.count >= 5, let value = Int(zone.dropFirst().prefix(4)) else { return 0 }
        let minutes = (value / 100) * 60 + value % 100
        return sign == "-" ? -minutes : minutes
    }

    /// Days since 1970-01-01 of a proleptic Gregorian date.
    static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let adjusted = month <= 2 ? year - 1 : year
        let era = (adjusted >= 0 ? adjusted : adjusted - 399) / 400
        let yearOfEra = adjusted - era * 400
        let shifted = month > 2 ? month - 3 : month + 9
        let dayOfYear = (153 * shifted + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// Inverse of `daysFromCivil`.
    static func civilFromDays(_ days: Int) -> (year: Int, month: Int, day: Int) {
        let shifted = days + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthIndex = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * monthIndex + 2) / 5 + 1
        let month = monthIndex < 10 ? monthIndex + 3 : monthIndex - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return (year, month, day)
    }
}
