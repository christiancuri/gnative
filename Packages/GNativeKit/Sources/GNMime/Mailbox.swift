import Foundation

/// An e-mail address with an optional display name.
public struct Mailbox: Hashable, Sendable, CustomStringConvertible {
    /// Display name, already decoded (RFC 2047) and unquoted.
    public var name: String?
    public var address: String

    public init(_ address: String) {
        name = nil
        self.address = address
    }

    /// An empty (or blank) name becomes nil.
    public init(name: String, address: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmed.isEmpty ? nil : trimmed
        self.address = address
    }

    /// Reads a list written like a header (`Ana <ana@example.com>, bob@example.org`) or typed by the user.
    /// Whatever is not an address is dropped.
    public static func parseList(_ text: String) -> [Mailbox] {
        AddressParser.parse(text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " "))
    }

    /// Checks that the address can go in a header safely: a single `@`, no spaces, controls, `<>,;` or quotes.
    public func validate() throws {
        let invalid = MimeError.invalidAddress(address)
        let parts = address.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty, !parts[1].contains("@") else { throw invalid }
        let forbidden = address.unicodeScalars.contains { scalar in
            scalar.properties.isWhitespace || scalar.properties.generalCategory == .control || "<>,;\"".unicodeScalars.contains(scalar)
        }
        if forbidden { throw invalid }
    }

    /// Domain in lower case.
    public var domain: String? {
        address.lastIndex(of: "@").map { String(address[address.index(after: $0)...]).lowercased() }
    }

    public func sameAddress(_ other: String) -> Bool {
        address.caseInsensitiveCompare(other.trimmingCharacters(in: .whitespaces)) == .orderedSame
    }

    public var displayName: String { name ?? address }

    /// `Name <address>`, with the name quoted when it has special characters.
    public var description: String {
        guard let name else { return address }
        if name.contains(where: { "()<>[]:;@\\,.\"".contains($0) }) {
            let cleaned = name.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
            return "\"\(cleaned)\" <\(address)>"
        }
        return "\(name) <\(address)>"
    }
}

/// RFC 5322 address-list reader (quoted names, comments, groups, RFC 2047 names).
enum AddressParser {
    static func parse(_ text: String) -> [Mailbox] {
        segments(text).compactMap(mailbox)
    }

    /// Splits at top-level commas; a group's name is dropped and its members are kept.
    private static func segments(_ text: String) -> [String] {
        var splitter = Splitter()
        for char in text { splitter.feed(char) }
        splitter.result.append(splitter.current)
        return splitter.result
    }

    private struct Splitter {
        var result: [String] = []
        var current = ""
        var quoted = false
        var angle = false
        var comment = 0
        var escaped = false

        mutating func feed(_ char: Character) {
            if escaped {
                current.append(char)
                escaped = false
            } else if quoted {
                current.append(char)
                if char == "\\" { escaped = true } else if char == "\"" { quoted = false }
            } else if comment > 0 {
                current.append(char)
                if char == "(" { comment += 1 } else if char == ")" { comment -= 1 }
            } else {
                feedPlain(char)
            }
        }

        private mutating func feedPlain(_ char: Character) {
            switch char {
            case "\"": quoted = true; current.append(char)
            case "(": comment = 1; current.append(char)
            case "<": angle = true; current.append(char)
            case ">": angle = false; current.append(char)
            case ":" where !angle:
                // Group start: what came before is the group name.
                if current.contains("@") { current.append(char) } else { current = "" }
            case ",", ";":
                if angle { current.append(char) } else {
                    result.append(current)
                    current = ""
                }
            default: current.append(char)
            }
        }
    }

    private static func mailbox(_ segment: String) -> Mailbox? {
        let text = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let open = text.lastIndex(of: "<"), let close = text[open...].firstIndex(of: ">") {
            var address = String(text[text.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            // Obsolete source route: "@a,@b:user@host".
            if address.hasPrefix("@"), let colon = address.firstIndex(of: ":") {
                address = String(address[address.index(after: colon)...])
            }
            guard address.contains("@") else { return nil }
            let name = displayName(String(text[..<open]))
            return Mailbox(name: name, address: address)
        }
        let (stripped, comments) = removeComments(text)
        let tokens = stripped.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard let token = tokens.first(where: { $0.contains("@") }) else { return nil }
        let address = String(token).trimmingCharacters(in: CharacterSet(charactersIn: "\"<>"))
        guard address.contains("@") else { return nil }
        return Mailbox(name: comments.first.map(displayName) ?? "", address: address)
    }

    private static func removeComments(_ text: String) -> (String, [String]) {
        var out = ""
        var comments: [String] = []
        var depth = 0
        var current = ""
        var quoted = false
        var escaped = false
        for char in text {
            if depth == 0 {
                // Inside a quoted string parentheses are text, not comments.
                if escaped { escaped = false; out.append(char); continue }
                if quoted {
                    if char == "\\" { escaped = true } else if char == "\"" { quoted = false }
                    out.append(char)
                    continue
                }
                if char == "\"" { quoted = true; out.append(char); continue }
            }
            if char == "(" {
                if depth > 0 { current.append(char) }
                depth += 1
            } else if char == ")", depth > 0 {
                depth -= 1
                if depth == 0 { comments.append(current); current = "" } else { current.append(char) }
            } else if depth > 0 {
                current.append(char)
            } else {
                out.append(char)
            }
        }
        return (out, comments)
    }

    /// Unquotes and RFC 2047-decodes a display name.
    static func displayName(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let (withoutComments, _) = removeComments(text)
        text = withoutComments.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = ""
        var quoted = false
        var escaped = false
        for char in text {
            if escaped { out.append(char); escaped = false; continue }
            if quoted, char == "\\" { escaped = true; continue }
            if char == "\"" { quoted.toggle(); continue }
            out.append(char)
        }
        return HeaderCodec.decodeEncodedWords(out).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
