import AppKit
import Foundation
import GNAppCore
import GNCore
import GNDesign
import Observation

/// UI state of the main window. All data comes from a `MainWindowDataSource`; selection lives in
/// `MailSelectionModel`. Ids are stable (account id, thread id) so refreshes never move the selection.
@MainActor
@Observable
final class MainWindowModel {
    private(set) var dataSource: any MainWindowDataSource
    let selection: MailSelectionModel
    let colors: AccountColorStore
    /// The saved views (`gn.pref.views`): the services' store with real data, the fixture's own in memory otherwise.
    private(set) var viewStore: AccountViewStore
    let toasts = ToastCenter()
    let calendar: Calendar
    private let clock: @MainActor () -> Date

    private(set) var accounts: [RailAccount] = []
    /// Every saved view, as stored: the Focus filter hides views from the rail (`views`) but never edits or forgets them.
    var savedViews: [AccountView] = []
    /// The Focus filter's visible accounts (`nil`: all of them).
    private(set) var focusVisible: Set<AccountID>?
    /// The view sheet on screen (New View, Edit View).
    var viewSheet: ViewSheet?
    private(set) var mailboxes: [MailboxItem] = []
    private(set) var labels: [AccountID: [SidebarLabel]] = [:]
    private(set) var syncStatus: SyncStatus = .synced(at: Date())
    private(set) var isLoading = true
    private(set) var isRefreshing = false
    /// The services behind the window; `nil` with the fixtures (`GN_FIXTURES=1`).
    private(set) var services: AppServices?
    @ObservationIgnored private var live: LiveMainWindowDataSource?
    @ObservationIgnored private var coordinator: WindowListCoordinator?
    @ObservationIgnored var lastUndo: UndoToken?
    /// With real data, an empty account list means "No Accounts"; the fixtures never show it.
    private(set) var isLive = false
    /// Why the real services could not start (for example, the OAuth client is not configured).
    private(set) var startupProblem: String?
    var isSigningIn = false
    /// Bumped on every new attempt and on Cancel, so a finished attempt never clears the state of a newer one.
    @ObservationIgnored var signInGeneration = 0
    /// Raised when the list reaches its end; the next page is loading.
    private(set) var isLoadingMore = false
    /// The first page of the open mailbox is being fetched (the empty list shows "Loading" instead of "empty").
    private(set) var isOpeningMailbox = false
    @ObservationIgnored private var openingTask: Task<Void, Never>?
    /// Settings › List: what each swipe does (edge swipe, and a long swipe for the secondary action).
    var swipes = ListPreferences()

    /// "Summarize" in ⋯ of the reader header; the main window's reader sets it.
    @ObservationIgnored var summarizeHandler: (ThreadKey) -> Void = { _ in }
    /// What the reader loads conversations from: the fixtures, or the store once the services are attached.
    @ObservationIgnored let conversations = SwitchingConversationProvider()
    /// The AI behind quick replies and summaries (`nil` with the fixtures).
    @ObservationIgnored var assistant: LiveAIComposeService?
    /// Settings › Appearance and Shortcuts, applied at once.
    var messageDarkMode = MessageDarkMode.automatic
    var messageZoom: CGFloat = 1
    var shortcutSet: ShortcutSet = .gnative
    /// The reader showing the open conversation (menu commands act on it).
    @ObservationIgnored weak var activeConversation: ConversationViewModel?
    /// ⌘F-style requests from the menus: focus the search field; open a popover of the reader header.
    private(set) var searchFocusRequest = 0
    var pendingPanel: ReaderPanel?
    var sidebarHidden = false
    var readerHidden = false
    @ObservationIgnored private var scoped: VisibleAccountsDataSource?
    @ObservationIgnored private var exhaustedList: LoadMoreKey?
    /// Marks what the user opens as read, by the setting (`AutoReadController`).
    @ObservationIgnored private(set) var autoRead: AutoReadController?
    @ObservationIgnored private var loadMoreRetryAt = ContinuousClock.now
    @ObservationIgnored private var scrollReportedAt = ContinuousClock.now

    enum ReaderPanel: Equatable { case move, labels }

    var labelSheet: LabelSheet?
    /// Set by the main window (it owns `openWindow`): opens the raw source window, Settings and the print/export of a conversation.
    @ObservationIgnored var openRawSource: (RawSourceID) -> Void = { _ in }
    @ObservationIgnored var openSettingsWindow: () -> Void = {}

