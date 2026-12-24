import Foundation
@testable import GNAppCore
import GNAuth
import GNCore
import GNStore
import Testing

private func freshDefaults() -> UserDefaults {
    let suite = "gnative-views-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite) ?? .standard
    defaults.removePersistentDomain(forName: suite)
    return defaults
}

@Suite("AccountViewStore")
struct AccountViewStoreTests {
    private let a = AccountID("a")
    private let b = AccountID("b")
    private let c = AccountID("c")

    @Test func createsUpdatesMovesAndDeletesAndPersists() throws {
        let defaults = freshDefaults()
        let store = AccountViewStore(defaults: defaults)
        #expect(store.views.isEmpty)
        let work = try store.create(name: " Work ", accountIDs: [c, a], railOrder: [a, b, c])
        let side = try store.create(name: "Side", accountIDs: [b, c], railOrder: [a, b, c])
        #expect(work.name == "Work")
        #expect(work.accountIDs == [a, c])
        #expect(store.views.map(\.id) == [work.id, side.id])

        let renamed = try store.update(work.id, name: "Day job", accountIDs: [a, b, c], railOrder: [a, b, c])
        #expect(renamed.accountIDs == [a, b, c])
        try store.move(side.id, to: 0)
        #expect(store.views.map(\.id) == [side.id, work.id])
        try store.reorder([work.id, side.id])
        #expect(store.views.map(\.id) == [work.id, side.id])
        #expect(throws: AccountViewError.invalidOrder) { try store.reorder([work.id]) }

        // A second store over the same defaults (a relaunch) sees the same views.
        #expect(AccountViewStore(defaults: defaults).views == store.views)
        #expect(store.delete(side.id))
        #expect(store.delete(side.id) == false)
        #expect(store.views.map(\.id) == [work.id])
    }

    @Test func invalidChangesThrowAndSaveNothing() throws {
        let store = AccountViewStore(defaults: freshDefaults())
        #expect(throws: AccountViewError.emptyName) { try store.create(name: " ", accountIDs: [a, b], railOrder: [a, b]) }
        #expect(throws: AccountViewError.tooFewAccounts) { try store.create(name: "X", accountIDs: [a], railOrder: [a, b]) }
        #expect(throws: AccountViewError.duplicateAccounts) { try store.create(name: "X", accountIDs: [a, a], railOrder: [a, b]) }
        #expect(throws: AccountViewError.unknownAccount) { try store.create(name: "X", accountIDs: [a, c], railOrder: [a, b]) }
        #expect(throws: AccountViewError.unknownView) { try store.update(AccountViewID("nope"), name: "X", accountIDs: [a, b], railOrder: [a, b]) }
        #expect(store.views.isEmpty)
    }

    @Test func corruptDataReadsAsNoViewsAndReadingDoesNotWrite() throws {
        let defaults = freshDefaults()
        let garbage = Data("{{ nope".utf8)
        defaults.set(garbage, forKey: AccountViewStore.defaultsKey)
        let store = AccountViewStore(defaults: defaults)
        #expect(store.views.isEmpty)
        #expect(store.prune(keeping: [a, b]).isEmpty)
        #expect(defaults.data(forKey: AccountViewStore.defaultsKey) == garbage)
        // The next real change saves the complete new list.
        let view = try store.create(name: "Work", accountIDs: [a, b], railOrder: [a, b])
        #expect(store.views == [view])
    }

    @Test func pruneRemovesAccountsAndDeletesSmallViews() throws {
        let store = AccountViewStore(defaults: freshDefaults())
        let work = try store.create(name: "Work", accountIDs: [a, b], railOrder: [a, b, c])
        let wide = try store.create(name: "Wide", accountIDs: [a, b, c], railOrder: [a, b, c])
        #expect(store.prune(keeping: [a, c]) == [work.id])
        #expect(store.views.map(\.id) == [wide.id])
        #expect(store.views.first?.accountIDs == [a, c])
    }
}

