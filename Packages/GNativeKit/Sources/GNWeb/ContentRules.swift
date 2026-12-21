import Foundation

/// WebKit content rule lists (`WKContentRuleList`) that cut remote content at the network. Only the JSON lives
/// here, in pure functions; compiling and installing is in `MessageWebController`.
///
/// - `blockAllRemote`: `http(s)`, `ws(s)` and `ftp`, any resource type. The default.
/// - `blockRemoteExceptImages`: "Load images" mode; only images pass.
/// - `blockTrackers`: known tracker hosts and open-pixel paths; applies together with either list.
public enum ContentRules {
    public static let blockAllID = "dev.christiancuri.gnative.web.remote.block-all.v1"
    public static let blockExceptImagesID = "dev.christiancuri.gnative.web.remote.block-except-images.v1"
    public static let blockTrackersID = "dev.christiancuri.gnative.web.remote.block-trackers.v1"

    /// Resource types "Load images" still blocks (everything but `image`).
    static let nonImageTypes = [
        "document", "style-sheet", "script", "font", "raw", "svg-document", "media", "popup", "ping", "fetch", "websocket", "other",
    ]

    private static func rule(filter: String, types: [String]? = nil) -> [String: Any] {
        var trigger: [String: Any] = ["url-filter": filter]
        if let types { trigger["resource-type"] = types }
        return ["trigger": trigger, "action": ["type": "block"]]
    }

    private static func json(_ rules: [[String: Any]]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "[]" }
        return text
    }

    private static var otherSchemes: [[String: Any]] {
        [rule(filter: "^wss?://"), rule(filter: "^ftp://")]
    }

    public static var blockAllRemote: String {
        json([rule(filter: "^https?://")] + otherSchemes)
    }

    public static var blockRemoteExceptImages: String {
        json([rule(filter: "^https?://", types: nonImageTypes)] + otherSchemes)
    }

    /// Escapes a text for WebKit's regular-expression subset (only the dot needs it).
    static func escapeFilter(_ text: String) -> String { text.replacingOccurrences(of: ".", with: "\\.") }

    public static var blockTrackers: String {
        var rules: [[String: Any]] = TrackerList.hosts.map { host in
            // The trailing `/` anchors the domain; `[^/]*` accepts subdomains.
            rule(filter: "^https?://[^/]*\(escapeFilter(host))/")
        }
        // Mailer platforms: only their open pixels. Content images on the same hosts must load.
        for host in TrackerList.mailerHosts {
            for path in ["o/", ".*/open", ".*pixel", "e/o/", "e2t/o/", "t/o/"] {
                rules.append(rule(filter: "^https?://[^/]*\(escapeFilter(host))/\(path)", types: ["image"]))
            }
        }
        for path in TrackerList.paths {
            let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
            rules.append(rule(filter: "^https?://[^/]+/.*\(escapeFilter(trimmed))", types: ["image"]))
        }
        return json(rules)
    }

    /// The lists to install for a remote-content mode: (identifier, JSON) pairs.
    public static func lists(for remote: RemoteContent, blockTrackers trackers: Bool = true) -> [(id: String, json: String)] {
        var lists: [(id: String, json: String)] = switch remote {
        case .blocked: [(blockAllID, blockAllRemote)]
        case .imagesAllowed: [(blockExceptImagesID, blockRemoteExceptImages)]
        }
        if trackers { lists.append((blockTrackersID, blockTrackers)) }
        return lists
    }
}
