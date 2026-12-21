import Foundation
@testable import GNGmail
import Testing

/// A call never waits for the quota for good: past `QuotaGovernor.maxWait` it fails, and a refused call does not spend the budget.
@Suite("Quota governor, deadline")
struct QuotaDeadlineTests {
    @Test func aRequestFarBeyondTheBudgetFailsAtOnceWithoutSpendingIt() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        await #expect(throws: GmailError.quotaTimeout) { try await governor.acquire(100_000) }
        #expect(fake.time == 0)
        // The refused call reserved nothing: a normal one still goes straight through.
        try await governor.acquire(40)
        #expect(fake.sleeps.isEmpty)
    }

    @Test func aRequestJustWithinTheWaitStillGoesThrough() async throws {
        let fake = FakeClock()
        let governor = QuotaGovernor(config: .production, clock: fake.clock)
        try await governor.acquire(5_000)
        #expect(fake.time > 30 && fake.time < QuotaGovernor.maxWait)
    }
}
