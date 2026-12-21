import Foundation
import GNCore

public struct SyncConfig: Sendable {
    /// Threads per page, for every mailbox (the initial sync and each "load more").
    public var pageSize = 50
    /// Threads in the first page of a mailbox (the first sync, a resync); `nil` means `pageSize`. A smaller first page puts rows on screen
    /// within the quota's burst; the next pages are the usual size and load as the list scrolls.
    public var firstPageSize: Int?
    /// Polling interval. 60 s with or without push (the legacy value): push brings changes in seconds, polling is the net.
    public var pollInterval: TimeInterval = 60
    /// Wait between a user action and its upload: consecutive actions share a batch and Undo inside it never touches the network.
    public var flushDelay: TimeInterval = 0.75
    /// First wait after a transient upload failure; doubles up to `maxFlushBackoff`.
    public var flushBackoff: TimeInterval = 2
    public var maxFlushBackoff: TimeInterval = 60
    /// Attempts at an action before it is reverted.
    public var maxActionAttempts = 8
    public var sendBackoff: TimeInterval = 5
    public var maxSendAttempts = 5
    /// A scheduled send that goes out this long after its time is reported as late.
    public var lateSendThreshold: TimeInterval = 300
    public var contactsInterval: TimeInterval = 30 * 60
    public var draftsInterval: TimeInterval = 5 * 60
    /// Pub/Sub topic for `users.watch`; `nil` keeps push off.
    public var watchTopic: String?
    public var watchRenewInterval: TimeInterval = 24 * 3_600
    /// Mailboxes the first sync downloads (the others load when first opened).
    public var initialMailboxes: [String] = [SystemLabel.inbox]
    /// Threads downloaded at the same time.
    public var downloadConcurrency = 8
    /// How long finished journal entries (applied, reverted, cancelled) are kept for Undo.
    public var journalRetention: TimeInterval = 3_600
    public var journalPruneInterval: TimeInterval = 600
    /// A cycle that finds nothing republishes "synced" only when the last published time is older than this.
    public var quietStatusInterval: TimeInterval = 45
    /// A sync cycle that has done nothing (no event, no thread stored) for this long is abandoned and reported as failed, so "Syncing…"
    /// can never stay on for good. A slow cycle that keeps working is never cut.
    public var cycleStallDeadline: TimeInterval = 120
    /// Hard limit of one user-triggered load (a page, a mailbox's first page, a conversation's bodies); after it the call fails visibly.
    public var operationDeadline: TimeInterval = 30
    /// Opening a conversation (its bodies) gives up sooner: the reader shows what the store has instead of waiting on retries and quota.
    public var threadOpenDeadline: TimeInterval = 20
    /// The background download of bodies nobody opened yet (SW-74).
    public var prefetch = PrefetchPolicy()

    public init() {}

    /// The polling interval, clamped to the 30 to 60 s the plan allows.
    public func withPollInterval(_ interval: TimeInterval) -> SyncConfig {
        var copy = self
        copy.pollInterval = min(max(interval, 30), 60)
        return copy
    }
}
