import Foundation
@testable import GNGmail
import Synchronization
import Testing

/// Gmail's "rate limit exceeded" puts the whole account on a cooldown, keeps the prefetch away for minutes, and lets the interactive call go first.
@Suite("Quota governor, rate-limit cooldown")
struct RateLimitCooldownTests {
    private func interactive(_ governor: QuotaGovernor) async throws {
        try await QuotaLane.$current.withValue(.interactive) { try await governor.acquire(20) }
    }

    @Test func aRateLimitStartsACooldownThatHonoursRetryAfterAndGrowsWhenRepeated() async {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        await governor.noteRateLimited(operation: "users.threads.get", retryAfter: nil)
        #expect(await governor.cooldownRemaining == QuotaGovernor.baseCooldown)
        await governor.noteRateLimited(operation: "users.threads.get", retryAfter: 80)
        #expect(await governor.cooldownRemaining == 80)
        // A third hit in a row doubles the base again (15, 30, 60).
        let other = QuotaGovernor(config: .production, clock: fake.clock)
        for _ in 0..<3 { await other.noteRateLimited(operation: "x", retryAfter: nil) }
        #expect(await other.cooldownRemaining == 60)
    }

    @Test func everyCallWaitsOutTheCooldownAndTheInteractiveOneGoesFirst() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        await governor.noteRateLimited(operation: "users.threads.get", retryAfter: nil)
        try await interactive(governor)
        #expect(fake.time >= QuotaGovernor.baseCooldown && fake.time < QuotaGovernor.baseCooldown + 1.5)
        let afterInteractive = fake.time
        // The bulk lane stays a moment behind the cooldown's end, so the interactive call always passes first.
        let bulkFake = FakeClock()
        let bulkGovernor = QuotaGovernor(config: .production, clock: bulkFake.clock)
        await bulkGovernor.noteRateLimited(operation: "x", retryAfter: nil)
        try await QuotaLane.$current.withValue(.bulk) { try await bulkGovernor.acquire(20) }
        #expect(bulkFake.time >= QuotaGovernor.baseCooldown + 2)
        #expect(bulkFake.time > afterInteractive)
    }

    @Test func theBackgroundLaneIsTurnedAwayForMinutes() async {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        await governor.noteRateLimited(operation: "users.threads.get", retryAfter: nil)
        #expect(await governor.backgroundPauseRemaining == QuotaGovernor.backgroundPause)
        await #expect(throws: GmailError.quotaTimeout) {
            try await QuotaLane.$current.withValue(.background) { try await governor.acquire(120) }
        }
        // Past the cooldown but inside the pause it is still turned away; after the pause it goes through.
        fake.advance(QuotaGovernor.baseCooldown + 5)
        await #expect(throws: GmailError.quotaTimeout) {
            try await QuotaLane.$current.withValue(.background) { try await governor.acquire(120) }
        }
        fake.advance(QuotaGovernor.backgroundPause)
        try? await QuotaLane.$current.withValue(.background) { try await governor.acquire(120) }
        #expect(await governor.backgroundPauseRemaining == 0)
    }

    @Test func theObserverHearsTheCooldownAndALongWait() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        let seen = Mutex<[QuotaWait]>([])
        await governor.setObserver { state in seen.withLock { $0.append(state) } }
        await governor.noteRateLimited(operation: "users.messages.list", retryAfter: nil)
        #expect(seen.withLock { $0 } == [.cooldown(remaining: QuotaGovernor.baseCooldown)])

        // A call that has to sleep more than a few seconds for its turn shows as slow, and clears when it goes.
        let busy = QuotaGovernor(config: .production, clock: fake.clock)
        let slow = Mutex<[QuotaWait]>([])
        await busy.setObserver { state in slow.withLock { $0.append(state) } }
        try await busy.acquire(2_300)
        #expect(slow.withLock { $0 }.contains(.slow))
        #expect(slow.withLock { $0 }.last == QuotaWait.none)
    }

    @Test func aRateLimitedAnswerReachesTheGovernorFromTheClient() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        let server = StubServer { _ in
            StubResponse(status: 429, headers: ["Retry-After": "40"], json: errorBody(status: 429, reason: "rateLimitExceeded"))
        }
        let client = GmailClient(tokens: FakeTokens(), session: server.session(), governor: governor, retry: .none, clock: fake.clock)
        await #expect(throws: GmailError.self) { _ = try await client.getProfile() }
        #expect(await governor.cooldownRemaining == 40)
        #expect(await client.backgroundPauseRemaining == QuotaGovernor.backgroundPause)
    }
}
