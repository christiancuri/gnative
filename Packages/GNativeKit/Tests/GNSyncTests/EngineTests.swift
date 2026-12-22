import Foundation
import GNCore
import GNGmail
import GNPush
@testable import GNStore
@testable import GNSync
import Synchronization
import Testing

@Suite struct EngineTests {
    @Test func theBackgroundLoopSyncsOnStartAndOnWake() async throws {
        let env = try await Env()
        env.seed(2)
        await env.sync.start()
        #expect(await env.log.wait { $0.contains { $0.kind == .progress(done: 2, total: 2) } })
        env.gmail.addMessage(thread: "fresh", id: "m-fresh")
        await env.sync.wake()
        #expect(await env.log.wait { $0.contains { $0.kind == .threadsChanged(["fresh"]) } })
        await env.sync.stop()
    }

    @Test func theLoopFallsBackToPollingWithoutAnyWake() async throws {
        let env = try await Env { $0.pollInterval = 0.02 }
        env.seed(1)
        await env.sync.start()
        #expect(await env.log.wait { $0.contains { if case .idle = $0.kind.statusValue { true } else { false } } })
        env.gmail.addMessage(thread: "polled", id: "m-polled")
        // The test clock's sleep is 20 ms of real time, so the loop polls on its own.
        #expect(await env.log.wait { $0.contains { $0.kind == .threadsChanged(["polled"]) } })
        await env.sync.stop()
    }

    @Test func stopFinishesTheEventStream() async throws {
        let env = try await Env()
        await env.sync.start()
        await env.sync.stop()
        var iterator = env.sync.events.makeAsyncIterator()
        while await iterator.next() != nil {}
    }

    @Test func aLoginFailureIsReportedAndNothingIsWritten() async throws {
        let env = try await Env()
        env.gmail.failNext("/profile", status: 401, count: 5)
        #expect(await env.sync.syncNow() == false)
        #expect(await env.log.wait { $0.contains { $0.kind == .status(.loginExpired) } })
        #expect(try await env.store.syncState(accountID: env.id)?.historyID == nil)
    }

    @Test func offlineIsReportedWithTheLastSyncTime() async throws {
        let env = try await Env()
        env.seed(1)
        await env.sync.syncNow()
        let synced = env.clock.now
        env.clock.advance(60)
        env.gmail.with { $0.offline = true }
        #expect(await env.sync.syncNow() == false)
        #expect(await env.log.wait { $0.contains { $0.kind == .status(.offline(lastSync: synced)) } })
        env.gmail.with { $0.offline = false }
        #expect(await env.sync.syncNow())
        let back = env.clock.now
        #expect(await env.log.wait { $0.last?.kind == .status(.idle(lastSync: back)) })
    }

    @Test func aServerErrorIsAnErrorStateTheUserCanRetry() async throws {
        let env = try await Env()
        env.gmail.failNext("/profile", status: 500, count: 5)
        #expect(await env.sync.syncNow() == false)
        #expect(await env.log.wait { $0.contains { $0.kind == .status(.failed(message: "users.getProfile: HTTP 500", retryable: true)) } })
    }

    @Test func theWatchIsRenewedDailyAndStoppedWhenTheAccountGoes() async throws {
        let env = try await Env { $0.watchTopic = "projects/example/topics/gmail" }
        env.seed(1)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.watches.count } == 1)
        #expect(env.gmail.with { $0.watches[0] }.contains("topicName"))
        env.clock.advance(3_600)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.watches.count } == 1)
        env.clock.advance(24 * 3_600)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.watches.count } == 2)
        await env.sync.stop(stopWatch: true)
        #expect(env.gmail.with { $0.stops } == 1)
    }

    @Test func withoutATopicNoWatchIsCreated() async throws {
        let env = try await Env()
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.watches.isEmpty })
    }

    @Test func aFailingWatchDoesNotFailTheCycle() async throws {
        let env = try await Env { $0.watchTopic = "projects/example/topics/gmail" }
        env.gmail.failNext("/watch", status: 403, count: 3)
        #expect(await env.sync.syncNow())
    }
}

extension SyncEvent.Kind {
    fileprivate var statusValue: AccountSyncStatus? {
        if case let .status(status) = self { return status }
        return nil
    }
}

@Suite struct TwoAccountTests {
    private struct Snapshot: Equatable {
        var threads: [String: [String]]
        var pending: [Int64]
    }

    private func snapshot(_ env: Env) async throws -> Snapshot {
        var threads: [String: [String]] = [:]
        for thread in try await env.store.threads(in: .allMail(env.id), limit: 500).threads {
            for id in try await env.store.messageIDs(accountID: env.id, threadID: thread.id) {
                threads["\(thread.id)/\(id)"] = try await env.labels(of: id).sorted()
            }
        }
        return Snapshot(threads: threads, pending: try await env.store.pendingOperations(accountID: env.id).map(\.id))
    }

