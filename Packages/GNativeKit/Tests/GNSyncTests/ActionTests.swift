import Foundation
import GNCore
@testable import GNStore
@testable import GNSync
import Testing

@Suite struct ActionTests {
    private func synced(_ count: Int = 3, configure: (inout SyncConfig) -> Void = { _ in }) async throws -> Env {
        let env = try await Env(configure: configure)
        env.seed(count)
        await env.sync.syncNow()
        return env
    }

    @Test func anActionChangesTheStoreAtOnceAndReachesGmailInOneBatch() async throws {
        let env = try await synced()
        let operation = try #require(try await env.sync.archive(["t0", "t1"]))
        // Optimistic: the rows changed before any request left.
        #expect(try await env.labels(of: "m-t0").contains("INBOX") == false)
        #expect(env.gmail.with { $0.batchModifies.isEmpty })
        #expect(try await env.store.pendingOperations(accountID: env.id).map(\.id) == [operation.id])
        env.clock.advance(5)
        await env.sync.syncNow()
        let batches = env.gmail.with { $0.batchModifies }
        #expect(batches.count == 1)
        #expect(batches[0].contains("m-t0") && batches[0].contains("m-t1") && batches[0].contains("INBOX"))
        #expect(env.gmail.with { $0.messages["m-t0"]?.labels.contains("INBOX") } == false)
        #expect(try await env.store.operation(id: operation.id)?.status == .applied)
    }

    @Test func actionsInsideTheDelayWaitForIt() async throws {
        let env = try await synced()
        try await env.sync.archive(["t0"])
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.batchModifies.isEmpty })
    }

    @Test func aDefinitiveFailureRevertsAndEmitsTheErrorWithTheAccount() async throws {
        let env = try await synced()
        let operation = try #require(try await env.sync.trash(["t0"]))
        env.gmail.failNext("/messages/batchModify", status: 400)
        env.clock.advance(5)
        await env.sync.syncNow()
        #expect(try await env.labels(of: "m-t0").contains("INBOX"))
        #expect(try await env.labels(of: "m-t0").contains("TRASH") == false)
        #expect(try await env.store.operation(id: operation.id)?.status == .reverted)
        #expect(await env.log.wait { $0.contains { if case let .actionFailed(id, kind, _) = $0.kind { id == operation.id && kind == .trash } else { false } } })
        let failure = await env.log.events.first { if case .actionFailed = $0.kind { true } else { false } }
        #expect(failure?.accountID == env.id)
    }

    @Test func aTransientFailureKeepsTheActionQueuedAndRetriesIt() async throws {
        let env = try await synced()
        let operation = try #require(try await env.sync.markRead(["t0"]))
        env.gmail.failNext("/messages/batchModify", status: 503)
        env.clock.advance(5)
        await env.sync.syncNow()
        #expect(try await env.store.operation(id: operation.id)?.status == .pending)
        #expect(try await env.labels(of: "m-t0").contains("UNREAD") == false)
        await env.sync.syncNow()
        #expect(try await env.store.operation(id: operation.id)?.status == .applied)
    }

    @Test func offlineActionsWaitAndGoOutOnReconnect() async throws {
        let env = try await synced()
        try await env.sync.star(["t1"])
        env.clock.advance(5)
        env.gmail.with { $0.offline = true }
        await env.sync.syncNow()
        #expect(try await env.store.pendingOperations(accountID: env.id).count == 1)
        #expect(await env.log.statuses.contains(.offline(lastSync: env.clock.now.addingTimeInterval(-5))))
        env.gmail.with { $0.offline = false }
        await env.sync.syncNow()
        #expect(try await env.store.pendingOperations(accountID: env.id).isEmpty)
        #expect(env.gmail.with { $0.messages["m-t1"]?.labels.contains("STARRED") } == true)
    }

    @Test func undoBeforeTheUploadNeverTouchesTheNetwork() async throws {
        let env = try await synced()
        let operation = try #require(try await env.sync.archive(["t0"]))
        try await env.sync.undo(operationID: operation.id)
        #expect(try await env.labels(of: "m-t0").contains("INBOX"))
        env.clock.advance(5)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.batchModifies.isEmpty })
    }

    @Test func undoAfterTheUploadSendsTheInverse() async throws {
        let env = try await synced()
        try await env.sync.archive(["t0"])
        env.clock.advance(5)
        await env.sync.syncNow()
        let inverse = try #require(try await env.sync.undoLast())
        #expect(inverse.inverseOf != nil)
        #expect(try await env.labels(of: "m-t0").contains("INBOX"))
        env.clock.advance(5)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.batchModifies.count } == 2)
        #expect(env.gmail.with { $0.messages["m-t0"]?.labels.contains("INBOX") } == true)
    }

    @Test func aStaleRemoteStateDoesNotOverwriteAQueuedAction() async throws {
        let env = try await synced()
        try await env.sync.archive(["t0"])
        // Gmail reports activity on the same thread before the upload: the refetch must keep the queued archive.
        env.gmail.addMessage(thread: "t0", id: "m-t0-reply", labels: ["INBOX", "UNREAD"])
        await env.sync.syncNow()
        #expect(try await env.labels(of: "m-t0").contains("INBOX") == false)
        #expect(try await env.labels(of: "m-t0-reply").contains("INBOX") == true)
    }

    @Test func aLoginProblemKeepsTheActionsAndSaysSo() async throws {
        let env = try await synced()
        let operation = try #require(try await env.sync.archive(["t0"]))
        env.gmail.failNext("/messages/batchModify", status: 401, count: 5)
        env.clock.advance(5)
        await env.sync.syncNow()
        #expect(try await env.store.operation(id: operation.id)?.status == .pending)
        #expect(await env.log.statuses.contains(.loginExpired))
        #expect(try await env.labels(of: "m-t0").contains("INBOX") == false)
    }

    @Test func movingAThreadSwapsTheLabels() async throws {
        let env = try await synced()
        try await env.sync.move(["t2"], to: "Label_1")
        let labels = try await env.labels(of: "m-t2")
        #expect(labels.contains("Label_1") && !labels.contains("INBOX"))
    }
}

