import Foundation
@testable import GNAvatar
import os
import Testing

/// What a stub route answers. `nil` status means "never answer" (to exercise the timeout).
struct StubReply: Sendable {
    var status: Int?
    var headers: [String: String] = [:]
    var body = Data()
}

/// A fake network for URLSession: routes by host, then path. Each test uses its own host, so tests do not share routes.
class StubURLProtocol: URLProtocol {
    typealias Route = @Sendable (_ path: String) -> StubReply
    static let routes = OSAllocatedUnfairLock<[String: Route]>(initialState: [:])

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host, let route = Self.routes.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let reply = route(url.path)
        guard let status = reply.status else { return }
        var headers = reply.headers
        headers["Content-Length"] = String(reply.body.count)
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("GNAvatar URLSessionFetcher")
struct FetchTests {
    private func fetcher(host: String, routes: @escaping StubURLProtocol.Route, timeout: Duration = .seconds(3)) -> URLSessionFetcher {
        StubURLProtocol.routes.withLock { $0[host] = routes }
        return URLSessionFetcher(session: StubURLProtocol.session(), timeout: timeout, allowInsecure: true)
    }

    private func url(_ host: String, _ path: String) throws -> URL {
        try #require(URL(string: "http://\(host)\(path)"))
    }

    @Test func returnsBodyAndEnforcesSizeAndStatus() async throws {
        let host = "size.localhost"
        let fetcher = fetcher(host: host) { path in
            switch path {
            case "/ok": StubReply(status: 200, body: Data(repeating: 1, count: 100))
            case "/big": StubReply(status: 200, body: Data(repeating: 1, count: 2000))
            default: StubReply(status: 404)
            }
        }
        let got = try await fetcher.get(url(host, "/ok"), maxBytes: 100, scope: .anyHTTPS)
        #expect(got.body.count == 100)
        await #expect(throws: FetchError.tooLarge) { try await fetcher.get(url(host, "/big"), maxBytes: 1000, scope: .anyHTTPS) }
        await #expect(throws: FetchError.status) { try await fetcher.get(url(host, "/missing"), maxBytes: 1000, scope: .anyHTTPS) }
    }

    @Test func redirectsStayInScopeAndAreBounded() async throws {
        let host = "redirect.localhost"
        let fetcher = fetcher(host: host) { path in
            switch path {
            case "/a": StubReply(status: 302, headers: ["Location": "/b"])
            case "/b": StubReply(status: 200, body: Data(repeating: 7, count: 4))
            case "/out": StubReply(status: 302, headers: ["Location": "http://127.0.0.1/"])
            case "/loop": StubReply(status: 302, headers: ["Location": "/loop"])
            default: StubReply(status: 404)
            }
        }
        let scope = FetchScope.sameOrg("localhost")
        let got = try await fetcher.get(url(host, "/a"), maxBytes: 100, scope: scope)
        #expect(got.finalURL.path == "/b")
        // Out of the domain (127.0.0.1 is not `localhost`): refused.
        await #expect(throws: FetchError.hostNotAllowed) { try await fetcher.get(url(host, "/out"), maxBytes: 100, scope: scope) }
        await #expect(throws: FetchError.redirect) { try await fetcher.get(url(host, "/loop"), maxBytes: 100, scope: scope) }
    }

    @Test func timesOut() async throws {
        let host = "slow.localhost"
        let fetcher = fetcher(host: host, routes: { _ in StubReply(status: nil) }, timeout: .milliseconds(100))
        await #expect(throws: FetchError.timeout) { try await fetcher.get(url(host, "/"), maxBytes: 100, scope: .anyHTTPS) }
    }

    @Test func productionFetcherRefusesHTTPIPLiteralsAndForeignHosts() async throws {
        // None of this opens a connection.
        let fetcher = URLSessionFetcher()
        func target(_ text: String) throws -> URL { try #require(URL(string: text)) }
        await #expect(throws: FetchError.insecure) { try await fetcher.get(target("http://example.com/x.png"), maxBytes: 10, scope: .anyHTTPS) }
        await #expect(throws: FetchError.hostNotAllowed) {
            try await fetcher.get(target("https://127.0.0.1/x.png"), maxBytes: 10, scope: .anyHTTPS)
        }
        await #expect(throws: FetchError.hostNotAllowed) { try await fetcher.get(target("https://[::1]/x.png"), maxBytes: 10, scope: .anyHTTPS) }
        let scope = FetchScope.sameOrg("example.com")
        await #expect(throws: FetchError.hostNotAllowed) { try await fetcher.get(target("https://evil.org/x.png"), maxBytes: 10, scope: scope) }
        await #expect(throws: FetchError.hostNotAllowed) {
            try await fetcher.get(target("https://example.com.evil.org/x.png"), maxBytes: 10, scope: scope)
        }
    }
}
