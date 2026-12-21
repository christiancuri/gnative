import Foundation
import GNCore

/// Where a click (notification, link, URL) takes the main window. Always names the account: a notification of
/// account B never becomes "open the unified mailbox" or "open whatever account is selected".
public struct NavigationIntent: Hashable, Sendable {
    public var account: AccountID
    public var mailbox: MailboxSelection
    public var thread: String

    public init(account: AccountID, mailbox: MailboxSelection, thread: String) {
        self.account = account
        self.mailbox = mailbox
        self.thread = thread
    }

    public var key: ThreadKey { ThreadKey(accountID: account, threadID: thread) }
}

extension MailSelectionModel {
    /// Switches to the intent's account and mailbox, loads that list and selects the thread. `rows` loads the list for the
    /// new scope (the data source query); the selection is made after the rows land, so the refresh cannot prune it.
    public func apply(_ intent: NavigationIntent, loadRows: (ThreadQuery) async -> [ThreadRow]) async {
        scope = .account(intent.account)
        mailbox = intent.mailbox
        let query = ThreadQuery(scope: scope, mailbox: mailbox, sort: sort)
        setRows(await loadRows(query))
        selectOnly(intent.key)
    }
}

/// Turns a notification payload into an intent.
public struct NotificationRouter: Sendable {
    public init() {}

    /// `nil` when the payload is incomplete or names an account the app does not have (it was removed).
    public func intent(userInfo: [AnyHashable: Any], knownAccounts: Set<AccountID>) -> NavigationIntent? {
        guard let payload = NotificationPayload(userInfo: userInfo), knownAccounts.contains(payload.accountID) else { return nil }
        return payload.intent
    }
}
