import Foundation

/// What a `mailto:` link asks the composer to start with.
public struct MailtoDraft: Equatable, Sendable {
    public var to: [String] = []
    public var cc: [String] = []
    public var bcc: [String] = []
    public var subject = ""
    public var body = ""

    public init(to: [String] = [], cc: [String] = [], bcc: [String] = [], subject: String = "", body: String = "") {
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.subject = subject
        self.body = body
    }
}

/// Parses `mailto:` URLs (RFC 6068): the path and `to=` are recipients, `cc`, `bcc`, `subject` and `body` are percent-decoded, other headers
/// are ignored. A line break in the subject is dropped, so a link cannot smuggle in another header.
public enum MailtoParser {
    public static func parse(_ url: URL) -> MailtoDraft? {
        guard url.scheme?.lowercased() == "mailto" else { return nil }
        let text = url.absoluteString
        var rest = String(text.dropFirst("mailto:".count))
        if rest.hasPrefix("//") { rest.removeFirst(2) }
        let parts = rest.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var draft = MailtoDraft()
        draft.to = addresses(decode(String(parts.first ?? "")))
        guard parts.count == 2 else { return draft }
        for pair in parts[1].split(separator: "&") {
            let field = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard field.count == 2 else { continue }
            let name = decode(String(field[0])).lowercased()
            let value = decode(String(field[1]))
            switch name {
            case "to": draft.to += addresses(value)
            case "cc": draft.cc += addresses(value)
            case "bcc": draft.bcc += addresses(value)
            case "subject": draft.subject = value.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: " ")
            case "body": draft.body = value.replacingOccurrences(of: "\r\n", with: "\n")
            default: break
            }
        }
        return draft
    }

    private static func decode(_ text: String) -> String { text.removingPercentEncoding ?? text }

    private static func addresses(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
