import Foundation
import GNCore
import GNGmail
@testable import GNStore
@testable import GNSync
import Testing

/// An idle account runs one cycle per poll interval and shows nothing: no tight loop, no stuck "Syncing", a journal that does not grow.
@Suite struct IdleCycleTests {
    private static func quiet(_ config: inout SyncConfig) {
        config.prefetch.isEnabled = { false }
        config.flushDelay = 0
    }

    private func historyCalls(_ env: Env) -> Int {
        env.gmail.server.requests.filter { $0.path.hasSuffix("/history") }.count
    }

    @Test func afterManyAppliedMarkReadsAnIdleAccountWaitsAFullIntervalAndPrunesTheJournal() async throws {
        let env = try await Env(configure: Self.quiet)
        env.seed(40)
        await env.sync.syncNow()
        for index in 0..<40 { try await env.sync.markRead(["t\(index)"]) }
        await env.sync.syncNow()
        let applied = try await env.store.latestUndoableOperation(accountID: env.id)
        #expect(applied?.status == .applied)
        #expect(try await env.store.pendingOperations(accountID: env.id).isEmpty)

        #expect(await env.sync.nextTimeout() == 60)

        env.clock.advance(7_200)
        await env.sync.syncNow()
        #expect(try await env.store.latestUndoableOperation(accountID: env.id) == nil)
    }

    @Test func aFailureCountLeftByAnActionThatIsGoneNoLongerSpeedsUpTheLoop() async throws {
        let env = try await Env(configure: Self.quiet)
        env.seed(2)
        await env.sync.syncNow()
        // The upload fails once, the user takes the action back: nothing is left to retry, but the failure count stays at 1.
        env.gmail.failNext("batchModify", status: 500, count: 1)
        let operation = try #require(try await env.sync.markRead(["t0"]))
        await env.sync.syncNow()
        #expect(await env.sync.flushFailures == 1)
        _ = try await env.sync.undo(operationID: operation.id)
        _ = try await env.store.pendingOperations(accountID: env.id)
        await env.sync.syncNow()
        #expect(await env.sync.nextTimeout() == 60)
    }

    @Test func theRunLoopSleepsThePollIntervalAndPublishesNothingWhileIdle() async throws {
        let env = try await Env(configure: Self.quiet)
        env.seed(3)
        await env.sync.syncNow()
        try await env.sync.markRead(["t0"])
        await env.sync.syncNow()
        let calls = historyCalls(env)

        await env.sync.start()
        // The manual clock makes each wait last 20 ms, so a few dozen cycles run: what matters is what each one asked for and showed.
        try await Task.sleep(for: .milliseconds(200))
        let settled = await env.log.events.count
        let settledCalls = historyCalls(env)
        try await Task.sleep(for: .milliseconds(300))
        let later = await env.log.events.count
        let laterCalls = historyCalls(env)
        await env.sync.stop()
        // Each wait lasts 20 ms here, so cycles keep coming (and only that often: the old loop ran a cycle as soon as the last one ended).
        #expect(laterCalls - settledCalls >= 5)
        #expect(laterCalls - calls <= 60)
        #expect(Set(env.clock.sleeps) == [60])
        // The quiet cycles add no status, list or progress event.
        #expect(later == settled)
        #expect(await env.sync.status == .idle(lastSync: await env.sync.lastSync))
    }

    @Test func aQuietCycleThatFindsNewMailShowsItselfAndAnnouncesIt() async throws {
        let env = try await Env(configure: Self.quiet)
        env.seed(2)
        await env.sync.syncNow()
        await env.sync.start()
        try await Task.sleep(for: .milliseconds(150))
        env.gmail.addMessage(thread: "fresh", id: "m-fresh", subject: "Lunch plans", from: "erin@example.test")
        #expect(await env.log.wait { $0.contains { if case .newMessages = $0.kind { true } else { false } } })
        await env.sync.stop()
        let statuses = await env.log.statuses
        #expect(statuses.contains(.syncing))
    }
}
