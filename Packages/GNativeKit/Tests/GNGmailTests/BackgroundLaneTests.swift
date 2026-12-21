import Foundation
@testable import GNGmail
import Synchronization
import Testing

/// SW-74: the background lane spends only what the foreground leaves, and never more than half the per-minute budget.
@Suite("Quota governor, background lane")
struct BackgroundLaneTests {
    private func background(_ governor: QuotaGovernor, _ units: Int) async throws {
        try await QuotaLane.$current.withValue(.background) { try await governor.acquire(units) }
    }

    @Test func aLongPrefetchStaysUnderHalfTheMinuteBudget() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        // 300 full threads (120 units each) in the background lane, with nothing else going on.
        for _ in 0..<300 { try await background(governor, GmailCost.threadsGet(format: .full)) }
        let units = await governor.unitsCharged
        #expect(units == 36_000)
        // Past its small burst it pays 2,700 units a minute (half of 5,400): 36,000 - 240 units take about 795 s.
        let perMinute = Double(units - QuotaGovernor.backgroundBurstUnits) / fake.time * 60
        #expect(perMinute <= 2_700 * 1.001)
        #expect(perMinute >= 2_700 * 0.98)
        #expect(fake.time >= 790)
    }

    @Test func theFirstCallsPassWithinTheSmallBurst() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        try await background(governor, 120)
        try await background(governor, 120)
        #expect(fake.sleeps.isEmpty)
        try await background(governor, 120)
        #expect(fake.time > 0)
    }

    @Test func itWaitsUntilTheForegroundBacklogIsGone() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        // An interactive call past the burst leaves a backlog of one full burst (1,500 units, 16.7 s) behind it.
        try await governor.acquire(2_300)
        let afterForeground = fake.time
        try await background(governor, 120)
        // The background call waits until under a tenth of the burst (150 units, 1.67 s) remains: about 15 s more.
        #expect(fake.time - afterForeground >= 14.9)
        #expect(await governor.unitsCharged == 2_420)
    }

    @Test func itNeverGoesAheadOfAForegroundCallThatIsWaiting() async throws {
        let gate = GatedClock()
        let governor = QuotaGovernor(config: .production, clock: gate.clock)
        let order = Mutex<[String]>([])
        let foreground = Task {
            try await governor.acquire(3_000)
            order.withLock { $0.append("foreground") }
        }
        await gate.waitForSleepers(1)
        let prefetch = Task {
            try await QuotaLane.$current.withValue(.background) { try await governor.acquire(120) }
            order.withLock { $0.append("background") }
        }
        await gate.waitForSleepers(2)
        // The prefetch is asleep behind the waiting foreground call: it has not taken any quota.
        #expect(order.withLock { $0 }.isEmpty)
        while order.withLock({ $0.count }) < 2 {
            await gate.releaseAll()
            try await Task.sleep(for: .milliseconds(5))
        }
        _ = try await (foreground.value, prefetch.value)
        #expect(order.withLock { $0 } == ["foreground", "background"])
        #expect(await governor.unitsCharged == 3_120)
    }

    @Test func aBulkCallThatIsWaitingHoldsTheBackgroundLaneBack() async throws {
        let gate = GatedClock()
        let governor = QuotaGovernor(config: .production, clock: gate.clock)
        try await governor.acquire(1_500)
        let order = Mutex<[String]>([])
        let bulk = Task {
            try await QuotaLane.$current.withValue(.bulk) { try await governor.acquire(1_200) }
            order.withLock { $0.append("bulk") }
        }
        await gate.waitForSleepers(1)
        let prefetch = Task {
            try await QuotaLane.$current.withValue(.background) { try await governor.acquire(120) }
            order.withLock { $0.append("background") }
        }
        await gate.waitForSleepers(2)
        #expect(order.withLock { $0 }.isEmpty)
        while order.withLock({ $0.count }) < 2 {
            await gate.releaseAll()
            try await Task.sleep(for: .milliseconds(5))
        }
        _ = try await (bulk.value, prefetch.value)
        #expect(order.withLock { $0 } == ["bulk", "background"])
    }
}

/// A clock whose `sleep` waits until the test releases it; releasing moves the time forward by the sleep's length.
final class GatedClock: Sendable {
    private struct State {
        var time: TimeInterval = 0
        var sleepers: [(seconds: TimeInterval, continuation: CheckedContinuation<Void, any Error>)] = []
    }

    private let state = Mutex(State())

    var clock: GmailClock {
        GmailClock(
            now: { self.state.withLock { $0.time } },
            sleep: { seconds in
                try await withCheckedThrowingContinuation { continuation in
                    self.state.withLock { $0.sleepers.append((seconds, continuation)) }
                }
            }
        )
    }

    func waitForSleepers(_ count: Int) async {
        while state.withLock({ $0.sleepers.count }) < count { try? await Task.sleep(for: .milliseconds(2)) }
    }

    func releaseAll() async {
        let released = state.withLock { state -> [(seconds: TimeInterval, continuation: CheckedContinuation<Void, any Error>)] in
            defer { state.sleepers = [] }
            return state.sleepers
        }
        for sleeper in released {
            state.withLock { $0.time += sleeper.seconds }
            sleeper.continuation.resume()
        }
    }
}
