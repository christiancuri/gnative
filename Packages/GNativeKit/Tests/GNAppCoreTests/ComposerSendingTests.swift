import Foundation
@testable import GNAppCore
import GNCore
import GNMime
import GNStore
import Testing

@Suite(.serialized) struct ComposerSendingTests {
    private func message(draft: String = "draft-1", reply: String? = nil) -> ComposedMessage {
        ComposedMessage(
            from: EmailAddress(name: "Alice Fictitious", email: "alice@example.test"), to: [EmailAddress(name: "Dana", email: "dana@example.test")],
            subject: "Hello", html: "<div>Hi</div>", text: "Hi", replyToMessageID: reply, draftID: draft
        )
    }

    @Test func inlineDataImagesBecomeContentIDParts() {
        let png = Data([0x89, 0x50, 0x4E, 0x47]).base64EncodedString()
        let html = "<div>a<img src=\"data:image/png;base64,\(png)\">b<img src=\"https://example.test/x.png\"></div>"
        let result = OutgoingFactory.extractInlineImages(html)
        #expect(result.images.count == 1)
        #expect(result.images[0].contentType == "image/png")
        #expect(result.html.contains("src=\"cid:\(result.images[0].contentID)\""))
        #expect(!result.html.contains("base64"))
        #expect(result.html.contains("https://example.test/x.png"))
    }

    @Test func aReplyCarriesTheThreadHeaders() {
        var original = Message(id: "m1", accountID: AccountID("a"), threadID: "t1", internalDate: Date())
        original.rfcMessageID = "<orig@example.test>"
        original.references = ["<first@example.test>"]
        let built = OutgoingFactory.make(message(reply: "m1"), replyingTo: original)
        #expect(built.inReplyTo == "orig@example.test")
        #expect(built.references == ["first@example.test", "orig@example.test"])
        #expect(built.from.name == "Alice Fictitious")
        #expect(built.to.map(\.address) == ["dana@example.test"])
    }

    @Test func aQueuedSendCanBeCancelledInsideTheWindowAndGoesOutAfterIt() async throws {
        let harness = try Harness(emails: ["alice@example.test"])
        let account = try await harness.add("alice@example.test", inbox: 1)
        let held = try await harness.services.queueSend(message(draft: "d-hold"), account: account.id, undoDelay: 60)
        #expect(held.state == .pending)
        #expect(try await harness.services.cancelSend(account: account.id, id: held.id))
        #expect(try await harness.store.send(id: held.id)?.state == .cancelled)
        // A second cancel is too late: nothing is left to take back.
        #expect(try await !harness.services.cancelSend(account: account.id, id: held.id))

        let sent = try await harness.services.queueSend(message(draft: "d-go"), account: account.id, undoDelay: 0)
        #expect(await eventually { (try? await harness.store.send(id: sent.id))?.state == .sent })
    }

    @Test func aScheduledSendIsKeptUntilItsTime() async throws {
        let harness = try Harness(emails: ["alice@example.test"])
        let account = try await harness.add("alice@example.test", inbox: 1)
        let when = Date().addingTimeInterval(3_600)
        let queued = try await harness.services.queueSend(message(draft: "d-later"), account: account.id, undoDelay: 5, scheduledAt: when)
        #expect(queued.state == .pending)
        #expect(try await harness.store.scheduledSends(accountID: account.id).contains { $0.draftID == "d-later" })
    }

    @Test func draftsAreSavedAndDiscarded() async throws {
        let harness = try Harness(emails: ["alice@example.test"])
        let account = try await harness.add("alice@example.test", inbox: 0)
        try await harness.services.saveDraft(message(draft: "d-auto"), account: account.id)
        #expect(try await harness.store.draft(accountID: account.id, id: "d-auto")?.subject == "Hello")
        try await harness.services.discardDraft(account: account.id, id: "d-auto")
        #expect(try await harness.store.draft(accountID: account.id, id: "d-auto") == nil)
    }
}
