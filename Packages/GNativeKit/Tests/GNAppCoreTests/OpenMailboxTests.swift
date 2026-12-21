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

    private struct Case: CustomTestStringConvertible, Sendable {
        var name: String
        var labels: Set<String>
        var mailbox: MailboxSelection
        var testDescription: String { name }
    }

    private static let cases: [Case] = [
        Case(name: "starred", labels: ["STARRED"], mailbox: .system(.starred)),
        Case(name: "sent", labels: ["SENT"], mailbox: .system(.sent)),
        Case(name: "drafts", labels: ["DRAFT"], mailbox: .system(.drafts)),
        Case(name: "spam", labels: ["SPAM"], mailbox: .system(.spam)),
        Case(name: "trash", labels: ["TRASH"], mailbox: .system(.trash)),
        Case(name: "all mail", labels: ["SENT"], mailbox: .system(.allMail)),
    ]

    @Test(arguments: cases) private func everyMailboxOpensAndPagesToItsEnd(_ box: Case) async throws {
        let harness = try Harness()
        let gmail = harness.gmail("alice@example.test")
        for index in 0..<120 { gmail.addMessage(thread: "x\(index)", id: "m-x\(index)", labels: box.labels, ageSeconds: Int64(index)) }
        let account = try await harness.add("alice@example.test")
        let source = await harness.services.makeDataSource()
        let query = ThreadQuery(scope: .account(account.id), mailbox: box.mailbox)
        #expect(await source.threads(for: query).isEmpty)

        #expect(await source.openMailbox(for: query))
        #expect(await source.threads(for: query).count == 50)
        #expect(await source.loadMore(for: query))
        #expect(await source.threads(for: query).count == 100)
        #expect(await source.loadMore(for: query) == false)
        #expect(await source.threads(for: query).count == 120)
    }

    @Test func aUserLabelOpensAndPages() async throws {
        let harness = try Harness()
        let gmail = harness.gmail("alice@example.test")
        for index in 0..<75 { gmail.addMessage(thread: "l\(index)", id: "m-l\(index)", labels: ["Label_7"], ageSeconds: Int64(index)) }
        let account = try await harness.add("alice@example.test", inbox: 2)
        let source = await harness.services.makeDataSource()
        let query = ThreadQuery(scope: .account(account.id), mailbox: .label(account.id, "Label_7"))
        #expect(await source.openMailbox(for: query))
        #expect(await source.threads(for: query).count == 50)
        #expect(await source.loadMore(for: query) == false)
        #expect(await source.threads(for: query).count == 75)
    }

    @Test func allMailKeepsSpamAndTrashOut() async throws {
        let harness = try Harness()
        let gmail = harness.gmail("alice@example.test")
        gmail.addMessage(thread: "keep", id: "m-keep", labels: ["SENT"])
        gmail.addMessage(thread: "junk", id: "m-junk", labels: ["SPAM"])
        let account = try await harness.add("alice@example.test", inbox: 1)
        let source = await harness.services.makeDataSource()
        let spam = ThreadQuery(scope: .account(account.id), mailbox: .system(.spam))
        _ = await source.openMailbox(for: spam)
        let all = ThreadQuery(scope: .account(account.id), mailbox: .system(.allMail))
        _ = await source.openMailbox(for: all)
        let keys = await source.threads(for: all).map(\.key.threadID)
        #expect(keys.contains("keep") && !keys.contains("junk"))
        #expect(try await harness.store.mailboxPage(accountID: account.id, labelID: "ALL") != nil)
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
