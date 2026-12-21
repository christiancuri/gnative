import Foundation
import GNCore
@testable import GNWeb
import Synchronization
import Testing

private final class FakeBackend: ComposerBackend {
    private struct State {
        var sent: [OutgoingDraft] = []
        var cancelled: [Int64] = []
        var windowOpen = true
        var fail = false
    }

    private let state = Mutex(State())
    var sent: [OutgoingDraft] { state.withLock { $0.sent } }
    var cancelled: [Int64] { state.withLock { $0.cancelled } }
    func closeWindow() { state.withLock { $0.windowOpen = false } }
    func failSends() { state.withLock { $0.fail = true } }

    func send(_ draft: OutgoingDraft, undoDelay: TimeInterval) async throws -> SendTicket {
        try state.withLock { value in
            if value.fail { throw CancellationError() }
            value.sent.append(draft)
            return SendTicket(id: Int64(value.sent.count), accountID: draft.from.accountID, scheduledAt: draft.scheduledAt)
        }
    }

    func cancel(_ ticket: SendTicket) async throws -> Bool {
        state.withLock { value in
            guard value.windowOpen else { return false }
            value.cancelled.append(ticket.id)
            return true
        }
    }

    func save(_ draft: OutgoingDraft) async throws {}
    func discard(draftID: UUID, account: AccountID) async {}
}

@MainActor
struct ComposerSendFlowTests {
    private let account = AccountID("atelier")
    private var sender: ComposerSender { ComposerSender(accountID: account, accountName: "Atelier", name: "Lia Duarte", email: "lia@atelier.example") }

    private func filledModel() -> ComposerModel {
        let model = ComposerModel(
            senders: [sender], signatures: [account: [ComposerSignature(id: "s1", name: "Studio", html: "<div>Lia</div>")]],
            defaultSignatures: [account: "s1"], initialTo: [EmailAddress(name: "Marta Lins", email: "marta@prado.example")]
        )
        model.subject = "Prado logo, round 3"
        model.bodyIsEmpty = false
        model.addAttachment(ComposerAttachment(id: "f1", filename: "logo.pdf", byteCount: 1_400_000, mimeType: "application/pdf"))
        return model
    }

    @Test func undoSendReopensTheSameDraft() async throws {
        let backend = FakeBackend()
        let flow = ComposerSendFlow(backend: backend) { 5 }
        let model = filledModel()
        let draft = try #require(model.makeOutgoing(html: "<div dir=\"ltr\">Hi Marta</div>", plainText: "Hi Marta"))

        guard case let .queued(ticket, seconds) = await flow.send(draft) else { Issue.record("expected a queued send"); return }
        #expect(seconds == 5)
        #expect(backend.sent.count == 1)

        let reopened = try #require(await flow.undo(ticket))
        #expect(backend.cancelled == [ticket.id])
        let again = ComposerModel(senders: [sender], signatures: [:])
        again.restore(reopened)
        #expect(again.to.map(\.email) == ["marta@prado.example"])
        #expect(again.subject == "Prado logo, round 3")
        #expect(again.bodyHTML == "<div dir=\"ltr\">Hi Marta</div>")
        #expect(again.attachments.map(\.filename) == ["logo.pdf"])
        #expect(again.isRestored)
        #expect(again.canSend)
    }

    @Test func undoAfterTheWindowGivesNothingBack() async throws {
        let backend = FakeBackend()
        let flow = ComposerSendFlow(backend: backend) { 5 }
        let draft = try #require(filledModel().makeOutgoing(html: "<div>x</div>", plainText: "x"))
        guard case let .queued(ticket, _) = await flow.send(draft) else { Issue.record("expected a queued send"); return }
        backend.closeWindow()
        #expect(await flow.undo(ticket) == nil)
        #expect(backend.cancelled.isEmpty)
    }

    @Test func aScheduledSendIsReportedAsScheduledAndCanBeUndone() async throws {
        let backend = FakeBackend()
        let flow = ComposerSendFlow(backend: backend) { 5 }
        let model = filledModel()
        let when = model.now.addingTimeInterval(7_200)
        try model.setSchedule(when)
        let draft = try #require(model.makeOutgoing(html: "<div>x</div>", plainText: "x"))
        guard case let .scheduled(ticket, date) = await flow.send(draft) else { Issue.record("expected a scheduled send"); return }
        #expect(date == when)
        let back = try #require(await flow.undo(ticket))
        #expect(back.scheduledAt == when)
    }

    @Test func aFailureIsReportedAndNothingIsKept() async throws {
        let backend = FakeBackend()
        backend.failSends()
        let flow = ComposerSendFlow(backend: backend) { 5 }
        let draft = try #require(filledModel().makeOutgoing(html: "<div>x</div>", plainText: "x"))
        #expect(await flow.send(draft) == .failed("Couldn’t send the message."))
    }
}
