import Foundation

enum Service: Sendable {
    case gmail, people
}

/// One HTTP call of the Gmail or People API, before it is sent.
struct Call: Sendable {
    var operation: String
    var method: String
    /// Full path from the host root (`/gmail/v1/users/me/messages`).
    var path: String
    var query: [URLQueryItem] = []
    var body: Data?
    var contentType = "application/json"
    var cost: Int
    var retry: RetryClass
    var service: Service = .gmail

    static let gmailPrefix = "/gmail/v1/users/me"

    static func gmail(
        _ operation: String,
        _ method: String,
        _ suffix: String,
        cost: Int,
        retry: RetryClass = .idempotent,
        query: [URLQueryItem] = [],
        body: Data? = nil
    ) -> Call {
        Call(operation: operation, method: method, path: gmailPrefix + suffix, query: query, body: body, cost: cost, retry: retry)
    }

    var pathAndQuery: String {
        query.isEmpty ? path : path + "?" + URLEncoding.query(query)
    }
}

/// Typed client of the Gmail and People APIs for **one** account: quota governor, retry with backoff, 401 renewal.
public final class GmailClient: Sendable {
    public static let defaultGmailHost = URL(string: "https://gmail.googleapis.com")! // swiftlint:disable:this force_unwrapping
    public static let defaultPeopleHost = URL(string: "https://people.googleapis.com")! // swiftlint:disable:this force_unwrapping

    let tokens: any AccessTokenProvider
    let session: URLSession
    /// A request that has not answered in this long fails as a timeout (and is retried like one), so a stalled connection can never
    /// hold a sync cycle or a page load open.
    let requestTimeout: TimeInterval
    let governor: QuotaGovernor
    let retry: RetryPolicy
    let clock: GmailClock
    let gmailHost: URL
    let peopleHost: URL

    public init(
        tokens: any AccessTokenProvider,
        session: URLSession = GmailClient.makeSession(),
        requestTimeout: TimeInterval = 45,
        governor: QuotaGovernor = QuotaGovernor(),
        retry: RetryPolicy = .standard,
        clock: GmailClock = .system,
        gmailHost: URL = GmailClient.defaultGmailHost,
        peopleHost: URL = GmailClient.defaultPeopleHost
    ) {
        self.tokens = tokens
        self.session = session
        self.requestTimeout = requestTimeout
        self.governor = governor
        self.retry = retry
        self.clock = clock
        self.gmailHost = gmailHost
        self.peopleHost = peopleHost
    }

    /// Follows the quota: a cooldown after "rate limit exceeded", a long wait for the budget (for the footer).
    public func setQuotaObserver(_ observer: (@Sendable (QuotaWait) -> Void)?) async {
        await governor.setObserver(observer)
    }

    /// How long the background download must keep away after a rate limit.
    public var backgroundPauseRemaining: TimeInterval {
        get async { await governor.backgroundPauseRemaining }
    }

    public var unitsCharged: Int {
        get async { await governor.unitsCharged }
    }

    // MARK: - Transport

    /// Sends the call, retrying per its class. Every attempt charges its own quota.
    func perform(_ call: Call) async throws -> Data {
        try await withRetry(retry, class: call.retry, clock: clock) { try await self.attempt(call) }
    }

    /// One attempt; a 401 renews the token once and repeats the request inside the same attempt.
    func attempt(_ call: Call) async throws -> Data {
        var renewed = false
        while true {
            try await governor.acquire(call.cost)
            let request = try await makeRequest(call)
            let (data, response) = try await transport(request, operation: call.operation)
            if response.statusCode == 401, !renewed {
                renewed = true
                await tokens.invalidateAccessToken()
                continue
            }
            guard (200..<300).contains(response.statusCode) else {
                let error = GmailError.parse(
                    operation: call.operation,
                    status: response.statusCode,
                    data: data,
                    retryAfter: response.value(forHTTPHeaderField: "Retry-After")
                )
                if error.failure == .rateLimited { await governor.noteRateLimited(operation: call.operation, retryAfter: error.retryAfter) }
                throw error
            }
            return data
        }
    }

    func makeRequest(_ call: Call) async throws -> URLRequest {
        let token: String
        do {
            token = try await tokens.accessToken()
        } catch let error as GmailError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let transient = (error as? any TransientFailure)?.isTransient ?? false
            throw GmailError.auth(message: String(describing: type(of: error)), transient: transient)
        }
        let host = call.service == .gmail ? gmailHost : peopleHost
        guard let url = URL(string: host.absoluteString + call.pathAndQuery) else {
            throw GmailError.invalidArgument("invalid URL for \(call.operation)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = call.method
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = call.body {
            request.httpBody = body
            request.setValue(call.contentType, forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    /// The production session: no disk cache (API answers are never reused, and the cache database writes showed up in profiles) and
    /// a connection timeout shorter than the default minute.
    public static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    /// `session.data` raced against `requestTimeout`: the loser is cancelled.
    private func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let session = self.session
        let limit = requestTimeout
        return try await withThrowingTaskGroup(of: (Data, URLResponse)?.self) { group in
            group.addTask { try await session.data(for: request) }
            group.addTask {
                // Real time on purpose: the client's clock is a test seam for retry and quota waits, not for the network.
                try await Task.sleep(for: .seconds(limit))
                return nil
            }
            defer { group.cancelAll() }
            while let first = try await group.next() {
                if let result = first { return result }
                throw URLError(.timedOut)
            }
            throw URLError(.timedOut)
        }
    }

    func transport(_ request: URLRequest, operation: String) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw GmailError.transport(operation: operation, kind: .other, message: "not an HTTP response")
            }
            return (data, http)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            let kind: TransportKind
            switch error.code {
            case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet:
                kind = .connect
            case .timedOut:
                kind = .timeout
            default:
                kind = .other
            }
            throw GmailError.transport(operation: operation, kind: kind, message: error.localizedDescription)
        }
    }

    // MARK: - Helpers

    func decode<T: Decodable>(_ type: T.Type, from data: Data, operation: String) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw GmailError.decoding(operation: operation, message: String(describing: error))
        }
    }

    func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    func fetch<T: Decodable>(_ type: T.Type, _ call: Call) async throws -> T {
        try decode(type, from: try await perform(call), operation: call.operation)
    }

    static func segment(_ id: String) -> String { URLEncoding.component(id) }
}
