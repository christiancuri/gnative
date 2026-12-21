import Foundation

/// The Desktop OAuth client. Read at run time from `~/.config/gnative/oauth-client.json` or the environment; never from git.
public struct OAuthClient: Sendable, Equatable, CustomDebugStringConvertible {
    public static let defaultAuthURL = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")! // swiftlint:disable:this force_unwrapping
    public static let defaultTokenURL = URL(string: "https://oauth2.googleapis.com/token")! // swiftlint:disable:this force_unwrapping
    public static let defaultRevokeURL = URL(string: "https://oauth2.googleapis.com/revoke")! // swiftlint:disable:this force_unwrapping
    public static let idVariable = "GNATIVE_OAUTH_CLIENT_ID"
    public static let secretVariable = "GNATIVE_OAUTH_CLIENT_SECRET"

    public var clientID: String
    /// Treated as a secret even though Google calls it that only for compatibility with installed apps.
    public var clientSecret: String?
    public var authURL: URL
    public var tokenURL: URL
    public var revokeURL: URL

    public init(
        clientID: String,
        clientSecret: String? = nil,
        authURL: URL = OAuthClient.defaultAuthURL,
        tokenURL: URL = OAuthClient.defaultTokenURL,
        revokeURL: URL = OAuthClient.defaultRevokeURL
    ) {
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.authURL = authURL
        self.tokenURL = tokenURL
        self.revokeURL = revokeURL
    }

    public var debugDescription: String {
        "OAuthClient(clientID: \(clientID), clientSecret: \(clientSecret == nil ? "nil" : "<redacted>"))"
    }

    public static var defaultFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/gnative/oauth-client.json")
    }

    /// Environment variables win; otherwise the JSON file (Google's "Desktop app" download).
    /// `embedded` is the Release-build fallback filled by the build step that reads the local file.
    public static func load(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileURL: URL = OAuthClient.defaultFileURL,
        embedded: OAuthClient? = nil
    ) throws -> OAuthClient {
        if let id = environment[idVariable], !id.trimmingCharacters(in: .whitespaces).isEmpty {
            let secret = environment[secretVariable].flatMap { $0.isEmpty ? nil : $0 }
            return OAuthClient(clientID: id, clientSecret: secret)
        }
        if let data = try? Data(contentsOf: fileURL) {
            return try parse(data)
        }
        if let embedded { return embedded }
        throw AuthError.clientNotConfigured(
            "set \(idVariable) or create \(fileURL.path) (chmod 600) with the Desktop OAuth client JSON"
        )
    }

    /// Whether the client file is readable only by its owner (0600).
    public static func hasStrictPermissions(_ fileURL: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let mode = attributes[.posixPermissions] as? Int else { return false }
        return mode & 0o077 == 0
    }

    public static func parse(_ data: Data) throws -> OAuthClient {
        struct Section: Decodable {
            var client_id: String
            var client_secret: String?
            var auth_uri: String?
            var token_uri: String?
        }
        struct File: Decodable {
            var installed: Section?
            var web: Section?
        }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else {
            throw AuthError.clientInvalid("unreadable JSON")
        }
        guard let section = file.installed else {
            throw AuthError.clientInvalid(
                file.web == nil ? "missing the 'installed' key (Desktop app client)" : "it is a Web application client; create a Desktop app client"
            )
        }
        guard !section.client_id.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AuthError.clientInvalid("empty client_id")
        }
        let tokenURL = try endpoint(section.token_uri, default: defaultTokenURL, name: "token_uri")
        return OAuthClient(
            clientID: section.client_id,
            clientSecret: section.client_secret.flatMap { $0.isEmpty ? nil : $0 },
            authURL: try endpoint(section.auth_uri, default: defaultAuthURL, name: "auth_uri"),
            tokenURL: tokenURL,
            revokeURL: revokeURL(next: tokenURL)
        )
    }

    /// Accepts https, and http only on loopback (fake servers of the tests).
    private static func endpoint(_ text: String?, default fallback: URL, name: String) throws -> URL {
        guard let text else { return fallback }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else { throw AuthError.insecureURL(name) }
        let loopback = ["127.0.0.1", "localhost", "[::1]", "::1"].contains(url.host() ?? "")
        guard scheme == "https" || (scheme == "http" && loopback) else { throw AuthError.insecureURL(name) }
        return url
    }

    /// The revoke endpoint sits next to the token one (`.../token` becomes `.../revoke`).
    static func revokeURL(next tokenURL: URL) -> URL {
        guard tokenURL.path.hasSuffix("token") else { return defaultRevokeURL }
        var parts = URLComponents(url: tokenURL, resolvingAgainstBaseURL: false)
        parts?.path = String(tokenURL.path.dropLast("token".count)) + "revoke"
        return parts?.url ?? defaultRevokeURL
    }
}

/// OAuth scopes (contracts in docs/plans/swift-migration.md section 3).
public enum GoogleScope {
    public static let openID = "openid"
    public static let email = "email"
    public static let gmailModify = "https://www.googleapis.com/auth/gmail.modify"
    public static let gmailSettingsBasic = "https://www.googleapis.com/auth/gmail.settings.basic"
    public static let contactsReadonly = "https://www.googleapis.com/auth/contacts.readonly"
    /// Needed by `otherContacts.list`.
    public static let contactsOtherReadonly = "https://www.googleapis.com/auth/contacts.other.readonly"

    public static let standard = [openID, email, gmailModify, gmailSettingsBasic, contactsReadonly, contactsOtherReadonly]
}
