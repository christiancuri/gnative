import Foundation
import GNCore
import GNGmail
import GNMime
import GNSearch
import GNStore

extension AccountSync {
    // MARK: Local edits

    /// Saves a draft locally (it shows in Drafts at once) and queues its upload.
    public func saveDraft(_ draft: Draft) async throws {
        var stored = draft
        if let existing = try await store.draft(accountID: accountID, id: draft.id) {
            // The caller edits text; the link to the Gmail copy stays.
            stored.remoteID = draft.remoteID ?? existing.remoteID
            stored.messageID = draft.messageID ?? existing.messageID
            stored.threadID = draft.threadID ?? existing.threadID
        }
        stored.accountID = accountID
        stored.isDiscarded = false
        stored.syncState = .dirty
        stored.updatedAt = clock.now()
        try await store.save(draft: stored)
        wake()
    }

    /// Discards a draft: gone from the list now, deleted on Gmail by the next pass.
    public func discardDraft(id: String) async throws {
        guard var draft = try await store.draft(accountID: accountID, id: id) else { return }
        if draft.remoteID == nil {
            try await store.deleteDraft(accountID: accountID, id: id)
        } else {
            draft.isDiscarded = true
            draft.syncState = .dirty
            draft.updatedAt = clock.now()
            try await store.save(draft: draft)
            wake()
        }
    }

    // MARK: Upload

    /// `drafts.create` / `drafts.update` for edited drafts, `drafts.delete` for discarded ones.
    func pushDrafts() async throws {
        guard let account = try await store.account(id: accountID) else { return }
        for draft in try await store.draftsNeedingSync(accountID: accountID) {
            do {
                try await push(draft, account: account)
            } catch {
                if case .loginExpired = SyncFailure(error) { throw error }
                if case .offline = SyncFailure(error) { throw error }
            }
        }
    }

    private func push(_ draft: Draft, account: Account) async throws {
        if draft.isDiscarded {
            if let remote = draft.remoteID {
                do { try await client.deleteDraft(id: remote) } catch let error as GmailError where error.status == 404 {}
            }
            try await store.deleteDraft(accountID: accountID, id: draft.id)
            return
        }
        if Self.hasNoUserText(draft) {
            try await dropEmptyDraft(draft)
            return
        }
        let raw = try await mime(for: draft, account: account)
        let remote: GmailDraft
        if let remoteID = draft.remoteID {
            remote = try await client.updateDraft(id: remoteID, rfc822: raw, threadId: draft.threadID)
        } else {
            remote = try await client.createDraft(rfc822: raw, threadId: draft.threadID)
        }
        // Edited again while uploading: stay dirty so the newer text goes up next time.
        guard var current = try await store.draft(accountID: accountID, id: draft.id) else { return }
        current.remoteID = remote.id
        current.messageID = remote.message?.id ?? current.messageID
        current.threadID = remote.message?.threadId ?? current.threadID
        if current.updatedAt == draft.updatedAt { current.syncState = .synced }
        try await store.save(draft: current)
    }

    /// A draft with nothing the user wrote: only the quoted original of a reply or forward, or no text, subject or recipient at all.
    static func hasNoUserText(_ draft: Draft) -> Bool {
        let (text, hasQuote) = QuoteDetector.draftText(html: draft.bodyHTML)
        guard text.isEmpty else { return false }
        let hasHeaders = !draft.subject.isEmpty || !draft.to.isEmpty || !draft.cc.isEmpty || !draft.bcc.isEmpty
        return hasQuote || !hasHeaders
    }

    /// An empty draft never reaches Gmail (a reply started and abandoned would leave a "You" message with only the quote in the thread).
    /// One that was saved while it still had text is deleted there, and the local row goes: typing again saves it afresh.
    private func dropEmptyDraft(_ draft: Draft) async throws {
        if let remote = draft.remoteID {
            do { try await client.deleteDraft(id: remote) } catch let error as GmailError where error.status == 404 {}
            try await removeDraftMessage(draft)
        }
        try await store.deleteDraft(accountID: accountID, id: draft.id)
    }

    private func removeDraftMessage(_ draft: Draft) async throws {
        guard let messageID = draft.messageID else { return }
        try await store.deleteMessages(accountID: accountID, messageIDs: [messageID])
        if let thread = draft.threadID { emit(.threadsChanged([thread])) }
    }

    private func mime(for draft: Draft, account: Account) async throws -> Data {
        var message = OutgoingMessage(from: GNMime.Mailbox(name: account.name, address: account.email))
        message.to = draft.to.map(Self.mailbox)
        message.cc = draft.cc.map(Self.mailbox)
        message.bcc = draft.bcc.map(Self.mailbox)
        message.subject = draft.subject
        message.html = draft.bodyHTML
        var raw = try MessageBuilder.build(message).raw
        // A scheduled draft keeps its time in the Gmail copy, so another Mac (or a reinstall) can see the schedule.
        if let scheduled = try await store.scheduledSends(accountID: accountID).first(where: { $0.draftID == draft.id }) {
            raw = MessageHeaderEditor.setting(raw, name: MessageHeaderEditor.sendAtHeader, value: String(Int64(scheduled.sendAt.timeIntervalSince1970 * 1000)))
        }
        return Data(raw)
    }

    private static func mailbox(_ address: EmailAddress) -> GNMime.Mailbox {
        address.name.map { GNMime.Mailbox(name: $0, address: address.email) } ?? GNMime.Mailbox(address.email)
    }

    // MARK: Download

    /// Brings in drafts made elsewhere and forgets synced drafts that no longer exist on Gmail (sent or deleted on another device).
    func pullDrafts() async throws {
        var remoteIDs = Set<String>()
        var token: String?
        repeat {
            let page = try await client.listDrafts(maxResults: 100, pageToken: token)
            remoteIDs.formUnion(page.drafts.map(\.id))
            token = page.nextPageToken
        } while token != nil
        let local = try await store.drafts(accountID: accountID)
        let known = Set(local.compactMap(\.remoteID))
        for id in remoteIDs.subtracting(known).sorted() {
            guard let remote = try? await client.getDraft(id: id, format: .full), let message = remote.message else { continue }
            try await store.save(draft: Self.draft(from: remote.id, message: message, accountID: accountID, now: clock.now()))
        }
        for draft in local where draft.syncState == .synced {
            if let remote = draft.remoteID, !remoteIDs.contains(remote) { try await store.deleteDraft(accountID: accountID, id: draft.id) }
        }
    }

    private static func draft(from remoteID: String, message: GmailMessage, accountID: AccountID, now: Date) -> Draft {
        let mapped = GmailThreadMapper.message(from: message, accountID: accountID, fallbackThreadID: message.threadId ?? message.id)
        return Draft(
            accountID: accountID, remoteID: remoteID, messageID: message.id, threadID: message.threadId, subject: mapped.subject,
            to: mapped.to, cc: mapped.cc, bcc: mapped.bcc, bodyHTML: body(in: message.payload), syncState: .synced, updatedAt: now
        )
    }

    /// The text/html part, or the text/plain one escaped.
    private static func body(in part: MessagePart?) -> String {
        guard let part else { return "" }
        if part.mimeType == "text/html", let data = part.body?.decodedData, let text = String(data: data, encoding: .utf8) { return text }
        for child in part.parts ?? [] {
            let found = body(in: child)
            if !found.isEmpty { return found }
        }
        if part.mimeType == "text/plain", let data = part.body?.decodedData, let text = String(data: data, encoding: .utf8) {
            let escaped = text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: "\n", with: "<br>")
            return "<div>\(escaped)</div>"
        }
        return ""
    }
}
