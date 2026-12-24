import Foundation
import GNCore

/// Row and rail actions of the main window.
extension MainWindowModel {
    /// A swipe on a row: right and left edge, short and long.
    func swipe(_ key: ThreadKey, delta: CGFloat) {
        guard let row = selection.rows.first(where: { $0.key == key }) else { return }
        let long = abs(delta) > 220
        let kind: SwipeKind = delta > 0
            ? (long ? swipes.secondaryRightEdgeSwipe : swipes.rightEdgeSwipe)
            : (long ? swipes.secondaryLeftEdgeSwipe : swipes.leftEdgeSwipe)
        switch kind {
        case .markUnread: perform(row.isUnread ? .markRead : .markUnread, on: [key])
        case .star: perform(row.isStarred ? .unstar : .star, on: [key])
        case .archive: perform(.archive, on: [key])
        case .trash: perform(.trash, on: [key])
        }
    }

    func toggleStar(_ key: ThreadKey) {
        guard let row = selection.rows.first(where: { $0.key == key }) else { return }
        perform(row.isStarred ? .unstar : .star, on: [key])
    }

    /// Marks every unread conversation of a label (or, with `label == nil`, of the account's All Mail) as read, not only the loaded rows.
    func markAllRead(label: String?, account: AccountID) {
        let mailbox: MailboxSelection = label.map { .label(account, $0) } ?? .system(.allMail)
        let query = ThreadQuery(scope: .account(account), mailbox: mailbox, filter: .unread)
        Task {
            let keys = await dataSource.threads(for: query).map(\.key)
            if !keys.isEmpty { perform(.markRead, on: keys) }
        }
    }

    /// Single-key shortcuts of the list for the selected conversations, by the set chosen in Settings › Shortcuts (J and K move).
    func handleKey(_ character: String) -> Bool {
        let keys = selection.rows.map(\.key).filter { selection.selected.contains($0) }
        guard !keys.isEmpty else { return false }
        let first = selection.rows.first { $0.key == keys[0] }
        let action: ThreadAction?
        switch (shortcutSet, character) {
        case (_, "e"), (.gmail, "y"): action = .archive
        case (.gnative, "d"), (.appleMail, "d"), (.gmail, "#"): action = .trash
        case (_, "u"), (.gmail, "U"): action = first?.isUnread == true ? .markRead : .markUnread
        case (.gnative, "s"), (.gmail, "s"): action = first?.isStarred == true ? .unstar : .star
        case (_, "!"): action = .reportSpam
        default: action = nil
        }
        guard let action else { return false }
        perform(action, on: keys)
        return true
    }

    /// "Next Selection": after archive or trash, the row below (or above) takes the selection; `.none` leaves nothing selected.
    func nextSelectionTarget(after keys: [ThreadKey]) -> ThreadKey? {
        let rows = selection.rows.map(\.key)
        guard selection.selected.isSuperset(of: keys), let first = rows.firstIndex(where: keys.contains), nextSelection != .none else { return nil }
        let remaining = rows.enumerated().filter { !keys.contains($0.element) }
        let below = remaining.first { $0.offset > first }?.element
        let above = remaining.last { $0.offset < first }?.element
        return nextSelection == .rowBelow ? (below ?? above) : (above ?? below)
    }

    static func verb(_ action: ThreadAction) -> String {
        action == .archive ? "Archived" : action == .trash ? "Moved to Trash" : "Reported as spam"
    }

    func showUndo(_ action: ThreadAction, rows: [ThreadRow], first: ThreadRow, undo: @escaping @MainActor () async -> Void) {
        let subject = rows.count == 1 ? "“\(first.subject)”" : "\(rows.count) conversations"
        let request = ToastRequest(
            kind: .undoable, message: "\(Self.verb(action)) \(subject)", accountID: first.key.accountID, actionTitle: "Undo", duration: 6
        )
        toasts.show(request) { [weak self] in
            Task {
                await undo()
                self?.lastUndo = nil
            }
        }
    }
}
