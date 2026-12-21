import Foundation
@testable import GNAppCore
import GNCore
import GNGmail
import GNStore
import Synchronization
import Testing

/// A clock that never waits: it records every sleep and moves its own time, so quota waits can be measured.
final class RecordingClock: Sendable {
    private let state = Mutex((time: 0.0, sleeps: [Double]()))

    var clock: GmailClock {
        GmailClock(
            now: { [self] in state.withLock { $0.time } },
            sleep: { [self] seconds in state.withLock { $0.sleeps.append(seconds); $0.time += seconds } }
        )
    }

    var sleeps: [Double] { state.withLock { $0.sleeps } }
}

/// SW-73: page loads through AppServices and the list data source, the way the window drives them.
@Suite(.serialized) struct PageLoadEndToEndTests {
    private func inbox(_ scope: AccountScope) -> ThreadQuery { ThreadQuery(scope: scope, mailbox: .system(.inbox)) }

    @Test func eachPageGrowsTheAccountsOwnListByItsNewThreads() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 220)
        let source = await harness.services.makeDataSource()
        let query = inbox(.account(account.id))
        _ = await eventually { (try? await harness.store.threads(in: .label(account.id, "INBOX"), limit: 1_000).threads.count) == 50 }
        var stored = 50
        var added: [Int] = []
        var rowCounts: [Int] = []
        for call in 1...5 {
            _ = await source.loadMore(for: query)
            let now = try await harness.store.threads(in: .label(account.id, "INBOX"), limit: 1_000).threads.count
            added.append(now - stored)
            stored = now
            rowCounts.append(await source.threads(for: query).count)
            #expect(rowCounts.last == min(50 * (call + 1), stored))
        }
        #expect(added == [50, 50, 50, 20, 0])
        #expect(rowCounts == [100, 150, 200, 220, 220])
    }

    @Test func twoAccountsOfSixPagesScrollToTheEndWithoutQuotaStalls() async throws {
        let recording = RecordingClock()
        let harness = try Harness(governorClock: recording.clock, backgroundDownloads: false)
        let alice = try await harness.add("alice@example.test", inbox: 300)
        let bob = try await harness.add("bob@example.test", inbox: 300)
        let source = await harness.services.makeDataSource()
        let started = ContinuousClock.now
        var loads = 0
        for account in [alice, bob] {
            let query = inbox(.account(account.id))
            var rows = await source.threads(for: query)
            // What the table does: ask whenever the last visible row is near the end, stop when the mailbox has no more.
            while LoadMoreTrigger.shouldLoad(lastVisibleRow: rows.count - 1, rowCount: rows.count), loads < 30 {
                loads += 1
                let more = await source.loadMore(for: query)
                rows = await source.threads(for: query)
                if !more { break }
            }
            #expect(rows.count == 300)
            #expect(rows.allSatisfy { $0.key.accountID == account.id })
        }
        #expect(await eventually { if case .synced = await harness.services.aggregateStatus() { true } else { false } })
        let elapsed = ContinuousClock.now - started
        let sleeps = recording.sleeps
        let longest = sleeps.max() ?? 0
        let total = sleeps.reduce(0, +)
        let report = "E2E loads=\(loads) elapsed=\(elapsed) quotaSleeps=\(sleeps.count) longestSleep=\(longest)s totalSleep=\(total)s\n"
        FileHandle.standardError.write(Data(report.utf8))
        // Bulk calls wait until the backlog is under half the burst: no single request waits long.
        #expect(longest < 1)
    }
}
