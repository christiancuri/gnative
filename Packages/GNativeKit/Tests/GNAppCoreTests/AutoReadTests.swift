import Foundation
import GNAppCore
import GNCore
import Testing

/// SW-75 item 1: whatever opens a conversation marks it read by the "Mark as read" setting; restoring the route does not.
@MainActor
@Suite(.serialized) struct AutoReadTests {
    private let account = AccountID("acct-a")

    private func key(_ id: String) -> ThreadKey { ThreadKey(accountID: account, threadID: id) }

    private func row(_ id: String, unread: Bool = true) -> ThreadRow {
        ThreadRow(key: key(id), senderName: "Dana Test", subject: "Fictitious \(id)", date: Date(timeIntervalSince1970: 1_700_000_000), isUnread: unread)
    }

    private struct Rig {
        let selection: MailSelectionModel
        let controller: AutoReadController
        let marked: Marked
    }

    @MainActor final class Marked {
        var keys: [ThreadKey] = []
    }

    private func rig(policy: MarkReadPolicy, active: Bool = true, rows: [ThreadRow]) -> Rig {
        let selection = MailSelectionModel(accountIDs: [account], scope: .account(account), mailbox: .system(.inbox))
        selection.setRows(rows)
        let marked = Marked()
        let controller = AutoReadController(selection: selection, mark: { marked.keys += $0 }, sleep: { _ in try await Task.sleep(for: .milliseconds(20)) })
        controller.policy = policy
        controller.delay = 3
        controller.isAppActive = { active }
        selection.onFocusChange = { controller.focusChanged() }
        return Rig(selection: selection, controller: controller, marked: marked)
    }

    @Test func immediatelyMarksTheOpenedThreadWhateverTheWayItWasOpened() {
        let rig = rig(policy: .immediately, rows: [row("t1"), row("t2"), row("t3", unread: false)])
        rig.selection.selectOnly(key("t1"))
        rig.selection.moveFocus(by: 1)
        #expect(rig.marked.keys == [key("t1"), key("t2")])
        // An already read thread is left alone.
        rig.selection.selectOnly(key("t3"))
        #expect(rig.marked.keys.count == 2)
    }

    @Test func restoringTheRouteDoesNotMarkRead() {
        let rig = rig(policy: .immediately, rows: [row("t1")])
        rig.controller.isSuppressed = true
        rig.selection.selectOnly(key("t1"))
        rig.controller.isSuppressed = false
        #expect(rig.marked.keys.isEmpty)
    }

    @Test func manuallyNeverMarksAndOnlyInWindowNeedsTheAppInFront() {
        let manual = rig(policy: .manually, rows: [row("t1")])
        manual.selection.selectOnly(key("t1"))
        #expect(manual.marked.keys.isEmpty)
        let background = rig(policy: .onlyInWindow, active: false, rows: [row("t1")])
        background.selection.selectOnly(key("t1"))
        #expect(background.marked.keys.isEmpty)
        let front = rig(policy: .onlyInWindow, rows: [row("t1")])
        front.selection.selectOnly(key("t1"))
        #expect(front.marked.keys == [key("t1")])
    }

    @Test func afterADelayItMarksOnlyIfTheThreadIsStillOpen() async throws {
        let rig = rig(policy: .afterDelay, rows: [row("t1"), row("t2")])
        rig.selection.selectOnly(key("t1"))
        #expect(rig.marked.keys.isEmpty)
        rig.selection.selectOnly(key("t2"))
        for _ in 0..<100 where rig.marked.keys.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(80))
        #expect(rig.marked.keys == [key("t2")])
    }

    @Test func aSeveralThreadSelectionMarksNothing() {
        let rig = rig(policy: .immediately, rows: [row("t1"), row("t2")])
        rig.selection.selectOnly(key("t1"))
        rig.marked.keys = []
        rig.selection.toggle(key("t2"))
        #expect(rig.marked.keys.isEmpty)
    }

    @Test func openingFromANotificationMarksTheThreadRead() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test", inbox: 1)
        let accountB = try await harness.add("bob@example.test", inbox: 0)
        let source = await harness.services.makeDataSource()
        let selection = MailSelectionModel(accountIDs: [accountA.id, accountB.id], scope: .account(accountA.id), mailbox: .system(.inbox))
        let coordinator = WindowListCoordinator(selection: selection, dataSource: source) {
            ThreadQuery(scope: selection.scope, mailbox: selection.mailbox)
        }
        let marked = Marked()
        let controller = AutoReadController(selection: selection) { marked.keys += $0 }
        selection.onFocusChange = { controller.focusChanged() }

        harness.gmail("bob@example.test").addMessage(thread: "b-new", id: "m-b-new", subject: "Fictitious hello", from: "dana@example.test")
        try await Task.sleep(for: .milliseconds(250))
        let syncB = try #require(await harness.services.sync(for: accountB.id))
        await syncB.syncNow()
        #expect(await eventually { await harness.notifications.posted.count == 1 })
        let note = try #require(await harness.notifications.posted.first)
        let intent = try #require(await harness.services.handleNotificationResponse(action: "default", userInfo: note.payload.userInfo))
        await coordinator.apply(intent)
        #expect(marked.keys == [ThreadKey(accountID: accountB.id, threadID: "b-new")])
    }
}
