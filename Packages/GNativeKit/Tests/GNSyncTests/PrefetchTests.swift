import Foundation
import GNCore
@testable import GNStore
@testable import GNSync
import Testing

/// SW-74: new mail is read in full at once; the rest of the mailbox is read in the background, unread first.
@Suite struct PrefetchTests {
    private static func quick(_ config: inout SyncConfig) {
        config.prefetch.quietPeriod = 0
        config.prefetch.pollInterval = 0.01
        config.prefetch.batchSize = 3
        config.prefetch.concurrency = 1
        config.prefetch.backoff = 0.01
        config.prefetch.maxBackoff = 0.05
    }

    private func fullRequests(_ env: Env) -> [String] {
        env.gmail.server.requests.filter { $0.path.contains("/threads/") && $0.query.contains("format=full") }
            .map { String($0.path.split(separator: "/").last ?? "") }
    }

    private func hasBody(_ env: Env, _ thread: String) async throws -> Bool {
        try await env.store.body(accountID: env.id, messageID: "m-\(thread)", format: .full) != nil
    }

    @Test func prefetchReadsUnreadInboxFirstThenTheRestThenOtherMailboxesAndSkipsTheBin() async throws {
        let env = try await Env(configure: Self.quick)
        env.gmail.addMessage(thread: "r-old", id: "m-r-old", labels: ["INBOX"], ageSeconds: 2_000)
        env.gmail.addMessage(thread: "u-old", id: "m-u-old", labels: ["INBOX", "UNREAD"], ageSeconds: 1_000)
        env.gmail.addMessage(thread: "r-new", id: "m-r-new", labels: ["INBOX"], ageSeconds: 10)
        env.gmail.addMessage(thread: "u-new", id: "m-u-new", labels: ["INBOX", "UNREAD"], ageSeconds: 500)
        env.gmail.addMessage(thread: "other", id: "m-other", labels: ["STARRED"], ageSeconds: 0)
        env.gmail.addMessage(thread: "bin", id: "m-bin", labels: ["TRASH"], ageSeconds: 0)
        await env.sync.syncNow()
        try await env.sync.download(threadIDs: ["other", "bin"])
        #expect(fullRequests(env).isEmpty)

        await env.sync.prefetchToCompletion()
        #expect(fullRequests(env) == ["u-new", "u-old", "r-new", "r-old", "other"])
        for thread in ["u-new", "u-old", "r-new", "r-old", "other"] { #expect(try await hasBody(env, thread)) }
        #expect(try await !hasBody(env, "bin"))
        #expect(await env.log.changedThreads.isSuperset(of: ["u-new", "r-old", "other"]))
    }

    @Test func aSecondRunFindsNothingToDownload() async throws {
        let env = try await Env(configure: Self.quick)
        env.seed(5)
        await env.sync.syncNow()
        await env.sync.prefetchToCompletion()
        let first = fullRequests(env).count
        #expect(first == 5)
        await env.sync.prefetchToCompletion()
        #expect(fullRequests(env).count == first)
        #expect(try await env.store.threadsMissingBodies(accountID: env.id, limit: 10).isEmpty)
    }

    @Test func aRelaunchResumesWithWhatIsStillMissing() async throws {
        let env = try await Env { config in
            Self.quick(&config)
            config.prefetch.cacheLimitBytes = 1
        }
        env.seed(7)
        await env.sync.syncNow()
        await env.sync.prefetchToCompletion()
        // The cache limit stopped it after the first batch of three.
        #expect(fullRequests(env).count == 3)

        let relaunched = try await Env(store: env.store, configure: Self.quick)
        relaunched.gmail.with { $0.messages = env.gmail.with { $0.messages } }
        await relaunched.sync.prefetchToCompletion()
        #expect(fullRequests(relaunched) == ["t3", "t4", "t5", "t6"])
    }

    @Test func itStaysQuietWhileTheUserScrollsAndGoesOnAfterwards() async throws {
        let env = try await Env { config in
            Self.quick(&config)
            config.prefetch.quietPeriod = 5
        }
        env.seed(3)
        await env.sync.syncNow()
        await env.sync.noteUserActivity()
        env.sync.startPrefetchForTesting()
        try await Task.sleep(for: .milliseconds(250))
        #expect(fullRequests(env).isEmpty)
        env.clock.advance(6)
        await env.sync.prefetchToCompletion()
        #expect(fullRequests(env).count == 3)
    }

    @Test func theSettingTheBatteryAndTheCacheLimitEachStopIt() async throws {
        let off = try await Env { config in
            Self.quick(&config)
            config.prefetch.isEnabled = { false }
        }
        off.seed(3)
        await off.sync.syncNow()
        await off.sync.prefetchToCompletion()
        #expect(fullRequests(off).isEmpty)

        let lowPower = try await Env { config in
            Self.quick(&config)
            config.prefetch.environmentAllows = { false }
        }
        lowPower.seed(3)
        await lowPower.sync.syncNow()
        await lowPower.sync.prefetchToCompletion()
        #expect(fullRequests(lowPower).isEmpty)
    }

    @Test func aRateLimitSendsThePrefetchAwayForMinutes() async throws {
        let env = try await Env(configure: Self.quick)
        env.seed(3)
        await env.sync.syncNow()
        env.gmail.failNext("threads/t0", status: 429, count: 1)
        env.sync.startPrefetchForTesting()
        for _ in 0..<200 where fullRequests(env).isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(fullRequests(env).count == 1)
        for _ in 0..<200 where await env.sync.client.backgroundPauseRemaining == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await env.sync.client.backgroundPauseRemaining > 200)
        // It stays away: no more calls while the pause lasts, and nothing is skipped for good.
        try await Task.sleep(for: .milliseconds(300))
        #expect(fullRequests(env).count == 1)
        #expect(await env.sync.prefetchSkipped.isEmpty)
        for thread in ["t0", "t1", "t2"] { #expect(try await !hasBody(env, thread)) }
        await env.sync.stop()
    }

    @Test func aThreadThatVanishedIsSkippedNotRetriedForever() async throws {
        let env = try await Env(configure: Self.quick)
        env.seed(2)
        await env.sync.syncNow()
        env.gmail.deleteMessage("m-t0")
        await env.sync.prefetchToCompletion()
        #expect(fullRequests(env).filter { $0 == "t0" }.count == 1)
        #expect(try await hasBody(env, "t1"))
    }

    @Test func newMailIsFetchedInFullBeforeItIsAnnounced() async throws {
        let env = try await Env(configure: Self.quick)
        env.seed(3)
        await env.sync.syncNow()
        #expect(fullRequests(env).isEmpty)
        env.gmail.addMessage(thread: "fresh", id: "m-fresh", subject: "Lunch plans", from: "erin@example.test")
        await env.sync.syncNow()
        #expect(fullRequests(env) == ["fresh"])
        #expect(try await hasBody(env, "fresh"))
        #expect(await env.log.wait { $0.contains { if case .newMessages = $0.kind { true } else { false } } })
        #expect(await env.log.newMessages.map(\.messageID) == ["m-fresh"])
        // The new thread has its bodies; the three older ones still wait for the prefetch.
        #expect(try await env.store.threadsMissingBodies(accountID: env.id, limit: 10).count == 3)
    }

    @Test func aBigCatchUpIsLeftToTheMetadataPassAndThePrefetch() async throws {
        let env = try await Env { config in
            Self.quick(&config)
            config.prefetch.newMailFullLimit = 2
        }
        env.seed(1)
        await env.sync.syncNow()
        for index in 0..<3 { env.gmail.addMessage(thread: "n\(index)", id: "m-n\(index)") }
        await env.sync.syncNow()
        #expect(fullRequests(env).isEmpty)
        #expect(try await env.store.thread(accountID: env.id, id: "n2") != nil)
    }
}
