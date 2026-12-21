import Foundation

/// Quota units per method (https://developers.google.com/gmail/api/reference/quota). A batch costs the sum of its calls.
/// Costs of the current published table (quotas updated 2026-05-01). `get` calls cost three times more for `full`, `raw` and drafts'
/// content than for `metadata` and `minimal`: use `messagesGet(format:)` and friends, never the bare constants, for a request's cost.
public enum GmailCost {
    /// `messages.get`: 20 units for `metadata` and `minimal`, 60 for `full` and `raw`.
    public static func messagesGet(format: MessageFormat) -> Int { format.isHeavy ? messagesGetFull : messagesGet }
    /// `threads.get`: 40 units for `metadata` and `minimal`, 120 for `full`.
    public static func threadsGet(format: MessageFormat) -> Int { format.isHeavy ? threadsGetFull : threadsGet }
    /// `drafts.get`: 20 units for `metadata` and `minimal`, 60 for `full` and `raw`.
    public static func draftsGet(format: MessageFormat) -> Int { format.isHeavy ? draftsGetFull : draftsGet }

    public static let getProfile = 1
    public static let labelsList = 1
    public static let labelsGet = 1
    public static let labelsWrite = 5
    public static let messagesList = 5
    public static let messagesGet = 20
    public static let messagesGetFull = 60
    public static let messagesModify = 5
    public static let messagesBatchModify = 50
    public static let messagesTrash = 20
    public static let messagesUntrash = 5
    public static let messagesSend = 100
    public static let messagesInsert = 25
    public static let attachmentsGet = 20
    public static let threadsList = 10
    public static let threadsGet = 40
    public static let threadsGetFull = 120
    public static let threadsModify = 10
    public static let historyList = 2
    public static let draftsCreate = 10
    public static let draftsUpdate = 15
    public static let draftsSend = 100
    public static let draftsDelete = 10
    public static let draftsList = 5
    public static let draftsGet = 20
    public static let draftsGetFull = 60
    public static let sendAsList = 1
    public static let filtersList = 1
    public static let filtersWrite = 5
    public static let watch = 100
    public static let stop = 50
}

public struct QuotaConfig: Sendable, Equatable {
    /// Google allows 6,000 units per minute per user and project (403 "User rate limit exceeded", also 429); the client aims at 90%.
    public static let userLimitPerMinute = 6_000
    public var unitsPerMinute: Int
    /// Units that may pass at once after an idle period (a first page of 37 metadata threads).
    public var burstUnits: Int

    public init(unitsPerMinute: Int, burstUnits: Int) {
        self.unitsPerMinute = max(1, unitsPerMinute)
        self.burstUnits = max(1, burstUnits)
    }

    public static let production = QuotaConfig(unitsPerMinute: 5_400, burstUnits: 1_500)

    /// At most this many units pass in any 60 s window. The burst is allowed to exceed the minute limit for a moment: Google averages.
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
    /// Calls made inside `QuotaLane.bulk` (page downloads) never reserve far ahead: they wait until the backlog is under 80% of the burst,
    /// so the small calls of a sync cycle (history, labels) always find room and are never queued behind a page's worth of downloads.
    public func acquire(_ units: Int) async throws {
        guard units > 0 else { return }
        unitsCharged += units
        guard !unlimited else { return }
        let interval = 60.0 / Double(config.unitsPerMinute)
        let tolerance = Double(config.burstUnits) * interval
        if QuotaLane.current == .bulk {
            let limit = tolerance * 0.8
            while true {
                let backlog = theoreticalArrival - clock.now()
                // The margin keeps float rounding from turning the last wait into an endless loop of tiny ones.
                guard backlog > limit + 0.001 else { break }
                try await clock.sleep(backlog - limit)
            }
        }
        let now = clock.now()
        let start = max(theoreticalArrival, now)
        let arrival = start + Double(units) * interval
        theoreticalArrival = arrival
        let wait = arrival - tolerance - now
        if wait > 0 {
            try await clock.sleep(wait)
        }
    }
}

/// Who is asking: a sync cycle or an action (`interactive`), or a background page download (`bulk`).
public enum QuotaLane: Sendable {
    case interactive
    case bulk

    @TaskLocal public static var current: QuotaLane = .interactive
}