    func focusSearch() { searchFocusRequest += 1 }

    /// Focus filter: only these accounts show (nil shows all). A hidden account never stays selected.
    func setFocusVisible(_ accounts: Set<AccountID>?) {
        scoped?.setVisible(accounts)
        services?.setFocusVisibleAccounts(accounts)
        focusVisible = accounts
        if case let .account(id) = selection.scope, let accounts, !accounts.contains(id) { selection.scope = .all }
        Task { await loadAll() }
    }

    /// "Mark as Important" on the selection (Gmail's IMPORTANT label).
    func markImportant() {
        let keys = selection.rows.map(\.key).filter { selection.selected.contains($0) }
        guard let live, !keys.isEmpty else { return }
        Task { await live.setLabel("IMPORTANT", applied: true, on: keys) }
    }

    /// Preference "Next Selection" (Settings › List), applied at once.
    var nextSelection: NextSelection = .rowBelow
    var expandedAccounts: Set<AccountID> = []
    var filter: ListFilter = .all {
        didSet {
            guard filter != oldValue else { return }
            saveCurrentRoute()
            if !routeSuspended { Task { await reloadRows() } }
        }
    }
    var searchText = "" {
        didSet {
            guard searchText != oldValue else { return }
            saveCurrentRoute()
            if !routeSuspended { scheduleSearch() }
        }
    }
    var sort: ListSort = .newest {
        didSet {
            guard sort != oldValue else { return }
            selection.sort = sort
            saveCurrentRoute()
            if !routeSuspended { Task { await reloadRows() } }
        }
    }
    /// Where the user was in each rail entry (SW-71). Saved in the preferences only with real data.
    var routes = RouteStore()
    @ObservationIgnored var routeSuspended = false
    @ObservationIgnored var routeDefaults: UserDefaults?
    @ObservationIgnored var didRestoreRoutes = false
    /// The conversation a restored route reopens once its list has loaded.
    @ObservationIgnored var pendingThread: ThreadKey?
    var searchScope: SearchMailboxScope = .allMail {
        didSet { if searchScope != oldValue { Task { await reloadRows() } } }
    }
    private var searchTask: Task<Void, Never>?
    private var updatesTask: Task<Void, Never>?

    var now: Date { clock() }

    init(
        dataSource: any MainWindowDataSource,
        colors: AccountColorStore,
        viewStore: AccountViewStore,
        calendar: Calendar = .current,
        clock: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.dataSource = dataSource
        self.colors = colors
        self.viewStore = viewStore
        self.calendar = calendar
        self.clock = clock
        selection = MailSelectionModel(accountIDs: [])
        coordinator = makeCoordinator(dataSource)
        wireSelection()
    }

    private func makeCoordinator(_ source: any MainWindowDataSource) -> WindowListCoordinator {
        WindowListCoordinator(selection: selection, dataSource: source) { [weak self] in self?.query ?? ThreadQuery(scope: .all, mailbox: .system(.inbox)) }
    }

    /// A window for real data: it shows the loading skeleton until `attach` gives it the services (or the reason they failed).
    static func live(colors: AccountColorStore) -> MainWindowModel {
        let source = FixtureDataSource(scenario: .empty)
        let model = MainWindowModel(dataSource: source, colors: colors, viewStore: source.viewStore)
        model.isLive = true
        return model
    }

    /// Connects the window to the started services; from here every list, counter and action is the store's.
    func attach(services: AppServices) async {
        self.services = services
        viewStore = services.viewStore
        routeDefaults = .standard
        routes = RouteStore(data: UserDefaults.standard.data(forKey: RouteStore.defaultsKey))
        let source = await services.makeDataSource()
        live = source
        let scoped = VisibleAccountsDataSource(source)
        self.scoped = scoped
        conversations.use(LiveConversationProvider(services: services))
        dataSource = scoped
        coordinator = makeCoordinator(scoped)
        await start()
    }

    #if DEBUG
    /// Captures and previews: the real-data window with no account and no failure.
    func showNoAccounts() { isLoading = false }
    #endif

    func fail(startup message: String) {
        startupProblem = message
        isLoading = false
    }

    /// No accounts yet (real data only).
    var needsAccount: Bool { isLive && !isLoading && accounts.isEmpty }

    // MARK: Loading

