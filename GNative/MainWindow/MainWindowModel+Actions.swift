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
}
