import Foundation
import GNCore
@testable import GNStore
@testable import GNSync
import Testing

@Suite struct InitialSyncTests {
    @Test func theFirstSyncDownloadsOnePageOfTheInboxAndRemembersTheHistoryID() async throws {
        let env = try await Env()
        env.seed(120)
        #expect(await env.sync.syncNow())
        #expect(try await env.inbox().count == 50)
        let state = try #require(try await env.store.syncState(accountID: env.id))
        #expect(state.historyID != nil)
        #expect(try await env.store.labels(accountID: env.id).contains { $0.id == "Label_1" && $0.kind == .user })
        let page = try #require(try await env.store.mailboxPage(accountID: env.id, labelID: "INBOX"))
        #expect(page.nextPageToken != nil)
    }

    @Test func loadMoreFetchesTheNextPagesUntilTheMailboxEnds() async throws {
        let env = try await Env()
        env.seed(120)
        await env.sync.syncNow()
        let second = try await env.sync.loadMore(mailbox: "INBOX")
        #expect(second.threadIDs.count == 50 && second.hasMore)
        let third = try await env.sync.loadMore(mailbox: "INBOX")
        #expect(third.threadIDs.count == 20 && !third.hasMore)
        #expect(try await env.inbox().count == 120)
        let calls = env.gmail.with { $0.threadListCalls }
        let done = try await env.sync.loadMore(mailbox: "INBOX")
        #expect(done.threadIDs.isEmpty && !done.hasMore)
        #expect(env.gmail.with { $0.threadListCalls } == calls)
    }

    @Test func aMailboxNeverOpenedLoadsItsFirstPageOnDemand() async throws {
        let env = try await Env()
        env.seed(3)
        env.gmail.addMessage(thread: "s1", labels: ["SENT"])
        await env.sync.syncNow()
        #expect(try await env.store.thread(accountID: env.id, id: "s1") == nil)
        let page = try await env.sync.loadMore(mailbox: "SENT")
        #expect(page.threadIDs == ["s1"] && !page.hasMore)
        #expect(try await env.store.thread(accountID: env.id, id: "s1") != nil)
    }

    @Test func progressReportsDoneOfTotalAndEveryEventCarriesTheAccount() async throws {
        let env = try await Env()
        env.seed(12)
        await env.sync.syncNow()
        #expect(await env.log.wait { events in events.contains { $0.kind == .progress(done: 12, total: 12) } })
        let events = await env.log.events
        #expect(!events.isEmpty)
        #expect(await env.log.accountIDs == [env.id])
        #expect(await env.log.statuses.first == .syncing)
        #expect(await env.log.statuses.last == .idle(lastSync: env.clock.now))
    }

    @Test func contactsAndLabelsArriveInTheSameRound() async throws {
        let env = try await Env()
        env.seed(1)
        await env.sync.syncNow()
        let hits = try await env.store.suggestions(accountID: env.id, prefix: "dana")
        #expect(hits.map(\.email).contains("dana@example.test"))
        #expect(try await env.store.contactSyncToken(accountID: env.id, source: .contacts) == "sync-1")
        #expect(await env.log.wait { $0.contains { $0.kind == .contactsChanged } })
    }

    @Test func aPeopleFailureDoesNotFailTheCycle() async throws {
        let env = try await Env()
        env.seed(2)
        env.gmail.with { $0.peopleStatus = 403 }
        #expect(await env.sync.syncNow())
        #expect(try await env.inbox().count == 2)
    }

    @Test func anIdleCycleDownloadsNothing() async throws {
        let env = try await Env()
        env.seed(5)
        await env.sync.syncNow()
        let gets = env.gmail.with { $0.threadGetCalls }
        #expect(await env.sync.syncNow())
        #expect(env.gmail.with { $0.threadGetCalls } == gets)
    }
}

@Suite struct IncrementalSyncTests {
    @Test func aNewMessageArrivesThroughHistoryAndIsAnnounced() async throws {
        let env = try await Env()
        env.seed(3)
        await env.sync.syncNow()
        let before = try #require(try await env.store.syncState(accountID: env.id)?.historyID)
        env.gmail.addMessage(thread: "fresh", id: "m-fresh", subject: "Lunch plans", from: "erin@example.test")
        await env.sync.syncNow()
        #expect(try await env.store.thread(accountID: env.id, id: "fresh") != nil)
        let after = try #require(try await env.store.syncState(accountID: env.id)?.historyID)
        #expect(after > before)
        #expect(await env.log.wait { !$0.isEmpty && $0.contains { if case .newMessages = $0.kind { true } else { false } } })
        let announced = await env.log.newMessages
        #expect(announced.map(\.messageID) == ["m-fresh"])
        #expect(announced.first?.senderEmail == "erin@example.test")
    }

    @Test func theFirstSyncDoesNotAnnounceExistingMail() async throws {
        let env = try await Env()
        env.seed(4)
        await env.sync.syncNow()
        #expect(await env.log.newMessages.isEmpty)
    }

    @Test func aReadInAnotherClientUpdatesTheLocalLabels() async throws {
        let env = try await Env()
        env.seed(2)
        await env.sync.syncNow()
        env.gmail.changeLabels("m-t0", remove: ["UNREAD"])
        await env.sync.syncNow()
        #expect(try await env.labels(of: "m-t0").contains("UNREAD") == false)
        #expect(try await env.labels(of: "m-t1").contains("UNREAD"))
        #expect(await env.log.changedThreads.contains("t0"))
    }

    @Test func aDeletionRemovesTheMessageAndItsThread() async throws {
        let env = try await Env()
        env.seed(2)
        await env.sync.syncNow()
        env.gmail.deleteMessage("m-t1")
        await env.sync.syncNow()
        #expect(try await env.store.thread(accountID: env.id, id: "t1") == nil)
        #expect(try await env.store.thread(accountID: env.id, id: "t0") != nil)
    }

    @Test func aReplyRefreshesTheWholeThread() async throws {
        let env = try await Env()
        env.seed(1)
        await env.sync.syncNow()
        env.gmail.addMessage(thread: "t0", id: "m-reply", from: "erin@example.test")
        await env.sync.syncNow()
        #expect(try await env.store.messageIDs(accountID: env.id, threadID: "t0").count == 2)
    }

    @Test func anExpiredHistoryResyncsTheVisibleMailboxes() async throws {
        let env = try await Env()
        env.seed(4)
        await env.sync.syncNow()
        // Archived elsewhere with no history record, and a new thread, while the id has expired.
        env.gmail.silentlyChangeLabels("m-t1", remove: ["INBOX"])
        env.gmail.addMessage(thread: "late", id: "m-late")
        env.gmail.with { $0.historyExpired = true }
        #expect(await env.sync.syncNow())
        let ids = Set(try await env.inbox().map(\.id))
        #expect(ids == ["t0", "t2", "t3", "late"])
        let state = try #require(try await env.store.syncState(accountID: env.id)?.historyID)
        #expect(state >= 1_000)
        env.gmail.with { $0.historyExpired = false }
        let calls = env.gmail.with { $0.historyCalls }
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.historyCalls } == calls + 1)
    }

    @Test func aResyncOnlyTouchesMailboxesTheUserOpened() async throws {
        let env = try await Env()
        env.seed(2)
        env.gmail.addMessage(thread: "s1", labels: ["SENT"])
        await env.sync.syncNow()
        env.gmail.with { $0.historyExpired = true }
        await env.sync.syncNow()
        #expect(try await env.store.thread(accountID: env.id, id: "s1") == nil)
    }
}
