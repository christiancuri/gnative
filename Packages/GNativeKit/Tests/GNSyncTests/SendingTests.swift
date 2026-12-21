import Foundation
import GNCore
import GNMime
@testable import GNStore
@testable import GNSync
import Testing

private func outgoing(_ subject: String = "Hi there", to: String = "bob@example.test") -> OutgoingMessage {
    var message = OutgoingMessage(from: GNMime.Mailbox(name: "Alice Test", address: "alice@example.test"))
    message.to = [GNMime.Mailbox(to)]
    message.subject = subject
    message.html = "<p>Hello</p>"
    return message
}

@Suite struct SendingTests {
    private func synced() async throws -> Env {
        let env = try await Env()
        env.seed(2)
        await env.sync.syncNow()
        return env
    }

    @Test func aSendWaitsOutTheUndoWindowThenGoesWithTheSendIDHeader() async throws {
        let env = try await synced()
        let queued = try await env.sync.send(outgoing(), undoDelay: 10)
        env.clock.advance(5)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.sentRaw.isEmpty })
        env.clock.advance(6)
        await env.sync.syncNow()
        let raw = try #require(env.gmail.with { $0.sentRaw.first })
        #expect(raw.contains("X-Gnative-Send-Id: \(queued.token)"))
        #expect(raw.contains("Subject: Hi there"))
        #expect(try await env.store.send(id: queued.id)?.state == .sent)
        let phases = await env.log.sends.map(\.phase)
        #expect(phases.contains { if case .pending = $0 { true } else { false } })
        #expect(phases.contains(.sending))
        #expect(phases.contains { if case .sent(_, _, let late) = $0 { !late } else { false } })
        #expect(await env.log.sends.allSatisfy { $0.sendID == queued.id })
    }

    @Test func theSentMessageEntersTheStoreAndTheRecipientsAreRemembered() async throws {
        let env = try await synced()
        let queued = try await env.sync.send(outgoing(), undoDelay: 0)
        await env.sync.syncNow()
        let sent = try #require(try await env.store.send(id: queued.id))
        let threadID = try #require(sent.sentThreadID)
        #expect(try await env.store.thread(accountID: env.id, id: threadID) != nil)
        #expect(try await env.store.suggestions(accountID: env.id, prefix: "bob").map(\.email) == ["bob@example.test"])
    }

    @Test func undoSendInsideTheWindowSendsNothing() async throws {
        let env = try await synced()
        let queued = try await env.sync.send(outgoing(), undoDelay: 10)
        #expect(try await env.sync.cancelSend(id: queued.id))
        env.clock.advance(20)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.sentRaw.isEmpty })
        #expect(await env.log.sends.last?.phase == .cancelled)
        #expect(try await env.sync.cancelSend(id: queued.id) == false)
    }

    @Test func undoSendAfterTheSendIsTooLate() async throws {
        let env = try await synced()
        let queued = try await env.sync.send(outgoing(), undoDelay: 0)
        await env.sync.syncNow()
        #expect(try await env.sync.cancelSend(id: queued.id) == false)
    }

    @Test func offlineTheMessageWaitsInTheQueueAndGoesOutOnReconnect() async throws {
        let env = try await synced()
        let queued = try await env.sync.send(outgoing(), undoDelay: 0)
        env.gmail.with { $0.offline = true }
        await env.sync.syncNow()
        let waiting = try #require(try await env.store.send(id: queued.id))
        #expect(waiting.state == .pending)
        #expect(waiting.attempts == 0)
        #expect(await env.log.sends.contains { if case .waiting = $0.phase { true } else { false } })
        env.gmail.with { $0.offline = false }
        env.clock.advance(10)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.sentRaw.count } == 1)
        #expect(try await env.store.send(id: queued.id)?.state == .sent)
    }

    @Test func anAmbiguousFailureIsResolvedInSentInsteadOfSendingTwice() async throws {
        let env = try await synced()
        env.gmail.with { $0.sendMode = .createButFail500 }
        let queued = try await env.sync.send(outgoing(), undoDelay: 0)
        await env.sync.syncNow()
        let afterFailure = try #require(try await env.store.send(id: queued.id))
        #expect(afterFailure.state == .pending && afterFailure.isUncertain)
        env.gmail.with { $0.sendMode = .normal }
        env.clock.advance(60)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.sentRaw.count } == 1, "the second attempt found the first in Sent")
        #expect(try await env.store.send(id: queued.id)?.state == .sent)
    }

    @Test func aSendRefusedForGoodFailsWithoutRetrying() async throws {
        let env = try await synced()
        env.gmail.failNext("/messages/send", status: 400)
        let queued = try await env.sync.send(outgoing(), undoDelay: 0)
        await env.sync.syncNow()
        #expect(try await env.store.send(id: queued.id)?.state == .failed)
        #expect(await env.log.sends.last?.phase == .failed(message: "users.messages.send: HTTP 400", retryable: false))
        env.clock.advance(600)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.sentRaw.isEmpty })
    }

    @Test func aFailedSendCanBeReopenedWithSendNow() async throws {
        let env = try await synced()
        env.gmail.failNext("/messages/send", status: 400)
        let queued = try await env.sync.send(outgoing(), undoDelay: 0)
        await env.sync.syncNow()
        try await env.sync.sendNow(id: queued.id)
        await env.sync.syncNow()
        #expect(try await env.store.send(id: queued.id)?.state == .sent)
    }

    @Test func aScheduledSendKeepsTheHeaderAndGoesOutAtTheTime() async throws {
        let env = try await synced()
        let at = env.clock.now.addingTimeInterval(3_600)
        let queued = try await env.sync.schedule(outgoing("Later"), draftID: "draft-1", at: at)
        #expect(try await env.store.scheduledSends(accountID: env.id).first?.sendID == queued.id)
        env.clock.advance(3_000)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.sentRaw.isEmpty })
        env.clock.advance(601)
        await env.sync.syncNow()
        let raw = try #require(env.gmail.with { $0.sentRaw.first })
        #expect(raw.contains("X-Gnative-Send-At: \(Int64(at.timeIntervalSince1970 * 1000))"))
        #expect(try await env.store.scheduledSends(accountID: env.id).isEmpty)
        let thread = try #require(try await env.store.send(id: queued.id)?.sentThreadID)
        #expect(await env.log.sends.last?.phase == .sent(messageID: "sent-\(env.gmail.with { $0.counter })", threadID: thread, late: false))
    }

    @Test func aScheduledSendThatMissedItsTimeGoesOutLate() async throws {
        let env = try await synced()
        try await env.sync.schedule(outgoing("Late one"), draftID: "draft-2", at: env.clock.now.addingTimeInterval(600))
        env.clock.advance(7_200)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.sentRaw.count } == 1)
        let late = await env.log.sends.contains { if case .sent(_, _, true) = $0.phase { true } else { false } }
        #expect(late)
    }

    @Test func aSendSurvivesARestart() async throws {
        let env = try await synced()
        let queued = try await env.sync.send(outgoing(), undoDelay: 10)
        // A second engine over the same store (the app restarted) picks the queue up.
        let second = try await Env(id: "acc-a", store: env.store)
        second.clock.advance(20)
        await second.sync.syncNow()
        #expect(second.gmail.with { $0.sentRaw.count } == 1)
        #expect(env.gmail.with { $0.sentRaw.isEmpty })
        #expect(try await env.store.send(id: queued.id)?.state == .sent)
    }
}

