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

    @Test func aPageLoadThatFailsEndsTheSyncingState() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 120)
        let services = harness.services
        _ = await eventually { (try? await harness.store.threads(in: .label(account.id, "INBOX"), limit: 500).threads.count) == 50 }
        harness.gmail("alice@example.test").failNext("threads/a60", status: 500, count: 50)
        let sync = try #require(await services.sync(for: account.id))
        await #expect(throws: (any Error).self) { try await sync.loadMore(mailbox: "INBOX") }
        #expect(await eventually {
            switch await services.aggregateStatus() {
            case .syncing: false
            default: true
            }
        })
    }

    @Test func aListRowShowsTheSnippetDecoded() async throws {
        let harness = try Harness()
        harness.gmail("alice@example.test").addMessage(thread: "e1", id: "m-e1", body: "We&#39;re in &amp; out")
        let account = try await harness.add("alice@example.test")
        let source = await harness.services.makeDataSource()
        #expect(await eventually { await source.threads(for: ThreadQuery(scope: .account(account.id), mailbox: .system(.inbox))).count == 1 })
        let rows = await source.threads(for: ThreadQuery(scope: .account(account.id), mailbox: .system(.inbox)))
        #expect(rows.first?.snippet == "We're in & out")
    }

    @Test func twoAccountsOfSixPagesEachLoadCompletelyAndTheFooterReturnsToSynced() async throws {
        let harness = try Harness()
        let alice = try await harness.add("alice@example.test", inbox: 300)
        let bob = try await harness.add("bob@example.test", inbox: 300)
        let services = harness.services
        let source = await services.makeDataSource()
        var calls = 0
        while calls < 12 {
            calls += 1
            if !(await source.loadMore(for: inbox())) { break }
        }
        for account in [alice, bob] {
            #expect(await eventually {
                (try? await harness.store.threads(in: .label(account.id, "INBOX"), limit: 1_000).threads.count) == 300
            })
        }
        #expect(await eventually { if case .synced = await services.aggregateStatus() { true } else { false } })
        #expect(await source.threads(for: inbox()).count >= 300)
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
