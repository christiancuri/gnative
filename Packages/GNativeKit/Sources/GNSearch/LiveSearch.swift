import Foundation

public enum LiveSearchEvent: Sendable {
    /// The search box was cleared: drop the results.
    case cleared
    /// The local answer (the server has not answered yet).
    case local(text: String, SearchOutcome)
    /// The final, merged answer.
    case finished(text: String, SearchOutcome)
    case failed(text: String, message: String)
}

/// Search as you type: waits `debounce` after the last keystroke, cancels the previous search (and its server calls) when a
/// new one arrives, and never delivers an answer for a query that is no longer current.
public actor LiveSearch {
    public nonisolated let events: AsyncStream<LiveSearchEvent>
    private let continuation: AsyncStream<LiveSearchEvent>.Continuation
    private let service: SearchService
    private let debounce: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    private var generation = 0
    private var task: Task<Void, Never>?

    public init(
        service: SearchService,
        debounce: Duration = .milliseconds(200),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.service = service
        self.debounce = debounce
        self.sleep = sleep
        (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
    }

    deinit {
        continuation.finish()
    }

    /// Call on every change of the search text or scope.
    public func submit(_ text: String, scope: SearchScope, limit: Int = 100) {
        generation += 1
        let current = generation
        task?.cancel()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            task = nil
            continuation.yield(.cleared)
            return
        }
        let service = self.service
        let debounce = self.debounce
        let sleep = self.sleep
        // The task holds the actor only while it runs (it ends or is cancelled on the next keystroke).
        let owner = self
        task = Task {
            do {
                try await sleep(debounce)
                try Task.checkCancellation()
                let outcome = try await service.search(text, scope: scope, limit: limit) { partial in
                    await owner.deliver(.local(text: text, partial), generation: current)
                }
                await owner.deliver(.finished(text: text, outcome), generation: current)
            } catch is CancellationError {
                return
            } catch {
                await owner.deliver(.failed(text: text, message: String(describing: error)), generation: current)
            }
        }
    }

    /// Stops the search in flight, if any, without clearing the results.
    public func cancel() {
        generation += 1
        task?.cancel()
        task = nil
    }

    private func deliver(_ event: LiveSearchEvent, generation: Int) {
        guard generation == self.generation else { return }
        continuation.yield(event)
    }
}
