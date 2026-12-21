import Foundation
import GNCore
@testable import GNStore
import Testing

@Suite("GNStore: accounts, sync state, labels")
struct AccountsTests {
    @Test func moduleName() {
        #expect(GNStoreModule.name == "GNStore")
    }

    @Test func accountsKeepOrderAndStableID() async throws {
        let fixture = try await Fixture()
        var renamed = fixture.accountA
        renamed.email = "alice.new@example.test"
        try await fixture.store.save(account: renamed)
        let accounts = try await fixture.store.accounts()
        #expect(accounts.map(\.id) == [fixture.accountA.id, fixture.accountB.id])
        #expect(accounts.first?.email == "alice.new@example.test")
    }

    @Test func syncStateRoundTripsLargeHistoryIDs() async throws {
        let fixture = try await Fixture()
        let history = UInt64(Int64.max) + 5
        try await fixture.store.setSyncState(SyncState(accountID: fixture.accountA.id, historyID: history))
        #expect(try await fixture.store.syncState(accountID: fixture.accountA.id)?.historyID == history)
        #expect(try await fixture.store.syncState(accountID: fixture.accountB.id) == nil)
    }

    @Test func labelsAreReplacedPerAccount() async throws {
        let fixture = try await Fixture()
        let inbox = Label(id: "INBOX", accountID: fixture.accountA.id, name: "INBOX", kind: .system)
        let work = Label(id: "Label_1", accountID: fixture.accountA.id, name: "Work", colorBackground: "#ffffff", listVisibility: .showIfUnread)
        try await fixture.store.replaceLabels(accountID: fixture.accountA.id, labels: [inbox, work])
        let inboxB = Label(id: "INBOX", accountID: fixture.accountB.id, name: "INBOX", kind: .system)
        try await fixture.store.replaceLabels(accountID: fixture.accountB.id, labels: [inboxB])
        try await fixture.store.replaceLabels(accountID: fixture.accountA.id, labels: [work])
        let labels = try await fixture.store.labels(accountID: fixture.accountA.id)
        #expect(labels == [work])
        #expect(try await fixture.store.labels(accountID: fixture.accountB.id).count == 1)
    }

    @Test func writesForUnknownAccountsFail() async throws {
        let fixture = try await Fixture()
        let ghost = AccountID("ghost")
        await #expect(throws: StoreError.accountNotFound(ghost)) {
            try await fixture.store.setSyncState(SyncState(accountID: ghost, historyID: 1))
        }
    }

    @Test func filtersAndMailboxPagesAreCachedPerAccount() async throws {
        let fixture = try await Fixture()
        let filter = MailFilter(id: "f1", accountID: fixture.accountA.id, criteriaJSON: "{\"from\":\"x\"}", actionJSON: "{}")
        try await fixture.store.replaceFilters(accountID: fixture.accountA.id, filters: [filter])
        #expect(try await fixture.store.filters(accountID: fixture.accountA.id) == [filter])
        #expect(try await fixture.store.filters(accountID: fixture.accountB.id).isEmpty)
        let page = MailboxSyncPage(accountID: fixture.accountA.id, labelID: "INBOX", nextPageToken: "tok", updatedAt: Fixture.day(3))
        try await fixture.store.setMailboxPage(page)
        #expect(try await fixture.store.mailboxPage(accountID: fixture.accountA.id, labelID: "INBOX") == page)
        #expect(try await fixture.store.mailboxPage(accountID: fixture.accountB.id, labelID: "INBOX") == nil)
    }

    @Test func opensAWalPoolOnDisk() async throws {
        let (store, root) = try MailStore.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let mode = try await store.writer.read { db in try String.fetchOne(db, sql: "PRAGMA journal_mode") }
        #expect(mode == "wal")
        try await store.save(account: Account(email: "walt@example.test", name: "Walt"))
        #expect(try await store.accounts().count == 1)
    }
}
