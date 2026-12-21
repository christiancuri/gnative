import Foundation
@testable import GNPush
import Testing

@Suite struct PushClientTests {
    private let email = "alice@example.test"
    private let device = "0b8f1c52-6f0e-4b7a-9d3a-2f6f1c1a7e11"

    private func makeClient(
        _ relay: FakeRelay,
        tokens: TokenLog = TokenLog(),
        sleeper: TestSleeper = TestSleeper(),
        config: PushConfig? = nil
    ) -> PushClient {
        PushClient(
            email: email,
            deviceID: device,
            config: config ?? PushConfig(keepaliveInterval: 1_000, keepaliveTimeout: 1_000, readyTimeout: 1_000),
            transport: relay,
            policy: ReconnectPolicy(jitter: { 1 }),
            token: tokens.provider,
            sleeper: sleeper.sleep
        )
    }

    private func run(_ client: PushClient) async -> (SignalLog, Task<Void, Never>) {
        let log = SignalLog()
        let task = await log.start(client.signals)
        await client.start()
        return (log, task)
    }

    @Test func connectsWithTheAccountHashDeviceAndBearer() async throws {
        let relay = FakeRelay([.accept(frames: [Frames.ready])])
        let client = makeClient(relay)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        let attempt = try #require(relay.attempts.value.first)
        #expect(attempt.bearer == "test-id-token")
        let components = try #require(URLComponents(url: attempt.url, resolvingAgainstBaseURL: false))
        #expect(components.path == "/v1/push")
        #expect(components.queryItems?.first { $0.name == "account" }?.value == PushAccount.hash(email: email))
        #expect(components.queryItems?.first { $0.name == "device" }?.value == device)
        await client.stop()
    }

