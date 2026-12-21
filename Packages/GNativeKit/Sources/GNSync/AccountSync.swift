import Foundation
import GNCore
import GNGmail
import GNStore

/// Keeps one account's rows in the store up to date with Gmail, and replays the user's actions to it.
///
/// One actor per account; the store and the API client are scoped to the account, so two actors never touch
/// each other's rows. Every event it emits carries its `accountID`.
public actor AccountSync {
    public nonisolated let accountID: AccountID
    public nonisolated let events: AsyncStream<SyncEvent>
    nonisolated let wakeStream: AsyncStream<Void>

    let client: GmailClient
    let store: MailStore
    let config: SyncConfig
    let clock: SyncClock

    private let eventContinuation: AsyncStream<SyncEvent>.Continuation
    private let wakeContinuation: AsyncStream<Void>.Continuation
    private var runner: Task<Void, Never>?
    var cycleRunning = false
    private var rerunRequested = false

    var lastSync: Date?
    /// The background prefetch of bodies (`AccountSync+Prefetch.swift`).
    var prefetchTask: Task<Void, Never>?
    /// Threads the prefetch gave up on this session (gone from Gmail, or failing for good); a relaunch tries them again.
    var prefetchSkipped: Set<String> = []
    var lastUserActivity: Date?
    /// Foreground work in progress (a page load, a conversation being opened): the prefetch waits for it.
    var foregroundBusy = 0
    var status: AccountSyncStatus = .idle(lastSync: nil)
    var flushFailures = 0
    var lastContactsSync: Date?
    var lastDraftsSync: Date?
    var lastWatchAttempt: Date?
    var lastWatch: Date?
    public private(set) var pushConnected = false

    public init(accountID: AccountID, client: GmailClient, store: MailStore, config: SyncConfig = SyncConfig(), clock: SyncClock = .system) {
        self.accountID = accountID
        self.client = client
        self.store = store
        self.config = config
        self.clock = clock
        (events, eventContinuation) = AsyncStream<SyncEvent>.makeStream(bufferingPolicy: .unbounded)
        (wakeStream, wakeContinuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    // MARK: Lifecycle

    /// Starts the background loop: a cycle now, then one every poll interval, on a wake, or when something falls due.
    public func start() {
        guard runner == nil else { return }
        runner = Task { [weak self] in await self?.run() }
    }

    /// Stops the loop and finishes `events`. `stopWatch`: also tell Gmail to stop pushing (the account is being removed).
    public func stop(stopWatch: Bool = false) async {
        runner?.cancel()
        prefetchTask?.cancel()
        _ = await runner?.value
        _ = await prefetchTask?.value
        runner = nil
        prefetchTask = nil
        if stopWatch, config.watchTopic != nil { try? await client.stopWatch() }
        eventContinuation.finish()
        wakeContinuation.finish()
    }

    /// Asks the loop to run a cycle as soon as possible.
    public func wake() {
        wakeContinuation.yield()
    }

    /// The relay accepted the push connection: notices sent while it was down are lost, so recover now.
    public func pushReady() {
        pushConnected = true
        wake()
    }

    /// The relay says the mailbox changed.
    public func pushChanged() {
        wake()
    }

    public func pushDisconnected() {
        pushConnected = false
    }

    func emit(_ kind: SyncEvent.Kind) {
        eventContinuation.yield(SyncEvent(accountID: accountID, kind: kind))
    }

    func setStatus(_ new: AccountSyncStatus) {
        guard new != status else { return }
        status = new
        emit(.status(new))
    }

    // MARK: Loop

    private func run() async {
        try? await store.recoverInFlightOperations()
        try? await store.recoverInterruptedSends()
        while !Task.isCancelled {
            await syncNow()
            startPrefetch()
            let timeout = await nextTimeout()
            await waitForWake(timeout: timeout)
        }
    }

    private func waitForWake(timeout: TimeInterval) async {
        let sleep = clock.sleep
        let wakes = wakeStream
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await sleep(timeout) }
            group.addTask {
                var iterator = wakes.makeAsyncIterator()
                _ = await iterator.next()
            }
            _ = await group.next()
            group.cancelAll()
        }
    }

    /// The poll interval, or sooner when a queued action, send, snooze or schedule falls due before it.
    func nextTimeout() async -> TimeInterval {
        var timeout = config.pollInterval
        if flushFailures > 0 {
            timeout = min(timeout, backoff(config.flushBackoff, config.maxFlushBackoff, flushFailures))
        }
        let now = clock.now()
        var due: [Date] = []
        if let sends = try? await store.sends(accountID: accountID, states: [.pending]) { due += sends.map(\.sendAt) }
        if let snoozes = try? await store.snoozes(accountID: accountID) { due += snoozes.map(\.until) }
        if let operations = try? await store.pendingOperations(accountID: accountID) {
            due += operations.map { $0.createdAt.addingTimeInterval(config.flushDelay) }
        }
        if let soonest = due.min() { timeout = min(timeout, max(soonest.timeIntervalSince(now), 0.05)) }
        return timeout
    }

    func backoff(_ base: TimeInterval, _ maximum: TimeInterval, _ failures: Int) -> TimeInterval {
        min(maximum, base * pow(2, Double(max(failures - 1, 0))))
    }

    // MARK: Cycle

    /// One full round: upload queued actions, pull from Gmail, send what is due, wake snoozes, refresh contacts and the watch.
    /// A call that arrives during a cycle makes it run again once. Returns whether the round finished without a failure.
    @discardableResult
    public func syncNow() async -> Bool {
        if cycleRunning {
            rerunRequested = true
            return false
        }
        cycleRunning = true
        defer { cycleRunning = false }
        var succeeded = true
        repeat {
            rerunRequested = false
            succeeded = await cycle()
        } while rerunRequested && !Task.isCancelled
        return succeeded
    }

    private func cycle() async -> Bool {
        setStatus(.syncing)
        await flushOperations(force: false)
        var failure: (any Error)?
        do { try await syncMail() } catch { failure = error }
        // Queued sends and snoozes run even when the pull failed: offline, a send reports that it is waiting.
        await processDueSends()
        await wakeDueSnoozes()
        if let failure {
            fail(with: failure)
            return false
        }
        await refreshSecondary()
        lastSync = clock.now()
        setStatus(.idle(lastSync: lastSync))
        return true
    }

    func fail(with error: any Error) {
        switch SyncFailure(error) {
        case .offline: setStatus(.offline(lastSync: lastSync))
        case .loginExpired: setStatus(.loginExpired)
        case let failure: setStatus(.failed(message: failure.message, retryable: failure.isTransient))
        }
    }

    /// Contacts, drafts and the push watch: slower rhythms that never fail the mail cycle.
    private func refreshSecondary() async {
        let now = clock.now()
        if lastContactsSync.map({ now.timeIntervalSince($0) >= config.contactsInterval }) ?? true {
            lastContactsSync = now
            await syncContacts()
        }
        if lastDraftsSync.map({ now.timeIntervalSince($0) >= config.draftsInterval }) ?? true {
            lastDraftsSync = now
            try? await pullDrafts()
        }
        try? await pushDrafts()
        await renewWatchIfNeeded()
    }
}
