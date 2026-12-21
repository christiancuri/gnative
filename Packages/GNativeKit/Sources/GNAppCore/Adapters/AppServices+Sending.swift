import Foundation
import GNCore
import GNMime
import GNStore
import GNSync

/// The composer's way into the outbox: queue a send behind the undo window (or for a date), take it back, keep the draft.
extension AppServices {
    /// Queues the message. `scheduledAt` sends later; otherwise it leaves after `undoDelay` seconds. Offline, it waits in the queue
    /// and goes out when the network is back (decision 14).
    public func queueSend(_ message: ComposedMessage, account: AccountID, undoDelay: TimeInterval, scheduledAt: Date? = nil) async throws -> OutboxSend {
        guard let sync = await sync(for: account) else { throw AppServicesError.unknownAccount }
        var original: Message?
        if let id = message.replyToMessageID { original = try? await store.message(accountID: account, id: id) }
        let outgoing = OutgoingFactory.make(message, replyingTo: original)
        let draftID = message.draftID
        if let scheduledAt, let draftID {
            return try await sync.schedule(outgoing, draftID: draftID, threadID: message.threadID, at: scheduledAt)
        }
        return try await sync.send(outgoing, draftID: draftID, threadID: message.threadID, undoDelay: undoDelay)
    }

    /// Undo send. `false` when the window is over.
    public func cancelSend(account: AccountID, id: Int64) async throws -> Bool {
        guard let sync = await sync(for: account) else { throw AppServicesError.unknownAccount }
        return try await sync.cancelSend(id: id)
    }

    /// "Retry" on a failed send, or skipping the rest of the undo window.
    public func sendNow(account: AccountID, id: Int64) async throws {
        guard let sync = await sync(for: account) else { throw AppServicesError.unknownAccount }
        try await sync.sendNow(id: id)
    }

    /// Autosave of what is being written: it shows in Drafts and goes up to Gmail.
    public func saveDraft(_ message: ComposedMessage, account: AccountID) async throws {
        guard let sync = await sync(for: account), let id = message.draftID else { throw AppServicesError.unknownAccount }
        try await sync.saveDraft(Draft(
            id: id, accountID: account, threadID: message.threadID, subject: message.subject, to: message.to, cc: message.cc, bcc: message.bcc,
            bodyHTML: message.html, syncState: .dirty
        ))
    }

    public func discardDraft(account: AccountID, id: String) async throws {
        guard let sync = await sync(for: account) else { throw AppServicesError.unknownAccount }
        try await sync.discardDraft(id: id)
    }
}
