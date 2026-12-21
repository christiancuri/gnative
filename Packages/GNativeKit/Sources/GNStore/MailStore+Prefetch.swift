import Foundation
import GNCore
import GRDB

extension MailStore {
    /// Threads with at least one message whose full body is not stored, in the order a prefetch should read them: unread Inbox threads
    /// first, then the rest of the Inbox, then every other mailbox that was loaded; each group newest first. Threads that only sit in
    /// Trash or Spam are left out. A thread that has all its bodies never shows up, so the list is what is still to do (it survives a
    /// relaunch and a second run finds nothing new).
    public func threadsMissingBodies(accountID: AccountID, limit: Int) async throws -> [String] {
        guard limit > 0 else { return [] }
        return try await writer.read { db in
            try String.fetchAll(
                db,
                sql: """
                SELECT t.id FROM threads t
                WHERE t.account_id = ?1
                  AND EXISTS (
                    SELECT 1 FROM messages m WHERE m.thread_pk = t.pk
                      AND NOT EXISTS (SELECT 1 FROM bodies b WHERE b.message_pk = m.pk AND b.format = 'full'))
                  AND NOT EXISTS (
                    SELECT 1 FROM thread_labels l WHERE l.thread_pk = t.pk AND l.label_id IN (?3, ?4))
                ORDER BY
                  CASE
                    WHEN EXISTS (SELECT 1 FROM thread_labels l WHERE l.thread_pk = t.pk AND l.label_id = ?2 AND l.unread_count > 0) THEN 0
                    WHEN EXISTS (SELECT 1 FROM thread_labels l WHERE l.thread_pk = t.pk AND l.label_id = ?2) THEN 1
                    ELSE 2
                  END,
                  t.last_date DESC, t.pk DESC
                LIMIT ?5
                """,
                arguments: [accountID.rawValue, SystemLabel.inbox, SystemLabel.trash, SystemLabel.spam, limit]
            )
        }
    }
}
