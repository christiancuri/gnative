import Foundation
import GNAppCore
import GNCore
import GNStore
import GNSync
import Testing

@Suite(.serialized) struct ActionsAndNotificationsTests {
    private func inbox(_ source: LiveMainWindowDataSource, _ account: AccountID) async -> [ThreadRow] {
        await source.threads(for: ThreadQuery(scope: .account(account), mailbox: .system(.inbox)))
    }

    @Test func archiveReturnsAnUndoTokenAndUndoBringsTheThreadBack() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 3)
        let source = await harness.services.makeDataSource()
        let key = ThreadKey(accountID: account.id, threadID: "a0")
        let token = try #require(await source.performUndoable(.archive, on: [key]))
        #expect(await inbox(source, account.id).map(\.key).contains(key) == false)
        await source.undo(token)
        #expect(await inbox(source, account.id).map(\.key).contains(key))
    }

    @Test func readStarAndTrashGoThroughTheJournalPerAccount() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test", inbox: 2)
        let accountB = try await harness.add("bob@example.test", inbox: 2)
        let source = await harness.services.makeDataSource()
        let keyA = ThreadKey(accountID: accountA.id, threadID: "a0")
        let keyB = ThreadKey(accountID: accountB.id, threadID: "b0")
        await source.perform(.markRead, on: [keyA, keyB])
        await source.perform(.star, on: [keyA])
        await source.perform(.trash, on: [keyB])
        let rowsA = await inbox(source, accountA.id)
        #expect(rowsA.first { $0.key == keyA }?.isUnread == false)
        #expect(rowsA.first { $0.key == keyA }?.isStarred == true)
        #expect(await inbox(source, accountB.id).map(\.key).contains(keyB) == false)
        await source.undoLast()
        #expect(await inbox(source, accountB.id).map(\.key).contains(keyB))
    }

    @Test func pinAndUnpinUndoThroughTheToken() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 1)
        let source = await harness.services.makeDataSource()
        let key = ThreadKey(accountID: account.id, threadID: "a0")
        let token = try #require(await source.performUndoable(.pin, on: [key]))
        #expect(await inbox(source, account.id).first?.isPinned == true)
        await source.undo(token)
        #expect(await inbox(source, account.id).first?.isPinned == false)
        #expect(await source.performUndoable(.unpin, on: [key]) == nil)
    }

    @Test func snoozeMovesTheThreadToSnoozed() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 2)
        let source = await harness.services.makeDataSource()
        let key = ThreadKey(accountID: account.id, threadID: "a0")
        await source.perform(.snooze(until: Date().addingTimeInterval(3_600)), on: [key])
        #expect(await inbox(source, account.id).map(\.key).contains(key) == false)
        let snoozed = await source.threads(for: ThreadQuery(scope: .all, mailbox: .system(.snoozed)))
        #expect(snoozed.map(\.key) == [key])
        #expect(snoozed.first?.snoozedUntil != nil)
    }

    @Test func aNotificationWithdrawsWhenTheMessageIsReadElsewhere() async throws {
        let harness = try Harness()
        let account = try await harness.add("alice@example.test", inbox: 1)
        let gmail = harness.gmail("alice@example.test")
        gmail.addMessage(thread: "new", id: "m-new")
        await #expect(throws: Never.self) { _ = await harness.services.sync(for: account.id)?.syncNow() }
        #expect(await eventually { await harness.notifications.posted.count == 1 })
        gmail.changeLabels("m-new", remove: ["UNREAD"])
        _ = await harness.services.sync(for: account.id)?.syncNow()
        #expect(await eventually { await harness.notifications.removed.contains("\(account.id.rawValue)|m-new") })
    }

    @Test func theNotificationPreferenceOfOneAccountSilencesOnlyThatAccount() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test", inbox: 1)
        let accountB = try await harness.add("bob@example.test", inbox: 1)
        harness.preferences.setNotificationsEnabled(false, for: accountA.id)
        harness.gmail("alice@example.test").addMessage(thread: "silent", id: "m-silent")
        harness.gmail("bob@example.test").addMessage(thread: "loud", id: "m-loud")
        _ = await harness.services.sync(for: accountA.id)?.syncNow()
        _ = await harness.services.sync(for: accountB.id)?.syncNow()
        #expect(await eventually { await harness.notifications.posted.count == 1 })
        try? await Task.sleep(for: .milliseconds(150))
        let posted = await harness.notifications.posted
        #expect(posted.map(\.payload.accountID) == [accountB.id])
    }

    @Test func archiveFromTheNotificationActsOnThatAccountsThreadAndCopyCodeCopies() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test", inbox: 1)
        let accountB = try await harness.add("bob@example.test", inbox: 1)
        let gmail = harness.gmail("bob@example.test")
        gmail.addMessage(thread: "code", id: "m-code", subject: "Your verification code", body: "Your verification code is 482913")
        _ = await harness.services.sync(for: accountB.id)?.syncNow()
        #expect(await eventually { await harness.notifications.posted.count == 1 })
        let note = try #require(await harness.notifications.posted.first)
        #expect(note.hasCode)
        _ = await harness.services.handleNotificationResponse(action: NotificationAction.copyCode, userInfo: note.payload.userInfo)
        #expect(await harness.pasteboard.copied == ["482913"])
        let result = await harness.services.handleNotificationResponse(action: NotificationAction.archive, userInfo: note.payload.userInfo)
        #expect(result == nil)
        let source = await harness.services.makeDataSource()
        let rowsB = await source.threads(for: ThreadQuery(scope: .account(accountB.id), mailbox: .system(.inbox)))
        #expect(rowsB.map(\.key.threadID) == ["b0"])
        #expect(await source.threads(for: ThreadQuery(scope: .account(accountA.id), mailbox: .system(.inbox))).count == 1)
    }

    @Test func copyCodeFromTheNotificationMarksTheThreadRead() async throws {
        let harness = try Harness()
        let account = try await harness.add("bob@example.test", inbox: 0)
        harness.gmail("bob@example.test").addMessage(thread: "code", id: "m-code", subject: "Your verification code", body: "Your verification code is 482913")
        _ = await harness.services.sync(for: account.id)?.syncNow()
        #expect(await eventually { await harness.notifications.posted.count == 1 })
        #expect(await harness.services.unreadSummary().total == 1)
        let note = try #require(await harness.notifications.posted.first)
        _ = await harness.services.handleNotificationResponse(action: NotificationAction.copyCode, userInfo: note.payload.userInfo)
        #expect(await harness.pasteboard.copied == ["482913"])
        #expect(await harness.services.unreadSummary().total == 0)
    }

    @Test func theBadgeCountsUnreadInboxThreadsInTotalAndPerAccount() async throws {
        let harness = try Harness()
        let accountA = try await harness.add("alice@example.test", inbox: 3)
        let accountB = try await harness.add("bob@example.test", inbox: 2)
        let summary = await harness.services.unreadSummary()
        #expect(summary.perAccount == [accountA.id: 3, accountB.id: 2])
        #expect(summary.total == 5)
        let source = await harness.services.makeDataSource()
        await source.perform(.markRead, on: [ThreadKey(accountID: accountA.id, threadID: "a0")])
        #expect(await harness.services.unreadSummary().total == 4)
        let items = await source.mailboxes()
        let counts = items.first { $0.mailbox == .inbox }?.counts
        #expect(counts?.first { $0.accountID == accountA.id }?.count == 2)
        #expect(counts?.first { $0.accountID == accountB.id }?.count == 2)
    }
}
