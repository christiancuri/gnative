import Foundation
import GNCore

/// Saved views (SW-81): a named group of two or more accounts with its own circle in the rail.
extension AccountScope {
    /// "All accounts" and a view show the mail of several accounts together (with a counter per account).
    var isUnified: Bool {
        switch self {
        case .all, .view: true
        case .account: false
        }
    }
}

extension MainWindowModel {
    /// The view sheet on screen (the rail's "+" menu and File › New View open it; the view's context menu edits).
    enum ViewSheet: Identifiable, Equatable {
        case create
        case edit(AccountViewID)

        var id: String {
            switch self {
            case .create: "create"
            case let .edit(id): "edit/\(id.rawValue)"
            }
        }
    }

    /// A view needs two accounts, so with fewer there is nothing to group.
    var canCreateView: Bool { accounts.count >= AccountView.minMembers }

    /// Why "Add View…" is off (`nil` when it is on).
    var addViewDisabledReason: String? { canCreateView ? nil : "Add a second account first." }

    func showNewViewSheet() {
        guard canCreateView else { return }
        viewSheet = .create
    }

    /// Saves a view and opens it. Throws `AccountViewError` when the name or the members are not valid.
    func createView(name: String, accountIDs: [AccountID]) async throws {
        let created: AccountView
        if let services {
            created = try await services.createView(name: name, accountIDs: accountIDs)
        } else {
            created = try viewStore.create(name: name, accountIDs: accountIDs, railOrder: accounts.map(\.id))
        }
        savedViews = viewStore.views
        _ = reconcileViews()
        select(scope: .view(created.id))
    }

    /// Renames a view and/or changes its members. Members the Focus filter hides are not in the sheet; they stay in the view.
    func updateView(_ id: AccountViewID, name: String, accountIDs: [AccountID]) async throws {
        let hidden = (savedViews.first { $0.id == id }?.accountIDs ?? []).filter { member in !accounts.contains { $0.id == member } }
        let members = accountIDs + hidden
        if let services {
            try await services.updateView(id, name: name, accountIDs: members)
        } else {
            try viewStore.update(id, name: name, accountIDs: members, railOrder: accounts.map(\.id))
        }
        await reloadViews()
    }

    /// Deletes a view; no mail is touched. A selected view falls back to "All accounts".
    func deleteView(_ id: AccountViewID) async {
        if let services { await services.deleteView(id) } else { viewStore.delete(id) }
        await reloadViews()
    }

    /// Drag in the rail: `id` goes right before `target` among the views; the order is saved.
    func moveView(_ id: AccountViewID, before target: AccountViewID) {
        guard let order = Self.reordered(savedViews.map(\.id), moving: id, before: target) else { return }
        try? viewStore.reorder(order)
        savedViews = viewStore.views
    }

    /// "Mark All as Read" of a view: every unread conversation in its members' inboxes.
    func markAllRead(view: AccountView) {
        let query = ThreadQuery(scope: .view(view.id), mailbox: .system(.inbox), filter: .unread)
        Task {
            let keys = await dataSource.threads(for: query).map(\.key)
            if !keys.isEmpty { perform(.markRead, on: keys) }
        }
    }

    /// The views the rail shows (with the Focus filter, only their visible members; none without one).
    var views: [AccountView] { focusVisible.map { AccountViewRules.applyingFocus(savedViews, visible: $0) } ?? savedViews }

    func view(_ id: AccountViewID) -> AccountView? { views.first { $0.id == id } }

    /// The badge of a view circle: the sum of its members' inbox unread counts (what their own circles show).
    func unread(of view: AccountView) -> Int { view.unread(in: accounts) }

    /// The accounts of the scope on screen, in rail order (all of them for "All accounts").
    var scopeAccounts: [RailAccount] { accounts.filter { selection.includes($0.id) } }

    /// The sidebar's mailbox list for the scope on screen: a view only counts its members.
    var scopedMailboxes: [MailboxItem] {
        guard case .view = selection.scope else { return mailboxes }
        let members = selection.visibleAccountIDs
        return mailboxes.map { $0.restricted(to: members) }
    }

    /// Puts the saved views in the selection after a change. A selected view that is gone (or hidden) falls back, and its place on
    /// screen is the fallback's saved route. Returns whether the list on screen has to be loaded again.
    func reconcileViews() -> Bool {
        let scopeBefore = selection.scope
        let membersBefore = selection.visibleAccountIDs
        selection.setViews(views)
        if selection.scope != scopeBefore {
            applyRoute(of: selection.scope)
            return true
        }
        return selection.visibleAccountIDs != membersBefore
    }

    /// Reads the saved views again (after the sheet or the context menu changed them) and reloads what the change touched.
    func reloadViews() async {
        savedViews = viewStore.views
        if reconcileViews() {
            await reloadRows()
            openCurrentMailbox()
        }
    }
}
