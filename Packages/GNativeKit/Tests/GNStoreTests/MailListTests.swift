import Foundation
import GNCore
@testable import GNStore
import Testing

@Suite("GNStore: threads, lists, counters")
struct MailListTests {
    @Test func threadSummaryIsDerivedFromItsMessages() async throws {
        let fixture = try await Fixture()
        let attachment = Attachment(partID: "1", attachmentID: "att", filename: "a.pdf", mimeType: "application/pdf", size: 10)
        try await fixture.store.upsertThread(
            accountID: fixture.accountA.id,
            threadID: "t1",
            historyID: 77,
            messages: [
                fixture.message("m1", thread: "t1", day: 1, labels: ["INBOX"], subject: "First", snippet: "one", from: "dan@example.test"),
                fixture.message("m2", thread: "t1", day: 3, labels: ["INBOX", "UNREAD"], subject: "Re: First", snippet: "two", attachments: [attachment]),
            ]
        )
        let thread = try #require(await fixture.store.thread(accountID: fixture.accountA.id, id: "t1"))
        #expect(thread.subject == "First")
        #expect(thread.snippet == "two")
        #expect(thread.messageCount == 2)
        #expect(thread.unreadCount == 1)
        #expect(thread.hasAttachments)
        #expect(thread.historyID == 77)
        #expect(thread.firstDate == Fixture.day(1) && thread.lastDate == Fixture.day(3))
        #expect(thread.participants.map(\.email) == ["dan@example.test", "carol@example.test"])
        #expect(thread.labelIDs == ["INBOX", "UNREAD"])
        let messages = try await fixture.store.messages(accountID: fixture.accountA.id, threadID: "t1")
        #expect(messages.map(\.id) == ["m1", "m2"])
        #expect(messages[1].attachments == [attachment])
        #expect(messages[1].isUnread && !messages[0].isUnread)
    }

    @Test func replacingAThreadDropsMessagesItNoLongerHas() async throws {
        let fixture = try await Fixture()
        try await fixture.store.upsertThread(
            accountID: fixture.accountA.id, threadID: "t1",
            messages: [fixture.message("m1", thread: "t1", day: 1), fixture.message("m2", thread: "t1", day: 2)]
        )
        try await fixture.store.upsertThread(accountID: fixture.accountA.id, threadID: "t1", messages: [fixture.message("m2", thread: "t1", day: 2)])
        #expect(try await fixture.store.messageIDs(accountID: fixture.accountA.id, threadID: "t1") == ["m2"])
        try await fixture.store.deleteMessages(accountID: fixture.accountA.id, messageIDs: ["m2"])
        #expect(try await fixture.store.thread(accountID: fixture.accountA.id, id: "t1") == nil)
    }

    @Test func mailboxPagesAreOrderedAndKeysetPaginated() async throws {
        let fixture = try await Fixture()
        for index in 1...7 { try await fixture.put("m\(index)", day: Double(index)) }
        try await fixture.put("archived", day: 100, labels: [])
        let inbox = Mailbox.label(fixture.accountA.id, "INBOX")
        let first = try await fixture.store.threads(in: inbox, limit: 3)
        #expect(first.threads.map(\.id) == ["t-m7", "t-m6", "t-m5"])
        let second = try await fixture.store.threads(in: inbox, limit: 3, after: first.nextCursor)
        #expect(second.threads.map(\.id) == ["t-m4", "t-m3", "t-m2"])
        let last = try await fixture.store.threads(in: inbox, limit: 3, after: second.nextCursor)
        #expect(last.threads.map(\.id) == ["t-m1"])
        #expect(last.nextCursor == nil)
        let all = try await fixture.store.threads(in: .allMail(fixture.accountA.id), limit: 50)
        #expect(all.threads.first?.id == "t-archived" && all.threads.count == 8)
    }

