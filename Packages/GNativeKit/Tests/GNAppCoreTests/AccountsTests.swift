import Foundation
import GNAppCore
@testable import GNAuth
import GNCore
import GNStore
import Testing

@Suite(.serialized) struct AccountsTests {
    @Test func addingAnAccountStoresItColoursItSavesTheCredentialAndStartsSyncing() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 2)
        #expect(try await harness.store.accounts().map(\.id) == [account.id])
        #expect(await harness.colors.colored == [account.id])
        #expect(try harness.tokens.load(account: "alice@example.test")?.refreshToken == "refresh-alice@example.test")
        #expect(harness.preferences.accountOrder == [account.id])
        let source = await harness.services.makeDataSource()
        #expect(await eventually { await source.threads(for: ThreadQuery(scope: .all, mailbox: .system(.inbox))).count == 2 })
        let rail = await source.accounts()
        #expect(rail.map(\.email) == ["alice@example.test"])
        #expect(await harness.services.sync(for: account.id) != nil)
    }

    @Test func signingInWithAnExistingAddressReconnectsInsteadOfDuplicating() async throws {
        let harness = try Harness()
        let first = try await harness.add("alice@example.test")
        harness.queueSignIn("Alice@Example.test")
        let again = try await harness.services.addAccount()
        #expect(again.id == first.id)
        #expect(try await harness.store.accounts().count == 1)
        #expect(await harness.colors.colored == [first.id])
    }

    @Test func removingAnAccountStopsItAndDeletesDataColourAndCredential() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test", inbox: 2)
        let accountB = try await harness.add("bob@example.test", inbox: 2)
        try await harness.services.removeAccount(accountA.id)
        #expect(try await harness.store.accounts().map(\.id) == [accountB.id])
        #expect(try await harness.store.threads(in: .label(accountA.id, "INBOX"), limit: 10).threads.isEmpty)
        #expect(try await harness.store.threads(in: .label(accountB.id, "INBOX"), limit: 10).threads.count == 2)
        #expect(try harness.tokens.load(account: "alice@example.test") == nil)
        #expect(try harness.tokens.load(account: "bob@example.test") != nil)
        #expect(await harness.colors.colored == [accountB.id])
        #expect(await harness.services.sync(for: accountA.id) == nil)
        #expect(harness.preferences.accountOrder == [accountB.id])
        await #expect(throws: AppServicesError.unknownAccount) { try await harness.services.removeAccount(accountA.id) }
    }

    private static let topic = "projects/example/topics/gmail"

    @Test func removingWithoutRevokeLeavesPushAndGoogleAccessAlone() async throws {
        let harness = try Harness(configure: { $0.syncConfig.watchTopic = Self.topic })
        let account = try await harness.add("alice@example.test", inbox: 1)
        #expect(await eventually { harness.gmail("alice@example.test").with { !$0.watches.isEmpty } })
        try await harness.services.removeAccount(account.id)
        #expect(harness.gmail("alice@example.test").with { $0.stops } == 0)
        #expect(harness.revokes.recorded.isEmpty)
        // The local side is gone all the same.
        #expect(try await harness.store.accounts().isEmpty)
        #expect(try harness.tokens.load(account: "alice@example.test") == nil)
        #expect(await harness.colors.colored.isEmpty)
    }

    @Test func removingWithRevokeStopsTheWatchAndThenRevokes() async throws {
        let harness = try Harness(configure: { $0.syncConfig.watchTopic = Self.topic })
        let account = try await harness.add("alice@example.test", inbox: 1)
        #expect(await eventually { harness.gmail("alice@example.test").with { !$0.watches.isEmpty } })
        try await harness.services.removeAccount(account.id, revokeAccess: true)
        #expect(harness.gmail("alice@example.test").with { $0.stops } == 1)
        // The revoke saw the stop already: stop first, revoke second.
        #expect(harness.revokes.recorded == [RevokeRecorder.Call(token: "refresh-alice%40example.test", stopsSoFar: 1)])
        #expect(try harness.tokens.load(account: "alice@example.test") == nil)
    }

    @Test func quittingTheAppNeverStopsTheWatch() async throws {
        let harness = try Harness(configure: { $0.syncConfig.watchTopic = Self.topic })
        _ = try await harness.add("alice@example.test", inbox: 1)
        _ = try await harness.add("bob@example.test", inbox: 1)
        #expect(await eventually { harness.gmail("alice@example.test").with { !$0.watches.isEmpty } })
        await harness.services.shutdown()
        #expect(harness.gmail("alice@example.test").with { $0.stops } == 0)
        #expect(harness.gmail("bob@example.test").with { $0.stops } == 0)
        #expect(harness.revokes.recorded.isEmpty)
    }

    @Test func theRailOrderIsSavedAndRestoredOnStart() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test")
        let accountB = try await harness.add("bob@example.test")
        try await harness.services.reorder([accountB.id, accountA.id])
        #expect(harness.preferences.accountOrder == [accountB.id, accountA.id])
        await #expect(throws: AppServicesError.invalidOrder) { try await harness.services.reorder([accountA.id]) }
        await harness.services.shutdown()

        let restarted = try Harness(store: harness.store)
        // Same preferences are not shared across harnesses, so copy the order as the app's defaults would hold it.
        restarted.preferences.accountOrder = [accountB.id, accountA.id]
        for email in ["alice@example.test", "bob@example.test"] {
            try restarted.tokens.save(account: email, credential: StoredCredential(refreshToken: "r", scopes: []))
        }
        try await restarted.services.start()
        #expect(await restarted.services.orderedAccounts().map(\.id) == [accountB.id, accountA.id])
        await restarted.services.shutdown()
    }

    @Test func anAccountWithoutAKeychainEntryShowsSignInExpiredUntilItReauthenticates() async throws {
        let harness = try Harness()
        let account = Account(email: "alice@example.test", name: "Alice")
        try await harness.store.save(account: account)
        try await harness.services.start()
        let source = await harness.services.makeDataSource()
        #expect(await source.accounts().first?.connection == .signInExpired)
        #expect(await harness.services.sync(for: account.id) == nil)

        harness.queueSignIn("bob@example.test")
        await #expect(throws: AppServicesError.wrongAccount) { try await harness.services.reauthenticate(account.id) }

        harness.queueSignIn("alice@example.test")
        try await harness.services.reauthenticate(account.id)
        #expect(await harness.services.sync(for: account.id) != nil)
        #expect(await eventually { await source.accounts().first?.connection != .signInExpired })
        await harness.services.shutdown()
    }

    @Test func notificationsFollowTheGlobalSwitchTheAccountScopeAndTheSchedule() throws {
        let harness = try Harness()
        let account = AccountID("acc")
        let preferences = harness.preferences
        #expect(preferences.notificationsAllowed(for: account))
        preferences.setNotificationsEnabled(false, for: account)
        #expect(!preferences.notificationsAllowed(for: account))
        preferences.setNotificationsEnabled(true, for: account)
        #expect(preferences.notificationsAllowed(for: account))

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        // 2023-11-20 10:00 UTC, a Monday.
        let monday10 = Date(timeIntervalSince1970: 1_700_474_400)
        #expect(calendar.component(.weekday, from: monday10) == 2)
        // The schedule lives in GNCore's model; write it through the same defaults the harness uses.
        let defaults = try #require(UserDefaults(suiteName: harness.suite))
        var app = PreferencesStorage(defaults: defaults).loadApp()
        app.notifications.schedule.enabled = true
        PreferencesStorage(defaults: defaults).saveApp(app, replacing: AppPreferences())
        #expect(preferences.notificationsAllowed(for: account, at: monday10, calendar: calendar))
        #expect(!preferences.notificationsAllowed(for: account, at: monday10.addingTimeInterval(10 * 3_600), calendar: calendar))
        #expect(!preferences.notificationsAllowed(for: account, at: monday10.addingTimeInterval(-86_400 * 2), calendar: calendar))
    }

    @Test func theAllowlistReadsOnlyTheAccountsKey() {
        let toml = """
        # comment
        names = ["Sam Tester"]
        accounts = [
            "one@example.test", # first
            "Two@Example.test",
        ]
        other = ["three@example.test"]
        """
        let list = TestAccountAllowlist(parsing: toml)
        #expect(list.allows("one@example.test"))
        #expect(list.allows("two@example.test"))
        #expect(!list.allows("three@example.test"))
        #expect(!list.allows("Sam Tester"))
        #expect(TestAccountAllowlist(parsing: "accounts = [\"x@example.test\"]").allows("x@example.test"))
    }
}
