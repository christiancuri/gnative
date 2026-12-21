import Foundation
import GNCore
import GNGmail
import GNStore

/// What `history.list` said since the stored id.
struct HistoryDigest {
    var lastHistoryID: UInt64
    /// The id the pass started from.
    var startHistoryID: UInt64 = 0
    /// message id to thread id, for messages added.
    var added: [String: String] = [:]
    var deleted: Set<String> = []
    var labelChanges: [String: (add: Set<String>, remove: Set<String>)] = [:]

    mutating func absorb(_ page: HistoryPage) {
        for record in page.history {
            for item in record.messagesAdded ?? [] { added[item.message.id] = item.message.threadId ?? item.message.id }
            for item in record.messagesDeleted ?? [] { deleted.insert(item.message.id) }
            for item in record.labelsAdded ?? [] { merge(item.message.id, add: item.labelIds ?? [], remove: []) }
            for item in record.labelsRemoved ?? [] { merge(item.message.id, add: [], remove: item.labelIds ?? []) }
        }
        if let id = page.historyId.flatMap(UInt64.init) { lastHistoryID = max(lastHistoryID, id) }
    }

    /// Nothing changed in the mailbox since the last pass.
    var isEmpty: Bool { added.isEmpty && deleted.isEmpty && labelChanges.isEmpty }

    private mutating func merge(_ id: String, add: [String], remove: [String]) {
        var entry = labelChanges[id] ?? ([], [])
        entry.add.formUnion(add)
        entry.add.subtract(remove)
        entry.remove.formUnion(remove)
        entry.remove.subtract(add)
        labelChanges[id] = entry
    }
}

extension AccountSync {
    /// Applies `history.list` from `startID` and stores the new id together with the data. A 404 means the id is too old:
    /// the visible mailboxes are resynced instead.
    func incrementalSync(from startID: UInt64, announce: Bool = true) async throws {
        _ = try await syncLabels()
        var digest = HistoryDigest(lastHistoryID: startID, startHistoryID: startID)
        var token: String?
        do {
            repeat {
                var params = HistoryParams.forSync
                params.pageToken = token
                let page = try await client.listHistory(startHistoryId: String(startID), params)
                digest.absorb(page)
                token = page.nextPageToken
            } while token != nil
        } catch GmailError.historyExpired {
            revealCycle()
            try await reconcile()
            return
        }
        try await apply(digest, announce: announce)
    }

    private func apply(_ digest: HistoryDigest, announce: Bool) async throws {
        // An idle poll: nothing to store, announce or publish.
        if digest.isEmpty {
            if digest.lastHistoryID != digest.startHistoryID {
                try await store.setSyncState(SyncState(accountID: accountID, historyID: digest.lastHistoryID, updatedAt: clock.now()))
            }
            return
        }
        revealCycle()
        var affected = Set<String>()
        var newlyKnown: Set<String> = []
        for id in digest.added.keys where !digest.deleted.contains(id) {
            if try await store.message(accountID: accountID, id: id) == nil { newlyKnown.insert(id) }
        }
        affected.formUnion(try await removeDeleted(digest.deleted))
        let skipped = try await pendingMessageIDs()
        for (id, change) in digest.labelChanges where digest.added[id] == nil && !digest.deleted.contains(id) && !skipped.contains(id) {
            guard let message = try await store.message(accountID: accountID, id: id) else { continue }
            _ = try await store.modifyLabels(accountID: accountID, messageIDs: [id], add: Array(change.add), remove: Array(change.remove))
            affected.insert(message.threadID)
        }
        let threadIDs = Set(digest.added.filter { !digest.deleted.contains($0.key) }.values)
        // Mail that just arrived is read in full right away (interactive lane), so opening it, or its notification, never waits and it is
        // searchable at once. A big catch-up (a long time offline) is left to the metadata pass and the background prefetch.
        let arrived = Set(newlyKnown.compactMap { digest.added[$0] })
        let urgent = arrived.count <= config.prefetch.newMailFullLimit ? arrived : []
        affected.formUnion(try await download(threadIDs: urgent.sorted(), forceFull: true))
        affected.formUnion(try await download(threadIDs: threadIDs.subtracting(urgent).sorted()))
        try await store.setSyncState(SyncState(accountID: accountID, historyID: digest.lastHistoryID, updatedAt: clock.now()))
        try await wakeSnoozesForNewMail(newlyKnown)
        if !affected.isEmpty { emit(.threadsChanged(affected.sorted())) }
        if announce { try await announceNewMessages(newlyKnown) }
    }

