import Foundation

/// Failures of an AI provider. No case carries e-mail text, a key or a provider response body.
public enum AIError: Error, Equatable, Sendable, CustomStringConvertible {
    /// 401/403: missing, invalid or unauthorized key.
    case unauthorized
    /// 429: quota or rate limit; `retryAfter` comes from the `Retry-After` header when present.
    case rateLimited(retryAfter: Duration?)
    /// Another HTTP error status (500, 529...).
    case http(Int)
    /// Network failure (DNS, connection refused, cut in the middle of the answer).
    case network
    /// Nothing arrived in time.
    case timeout
    /// The answer does not follow the expected protocol.
    case badResponse(String)
    /// Missing configuration (for example the model of a compatible provider).
    case notConfigured(String)
    /// The CLI was not found. With `path`, it is the path that was tried (chosen by hand, or that went away).
    case cliNotFound(cli: String, path: String?)
    /// The CLI exists but the system would not run it (permission, invalid format...).
    case cliSpawnFailed(cli: String, path: String, reason: String)
    /// The CLI is installed but not signed in.
    case notSignedIn(String)
    /// The CLI ended with an error; nil when it was ended by a signal.
    case cliFailed(cli: String, code: Int32?)
    /// I/O error while launching or talking to the child process.
    case io(String)
    /// Keychain error (`OSStatus`).
    case keychain(Int32)
    /// The model output could not be interpreted (for example the JSON of the suggested replies).
    case badOutput

    /// The `AIError` of any error a stream failed with (providers only fail with `AIError`; anything else is a network failure).
    public static func from(_ error: any Error) -> AIError { error as? AIError ?? .network }

    public var description: String {
        switch self {
        case .unauthorized: "the provider rejected the credentials"
        case .rateLimited: "rate limited by the provider"
        case let .http(code): "the provider answered with HTTP \(code)"
        case .network: "network error"
        case .timeout: "timed out waiting for the provider"
        case let .badResponse(reason): "unexpected response from the provider: \(reason)"
        case let .notConfigured(what): "provider not configured: \(what)"
        case let .cliNotFound(cli, path):
            path.map { "the \(cli) CLI was not found at \($0)" }
                ?? "the \(cli) CLI was not found (searched PATH, the login shell PATH and the usual folders)"
        case let .cliSpawnFailed(cli, path, reason): "the \(cli) CLI at \(path) could not be started: \(reason)"
        case let .notSignedIn(cli): "the \(cli) CLI is not signed in"
        case let .cliFailed(cli, code): "the \(cli) CLI failed (exit code \(code.map(String.init) ?? "none"))"
        case let .io(reason): "I/O error: \(reason)"
        case let .keychain(status): "keychain error (OSStatus \(status))"
        case .badOutput: "could not parse the model output"
        }
    }
}
