import Foundation
@testable import GNAI
import os

/// What a fake route does with a request.
enum AIStubBehavior: Sendable {
    /// Answers at once with a status, headers and a body, then finishes.
    case reply(status: Int, headers: [String: String] = [:], body: String = "")
    /// Answers with a status and the chunks, then stays open until the client cancels (to watch the cancellation).
    case chunksThenHang(status: Int, headers: [String: String], chunks: [String])
    /// Fails the request like a network error.
    case failure(URLError.Code)
    /// Never answers.
    case silent
}

/// A request as the fake server saw it.
struct RecordedRequest: Sendable {
    var url: URL
    var headers: [String: String]
    var body: Data

    func header(_ name: String) -> String? { headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value }

    var json: [String: Any]? { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] }
}

func sseResponse(_ body: String, status: Int = 200) -> AIStubBehavior {
    .reply(status: status, headers: ["Content-Type": "text/event-stream"], body: body)
}

/// A fake network for URLSession, routed by host. Each test uses its own host, so tests do not share routes or records.
class AIStubProtocol: URLProtocol {
    typealias Route = @Sendable (RecordedRequest) -> AIStubBehavior

    private struct State {
        var routes: [String: Route] = [:]
        var requests: [String: [RecordedRequest]] = [:]
        var stopped: [String: Int] = [:]
    }

    private static let state = OSAllocatedUnfairLock(initialState: State())

    /// A session whose requests to `host` go to `route`.
    static func session(host: String, route: @escaping Route) -> URLSession {
        state.withLock { $0.routes[host] = route }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AIStubProtocol.self]
        return URLSession(configuration: configuration)
    }

    static func requests(_ host: String) -> [RecordedRequest] { state.withLock { $0.requests[host] ?? [] } }
    static func stoppedCount(_ host: String) -> Int { state.withLock { $0.stopped[host] ?? 0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    override func startLoading() {
        guard let url = request.url, let host = url.host else { return }
        let recorded = RecordedRequest(url: url, headers: request.allHTTPHeaderFields ?? [:], body: Self.body(of: request))
        let route = Self.state.withLock { state -> Route? in
            state.requests[host, default: []].append(recorded)
            return state.routes[host]
        }
        guard let route else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        switch route(recorded) {
        case let .reply(status, headers, body):
            respond(url, status, headers)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case let .chunksThenHang(status, headers, chunks):
            respond(url, status, headers)
            for chunk in chunks { client?.urlProtocol(self, didLoad: Data(chunk.utf8)) }
        case let .failure(code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .silent:
            break
        }
    }

    private func respond(_ url: URL, _ status: Int, _ headers: [String: String]) {
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    }

    override func stopLoading() {
        guard let host = request.url?.host else { return }
        Self.state.withLock { $0.stopped[host, default: 0] += 1 }
    }
}

/// Polls until `condition` holds (up to `seconds`).
func eventually(seconds: Double = 3, _ condition: @Sendable () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(seconds)
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(25))
    }
    return condition()
}

func simpleRequest(_ task: AITask) -> AIRequest {
    AIRequest(task: task, system: "sys", messages: [.user("hello")], maxTokens: 100)
}