@Suite struct DraftTests {
    private func synced() async throws -> Env {
        let env = try await Env()
        env.seed(1)
        await env.sync.syncNow()
        return env
    }

    private func draft(_ env: Env, subject: String = "Draft one") -> Draft {
        Draft(id: "d1", accountID: env.id, subject: subject, to: [EmailAddress(email: "bob@example.test")], bodyHTML: "<p>text</p>")
    }

    @Test func savingShowsLocallyThenCreatesAndUpdatesTheRemoteDraft() async throws {
        let env = try await synced()
        try await env.sync.saveDraft(draft(env))
        #expect(try await env.store.drafts(accountID: env.id).count == 1)
        await env.sync.syncNow()
        let stored = try #require(try await env.store.draft(accountID: env.id, id: "d1"))
        let remote = try #require(stored.remoteID)
        #expect(stored.syncState == .synced)
        #expect(env.gmail.with { $0.drafts[remote] } != nil)
        try await env.sync.saveDraft(draft(env, subject: "Edited"))
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.drafts.count } == 1)
        #expect(try await env.store.draft(accountID: env.id, id: "d1")?.remoteID == remote)
    }

    private let quoteOnly = "<div><br></div><div class=\"gmail_quote\"><div class=\"gmail_attr\">On Mon, Bob wrote:<br></div>"
        + "<blockquote class=\"gmail_quote\">Original text</blockquote></div>"

    @Test func aReplyWithOnlyTheQuoteIsNeverUploaded() async throws {
        let env = try await synced()
        try await env.sync.saveDraft(Draft(id: "r1", accountID: env.id, subject: "Re: Hi", to: [EmailAddress(email: "bob@example.test")], bodyHTML: quoteOnly))
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.drafts.isEmpty })
        #expect(try await env.store.draft(accountID: env.id, id: "r1") == nil)
    }

    @Test func aReplyWithTextIsUploadedAndEmptyingItDeletesTheRemoteCopy() async throws {
        let env = try await synced()
        let typed = "<div>Sounds good</div>" + quoteOnly
        try await env.sync.saveDraft(Draft(id: "r1", accountID: env.id, subject: "Re: Hi", to: [EmailAddress(email: "bob@example.test")], bodyHTML: typed))
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.drafts.count } == 1)
        try await env.sync.saveDraft(Draft(id: "r1", accountID: env.id, subject: "Re: Hi", to: [EmailAddress(email: "bob@example.test")], bodyHTML: quoteOnly))
        env.clock.advance(1)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.drafts.isEmpty })
        #expect(try await env.store.draft(accountID: env.id, id: "r1") == nil)
    }

    @Test func aBlankNewDraftIsNotUploadedButOneWithARecipientIs() async throws {
        let env = try await synced()
        try await env.sync.saveDraft(Draft(id: "blank", accountID: env.id, bodyHTML: "<div><br></div>"))
        try await env.sync.saveDraft(Draft(id: "to", accountID: env.id, to: [EmailAddress(email: "bob@example.test")], bodyHTML: "<div><br></div>"))
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.drafts.count } == 1)
        #expect(try await env.store.draft(accountID: env.id, id: "blank") == nil)
    }

    @Test func discardingDeletesTheRemoteDraft() async throws {
        let env = try await synced()
        try await env.sync.saveDraft(draft(env))
        await env.sync.syncNow()
        try await env.sync.discardDraft(id: "d1")
        #expect(try await env.store.drafts(accountID: env.id).isEmpty)
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.drafts.isEmpty })
        #expect(try await env.store.draft(accountID: env.id, id: "d1") == nil)
    }

    @Test func aDraftNeverUploadedIsJustDropped() async throws {
        let env = try await synced()
        try await env.sync.saveDraft(draft(env))
        try await env.sync.discardDraft(id: "d1")
        await env.sync.syncNow()
        #expect(env.gmail.with { $0.drafts.isEmpty })
        #expect(try await env.store.draft(accountID: env.id, id: "d1") == nil)
    }

    @Test func aDraftMadeOnAnotherDeviceComesIn() async throws {
        let env = try await synced()
        env.gmail.with { $0.drafts["remote-9"] = "" }
        env.clock.advance(400)
        await env.sync.syncNow()
        #expect(try await env.store.drafts(accountID: env.id).contains { $0.remoteID == "remote-9" })
    }

    @Test func sendingADraftRemovesItEverywhere() async throws {
        let env = try await synced()
        try await env.sync.saveDraft(draft(env))
        await env.sync.syncNow()
        try await env.sync.send(outgoing(), draftID: "d1", undoDelay: 0)
        await env.sync.syncNow()
        #expect(try await env.store.draft(accountID: env.id, id: "d1") == nil)
        #expect(env.gmail.with { $0.drafts.isEmpty })
    }
}
