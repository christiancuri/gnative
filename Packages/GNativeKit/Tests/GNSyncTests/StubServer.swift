import Foundation
import Synchronization

struct RecordedRequest: Sendable {
    var method: String
    var url: URL
    var headers: [String: String]
    var body: Data

    var bodyText: String { String(bytes: body, encoding: .utf8) ?? "" }
    var path: String { url.path }
    var query: String { url.query(percentEncoded: true) ?? "" }
}

struct StubResponse: Sendable {
    var status: Int
    var headers: [String: String]
    var body: Data
    /// The server never answers: the request stays open until the client gives up.
    var hangs = false

    init(status: Int = 200, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    static var hung: StubResponse {
        var response = StubResponse()
        response.hangs = true
        return response
    }

    init(status: Int = 200, headers: [String: String] = [:], json: String) {
        self.init(status: status, headers: headers.merging(["Content-Type": "application/json"]) { first, _ in first }, body: Data(json.utf8))
    }
}

/// A fake HTTP server behind a URLSession: no network, one handler per test (selected by the X-Stub-ID header).
final class StubServer: Sendable {
    typealias Handler = @Sendable (RecordedRequest) throws -> StubResponse

    let id = UUID().uuidString
    private let handler: Handler
    private let recorded = Mutex<[RecordedRequest]>([])

    init(handler: @escaping Handler) {
        self.handler = handler
        StubURLProtocol.registry.withLock { $0[id] = self }
    }

    deinit {
        let key = id
        StubURLProtocol.registry.withLock { _ = $0.removeValue(forKey: key) }
    }

    var requests: [RecordedRequest] { recorded.withLock { $0 } }

    func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        configuration.httpAdditionalHeaders = ["X-Stub-ID": id]
        return URLSession(configuration: configuration)
    }

    fileprivate func respond(to request: RecordedRequest) throws -> StubResponse {
        recorded.withLock { $0.append(request) }
        return try handler(request)
    }

    /// Answers with each response in turn (the last one repeats).
    static func sequence(_ responses: [StubResponse]) -> StubServer {
        let index = Mutex(0)
        return StubServer { _ in
            let position = index.withLock { value in defer { value += 1 }; return min(value, responses.count - 1) }
            return responses[position]
        }
    }
}

class StubURLProtocol: URLProtocol { // not final: URLProtocol is overridden through class methods
    static let registry = Mutex<[String: StubServer]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = self.request
        let id = request.value(forHTTPHeaderField: "X-Stub-ID") ?? ""
        guard let server = Self.registry.withLock({ $0[id] }), let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 8_192)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                body.append(contentsOf: buffer[0..<count])
            }
            stream.close()
        }
        let headers = (request.allHTTPHeaderFields ?? [:])
        let recorded = RecordedRequest(method: request.httpMethod ?? "GET", url: url, headers: headers, body: body)
        do {
            let answer = try server.respond(to: recorded)
            if answer.hangs { return }
            guard let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: answer.body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
