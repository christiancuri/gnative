import Foundation
import GNAuth
import GNCore
import GNGmail
import GNSearch
import GNStore
import GNSync
import Synchronization

public enum AppServicesError: Error, Equatable {
    case unknownAccount
    /// The sign-in came back for a different address than the account being reconnected.
    case wrongAccount
    case invalidOrder
}

/// Fans data source updates out to every subscriber. An update names the accounts whose data moved, nothing else.
///
/// Updates are coalesced: the first one goes out at once, and the ones that follow within `interval` leave together as a single update
/// naming the union of their accounts. A page download publishes dozens of events (progress, threads, status); each used to rebuild the
/// window's counters and list, so the main thread never caught up.
final class UpdateHub: Sendable {
    private struct Pending {
        var accounts: Set<AccountID> = []
        var lastFlush: ContinuousClock.Instant?
        var scheduled = false
    }

    private let continuations = Mutex<[UUID: AsyncStream<DataSourceUpdate>.Continuation]>([:])
    private let pending = Mutex(Pending())
    private let interval: Duration

    init(interval: Duration = .milliseconds(80)) { self.interval = interval }

    func stream() -> AsyncStream<DataSourceUpdate> {
        AsyncStream { continuation in
            let id = UUID()
            continuations.withLock { $0[id] = continuation }
            continuation.onTermination = { [weak self] _ in
                self?.continuations.withLock { _ = $0.removeValue(forKey: id) }
            }
        }
    }

    func publish(_ accounts: Set<AccountID>) {
        guard !accounts.isEmpty else { return }
        let now = ContinuousClock.now
        let action: (flush: Set<AccountID>?, wait: Duration?) = pending.withLock { state in
            state.accounts.formUnion(accounts)
            if state.scheduled { return (nil, nil) }
            if let last = state.lastFlush, now - last < interval {
                state.scheduled = true
                return (nil, interval - (now - last))
            }
            state.lastFlush = now
            defer { state.accounts = [] }
            return (state.accounts, nil)
        }
        if let flush = action.flush { deliver(flush) }
        if let wait = action.wait {
            Task { [weak self] in
                try? await Task.sleep(for: wait)
                self?.flushScheduled()
            }
        }
    }

    private func flushScheduled() {
        let flush: Set<AccountID> = pending.withLock { state in
            state.scheduled = false
            state.lastFlush = .now
            defer { state.accounts = [] }
            return state.accounts
        }
        if !flush.isEmpty { deliver(flush) }
    }

    private func deliver(_ accounts: Set<AccountID>) {
        let targets = continuations.withLock { Array($0.values) }
        for continuation in targets { continuation.yield(DataSourceUpdate(changedAccounts: accounts)) }
    }
}

