import Foundation
import GNCore
import GNGmail
import GNStore

extension AccountSync {
    // MARK: Contacts (People API)

    /// Saved contacts and "other contacts", replaced wholesale. A missing scope or a People API failure never fails the mail cycle.
    func syncContacts() async {
        var changed = false
        for source in [ContactSource.contacts, .otherContacts] {
            do {
                var contacts: [GNCore.Contact] = []
                var token: String?
                var syncToken: String?
                repeat {
                    let page = source == .contacts
                        ? try await client.listConnections(pageToken: token)
                        : try await client.listOtherContacts(pageToken: token)
                    contacts += page.contacts.map { Self.contact($0, source: source) }
                    token = page.nextPageToken
                    syncToken = page.nextSyncToken ?? syncToken
                } while token != nil
                try await store.replaceContacts(accountID: accountID, source: source, contacts: contacts, syncToken: syncToken, now: clock.now())
                changed = true
            } catch {
                continue
            }
        }
        if changed { emit(.contactsChanged) }
    }

    private static func contact(_ remote: GNGmail.Contact, source: ContactSource) -> GNCore.Contact {
        GNCore.Contact(
            resourceName: remote.resourceName, source: source, displayName: remote.names?.first?.displayName,
            photoURL: remote.photos?.first?.url, emails: (remote.emailAddresses ?? []).compactMap(\.value)
        )
    }

    // MARK: Push watch

    /// `users.watch` once a day (it lasts about a week), when push is configured. A failure retries on the next cycle,
    /// no sooner than a minute later.
    func renewWatchIfNeeded() async {
        guard let topic = config.watchTopic else { return }
        let now = clock.now()
        if let last = lastWatch, now.timeIntervalSince(last) < config.watchRenewInterval { return }
        if let attempt = lastWatchAttempt, now.timeIntervalSince(attempt) < 60 { return }
        lastWatchAttempt = now
        if (try? await client.watch(WatchRequest(topicName: topic, labelIds: [SystemLabel.inbox]))) != nil { lastWatch = now }
    }
}
