import Foundation

/// Quota units per method (https://developers.google.com/gmail/api/reference/quota). A batch costs the sum of its calls.
public enum GmailCost {
    public static let getProfile = 1
    public static let labelsList = 1
    public static let labelsGet = 1
    public static let labelsWrite = 5
    public static let messagesList = 5
    public static let messagesGet = 20
    public static let messagesModify = 5
    public static let messagesBatchModify = 50
    public static let messagesTrash = 20
    public static let messagesUntrash = 5
    public static let messagesSend = 100
    public static let messagesInsert = 25
    public static let attachmentsGet = 20
    public static let threadsList = 10
    public static let threadsGet = 40
    public static let threadsModify = 10
    public static let historyList = 2
    public static let draftsCreate = 10
    public static let draftsUpdate = 15
    public static let draftsSend = 100
    public static let draftsDelete = 10
    public static let draftsList = 5
    public static let draftsGet = 20
    public static let sendAsList = 1
    public static let filtersList = 1
    public static let filtersWrite = 5
    public static let watch = 100
    public static let stop = 50
}

public struct QuotaConfig: Sendable, Equatable {
    /// Google allows 6,000 units per minute per user; the client aims at 80%.
    public static let userLimitPerMinute = 6_000
    public var unitsPerMinute: Int
    /// Units that may pass at once after an idle period (the biggest batch, 50 `messages.get`, costs exactly 1,000).
    public var burstUnits: Int

    public init(unitsPerMinute: Int, burstUnits: Int) {
        self.unitsPerMinute = max(1, unitsPerMinute)
        self.burstUnits = max(1, burstUnits)
    }

    public static let production = QuotaConfig(unitsPerMinute: 4_800, burstUnits: 1_000)

    /// At most this many units pass in any 60 s window: 4,800 + 1,000 = 5,800, under the 6,000 user limit.
    public var maxUnitsPerWindow: Int { unitsPerMinute + burstUnits }
}

/// Per-account limiter (GCRA): `acquire` reserves units synchronously in arrival order, then sleeps until they are due.
public actor QuotaGovernor {
    private let config: QuotaConfig
    private let clock: GmailClock
    private var theoreticalArrival: TimeInterval = 0
    private let unlimited: Bool
    public private(set) var unitsCharged = 0

    public init(config: QuotaConfig = .production, clock: GmailClock = .system) {
        self.config = config
        self.clock = clock
        unlimited = false
    }

    /// No waiting: only counts units.
    public init(unlimitedWith clock: GmailClock = .system) {
        config = .production
        self.clock = clock
        unlimited = true
    }

    /// Reserves `units` and waits until the budget allows them. Requests bigger than the burst are paid in time.
    public func acquire(_ units: Int) async throws {
        guard units > 0 else { return }
        unitsCharged += units
        guard !unlimited else { return }
        let now = clock.now()
        let interval = 60.0 / Double(config.unitsPerMinute)
        let tolerance = Double(config.burstUnits) * interval
        let start = max(theoreticalArrival, now)
        let arrival = start + Double(units) * interval
        theoreticalArrival = arrival
        let wait = arrival - tolerance - now
        if wait > 0 {
            try await clock.sleep(wait)
        }
    }
}