    /// Loads everything once and then follows data source updates until cancelled.
    func start() async {
        // With real data the window waits for `attach`; until then it shows the loading skeleton.
        if isLive, services == nil { return }
        updatesTask?.cancel()
        await loadAll()
        let stream = dataSource.updates()
        updatesTask = Task { [weak self] in
            for await update in stream {
                guard let self else { return }
                await self.apply(update)
            }
        }
    }

    func stop() {
        updatesTask?.cancel()
        searchTask?.cancel()
    }

    func loadAll() async {
        accounts = await dataSource.accounts()
        selection.setAccounts(accounts.map(\.id))
        savedViews = viewStore.views
        selection.setViews(views)
        for account in accounts { colors.ensureTint(for: account.id.rawValue) }
        mailboxes = await dataSource.mailboxes()
        for account in accounts { labels[account.id] = await dataSource.labels(for: account.id) }
        if expandedAccounts.isEmpty, let first = accounts.first { expandedAccounts = [first.id] }
        syncStatus = await dataSource.syncStatus()
        restoreLastRouteOnce()
        // A restored view that the Focus filter hides (or that is gone) falls back like a deleted one.
        _ = reconcileViews()
        await reloadRows()
        isLoading = false
        openCurrentMailbox()
    }

    func reloadRows() async {
        let rows = await dataSource.threads(for: query)
        selection.setRows(rows)
        reopenPendingThread()
    }

    /// Applies an update. Counters, labels and status follow every account; the list and the selection only follow the accounts in
    /// view (`WindowListCoordinator`), so mail arriving for another account changes nothing on screen.
    private func apply(_ update: DataSourceUpdate) async {
        let before = Set(accounts.map(\.id))
        await refreshChrome(changed: update.changedAccounts)
        if Set(accounts.map(\.id)) != before {
            selection.setAccounts(accounts.map(\.id))
            // The services already took the removed account out of every view (and deleted the ones left with fewer than two).
            savedViews = viewStore.views
            _ = reconcileViews()
            routes.prune(keeping: accounts.map(\.id), views: savedViews.map(\.id))
            persistRoutes()
            for account in accounts { colors.ensureTint(for: account.id.rawValue) }
            if expandedAccounts.isEmpty, let first = accounts.first { expandedAccounts = [first.id] }
            await reloadRows()
            return
        }
        await coordinator?.apply(update)
    }

    /// Counters, labels and the footer, written only when they differ: assigning an equal value to an `@Observable` property still
    /// invalidates every view that reads it, which used to re-render the sidebar, the rail and the list on every sync event.
    private func refreshChrome(changed: Set<AccountID>) async {
        let newAccounts = await dataSource.accounts()
        let newMailboxes = await dataSource.mailboxes()
        var newLabels: [AccountID: [SidebarLabel]] = [:]
        for id in changed { newLabels[id] = await dataSource.labels(for: id) }
        let newStatus = await dataSource.syncStatus()
        if accounts != newAccounts { accounts = newAccounts }
        if mailboxes != newMailboxes { mailboxes = newMailboxes }
        for (id, value) in newLabels where labels[id] != value { labels[id] = value }
        if syncStatus != newStatus { syncStatus = newStatus }
    }

    /// The next page, when the user scrolls near the end of the list. Once a list has nothing more to load it stops asking (until a
    /// refresh), so reaching the end never starts a load-and-reload cycle.
    func loadMore() {
        guard let live, !isLoadingMore, !isSearching else { return }
        let current = query
        let key = LoadMoreKey(scope: current.scope, mailbox: current.mailbox)
        guard exhaustedList != key, ContinuousClock.now >= loadMoreRetryAt else { return }
        isLoadingMore = true
        let before = selection.rows.count
        Task { [weak self] in
            let more = await live.loadMore(for: current)
            await self?.reloadRows()
            // A load that brought nothing (offline, an error) waits a little before the list may ask again: the list asks whenever the
            // user is at its end, so without this it would retry in a tight loop.
            if let self, self.selection.rows.count == before { self.loadMoreRetryAt = .now + .seconds(3) }
            if !more, self?.query.scope == current.scope, self?.query.mailbox == current.mailbox { self?.exhaustedList = key }
            self?.isLoadingMore = false
        }
    }

    private struct LoadMoreKey: Equatable {
        var scope: AccountScope
        var mailbox: MailboxSelection
    }

    // MARK: Accounts

