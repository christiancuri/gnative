import Foundation
import GNCore
import GNGmail
import GNStore
import os

/// Keeps one account's rows in the store up to date with Gmail, and replays the user's actions to it.
///
/// One actor per account; the store and the API client are scoped to the account, so two actors never touch
/// each other's rows. Every event it emits carries its `accountID`.
public actor AccountSync {
    public nonisolated let accountID: AccountID
    public nonisolated let events: AsyncStream<SyncEvent>

    let client: GmailClient
    let store: MailStore
    let config: SyncConfig
    let clock: SyncClock

    private let eventContinuation: AsyncStream<SyncEvent>.Continuation
    /// A wake that arrived while no one was waiting (several collapse into one).
    private var wakePending = false
    /// The run loop, asleep until a wake or its timer.
    private var waiter: CheckedContinuation<Bool, Never>?
    private var waitTimer: Task<Void, Never>?
    private var runner: Task<Void, Never>?
    var cycleRunning = false
    private var rerunRequested = false
    /// Changes whenever a cycle starts or is abandoned: a cycle that was given up on never writes a status afterwards.
    private var cycleGeneration = 0
    /// Signs of life of the running cycle; the watchdog gives up on one that shows none for `cycleStallDeadline`.
    let heartbeat: Heartbeat

    var lastSync: Date?
    /// The background prefetch of bodies (`AccountSync+Prefetch.swift`).
    var prefetchTask: Task<Void, Never>?
    /// Threads the prefetch gave up on this session (gone from Gmail, or failing for good); a relaunch tries them again.
    var prefetchSkipped: Set<String> = []
    var lastUserActivity: Date?
    /// Foreground work in progress (a page load, a conversation being opened): the prefetch waits for it.
    var foregroundBusy = 0
    /// Mailboxes whose first page is being fetched for the user right now.
    var openingMailboxes: Set<String> = []
    var status: AccountSyncStatus = .idle(lastSync: nil)
    var flushFailures = 0
    /// A timer-driven cycle that has not shown itself yet: it stays silent unless it finds something to do (see `revealCycle`).
    var quietCycle = false
    var lastJournalPrune: Date?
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
        heartbeat = Heartbeat(now: clock.now)
        (events, eventContinuation) = AsyncStream<SyncEvent>.makeStream(bufferingPolicy: .unbounded)
    }

    // MARK: Lifecycle

    /// Starts the background loop: a cycle now, then one every poll interval, on a wake, or when something falls due.
    public func start() {
        guard runner == nil else { return }
        let client = self.client
        let observer: @Sendable (QuotaWait) -> Void = { [weak self] state in Task { await self?.quotaChanged(state) } }
        Task { await client.setQuotaObserver(observer) }
        runner = Task { [weak self] in await self?.run() }
    }

    /// Stops the loop and finishes `events`. `stopWatch`: also tell Gmail to stop pushing for the whole mailbox (`users.stop`, which reaches the user's other devices too).
    public func stop(stopWatch: Bool = false) async {
        runner?.cancel()
        resumeWaiter(with: false)
        prefetchTask?.cancel()
        _ = await runner?.value
        _ = await prefetchTask?.value
        runner = nil
        prefetchTask = nil
        if stopWatch, config.watchTopic != nil { try? await client.stopWatch() }
        eventContinuation.finish()
    }

    /// Asks the loop to run a cycle as soon as possible.
    public func wake() {
        if waiter != nil {
            resumeWaiter(with: true)
        } else {
            wakePending = true
        }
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

    /// The quota governor's state changed: told to the footer.
    func quotaChanged(_ state: QuotaWait) {
        switch state {
        case .none: emit(.waiting(.none))
        case .slow: emit(.waiting(.slow))
        case let .cooldown(remaining): emit(.waiting(.cooldown(until: clock.now().addingTimeInterval(remaining))))
        }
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
        var quiet = false
        while !Task.isCancelled {
            await syncNow(quiet: quiet)
            startPrefetch()
            let timeout = await nextTimeout()
            // Only the poll timer makes the next cycle quiet; a wake (an action, push, a refresh) is something the UI should see.
            quiet = !(await waitForWake(timeout: timeout))
        }
    }

    /// Sleeps until a wake or `timeout`; returns whether a wake ended the wait (`false`: the timeout did).
    ///
    /// Not an `AsyncStream`: an iterator that is cancelled or dropped (which is what losing a race against the timer does) terminates its
    /// stream for good, and every wait after the first timeout would then return at once, a cycle loop with no pause.
    private func waitForWake(timeout: TimeInterval) async -> Bool {
        if wakePending {
            wakePending = false
            return true
        }
        guard !Task.isCancelled else { return false }
        let sleep = clock.sleep
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            waiter = continuation
            waitTimer = Task { [weak self] in
                try? await sleep(timeout)
                guard !Task.isCancelled else { return }
                await self?.resumeWaiter(with: false)
            }
        }
    }

    private func resumeWaiter(with woken: Bool) {
        waitTimer?.cancel()
        waitTimer = nil
        guard let continuation = waiter else { return }
        waiter = nil
        continuation.resume(returning: woken)
    }

    /// The poll interval, or sooner when a queued action, send, snooze or schedule falls due before it.
    func nextTimeout() async -> TimeInterval {
        var timeout = config.pollInterval
        let now = clock.now()
        var due: [Date] = []
        if let sends = try? await store.sends(accountID: accountID, states: [.pending]) { due += sends.map(\.sendAt) }
        if let snoozes = try? await store.snoozes(accountID: accountID) { due += snoozes.map(\.until) }
        if let operations = try? await store.pendingOperations(accountID: accountID) {
            due += operations.map { $0.createdAt.addingTimeInterval(config.flushDelay) }
            // The upload backoff only matters while something waits to be uploaded: a failure count left over from an action that is
            // gone (undone, reverted) must not keep an idle account cycling every couple of seconds.
            if flushFailures > 0, !operations.isEmpty {
                timeout = min(timeout, backoff(config.flushBackoff, config.maxFlushBackoff, flushFailures))
            }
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
        await syncNow(quiet: false)
    }

    @discardableResult
    /// `quiet`: a poll-timer cycle. It shows "Syncing" and publishes nothing unless it finds work (new history, a download, queued actions).
    func syncNow(quiet: Bool) async -> Bool {
        if cycleRunning {
            rerunRequested = true
            return false
        }
        cycleRunning = true
        cycleGeneration += 1
        let generation = cycleGeneration
        heartbeat.beat()
        let started = clock.now()
        GNLog.sync.info("cycle start quiet=\(quiet, privacy: .public)")
        var succeeded = false
        do {
            succeeded = try await clock.withDeadline(config.cycleStallDeadline, heartbeat: heartbeat) {
                await self.runCycles(quiet: quiet, generation: generation)
            }
        } catch {
            // A stalled cycle is abandoned (it may be waiting on something that never answers) and must not write anything afterwards.
            cycleGeneration += 1
            quietCycle = false
            if case SyncError.timedOut = error {
                GNLog.sync.error("cycle stalled, abandoned after \(self.config.cycleStallDeadline, privacy: .public) s without activity")
                fail(with: error)
            }
        }
        cycleRunning = false
        let seconds = clock.now().timeIntervalSince(started)
        GNLog.sync.info("cycle end ok=\(succeeded, privacy: .public) seconds=\(seconds, privacy: .public)")
        return succeeded
    }

    private func runCycles(quiet: Bool, generation: Int) async -> Bool {
        var succeeded = true
        var silent = quiet
        repeat {
            rerunRequested = false
            succeeded = await cycle(quiet: silent, generation: generation)
            silent = false
        } while rerunRequested && !Task.isCancelled && generation == cycleGeneration
        return succeeded
    }

    /// A quiet cycle that found work turns into a normal one: from here the UI sees it.
    func revealCycle() {
        guard quietCycle else { return }
        quietCycle = false
        setStatus(.syncing)
    }

    private func cycle(quiet: Bool, generation: Int) async -> Bool {
        var silent = false
        if quiet, case .idle = status {
            let waiting = (try? await store.pendingOperations(accountID: accountID))?.count ?? 1
            silent = waiting == 0
        }
        quietCycle = silent
        defer { quietCycle = false }
        if !silent { setStatus(.syncing) }
        await flushOperations(force: false)
        heartbeat.beat()
        var failure: (any Error)?
        do { try await syncMail() } catch { failure = error }
        heartbeat.beat()
        if failure != nil { quietCycle = false }
        // Queued sends and snoozes run even when the pull failed: offline, a send reports that it is waiting.
        await processDueSends()
        await wakeDueSnoozes()
        heartbeat.beat()
        guard generation == cycleGeneration else { return false }
        if let failure {
            GNLog.sync.error("cycle failed: \(logText(failure), privacy: .public)")
            fail(with: failure)
            return false
        }
        await refreshSecondary()
        guard generation == cycleGeneration else { return false }
        let finished = clock.now()
        lastSync = finished
        if quietCycle {
            quietCycle = false
            // Nothing happened: the status stays "synced". It is republished only when its "synced N ago" would otherwise go stale.
            if case let .idle(previous) = status, let previous, finished.timeIntervalSince(previous) < config.quietStatusInterval {
                status = .idle(lastSync: finished)
            } else {
                setStatus(.idle(lastSync: finished))
            }
        } else {
            setStatus(.idle(lastSync: finished))
        }
        await pruneJournalIfDue(now: finished)
        return true
    }

    /// Applied, reverted and cancelled journal entries older than `journalRetention` go: they only served Undo.
    private func pruneJournalIfDue(now: Date) async {
        if let last = lastJournalPrune, now.timeIntervalSince(last) < config.journalPruneInterval { return }
        lastJournalPrune = now
        _ = try? await store.pruneJournal(before: now.addingTimeInterval(-config.journalRetention))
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
