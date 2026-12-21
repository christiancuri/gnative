import Foundation
import GNCore
import GNGmail
@testable import GNStore
@testable import GNSync
import Testing

/// "Syncing…" must never stay on for good: every cycle and every user-triggered load ends, by itself or at its deadline, and the
/// background download never shows up in the footer at all.
@Suite struct StuckFooterTests {
    private static func fast(_ config: inout SyncConfig) {
        config.prefetch.isEnabled = { false }
        config.flushDelay = 0
        config.cycleStallDeadline = 0.2
        config.operationDeadline = 0.2
        config.threadOpenDeadline = 0.2
        config.pageSize = 2
    }

    /// Waits until the fake server has seen the call that will hang (`after`: calls to the same path already seen before).
    private func requestCount(_ env: Env, _ suffix: String) -> Int {
        env.gmail.server.requests.filter { $0.path.hasSuffix(suffix) }.count
    }

    private func waitForRequest(_ env: Env, suffix: String, after: Int) async throws {
        for _ in 0..<500 {
            if requestCount(env, suffix) > after { return }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func syncing(_ statuses: [AccountSyncStatus]) -> Bool { statuses.last == .syncing }

    @Test func aCycleWhoseCallNeverAnswersIsAbandonedAndTheStatusLeavesSyncing() async throws {
        let env = try await Env(configure: Self.fast)
        env.seed(2)
        await env.sync.syncNow()
        let seen = requestCount(env, "/history")
        env.gmail.hang("/history")
        env.gmail.addMessage(thread: "t-new", id: "m-t-new", ageSeconds: 0)
        let cycle = Task { await env.sync.syncNow() }
        #expect(await env.log.wait { events in events.contains { if case .status(.syncing) = $0.kind { true } else { false } } })
        // The call that never answers is out: from here on the cycle shows no sign of life.
        try await waitForRequest(env, suffix: "/history", after: seen)
        // No sign of life for longer than the deadline (the engine's clock is the test's).
        env.clock.advance(30)
        #expect(await cycle.value == false)
        let statuses = await env.log.statuses
        #expect(!syncing(statuses))
        guard case let .failed(message, retryable)? = statuses.last else {
            Issue.record("expected a failed status, got \(String(describing: statuses.last))")
            return
        }
        #expect(retryable && !message.isEmpty)
        #expect(await !env.sync.cycleRunning)
    }

    @Test func afterAnAbandonedCycleTheNextOneWorks() async throws {
        let env = try await Env(configure: Self.fast)
        env.seed(1)
        await env.sync.syncNow()
        let seen = requestCount(env, "/history")
        env.gmail.hang("/history")
        let stuck = Task { await env.sync.syncNow() }
        try await waitForRequest(env, suffix: "/history", after: seen)
        env.clock.advance(30)
        _ = await stuck.value
        env.gmail.with { $0.hung = [] }
        env.gmail.addMessage(thread: "later", id: "m-later", ageSeconds: 0)
        #expect(await env.sync.syncNow())
        #expect(try await env.store.thread(accountID: env.id, id: "later") != nil)
        #expect(await env.log.statuses.last.map { if case .idle = $0 { true } else { false } } == true)
    }

    @Test func aPageLoadThatHangsFailsAtTheDeadlineAndReleasesTheForeground() async throws {
        let env = try await Env(configure: Self.fast)
        env.seed(5)
        await env.sync.syncNow()
        let seen = requestCount(env, "/threads")
        env.gmail.hang("/threads")
        let load = Task { try await env.sync.loadMore(mailbox: "INBOX") }
        try await waitForRequest(env, suffix: "/threads", after: seen)
        env.clock.advance(120)
        await #expect(throws: SyncError.timedOut) { try await load.value }
        #expect(await env.sync.foregroundBusy == 0)
        let statuses = await env.log.statuses
        #expect(!syncing(statuses))
        if case .failed? = statuses.last {} else { Issue.record("expected a failed status") }
    }

    @Test func openingAMailboxThatHangsFailsAtTheDeadline() async throws {
        let env = try await Env(configure: Self.fast)
        env.seed(1)
        await env.sync.syncNow()
        let seen = requestCount(env, "/threads")
        env.gmail.hang("/threads")
        let open = Task { try await env.sync.openMailbox("STARRED") }
        try await waitForRequest(env, suffix: "/threads", after: seen)
        env.clock.advance(120)
        await #expect(throws: SyncError.timedOut) { try await open.value }
        #expect(await env.sync.foregroundBusy == 0)
        #expect(await env.sync.openingMailboxes.isEmpty)
    }

    @Test func anOldThreadWhoseFetchHangsFailsAtTheDeadlineAndTheFooterIsUntouched() async throws {
        let env = try await Env(configure: Self.fast)
        env.seed(3)
        await env.sync.syncNow()
        let before = await env.log.events.count
        let seen = requestCount(env, "/threads/t1")
        env.gmail.hang("/threads/t1")
        let load = Task { try await env.sync.loadFullThread(id: "t1") }
        try await waitForRequest(env, suffix: "/threads/t1", after: seen)
        env.clock.advance(120)
        await #expect(throws: SyncError.timedOut) { try await load.value }
        #expect(await env.sync.foregroundBusy == 0)
        // Opening a conversation shows no "Syncing" and no count, before, during or after.
        let events = await env.log.events.dropFirst(before)
        #expect(events.allSatisfy { if case .status = $0.kind { false } else if case .progress = $0.kind { false } else { true } })
        // What was stored stays readable: the headers are there.
        #expect(try await env.store.thread(accountID: env.id, id: "t1") != nil)
    }

    @Test func anOldThreadWhoseFetchFailsThrowsQuicklyAndLeavesNothingOn() async throws {
        let env = try await Env(configure: Self.fast)
        env.seed(3)
        await env.sync.syncNow()
        let before = await env.log.events.count
        env.gmail.failNext("/threads/t1", status: 500, count: 3)
        await #expect(throws: GmailError.self) { try await env.sync.loadFullThread(id: "t1") }
        #expect(await env.sync.foregroundBusy == 0)
        let events = await env.log.events.dropFirst(before)
        #expect(events.allSatisfy { if case .status = $0.kind { false } else if case .progress = $0.kind { false } else { true } })
    }

    @Test func openingAConversationDuringAQuietCycleDoesNotMakeThePollVisible() async throws {
        let env = try await Env(configure: Self.fast)
        env.seed(2)
        await env.sync.syncNow()
        let before = await env.log.events.count
        try await env.sync.loadFullThread(id: "t1")
        let events = await env.log.events.dropFirst(before)
        #expect(events.allSatisfy { if case .status = $0.kind { false } else if case .progress = $0.kind { false } else { true } })
    }

    @Test func theBackgroundPrefetchNeverPutsAStatusOrACountInTheFooter() async throws {
        let env = try await Env { config in
            config.prefetch.quietPeriod = 0
            config.prefetch.pollInterval = 0.01
            config.prefetch.batchSize = 3
            config.prefetch.concurrency = 1
            config.flushDelay = 0
        }
        env.seed(8)
        await env.sync.syncNow()
        let before = await env.log.events.count
        await env.sync.prefetchToCompletion()
        let events = await env.log.events.dropFirst(before)
        #expect(!events.isEmpty)
        #expect(events.allSatisfy { if case .status = $0.kind { false } else if case .progress = $0.kind { false } else { true } })
        #expect(await env.sync.status == .idle(lastSync: await env.sync.lastSync))
    }
}

@Suite struct OperationDeadlineTests {
    private let clock = SyncClock(now: { Date() }, sleep: { try await Task.sleep(for: .seconds($0)) })

    @Test func aFinishedOperationReturnsItsValue() async throws {
        let value = try await clock.withDeadline(5) { 42 }
        #expect(value == 42)
    }

    @Test func aThrownErrorIsPassedOn() async {
        struct Boom: Error {}
        await #expect(throws: Boom.self) { try await clock.withDeadline(5) { () async throws -> Int in throw Boom() } }
    }

    @Test func anOperationThatNeverReturnsIsGivenUpOnEvenIfItIgnoresCancellation() async {
        let started = ContinuousClock.now
        await #expect(throws: SyncError.timedOut) {
            try await clock.withDeadline(0.1) { () async throws -> Int in
                // Never resumed and not cancellable: the worst case.
                await withCheckedContinuation { (_: CheckedContinuation<Int, Never>) in }
            }
        }
        #expect(ContinuousClock.now - started < .seconds(3))
    }

    @Test func aHeartbeatKeepsASlowOperationAlive() async throws {
        let beat = Heartbeat(now: { Date() })
        let value = try await clock.withDeadline(0.3, heartbeat: beat) { () async throws -> Int in
            for _ in 0..<8 {
                try await Task.sleep(for: .milliseconds(100))
                beat.beat()
            }
            return 7
        }
        #expect(value == 7)
    }

    @Test func noHeartbeatMeansItIsCutAfterTheDeadline() async {
        let beat = Heartbeat(now: { Date() })
        await #expect(throws: SyncError.timedOut) {
            try await clock.withDeadline(0.2, heartbeat: beat) { () async throws -> Int in
                try await Task.sleep(for: .seconds(30))
                return 1
            }
        }
    }

    @Test func cancellingTheCallerCancelsTheOperation() async {
        let task = Task { try await clock.withDeadline(30) { () async throws -> Int in try await Task.sleep(for: .seconds(30)); return 1 } }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