@Suite(.serialized) struct AccountViewsServicesTests {
    @Test func removingAMemberAccountDeletesTheViewAndKeepsTheOthers() async throws {
        let harness = try Harness(emails: ["alice@example.test", "bob@example.test", "carol@example.test"])
        let alice = try await harness.add("alice@example.test")
        let bob = try await harness.add("bob@example.test")
        let carol = try await harness.add("carol@example.test")
        let pair = try await harness.services.createView(name: "Pair", accountIDs: [bob.id, alice.id])
        let trio = try await harness.services.createView(name: "Trio", accountIDs: [alice.id, bob.id, carol.id])
        #expect(pair.accountIDs == [alice.id, bob.id])

        try await harness.services.removeAccount(bob.id)
        #expect(await harness.services.views().map(\.id) == [trio.id])
        #expect(await harness.services.views().first?.accountIDs == [alice.id, carol.id])

        // The window falls back from the selected view.
        let model = await MainActor.run { MailSelectionModel(accountIDs: [alice.id, bob.id, carol.id], views: [pair], scope: .view(pair.id)) }
        await MainActor.run {
            model.setAccounts([alice.id, carol.id])
            model.setViews([trio])
            #expect(model.scope == .all)
        }
        await harness.services.shutdown()
    }

    @Test func viewsThatNameAnAccountGoneWhileClosedArePrunedAtStart() async throws {
        let harness = try Harness()
        let alice = try await harness.add("alice@example.test")
        let bob = try await harness.add("bob@example.test")
        await harness.services.shutdown()

        let restarted = try Harness(store: harness.store)
        let pair = AccountView(name: "Pair", accountIDs: [alice.id, bob.id])
        let ghost = AccountView(name: "Ghost", accountIDs: [alice.id, AccountID("ghost")])
        let defaults = try #require(UserDefaults(suiteName: restarted.suite))
        defaults.set(AccountViewRules.encode([ghost, pair]), forKey: AccountViewStore.defaultsKey)
        for email in ["alice@example.test", "bob@example.test"] {
            try restarted.tokens.save(account: email, credential: StoredCredential(refreshToken: "r", scopes: []))
        }
        try await restarted.services.start()
        #expect(await restarted.services.views().map(\.id) == [pair.id])
        await restarted.services.shutdown()
    }

    @Test func aDraggedAccountOrderSurvivesARelaunchThroughTheSameDefaults() async throws {
        let harness = try Harness(emails: ["alice@example.test", "bob@example.test", "carol@example.test"])
        let alice = try await harness.add("alice@example.test")
        let bob = try await harness.add("bob@example.test")
        let carol = try await harness.add("carol@example.test")
        try await harness.services.reorder([carol.id, alice.id, bob.id])
        await harness.services.shutdown()

        // A relaunch: a new services over the same store and the same user defaults, nothing copied by hand.
        let defaults = try #require(UserDefaults(suiteName: harness.suite))
        let restarted = try Harness(
            emails: ["alice@example.test", "bob@example.test", "carol@example.test"], store: harness.store,
            configure: { $0.preferences = DomainPreferences(defaults: defaults) }
        )
        for email in ["alice@example.test", "bob@example.test", "carol@example.test"] {
            try restarted.tokens.save(account: email, credential: StoredCredential(refreshToken: "r", scopes: []))
        }
        try await restarted.services.start()
        #expect(await restarted.services.orderedAccounts().map(\.id) == [carol.id, alice.id, bob.id])
        #expect(try await harness.store.accounts().map(\.id) == [carol.id, alice.id, bob.id])
        await restarted.services.shutdown()
    }

    @Test func viewUnreadSumsTheMembersInboxes() async throws {
        let harness = try Harness(emails: ["alice@example.test", "bob@example.test", "carol@example.test"])
        let alice = try await harness.add("alice@example.test", inbox: 2)
        let bob = try await harness.add("bob@example.test", inbox: 3)
        _ = try await harness.add("carol@example.test", inbox: 5)
        let view = try await harness.services.createView(name: "Pair", accountIDs: [alice.id, bob.id])
        let source = await harness.services.makeDataSource()
        #expect(await eventually { await harness.services.viewUnread()[view.id] == 5 })
        let rail = await source.accounts()
        #expect(view.unread(in: rail) == 5)
        await harness.services.shutdown()
    }
}
