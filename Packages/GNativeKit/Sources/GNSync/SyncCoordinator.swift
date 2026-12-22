import Foundation
import GNCore
import GNGmail
import GNPush
import GNStore

/// What the app shows about sync as a whole.
public struct GlobalSyncState: Sendable, Equatable {
    /// Every account is offline (and there is at least one).
    public var isOffline = false
    /// Some account is running a cycle.
    public var isSyncing = false
    /// Some account needs a new sign-in.
    public var needsLogin = false
}

/// What the coordinator needs to run an account: its Gmail client and, for push, a way to get the ID token.
public struct AccountServices: Sendable {
    public var client: GmailClient
    /// `forceRefresh`: the relay refused the previous token. `nil` keeps push off for this account.
    public var idToken: (@Sendable (_ forceRefresh: Bool) async throws -> String)?
    public var config: SyncConfig

    public init(client: GmailClient, idToken: (@Sendable (_ forceRefresh: Bool) async throws -> String)? = nil, config: SyncConfig = SyncConfig()) {
        self.client = client
        self.idToken = idToken
        self.config = config
    }
}

/// Creates and tears down the per-account sync actors (and their push connections), merges their events and keeps the global state.
public actor SyncCoordinator {
    public nonisolated let events: AsyncStream<SyncEvent>
    public nonisolated let globalStates: AsyncStream<GlobalSyncState>

    private let store: MailStore
    private let pushConfig: PushConfig
    private let transport: any PushTransport
    private let deviceID: String
    private let clock: SyncClock
    private let pushRestartAfter: TimeInterval
    private let eventContinuation: AsyncStream<SyncEvent>.Continuation
    private let stateContinuation: AsyncStream<GlobalSyncState>.Continuation

    private struct Entry {
        var sync: AccountSync
        var push: PushClient?
        var tasks: [Task<Void, Never>]
    }

    private var entries: [AccountID: Entry] = [:]
    private var statuses: [AccountID: AccountSyncStatus] = [:]
    private var lastState = GlobalSyncState()
    private var systemTask: Task<Void, Never>?

    public init(
        store: MailStore,
        pushConfig: PushConfig = PushConfig(),
        transport: any PushTransport = URLSessionPushTransport(),
        deviceID: String = DeviceIdentity.stableID(),
        clock: SyncClock = .system,
        pushRestartAfter: TimeInterval = 600
    ) {
        self.pushRestartAfter = pushRestartAfter
        self.store = store
        self.pushConfig = pushConfig
        self.transport = transport
        self.deviceID = deviceID
        self.clock = clock
        (events, eventContinuation) = AsyncStream<SyncEvent>.makeStream(bufferingPolicy: .unbounded)
        (globalStates, stateContinuation) = AsyncStream<GlobalSyncState>.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    // MARK: Accounts

    public var accountIDs: [AccountID] { entries.keys.sorted() }
    public var state: GlobalSyncState { lastState }

    public func sync(for id: AccountID) -> AccountSync? { entries[id]?.sync }

    /// Starts syncing an account (replacing a running actor for the same id). The account must exist in the store.
    @discardableResult
    public func add(_ account: Account, services: AccountServices) async -> AccountSync {
        if entries[account.id] != nil { await remove(account.id) }
        let sync = AccountSync(accountID: account.id, client: services.client, store: store, config: services.config, clock: clock)
        var tasks: [Task<Void, Never>] = []
        let events = sync.events
        tasks.append(Task { [weak self] in
            for await event in events { await self?.forward(event) }
        })
        var push: PushClient?
        if services.config.watchTopic != nil, let token = services.idToken {
            let client = PushClient(email: account.email, deviceID: deviceID, config: pushConfig, transport: transport, token: token)
            push = client
            let signals = client.signals
            let restartAfter = pushRestartAfter
            let sleep = clock.sleep
            tasks.append(Task {
                for await signal in signals {
                    await Self.handle(signal, sync: sync)
                    // The relay refused the client for good (or another install took the device id): try again later, as the old app
                    // did. Polling carries the account meanwhile. A stop we asked for is no reason to restart.
                    if case let .state(.stopped(reason)) = signal, reason != .stopped {
                        Task {
                            try? await sleep(restartAfter)
                            if !Task.isCancelled { await client.start() }
                        }
                    }
                }
            })
        }
        entries[account.id] = Entry(sync: sync, push: push, tasks: tasks)
        statuses[account.id] = .idle(lastSync: nil)
        await sync.start()
        await push?.start()
        publishState()
        return sync
    }

    /// Stops an account: its loop and push connection end, and (with `purge`) its rows leave the store. `stopWatch` also calls
    /// `users.stop`, which ends push for the whole mailbox and so for the user's other devices: only when the user asked for it.
    public func remove(_ id: AccountID, purge: Bool = false, stopWatch: Bool = false) async {
        guard let entry = entries.removeValue(forKey: id) else { return }
        statuses[id] = nil
        await entry.push?.stop()
        await entry.sync.stop(stopWatch: stopWatch)
        for task in entry.tasks { _ = await task.value }
        if purge { try? await store.removeAccount(id: id) }
        publishState()
    }

    /// Stops everything (app quit). Never calls `users.stop`: other devices on the same mailbox keep their push.
    public func shutdown() async {
        systemTask?.cancel()
        for id in accountIDs { await remove(id) }
        eventContinuation.finish()
        stateContinuation.finish()
    }

    // MARK: Triggers

    /// Runs a cycle on every account now.
    public func syncAll() async {
        for entry in entries.values { await entry.sync.wake() }
    }

    /// The network changed or the Mac woke: reconnect push without backoff and sync.
    public func systemEvent(_ event: SystemEvent) async {
        for entry in entries.values {
            await entry.push?.reconnectNow()
            await entry.sync.wake()
        }
    }

    /// Follows network and sleep/wake notifications (`NWPathMonitor`, `NSWorkspace`).
    public func startMonitoringSystem() {
        guard systemTask == nil else { return }
        let stream = SystemEvents.stream()
        systemTask = Task { [weak self] in
            for await event in stream { await self?.systemEvent(event) }
        }
    }

    // MARK: Internals

    private static func handle(_ signal: PushSignal, sync: AccountSync) async {
        switch signal {
        case .ready: await sync.pushReady()
        case .changed: await sync.pushChanged()
        case let .state(state):
            switch state {
            case .connected: break
            case .idle, .connecting, .waitingToRetry, .stopped: await sync.pushDisconnected()
            }
        }
    }

    private func forward(_ event: SyncEvent) {
        if case let .status(status) = event.kind, entries[event.accountID] != nil {
            statuses[event.accountID] = status
            publishState()
        }
        eventContinuation.yield(event)
    }

    private func publishState() {
        var next = GlobalSyncState()
        let all = Array(statuses.values)
        next.isOffline = !all.isEmpty && all.allSatisfy { if case .offline = $0 { true } else { false } }
        next.isSyncing = all.contains { $0 == .syncing }
        next.needsLogin = all.contains { $0 == .loginExpired }
        guard next != lastState else { return }
        lastState = next
        stateContinuation.yield(next)
    }
}
