import Foundation
import GNCore

/// Per-entry route state (SW-71): the rail entry's mailbox, open conversation, filter, sort and search are saved when the user
/// leaves and put back when they return. Only the entry that changes is written, so a notification for one account never touches
/// another's route.
extension MainWindowModel {
    func currentRoute() -> AccountRoute {
        AccountRoute(mailbox: selection.mailbox, thread: selection.focused, filter: filter, sort: sort, search: searchText)
    }

    func saveCurrentRoute() {
        guard !routeSuspended else { return }
        routes.save(currentRoute(), for: selection.scope)
        routes.setActive(selection.scope)
        persistRoutes()
    }

    func persistRoutes() {
        guard let routeDefaults else { return }
        if let data = routes.encoded() { routeDefaults.set(data, forKey: RouteStore.defaultsKey) }
    }

    /// Puts `scope` on screen with its saved route (Inbox on a first visit; a deleted label falls back to Inbox). The list reloads after.
    func applyRoute(of scope: AccountScope) {
        let route = routes.validated(routes.route(for: scope)) { [labels] account, id in
            guard let known = labels[account] else { return true }
            return known.contains { $0.id == id }
        }
        routeSuspended = true
        selection.scope = scope
        selection.mailbox = route.mailbox.selection
        filter = route.filter
        sort = route.sort
        searchText = route.search
        routeSuspended = false
        pendingThread = route.thread
        routes.setActive(scope)
        persistRoutes()
    }

    /// At launch, goes back to the entry the user was on (real data only), once the accounts are known.
    func restoreLastRouteOnce() {
        guard !didRestoreRoutes else { return }
        didRestoreRoutes = true
        routes.prune(keeping: accounts.map(\.id), views: savedViews.map(\.id))
        guard routeDefaults != nil, let scope = routes.activeScope else { return }
        applyRoute(of: scope)
    }

    /// The thread of a restored route, if it is still in the list; otherwise nothing is selected.
    func reopenPendingThread() {
        guard let key = pendingThread else { return }
        pendingThread = nil
        guard selection.focused == nil, selection.rows.contains(where: { $0.key == key }) else { return }
        // Putting the open conversation back at launch is not the user opening it: it stays unread.
        autoRead?.isSuppressed = true
        selection.selectOnly(key)
        autoRead?.isSuppressed = false
    }
}
