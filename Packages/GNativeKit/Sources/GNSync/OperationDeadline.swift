import Foundation
import Synchronization

/// The last time an operation did something (an event, a thread stored). A watchdog uses it to tell "slow" from "stuck".
final class Heartbeat: Sendable {
    private let last: Mutex<Date>
    private let now: @Sendable () -> Date

    init(now: @escaping @Sendable () -> Date) {
        self.now = now
        last = Mutex(now())
    }

    func beat() {
        let moment = now()
        last.withLock { $0 = moment }
    }

    var idleTime: TimeInterval { now().timeIntervalSince(last.withLock { $0 }) }
}

/// Settles one continuation exactly once and cancels the other side. Not an actor: it is called from the racing tasks, and a result that
/// arrives before the continuation exists is kept until it does.
private final class Race<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T, any Error>?
        var tasks: [Task<Void, Never>] = []
        var pending: Result<T, any Error>?
        var settled = false
    }

    private let state = Mutex(State())

    func install(_ continuation: CheckedContinuation<T, any Error>, tasks: [Task<Void, Never>]) {
        let ready = state.withLock { state -> Result<T, any Error>? in
            state.tasks = tasks
            if let pending = state.pending {
                state.settled = true
                return pending
            }
            state.continuation = continuation
            return nil
        }
        if let ready {
            for task in tasks { task.cancel() }
            continuation.resume(with: ready)
        }
    }

    func settle(_ result: Result<T, any Error>) {
        let (continuation, tasks) = state.withLock { state -> (CheckedContinuation<T, any Error>?, [Task<Void, Never>]) in
            guard !state.settled, state.pending == nil else { return (nil, []) }
            guard let continuation = state.continuation else {
                state.pending = result
                return (nil, [])
            }
            state.settled = true
            state.continuation = nil
            return (continuation, state.tasks)
        }
        guard let continuation else { return }
        for task in tasks { task.cancel() }
        continuation.resume(with: result)
    }
}

extension SyncClock {
    /// Runs `operation`; if it has not finished after `seconds` (or, with a `heartbeat`, has done nothing for that long) it is cancelled and
    /// `SyncError.timedOut` is thrown. The caller gets control back even when the operation ignores cancellation (a continuation that is
    /// never resumed): the stuck task is abandoned, not awaited.
    func withDeadline<T: Sendable>(
        _ seconds: TimeInterval, heartbeat: Heartbeat? = nil, operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let race = Race<T>()
        let now = self.now
        let started = now()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
                let work = Task {
                    do { race.settle(.success(try await operation())) } catch { race.settle(.failure(error)) }
                }
                let timer = Task {
                    // Real sleeps for the polling, the engine's clock for the measuring: tests that move the clock by hand decide when
                    // a deadline passes, and the engine's own sleeps are not disturbed.
                    let poll = min(max(seconds / 4, 0.01), 5)
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(poll)) } catch { return }
                        let waited = heartbeat?.idleTime ?? now().timeIntervalSince(started)
                        if waited >= seconds { break }
                    }
                    guard !Task.isCancelled else { return }
                    race.settle(.failure(SyncError.timedOut))
                }
                race.install(continuation, tasks: [work, timer])
            }
        } onCancel: {
            race.settle(.failure(CancellationError()))
        }
    }
}
