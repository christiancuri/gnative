import Foundation
import GNCore
import GNMime
import GNStore
import GNSync

struct DeliveredNotification: Sendable {
    var accountID: AccountID
    var threadID: String
    var messageID: String
}

extension AppServices {
    // MARK: Event pump

    func startPump() {
        guard pump == nil else { return }
        let events = coordinator.events
        pump = Task { [weak self] in
            for await event in events { await self?.handle(event) }
        }
    }

    /// One sync event: bookkeeping per account, a data source update naming only that account, notifications and the badge.
    func handle(_ event: SyncEvent) async {
        let account = event.accountID
        guard self.account(account) != nil else { return }
        switch event.kind {
        case let .status(status):
            statuses[account] = status
            if status == .syncing { noteSyncActivity(account) } else { syncWatchdogs[account]?.cancel() }
            // "N of M" belongs to a download in flight: a status that is not "syncing" ends it, and a new cycle starts without a count.
            if status != .syncing { progress[account] = nil }
            if case let .idle(last) = status, let last { lastSync[account] = last }
            if case .loginExpired = status { needsLogin.insert(account) } else { needsLogin.remove(account) }
            hub.publish([account])
        case let .progress(done, total):
            // A finished (or abandoned) download clears its count: the rest of the cycle shows plain "Syncing".
            progress[account] = done < total ? (done, total) : nil
            if done < total { noteSyncActivity(account) }
            if done >= total || done % 10 == 0 { hub.publish([account]) }
        case let .threadsChanged(threads):
            await retireNotifications(account: account, threads: Set(threads))
            await refreshBadge()
            hub.publish([account])
        case let .newMessages(messages):
            publishCodes(messages, account: account)
            await announce(messages, account: account)
            hub.publish([account])
        case let .send(update):
            sendHub.publish(AccountSendUpdate(accountID: account, update: update))
            hub.publish([account])
        case .labelsChanged, .snoozeWoke, .actionFailed:
            hub.publish([account])
        case .contactsChanged:
            break
        case let .waiting(wait):
            noteQuotaWait(wait, account: account)
        }
    }

    // MARK: Notifications

    /// A notification per new message, unless the account's notifications are off. `userInfo` always names the account.
    func announce(_ messages: [NewMessage], account: AccountID) async {
        guard focusMute.allows(account), preferences.notificationsAllowed(for: account) else { return }
        for message in messages {
            let id = "\(account.rawValue)|\(message.messageID)"
            let snippet = HTMLText.decodeSnippet(message.snippet)
            let code = LoginCodeDetector.detect(subject: message.subject, text: snippet, sender: message.senderEmail)?.code
            let title = message.senderName ?? message.senderEmail ?? "New message"
            let body = snippet.isEmpty ? message.subject : "\(message.subject)\n\(snippet)"
            let payload = NotificationPayload(accountID: account, mailbox: SystemLabel.inbox, threadID: message.threadID)
            delivered[id] = DeliveredNotification(accountID: account, threadID: message.threadID, messageID: message.messageID)
            await configuration.notificationCenter.post(MailNotification(id: id, title: title, body: body, payload: payload, hasCode: code != nil))
        }
    }

    /// Takes down the notifications of messages that were read, archived or deleted somewhere else.
    func retireNotifications(account: AccountID, threads: Set<String>) async {
        var stale: [String] = []
        for (id, entry) in delivered where entry.accountID == account && threads.contains(entry.threadID) {
            let message = try? await store.message(accountID: account, id: entry.messageID)
            if message == nil || message?.isUnread == false || message?.labelIDs.contains(SystemLabel.inbox) == false { stale.append(id) }
        }
        guard !stale.isEmpty else { return }
        for id in stale { delivered[id] = nil }
        await configuration.notificationCenter.remove(ids: stale)
    }

    /// A click or an action button on a mail notification. Archive, Trash and Copy Code act and return `nil`; a plain click returns
    /// the intent to navigate to (that account, that thread), never a unified view.
    public func handleNotificationResponse(action: String, userInfo: [AnyHashable: Any]) async -> NavigationIntent? {
        guard let payload = NotificationPayload(userInfo: userInfo), account(payload.accountID) != nil else { return nil }
        let thread = payload.threadID
        switch action {
        case NotificationAction.archive:
            _ = try? await sync(for: payload.accountID)?.archive([thread])
            return nil
        case NotificationAction.trash:
            _ = try? await sync(for: payload.accountID)?.trash([thread])
            return nil
        case NotificationAction.copyCode:
            if let messages = try? await store.messages(accountID: payload.accountID, threadID: thread), let last = messages.last,
               let code = LoginCodeDetector.detect(subject: last.subject, text: last.snippet, sender: last.from?.email)?.code {
                await configuration.pasteboard.copy(code)
                // Taking the code is an explicit read, whatever the "Mark as read" delay says.
                _ = try? await sync(for: payload.accountID)?.markRead([thread])
            }
            return nil
        default:
            return NotificationRouter().intent(userInfo: userInfo, knownAccounts: Set(accounts.map(\.id)))
        }
    }

