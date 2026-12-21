import Foundation
import GNCore
import GNGmail
import GNStore

/// A label an account can apply from a filter (user labels only: Gmail's system labels have their own filter actions).
public struct SettingsLabel: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// A filter of an account as Settings lists it: Gmail's id and the editor's fields.
public struct AccountFilter: Hashable, Sendable, Identifiable {
    public var id: String
    public var draft: FilterDraft

    public init(id: String, draft: FilterDraft) {
        self.id = id
        self.draft = draft
    }
}

/// How a Gmail filter maps to the editor's fields and back.
public enum FilterMapping {
    static let inbox = "INBOX"
    static let unread = "UNREAD"
    static let starred = "STARRED"
    static let trash = "TRASH"

    public static func draft(from filter: GmailFilter, labels: [String: String]) -> FilterDraft {
        var draft = FilterDraft()
        let criteria = filter.criteria
        draft.from = criteria?.from ?? ""
        draft.to = criteria?.to ?? ""
        draft.subject = criteria?.subject ?? ""
        draft.hasWords = criteria?.query ?? ""
        draft.doesntHave = criteria?.negatedQuery ?? ""
        draft.hasAttachment = criteria?.hasAttachment ?? false
        let added = filter.action?.addLabelIds ?? []
        let removed = filter.action?.removeLabelIds ?? []
        draft.skipInbox = removed.contains(inbox)
        draft.markRead = removed.contains(unread)
        draft.star = added.contains(starred)
        draft.moveToTrash = added.contains(trash)
        if let custom = added.first(where: { labels[$0] != nil }) {
            draft.applyLabel = true
            draft.labelID = custom
            draft.labelName = labels[custom]
        }
        if let address = filter.action?.forward, !address.isEmpty {
            draft.forwardEnabled = true
            draft.forwardTo = address
        }
        return draft
    }

    public static func gmail(from draft: FilterDraft) -> GmailFilter {
        func text(_ value: String) -> String? {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        var criteria = FilterCriteria(
            from: text(draft.from), to: text(draft.to), subject: text(draft.subject),
            query: text(draft.hasWords), negatedQuery: text(draft.doesntHave)
        )
        if draft.hasAttachment { criteria.hasAttachment = true }
        var added: [String] = []
        var removed: [String] = []
        if draft.skipInbox { removed.append(inbox) }
        if draft.markRead { removed.append(unread) }
        if draft.star { added.append(starred) }
        if draft.moveToTrash { added.append(trash) }
        if draft.applyLabel, let label = draft.labelID { added.append(label) }
        let forward = draft.forwardEnabled ? text(draft.forwardTo) : nil
        let action = FilterAction(addLabelIds: added.isEmpty ? nil : added, removeLabelIds: removed.isEmpty ? nil : removed, forward: forward)
        return GmailFilter(criteria: criteria, action: action)
    }
}

/// What the Settings window asks of the app services: an account's Gmail filters and labels, and the cache use.
extension AppServices {
    public func settingsLabels(for id: AccountID) async throws -> [SettingsLabel] {
        guard let client = clients[id] else { throw AppServicesError.unknownAccount }
        return try await client.listLabels().compactMap { label in
            guard label.type == "user", let labelID = label.id else { return nil }
            return SettingsLabel(id: labelID, name: label.name)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func filters(for id: AccountID) async throws -> [AccountFilter] {
        guard let client = clients[id] else { throw AppServicesError.unknownAccount }
        let names = Dictionary(try await settingsLabels(for: id).map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return try await client.listFilters().compactMap { filter in
            filter.id.map { AccountFilter(id: $0, draft: FilterMapping.draft(from: filter, labels: names)) }
        }
    }

    /// Gmail has no filter update: the new filter is created first and the old one deleted after, so a failure never leaves the
    /// account without the filter.
    public func saveFilter(_ draft: FilterDraft, replacing oldID: String?, for id: AccountID) async throws -> AccountFilter {
        guard let client = clients[id] else { throw AppServicesError.unknownAccount }
        let created = try await client.createFilter(FilterMapping.gmail(from: draft))
        guard let newID = created.id else { throw GmailError.invalidArgument("Gmail returned a filter without an id") }
        if let oldID { try await client.deleteFilter(id: oldID) }
        return AccountFilter(id: newID, draft: draft)
    }

    public func deleteFilter(id filterID: String, for id: AccountID) async throws {
        guard let client = clients[id] else { throw AppServicesError.unknownAccount }
        try await client.deleteFilter(id: filterID)
    }

    /// "Reset Cache…": every account's local mail is deleted and downloaded again. The accounts, their colours, order and sign-ins stay.
    public func resetCache() async throws {
        let current = accounts
        for account in current {
            await coordinator.remove(account.id, purge: true)
            try await store.save(account: account)
            await launch(account)
        }
        hub.publish(Set(current.map(\.id)))
    }

    /// "Retry Failed User Actions": a sync pass of every account sends what is waiting in the queue again.
    public func retryFailedActions() async {
        await syncAll()
    }

    /// "Test Push Notifications": posts a local banner for the first account, with fictional text, to check the permission and the style.
    public func postTestNotification() async {
        guard let first = accounts.first else { return }
        await configuration.notificationCenter.post(MailNotification(
            id: "gn.test.\(UUID().uuidString)", title: "gnative", body: "This is a test notification.",
            payload: NotificationPayload(accountID: first.id, mailbox: "INBOX", threadID: "gn-test"), hasCode: false
        ))
    }

    /// What each account takes on this Mac (the Advanced panel's bar).
    public func cacheUsage() async throws -> [AccountCacheUsage] {
        try await store.cacheUsage()
    }
}