    @Test func readyAndChangedBecomeSignals() async {
        let relay = FakeRelay([.accept(frames: [Frames.ready, Frames.changed("100"), Frames.changed("101")])])
        let client = makeClient(relay)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.count(where: { if case .changed = $0 { true } else { false } }) == 2 })
        #expect(await log.changes == ["100", "101"])
        #expect(await log.readyCount == 1)
        await client.stop()
    }

    @Test func aDroppedConnectionReconnectsWithBackoffAndTheSameDevice() async throws {
        let relay = FakeRelay([.accept(frames: [Frames.ready]), .accept(frames: [Frames.ready])])
        let sleeper = TestSleeper()
        let client = makeClient(relay, sleeper: sleeper)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        relay.connections.value[0].drop(code: 1006)
        #expect(await log.wait { $0.filter { $0 == .ready }.count == 2 })
        #expect(await log.waits == [1])
        let urls = Set(relay.attempts.value.map(\.url))
        #expect(urls.count == 1)
        await client.stop()
    }

    @Test func everyReadyIsARecoverySignal() async {
        let relay = FakeRelay([.accept(frames: [Frames.ready]), .accept(frames: [Frames.ready]), .accept(frames: [Frames.ready])])
        let client = makeClient(relay)
        let (log, _) = await run(client)
        for index in 0..<2 {
            #expect(await log.wait { $0.filter { $0 == .ready }.count == index + 1 })
            relay.connections.value[index].drop(code: 1011)
        }
        #expect(await log.wait { $0.filter { $0 == .ready }.count == 3 })
        await client.stop()
    }

    @Test func closeCode4401ReconnectsAtOnceWithAFreshToken() async {
        let relay = FakeRelay([.accept(frames: [Frames.ready]), .accept(frames: [Frames.ready])])
        let tokens = TokenLog()
        let client = makeClient(relay, tokens: tokens)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        relay.connections.value[0].drop(code: 4401)
        #expect(await log.wait { $0.filter { $0 == .ready }.count == 2 })
        #expect(tokens.calls.value == [false, true])
        #expect(await log.waits.isEmpty)
        await client.stop()
    }

    @Test func closeCode4001StopsWithoutReconnecting() async {
        let relay = FakeRelay([.accept(frames: [Frames.ready])])
        let client = makeClient(relay)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        relay.connections.value[0].drop(code: 4001)
        #expect(await log.wait { $0.contains(.state(.stopped(.replaced))) })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(relay.attempts.value.count == 1)
        await client.stop()
    }

    @Test func tooManyConnectionsWaitsAtLeastRetryAfterAndKeepsTheToken() async {
        let relay = FakeRelay([.reject(status: 429, retryAfter: 30), .accept(frames: [Frames.ready])])
        let tokens = TokenLog()
        let client = makeClient(relay, tokens: tokens)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        #expect(await log.waits == [30])
        #expect(tokens.calls.value == [false, false])
        await client.stop()
    }

    @Test func anExpiredTokenIsRenewedOnceThenBackedOff() async {
        let relay = FakeRelay([.reject(status: 401, retryAfter: nil), .reject(status: 401, retryAfter: nil), .accept(frames: [Frames.ready])])
        let tokens = TokenLog()
        let client = makeClient(relay, tokens: tokens)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        #expect(tokens.calls.value == [false, true, true])
        #expect(await log.waits == [1])
        await client.stop()
    }

    @Test func clientBugsStopForGood() async {
        let relay = FakeRelay([.reject(status: 403, retryAfter: nil)])
        let client = makeClient(relay)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.state(.stopped(.rejected(status: 403)))) })
        #expect(relay.attempts.value.count == 1)
        await client.stop()
    }

    @Test func offlineKeepsRetryingWithGrowingDelays() async {
        let relay = FakeRelay([.offline, .offline, .offline, .accept(frames: [Frames.ready])])
        let client = makeClient(relay)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        #expect(await log.waits == [1, 2, 4])
        await client.stop()
    }

    @Test func aTokenFailureBacksOffAndTriesAgain() async {
        let relay = FakeRelay([.accept(frames: [Frames.ready])])
        let calls = Locked<Int>(0)
        let client = PushClient(
            email: email, deviceID: device,
            config: PushConfig(keepaliveInterval: 1_000, keepaliveTimeout: 1_000, readyTimeout: 1_000),
            transport: relay, policy: ReconnectPolicy(jitter: { 1 }),
            token: { _ in
                if calls.withValue({ $0 += 1; return $0 }) == 1 { throw PushTransportError.network("no token") }
                return "t"
            },
            sleeper: TestSleeper().sleep
        )
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        #expect(relay.attempts.value.count == 1)
        await client.stop()
    }

    @Test func aNewerProtocolStopsTheClient() async {
        let relay = FakeRelay([.accept(frames: [#"{"type":"ready","protocol":2}"#])])
        let client = makeClient(relay)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.state(.stopped(.updateRequired))) })
        #expect(await log.readyCount == 0)
        await client.stop()
    }

    @Test func garbageFramesAndErrorMessagesAreIgnored() async {
        let relay = FakeRelay([.accept(frames: ["nope", #"{"type":"error","code":"unknown_type"}"#, Frames.ready, Frames.changed("5")])])
        let client = makeClient(relay)
        let (log, _) = await run(client)
        #expect(await log.wait { !$0.filter { if case .changed = $0 { true } else { false } }.isEmpty })
        #expect(relay.attempts.value.count == 1)
        await client.stop()
    }

    @Test func aConnectionThatNeverSaysReadyIsClosedAndRetried() async {
        let relay = FakeRelay([.accept(frames: []), .accept(frames: [Frames.ready])])
        // readyTimeout (5) returns at once, so the silent first connection is closed.
        let config = PushConfig(keepaliveInterval: 1_000, keepaliveTimeout: 1_000, readyTimeout: 5)
        let client = makeClient(relay, config: config)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        #expect(relay.connections.value[0].closedWith.value == 1000)
        await client.stop()
    }

    @Test func aMissingTestOKClosesTheConnectionAndReconnects() async {
        let relay = FakeRelay([.accept(frames: [Frames.ready]), .accept(frames: [Frames.ready])])
        // readyTimeout 3 gives the ready frame 20 ms; keepaliveInterval 1 and timeout 2 return at once: the test goes out and no answer comes.
        let config = PushConfig(keepaliveInterval: 1, keepaliveTimeout: 2, readyTimeout: 3)
        let client = makeClient(relay, sleeper: TestSleeper(realPauses: [3]), config: config)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.filter { $0 == .ready }.count >= 2 })
        #expect(relay.connections.value[0].sent.value.contains(PushCodec.testFrame))
        await client.stop()
    }

    @Test func anAnsweredTestKeepsTheConnectionOpen() async {
        let relay = FakeRelay([.accept(frames: [Frames.ready], autoPong: true)])
        let config = PushConfig(keepaliveInterval: 1, keepaliveTimeout: 2, readyTimeout: 3)
        let client = makeClient(relay, sleeper: TestSleeper(realPauses: [2, 3]), config: config)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        try? await Task.sleep(for: .milliseconds(150))
        #expect(relay.attempts.value.count == 1)
        #expect(relay.connections.value[0].sent.value.count >= 2)
        await client.stop()
    }

    @Test func reconnectNowSkipsTheBackoff() async {
        let relay = FakeRelay([.accept(frames: [Frames.ready]), .accept(frames: [Frames.ready])])
        let sleeper = TestSleeper()
        let client = makeClient(relay, sleeper: sleeper)
        let (log, _) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        await client.reconnectNow()
        #expect(await log.wait { $0.filter { $0 == .ready }.count == 2 })
        #expect(await log.waits.isEmpty)
        await client.stop()
    }

    @Test func stopClosesTheSocketAndFinishesTheStream() async {
        let relay = FakeRelay([.accept(frames: [Frames.ready])])
        let client = makeClient(relay)
        let (log, task) = await run(client)
        #expect(await log.wait { $0.contains(.ready) })
        await client.stop()
        await task.value
        #expect(relay.connections.value[0].closedWith.value == 1000)
        #expect(await log.stopReason == .stopped)
    }
}
