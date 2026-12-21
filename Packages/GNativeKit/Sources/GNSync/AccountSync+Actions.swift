import Foundation
import GNCore
import GNGmail
import GNStore

extension AccountSync {
    // MARK: Local actions (optimistic)

    /// Applies a label change to every message of the threads in the store now, journals it, and queues the upload.
    /// Returns the journal entry (what Undo needs), or `nil` when nothing changed.
    @discardableResult
    public func perform(_ kind: OperationKind, threads: [String], add: [String] = [], remove: [String] = []) async throws -> MailOperation? {
        var changes: [OperationChange] = []
        for thread in threads {
            for id in try await store.messageIDs(accountID: accountID, threadID: thread) {
                changes.append(OperationChange(messageID: id, add: add, remove: remove))
            }
        }
        guard let operation = try await store.record(accountID: accountID, kind: kind, changes: changes, now: clock.now()) else { return nil }
        emit(.threadsChanged(threads))
        wake()
        return operation
    }

    @discardableResult
    public func archive(_ threads: [String]) async throws -> MailOperation? {
        try await perform(.archive, threads: threads, remove: [SystemLabel.inbox])
    }

    @discardableResult
    public func trash(_ threads: [String]) async throws -> MailOperation? {
        try await perform(.trash, threads: threads, add: [SystemLabel.trash], remove: [SystemLabel.inbox])
    }

    @discardableResult
    public func reportSpam(_ threads: [String]) async throws -> MailOperation? {
        try await perform(.spam, threads: threads, add: [SystemLabel.spam], remove: [SystemLabel.inbox])
    }

    @discardableResult
    public func markRead(_ threads: [String]) async throws -> MailOperation? {
        try await perform(.markRead, threads: threads, remove: [SystemLabel.unread])
    }

    @discardableResult
    public func markUnread(_ threads: [String]) async throws -> MailOperation? {
        try await perform(.markUnread, threads: threads, add: [SystemLabel.unread])
    }

    @discardableResult
    public func star(_ threads: [String]) async throws -> MailOperation? {
        try await perform(.star, threads: threads, add: [SystemLabel.starred])
    }

    @discardableResult
    public func unstar(_ threads: [String]) async throws -> MailOperation? {
        try await perform(.unstar, threads: threads, remove: [SystemLabel.starred])
    }

    /// Moves threads out of `from` (the Inbox by default) into the label.
    @discardableResult
    public func move(_ threads: [String], to labelID: String, from source: String? = SystemLabel.inbox) async throws -> MailOperation? {
        try await perform(.move, threads: threads, add: [labelID], remove: source.map { [$0] } ?? [])
    }

    // MARK: Undo

    /// Undoes a journal entry. One still waiting never reaches Gmail; one already sent gets an inverse entry that is queued.
    /// Undoing a snooze cancels it. Returns the entry the undo produced (`nil` if nothing was left to change).
    @discardableResult
    public func undo(operationID: Int64) async throws -> MailOperation? {
        let original = try await store.operation(id: operationID)
        let result = try await store.undo(operationID: operationID, now: clock.now())
        for snooze in try await store.snoozes(accountID: accountID) where snooze.operationID == operationID {
            try await store.removeSnooze(accountID: accountID, threadID: snooze.threadID)
        }
        try await announce(threadsOf: original?.changes ?? [])
        wake()
        return result
    }

    /// ⌘Z: undoes the newest undoable action of this account.
    @discardableResult
    public func undoLast() async throws -> MailOperation? {
        guard let latest = try await store.latestUndoableOperation(accountID: accountID) else { return nil }
        return try await undo(operationID: latest.id)
    }

    private func announce(threadsOf changes: [OperationChange]) async throws {
        var threads = Set<String>()
        for change in changes {
            if let message = try await store.message(accountID: accountID, id: change.messageID) { threads.insert(message.threadID) }
        }
        if !threads.isEmpty { emit(.threadsChanged(threads.sorted())) }
    }

    // MARK: Upload

    /// Replays queued actions to Gmail in order, one `batchModify` per distinct label change. Entries younger than `flushDelay` wait
    /// (unless `force`). A transient failure keeps the entry and stops the pass (order matters); a definitive one reverts it
    /// locally and emits `actionFailed`.
    func flushOperations(force: Bool) async {
        guard let queued = try? await store.pendingOperations(accountID: accountID) else { return }
        guard !queued.isEmpty else {
            // Nothing is waiting: a failure count left from an action that is gone (undone, reverted) would only slow the next cycle down.
            flushFailures = 0
            return
        }
        let now = clock.now()
        for operation in queued where force || now.timeIntervalSince(operation.createdAt) >= config.flushDelay {
            do {
                try await store.markInFlight(operationID: operation.id, now: now)
                try await upload(operation)
                try await store.markApplied(operationID: operation.id, now: clock.now())
                flushFailures = 0
            } catch {
                if await handleFlushFailure(error, operation) { return }
            }
        }
    }

