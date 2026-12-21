import Foundation
import GNCore
import GNGmail
import GNStore

extension AccountSync {
    // MARK: Signals

    /// The user scrolled or loaded a page: the prefetch stays quiet for `quietPeriod`.
    public func noteUserActivity() {
        lastUserActivity = clock.now()
    }

    /// Starts the prefetch if it is not running (after each cycle, and when the setting is switched on).
    func startPrefetch() {
        guard prefetchTask == nil, !Task.isCancelled, config.prefetch.isEnabled() else { return }
        prefetchTask = Task { [weak self] in
            await self?.runPrefetch()
            await self?.prefetchEnded()
        }
    }

    private func prefetchEnded() {
        prefetchTask = nil
    }

    /// Starts the prefetch without waiting for it; for tests.
    nonisolated func startPrefetchForTesting() {
        Task { await self.startPrefetch() }
    }

    /// Runs the prefetch to its end now; for tests. Normally `startPrefetch` does this in the background.
    func prefetchToCompletion() async {
        startPrefetch()
        _ = await prefetchTask?.value
    }

    // MARK: Worker

    /// Downloads, in the background lane, the full threads the store has without bodies: unread Inbox first, then the rest of the Inbox, then
    /// the other mailboxes. Ends when nothing is left, the setting is off, the machine is offline or low on power, or the cache is full.
    private func runPrefetch() async {
        let policy = config.prefetch
        var failures = 0
        while !Task.isCancelled {
            guard await prefetchPermitted() else { return }
            if isForegroundActive() {
                try? await clock.sleep(policy.pollInterval)
                continue
            }
            let candidates = (try? await store.threadsMissingBodies(accountID: accountID, limit: policy.batchSize + prefetchSkipped.count)) ?? []
            let ids = Array(candidates.filter { !prefetchSkipped.contains($0) }.prefix(policy.batchSize))
            guard !ids.isEmpty else { return }
            do {
                let stored = try await fetchInBackground(ids)
                prefetchSkipped.formUnion(Set(ids).subtracting(stored))
                failures = 0
                if !stored.isEmpty { emit(.threadsChanged(stored)) }
            } catch {
                if Task.isCancelled { return }
                guard let gmail = error as? GmailError else {
                    prefetchSkipped.formUnion(ids)
                    continue
                }
                switch gmail.failure {
                case .rateLimited:
                    failures += 1
                    try? await clock.sleep(backoff(policy.backoff, policy.maxBackoff, failures))
                case .neverSent:
                    return
                case .ambiguous, .permanent:
                    prefetchSkipped.formUnion(ids)
                }
            }
        }
    }

    private func prefetchPermitted() async -> Bool {
        let policy = config.prefetch
        guard policy.isEnabled(), policy.environmentAllows() else { return false }
        switch status {
        case .offline, .loginExpired: return false
        default: break
        }
        if let limit = policy.cacheLimitBytes, ((try? await store.blobBytes()) ?? 0) >= limit { return false }
        return true
    }

    /// A cycle, a page load or an opening conversation is running, or the user just scrolled.
    private func isForegroundActive() -> Bool {
        if cycleRunning || foregroundBusy > 0 { return true }
        if let last = lastUserActivity, clock.now().timeIntervalSince(last) < config.prefetch.quietPeriod { return true }
        return false
    }

    /// `threads.get` in full for each id, a few at a time, in the background quota lane; written to the store as they land.
    /// Returns the ids stored.
    private func fetchInBackground(_ ids: [String]) async throws -> [String] {
        let client = self.client
        var stored: [String] = []
        var next = 0
        try await withThrowingTaskGroup(of: GmailThread?.self) { group in
            func launch() {
                guard next < ids.count else { return }
                let id = ids[next]
                next += 1
                group.addTask {
                    try await QuotaLane.$current.withValue(.background) { try await Self.fetchThread(client, id: id, format: .full)?.0 }
                }
            }
            for _ in 0..<min(config.prefetch.concurrency, ids.count) { launch() }
            while let result = try await group.next() {
                if let thread = result, try await store(thread: thread, full: true) { stored.append(thread.id) }
                launch()
            }
        }
        try await reapplyPendingOperations()
        return stored
    }
}
