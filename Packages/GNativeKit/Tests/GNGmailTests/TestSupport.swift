import Foundation
@testable import GNGmail
import Synchronization

/// A clock whose sleep only advances virtual time and records the request.
final class FakeClock: Sendable {
    private let state = Mutex<(time: TimeInterval, sleeps: [TimeInterval])>((0, []))

    var sleeps: [TimeInterval] { state.withLock { $0.sleeps } }
    var time: TimeInterval { state.withLock { $0.time } }

    func advance(_ seconds: TimeInterval) {
        state.withLock { $0.time += seconds }
    }

    var clock: GmailClock {
        GmailClock(
            now: { self.state.withLock { $0.time } },
            sleep: { seconds in
                self.state.withLock {
                    $0.sleeps.append(seconds)
                    $0.time += seconds
                }
            }
        )
    }
}

actor FakeTokens: AccessTokenProvider {
    private(set) var invalidations = 0
    private(set) var issued = 0

    func accessToken() async throws -> String {
        issued += 1
        return "token-\(issued)"
    }

    func invalidateAccessToken() async {
        invalidations += 1
    }
}

struct TestClient {
    var client: GmailClient
    var server: StubServer
    var clock: FakeClock
    var tokens: FakeTokens
}

func makeClient(
    retry: RetryPolicy = RetryPolicy(jitter: false),
    config: QuotaConfig? = nil,
    handler: @escaping StubServer.Handler
) -> TestClient {
    makeClient(retry: retry, config: config, server: StubServer(handler: handler))
}

func makeClient(retry: RetryPolicy = RetryPolicy(jitter: false), config: QuotaConfig? = nil, server: StubServer) -> TestClient {
    let clock = FakeClock()
    let tokens = FakeTokens()
    let governor = config.map { QuotaGovernor(config: $0, clock: clock.clock) } ?? QuotaGovernor(unlimitedWith: clock.clock)
    let client = GmailClient(tokens: tokens, session: server.session(), governor: governor, retry: retry, clock: clock.clock)
    return TestClient(client: client, server: server, clock: clock, tokens: tokens)
}

func errorBody(status: Int, reason: String, message: String = "failed") -> String {
    "{\"error\":{\"code\":\(status),\"message\":\"\(message)\",\"errors\":[{\"reason\":\"\(reason)\"}],\"status\":\"X\"}}"
}