@Suite struct SnoozeTests {
    private func synced() async throws -> Env {
        let env = try await Env()
        env.seed(3)
        await env.sync.syncNow()
        return env
    }

    @Test func snoozingArchivesNowAndBringsTheThreadBackUnreadAtTheTime() async throws {
        let env = try await synced()
        let until = env.clock.now.addingTimeInterval(3_600)
        try await env.sync.snooze(["t0"], until: until)
        #expect(try await env.labels(of: "m-t0").contains("INBOX") == false)
        #expect(try await env.store.snooze(accountID: env.id, threadID: "t0")?.until == until)
        env.clock.advance(1_800)
        await env.sync.syncNow()
        #expect(try await env.labels(of: "m-t0").contains("INBOX") == false)
        env.clock.advance(1_801)
        await env.sync.syncNow()
        let labels = try await env.labels(of: "m-t0")
        #expect(labels.contains("INBOX") && labels.contains("UNREAD"))
        #expect(try await env.store.snooze(accountID: env.id, threadID: "t0") == nil)
        #expect(await env.log.wait { $0.contains { $0.kind == .snoozeWoke(threadIDs: ["t0"]) } })
        // Gmail ends up in step: archived at the start, back in the Inbox after the wake.
        env.clock.advance(5)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.messages["m-t0"]?.labels.contains("INBOX") } == true)
    }

    @Test func undoCancelsTheSnooze() async throws {
        let env = try await synced()
        let operation = try #require(try await env.sync.snooze(["t1"], until: env.clock.now.addingTimeInterval(600)))
        try await env.sync.undo(operationID: operation.id)
        #expect(try await env.store.snooze(accountID: env.id, threadID: "t1") == nil)
        #expect(try await env.labels(of: "m-t1").contains("INBOX"))
    }

    @Test func aNewMessageWakesTheThreadEarly() async throws {
        let env = try await synced()
        try await env.sync.snooze(["t2"], until: env.clock.now.addingTimeInterval(86_400))
        env.clock.advance(5)
        await env.sync.syncNow()
        env.gmail.addMessage(thread: "t2", id: "m-t2-new")
        await env.sync.syncNow()
        #expect(try await env.store.snooze(accountID: env.id, threadID: "t2") == nil)
        #expect(await env.log.wait { $0.contains { $0.kind == .snoozeWoke(threadIDs: ["t2"]) } })
    }

    @Test func aPastTimeIsRefused() async throws {
        let env = try await synced()
        await #expect(throws: SyncError.self) { try await env.sync.snooze(["t0"], until: env.clock.now.addingTimeInterval(-1)) }
        await #expect(throws: SyncError.self) { try await env.sync.snooze([], until: env.clock.now.addingTimeInterval(60)) }
    }

    @Test func unsnoozingReturnsTheThreadWithoutMarkingItUnread() async throws {
        let env = try await synced()
        try await env.sync.markRead(["t0"])
        try await env.sync.snooze(["t0"], until: env.clock.now.addingTimeInterval(600))
        try await env.sync.unsnooze(["t0"])
        let labels = try await env.labels(of: "m-t0")
        #expect(labels.contains("INBOX") && !labels.contains("UNREAD"))
        #expect(try await env.store.snooze(accountID: env.id, threadID: "t0") == nil)
    }

    @Test func aThreadDeletedOnTheServerLosesItsSnooze() async throws {
        let env = try await synced()
        try await env.sync.snooze(["t1"], until: env.clock.now.addingTimeInterval(600))
        env.gmail.deleteMessage("m-t1")
        env.clock.advance(5)
        await env.sync.syncNow()
        #expect(try await env.store.snooze(accountID: env.id, threadID: "t1") == nil)
    }
}
