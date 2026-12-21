import Foundation
@testable import GNGmail
import Testing

/// A connection that accepts the request and then says nothing.
class SilentURLProtocol: URLProtocol { // not final: URLProtocol is overridden through class methods
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
}

@Suite struct RequestTimeoutTests {
    private func silentClient(timeout: TimeInterval) -> GmailClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SilentURLProtocol.self]
        return GmailClient(
            tokens: FakeTokens(), session: URLSession(configuration: configuration), requestTimeout: timeout,
            governor: QuotaGovernor(unlimitedWith: .system), retry: .none
        )
    }

    @Test func aRequestThatNeverAnswersFailsAsATimeout() async throws {
        let client = silentClient(timeout: 0.2)
        let started = ContinuousClock.now
        do {
            _ = try await client.getProfile()
            Issue.record("expected a timeout")
        } catch let error as GmailError {
            guard case let .transport(_, kind, _) = error else { throw error }
            #expect(kind == .timeout)
        }
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test func theProductionSessionHasNoDiskCacheAndAShortTimeout() {
        let configuration = GmailClient.makeSession().configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.timeoutIntervalForRequest <= 30)
    }
}