    @Test func anEventOfAccountBOnlyCarriesBAndNeverTouchesAccountAsRows() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        let b = try await Env(id: "acc-b", email: "bob@example.test", store: store)
        // The same thread and message ids in both accounts: only the account keeps them apart.
        a.seed(3)
        b.seed(4)
        await a.sync.syncNow()
        await b.sync.syncNow()
        try await a.sync.markRead(["t0"])
        let before = try await snapshot(a)
        let eventsBefore = await a.log.events.count

        try await b.sync.archive(["t0", "t1"])
        b.gmail.addMessage(thread: "b-new", id: "m-b-new")
        b.clock.advance(5)
        await b.sync.syncNow()

        #expect(try await snapshot(a) == before)
        #expect(await a.log.events.count == eventsBefore)
        #expect(await b.log.accountIDs == [b.id])
        #expect(await a.log.accountIDs == [a.id])
        #expect(try await b.store.thread(accountID: b.id, id: "b-new") != nil)
        #expect(try await a.store.thread(accountID: a.id, id: "b-new") == nil)
        #expect(try await b.labels(of: "m-t0").contains("INBOX") == false)
        #expect(try await a.labels(of: "m-t0").contains("INBOX"))
        #expect(a.gmail.with { $0.batchModifies.isEmpty })
    }

    @Test func eachAccountKeepsItsOwnHistoryID() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        let b = try await Env(id: "acc-b", email: "bob@example.test", store: store)
        a.seed(1)
        b.seed(1)
        b.gmail.with { $0.historyID = 5_000 }
        await a.sync.syncNow()
        await b.sync.syncNow()
        let first = try #require(try await store.syncState(accountID: a.id)?.historyID)
        let second = try #require(try await store.syncState(accountID: b.id)?.historyID)
        #expect(first < 2_000 && second >= 5_000)
    }
}

// MARK: Coordinator and push

private final class FakePushConnection: PushConnection {
    let feed: AsyncThrowingStream<String, any Error>.Continuation
    private let stream: AsyncThrowingStream<String, any Error>

    init() { (stream, feed) = AsyncThrowingStream<String, any Error>.makeStream() }

    func receive() async throws -> String {
        var iterator = stream.makeAsyncIterator()
        guard let next = try await iterator.next() else { throw PushTransportError.closed(code: nil) }
        return next
    }

    func send(_ text: String) async throws {}
    func close(code: Int) async { feed.finish(throwing: PushTransportError.closed(code: code)) }
}

private final class FakePushTransport: PushTransport {
    let connections = Mutex<[FakePushConnection]>([])
    let urls = Mutex<[URL]>([])

    func connect(url: URL, bearer: String) async throws -> any PushConnection {
        let connection = FakePushConnection()
        connection.feed.yield(#"{"type":"ready","protocol":1}"#)
        connections.withLock { $0.append(connection) }
        urls.withLock { $0.append(url) }
        return connection
    }
}

/// A relay that refuses the first connections (403: the client stops for good), then accepts.
private final class RefusingPushTransport: PushTransport {
    let attempts = Mutex(0)
    let refusals: Int
    let accepted = Mutex<[FakePushConnection]>([])

    init(refusals: Int) { self.refusals = refusals }

    func connect(url: URL, bearer: String) async throws -> any PushConnection {
        let attempt = attempts.withLock { count -> Int in
            count += 1
            return count
        }
        if attempt <= refusals { throw PushTransportError.rejected(status: 403, retryAfter: nil) }
        let connection = FakePushConnection()
        connection.feed.yield(#"{"type":"ready","protocol":1}"#)
        accepted.withLock { $0.append(connection) }
        return connection
    }
}

@Suite struct CoordinatorTests {
    /// A clock whose sleeps last longer than any test: only wakes start cycles.
    private let quiet = SyncClock(now: { Date(timeIntervalSince1970: 1_700_000_000) }, sleep: { _ in try await Task.sleep(for: .seconds(3_600)) })

    private func services(_ env: Env, topic: String? = nil, token: Bool = false) -> AccountServices {
        let client = GmailClient(tokens: FakeTokens(), session: env.gmail.server.session(), governor: QuotaGovernor(unlimitedWith: .system), retry: .none)
        var config = SyncConfig()
        config.watchTopic = topic
        let provider: (@Sendable (Bool) async throws -> String)? = token ? { @Sendable _ in "id-token" } : nil
        return AccountServices(client: client, idToken: provider, config: config)
    }

