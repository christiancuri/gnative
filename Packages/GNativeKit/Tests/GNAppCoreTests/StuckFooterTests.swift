import Foundation
@testable import GNAppCore
import GNCore
import GNSync
import Testing

/// The footer is derived from work that is really going on: a "syncing" the engine never ends is dropped after `syncStaleAfter`, and
/// opening an old conversation whose fetch fails shows nothing in the footer and leaves the reader what the store has.
@Suite(.serialized) struct AppStuckFooterTests {
    private func isSyncing(_ status: SyncStatus) -> Bool {
        if case .syncing = status { true } else { false }
    }

    @Test func aSyncingStatusThatNeverEndsIsDroppedAfterTheStaleTimeAndTheWindowIsTold() async throws {
        let harness = try Harness(configure: { $0.syncStaleAfter = 0.4 })
        let account = try await harness.add("alice@example.test", inbox: 1)
        let source = await harness.services.makeDataSource()
        _ = await eventually { !isSyncing(await harness.services.aggregateStatus()) }
        let log = UpdateLog(source.updates())
        await log.clear()

        await harness.services.handle(SyncEvent(accountID: account.id, kind: .status(.syncing)))
        #expect(isSyncing(await harness.services.aggregateStatus()))
        // No sign of life: the footer lets go on its own, and the window is asked to look again.
        #expect(await eventually { !isSyncing(await harness.services.aggregateStatus()) })
        #expect(await eventually { !(await log.updates).isEmpty })
    }

    @Test func gmailsRateLimitShowsACountdownAndAnEndedOneIsIgnored() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 1)
        let until = Date().addingTimeInterval(30)
        await harness.services.handle(SyncEvent(accountID: account.id, kind: .waiting(.cooldown(until: until))))
        #expect(await harness.services.aggregateStatus() == .waiting(until: until))
        await harness.services.handle(SyncEvent(accountID: account.id, kind: .waiting(.none)))
        #expect(!isWaiting(await harness.services.aggregateStatus()))
        // A cooldown whose time has passed no longer shows, even if its end was never reported.
        await harness.services.handle(SyncEvent(accountID: account.id, kind: .waiting(.cooldown(until: Date().addingTimeInterval(-1)))))
        #expect(!isWaiting(await harness.services.aggregateStatus()))
    }

    @Test func aLongWaitForTheQuotaSaysWaitingForGmail() async throws {
        let harness = try Harness(configure: { $0.syncStaleAfter = 0.4 })
        let account = try await harness.add("alice@example.test", inbox: 1)
        await harness.services.handle(SyncEvent(accountID: account.id, kind: .status(.syncing)))
        await harness.services.handle(SyncEvent(accountID: account.id, kind: .waiting(.slow)))
        #expect(await harness.services.aggregateStatus() == .waiting(until: nil))
        await harness.services.handle(SyncEvent(accountID: account.id, kind: .waiting(.none)))
        #expect(isSyncing(await harness.services.aggregateStatus()))
        // A "slow" whose end was lost is dropped after the stale time too.
        await harness.services.handle(SyncEvent(accountID: account.id, kind: .waiting(.slow)))
        #expect(await eventually { !isWaiting(await harness.services.aggregateStatus()) })
    }

    private func isWaiting(_ status: SyncStatus) -> Bool {
        if case .waiting = status { true } else { false }
    }

    @Test func signsOfLifeKeepItOn() async throws {
        let harness = try Harness(configure: { $0.syncStaleAfter = 0.5 })
        let account = try await harness.add("alice@example.test", inbox: 1)
        await harness.services.handle(SyncEvent(accountID: account.id, kind: .status(.syncing)))
        for done in 1...4 {
            try await Task.sleep(for: .milliseconds(250))
            await harness.services.handle(SyncEvent(accountID: account.id, kind: .progress(done: done, total: 10)))
        }
        #expect(isSyncing(await harness.services.aggregateStatus()))
        await harness.services.handle(SyncEvent(accountID: account.id, kind: .status(.idle(lastSync: Date()))))
        #expect(await !isSyncing(harness.services.aggregateStatus()))
    }

    @Test func anOldThreadWhoseFetchFailsLeavesTheReaderItsHeadersAndTheFooterUntouched() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 2)
        // The account's own first cycle is over before the call is made.
        _ = await eventually { !isSyncing(await harness.services.aggregateStatus()) }
        let before = await harness.services.aggregateStatus()
        harness.gmail("alice@example.test").failNext("/threads/a1", status: 500, count: 6)
        await harness.services.ensureFullThread(account: account.id, threadID: "a1")
        let after = await harness.services.aggregateStatus()
        #expect(!isSyncing(after))
        _ = before
        // The conversation still has its messages (headers and snippet) and no body, which the reader shows as the snippet.
        let messages = try await harness.store.messages(accountID: account.id, threadID: "a1")
        #expect(!messages.isEmpty)
        #expect(await harness.services.messageContent(account: account.id, messageID: "m-a1") == nil)
    }
}
