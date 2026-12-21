import Foundation
@testable import GNAppCore
import GNCore
import GNStore
@testable import GNSync
import Testing

/// SW-73: the footer never keeps a stale "N of M", and a page load costs the window a handful of updates, not dozens.
@Suite(.serialized) struct SyncStatusAndLoadTests {
    private func inbox(_ scope: AccountScope = .all) -> ThreadQuery { ThreadQuery(scope: scope, mailbox: .system(.inbox)) }

    // MARK: Footer

    @Test func theCountOfADownloadEndsWithTheDownload() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 1)
        let services = harness.services
        _ = await eventually { if case .synced = await services.aggregateStatus() { true } else { false } }

        await services.handle(SyncEvent(accountID: account.id, kind: .status(.syncing)))
        await services.handle(SyncEvent(accountID: account.id, kind: .progress(done: 20, total: 50)))
        #expect(await services.aggregateStatus() == .syncing(done: 20, total: 50))
        await services.handle(SyncEvent(accountID: account.id, kind: .progress(done: 50, total: 50)))
        // The rest of the cycle (contacts, drafts, the watch) is still "Syncing", with no count left over from the download.
        #expect(await services.aggregateStatus() == .syncing(done: 0, total: 0))
        await services.handle(SyncEvent(accountID: account.id, kind: .status(.idle(lastSync: Date(timeIntervalSince1970: 1_000)))))
        #expect(await services.aggregateStatus() == .synced(at: Date(timeIntervalSince1970: 1_000)))
    }

    @Test func aNewCycleDoesNotInheritTheLastDownloadsCount() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 1)
        let services = harness.services
        await services.handle(SyncEvent(accountID: account.id, kind: .progress(done: 30, total: 50)))
        await services.handle(SyncEvent(accountID: account.id, kind: .status(.failed(message: "boom", retryable: true))))
        await services.handle(SyncEvent(accountID: account.id, kind: .status(.syncing)))
        #expect(await services.aggregateStatus() == .syncing(done: 0, total: 0))
    }

    @Test func aPageLoadShowsItsCountAndEndsWithSynced() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 120)
        let services = harness.services
        _ = await eventually { (try? await harness.store.threads(in: .label(account.id, "INBOX"), limit: 500).threads.count) == 50 }
        let source = await services.makeDataSource()
        _ = await source.loadMore(for: inbox(.account(account.id)))
        #expect(await eventually { if case .synced = await services.aggregateStatus() { true } else { false } })
    }

    // MARK: Updates

    @Test func aBurstOfPublishesLeavesAsFewUpdatesAsPossible() async throws {
        let hub = UpdateHub(interval: .milliseconds(60))
        let log = UpdateLog(hub.stream())
        let a = AccountID("a")
        let b = AccountID("b")
        for _ in 0..<40 { hub.publish([a]) }
        hub.publish([b])
        let updates = await log.settled()
        #expect(updates.count <= 3)
        #expect(updates.first?.changedAccounts == [a])
        #expect(updates.reduce(into: Set<AccountID>()) { $0.formUnion($1.changedAccounts) } == [a, b])
    }

    @Test func loadingTheEndOfAMailboxPublishesNothing() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 60)
        let source = await harness.services.makeDataSource()
        let query = inbox(.account(account.id))
        _ = await eventually { (try? await harness.store.threads(in: .label(account.id, "INBOX"), limit: 500).threads.count) == 50 }
        // 50 are in: the next page has 10 and ends the mailbox.
        let more = await source.loadMore(for: query)
        #expect(!more)
        try await Task.sleep(for: .milliseconds(300))
        let log = UpdateLog(source.updates())
        let again = await source.loadMore(for: query)
        #expect(!again)
        #expect(await log.settled().isEmpty)
    }
}
