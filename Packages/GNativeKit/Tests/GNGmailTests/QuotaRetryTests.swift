import Foundation
@testable import GNGmail
import Testing

@Suite("Quota governor")
struct QuotaTests {
    @Test func burstPassesImmediatelyThenPaysInTime() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        try await governor.acquire(1_500)
        #expect(fake.sleeps.isEmpty)
        try await governor.acquire(540)
        // 540 units at 5,400/min = 6 seconds.
        #expect(abs((fake.sleeps.first ?? 0) - 6) < 0.001)
        #expect(await governor.unitsCharged == 2_040)
    }

    @Test func aFirstPageOfTwentyFiveMetadataThreadsPassesWithoutWaiting() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        try await governor.acquire(GmailCost.threadsList)
        for _ in 0..<25 { try await governor.acquire(GmailCost.threadsGet(format: .metadata)) }
        #expect(fake.sleeps.isEmpty)
        #expect(await governor.unitsCharged == 1_010)
    }

    @Test func aFullPageOfFiftyMetadataThreadsCostsTwoThousandUnitsAndWaitsOnlyForWhatPassesTheBurst() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        try await governor.acquire(GmailCost.threadsList)
        for _ in 0..<50 { try await QuotaLane.$current.withValue(.bulk) { try await governor.acquire(GmailCost.threadsGet(format: .metadata)) } }
        #expect(await governor.unitsCharged == 2_010)
        // Bulk work keeps 20% of the burst free for the cycle's small calls, so it waits for a bit more than (2,010 - 1,500) units at 90 a second.
        #expect(fake.time <= 10)
        #expect((fake.sleeps.max() ?? 0) < 1)
    }

    @Test func fullFormatCostsThreeTimesTheMetadataFormat() {
        #expect(GmailCost.threadsGet(format: .full) == 120 && GmailCost.threadsGet(format: .metadata) == 40)
        #expect(GmailCost.messagesGet(format: .raw) == 60 && GmailCost.messagesGet(format: .minimal) == 20)
        #expect(GmailCost.draftsGet(format: .full) == 60 && GmailCost.draftsGet(format: .metadata) == 20)
    }

    @Test func aSaturatedBulkLaneNeverQueuesTheSmallCallsOfACycle() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        // 600 thread downloads (6,000 units, far beyond the burst) as bulk work.
        for _ in 0..<600 { try await QuotaLane.$current.withValue(.bulk) { try await governor.acquire(GmailCost.threadsGet) } }
        let before = fake.sleeps.count
        try await governor.acquire(GmailCost.historyList)
        try await governor.acquire(GmailCost.labelsList)
        #expect(fake.sleeps.count == before)
        #expect(fake.time > 0)
    }

    @Test func neverExceedsRatePlusBurstInAWindow() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        var passed = 0
        while fake.time < 60 {
            try await governor.acquire(20)
            if fake.time < 60 { passed += 20 }
        }
        #expect(passed <= QuotaConfig.production.maxUnitsPerWindow)
        #expect(passed > QuotaConfig.production.unitsPerMinute)
        // 90% of Google's per-user minute, with a burst of at most 1,500 (Google averages over the minute).
        #expect(QuotaConfig.production.unitsPerMinute * 10 <= QuotaConfig.userLimitPerMinute * 9)
        #expect(QuotaConfig.production.burstUnits <= 1_500)
    }

    @Test func idleTimeRefillsTheBurst() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: QuotaConfig(unitsPerMinute: 600, burstUnits: 100), clock: fake.clock)
        try await governor.acquire(100)
        fake.advance(60)
        try await governor.acquire(100)
        #expect(fake.sleeps.isEmpty)
    }

    @Test func requestsBiggerThanTheBurstAreStillServed() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: QuotaConfig(unitsPerMinute: 600, burstUnits: 100), clock: fake.clock)
        try await governor.acquire(700)
        // (700 - 100) units at 10/s.
        #expect(abs((fake.sleeps.first ?? 0) - 60) < 0.001)
    }

    @Test func clientChargesTheCostTable() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        let server = StubServer { _ in StubResponse(json: "{\"id\":\"m\"}") }
        let client = GmailClient(tokens: FakeTokens(), session: server.session(), governor: governor, retry: .none, clock: fake.clock)
        _ = try await client.getMessage(id: "m")
        _ = try await client.getThread(id: "t")
        _ = try await client.trashMessage(id: "m")
        #expect(await governor.unitsCharged == GmailCost.messagesGet(format: .full) + GmailCost.threadsGet(format: .full) + GmailCost.messagesTrash)
    }
}

