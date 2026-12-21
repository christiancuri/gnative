import Foundation
import GNGmail

public enum StoreError: Error, Sendable, Equatable {
    /// The stored value is not valid JSON, has another version or an empty token.
    case corrupt
    /// A Security.framework failure (`OSStatus`).
    case keychain(Int32)
}

public enum AuthError: Error, Sendable, Equatable, TransientFailure {
    case clientNotConfigured(String)
    case clientInvalid(String)
    case insecureURL(String)
    case stateMismatch
    /// The user refused, or Google returned an `error` on the redirect.
    case accessDenied(String)
    case cancelled
    case timedOut
    case loopback(String)
    /// `invalid_grant`: the refresh token was revoked or expired; the user must sign in again.
    case reauthRequired
    case tokenEndpoint(status: Int, code: String?, description: String?)
    case network(String)
    case invalidResponse(String)
    case missingRefreshToken
    case noCredential(account: String)
    case store(StoreError)
    case idToken(String)

    /// Trying again later may work (network, 5xx).
    public var isTransient: Bool {
        switch self {
        case .network: true
        case let .tokenEndpoint(status, _, _): status >= 500
        default: false
        }
    }
}
