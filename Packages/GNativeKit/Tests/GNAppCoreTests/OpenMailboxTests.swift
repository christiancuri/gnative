import Foundation
@testable import GNAppCore
import GNCore
import GNStore
import Testing

/// Opening a mailbox that was never read fetches its first page, apart from the sync cycle.
@Suite(.serialized) struct OpenMailboxTests {
    @Test func selectingStarredFetchesItsThirtyThreads() async throws {
        let harness = try Harness()
        let gmail = harness.gmail("alice@example.test")
        for index in 0..<30 {
            gmail.addMessage(thread: "s\(index)", id: "m-s\(index)", labels: ["STARRED"], ageSeconds: Int64(index * 10))
        }
        let account = try await harness.add("alice@example.test", inbox: 5)
        let source = await harness.services.makeDataSource()
        let query = ThreadQuery(scope: .account(account.id), mailbox: .system(.starred))
        #expect(await source.threads(for: query).isEmpty)
        #expect(try await harness.store.mailboxPage(accountID: account.id, labelID: "STARRED") == nil)

        #expect(await source.openMailbox(for: query))
        #expect(await source.threads(for: query).count == 30)
        #expect(try await harness.store.mailboxPage(accountID: account.id, labelID: "STARRED") != nil)

        // A second open finds the page read and fetches nothing.
        #expect(await source.openMailbox(for: query) == false)
    }

    @Test func aMailboxWithNothingInItEndsEmptyAndIsNotAskedAgain() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 2)
        let source = await harness.services.makeDataSource()
        let query = ThreadQuery(scope: .account(account.id), mailbox: .system(.starred))
        #expect(await source.openMailbox(for: query) == false)
        #expect(try await harness.store.mailboxPage(accountID: account.id, labelID: "STARRED") != nil)
        #expect(await source.threads(for: query).isEmpty)
    }
}
