import Foundation
import GNCore
import GNGmail

/// How a failure is told to the UI and what the engine does next.
enum SyncFailure {
    case offline
    case loginExpired
    case rateLimited(retryAfter: TimeInterval?)
    case transient(String)
    case permanent(String)

    init(_ error: any Error) {
        guard let gmail = error as? GmailError else {
            if let sync = error as? SyncError, sync == .timedOut {
                self = .transient("Timed out. Try again.")
                return
            }
            self = .permanent(String(describing: type(of: error)))
            return
        }
        switch gmail {
        case let .auth(_, transient):
            self = transient ? .offline : .loginExpired
        case let .transport(_, kind, message):
            self = kind == .connect ? .offline : .transient(message)
        case .quotaTimeout:
            self = .transient("Busy. Try again.")
        case .historyExpired, .invalidArgument, .decoding, .batch:
            self = .permanent(Self.text(gmail))
        case let .api(api):
            if api.status == 401 {
                self = .loginExpired
            } else {
                switch gmail.failure {
                case .rateLimited: self = .rateLimited(retryAfter: api.retryAfter)
                case .ambiguous, .neverSent: self = .transient(Self.text(gmail))
                case .permanent: self = .permanent(Self.text(gmail))
                }
            }
        }
    }

    /// The error text without anything from the mailbox: operation, status and Google's reason.
    static func text(_ error: GmailError) -> String {
        switch error {
        case let .api(api): "\(api.operation): HTTP \(api.status)\(api.reason.map { " (\($0))" } ?? "")"
        case let .transport(operation, _, _): "\(operation): network error"
        case let .auth(message, _): message
        case .historyExpired: "history expired"
        case .quotaTimeout: "quota wait timed out"
        case let .invalidArgument(message): message
        case let .decoding(operation, _): "\(operation): unexpected answer"
        case let .batch(message): message
        }
    }

    var isTransient: Bool {
        switch self {
        case .offline, .rateLimited, .transient: true
        case .loginExpired, .permanent: false
        }
    }

    var message: String {
        switch self {
        case .offline: "offline"
        case .loginExpired: "login expired"
        case .rateLimited: "rate limited"
        case let .transient(text), let .permanent(text): text
        }
    }
}

/// An error as the log may carry it: operation, status and reason for Gmail's errors, the type name otherwise. Never a message that could
/// quote the mailbox.
func logText(_ error: any Error) -> String {
    if let gmail = error as? GmailError { return SyncFailure.text(gmail) }
    if let sync = error as? SyncError { return "sync: \(sync)" }
    return GNLog.errorKind(error)
}
