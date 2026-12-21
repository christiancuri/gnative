import Foundation
import GNCore
import GNStore
import GNSync

extension LiveMainWindowDataSource {
    /// The protocol entry point; the token of the last action stays available through `undoLast()`.
    public func perform(_ action: ThreadAction, on keys: [ThreadKey]) async {
        let token = await performUndoable(action, on: keys)
        setLastUndo(token)
    }

    /// Runs the action through each account's journal (optimistic in the store, queued for Gmail) and returns what the toast's Undo needs.
    public func performUndoable(_ action: ThreadAction, on keys: [ThreadKey]) async -> UndoToken? {
        var operations: [AccountID: [Int64]] = [:]
        var pinned: [ThreadKey] = []
        var unpinned: [ThreadKey] = []
        for (account, threads) in Dictionary(grouping: keys, by: \.accountID) {
            let ids = threads.map(\.threadID)
            switch action {
            case .pin:
                for key in threads where await setPin(true, key) { pinned.append(key) }
            case .unpin:
                for key in threads where await setPin(false, key) { unpinned.append(key) }
            default:
                if let operation = await journal(action, ids, account: account) { operations[account, default: []].append(operation) }
            }
        }
        publish(Set(keys.map(\.accountID)))
        guard !operations.isEmpty || !pinned.isEmpty || !unpinned.isEmpty else { return nil }
        return UndoToken(operations: operations, pinned: pinned, unpinned: unpinned)
    }

    private func journal(_ action: ThreadAction, _ ids: [String], account: AccountID) async -> Int64? {
        guard let sync = await services.sync(for: account) else { return nil }
        let operation: MailOperation?
        switch action {
        case .archive: operation = try? await sync.archive(ids)
        case .trash: operation = try? await sync.trash(ids)
        case .reportSpam: operation = try? await sync.reportSpam(ids)
        case .markRead: operation = try? await sync.markRead(ids)
        case .markUnread: operation = try? await sync.markUnread(ids)
        case .star: operation = try? await sync.star(ids)
        case .unstar: operation = try? await sync.unstar(ids)
        case let .snooze(until): operation = try? await sync.snooze(ids, until: until)
        case .restoreToInbox:
            operation = try? await sync.perform(.move, threads: ids, add: [SystemLabel.inbox], remove: [SystemLabel.trash, SystemLabel.spam])
        case .unsnooze:
            try? await sync.unsnooze(ids)
            operation = nil
        case .pin, .unpin: operation = nil
        }
        return operation?.id
    }

    private func setPin(_ pinned: Bool, _ key: ThreadKey) async -> Bool {
        let already = (try? await store.isPinned(accountID: key.accountID, threadID: key.threadID)) ?? false
        guard already != pinned else { return false }
        if pinned {
            try? await store.pin(accountID: key.accountID, threadID: key.threadID)
        } else {
            try? await store.unpin(accountID: key.accountID, threadID: key.threadID)
        }
        return true
    }

    /// Adds or removes a user label on the threads.
    @discardableResult
    public func setLabel(_ labelID: String, applied: Bool, on keys: [ThreadKey]) async -> UndoToken? {
        var operations: [AccountID: [Int64]] = [:]
        for (account, threads) in Dictionary(grouping: keys, by: \.accountID) {
            guard let sync = await services.sync(for: account) else { continue }
            let ids = threads.map(\.threadID)
            let operation = try? await sync.perform(.label, threads: ids, add: applied ? [labelID] : [], remove: applied ? [] : [labelID])
            if let id = operation?.id { operations[account, default: []].append(id) }
        }
        publish(Set(keys.map(\.accountID)))
        return operations.isEmpty ? nil : UndoToken(operations: operations, pinned: [], unpinned: [])
    }

    /// Moves threads to a label, out of the Inbox.
    @discardableResult
    public func move(_ keys: [ThreadKey], to labelID: String) async -> UndoToken? {
        var operations: [AccountID: [Int64]] = [:]
        for (account, threads) in Dictionary(grouping: keys, by: \.accountID) {
            guard let sync = await services.sync(for: account) else { continue }
            if let operation = try? await sync.move(threads.map(\.threadID), to: labelID) { operations[account, default: []].append(operation.id) }
        }
        publish(Set(keys.map(\.accountID)))
        return operations.isEmpty ? nil : UndoToken(operations: operations, pinned: [], unpinned: [])
    }

    // MARK: Undo

    public func undo(_ token: UndoToken) async {
        for (account, ids) in token.operations {
            guard let sync = await services.sync(for: account) else { continue }
            for id in ids.reversed() { _ = try? await sync.undo(operationID: id) }
        }
        for key in token.pinned { _ = await setPin(false, key) }
        for key in token.unpinned { _ = await setPin(true, key) }
        publish(Set(token.operations.keys).union(token.pinned.map(\.accountID)).union(token.unpinned.map(\.accountID)))
    }

    /// ⌘Z for the last `perform`.
    public func undoLast() async {
        guard let token = takeLastUndo() else { return }
        await undo(token)
    }
}
