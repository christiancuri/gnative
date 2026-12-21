import Foundation

/// The footer text while Gmail's rate limit holds the account's calls back.
public enum SyncWaitingText {
    /// "Gmail limit reached — retrying in 12s", or plain "Waiting for Gmail…" once the time is up.
    public static func make(until: Date, now: Date) -> String {
        let seconds = Int(until.timeIntervalSince(now).rounded(.up))
        return seconds > 0 ? "Gmail limit reached — retrying in \(seconds)s" : "Waiting for Gmail…"
    }
}