@Suite("Retry")
struct RetryTests {
    private func rateLimited() -> StubResponse { StubResponse(status: 429, json: errorBody(status: 429, reason: "rateLimitExceeded")) }
    private func serverError() -> StubResponse { StubResponse(status: 503, json: errorBody(status: 503, reason: "backendError")) }
    private let ok = StubResponse(json: "{\"emailAddress\":\"a@example.test\"}")

    @Test func backoffDoublesUntilSuccess() async throws {
        let test = makeClient(server: .sequence([rateLimited(), serverError(), rateLimited(), ok]))
        let profile = try await test.client.getProfile()
        #expect(profile.emailAddress == "a@example.test")
        #expect(test.clock.sleeps == [1, 2, 4])
        #expect(test.server.requests.count == 4)
    }

    @Test func givesUpAfterMaxRetriesAndChargesEachAttempt() async throws {
        let test = makeClient(retry: RetryPolicy(maxRetries: 3, jitter: false), server: .sequence([serverError()]))
        await #expect(throws: GmailError.self) { try await test.client.getProfile() }
        #expect(test.server.requests.count == 4)
        #expect(test.clock.sleeps == [1, 2, 4])
        #expect(await test.client.unitsCharged == 4 * GmailCost.getProfile)
    }

    @Test func delayIsCappedAndJittered() {
        let policy = RetryPolicy(maxRetries: 10, minDelay: 1, maxDelay: 8, factor: 2, jitter: true, random: { 0.5 })
        let error = GmailError.api(APIError(operation: "x", status: 503, message: "m"))
        #expect(policy.delay(attempt: 0, error: error) == 1.5)
        #expect(policy.delay(attempt: 5, error: error) == 12)
        #expect(RetryPolicy(maxRetries: 1).delay(attempt: 1, error: error) == nil)
    }

    @Test func retryAfterRaisesTheWaitOrStopsTheRetries() async throws {
        let slow = StubResponse(status: 429, headers: ["Retry-After": "7"], json: errorBody(status: 429, reason: "rateLimitExceeded"))
        let test = makeClient(server: .sequence([slow, ok]))
        _ = try await test.client.getProfile()
        #expect(test.clock.sleeps == [7])

        let tooLong = StubResponse(status: 429, headers: ["Retry-After": "600"], json: errorBody(status: 429, reason: "rateLimitExceeded"))
        let giveUp = makeClient(server: .sequence([tooLong, ok]))
        do {
            _ = try await giveUp.client.getProfile()
            Issue.record("expected an error")
        } catch let error as GmailError {
            #expect(error.retryAfter == 600)
        }
        #expect(giveUp.server.requests.count == 1)
    }

    @Test func permanentErrorsAreNotRetried() async throws {
        let forbidden = StubResponse(status: 403, json: errorBody(status: 403, reason: "insufficientPermissions"))
        let test = makeClient(server: .sequence([forbidden]))
        await #expect(throws: GmailError.self) { try await test.client.getProfile() }
        #expect(test.server.requests.count == 1)
        #expect(test.clock.sleeps.isEmpty)
    }

