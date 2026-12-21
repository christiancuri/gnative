import Foundation

/// How a connection attempt or an open connection ended.
public enum PushTransportError: Error, Sendable, Equatable {
    /// The handshake answered with an HTTP error (401, 429, 503...).
    case rejected(status: Int, retryAfter: TimeInterval?)
    /// The peer (or the local side) closed the socket; `code` is the WebSocket close code when there was one.
    case closed(code: Int?)
    case network(String)
}

/// One open WebSocket, after the handshake.
public protocol PushConnection: Sendable {
    /// The next text frame. Throws `PushTransportError.closed` when the socket closes.
    func receive() async throws -> String
    func send(_ text: String) async throws
    /// Starts a close with `code`; a pending `receive` then throws.
    func close(code: Int) async
}

/// Opens WebSockets. Injectable so tests run against an in-process relay.
public protocol PushTransport: Sendable {
    func connect(url: URL, bearer: String) async throws -> any PushConnection
}

/// The production transport, on `URLSessionWebSocketTask`.
public struct URLSessionPushTransport: PushTransport {
    private let session: URLSession

    public init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
    }

    public func connect(url: URL, bearer: String) async throws -> any PushConnection {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        let task = session.webSocketTask(with: request)
        task.resume()
        let connection = URLSessionPushConnection(task: task)
        // The relay's first frame is `ready`; waiting for it is how a refused handshake (HTTP status) surfaces.
        try await connection.prime()
        return connection
    }
}

final class URLSessionPushConnection: PushConnection {
    // URLSessionWebSocketTask is documented thread-safe; the first frame is read once in `prime`, before the value is shared.
    private let task: URLSessionWebSocketTask
    private let first = FirstFrame()

    init(task: URLSessionWebSocketTask) {
        self.task = task
    }

    private actor FirstFrame {
        var text: String?
        func store(_ value: String) { text = value }
        func take() -> String? {
            defer { text = nil }
            return text
        }
    }

    func prime() async throws {
        await first.store(try await readFrame())
    }

    func receive() async throws -> String {
        if let buffered = await first.take() { return buffered }
        return try await readFrame()
    }

    private func readFrame() async throws -> String {
        while true {
            do {
                switch try await task.receive() {
                case let .string(text): return text
                case .data: continue // the v1 protocol is text only
                @unknown default: continue
                }
            } catch {
                throw translate(error)
            }
        }
    }

    private func translate(_ error: any Error) -> PushTransportError {
        if let response = task.response as? HTTPURLResponse, response.statusCode != 101 {
            let wait = response.value(forHTTPHeaderField: "Retry-After").flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
            return .rejected(status: response.statusCode, retryAfter: wait)
        }
        let code = task.closeCode.rawValue
        if code != URLSessionWebSocketTask.CloseCode.invalid.rawValue { return .closed(code: code) }
        return .network((error as NSError).localizedDescription)
    }

    func send(_ text: String) async throws {
        do {
            try await task.send(.string(text))
        } catch {
            throw translate(error)
        }
    }

    func close(code: Int) async {
        task.cancel(with: URLSessionWebSocketTask.CloseCode(rawValue: code) ?? .goingAway, reason: nil)
    }
}
