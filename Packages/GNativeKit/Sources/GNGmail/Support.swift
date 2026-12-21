import Foundation

/// Supplies OAuth access tokens to the Gmail client. GNAuth's per-account authenticator conforms to it.
public protocol AccessTokenProvider: Sendable {
    /// A valid access token, refreshing it when needed.
    func accessToken() async throws -> String
    /// Drops the cached access token (the server answered 401), so the next call renews it.
    func invalidateAccessToken() async
}

/// Errors thrown by an `AccessTokenProvider` can say whether trying again later may help.
public protocol TransientFailure: Error {
    var isTransient: Bool { get }
}

/// Time source of the quota governor and of the retry backoff; tests replace it so nothing really sleeps.
public struct GmailClock: Sendable {
    public var now: @Sendable () -> TimeInterval
    public var sleep: @Sendable (TimeInterval) async throws -> Void

    public init(now: @escaping @Sendable () -> TimeInterval, sleep: @escaping @Sendable (TimeInterval) async throws -> Void)
    {
        self.now = now
        self.sleep = sleep
    }

    public static let system = GmailClock(
        now: { ProcessInfo.processInfo.systemUptime },
        sleep: { seconds in
            guard seconds > 0 else { return }
            try await Task.sleep(for: .seconds(seconds))
        }
    )
}

enum Base64URL {
    static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ text: String) -> Data? {
        var base64 = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 {
            base64.append("=")
        }
        return Data(base64Encoded: base64)
    }
}

enum URLEncoding {
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    /// Percent-encodes everything but the RFC 3986 unreserved characters (so `+`, `/` and `&` are escaped).
    static func component(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }

    static func query(_ items: [URLQueryItem]) -> String {
        items.map { item in
            let name = component(item.name)
            guard let value = item.value else { return name }
            return name + "=" + component(value)
        }.joined(separator: "&")
    }
}