    @Test func rate403IsRetried() async throws {
        let test = makeClient(server: .sequence([StubResponse(status: 403, json: errorBody(status: 403, reason: "userRateLimitExceeded")), ok]))
        _ = try await test.client.getProfile()
        #expect(test.server.requests.count == 2)
    }

    @Test func networkFailuresAreRetried() async throws {
        let calls = CallCounter()
        let test = makeClient { _ in
            if calls.next() < 2 { throw URLError(.networkConnectionLost) }
            return StubResponse(json: "{\"emailAddress\":\"a@example.test\"}")
        }
        _ = try await test.client.getProfile()
        #expect(test.server.requests.count == 3)
    }

    @Test func sendNeverRepeatsAnAPIAnswer() async throws {
        for response in [serverError(), rateLimited()] {
            let test = makeClient(server: .sequence([response, StubResponse(json: "{\"id\":\"m\"}")]))
            await #expect(throws: GmailError.self) { try await test.client.sendMessage(rfc822: Data("x".utf8)) }
            #expect(test.server.requests.count == 1)
        }
    }

    @Test func sendRepeatsWhenNothingLeft() async throws {
        let calls = CallCounter()
        let test = makeClient { _ in
            if calls.next() == 0 { throw URLError(.cannotConnectToHost) }
            return StubResponse(json: "{\"id\":\"m\"}")
        }
        _ = try await test.client.sendMessage(rfc822: Data("x".utf8))
        #expect(test.server.requests.count == 2)
    }

    @Test func createRetriesRateLimitButNotServerErrors() async throws {
        let limited = makeClient(server: .sequence([rateLimited(), StubResponse(json: "{\"id\":\"L\",\"name\":\"n\"}")]))
        _ = try await limited.client.createLabel(GmailLabel(name: "n"))
        #expect(limited.server.requests.count == 2)

        let failing = makeClient(server: .sequence([serverError(), StubResponse(json: "{\"id\":\"L\",\"name\":\"n\"}")]))
        await #expect(throws: GmailError.self) { try await failing.client.createLabel(GmailLabel(name: "n")) }
        #expect(failing.server.requests.count == 1)
    }

    @Test func unauthorizedRenewsTheTokenOnce() async throws {
        let unauthorized = StubResponse(status: 401, json: errorBody(status: 401, reason: "UNAUTHENTICATED"))
        let test = makeClient(server: .sequence([unauthorized, ok]))
        _ = try await test.client.getProfile()
        #expect(await test.tokens.invalidations == 1)
        #expect(test.server.requests.map { $0.headers["Authorization"] } == ["Bearer token-1", "Bearer token-2"])
        #expect(test.clock.sleeps.isEmpty)

        let stuck = makeClient(server: .sequence([unauthorized]))
        await #expect(throws: GmailError.self) { try await stuck.client.getProfile() }
        #expect(await stuck.tokens.invalidations == 1)
        #expect(stuck.server.requests.count == 2)
    }

    @Test func failureClassification() {
        func failure(_ status: Int, _ reason: String?) -> Failure {
            GmailError.api(APIError(operation: "x", status: status, reason: reason, message: "m")).failure
        }
        #expect(failure(429, nil) == .rateLimited)
        #expect(failure(403, "RATE_LIMIT_EXCEEDED") == .rateLimited)
        #expect(failure(403, "rate-limit-exceeded") == .rateLimited)
        #expect(failure(403, "insufficientPermissions") == .permanent)
        #expect(failure(403, "dailyLimitExceeded") == .permanent)
        #expect(failure(429, "dailyLimitExceeded") == .permanent)
        #expect(failure(500, nil) == .ambiguous)
        #expect(failure(408, nil) == .ambiguous)
        #expect(failure(404, "notFound") == .permanent)
        #expect(GmailError.transport(operation: "x", kind: .connect, message: "").failure == .neverSent)
        #expect(GmailError.auth(message: "", transient: true).failure == .neverSent)
        #expect(GmailError.auth(message: "", transient: false).failure == .permanent)
    }
}
