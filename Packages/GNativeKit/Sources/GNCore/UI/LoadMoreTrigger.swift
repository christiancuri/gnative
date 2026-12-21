import Foundation

/// When the list should ask for its next page. Decided from where the user is looking (the last visible row), never from which cells
/// happen to be configured: cells are reused and a table that updates by difference does not reconfigure them.
public enum LoadMoreTrigger {
    /// Rows from the end at which the next page is requested.
    public static let threshold = 8

    /// `lastVisibleRow` is `nil` when no row is visible. A list shorter than the window counts as scrolled to its end.
    public static func shouldLoad(lastVisibleRow: Int?, rowCount: Int, threshold: Int = LoadMoreTrigger.threshold) -> Bool {
        guard rowCount > 0, let lastVisibleRow else { return false }
        return lastVisibleRow >= rowCount - threshold
    }
}