    @Test func accountsAreAddedSyncedAndMergedIntoOneStream() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        let b = try await Env(id: "acc-b", email: "bob@example.test", store: store)
        a.seed(2)
        b.seed(3)
        let coordinator = SyncCoordinator(store: store, transport: FakePushTransport(), deviceID: "dev", clock: quiet)
        let log = EventLog(coordinator.events)
        await coordinator.add(a.account, services: services(a))
        await coordinator.add(b.account, services: services(b))
        #expect(await log.wait { events in
            events.contains { $0.accountID == a.id && $0.kind == .progress(done: 2, total: 2) }
                && events.contains { $0.accountID == b.id && $0.kind == .progress(done: 3, total: 3) }
        })
        #expect(await coordinator.accountIDs == [a.id, b.id])
        #expect(try await store.threads(in: .label(a.id, "INBOX"), limit: 50).threads.count == 2)
        #expect(try await store.threads(in: .label(b.id, "INBOX"), limit: 50).threads.count == 3)
        await coordinator.shutdown()
    }

    @Test func theGlobalStateFollowsTheAccounts() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        let b = try await Env(id: "acc-b", email: "bob@example.test", store: store)
        let coordinator = SyncCoordinator(store: store, transport: FakePushTransport(), deviceID: "dev", clock: quiet)
        let log = EventLog(coordinator.events)
        await coordinator.add(a.account, services: services(a))
        await coordinator.add(b.account, services: services(b))
        #expect(await log.wait { $0.filter { $0.kind.statusValue.map { if case .idle = $0 { true } else { false } } ?? false }.count >= 2 })
        #expect(await coordinator.state == GlobalSyncState())
        a.gmail.with { $0.offline = true }
        await coordinator.syncAll()
        try await Task.sleep(for: .milliseconds(100))
        #expect(await coordinator.state.isOffline == false, "one account still online")
        b.gmail.with { $0.offline = true }
        await coordinator.syncAll()
        let deadline = ContinuousClock.now + .seconds(5)
        while await coordinator.state.isOffline == false, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await coordinator.state.isOffline)
        await coordinator.shutdown()
    }

    @Test func removingAnAccountStopsItAndLeavesTheOtherRunning() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        let b = try await Env(id: "acc-b", email: "bob@example.test", store: store)
        a.seed(1)
        b.seed(1)
        let coordinator = SyncCoordinator(store: store, transport: FakePushTransport(), deviceID: "dev", clock: quiet)
        let log = EventLog(coordinator.events)
        await coordinator.add(a.account, services: services(a, topic: "projects/example/topics/gmail"))
        await coordinator.add(b.account, services: services(b))
        #expect(await log.wait { events in Set(events.filter { $0.kind == .progress(done: 1, total: 1) }.map(\.accountID)) == [a.id, b.id] })
        await coordinator.remove(a.id, purge: true)
        // Without `stopWatch` the mailbox's push is left alone: other devices keep it.
        #expect(a.gmail.with { $0.stops } == 0)
        #expect(try await store.account(id: a.id) == nil)
        #expect(try await store.account(id: b.id) != nil)
        let count = await log.events.count
        a.gmail.addMessage(thread: "ignored", id: "m-ignored")
        b.gmail.addMessage(thread: "seen", id: "m-seen")
        await coordinator.syncAll()
        #expect(await log.wait { $0.contains { $0.accountID == b.id && $0.kind == .threadsChanged(["seen"]) } })
        #expect(await log.events.dropFirst(count).allSatisfy { $0.accountID == b.id })
        #expect(await coordinator.accountIDs == [b.id])
        await coordinator.shutdown()
    }

    @Test func removingWithStopWatchCallsUsersStopOnceAndShutdownNever() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        let b = try await Env(id: "acc-b", email: "bob@example.test", store: store)
        a.seed(1)
        b.seed(1)
        let coordinator = SyncCoordinator(store: store, transport: FakePushTransport(), deviceID: "dev", clock: quiet)
        let log = EventLog(coordinator.events)
        await coordinator.add(a.account, services: services(a, topic: "projects/example/topics/gmail"))
        await coordinator.add(b.account, services: services(b, topic: "projects/example/topics/gmail"))
        #expect(await log.wait { events in Set(events.filter { $0.kind == .progress(done: 1, total: 1) }.map(\.accountID)) == [a.id, b.id] })
        await coordinator.remove(a.id, stopWatch: true)
        #expect(a.gmail.with { $0.stops } == 1)
        // Quitting the app never ends push for the mailbox, even with a watch registered.
        await coordinator.shutdown()
        #expect(a.gmail.with { $0.stops } == 1)
        #expect(b.gmail.with { $0.stops } == 0)
    }

    @Test func pushReadyRecoversAndChangedTriggersAnIncrementalSync() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        a.seed(2)
        let transport = FakePushTransport()
        let coordinator = SyncCoordinator(store: store, transport: transport, deviceID: "11111111-2222-4333-8444-555555555555", clock: quiet)
        let log = EventLog(coordinator.events)
        await coordinator.add(a.account, services: services(a, topic: "projects/example/topics/gmail", token: true))
        #expect(await log.wait { $0.contains { $0.kind == .progress(done: 2, total: 2) } })
        // Connected: the account's hash and the stable device id identify the connection.
        let url = try #require(transport.urls.withLock { $0.first })
        #expect(url.absoluteString.contains("account=\(PushAccount.hash(email: "alice@example.test"))"))
        #expect(url.absoluteString.contains("device=11111111-2222-4333-8444-555555555555"))
        // A message arrives while the loop is asleep (a one hour poll): only the push can bring it in.
        a.gmail.addMessage(thread: "pushed", id: "m-pushed")
        let connection = try #require(transport.connections.withLock { $0.first })
        connection.feed.yield(#"{"type":"gmail.changed","historyId":"123456"}"#)
        #expect(await log.wait { $0.contains { $0.kind == .threadsChanged(["pushed"]) } })
        await coordinator.shutdown()
    }

    /// Waits last 20 ms: the poll loop and the restart timer both run quickly.
    private let fast = SyncClock(now: { Date(timeIntervalSince1970: 1_700_000_000) }, sleep: { _ in try await Task.sleep(for: .milliseconds(20)) })

    @Test func aRelayThatRefusesPushLeavesPollingWorking() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        a.seed(1)
        let transport = RefusingPushTransport(refusals: .max)
        let coordinator = SyncCoordinator(store: store, transport: transport, deviceID: "dev", clock: fast, pushRestartAfter: 3_600)
        let log = EventLog(coordinator.events)
        await coordinator.add(a.account, services: services(a, topic: "projects/example/topics/gmail", token: true))
        #expect(await log.wait { $0.contains { $0.kind == .threadsChanged(["t0"]) } })
        a.gmail.addMessage(thread: "polled", id: "m-polled")
        #expect(await log.wait { $0.contains { $0.kind == .threadsChanged(["polled"]) } })
        #expect(transport.attempts.withLock { $0 } >= 1)
        await coordinator.shutdown()
    }

    @Test func aClientThatStoppedForGoodIsStartedAgainLater() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        a.seed(1)
        let transport = RefusingPushTransport(refusals: 1)
        let coordinator = SyncCoordinator(store: store, transport: transport, deviceID: "dev", clock: fast, pushRestartAfter: 0.05)
        await coordinator.add(a.account, services: services(a, topic: "projects/example/topics/gmail", token: true))
        let deadline = ContinuousClock.now + .seconds(5)
        while transport.accepted.withLock({ $0.isEmpty }), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(transport.attempts.withLock { $0 } >= 2)
        #expect(transport.accepted.withLock { $0.count } == 1)
        await coordinator.shutdown()
    }

    @Test func noTopicMeansNoPushClient() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        let transport = RefusingPushTransport(refusals: 0)
        let coordinator = SyncCoordinator(store: store, transport: transport, deviceID: "dev", clock: quiet)
        await coordinator.add(a.account, services: services(a, topic: nil, token: true))
        try await Task.sleep(for: .milliseconds(150))
        #expect(transport.attempts.withLock { $0 } == 0)
        await coordinator.shutdown()
    }

    @Test func aReconnectedPushRunsARecoverySync() async throws {
        let store = try MailStore.inMemory()
        let a = try await Env(id: "acc-a", email: "alice@example.test", store: store)
        a.seed(1)
        let transport = FakePushTransport()
        let coordinator = SyncCoordinator(store: store, transport: transport, deviceID: "dev", clock: quiet)
        let log = EventLog(coordinator.events)
        await coordinator.add(a.account, services: services(a, topic: "projects/example/topics/gmail", token: true))
        // Two quiet cycles: the first sync and the recovery sync the first `ready` asks for.
        #expect(await log.wait { $0.filter { $0.kind.statusValue.map { if case .idle = $0 { true } else { false } } ?? false }.count >= 2 })
        // The notice was lost while the socket was down; the next ready must find the message.
        a.gmail.addMessage(thread: "missed", id: "m-missed")
        let first = try #require(transport.connections.withLock { $0.first })
        first.feed.finish(throwing: PushTransportError.closed(code: 1006))
        #expect(await log.wait(timeout: .seconds(10)) { $0.contains { $0.kind == .threadsChanged(["missed"]) } })
        #expect(transport.connections.withLock { $0.count } >= 2)
        await coordinator.shutdown()
    }
}
