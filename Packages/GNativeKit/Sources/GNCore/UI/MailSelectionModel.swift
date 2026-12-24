import Foundation
import Observation

/// Selection state of the main window: scope, mailbox and selected threads, all by stable id.
///
/// An update that only brings changes of other accounts leaves the visible list and the selection
/// untouched (see `applyRows(_:forAccounts:)`).
@MainActor
@Observable
public final class MailSelectionModel {
    public var scope: AccountScope {
        didSet {
            guard scope != oldValue else { return }
            clearSelection()
            rows = []
        }
    }

    public var mailbox: MailboxSelection {
        didSet {
            guard mailbox != oldValue else { return }
            clearSelection()
            rows = []
        }
    }

    /// Every account of the window, in rail order.
    /// Order of `rows` (set by the model that loads them).
    public var sort: ListSort = .newest
    public private(set) var accountIDs: [AccountID]
    /// The saved views (what a `.view` scope resolves against), in rail order. With the focus filter on, the window passes the filtered ones.
    public private(set) var views: [AccountView]
    /// Rows of the visible list, newest first (pinned rows first).
    public private(set) var rows: [ThreadRow] = []
    public private(set) var selected: Set<ThreadKey> = []
    /// The conversation shown in the reader (the last single or toggled selection).
    public private(set) var focused: ThreadKey? {
        didSet { if focused != oldValue { onFocusChange?() } }
    }

    /// Called when the open conversation changes (the window model saves the route of the rail entry).
    @ObservationIgnored public var onFocusChange: (() -> Void)?
    private var anchor: ThreadKey?

    public init(accountIDs: [AccountID], views: [AccountView] = [], scope: AccountScope = .all, mailbox: MailboxSelection = .system(.inbox)) {
        self.accountIDs = accountIDs
        self.views = views
        self.scope = scope
        self.mailbox = mailbox
    }

    /// Accounts whose rows are in the visible list.
    public var visibleAccountIDs: Set<AccountID> {
        switch scope {
        case .all: Set(accountIDs)
        case let .account(id): [id]
        case let .view(id): Set(views.first { $0.id == id }?.members(among: accountIDs) ?? [])
        }
    }

    /// Whether `id` is in the scope on screen.
    public func includes(_ id: AccountID) -> Bool { visibleAccountIDs.contains(id) }

    public var isMultiSelection: Bool { selected.count > 1 }

    public func setAccounts(_ ids: [AccountID]) {
        accountIDs = ids
        switch scope {
        case .all: break
        case let .account(id): if !ids.contains(id) { scope = .all }
        case .view: if visibleAccountIDs.isEmpty { scope = AccountViewRules.fallbackScope(accountIDs: ids) }
        }
    }

    /// Replaces the saved views. A selected view that is gone, or has no member left, falls back to the single remaining account or to
    /// "All accounts". A selected view whose members changed clears the list and the selection: the window loads it again.
    public func setViews(_ newViews: [AccountView]) {
        let before = visibleAccountIDs
        views = newViews
        guard case .view = scope else { return }
        if visibleAccountIDs.isEmpty {
            scope = AccountViewRules.fallbackScope(accountIDs: accountIDs)
        } else if visibleAccountIDs != before {
            clearSelection()
            rows = []
        }
    }

    // MARK: Selection

    public func selectOnly(_ key: ThreadKey) {
        selected = [key]
        focused = key
        anchor = key
    }

    /// ⌘-click.
    public func toggle(_ key: ThreadKey) {
        if selected.contains(key) {
            selected.remove(key)
            if focused == key { focused = selected.first }
        } else {
            selected.insert(key)
            focused = key
        }
        anchor = key
    }

    /// ⇧-click: selects the range between the anchor and `key` in the visible order.
    public func extend(to key: ThreadKey) {
        guard let anchor, let from = rows.firstIndex(where: { $0.key == anchor }), let to = rows.firstIndex(where: { $0.key == key }) else {
            selectOnly(key)
            return
        }
        selected = Set(rows[min(from, to)...max(from, to)].map(\.key))
        focused = key
    }

    public func clearSelection() {
        selected = []
        focused = nil
        anchor = nil
    }

    /// J / K: moves the single selection by `offset` rows.
    public func moveFocus(by offset: Int) {
        guard !rows.isEmpty else { return }
        let current = focused.flatMap { key in rows.firstIndex { $0.key == key } }
        let next = min(max((current ?? (offset > 0 ? -1 : rows.count)) + offset, 0), rows.count - 1)
        selectOnly(rows[next].key)
    }

    // MARK: Rows

    /// Replaces the visible list (scope, mailbox, filter or search changed). Drops selected threads that are gone.
    public func setRows(_ newRows: [ThreadRow]) {
        // Equal rows are not assigned: it would re-render the list for nothing.
        if rows != newRows { rows = newRows }
        pruneSelection()
    }

    /// Applies fresh rows for `accounts` only. Returns `false`, changing nothing, when none of them is visible.
    @discardableResult
    public func applyRows(_ fresh: [ThreadRow], forAccounts accounts: Set<AccountID>) -> Bool {
        guard !accounts.isDisjoint(with: visibleAccountIDs) else { return false }
        let relevant = accounts.intersection(visibleAccountIDs)
        let kept = rows.filter { !relevant.contains($0.key.accountID) }
        let incoming = fresh.filter { relevant.contains($0.key.accountID) }
        let oldestFirst = sort == .oldest
        let merged = (kept + incoming).sorted { Self.listOrder($0, $1, oldestFirst: oldestFirst) }
        if rows != merged { rows = merged }
        pruneSelection()
        return true
    }

    /// Pinned first, then newest first; ties broken by id so the order is stable.
    public nonisolated static func listOrder(_ lhs: ThreadRow, _ rhs: ThreadRow, oldestFirst: Bool = false) -> Bool {
        if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
        if lhs.date != rhs.date { return oldestFirst ? lhs.date < rhs.date : lhs.date > rhs.date }
        return (lhs.key.accountID.rawValue, lhs.key.threadID) < (rhs.key.accountID.rawValue, rhs.key.threadID)
    }

    private func pruneSelection() {
        let present = Set(rows.map(\.key))
        let kept = selected.intersection(present)
        if kept != selected { selected = kept }
        if let focused, !present.contains(focused) { self.focused = selected.first }
        if let anchor, !present.contains(anchor) { self.anchor = selected.first }
    }
}
