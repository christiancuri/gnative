import Foundation
import GNCore
import GNGmail
import GNSearch
import GNStore
import os

/// Mailboxes that are not one Gmail label. Their page state is stored under these keys in `mailbox_pages`.
public enum SyntheticMailbox {
    /// All Mail: `threads.list` with no label.
    public static let allMail = "ALL"
}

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
        // The busy count is kept outside the deadline: a load that hangs and is abandoned must still release the prefetch.
        foregroundBusy += 1
        defer { foregroundBusy -= 1 }
        noteUserActivity()
        return try await timedPageLoad(labelID: labelID, restart: false, what: "load more")
    }

    /// A page load under the operation deadline. A failure, a timeout included, shows in the account's status; success leaves it alone.
    private func timedPageLoad(labelID: String, restart: Bool, what: StaticString) async throws -> MailboxPageResult {
        let started = clock.now()
        let tag = GNLog.tag(labelID)
        GNLog.pages.info("\(what, privacy: .public) start label=\(tag, privacy: .public)")
        do {
            let page = try await clock.withDeadline(config.operationDeadline) { try await self.loadPage(labelID: labelID, restart: restart) }
            let seconds = clock.now().timeIntervalSince(started)
            let count = page.threadIDs.count
            GNLog.pages.info(
                "\(what, privacy: .public) done label=\(tag, privacy: .public) threads=\(count, privacy: .public) s=\(seconds, privacy: .public)"
            )
            return page
        } catch {
            GNLog.pages.error("\(what, privacy: .public) failed label=\(tag, privacy: .public): \(logText(error), privacy: .public)")
            if !(error is CancellationError) { fail(with: error) }
            throw error
        }
    }

    /// The user opened a mailbox or label: reads its first page now (bulk lane, apart from any cycle) if it was never read. Returns the page,
    /// or `nil` when there was nothing to do (already read, or being read).
    @discardableResult
    public func openMailbox(_ labelID: String) async throws -> MailboxPageResult? {
        guard !openingMailboxes.contains(labelID), try await store.mailboxPage(accountID: accountID, labelID: labelID) == nil else { return nil }
        openingMailboxes.insert(labelID)
        foregroundBusy += 1
        defer {
            openingMailboxes.remove(labelID)
            foregroundBusy -= 1
        }
        noteUserActivity()
        return try await timedPageLoad(labelID: labelID, restart: true, what: "open mailbox")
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
        let size = restart ? (config.firstPageSize ?? config.pageSize) : config.pageSize
        // All Mail is the listing with no label: Gmail leaves Spam and Trash out of it unless asked.
        let labels = labelID == SyntheticMailbox.allMail ? [] : [labelID]
        let params = ListParams(labelIds: labels, maxResults: size, pageToken: token, includeSpamTrash: isBin)
        let list = try await client.listThreads(params)
        let ids = list.threads.map(\.id)
        var missing: [String] = []
        for id in ids {
            if force { missing.append(id) } else if try await store.thread(accountID: accountID, id: id) == nil { missing.append(id) }
        }
        try await download(threadIDs: missing)
        try await store.setMailboxPage(MailboxSyncPage(accountID: accountID, labelID: labelID, nextPageToken: list.nextPageToken, updatedAt: clock.now()))
        heartbeat.beat()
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

    /// The headers a list row and the store need; `metadata` answers carry nothing else.
    static let listHeaders = [
        "From", "To", "Cc", "Bcc", "Reply-To", "Subject", "Date", "Message-ID", "In-Reply-To", "References", "List-Id", "Content-Type",
    ]

    /// `threads.get` for each id, a few at a time, written to the store. A thread that vanished (404) is skipped.
    /// Pages download as `metadata` (headers, snippet and labels: 40 quota units instead of 120) and in the bulk quota lane; a thread whose
    /// bodies are already stored is refetched in full, so a change to it does not drop them. `forceFull` (a conversation being opened)
    /// downloads the bodies in the interactive lane and reports no count. Reports "done of total" as threads land.
    @discardableResult
    func download(threadIDs: [String], forceFull: Bool = false) async throws -> [String] {
        guard !threadIDs.isEmpty else { return [] }
        // A conversation being opened is the user's own work, not a sync: it never turns a quiet poll cycle into a visible "Syncing…".
        if !forceFull { revealCycle() }
        var formats: [String: MessageFormat] = [:]
        for id in threadIDs { formats[id] = forceFull ? .full : (await hasStoredBodies(thread: id) ? .full : .metadata) }
        let lane: QuotaLane = forceFull ? .interactive : .bulk
        let reports = !forceFull
        var stored: [String] = []
        var done = 0
        var next = 0
        // An error or a cancellation leaves the count short: tell the UI the download is over so it never shows a stale "N of M".
        defer { if reports, done < threadIDs.count { emit(.progress(done: threadIDs.count, total: threadIDs.count)) } }
        let client = self.client
        try await withThrowingTaskGroup(of: (GmailThread, MessageFormat)?.self) { group in
            func launch() {
                guard next < threadIDs.count else { return }
                let id = threadIDs[next]
                let format = formats[id] ?? .metadata
                next += 1
                group.addTask { try await QuotaLane.$current.withValue(lane) { try await Self.fetchThread(client, id: id, format: format) } }
            }
            for _ in 0..<min(config.downloadConcurrency, threadIDs.count) { launch() }
            while let result = try await group.next() {
                if let (thread, format) = result, try await store(thread: thread, full: format == .full) { stored.append(thread.id) }
                done += 1
                heartbeat.beat()
                if reports { emit(.progress(done: done, total: threadIDs.count)) }
                launch()
            }
        }
        try await reapplyPendingOperations()
        return stored
    }

    private func hasStoredBodies(thread id: String) async -> Bool {
        guard let messages = try? await store.messages(accountID: accountID, threadID: id) else { return false }
        for message in messages {
            let body = try? await store.body(accountID: accountID, messageID: message.id, format: .full)
            if body != nil { return true }
        }
        return false
    }

    static func fetchThread(_ client: GmailClient, id: String, format: MessageFormat) async throws -> (GmailThread, MessageFormat)? {
        do {
            return (try await client.getThread(id: id, format: format, headers: listHeaders), format)
        } catch let error as GmailError where error.status == 404 {
            return nil
        }
    }

    /// Makes sure the bodies of a conversation are stored (the reader needs them): a thread listed from a page has only its headers and
    /// snippet. Runs in the interactive quota lane, so opening a conversation never waits behind a page download.
    public func loadFullThread(id: String) async throws {
        let messages = try await store.messages(accountID: accountID, threadID: id)
        var complete = !messages.isEmpty
        for message in messages where try await store.body(accountID: accountID, messageID: message.id, format: .full) == nil {
            complete = false
            break
        }
        guard !complete else { return }
        foregroundBusy += 1
        defer { foregroundBusy -= 1 }
        let started = clock.now()
        let tag = GNLog.tag(id)
        GNLog.pages.info("full thread start thread=\(tag, privacy: .public)")
        do {
            // Only the deadline ends a hung fetch; the footer is never involved (no status, no count), so nothing is left on screen.
            _ = try await clock.withDeadline(config.threadOpenDeadline) { try await self.download(threadIDs: [id], forceFull: true) }
        } catch {
            GNLog.pages.error("full thread failed thread=\(tag, privacy: .public): \(logText(error), privacy: .public)")
            throw error
        }
        let seconds = clock.now().timeIntervalSince(started)
        GNLog.pages.info("full thread done thread=\(tag, privacy: .public) seconds=\(seconds, privacy: .public)")
        emit(.threadsChanged([id]))
    }

    /// Writes a thread: its messages and, for a `full` answer, a copy of each message's JSON as the offline body and the plain-text index.
    func store(thread: GmailThread, full: Bool) async throws -> Bool {
        let messages = GmailThreadMapper.messages(from: thread, accountID: accountID)
        guard !messages.isEmpty else { return false }
        try await store.upsertThread(
            accountID: accountID, threadID: thread.id, historyID: thread.historyId.flatMap(UInt64.init), messages: messages, replacing: true
        )
        guard full else { return true }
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