    private func upload(_ operation: MailOperation) async throws {
        var groups: [[String]: (change: ModifyLabels, ids: [String])] = [:]
        for change in operation.changes where !change.isEmpty {
            let key = change.add.sorted() + ["|"] + change.remove.sorted()
            var group = groups[key] ?? (ModifyLabels(add: change.add, remove: change.remove), [])
            group.ids.append(change.messageID)
            groups[key] = group
        }
        for group in groups.values {
            for start in stride(from: 0, to: group.ids.count, by: 1_000) {
                try await client.batchModifyMessages(ids: Array(group.ids[start..<min(start + 1_000, group.ids.count)]), group.change)
            }
        }
    }

    /// Returns true when the pass must stop.
    private func handleFlushFailure(_ error: any Error, _ operation: MailOperation) async -> Bool {
        let failure = SyncFailure(error)
        switch failure {
        case .loginExpired:
            try? await store.markFailed(operationID: operation.id, error: failure.message, giveUp: false, now: clock.now())
            setStatus(.loginExpired)
            return true
        case .offline, .rateLimited, .transient:
            let exhausted = operation.attempts + 1 >= config.maxActionAttempts
            try? await store.markFailed(operationID: operation.id, error: failure.message, giveUp: exhausted, now: clock.now())
            if exhausted {
                await reportReverted(operation, failure.message)
                return false
            }
            flushFailures += 1
            if case .offline = failure { setStatus(.offline(lastSync: lastSync)) }
            return true
        case .permanent:
            try? await store.markFailed(operationID: operation.id, error: failure.message, giveUp: true, now: clock.now())
            await reportReverted(operation, failure.message)
            return false
        }
    }

    private func reportReverted(_ operation: MailOperation, _ message: String) async {
        emit(.actionFailed(operationID: operation.id, kind: operation.kind, message: message))
        try? await announce(threadsOf: operation.changes)
    }

    // MARK: Snooze

    /// Takes the threads out of the Inbox now (an undoable archive) and brings them back at `until`. Local, as in the legacy app.
    @discardableResult
    public func snooze(_ threads: [String], until: Date) async throws -> MailOperation? {
        guard !threads.isEmpty else { throw SyncError.invalid("no threads to snooze") }
        guard until > clock.now() else { throw SyncError.invalid("the snooze time has passed") }
        let operation = try await perform(.snooze, threads: threads, remove: [SystemLabel.inbox])
        for thread in threads {
            try await store.save(snooze: Snooze(
                accountID: accountID, threadID: thread, until: until, createdAt: clock.now(),
                restoreLabelIDs: [SystemLabel.inbox, SystemLabel.unread], operationID: operation?.id
            ))
        }
        wake()
        return operation
    }

    /// Cancels the snooze and puts the threads back in the Inbox (not marked unread).
    public func unsnooze(_ threads: [String]) async throws {
        var woken: [String] = []
        for thread in threads {
            guard try await store.snooze(accountID: accountID, threadID: thread) != nil else { continue }
            try await store.removeSnooze(accountID: accountID, threadID: thread)
            woken.append(thread)
        }
        try await perform(.move, threads: woken, add: [SystemLabel.inbox])
    }

    /// Brings back the snoozes whose time has come, as unread Inbox threads.
    func wakeDueSnoozes() async {
        guard let due = try? await store.dueSnoozes(now: clock.now()).filter({ $0.accountID == accountID }), !due.isEmpty else { return }
        var woken: [String] = []
        for snooze in due {
            do {
                try await store.removeSnooze(accountID: accountID, threadID: snooze.threadID)
                try await perform(.move, threads: [snooze.threadID], add: snooze.restoreLabelIDs)
                woken.append(snooze.threadID)
            } catch {
                continue
            }
        }
        if !woken.isEmpty { emit(.snoozeWoke(threadIDs: woken)) }
    }

    /// A new message that lands in the Inbox of a snoozed thread wakes it before its time.
    func wakeSnoozesForNewMail(_ messageIDs: Set<String>) async throws {
        var woken: [String] = []
        for id in messageIDs {
            guard let message = try await store.message(accountID: accountID, id: id), message.labelIDs.contains(SystemLabel.inbox),
                  try await store.snooze(accountID: accountID, threadID: message.threadID) != nil else { continue }
            try await store.removeSnooze(accountID: accountID, threadID: message.threadID)
            woken.append(message.threadID)
        }
        if !woken.isEmpty { emit(.snoozeWoke(threadIDs: woken)) }
    }
}
