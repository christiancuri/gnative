import Foundation
import GNAppCore
import GNCore
import GNWeb

/// The composer's domain side: the outbox and the drafts of `AppServices`.
struct LiveComposerBackend: ComposerBackend {
    let services: AppServices

    func send(_ draft: OutgoingDraft, undoDelay: TimeInterval) async throws -> SendTicket {
        let queued = try await services.queueSend(
            Self.compose(draft), account: draft.from.accountID, undoDelay: undoDelay, scheduledAt: draft.scheduledAt
        )
        return SendTicket(id: queued.id, accountID: draft.from.accountID, scheduledAt: draft.scheduledAt)
    }

    func cancel(_ ticket: SendTicket) async throws -> Bool {
        try await services.cancelSend(account: ticket.accountID, id: ticket.id)
    }

    func save(_ draft: OutgoingDraft) async throws {
        try await services.saveDraft(Self.compose(draft, readFiles: false), account: draft.from.accountID)
    }

    func discard(draftID: UUID, account: AccountID) async {
        try? await services.discardDraft(account: account, id: draftID.uuidString)
    }

    /// The message to build: files are read now, so the queue never depends on a file that may move.
    static func compose(_ draft: OutgoingDraft, readFiles: Bool = true) -> ComposedMessage {
        let files: [ComposedMessage.File] = readFiles ? draft.attachments.compactMap { attachment in
            guard let url = attachment.fileURL, let data = try? Data(contentsOf: url) else { return nil }
            return ComposedMessage.File(filename: attachment.filename, mimeType: attachment.mimeType, data: data)
        } : []
        return ComposedMessage(
            from: draft.from.address, to: draft.to, cc: draft.cc, bcc: draft.bcc, subject: draft.subject, html: draft.html, text: draft.plainText,
            files: files, replyToMessageID: draft.inReplyToMessageID, threadID: draft.inReplyTo?.threadID, draftID: draft.draftID.uuidString
        )
    }
}

/// Address suggestions from the contacts the sync keeps in the store, across the accounts.
struct StoreContacts: ContactSuggesting {
    let services: AppServices

    func suggestions(matching query: String, limit: Int) async -> [ContactSuggestion] {
        var best: [String: ContactSuggestion] = [:]
        for account in await services.orderedAccounts() {
            let found = (try? await services.mailStore.suggestions(accountID: account.id, prefix: query, limit: limit)) ?? []
            for suggestion in found where (best[suggestion.email.lowercased()]?.score ?? -1) < suggestion.score {
                best[suggestion.email.lowercased()] = suggestion
            }
        }
        return Array(best.values.sorted { $0.score > $1.score }.prefix(limit))
    }
}
