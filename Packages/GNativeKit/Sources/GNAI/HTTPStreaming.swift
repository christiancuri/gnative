import Foundation
import os

/// The URLSession the HTTP providers use by default: no cache, cookies or credentials. Tests inject their own session.
public enum AISession {
    public static func make() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        // The idle watchdog owns the deadlines; the URLSession ones only back it up.
        configuration.timeoutIntervalForRequest = 300
        configuration.timeoutIntervalForResource = 3600
        return URLSession(configuration: configuration)
    }
}

/// The common part of the HTTP providers: session, error mapping and SSE streaming with an idle deadline.
enum AIHTTP {
    /// How long to wait for any byte (headers or body chunk) before giving up.
    static let defaultIdleTimeout: Duration = .seconds(60)

    static func mapError(_ error: any Error) -> AIError {
        if let error = error as? AIError { return error }
        if let urlError = error as? URLError, urlError.code == .timedOut { return .timeout }
        return .network
    }

    static func mapStatus(_ response: HTTPURLResponse) -> AIError? {
        switch response.statusCode {
        case 200..<300: nil
        case 401, 403: .unauthorized
        case 429:
            .rateLimited(retryAfter: response.value(forHTTPHeaderField: "Retry-After")
                .flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }.map { .seconds($0) })
        default: .http(response.statusCode)
        }
    }

    /// Tracks the last sign of life so a watchdog can fail a stalled call.
    final class Activity: Sendable {
        private let last = OSAllocatedUnfairLock(initialState: ContinuousClock.now)
        private let started = ContinuousClock.now

        func touch() { last.withLock { $0 = .now } }

        /// Time left before `idle` (and `total`, when given) runs out; zero or less means expired.
        func remaining(idle: Duration, total: Duration?) -> Duration {
            let now = ContinuousClock.now
            let idleLeft = last.withLock { $0 } + idle - now
            guard let total else { return idleLeft }
            return min(idleLeft, started + total - now)
        }
    }

    /// Runs `work` next to a watchdog that throws `.timeout` when nothing happens for `idle` (or `total` elapsed).
    static func withWatchdog(
        idle: Duration, total: Duration? = nil, _ work: @escaping @Sendable (Activity) async throws(AIError) -> Void
    ) async throws(AIError) {
        let activity = Activity()
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await work(activity) }
                group.addTask {
                    while true {
                        let left = activity.remaining(idle: idle, total: total)
                        if left <= .zero { throw AIError.timeout }
                        try await Task.sleep(for: left)
                    }
                }
                defer { group.cancelAll() }
                try await group.next()
            }
        } catch {
            throw mapError(error)
        }
    }

    /// Sends the request and reads the SSE answer. `parser` turns each event into chunks; `.done` ends the stream. Dropping the
    /// stream cancels the task, which cancels the URLSession call and closes the connection.
    ///
    /// `fallback` is the same request without fast mode: if the first gets a 429 it is sent instead, announced with
    /// `SpeedReport.fellBackToStandard`.
    static func stream<Parser: SSEEventParser>(
        session: URLSession, request: URLRequest, fallback: URLRequest?, idle: Duration, parser: Parser
    ) -> AIStream {
        let (stream, continuation) = AIStream.makeStream()
        let job = Job(session: session, request: request, fallback: fallback, continuation: continuation)
        let task = Task {
            do throws(AIError) {
                try await withWatchdog(idle: idle) { activity throws(AIError) in
                    try await read(job, parser, activity)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// One streamed call: the session, the request, the optional standard-speed retry and where chunks go.
    private struct Job: Sendable {
        var session: URLSession
        var request: URLRequest
        var fallback: URLRequest?
        var continuation: AIStream.Continuation
    }

    private static func read<Parser: SSEEventParser>(_ job: Job, _ parser: Parser, _ activity: Activity) async throws(AIError) {
        var parser = parser
        let continuation = job.continuation
        var (bytes, http) = try await open(job.session, job.request)
        if http.statusCode == 429, let fallback = job.fallback {
            continuation.yield(.speed(.fellBackToStandard))
            activity.touch()
            (bytes, http) = try await open(job.session, fallback)
        }
        if let error = mapStatus(http) { throw error }
        var sse = SSEParser()
        do {
            for try await byte in bytes {
                activity.touch()
                for event in sse.push(CollectionOfOne(byte)) {
                    for chunk in try parser.parse(event) {
                        continuation.yield(chunk)
                        if chunk == .done { return }
                    }
                }
            }
        } catch {
            throw mapError(error)
        }
        throw .badResponse("stream ended before completion")
    }

    private static func open(_ session: URLSession, _ request: URLRequest) async throws(AIError) -> (URLSession.AsyncBytes, HTTPURLResponse) {
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw AIError.badResponse("not an HTTP response") }
            return (bytes, http)
        } catch {
            // The message of URLError includes the URL: only the kind is kept.
            throw mapError(error)
        }
    }

    /// A GET that returns a JSON object, with a deadline (model listing).
    static func getJSON(_ session: URLSession, _ request: URLRequest, timeout: Duration) async throws(AIError) -> JSONObject {
        let received = OSAllocatedUnfairLock<Data?>(initialState: nil)
        try await withWatchdog(idle: timeout, total: timeout) { _ throws(AIError) in
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw AIError.badResponse("not an HTTP response") }
                if let error = mapStatus(http) { throw error }
                received.withLock { $0 = data }
            } catch {
                throw mapError(error)
            }
        }
        guard let data = received.withLock({ $0 }), let object = (try? JSONSerialization.jsonObject(with: data)) as? JSONObject else {
            throw .badResponse("invalid JSON in the model list")
        }
        return object
    }
}
