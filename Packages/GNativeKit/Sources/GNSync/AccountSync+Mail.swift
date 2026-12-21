import Foundation
import GNCore
import GNGmail
import GNSearch
import GNStore

/// The page a mailbox load fetched.
public struct MailboxPageResult: Sendable, Equatable {
    public var threadIDs: [String]
    /// More pages exist past this one.
    public var hasMore: Bool
}

extension AccountSync {
    // MARK: Entry points

    func syncMail() async throws {
        guard try await store.account(id: accountID) != nil else { throw SyncError.accountNotFound }
        if let historyID = try await store.syncState(accountID: accountID)?.historyID {
            try await incrementalSync(from: historyID)
        } else {
            try await initialSync()
        }
    }

    /// Loads the next page (50 threads by default) of a mailbox, or its first page if it was never opened.
    /// `hasMore` is false once the mailbox is exhausted.
    @discardableResult
    public func loadMore(mailbox labelID: String) async throws -> MailboxPageResult {
        do {
            return try await loadPage(labelID: labelID, restart: false)
        } catch {
            fail(with: error)
            throw error
        }
    }

    // MARK: Initial sync

    private func initialSync() async throws {
        let profile = try await client.getProfile()
        guard let startID = profile.historyId.flatMap(UInt64.init) else { throw SyncError.missingHistoryID }
        _ = try await syncLabels()
        for labelID in config.initialMailboxes { try await loadPage(labelID: labelID, restart: true) }
        // The id is taken before the listing, so the history pass that follows covers anything that changed meanwhile.
        try await store.setSyncState(SyncState(accountID: accountID, historyID: startID, updatedAt: clock.now()))
        try await incrementalSync(from: startID, announce: false)
    }

    // MARK: Pages

    /// `restart`: read the first page again (the first sync, a resync) instead of continuing from the stored token.
    @discardableResult
    func loadPage(labelID: String, restart: Bool, force: Bool = false) async throws -> MailboxPageResult {
        var token: String?
        if !restart, let page = try await store.mailboxPage(accountID: accountID, labelID: labelID) {
            guard let next = page.nextPageToken else { return MailboxPageResult(threadIDs: [], hasMore: false) }
            token = next
        }
        let isBin = labelID == SystemLabel.trash || labelID == SystemLabel.spam
        let params = ListParams(labelIds: [labelID], maxResults: config.pageSize, pageToken: token, includeSpamTrash: isBin)
        let list = try await client.listThreads(params)
        let ids = list.threads.map(\.id)
        var missing: [String] = []
        for id in ids {
            if force { missing.append(id) } else if try await store.thread(accountID: accountID, id: id) == nil { missing.append(id) }
        }
        try await download(threadIDs: missing)
        try await store.setMailboxPage(MailboxSyncPage(accountID: accountID, labelID: labelID, nextPageToken: list.nextPageToken, updatedAt: clock.now()))
        emit(.threadsChanged(ids))
        return MailboxPageResult(threadIDs: ids, hasMore: list.nextPageToken != nil)
    }

    // MARK: Labels

    /// `labels.list`, written only when it differs from the store. Returns whether it changed.
    @discardableResult
    func syncLabels() async throws -> Bool {
        let remote = try await client.listLabels().compactMap { label -> Label? in
            guard let id = label.id else { return nil }
            return Label(
                id: id, accountID: accountID, name: label.name, kind: label.type == "system" ? .system : .user,
                colorBackground: label.color?.backgroundColor, colorText: label.color?.textColor,
                listVisibility: Self.listVisibility(label.labelListVisibility),
                messageListVisibility: label.messageListVisibility == "hide" ? .hide : .show
            )
        }
        let local = try await store.labels(accountID: accountID)
        guard Set(remote) != Set(local) else { return false }
        try await store.replaceLabels(accountID: accountID, labels: remote)
        emit(.labelsChanged)
        return true
    }

    private static func listVisibility(_ value: String?) -> Label.ListVisibility {
        switch value {
        case "labelHide": .hide
        case "labelShowIfUnread": .showIfUnread
        default: .show
        }
    }

    // MARK: Downloading threads

    /// `threads.get` (full) for each id, a few at a time, written to the store. A thread that vanished (404) is skipped.
    /// Reports "done of total" as they land.
    @discardableResult
    func download(threadIDs: [String]) async throws -> [String] {
        guard !threadIDs.isEmpty else { return [] }
        var stored: [String] = []
        var done = 0
        var next = 0
        // An error or a cancellation leaves the count short: tell the UI the download is over so it never shows a stale "N of M".
        defer { if done < threadIDs.count { emit(.progress(done: threadIDs.count, total: threadIDs.count)) } }
        let client = self.client
        try await withThrowingTaskGroup(of: GmailThread?.self) { group in
            func launch() {
                guard next < threadIDs.count else { return }
                let id = threadIDs[next]
                next += 1
                group.addTask { try await Self.fetchThread(client, id: id) }
            }
            for _ in 0..<min(config.downloadConcurrency, threadIDs.count) { launch() }
            while let result = try await group.next() {
                if let thread = result, try await store(thread: thread) { stored.append(thread.id) }
                done += 1
                emit(.progress(done: done, total: threadIDs.count))
                launch()
            }
        }
        try await reapplyPendingOperations()
        return stored
    }

    private static func fetchThread(_ client: GmailClient, id: String) async throws -> GmailThread? {
        do {
            return try await client.getThread(id: id, format: .full)
        } catch let error as GmailError where error.status == 404 {
            return nil
        }
    }

    /// Writes a thread: its messages, a copy of each message's JSON as the offline body, and the plain-text index.
    private func store(thread: GmailThread) async throws -> Bool {
        let messages = GmailThreadMapper.messages(from: thread, accountID: accountID)
        guard !messages.isEmpty else { return false }
        try await store.upsertThread(
            accountID: accountID, threadID: thread.id, historyID: thread.historyId.flatMap(UInt64.init), messages: messages, replacing: true
        )
        for raw in thread.messages ?? [] {
            if let json = try? JSONEncoder().encode(raw) {
                try await store.storeBody(accountID: accountID, messageID: raw.id, format: .full, data: json, fetchedAt: clock.now())
            }
            let text = GmailThreadMapper.plainText(in: raw.payload)
            if !text.isEmpty { try await store.indexBodyText(accountID: accountID, messageID: raw.id, text: text) }
        }
        return true
    }

    /// A refetched thread carries Gmail's labels, which do not include the user's queued actions yet: put them back.
    func reapplyPendingOperations(touching messageIDs: Set<String>? = nil) async throws {
        for operation in try await store.pendingOperations(accountID: accountID) {
            for change in operation.changes where messageIDs?.contains(change.messageID) ?? true {
                _ = try await store.modifyLabels(accountID: accountID, messageIDs: [change.messageID], add: change.add, remove: change.remove)
            }
        }
    }
}
