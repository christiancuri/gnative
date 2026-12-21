import Foundation
import GNCore
@testable import GNStore
import Testing

@Suite("GNStore: journal and undo")
struct JournalTests {
    private func labels(_ fixture: Fixture, _ id: String) async throws -> [String] {
        try await fixture.store.message(accountID: fixture.accountA.id, id: id)?.labelIDs ?? []
    }

    private func archive(_ fixture: Fixture, _ ids: [String]) async throws -> MailOperation {
        let changes = ids.map { OperationChange(messageID: $0, remove: ["INBOX"]) }
        return try #require(await fixture.store.record(accountID: fixture.accountA.id, kind: .archive, changes: changes))
    }

    @Test func recordingAppliesLocallyAndStoresEffectiveDeltas() async throws {
        let fixture = try await Fixture()
        try await fixture.put("m1", day: 1)
        try await fixture.put("m2", day: 2, labels: [])
        let operation = try await archive(fixture, ["m1", "m2"])
        #expect(operation.status == .pending)
        #expect(operation.changes == [OperationChange(messageID: "m1", remove: ["INBOX"])])
        #expect(try await labels(fixture, "m1").isEmpty)
        #expect(try await fixture.store.threads(in: .label(fixture.accountA.id, "INBOX")).threads.isEmpty)
        let again = [OperationChange(messageID: "m1", remove: ["INBOX"])]
        #expect(try await fixture.store.record(accountID: fixture.accountA.id, kind: .archive, changes: again) == nil)
    }

    @Test func undoingAPendingEntryCancelsItAndRestoresLabels() async throws {
        let fixture = try await Fixture()
        try await fixture.put("m1", day: 1, labels: ["INBOX", "UNREAD"])
        let operation = try await archive(fixture, ["m1"])
        let undone = try #require(await fixture.store.undo(operationID: operation.id))
        #expect(undone.status == .cancelled && undone.isUndone)
        #expect(try await labels(fixture, "m1") == ["INBOX", "UNREAD"])
        #expect(try await fixture.store.pendingOperations().isEmpty)
        #expect(try await fixture.store.unreadCounts(accountID: fixture.accountA.id)["INBOX"] == 1)
    }

    @Test func undoingASentEntryQueuesTheExactInverse() async throws {
        let fixture = try await Fixture()
        try await fixture.put("m1", day: 1, labels: ["INBOX"])
        try await fixture.put("m2", day: 2, labels: ["INBOX", "UNREAD"])
        let operation = try await archive(fixture, ["m1", "m2"])
        try await fixture.store.markInFlight(operationID: operation.id)
        try await fixture.store.markApplied(operationID: operation.id)
        // The user also starred m1 meanwhile: the inverse must not touch it.
        try await fixture.store.modifyLabels(accountID: fixture.accountA.id, messageIDs: ["m1"], add: ["STARRED"], remove: [])
        let inverse = try #require(await fixture.store.undo(operationID: operation.id))
        #expect(inverse.inverseOf == operation.id && inverse.status == .pending)
        #expect(inverse.changes.map(\.add) == [["INBOX"], ["INBOX"]])
        #expect(try await labels(fixture, "m1") == ["INBOX", "STARRED"])
        #expect(try await labels(fixture, "m2") == ["INBOX", "UNREAD"])
        #expect(try await fixture.store.operation(id: operation.id)?.isUndone == true)
        await #expect(throws: StoreError.invalidState("operation \(operation.id) cannot be undone")) {
            try await fixture.store.undo(operationID: operation.id)
        }
    }

    @Test func latestUndoableSkipsUndoneAndInverseEntries() async throws {
        let fixture = try await Fixture()
        try await fixture.put("m1", day: 1)
        try await fixture.put("m2", day: 2)
        let first = try await archive(fixture, ["m1"])
        let second = try await archive(fixture, ["m2"])
        #expect(try await fixture.store.latestUndoableOperation(accountID: fixture.accountA.id)?.id == second.id)
        _ = try await fixture.store.undo(operationID: second.id)
        #expect(try await fixture.store.latestUndoableOperation(accountID: fixture.accountA.id)?.id == first.id)
        #expect(try await fixture.store.latestUndoableOperation(accountID: fixture.accountB.id) == nil)
    }

    @Test func failuresRetryThenGiveUpAndRevert() async throws {
        let fixture = try await Fixture()
        try await fixture.put("m1", day: 1)
        let operation = try await archive(fixture, ["m1"])
        try await fixture.store.markInFlight(operationID: operation.id)
        try await fixture.store.markFailed(operationID: operation.id, error: "503", giveUp: false)
        var current = try #require(await fixture.store.operation(id: operation.id))
        #expect(current.status == .pending && current.attempts == 1 && current.lastError == "503")
        #expect(try await labels(fixture, "m1").isEmpty)
        try await fixture.store.markFailed(operationID: operation.id, error: "404", giveUp: true)
        current = try #require(await fixture.store.operation(id: operation.id))
        #expect(current.status == .reverted)
        #expect(try await labels(fixture, "m1") == ["INBOX"])
    }

    @Test func crashRecoveryRequeuesInFlightAndPruneKeepsOpenEntries() async throws {
        let fixture = try await Fixture()
        try await fixture.put("m1", day: 1)
        try await fixture.put("m2", day: 2)
        let first = try await archive(fixture, ["m1"])
        let second = try await archive(fixture, ["m2"])
        try await fixture.store.markInFlight(operationID: first.id)
        try await fixture.store.recoverInFlightOperations()
        #expect(try await fixture.store.pendingOperations().map(\.id) == [first.id, second.id])
        try await fixture.store.markApplied(operationID: first.id)
        #expect(try await fixture.store.pruneJournal(before: Date().addingTimeInterval(60)) == 1)
        #expect(try await fixture.store.operation(id: first.id) == nil)
        #expect(try await fixture.store.operation(id: second.id) != nil)
    }

    @Test func journalIsIsolatedPerAccount() async throws {
        let fixture = try await Fixture()
        try await fixture.put("a1", day: 1)
        try await fixture.put("b1", account: fixture.accountB.id, day: 1)
        _ = try await archive(fixture, ["a1"])
        _ = try await fixture.store.record(
            accountID: fixture.accountB.id, kind: .markRead, changes: [OperationChange(messageID: "a1", add: ["STARRED"])]
        )
        // B's journal cannot reach A's message ids.
        #expect(try await labels(fixture, "a1").isEmpty)
        #expect(try await fixture.store.pendingOperations(accountID: fixture.accountB.id).isEmpty)
        #expect(try await fixture.store.pendingOperations(accountID: fixture.accountA.id).count == 1)
    }
}