    @Test func sameDateThreadsPaginateWithoutLossOrRepeats() async throws {
        let fixture = try await Fixture()
        for index in 1...5 { try await fixture.put("s\(index)", day: 5) }
        let inbox = Mailbox.label(fixture.accountA.id, "INBOX")
        var seen: [String] = []
        var cursor: MailboxCursor?
        repeat {
            let page = try await fixture.store.threads(in: inbox, limit: 2, after: cursor)
            seen += page.threads.map(\.id)
            cursor = page.nextCursor
        } while cursor != nil
        #expect(Set(seen).count == 5 && seen.count == 5)
    }

    @Test func unifiedMailboxMergesAccountsNewestFirst() async throws {
        let fixture = try await Fixture()
        try await fixture.put("a1", day: 1)
        try await fixture.put("b1", account: fixture.accountB.id, day: 2)
        try await fixture.put("a2", day: 3)
        try await fixture.put("b-sent", account: fixture.accountB.id, day: 9, labels: ["SENT"])
        let both = [fixture.accountA.id, fixture.accountB.id]
        let page = try await fixture.store.threads(in: .unified(accounts: both, labelID: "INBOX"), limit: 10)
        #expect(page.threads.map(\.id) == ["t-a2", "t-b1", "t-a1"])
        #expect(page.threads.map(\.accountID) == [fixture.accountA.id, fixture.accountB.id, fixture.accountA.id])
        let onlyB = try await fixture.store.threads(in: .unified(accounts: [fixture.accountB.id], labelID: "INBOX"), limit: 10)
        #expect(onlyB.threads.map(\.id) == ["t-b1"])
        #expect(try await fixture.store.threads(in: .unified(accounts: [], labelID: "INBOX")).threads.isEmpty)
    }

    @Test func sameThreadIDInTwoAccountsStaysSeparate() async throws {
        let fixture = try await Fixture()
        for account in [fixture.accountA.id, fixture.accountB.id] {
            try await fixture.store.upsertThread(
                accountID: account, threadID: "shared", messages: [fixture.message("same-id", thread: "shared", account: account, day: 1)]
            )
        }
        try await fixture.store.deleteThread(accountID: fixture.accountA.id, threadID: "shared")
        #expect(try await fixture.store.thread(accountID: fixture.accountA.id, id: "shared") == nil)
        #expect(try await fixture.store.thread(accountID: fixture.accountB.id, id: "shared") != nil)
    }

    @Test func unreadCountersFollowLabelChanges() async throws {
        let fixture = try await Fixture()
        try await fixture.put("u1", day: 1, labels: ["INBOX", "UNREAD"])
        try await fixture.put("u2", day: 2, labels: ["INBOX", "UNREAD"])
        try await fixture.put("r1", day: 3, labels: ["INBOX"])
        try await fixture.put("bu", account: fixture.accountB.id, day: 4, labels: ["INBOX", "UNREAD"])
        let store = fixture.store
        #expect(try await store.unreadCounts(accountID: fixture.accountA.id)["INBOX"] == 2)
        #expect(try await store.unreadCount(accounts: [fixture.accountA.id, fixture.accountB.id], labelID: "INBOX") == 3)
        #expect(try await store.unreadCountsByAccount(labelID: "INBOX") == [fixture.accountA.id: 2, fixture.accountB.id: 1])
        try await store.modifyLabels(accountID: fixture.accountA.id, messageIDs: ["u1"], add: [], remove: ["UNREAD"])
        #expect(try await store.unreadCounts(accountID: fixture.accountA.id)["INBOX"] == 1)
        try await store.modifyLabels(accountID: fixture.accountA.id, messageIDs: ["u2"], add: [], remove: ["INBOX"])
        #expect(try await store.unreadCounts(accountID: fixture.accountA.id)["INBOX"] == nil)
        #expect(try await store.unreadCounts(accountID: fixture.accountB.id)["INBOX"] == 1)
    }

