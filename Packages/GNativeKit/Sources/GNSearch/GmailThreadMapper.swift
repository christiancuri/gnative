import Foundation
import GNCore
import GNGmail

/// Turns a `threads.get` answer into the domain model the store holds.
public enum GmailThreadMapper {
    public static func messages(from thread: GmailThread, accountID: AccountID) -> [Message] {
        (thread.messages ?? []).map { message(from: $0, accountID: accountID, fallbackThreadID: thread.id) }
    }

    public static func message(from raw: GmailMessage, accountID: AccountID, fallbackThreadID: String) -> Message {
        let payload = raw.payload
        let header: (String) -> String? = { payload?.header($0) }
        let from = header("From").flatMap { parseAddresses($0).first }
        return Message(
            id: raw.id,
            accountID: accountID,
            threadID: raw.threadId ?? fallbackThreadID,
            internalDate: Date(timeIntervalSince1970: Double(raw.internalDate ?? 0) / 1000),
            historyID: raw.historyId.flatMap { UInt64($0) },
            sizeEstimate: raw.sizeEstimate ?? 0,
            snippet: raw.snippet ?? "",
            subject: header("Subject") ?? "",
            from: from,
            to: header("To").map(parseAddresses) ?? [],
            cc: header("Cc").map(parseAddresses) ?? [],
            bcc: header("Bcc").map(parseAddresses) ?? [],
            replyTo: header("Reply-To").map(parseAddresses) ?? [],
            dateHeader: header("Date").flatMap(parseDate),
            rfcMessageID: header("Message-ID") ?? header("Message-Id"),
            inReplyTo: header("In-Reply-To"),
            references: header("References")?.split(whereSeparator: \.isWhitespace).map(String.init) ?? [],
            listID: header("List-Id"),
            labelIDs: raw.labelIds ?? [],
            attachments: attachments(in: payload)
        )
    }

    /// Parts with a file name (or an attachment id) are attachments; inline ones carry a Content-ID or an `inline` disposition.
    static func attachments(in part: MessagePart?) -> [Attachment] {
        guard let part else { return [] }
        var found: [Attachment] = []
        let name = part.filename ?? ""
        if !name.isEmpty || part.body?.attachmentId != nil, let partID = part.partId {
            let contentID = part.header("Content-ID")?.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t"))
            let disposition = part.header("Content-Disposition")?.lowercased() ?? ""
            found.append(Attachment(
                partID: partID,
                attachmentID: part.body?.attachmentId,
                filename: name,
                mimeType: part.mimeType ?? "application/octet-stream",
                size: part.body?.size ?? 0,
                contentID: contentID,
                isInline: disposition.hasPrefix("inline")
            ))
        }
        for child in part.parts ?? [] { found += attachments(in: child) }
        return found
    }

    /// The text/plain parts, decoded as UTF-8, for the body index.
    public static func plainText(in part: MessagePart?) -> String {
        guard let part else { return "" }
        var pieces: [String] = []
        if part.mimeType == "text/plain", (part.filename ?? "").isEmpty, let data = part.body?.decodedData,
           let text = String(data: data, encoding: .utf8) {
            pieces.append(text)
        }
        for child in part.parts ?? [] { pieces.append(plainText(in: child)) }
        return pieces.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: Headers

    /// A minimal RFC 5322 address-list reader: `Name <a@b>`, `"Last, First" <a@b>`, bare `a@b`, comma separated.
    public static func parseAddresses(_ value: String) -> [EmailAddress] {
        var pieces: [String] = []
        var current = ""
        var inQuotes = false
        var depth = 0
        for character in value {
            switch character {
            case "\"": inQuotes.toggle(); current.append(character)
            case "<": depth += 1; current.append(character)
            case ">": depth = max(0, depth - 1); current.append(character)
            case "," where !inQuotes && depth == 0: pieces.append(current); current = ""
            default: current.append(character)
            }
        }
        pieces.append(current)
        return pieces.compactMap(parseAddress)
    }

    private static func parseAddress(_ piece: String) -> EmailAddress? {
        let text = piece.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let open = text.lastIndex(of: "<"), let close = text.lastIndex(of: ">"), open < close {
            let email = String(text[text.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            var name = String(text[..<open]).trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("\""), name.hasSuffix("\""), name.count >= 2 { name = String(name.dropFirst().dropLast()) }
            return email.isEmpty ? nil : EmailAddress(name: name.isEmpty ? nil : name, email: email)
        }
        return text.contains("@") ? EmailAddress(email: text) : nil
    }

    static func parseDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm Z"] {
            formatter.dateFormat = format
            let cleaned = value.replacingOccurrences(of: #"\s*\(.*\)\s*$"#, with: "", options: .regularExpression)
            if let date = formatter.date(from: cleaned) { return date }
        }
        return nil
    }
}