    /// A click on a notification (or any deep link): switches to the account it names, selects the mailbox and the thread, and brings
    /// the window forward.
    func open(_ intent: NavigationIntent) async {
        saveCurrentRoute()
        routeSuspended = true
        searchText = ""
        filter = .all
        sort = routes.route(for: .account(intent.account)).sort
        await coordinator?.apply(intent)
        routeSuspended = false
        saveCurrentRoute()
        NSApp.activate()
        NSApp.windows.first { $0.canBecomeMain && $0.isVisible }?.makeKeyAndOrderFront(nil)
    }

    func setFavorite(_ favorite: Bool, label: String, account: AccountID) {
        live?.setFavorite(favorite, label: label, account: account)
    }

    var query: ThreadQuery {
        ThreadQuery(scope: selection.scope, mailbox: selection.mailbox, filter: filter, sort: sort, search: searchText, searchScope: searchScope)
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            if Task.isCancelled { return }
            await self?.reloadRows()
        }
    }

    func refresh() async {
        isRefreshing = true
        exhaustedList = nil
        defer { isRefreshing = false }
        if let services {
            await services.syncAll()
        } else {
            try? await Task.sleep(for: .milliseconds(900))
        }
        await loadAll()
    }

    // MARK: Navigation

    /// Drag in the rail: the new order shows at once and is saved (`gn.pref.account-order`), so it survives a relaunch.
    func moveAccount(_ id: AccountID, before target: AccountID) {
        guard id != target, let from = accounts.firstIndex(where: { $0.id == id }) else { return }
        let moved = accounts.remove(at: from)
        let to = accounts.firstIndex { $0.id == target } ?? accounts.endIndex
        accounts.insert(moved, at: to)
        selection.setAccounts(accounts.map(\.id))
        guard let services else { return }
        Task {
            // The rail may show fewer accounts than exist (Focus filter): the saved order is the full list with this one moved.
            let full = await services.orderedAccounts().map(\.id)
            guard let order = Self.reordered(full, moving: id, before: target) else { return }
            try? await services.reorder(order)
        }
    }

    /// `ids` with `id` placed right before `target` (`nil` when either is missing or they are the same).
    nonisolated static func reordered<ID: Hashable>(_ ids: [ID], moving id: ID, before target: ID) -> [ID]? {
        guard id != target, let from = ids.firstIndex(of: id), ids.contains(target) else { return nil }
        var result = ids
        result.remove(at: from)
        result.insert(id, at: result.firstIndex(of: target) ?? result.endIndex)
        return result
    }

    /// Switching rail entries returns to the place each one was left (SW-71); the first visit is Inbox.
    func select(scope: AccountScope) {
        if scope == selection.scope {
            searchText = ""
        } else {
            saveCurrentRoute()
            applyRoute(of: scope)
        }
        Task { await reloadRows() }
        openCurrentMailbox()
    }

    func select(mailbox: MailboxSelection) {
        selection.mailbox = mailbox
        searchText = ""
        saveCurrentRoute()
        Task { await reloadRows() }
        openCurrentMailbox()
    }

    /// ⌃1…⌃9 jump to the account at that rail position; ⌃0 shows all accounts.
    func selectAccount(atRailIndex index: Int) {
        if index == 0 {
            select(scope: .all)
        } else if accounts.indices.contains(index - 1) {
            select(scope: .account(accounts[index - 1].id))
        }
    }

    // MARK: Derived

    var tintFor: (AccountID) -> AccountTint {
        { [colors] id in colors.tint(for: id.rawValue) ?? AccountPalette.entries[0].tint }
    }

    func account(_ id: AccountID) -> RailAccount? { accounts.first { $0.id == id } }

    var totalUnread: Int { accounts.reduce(0) { $0 + $1.unread } }

    var isSearching: Bool { query.isSearch }

    var isOffline: Bool {
        if case .offline = syncStatus { return true }
        return false
    }

    var expiredAccounts: [RailAccount] { accounts.filter { $0.connection == .signInExpired } }

    var listTitle: String {
        if isSearching { return "Search for “\(searchText.trimmingCharacters(in: .whitespaces))”" }
        switch selection.mailbox {
        case let .system(box):
            guard box == .inbox else { return box.title }
            switch selection.scope {
            case .all: return "Unified Inbox"
            case let .view(id): return view(id)?.name ?? box.title
            case .account: return box.title
            }
        case let .label(account, id):
            return labels[account]?.first { $0.id == id }?.name ?? "Label"
        }
    }

    var listSubtitle: String {
        let rows = selection.rows
        if isSearching { return rows.count == 1 ? "1 result" : "\(rows.count) results" }
        let unread = rows.filter(\.isUnread).count
        return unread > 0 ? "\(unread) unread" : ""
    }

    var sidebarTitle: String {
        switch selection.scope {
        case .all: "All accounts"
        case let .account(id): account(id)?.name ?? "Account"
        case let .view(id): view(id)?.name ?? "View"
        }
    }

    var sidebarSubtitle: String {
        switch selection.scope {
        case .all: "\(accounts.count) Gmail accounts"
        case let .account(id): account(id)?.email ?? ""
        case let .view(id): view(id).map { $0.accountIDs.count == 1 ? "1 account" : "\($0.accountIDs.count) accounts" } ?? ""
        }
    }

    /// Tint of the scope used by empty states and the search box (neutral for "all accounts").
    var scopeTint: AccountTint? {
        if case let .account(id) = selection.scope { return tintFor(id) }
        return nil
    }

    // MARK: Actions

    func perform(_ action: ThreadAction, on keys: [ThreadKey]) {
        guard !keys.isEmpty else { return }
        let rows = selection.rows.filter { keys.contains($0.key) }
        let removes = action == .archive || action == .trash || action == .reportSpam
        if removes, let next = nextSelectionTarget(after: keys) { selection.selectOnly(next) }
        guard let live else {
            Task { await dataSource.perform(action, on: keys) }
            if removes, let first = rows.first {
                showUndo(action, rows: rows, first: first) { [dataSource] in await dataSource.perform(.restoreToInbox, on: keys) }
            }
            return
        }
        Task { [weak self] in
            let token = await live.performUndoable(action, on: keys)
            guard let self else { return }
            guard removes, let first = rows.first else {
                if token != nil { lastUndo = token }
                return
            }
            guard let token else {
                let message = "Couldn’t \(Self.verb(action).lowercased()) the conversation."
                let request = ToastRequest(kind: .failure, message: message, accountID: first.key.accountID, actionTitle: "Retry", duration: 8)
                toasts.show(request) { [weak self] in self?.perform(action, on: keys) }
                return
            }
            lastUndo = token
            showUndo(action, rows: rows, first: first) { await live.undo(token) }
        }
    }

    var canUndo: Bool { lastUndo != nil }

    /// ⌘Z: takes back the last action.
    func undoLastAction() {
        guard let live, let token = lastUndo else { return }
        lastUndo = nil
        Task { await live.undo(token) }
    }

    func markAllRead() {
        perform(.markRead, on: selection.rows.filter(\.isUnread).map(\.key))
    }
}

