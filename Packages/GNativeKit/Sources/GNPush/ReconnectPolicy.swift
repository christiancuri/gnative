import Foundation

public enum PushStopReason: Sendable, Equatable {
    /// Close 4001: another instance owns this device id. Reconnecting would start a fight.
    case replaced
    /// The relay speaks a newer protocol than this build.
    case updateRequired
    /// The relay refused the request for a reason retrying cannot fix (400, 403, 426).
    case rejected(status: Int)
    /// `stop()` was called.
    case stopped
}

/// What the client does after a connection ended.
public enum ReconnectDecision: Sendable, Equatable {
    case stop(PushStopReason)
    /// Reconnect after `delay` seconds. `freshToken`: ask for a new ID token first (4401, 401).
    case reconnect(delay: TimeInterval, freshToken: Bool)
}

/// Backoff with jitter and the relay's close codes (protocol doc, reconnection section).
public struct ReconnectPolicy: Sendable {
    public var base: TimeInterval
    public var maximum: TimeInterval
    /// Cap for a `Retry-After` hint.
    public var retryAfterCap: TimeInterval
    /// A connection that lived this long counts as healthy and resets the backoff.
    public var stableUptime: TimeInterval
    /// How many 4401 in a row reconnect at once, before they are treated as a failure.
    public var maxQuickReauth: Int
    /// A factor in `0...1` applied to the computed delay. Tests pin it to 1.
    private let jitter: @Sendable () -> Double

    private var failures = 0
    private var quickReauths = 0
    private var retriedAuth = false

    public init(
        base: TimeInterval = 1,
        maximum: TimeInterval = 60,
        retryAfterCap: TimeInterval = 600,
        stableUptime: TimeInterval = 30,
        maxQuickReauth: Int = 2,
        jitter: @escaping @Sendable () -> Double = { Double.random(in: 0.5...1) }
    ) {
        self.base = base
        self.maximum = maximum
        self.retryAfterCap = retryAfterCap
        self.stableUptime = stableUptime
        self.maxQuickReauth = maxQuickReauth
        self.jitter = jitter
    }

    /// `ready` arrived: the next failure starts again at the base delay.
    public mutating func markReady() {
        failures = 0
        quickReauths = 0
        retriedAuth = false
    }

    private mutating func nextBackoff() -> TimeInterval {
        let ceiling = min(maximum, base * pow(2, Double(failures)))
        failures += 1
        return ceiling * min(max(jitter(), 0), 1)
    }

    /// The socket closed after `uptime` seconds of being open.
    public mutating func onClose(code: Int?, uptime: TimeInterval) -> ReconnectDecision {
        if uptime >= stableUptime { failures = 0 }
        switch code {
        case 4001:
            return .stop(.replaced)
        case 4401:
            if quickReauths < maxQuickReauth {
                quickReauths += 1
                return .reconnect(delay: 0, freshToken: true)
            }
            return .reconnect(delay: nextBackoff(), freshToken: true)
        default:
            // 1000, 1006, 1011, 4008 and anything unknown: a dropped connection.
            return .reconnect(delay: nextBackoff(), freshToken: false)
        }
    }

    /// The handshake was refused with an HTTP status.
    public mutating func onRejected(status: Int, retryAfter: TimeInterval?) -> ReconnectDecision {
        switch status {
        case 401:
            if !retriedAuth {
                retriedAuth = true
                return .reconnect(delay: 0, freshToken: true)
            }
            return .reconnect(delay: nextBackoff(), freshToken: true)
        case 429, 503:
            let hint = min(max(retryAfter ?? 0, 0), retryAfterCap)
            return .reconnect(delay: max(nextBackoff(), hint), freshToken: false)
        case 400, 403, 426:
            return .stop(.rejected(status: status))
        default:
            return .reconnect(delay: nextBackoff(), freshToken: false)
        }
    }

    /// No answer at all (offline, DNS, TLS) or no token.
    public mutating func onNetworkFailure() -> ReconnectDecision {
        .reconnect(delay: nextBackoff(), freshToken: false)
    }
}
