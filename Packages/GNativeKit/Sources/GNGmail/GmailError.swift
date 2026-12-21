import Foundation

/// An error answer from Google (HTTP status plus the decoded error body).
public struct APIError: Error, Sendable, Equatable {
    public var operation: String
    public var status: Int
    /// `errors[0].reason` (for example `rateLimitExceeded`) or, lacking it, Google's `status` string.
    public var reason: String?
    public var message: String
    public var retryAfter: TimeInterval?

    public init(operation: String, status: Int, reason: String? = nil, message: String, retryAfter: TimeInterval? = nil) {
        self.operation = operation
        self.status = status
        self.reason = reason
        self.message = message
        self.retryAfter = retryAfter
    }

    /// Lower case without punctuation, so `rateLimitExceeded`, `RATE_LIMIT_EXCEEDED` and `rate-limit-exceeded` match.
    static func normalized(_ reason: String) -> String {
        reason.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    var failure: Failure {
        let key = reason.map(Self.normalized)
        let isRateReason = key == "ratelimitexceeded" || key == "userratelimitexceeded"
        switch status {
        case 429:
            return key == "dailylimitexceeded" || key == "quotaexceeded" ? .permanent : .rateLimited
        case 403:
            return isRateReason ? .rateLimited : .permanent
        case 408, 500...599:
            return .ambiguous
        default:
            return .permanent
        }
    }
}

/// What a failed call says about whether the server may have acted on it.
public enum Failure: Sendable, Equatable {
    /// The request provably never reached the server's logic (could not connect, token refresh failed offline).
    case neverSent
    /// Rejected for rate before processing (429, 403 rate reasons).
    case rateLimited
    /// 5xx or timeout: the server may or may not have done the work.
    case ambiguous
    /// Retrying gives the same answer.
    case permanent
}

public enum TransportKind: Sendable, Equatable {
    /// Could not connect (offline, DNS, refused): nothing was sent.
    case connect
    case timeout
    case other
}

public enum GmailError: Error, Sendable, Equatable {
    case api(APIError)
    case transport(operation: String, kind: TransportKind, message: String)
    case auth(message: String, transient: Bool)
    /// `history.list` answered 404: `startHistoryId` is too old and the mailbox must be resynced.
    case historyExpired
    case invalidArgument(String)
    case decoding(operation: String, message: String)
    case batch(String)
    /// The quota governor could not make room for the call within `QuotaGovernor.maxWait`: nothing was sent.
    case quotaTimeout

    public var failure: Failure {
        switch self {
        case let .api(error): error.failure
        case let .transport(_, kind, _): kind == .connect ? .neverSent : .ambiguous
        case let .auth(_, transient): transient ? .neverSent : .permanent
        case .historyExpired, .invalidArgument, .decoding, .batch, .quotaTimeout: .permanent
        }
    }

    public var status: Int? {
        if case let .api(error) = self { return error.status }
        return nil
    }

    public var retryAfter: TimeInterval? {
        if case let .api(error) = self { return error.retryAfter }
        return nil
    }
}

/// How much a call tolerates being repeated.
public enum RetryClass: Sendable, Equatable {
    /// Reads and idempotent writes: retry everything that is not permanent.
    case idempotent
    /// Creates: retry only what was refused before processing, or never sent.
    case create
    /// Sends mail: retry only what provably never left.
    case send

    public func allows(_ error: GmailError) -> Bool {
        let failure = error.failure
        switch self {
        case .idempotent: return failure != .permanent
        case .create: return failure == .neverSent || failure == .rateLimited
        case .send: return failure == .neverSent
        }
    }
}

extension GmailError {
    static func parse(operation: String, status: Int, data: Data, retryAfter: String?) -> GmailError {
        struct Body: Decodable {
            struct Detail: Decodable {
                struct Item: Decodable { var reason: String? }
                var message: String?
                var status: String?
                var errors: [Item]?
            }

            var error: Detail?
        }
        let body = try? JSONDecoder().decode(Body.self, from: data)
        let reason = body?.error?.errors?.first?.reason ?? body?.error?.status
        let message = body?.error?.message ?? "HTTP \(status)"
        let wait = retryAfter.flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
        return .api(APIError(operation: operation, status: status, reason: reason, message: message, retryAfter: wait))
    }
}