extension MainWindowModel {
    /// A change of the open conversation saves the route and, by the "Mark as read" setting, marks it read.
    func wireSelection() {
        let autoRead = AutoReadController(selection: selection) { [weak self] keys in self?.perform(.markRead, on: keys) }
        autoRead.isAppActive = { NSApp.isActive }
        self.autoRead = autoRead
        selection.onFocusChange = { [weak self] in
            self?.saveCurrentRoute()
            self?.autoRead?.focusChanged()
        }
    }

    /// Applies "Mark as read" from Settings › Reading.
    func applyReading(_ reading: ReadingPreferences) {
        autoRead?.policy = reading.markRead
        autoRead?.delay = TimeInterval(reading.markReadDelaySeconds)
    }

    /// Opening a mailbox or label that was never read fetches its first page at once, whatever the sync cycle is doing.
    func openCurrentMailbox() {
        openingTask?.cancel()
        guard let live, !isSearching else {
            isOpeningMailbox = false
            return
        }
        let current = query
        isOpeningMailbox = true
        openingTask = Task { [weak self] in
            await live.openMailbox(for: current)
            guard !Task.isCancelled, let self else { return }
            if self.query.scope == current.scope, self.query.mailbox == current.mailbox { await self.reloadRows() }
            self.isOpeningMailbox = false
        }
    }

    /// Tells the sync the list is moving, at most once a second.
    func noteScroll() {
        guard let live, ContinuousClock.now >= scrollReportedAt else { return }
        scrollReportedAt = .now + .seconds(1)
        Task { await live.noteListActivity() }
    }
}
