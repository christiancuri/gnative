import Foundation

/// A `mailto:` unsubscribe target (`mailto:address?subject=...&body=...`).
public struct MailtoTarget: Equatable, Sendable, Codable {
    public var address: String
    public var subject: String?
    public var body: String?

    public init(address: String, subject: String? = nil, body: String? = nil) {
        self.address = address
        self.subject = subject
        self.body = body
    }
}

/// The ways a message offers to leave a list, from the most convenient to the least.
public struct Unsubscribe: Equatable, Sendable, Codable {
    /// The `https:` URL that takes a `POST` with `List-Unsubscribe=One-Click` (RFC 8058: the message must also carry
    /// `List-Unsubscribe-Post: List-Unsubscribe=One-Click`).
    public var oneClick: URL?
    /// The `mailto:` to send an unsubscribe message to.
    public var mailto: MailtoTarget?
    /// An `http(s):` page to open in the browser.
    public var http: URL?

    public init(oneClick: URL? = nil, mailto: MailtoTarget? = nil, http: URL? = nil) {
        self.oneClick = oneClick
        self.mailto = mailto
        self.http = http
    }

    public var isEmpty: Bool { oneClick == nil && mailto == nil && http == nil }

    /// Reads `List-Unsubscribe` and `List-Unsubscribe-Post` (RFC 2369 and RFC 8058); nil when the message offers no way out.
    public static func parse(_ headers: MessageHeaders) -> Unsubscribe? {
        guard let value = headers.listUnsubscribe else { return nil }
        let oneClickAllowed = headers.listUnsubscribePost?.lowercased().contains("list-unsubscribe=one-click") == true
        var result = Unsubscribe()
        for item in bracketed(value) {
            if let mailto = parseMailto(item) {
                if result.mailto == nil { result.mailto = mailto }
                continue
            }
            guard let url = URL(string: item), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  url.host?.isEmpty == false else { continue }
            if result.http == nil {
                if oneClickAllowed, scheme == "https", result.oneClick == nil { result.oneClick = url }
                result.http = url
            }
        }
        return result.isEmpty ? nil : result
    }

    /// Decodes `%XX` (and `+` as space, as in forms); invalid sequences stay as they are.
    static func percentDecode(_ value: String) -> String {
        let input = Array(value.utf8)
        var out: [UInt8] = []
        var index = 0
        while index < input.count {
            let byte = input[index]
            if byte == 0x25, index + 2 < input.count,
               let high = HeaderCodec.hexValue(input[index + 1]), let low = HeaderCodec.hexValue(input[index + 2]) {
                out.append(high << 4 | low)
                index += 3
            } else {
                out.append(byte == 0x2B ? 0x20 : byte)
                index += 1
            }
        }
        return lossyUTF8(out)
    }

    private static func parseMailto(_ target: String) -> MailtoTarget? {
        guard target.count >= 7, target.prefix(7).lowercased() == "mailto:" else { return nil }
        let rest = target.dropFirst(7)
        let split = rest.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let addressPart = split.first.map(String.init) ?? ""
        let query = split.count > 1 ? split[1] : ""
        let first = addressPart.split(separator: ",", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let address = percentDecode(first).trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains("@"), !address.contains(where: \.isWhitespace) else { return nil }
        var mailto = MailtoTarget(address: address)
        for pair in query.split(separator: "&") {
            guard let equals = pair.firstIndex(of: "=") else { continue }
            let value = percentDecode(String(pair[pair.index(after: equals)...]))
            switch pair[..<equals].lowercased() {
            case "subject": mailto.subject = value
            case "body": mailto.body = value
            default: break
            }
        }
        return mailto
    }

    /// The items between `<>` of the value, in order.
    private static func bracketed(_ value: String) -> [String] {
        var out: [String] = []
        var rest = Substring(value)
        while let open = rest.firstIndex(of: "<") {
            let tail = rest[rest.index(after: open)...]
            guard let close = tail.firstIndex(of: ">") else { break }
            out.append(tail[..<close].trimmingCharacters(in: .whitespacesAndNewlines))
            rest = tail[tail.index(after: close)...]
        }
        return out
    }
}
