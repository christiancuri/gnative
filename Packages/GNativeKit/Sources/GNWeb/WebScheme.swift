import Foundation

/// The app scheme `x-gn://app/…` that serves message documents and their inline (`cid:`) resources.
///
/// ```text
/// x-gn://app/t/<n>                  conversation document of generation n
/// x-gn://app/t/<n>/m/<i>?r=<rev>    document of message i (what the web view loads)
/// x-gn://app/t/<n>/c/<i>/<cid>      inline `cid:` resource of message i
/// x-gn://app/r/<name>               app resources (none are served yet)
/// ```
///
/// Everything lives in one origin (`x-gn://app`). Pure functions: the `WKURLSchemeHandler` is in
/// `MessageSchemeHandler`.
public enum GNScheme {
    public static let name = "x-gn"
    public static let host = "app"

    public enum Route: Equatable, Sendable {
        case thread(generation: Int)
        case message(generation: Int, index: Int)
        case cid(generation: Int, index: Int, contentID: String)
        case asset(String)
    }

    /// Characters that stay as they are in a path segment.
    private static let segmentAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    public static func messageURL(generation: Int, index: Int, revision: Int = 0) -> String {
        "\(name)://\(host)/t/\(generation)/m/\(index)?r=\(revision)"
    }

    public static func cidURL(generation: Int, index: Int, contentID: String) -> String {
        let encoded = contentID.addingPercentEncoding(withAllowedCharacters: segmentAllowed) ?? contentID
        return "\(name)://\(host)/t/\(generation)/c/\(index)/\(encoded)"
    }

    /// Reads a URL of the scheme. `nil` for anything else (other host, unknown path, malformed number).
    /// The query (`?r=…`) and the fragment only break caches and are ignored.
    public static func parse(_ url: String) -> Route? {
        let prefix = "\(name)://\(host)"
        let trimmed = url.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= prefix.count,
              trimmed.prefix(prefix.count).lowercased() == prefix else { return nil }
        let tail = trimmed.dropFirst(prefix.count)
        guard tail.isEmpty || tail.first == "/" || tail.first == "?" || tail.first == "#" else { return nil }
        let path = tail.split(maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: { $0 == "?" || $0 == "#" }).first ?? ""
        guard path.hasPrefix("/") else { return nil }
        let segments = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        switch segments.count {
        case 2 where segments[0] == "t":
            return number(segments[1]).map { .thread(generation: $0) }
        case 2 where segments[0] == "r":
            return segments[1].isEmpty ? nil : .asset(segments[1])
        case 4 where segments[0] == "t" && segments[2] == "m":
            guard let generation = number(segments[1]), let index = number(segments[3]) else { return nil }
            return .message(generation: generation, index: index)
        case 5 where segments[0] == "t" && segments[2] == "c":
            guard let generation = number(segments[1]), let index = number(segments[3]),
                  let contentID = segments[4].removingPercentEncoding, !contentID.isEmpty else { return nil }
            return .cid(generation: generation, index: index, contentID: contentID)
        default:
            return nil
        }
    }

    private static func number(_ text: String) -> Int? {
        guard !text.isEmpty, text.count <= 9, text.allSatisfy(\.isASCII), text.allSatisfy(\.isNumber) else { return nil }
        return Int(text)
    }
}