    /// Deletes messages Gmail deleted; returns the threads they were in. A thread left empty loses its snooze.
    private func removeDeleted(_ ids: Set<String>) async throws -> Set<String> {
        var threads = Set<String>()
        var known: [String] = []
        for id in ids {
            guard let message = try await store.message(accountID: accountID, id: id) else { continue }
            threads.insert(message.threadID)
            known.append(id)
        }
        guard !known.isEmpty else { return threads }
        try await store.deleteMessages(accountID: accountID, messageIDs: known)
        for thread in threads {
            // swiftlint:disable:next for_where - the condition awaits, which a `where` clause cannot do
            if try await store.thread(accountID: accountID, id: thread) == nil {
                try await store.removeSnooze(accountID: accountID, threadID: thread)
            }
        }
        return threads
    }

    func pendingMessageIDs() async throws -> Set<String> {
        Set(try await store.pendingOperations(accountID: accountID).flatMap { $0.changes.map(\.messageID) })
    }

    /// The unread Inbox messages that just arrived (notifications read this).
    private func announceNewMessages(_ ids: Set<String>) async throws {
        var found: [NewMessage] = []
        for id in ids {
            guard let message = try await store.message(accountID: accountID, id: id) else { continue }
            guard message.labelIDs.contains(SystemLabel.inbox), message.isUnread else { continue }
            found.append(NewMessage(
                messageID: id, threadID: message.threadID, senderName: message.from?.name, senderEmail: message.from?.email,
                subject: message.subject, snippet: message.snippet, receivedAt: message.internalDate
            ))
        }
        if !found.isEmpty { emit(.newMessages(found.sorted { $0.receivedAt < $1.receivedAt })) }
    }

    // MARK: Expired history

    /// History expired: reread the first page of every opened mailbox (and the Inbox), refetch those threads and take the label off
    /// local messages Gmail no longer lists in that stretch. Each mailbox's page token goes back to the first page's.
    func reconcile() async throws {
        let profile = try await client.getProfile()
        guard let newID = profile.historyId.flatMap(UInt64.init) else { throw SyncError.missingHistoryID }
        _ = try await syncLabels()
        var mailboxes = Set(try await store.mailboxPages(accountID: accountID).map(\.labelID))
        mailboxes.insert(SystemLabel.inbox)
        var affected = Set<String>()
        for labelID in mailboxes.sorted() {
            let page = try await loadPage(labelID: labelID, restart: true, force: true)
            affected.formUnion(page.threadIDs)
            // All Mail is no label: there is nothing to take off.
            if labelID != SyntheticMailbox.allMail { affected.formUnion(try await prune(labelID: labelID, listed: page)) }
        }
        try await store.setSyncState(SyncState(accountID: accountID, historyID: newID, updatedAt: clock.now()))
        if !affected.isEmpty { emit(.threadsChanged(affected.sorted())) }
    }

    /// Takes `labelID` off the local threads that sit inside the window Gmail just listed but are not in it.
    private func prune(labelID: String, listed: MailboxPageResult) async throws -> Set<String> {
        let local = try await store.threads(in: .label(accountID, labelID), limit: 500).threads
        let listedSet = Set(listed.threadIDs)
        let boundary: Date = listed.hasMore
            ? local.filter { listedSet.contains($0.id) }.map(\.lastDate).min() ?? .distantFuture
            : .distantPast
        let skipped = try await pendingMessageIDs()
        var affected = Set<String>()
        for thread in local where !listedSet.contains(thread.id) && thread.lastDate >= boundary {
            let ids = try await store.messageIDs(accountID: accountID, threadID: thread.id).filter { !skipped.contains($0) }
            guard !ids.isEmpty else { continue }
            _ = try await store.modifyLabels(accountID: accountID, messageIDs: ids, add: [], remove: [labelID])
            affected.insert(thread.id)
        }
        return affected
    }
}
