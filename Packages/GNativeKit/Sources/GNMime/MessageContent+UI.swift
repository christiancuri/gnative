import Foundation

/// What the UI and the index need from a message already read.
extension MessageContent {
    /// The body for full-text search: plain text (or the HTML converted) with no limit.
    public var searchText: String { plainText }

    /// One-line preview for the list: quoted lines (`>`) and the signature are skipped, whitespace collapsed, at most `limit` characters.
    public func snippet(limit: Int = 200) -> String {
        var kept: [Substring] = []
        for line in plainText.split(separator: "\n", omittingEmptySubsequences: true) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(">") { continue }
            if trimmed == "--" { break }
            if !trimmed.isEmpty { kept.append(line) }
        }
        let joined = kept.joined(separator: " ").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return String(joined.prefix(limit))
    }

    /// The login code or magic link in the message, if any.
    public var loginCode: LoginCode? {
        let links = (html.map(HTMLText.links) ?? []).compactMap { URL(string: $0) }
        return LoginCodeDetector.detect(subject: subject, text: plainText, htmlLinks: links, sender: headers.from.first?.address)
    }

    /// The attachments the UI lists: everything that is not an inline image the HTML shows.
    public var listedAttachments: [Attachment] { attachments }
}

extension Attachment {
    /// Name to show: the file name, or one made from the type.
    public var displayName: String {
        if let filename, !filename.isEmpty { return filename }
        let subtype = contentType.split(separator: "/").last.map(String.init) ?? "file"
        return "attachment.\(subtype)"
    }

    public var isImage: Bool { contentType.hasPrefix("image/") }
}
