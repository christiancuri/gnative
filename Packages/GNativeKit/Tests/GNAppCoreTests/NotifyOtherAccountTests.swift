import Foundation
import GNAppCore
import GNCore
import GNStore
import Testing

/// P10-01: the two-accounts bug. Account A is selected; mail arrives in B. B's data must not touch A's list, the notification must name B,
/// and clicking it must land on B's thread, never on the unified box or on A.
@Suite(.serialized) struct NotifyOtherAccountTests {
    @MainActor
    @Test func mailInBDoesNotUpdateAListNotifiesWithBAndTheClickOpensBThread() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test", inbox: 3)
        let accountB = try await harness.add("bob@example.test", inbox: 2)
        let source = await harness.services.makeDataSource()
        let log = UpdateLog(source.updates())
        let inboxA = ThreadQuery(scope: .account(accountA.id), mailbox: .system(.inbox))
        let before = await source.threads(for: inboxA)
        #expect(before.count == 3)
        #expect(before.allSatisfy { $0.key.accountID == accountA.id })
        await log.clear()

        harness.gmail("bob@example.test").addMessage(thread: "b-new", id: "m-b-new", subject: "Fictitious hello", from: "dana@example.test")
        let syncB = try #require(await harness.services.sync(for: accountB.id))
        await syncB.syncNow()
        #expect(await eventually { await harness.notifications.posted.count == 1 })

        // 1. Only B moved: no update names A, so A's list is never reloaded for this.
        let updates = await log.settled()
        #expect(!updates.isEmpty)
        #expect(updates.allSatisfy { $0.changedAccounts == [accountB.id] })
        #expect(await source.threads(for: inboxA) == before)

        // 2. The notification names B.
        let note = try #require(await harness.notifications.posted.first)
        #expect(note.payload.accountID == accountB.id)
        #expect(note.payload.threadID == "b-new")
        #expect(note.payload.userInfo["accountId"] == accountB.id.rawValue)

        // 3. The click gives B's Inbox thread.
        let intent = try #require(await harness.services.handleNotificationResponse(action: "default", userInfo: note.payload.userInfo))
        #expect(intent == NavigationIntent(account: accountB.id, mailbox: .system(.inbox), thread: "b-new"))

        // 4. Applied to the selection: the scope switches to B and the thread is selected.
        let selection = MailSelectionModel(accountIDs: [accountA.id, accountB.id], scope: .account(accountA.id), mailbox: .system(.inbox))
        await selection.apply(intent) { await source.threads(for: $0) }
        #expect(selection.scope == .account(accountB.id))
        #expect(selection.mailbox == .system(.inbox))
        #expect(selection.selected == [ThreadKey(accountID: accountB.id, threadID: "b-new")])
        #expect(selection.rows.allSatisfy { $0.key.accountID == accountB.id })
    }

    @Test func theUnifiedBoxReceivesBothAccounts() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test", inbox: 2)
        let accountB = try await harness.add("bob@example.test", inbox: 2)
        let source = await harness.services.makeDataSource()
        let rows = await source.threads(for: ThreadQuery(scope: .all, mailbox: .system(.inbox)))
        #expect(Set(rows.map(\.key.accountID)) == [accountA.id, accountB.id])
        #expect(rows.count == 4)
    }

    @Test func theRouterNeverProducesAUnifiedViewAndDropsUnknownAccounts() {
        let router = NotificationRouter()
        let known: Set<AccountID> = [AccountID("a"), AccountID("b")]
        let info: [AnyHashable: Any] = ["accountId": "b", "mailbox": "INBOX", "threadId": "t1"]
        #expect(router.intent(userInfo: info, knownAccounts: known)?.account == AccountID("b"))
        #expect(router.intent(userInfo: ["accountId": "gone", "mailbox": "INBOX", "threadId": "t1"], knownAccounts: known) == nil)
        #expect(router.intent(userInfo: ["mailbox": "INBOX", "threadId": "t1"], knownAccounts: known) == nil)
        #expect(router.intent(userInfo: ["accountId": "", "mailbox": "INBOX", "threadId": "t1"], knownAccounts: known) == nil)
        let label = router.intent(userInfo: ["accountId": "a", "mailbox": "Label_9", "threadId": "t"], knownAccounts: known)
        #expect(label?.mailbox == .label(AccountID("a"), "Label_9"))
    }
}