/// The layer between the domain and the UI: the store, the accounts, the sync coordinator, notifications and the badge.
/// Nothing here knows SwiftUI. Every thing it reports carries the account it belongs to.
public actor AppServices {
    public let configuration: AppServicesConfiguration
    let store: MailStore
    let coordinator: SyncCoordinator
    let hub = UpdateHub()
    let codeHub = LoginCodeHub()
    let sendHub = SendUpdateHub()
    let focusMute = FocusMute()
    let preferences: DomainPreferences

    private(set) var accounts: [Account] = []
    var authenticators: [AccountID: AccountAuthenticator] = [:]
    var clients: [AccountID: GmailClient] = [:]
    var needsLogin: Set<AccountID> = []
    var statuses: [AccountID: AccountSyncStatus] = [:]
    var progress: [AccountID: (done: Int, total: Int)] = [:]
    var lastSync: [AccountID: Date] = [:]
    /// When each account last showed it is working (a "syncing" status or a count); the footer ignores work older than `syncStaleAfter`.
    var syncActivity: [AccountID: Date] = [:]
    var syncWatchdogs: [AccountID: Task<Void, Never>] = [:]
    /// What the quota is doing to each account's calls (Gmail's rate limit, a long wait), and since when.
    var quotaWaits: [AccountID: (wait: SyncEvent.Waiting, since: Date)] = [:]
    var delivered: [String: DeliveredNotification] = [:]
    var pump: Task<Void, Never>?
    /// The Google sign-in in progress, if any (`addAccount` or `reauthenticate`). At most one at a time.
    var signInAttempt: (id: UUID, task: Task<SignInResult, any Error>)?

    public init(configuration: AppServicesConfiguration) {
        self.configuration = configuration
        store = configuration.store
        preferences = configuration.preferences
        coordinator = SyncCoordinator(
            store: configuration.store, pushConfig: configuration.pushConfig, transport: configuration.pushTransport,
            deviceID: configuration.deviceID, clock: configuration.clock
        )
    }

    // MARK: Lifecycle

    /// Loads the accounts, finds their credentials in the Keychain and starts syncing each. An account without a credential
    /// is shown as "sign-in expired" and does not sync until `reauthenticate`.
    public func start() async throws {
        startPump()
        if configuration.monitorsSystem { await coordinator.startMonitoringSystem() }
        accounts = preferences.ordered(try await store.accounts()) { $0.id }
        // Views that name an account that is gone (removed while the app was not looking) lose it.
        preferences.views.prune(keeping: accounts.map(\.id))
        for account in accounts { await launch(account) }
        await refreshBadge()
        hub.publish(Set(accounts.map(\.id)))
    }

    /// Stops every sync and push connection (app quit).
    public func shutdown() async {
        await coordinator.shutdown()
        pump?.cancel()
        pump = nil
    }

    /// The coordinator's view: every account offline, some syncing, some needing a login.
    public func globalState() async -> GlobalSyncState {
        await coordinator.state
    }

    public func sync(for id: AccountID) async -> AccountSync? {
        await coordinator.sync(for: id)
    }

    /// Runs a cycle on every account now (pull to refresh, network back).
    public func syncAll() async {
        await coordinator.syncAll()
    }

    /// The sync events of every account (dev tools print their kinds and counts, never their content).
    public nonisolated var syncEvents: AsyncStream<SyncEvent> { coordinator.events }

    public nonisolated var mailStore: MailStore { store }

    public func makeDataSource() -> LiveMainWindowDataSource {
        LiveMainWindowDataSource(services: self, store: store, hub: hub, preferences: preferences)
    }

    public func searchService() -> SearchService {
        SearchService(store: store, clients: clients)
    }

    func launch(_ account: Account) async {
        let key = normalizedAccountKey(account.email)
        guard (try? configuration.tokenStore.load(account: key)) != nil else {
            needsLogin.insert(account.id)
            return
        }
        let authenticator = AccountAuthenticator(
            account: account.email, client: configuration.oauthClient, store: configuration.tokenStore, session: configuration.authSession
        )
        await begin(account, authenticator)
    }

    func begin(_ account: Account, _ authenticator: AccountAuthenticator) async {
        startPump()
        needsLogin.remove(account.id)
        authenticators[account.id] = authenticator
        let client = configuration.makeClient(account, authenticator)
        clients[account.id] = client
        let idToken: @Sendable (Bool) async throws -> String = { force in
            if force { await authenticator.invalidateAccessToken() }
            return try await authenticator.idToken()
        }
        await coordinator.add(account, services: AccountServices(client: client, idToken: idToken, config: configuration.syncConfig))
    }

    // MARK: Accounts

    /// Rail order.
    public func orderedAccounts() -> [Account] { accounts }

    public func account(_ id: AccountID) -> Account? { accounts.first { $0.id == id } }

    /// Runs the Google sign-in and starts syncing the new account, with a colour from the palette. Signing in with an address that is
    /// already here reconnects that account instead of adding a second one. Throws `CancellationError` when the user cancels
    /// (`cancelSignIn()`) or the calling task is cancelled, and `AuthError.timedOut` when the browser never came back.
    @discardableResult
    public func addAccount() async throws -> Account {
        let result = try await runSignIn(loginHint: nil)
        let key = normalizedAccountKey(result.email)
        let authenticator = try await AccountAuthenticator.enroll(
            result, client: configuration.oauthClient, store: configuration.tokenStore, session: configuration.authSession
        )
        if let existing = accounts.first(where: { normalizedAccountKey($0.email) == key }) {
            progress[existing.id] = nil
            await begin(existing, authenticator)
            hub.publish([existing.id])
            return existing
        }
        let account = Account(email: key, name: Self.displayName(for: key), position: accounts.count)
        try await store.save(account: account)
        accounts.append(account)
        preferences.accountOrder = accounts.map(\.id)
        await configuration.colors.assignColor(to: account.id)
        await begin(account, authenticator)
        hub.publish([account.id])
        return account
    }

    /// Signs in again for an account whose login expired. The address must match.
    public func reauthenticate(_ id: AccountID) async throws {
        guard let account = account(id) else { throw AppServicesError.unknownAccount }
        let result = try await runSignIn(loginHint: account.email)
        guard normalizedAccountKey(result.email) == normalizedAccountKey(account.email) else { throw AppServicesError.wrongAccount }
        let authenticator = try await AccountAuthenticator.enroll(
            result, client: configuration.oauthClient, store: configuration.tokenStore, session: configuration.authSession
        )
        statuses[id] = nil
        await begin(account, authenticator)
        hub.publish([id])
    }

    /// Stops the account, deletes its rows, its colour and its Keychain entry. With `revokeAccess` it first calls `users.stop` and then
    /// revokes the refresh token at Google; both can end push or the sign-in on the user's other devices, so they are off by default.
    public func removeAccount(_ id: AccountID, revokeAccess: Bool = false) async throws {
        guard let account = account(id) else { throw AppServicesError.unknownAccount }
        await coordinator.remove(id, purge: true, stopWatch: revokeAccess)
        let authenticator = authenticators[id] ?? AccountAuthenticator(
            account: account.email, client: configuration.oauthClient, store: configuration.tokenStore, session: configuration.authSession
        )
        try await authenticator.signOut(revoke: revokeAccess)
        await configuration.colors.removeColor(of: id)
        preferences.forgetNotificationSetting(for: id)
        accounts.removeAll { $0.id == id }
        preferences.accountOrder = accounts.map(\.id)
        // The account leaves every view; a view left with fewer than two accounts is deleted (the window falls back, see `MailSelectionModel.setViews`).
        preferences.views.prune(keeping: accounts.map(\.id))
        for key in [id] {
            authenticators[key] = nil
            clients[key] = nil
            statuses[key] = nil
            progress[key] = nil
            lastSync[key] = nil
            needsLogin.remove(key)
        }
        let gone = delivered.filter { $0.value.accountID == id }.map(\.key)
        for key in gone { delivered[key] = nil }
        await configuration.notificationCenter.remove(ids: gone)
        await refreshBadge()
        hub.publish([id])
    }

    /// Saves a new rail order. `ids` must be exactly the current accounts.
    public func reorder(_ ids: [AccountID]) async throws {
        guard Set(ids) == Set(accounts.map(\.id)), ids.count == accounts.count else { throw AppServicesError.invalidOrder }
        accounts = ids.compactMap { id in accounts.first { $0.id == id } }
        preferences.accountOrder = ids
        for (position, account) in accounts.enumerated() where account.position != position {
            var moved = account
            moved.position = position
            try await store.save(account: moved)
            accounts[position] = moved
        }
        hub.publish(Set(ids))
    }

    // MARK: Views

    /// The saved views, in rail order.
    public nonisolated var viewStore: AccountViewStore { preferences.views }

    public func views() -> [AccountView] { preferences.views.views }

    /// Saves a view of two or more accounts (`AccountViewError` when the name or the members are not valid).
    @discardableResult
    public func createView(name: String, accountIDs: [AccountID]) throws -> AccountView {
        let view = try preferences.views.create(name: name, accountIDs: accountIDs, railOrder: accounts.map(\.id))
        hub.publish(Set(view.accountIDs))
        return view
    }

    /// Renames a view and/or changes its members.
    @discardableResult
    public func updateView(_ id: AccountViewID, name: String, accountIDs: [AccountID]) throws -> AccountView {
        let old = preferences.views.view(id)
        let view = try preferences.views.update(id, name: name, accountIDs: accountIDs, railOrder: accounts.map(\.id))
        hub.publish(Set(view.accountIDs).union(old?.accountIDs ?? []))
        return view
    }

    public func deleteView(_ id: AccountViewID) {
        let old = preferences.views.view(id)
        if preferences.views.delete(id), let old { hub.publish(Set(old.accountIDs)) }
    }

    /// Moves a view to `index` among the views.
    public func moveView(_ id: AccountViewID, to index: Int) throws {
        try preferences.views.move(id, to: index)
    }

    /// Saves a new order of the views. `ids` must be exactly the existing views.
    public func reorderViews(_ ids: [AccountViewID]) throws {
        try preferences.views.reorder(ids)
    }

    /// The badge of each view circle: the sum of its members' inbox unread counts.
    public func viewUnread() async -> [AccountViewID: Int] {
        let rail = await railAccounts()
        return Dictionary(uniqueKeysWithValues: preferences.views.views.map { ($0.id, $0.unread(in: rail)) })
    }

    static func displayName(for email: String) -> String {
        let local = email.split(separator: "@").first.map(String.init) ?? email
        return local.prefix(1).uppercased() + local.dropFirst()
    }
}
