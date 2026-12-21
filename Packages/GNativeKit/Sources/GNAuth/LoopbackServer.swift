import Foundation
import Network
import Synchronization

/// What Google appended to the redirect URL.
public struct OAuthCallback: Sendable, Equatable {
    public var code: String?
    public var state: String?
    public var error: String?
}

/// One-shot HTTP server on `127.0.0.1:<free port>` that receives the OAuth redirect.
public actor LoopbackServer {
    public nonisolated let port: UInt16
    private let listener: NWListener
    private var outcome: Result<OAuthCallback, AuthError>?
    private var waiter: CheckedContinuation<OAuthCallback, any Error>?
    private var finished = false

    public nonisolated var redirectURI: String { "http://127.0.0.1:\(port)/" }

    private init(listener: NWListener, port: UInt16) {
        self.listener = listener
        self.port = port
    }

    /// Binds to a free loopback port and starts accepting.
    public static func start() async throws -> LoopbackServer {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            throw AuthError.loopback("could not create the listener")
        }
        let port = try await ready(listener)
        let server = LoopbackServer(listener: listener, port: port)
        listener.newConnectionHandler = { connection in
            Task { await server.accept(connection) }
        }
        return server
    }

    private static func ready(_ listener: NWListener) async throws -> UInt16 {
        let box = Mutex<Bool>(false)
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UInt16, any Error>) in
            listener.stateUpdateHandler = { state in
                let resume: Result<UInt16, AuthError>?
                switch state {
                case .ready:
                    resume = listener.port.map { .success($0.rawValue) } ?? .failure(.loopback("no port assigned"))
                case let .failed(error):
                    resume = .failure(.loopback("listener failed: \(error)"))
                case .cancelled:
                    resume = .failure(.cancelled)
                default:
                    resume = nil
                }
                guard let resume, box.withLock({ done in defer { done = true }; return !done }) else { return }
                continuation.resume(with: resume.mapError { $0 as any Error })
            }
            listener.newConnectionHandler = { $0.cancel() }
            listener.start(queue: DispatchQueue(label: "gnative.oauth.loopback"))
        }
    }

    /// Waits for the redirect. Cancelling the task (or `stop()`) closes the socket and ends the wait with `CancellationError`;
    /// `fail(_:)` ends it with that error.
    public func waitForCallback() async throws -> OAuthCallback {
        do {
            return try await wait()
        } catch AuthError.cancelled {
            throw CancellationError()
        }
    }

    private func wait() async throws -> OAuthCallback {
        if let outcome { return try outcome.get() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if let outcome {
                    continuation.resume(with: outcome.mapError { $0 as any Error })
                } else if Task.isCancelled {
                    continuation.resume(throwing: AuthError.cancelled)
                } else {
                    waiter = continuation
                }
            }
        } onCancel: {
            Task { await self.fail(.cancelled) }
        }
    }

    /// Ends the wait with this error (cancel, timeout) and closes the listener.
    public func fail(_ error: AuthError) {
        deliver(.failure(error))
    }

    public func stop() {
        deliver(.failure(.cancelled))
    }

    private func deliver(_ result: Result<OAuthCallback, AuthError>) {
        guard outcome == nil else { return }
        outcome = result
        listener.cancel()
        if let waiter {
            self.waiter = nil
            waiter.resume(with: result.mapError { $0 as any Error })
        }
    }

    // MARK: - Connections

    private func accept(_ connection: NWConnection) {
        connection.start(queue: DispatchQueue(label: "gnative.oauth.connection"))
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
            let request = data.flatMap { String(bytes: $0, encoding: .utf8) } ?? ""
            let parsed = Self.parseRequest(request)
            let (status, page): (String, String) = switch parsed {
            case .callback(let callback) where callback.error != nil: ("400 Bad Request", Self.page("Sign-in cancelled", Self.closeTab))
            case .callback: ("200 OK", Self.page("Signed in", Self.closeTab))
            case .other: ("404 Not Found", Self.page("Not found", ""))
            }
            let response = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\n"
                + "Cache-Control: no-store\r\nConnection: close\r\n\r\n" + page
            connection.send(content: Data(response.utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                connection.cancel()
            })
            if case let .callback(callback) = parsed {
                Task { await self.deliver(.success(callback)) }
            }
        }
    }

    private static let closeTab = "You can close this tab and return to gnative."

    enum ParsedRequest: Equatable {
        case callback(OAuthCallback)
        case other
    }

    /// Only `GET /?...` carrying `code` or `error` counts (a browser also asks for `/favicon.ico`).
    static func parseRequest(_ text: String) -> ParsedRequest {
        guard let line = text.split(separator: "\r\n", maxSplits: 1, omittingEmptySubsequences: false).first else { return .other }
        let pieces = line.split(separator: " ")
        guard pieces.count >= 2, pieces[0] == "GET",
              let components = URLComponents(string: "http://127.0.0.1" + pieces[1]), components.path == "/" else { return .other }
        let items = components.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let callback = OAuthCallback(code: value("code"), state: value("state"), error: value("error"))
        return callback.code == nil && callback.error == nil ? .other : .callback(callback)
    }

    static func page(_ title: String, _ message: String) -> String {
        "<!doctype html><meta charset=\"utf-8\"><title>\(title)</title>"
            + "<body style=\"font-family:-apple-system,sans-serif;text-align:center;margin-top:20vh\"><h2>\(title)</h2><p>\(message)</p>"
    }
}
