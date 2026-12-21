import Synchronization

/// Thread-safe counter for stub handlers.
final class CallCounter: Sendable {
    private let value = Mutex(0)

    /// Returns the current count, then increments it.
    func next() -> Int {
        value.withLock { count in defer { count += 1 }; return count }
    }
}
