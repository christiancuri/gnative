import Foundation
import GNCore

/// Marks the conversation the user opens as read, by the "Mark as read" setting, whatever way it was opened: a click, the arrow keys, a
/// search result or a notification. Putting a saved route back at launch is not an opening and never marks anything.
@MainActor
public final class AutoReadController {
    public var policy: MarkReadPolicy = .immediately
    /// Used when `policy` is `.afterDelay`.
    public var delay: TimeInterval = 3
    /// "Only in window": the app has to be in front.
    public var isAppActive: @MainActor () -> Bool = { true }
    /// Set while the app itself selects a thread without the user opening it (a restored route).
    public var isSuppressed = false

    private let selection: MailSelectionModel
    private let mark: @MainActor ([ThreadKey]) -> Void
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private var pending: Task<Void, Never>?

    public init(
        selection: MailSelectionModel, mark: @escaping @MainActor ([ThreadKey]) -> Void,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) {
        self.selection = selection
        self.mark = mark
        self.sleep = sleep
    }

    /// Call when the open conversation changes.
    public func focusChanged() {
        pending?.cancel()
        pending = nil
        guard !isSuppressed, !selection.isMultiSelection, let key = selection.focused, isUnread(key) else { return }
        switch policy {
        case .immediately:
            mark([key])
        case .onlyInWindow:
            if isAppActive() { mark([key]) }
        case .afterDelay:
            let wait = max(delay, 0)
            let sleep = sleep
            pending = Task { [weak self] in
                try? await sleep(wait)
                guard !Task.isCancelled, let self, selection.focused == key, !selection.isMultiSelection, isUnread(key) else { return }
                mark([key])
            }
        case .manually:
            break
        }
    }

    /// An unread row, or a conversation whose row is not in the list (a notification for mail that is not loaded yet): marking an
    /// already read one is a no-op downstream.
    private func isUnread(_ key: ThreadKey) -> Bool {
        selection.rows.first { $0.key == key }?.isUnread ?? true
    }
}
