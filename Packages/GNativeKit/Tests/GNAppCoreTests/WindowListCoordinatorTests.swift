import Foundation
import GNAppCore
import GNCore
import Testing

/// SW-33b item 9: the window layer of the two-accounts bug. Same rules the main window runs, with two fake accounts.
@Suite(.serialized) struct WindowListCoordinatorTests {
    @MainActor
    @Test func anEventOfBLeavesAsListAndSelectionAloneAndTheNotificationLeadsToB() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test", inbox: 3)
        let accountB = try await harness.add("bob@example.test", inbox: 2)
        let source = await harness.services.makeDataSource()

        let selection = MailSelectionModel(accountIDs: [accountA.id, accountB.id], scope: .account(accountA.id), mailbox: .system(.inbox))
        let coordinator = WindowListCoordinator(selection: selection, dataSource: source) {
            ThreadQuery(scope: selection.scope, mailbox: selection.mailbox)
        }
        await coordinator.reload()
        let focus = try #require(selection.rows.first?.key)
        selection.selectOnly(focus)
        let before = selection.rows
        #expect(before.count == 3 && before.allSatisfy { $0.key.accountID == accountA.id })

        // Mail arrives in B: the update names only B, and the window does not touch A's list or selection.
        harness.gmail("bob@example.test").addMessage(thread: "b-new", id: "m-b-new", subject: "Fictitious hello", from: "dana@example.test")
        // Updates are coalesced (SW-73): let the ones from adding the accounts go out before listening.
        try await Task.sleep(for: .milliseconds(250))
        let log = UpdateLog(source.updates())
        let syncB = try #require(await harness.services.sync(for: accountB.id))
        await syncB.syncNow()
        #expect(await eventually { await harness.notifications.posted.count == 1 })
        let updates = await log.settled()
        #expect(!updates.isEmpty)
        for update in updates {
            let reloaded = await coordinator.apply(update)
            #expect(!reloaded)
        }
        #expect(selection.rows == before)
        #expect(selection.selected == [focus])
        #expect(selection.scope == .account(accountA.id))

        // The notification, applied by the window, leads to B's thread.
        let note = try #require(await harness.notifications.posted.first)
        let intent = try #require(await harness.services.handleNotificationResponse(action: "default", userInfo: note.payload.userInfo))
        await coordinator.apply(intent)
        #expect(selection.scope == .account(accountB.id))
        #expect(selection.selected == [ThreadKey(accountID: accountB.id, threadID: "b-new")])
        #expect(selection.rows.allSatisfy { $0.key.accountID == accountB.id })
    }

    @MainActor
    @Test func anEventOfTheVisibleAccountReloadsItsList() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test", inbox: 2)
        _ = try await harness.add("bob@example.test", inbox: 1)
        let source = await harness.services.makeDataSource()
        let selection = MailSelectionModel(accountIDs: [accountA.id], scope: .account(accountA.id), mailbox: .system(.inbox))
        let coordinator = WindowListCoordinator(selection: selection, dataSource: source) {
            ThreadQuery(scope: selection.scope, mailbox: selection.mailbox)
        }
        await coordinator.reload()
        #expect(selection.rows.count == 2)
        harness.gmail("alice@example.test").addMessage(thread: "a-new", id: "m-a-new", subject: "Fictitious news", from: "dana@example.test")
        let syncA = try #require(await harness.services.sync(for: accountA.id))
        await syncA.syncNow()
        let reloaded = await coordinator.apply(DataSourceUpdate(changedAccounts: [accountA.id]))
        #expect(reloaded)
        #expect(selection.rows.count == 3)
    }
}