@Suite("GNStore: drafts, outbox, scheduled")
struct OutboxTests {
    private func send(_ fixture: Fixture, sendAt: Double, draft: String = "d1") -> OutboxSend {
        OutboxSend(
            accountID: fixture.accountA.id, draftID: draft, messageIDHeader: "<\(draft)@example.test>", token: "tok-\(draft)",
            mime: Data("MIME".utf8), sendAt: Fixture.day(sendAt), createdAt: Fixture.day(0), updatedAt: Fixture.day(0)
        )
    }

    @Test func draftsRoundTripAndHideDiscarded() async throws {
        let fixture = try await Fixture()
        var draft = Draft(
            id: "d1", accountID: fixture.accountA.id, subject: "Hi", to: [EmailAddress(name: "Dan", email: "dan@example.test")],
            bodyHTML: "<p>x</p>", updatedAt: Fixture.day(1)
        )
        try await fixture.store.save(draft: draft)
        #expect(try await fixture.store.draft(accountID: fixture.accountA.id, id: "d1") == draft)
        draft.isDiscarded = true
        try await fixture.store.save(draft: draft)
        #expect(try await fixture.store.drafts(accountID: fixture.accountA.id).isEmpty)
        #expect(try await fixture.store.draft(accountID: fixture.accountB.id, id: "d1") == nil)
        try await fixture.store.deleteDraft(accountID: fixture.accountA.id, id: "d1")
        #expect(try await fixture.store.draft(accountID: fixture.accountA.id, id: "d1") == nil)
    }

    @Test func sendLifecycleAndUndoWindow() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        let queued = try await store.enqueue(send: send(fixture, sendAt: 10))
        #expect(try await store.dueSends(now: Fixture.day(9)).isEmpty)
        #expect(try await store.dueSends(now: Fixture.day(10)).map(\.id) == [queued.id])
        try await store.beginAttempt(sendID: queued.id, now: Fixture.day(10))
        var current = try #require(await store.send(id: queued.id))
        #expect(current.state == .sending && current.attempts == 1 && current.isUncertain && current.firstAttemptAt == Fixture.day(10))
        #expect(try await store.cancelSend(id: queued.id) == false)
        try await store.markFailed(sendID: queued.id, error: "timeout", uncertain: true)
        try await store.retrySend(id: queued.id, sendAt: Fixture.day(11))
        try await store.beginAttempt(sendID: queued.id, now: Fixture.day(11))
        try await store.markSent(sendID: queued.id, messageID: "gm1", threadID: "gt1")
        current = try #require(await store.send(id: queued.id))
        #expect(current.state == .sent && current.attempts == 2 && !current.isUncertain)
        #expect(current.firstAttemptAt == Fixture.day(10) && current.sentMessageID == "gm1")
        #expect(current.mime == Data("MIME".utf8))
    }

    @Test func undoSendCancelsOnlyPendingSends() async throws {
        let fixture = try await Fixture()
        let queued = try await fixture.store.enqueue(send: send(fixture, sendAt: 10))
        #expect(try await fixture.store.cancelSend(id: queued.id))
        #expect(try await fixture.store.dueSends(now: Fixture.day(99)).isEmpty)
        #expect(try await fixture.store.sends(accountID: fixture.accountA.id, states: [.cancelled]).count == 1)
        await #expect(throws: StoreError.notFound("send 4242")) { try await fixture.store.markSent(sendID: 4242, messageID: "x", threadID: "y") }
    }

    @Test func scheduledSendsBecomeDueOnceAndLinkToTheOutbox() async throws {
        let fixture = try await Fixture()
        let store = fixture.store
        try await store.schedule(ScheduledSend(accountID: fixture.accountA.id, draftID: "d1", sendAt: Fixture.day(5), createdAt: Fixture.day(1)))
        try await store.schedule(ScheduledSend(accountID: fixture.accountB.id, draftID: "d2", sendAt: Fixture.day(8), createdAt: Fixture.day(1)))
        #expect(try await store.dueScheduledSends(now: Fixture.day(6)).map(\.draftID) == ["d1"])
        try await store.linkScheduled(accountID: fixture.accountA.id, draftID: "d1", sendID: 3, isLate: true)
        #expect(try await store.dueScheduledSends(now: Fixture.day(99)).map(\.draftID) == ["d2"])
        let linked = try await store.scheduledSends(accountID: fixture.accountA.id)
        #expect(linked.first?.sendID == 3 && linked.first?.isLate == true)
        try await store.removeScheduled(accountID: fixture.accountA.id, draftID: "d1")
        #expect(try await store.scheduledSends().map(\.draftID) == ["d2"])
    }
}