    // MARK: Badge and counts

    /// Unread Inbox threads, in total and per account (Dock badge, menu bar).
    public func unreadSummary() async -> UnreadSummary {
        var perAccount: [AccountID: Int] = [:]
        for account in accounts {
            perAccount[account.id] = (try? await store.unreadCounts(accountID: account.id))?[SystemLabel.inbox] ?? 0
        }
        return UnreadSummary(perAccount: perAccount)
    }

    func refreshBadge() async {
        await configuration.badge.update(await unreadSummary())
    }

    // MARK: State for the rail and the footer

    /// The account shows it is working. If it then shows nothing for `syncStaleAfter`, the footer is told to look again (and ignores it).
    func noteSyncActivity(_ account: AccountID) {
        syncActivity[account] = Date()
        syncWatchdogs[account]?.cancel()
        let stale = configuration.syncStaleAfter
        syncWatchdogs[account] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(stale + 0.05))
            guard !Task.isCancelled else { return }
            await self?.expireSyncActivity(account)
        }
    }

    private func noteQuotaWait(_ wait: SyncEvent.Waiting, account: AccountID) {
        quotaWaits[account] = wait == .none ? nil : (wait, Date())
        if case let .cooldown(until) = wait { scheduleWaitingRefresh(account, at: until) }
        hub.publish([account])
    }

    /// The cooldown ends without an event of its own: the window is asked to look at the footer again when it does.
    private func scheduleWaitingRefresh(_ account: AccountID, at date: Date) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(date.timeIntervalSinceNow, 0) + 0.1))
            await self?.republish(account)
        }
    }

    private func republish(_ account: AccountID) {
        hub.publish([account])
    }

    private func expireSyncActivity(_ account: AccountID) {
        guard let last = syncActivity[account], Date().timeIntervalSince(last) >= configuration.syncStaleAfter else { return }
        GNLog.ui.error("footer: syncing dropped, no activity for \(self.configuration.syncStaleAfter, privacy: .public) s")
        hub.publish([account])
    }

    func connection(of id: AccountID) -> AccountConnection {
        if needsLogin.contains(id) { return .signInExpired }
        switch statuses[id] {
        case .loginExpired: return .signInExpired
        case .offline: return .offline
        case .syncing where lastSync[id] == nil: return .syncing
        default: return lastSync[id] == nil && statuses[id] == nil && authenticators[id] != nil ? .syncing : .normal
        }
    }

    public func railAccounts() async -> [RailAccount] {
        let summary = await unreadSummary()
        return accounts.map {
            RailAccount(id: $0.id, name: $0.name, email: $0.email, unread: summary.perAccount[$0.id] ?? 0, connection: connection(of: $0.id))
        }
    }

    /// The sidebar footer: syncing progress, offline, a failure, or the time of the last sync.
    public func aggregateStatus(now: Date = Date()) -> SyncStatus {
        // A page load (`loadMore`) reports progress without a cycle, so an account with a count in flight is working too.
        // Gmail's rate limit, or a long wait for the quota, tells the user why nothing moves. Both end by themselves; a wait whose end was lost
        // is dropped after `syncStaleAfter` like any other "working" state.
        var cooldown: Date?
        var slow = false
        for account in accounts {
            guard let entry = quotaWaits[account.id] else { continue }
            switch entry.wait {
            case let .cooldown(until) where until > now: cooldown = max(cooldown ?? until, until)
            case .slow where now.timeIntervalSince(entry.since) < configuration.syncStaleAfter: slow = true
            default: break
            }
        }
        if let cooldown { return .waiting(until: cooldown) }
        if slow { return .waiting(until: nil) }
        let working = accounts.filter { account in
            guard statuses[account.id] == .syncing || progress[account.id] != nil else { return false }
            return now.timeIntervalSince(syncActivity[account.id] ?? .distantPast) < configuration.syncStaleAfter
        }
        if !working.isEmpty {
            let done = working.reduce(0) { $0 + (progress[$1.id]?.done ?? 0) }
            let total = working.reduce(0) { $0 + (progress[$1.id]?.total ?? 0) }
            return .syncing(done: done, total: total)
        }
        if !accounts.isEmpty, accounts.allSatisfy({ if case .offline = statuses[$0.id] { true } else { false } }) {
            return .offline(lastSynced: lastSync.values.max())
        }
        for account in accounts {
            if case let .failed(message, _) = statuses[account.id] { return .failed(message: message) }
        }
        return .synced(at: lastSync.values.max() ?? now)
    }
}
