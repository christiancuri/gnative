import Synchronization

/// Thread-safe counter for stub handlers.
final class CallCounter: Sendable {
    private let value = Mutex(0)

    /// Returns the current count, then increments it.
    func next() -> Int {
        value.withLock { count in defer { count += 1 }; return count }
    }
}

/// Holds one value set from a `@Sendable` closure.
final class Capture<Value: Sendable>: Sendable {
    private let stored = Mutex<Value?>(nil)
    var value: Value? { stored.withLock { $0 } }
    func set(_ newValue: Value) { stored.withLock { $0 = newValue } }
}
