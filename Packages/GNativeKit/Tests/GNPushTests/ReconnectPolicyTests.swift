@testable import GNPush
import Testing

@Suite struct ReconnectPolicyTests {
    private func policy() -> ReconnectPolicy { ReconnectPolicy(jitter: { 1 }) }

    private func delay(_ decision: ReconnectDecision) -> Double? {
        if case let .reconnect(delay, _) = decision { return delay }
        return nil
    }

    @Test func backoffDoublesUpToTheCap() {
        var policy = policy()
        let delays = (0..<9).compactMap { _ in delay(policy.onNetworkFailure()) }
        #expect(delays == [1, 2, 4, 8, 16, 32, 60, 60, 60])
    }

    @Test func jitterStaysBetweenHalfAndFull() {
        var policy = ReconnectPolicy()
        for _ in 0..<50 {
            policy.markReady()
            let value = delay(policy.onNetworkFailure()) ?? -1
            #expect(value >= 0.5 && value <= 1)
        }
    }

    @Test func readyResetsTheBackoff() {
        var policy = policy()
        _ = policy.onNetworkFailure()
        _ = policy.onNetworkFailure()
        policy.markReady()
        #expect(delay(policy.onNetworkFailure()) == 1)
    }

    @Test func aStableConnectionResetsTheBackoffOnClose() {
        var policy = policy()
        _ = policy.onNetworkFailure()
        _ = policy.onNetworkFailure()
        #expect(delay(policy.onClose(code: 1006, uptime: 31)) == 1)
        #expect(delay(policy.onClose(code: 1006, uptime: 1)) == 2)
    }

    @Test func replacedConnectionDoesNotReconnect() {
        var policy = policy()
        #expect(policy.onClose(code: 4001, uptime: 5) == .stop(.replaced))
    }

    @Test func reauthReconnectsAtOnceWithAFreshTokenTwiceThenBacksOff() {
        var policy = policy()
        #expect(policy.onClose(code: 4401, uptime: 3_600) == .reconnect(delay: 0, freshToken: true))
        #expect(policy.onClose(code: 4401, uptime: 3_600) == .reconnect(delay: 0, freshToken: true))
        #expect(policy.onClose(code: 4401, uptime: 3_600) == .reconnect(delay: 1, freshToken: true))
        policy.markReady()
        #expect(policy.onClose(code: 4401, uptime: 3_600) == .reconnect(delay: 0, freshToken: true))
    }

    @Test(arguments: [4008, 1011, 1006, 1000, 4999, nil] as [Int?])
    func otherClosesBackOffWithoutRenewingTheToken(code: Int?) {
        var policy = policy()
        #expect(policy.onClose(code: code, uptime: 1) == .reconnect(delay: 1, freshToken: false))
        #expect(policy.onClose(code: code, uptime: 1) == .reconnect(delay: 2, freshToken: false))
    }

    @Test func tooManyConnectionsHonoursRetryAfterAsAMinimum() {
        var policy = policy()
        #expect(policy.onRejected(status: 429, retryAfter: 30) == .reconnect(delay: 30, freshToken: false))
        #expect(policy.onRejected(status: 429, retryAfter: 1) == .reconnect(delay: 2, freshToken: false))
        #expect(policy.onRejected(status: 429, retryAfter: nil) == .reconnect(delay: 4, freshToken: false))
    }

    @Test func retryAfterIsCapped() {
        var policy = policy()
        #expect(policy.onRejected(status: 503, retryAfter: 86_400) == .reconnect(delay: 600, freshToken: false))
    }

    @Test func unauthorizedRetriesOnceAtOnceWithANewToken() {
        var policy = policy()
        #expect(policy.onRejected(status: 401, retryAfter: nil) == .reconnect(delay: 0, freshToken: true))
        #expect(policy.onRejected(status: 401, retryAfter: nil) == .reconnect(delay: 1, freshToken: true))
    }

    @Test(arguments: [400, 403, 426])
    func clientBugsStop(status: Int) {
        var policy = policy()
        #expect(policy.onRejected(status: status, retryAfter: nil) == .stop(.rejected(status: status)))
    }

    @Test func serverErrorsBackOff() {
        var policy = policy()
        #expect(policy.onRejected(status: 500, retryAfter: nil) == .reconnect(delay: 1, freshToken: false))
    }
}
