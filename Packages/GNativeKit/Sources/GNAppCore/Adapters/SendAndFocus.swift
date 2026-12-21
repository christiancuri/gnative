import Foundation
import GNCore
import GNSync
import Synchronization

/// One send update with its account.
public struct AccountSendUpdate: Sendable, Equatable {
    public var accountID: AccountID
    public var update: SendUpdate
}

/// Fans the outbox updates out to every subscriber (the composer's toasts and the "Sent late" HUD). The sync stream itself has one
/// consumer, the services' own pump, so anyone else listens here.
final class SendUpdateHub: Sendable {
    private let continuations = Mutex<[UUID: AsyncStream<AccountSendUpdate>.Continuation]>([:])

    func stream() -> AsyncStream<AccountSendUpdate> {
        AsyncStream { continuation in
            let id = UUID()
            continuations.withLock { $0[id] = continuation }
            continuation.onTermination = { [weak self] _ in
                self?.continuations.withLock { _ = $0.removeValue(forKey: id) }
            }
        }
    }

    func publish(_ update: AccountSendUpdate) {
        let targets = continuations.withLock { Array($0.values) }
        for continuation in targets { continuation.yield(update) }
    }
}

/// The accounts a Focus filter hides: they neither notify nor raise the badge popup. `nil` shows all.
final class FocusMute: Sendable {
    private let visible = Mutex<Set<AccountID>?>(nil)

    func set(_ accounts: Set<AccountID>?) { visible.withLock { $0 = accounts } }
    func allows(_ account: AccountID) -> Bool { visible.withLock { $0?.contains(account) ?? true } }
}

extension AppServices {
    /// Outbox updates of every account: queued, sent (with `late`), waiting, failed.
    public nonisolated var sendUpdates: AsyncStream<AccountSendUpdate> { sendHub.stream() }

    /// Focus filter: `nil` notifies for every account; a set notifies only for those accounts.
    public nonisolated func setFocusVisibleAccounts(_ accounts: Set<AccountID>?) { focusMute.set(accounts) }
}