    @Test func modifyLabelsReportsOnlyEffectiveChanges() async throws {
        let fixture = try await Fixture()
        try await fixture.put("m1", day: 1, labels: ["INBOX"])
        let changes = try await fixture.store.modifyLabels(
            accountID: fixture.accountA.id, messageIDs: ["m1", "missing"], add: ["INBOX", "STARRED"], remove: ["UNREAD"]
        )
        #expect(changes == [OperationChange(messageID: "m1", add: ["STARRED"], remove: [])])
    }

    @Test func messagesCanBeFoundByRFCMessageID() async throws {
        let fixture = try await Fixture()
        var message = fixture.message("m1", thread: "t1", day: 1)
        message.rfcMessageID = "<abc@example.test>"
        try await fixture.store.upsert(messages: [message])
        #expect(try await fixture.store.message(accountID: fixture.accountA.id, rfcMessageID: "<abc@example.test>")?.id == "m1")
        #expect(try await fixture.store.message(accountID: fixture.accountB.id, rfcMessageID: "<abc@example.test>") == nil)
    }
}

@Suite("GNStore: observation")
struct ObservationTests {
    @Test func listEmitsWhenItsOwnAccountChanges() async throws {
        let fixture = try await Fixture()
        let emissions = await collect(fixture.store.observeThreads(in: .label(fixture.accountA.id, "INBOX")))
        #expect(await emissions.waitFor(count: 1))
        try await fixture.put("a1", day: 1)
        #expect(await emissions.waitFor(count: 2))
        let values = await emissions.values
        #expect(values.first?.isEmpty == true)
        #expect(values.last?.map(\.id) == ["t-a1"])
        await emissions.stop()
    }

    @Test func changeOnlyInAccountBDoesNotEmitForAccountAList() async throws {
        let fixture = try await Fixture()
        try await fixture.put("a1", day: 1)
        let emissions = await collect(fixture.store.observeThreads(in: .label(fixture.accountA.id, "INBOX")))
        #expect(await emissions.waitFor(count: 1))
        try await fixture.put("b1", account: fixture.accountB.id, day: 2)
        try await fixture.put("b2", account: fixture.accountB.id, day: 3, labels: ["INBOX", "UNREAD"])
        try await fixture.store.modifyLabels(accountID: fixture.accountB.id, messageIDs: ["b1"], add: ["STARRED"], remove: [])
        // A later change of A proves the observation was alive and that B's changes produced nothing in between.
        try await fixture.put("a2", day: 4)
        #expect(await emissions.waitFor(count: 2))
        try? await Task.sleep(for: .milliseconds(200))
        let values = await emissions.values
        #expect(values.count == 2)
        #expect(values[0].map(\.id) == ["t-a1"])
        #expect(values[1].map(\.id) == ["t-a2", "t-a1"])
        await emissions.stop()
    }

    @Test func unreadCountObservationIsolatesAccounts() async throws {
        let fixture = try await Fixture()
        let emissions = await collect(fixture.store.observeUnreadCounts(accountID: fixture.accountA.id))
        #expect(await emissions.waitFor(count: 1))
        try await fixture.put("b1", account: fixture.accountB.id, day: 1, labels: ["INBOX", "UNREAD"])
        try await fixture.put("a1", day: 2, labels: ["INBOX", "UNREAD"])
        #expect(await emissions.waitFor(count: 2))
        try? await Task.sleep(for: .milliseconds(200))
        let values = await emissions.values
        #expect(values.count == 2)
        #expect(values[1]["INBOX"] == 1)
        await emissions.stop()
    }

    @Test func unifiedListEmitsForAnyOfItsAccounts() async throws {
        let fixture = try await Fixture()
        let both = [fixture.accountA.id, fixture.accountB.id]
        let emissions = await collect(fixture.store.observeThreads(in: .unified(accounts: both, labelID: "INBOX")))
        #expect(await emissions.waitFor(count: 1))
        try await fixture.put("b1", account: fixture.accountB.id, day: 1)
        #expect(await emissions.waitFor(count: 2))
        await emissions.stop()
    }
}
