import Foundation

public struct RetryPolicy: Sendable {
    /// Repeats after the first attempt (0 turns retries off).
    public var maxRetries: Int
    public var minDelay: TimeInterval
    public var maxDelay: TimeInterval
    public var factor: Double
    /// Adds a random 0...delay on top, so clients do not retry together.
    public var jitter: Bool
    /// Largest `Retry-After` the client agrees to wait; a bigger one returns the error right away.
    public var maxRetryAfter: TimeInterval
    /// Random source in 0...1 for the jitter (tests make it deterministic).
    public var random: @Sendable () -> Double

    public init(
        maxRetries: Int = 5,
        minDelay: TimeInterval = 1,
        maxDelay: TimeInterval = 32,
        factor: Double = 2,
        jitter: Bool = true,
        maxRetryAfter: TimeInterval = 120,
        random: @escaping @Sendable () -> Double = { Double.random(in: 0...1) }
    ) {
        self.maxRetries = maxRetries
        self.minDelay = minDelay
        self.maxDelay = maxDelay
        self.factor = factor
        self.jitter = jitter
        self.maxRetryAfter = maxRetryAfter
        self.random = random
    }

    /// Production: up to 5 retries after 1, 2, 4, 8 and 16 s plus jitter.
    public static let standard = RetryPolicy()
    public static let none = RetryPolicy(maxRetries: 0)

    /// How long to wait before retry number `attempt` (0-based), or nil to give up.
    func delay(attempt: Int, error: GmailError) -> TimeInterval? {
        guard attempt < maxRetries else { return nil }
        var delay = min(minDelay * pow(factor, Double(attempt)), max(maxDelay, minDelay))
        if jitter { delay += delay * random() }
        if let wanted = error.retryAfter {
            if wanted > maxRetryAfter { return nil }
            delay = max(delay, wanted)
        }
        return delay
    }
}

func withRetry<T: Sendable>(
    _ policy: RetryPolicy,
    class retryClass: RetryClass,
    clock: GmailClock,
    attempt: @Sendable () async throws -> T
) async throws -> T {
    var attemptNumber = 0
    while true {
        do {
            return try await attempt()
        } catch let error as GmailError {
            guard retryClass.allows(error), let delay = policy.delay(attempt: attemptNumber, error: error) else {
                throw error
            }
            try await clock.sleep(delay)
            attemptNumber += 1
        }
    }
}
