import Foundation
@testable import GNAppCore
import GNCore
import GNStore
import Testing

/// "All accounts" over a saved view: the lists only hold the members' threads.
@Suite(.serialized) struct ViewListTests {
    private struct Setup {
        var harness: Harness
        var alice: Account
        var bob: Account
        var carol: Account
        var view: AccountView
        var source: LiveMainWindowDataSource
    }

    private func put(_ harness: Harness, _ account: Account, _ id: String, labels: [String] = ["INBOX"], subject: String = "Hello") async throws {
        let message = Message(
            id: "m-\(id)", accountID: account.id, threadID: id, internalDate: Date(timeIntervalSince1970: 1_700_000_000), sizeEstimate: 100,
            snippet: "snippet", subject: subject, from: EmailAddress(name: "Dana Test", email: "dana@example.test"),
            to: [EmailAddress(email: account.email)], labelIDs: labels
        )
        try await harness.store.upsertThread(accountID: account.id, threadID: id, messages: [message])
    }

    private func setup() async throws -> Setup {
        let harness = try Harness(emails: ["alice@example.test", "bob@example.test", "carol@example.test"])
        let alice = try await harness.add("alice@example.test")
        let bob = try await harness.add("bob@example.test")
        let carol = try await harness.add("carol@example.test")
        // View of alice + carol; bob stays out.
        let view = try await harness.services.createView(name: "Pair", accountIDs: [carol.id, alice.id])
        for account in [alice, bob, carol] {
            let tag = String(account.email.prefix(1))
            try await put(harness, account, "\(tag)-inbox", subject: "needle \(tag)")
            try await put(harness, account, "\(tag)-archived", labels: [], subject: "needle archived \(tag)")
            try await put(harness, account, "\(tag)-snoozed", labels: [], subject: "needle snoozed \(tag)")
            try await harness.store.save(snooze: Snooze(accountID: account.id, threadID: "\(tag)-snoozed", until: Date(timeIntervalSince1970: 1_900_000_000)))
        }
        let source = await harness.services.makeDataSource()
        return Setup(harness: harness, alice: alice, bob: bob, carol: carol, view: view, source: source)
    }

    private func accounts(_ rows: [ThreadRow]) -> Set<AccountID> { Set(rows.map(\.key.accountID)) }

    @Test func inboxOverAViewOnlyReturnsMembers() async throws {
        let setup = try await setup()
        let rows = await setup.source.threads(for: ThreadQuery(scope: .view(setup.view.id), mailbox: .system(.inbox)))
        #expect(Set(rows.map(\.key.threadID)) == ["a-inbox", "c-inbox"])
        #expect(accounts(rows) == [setup.alice.id, setup.carol.id])
        await setup.harness.services.shutdown()
    }

    @Test func allMailOverAViewOnlyReturnsMembers() async throws {
        let setup = try await setup()
        let rows = await setup.source.threads(for: ThreadQuery(scope: .view(setup.view.id), mailbox: .system(.allMail)))
        #expect(accounts(rows) == [setup.alice.id, setup.carol.id])
        #expect(rows.count == 6)
        await setup.harness.services.shutdown()
    }

    @Test func snoozedOverAViewOnlyReturnsMembers() async throws {
        let setup = try await setup()
        let rows = await setup.source.threads(for: ThreadQuery(scope: .view(setup.view.id), mailbox: .system(.snoozed)))
        #expect(Set(rows.map(\.key.threadID)) == ["a-snoozed", "c-snoozed"])
        // The unified scope still has all three.
        let all = await setup.source.threads(for: ThreadQuery(scope: .all, mailbox: .system(.snoozed)))
        #expect(all.count == 3)
        await setup.harness.services.shutdown()
    }

    @Test func aLabelOfANonMemberIsEmptyInAView() async throws {
        let setup = try await setup()
        let rows = await setup.source.threads(for: ThreadQuery(scope: .view(setup.view.id), mailbox: .label(setup.bob.id, "INBOX")))
        #expect(rows.isEmpty)
        await setup.harness.services.shutdown()
    }

    @Test func searchOverAViewOnlyReturnsMembers() async throws {
        let setup = try await setup()
        let query = ThreadQuery(scope: .view(setup.view.id), mailbox: .system(.inbox), search: "needle", searchScope: .allMail)
        let rows = await setup.source.threads(for: query)
        #expect(!rows.isEmpty)
        #expect(accounts(rows).isSubset(of: [setup.alice.id, setup.carol.id]))
        #expect(rows.contains { $0.key.accountID == setup.alice.id })
        #expect(rows.contains { $0.key.accountID == setup.carol.id })
        await setup.harness.services.shutdown()
    }

    @Test func anUnknownViewIsAnEmptyList() async throws {
        let setup = try await setup()
        let rows = await setup.source.threads(for: ThreadQuery(scope: .view(AccountViewID("gone")), mailbox: .system(.inbox)))
        #expect(rows.isEmpty)
        await setup.harness.services.shutdown()
    }

    @Test func aViewEditUpdatesTheListScope() async throws {
        let setup = try await setup()
        try await setup.harness.services.updateView(setup.view.id, name: "Pair", accountIDs: [setup.alice.id, setup.bob.id])
        let rows = await setup.source.threads(for: ThreadQuery(scope: .view(setup.view.id), mailbox: .system(.inbox)))
        #expect(accounts(rows) == [setup.alice.id, setup.bob.id])
        await setup.harness.services.shutdown()
    }
}
