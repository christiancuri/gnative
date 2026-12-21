import Foundation
import GNCore
import GNMime
import GNSync
import Synchronization

/// Fans the sign-in codes and links found in new mail out to every subscriber (the code HUD and the menu bar item).
final class LoginCodeHub: Sendable {
    private let continuations = Mutex<[UUID: AsyncStream<LoginCodeArrival>.Continuation]>([:])

    func stream() -> AsyncStream<LoginCodeArrival> {
        AsyncStream { continuation in
            let id = UUID()
            continuations.withLock { $0[id] = continuation }
            continuation.onTermination = { [weak self] _ in
                self?.continuations.withLock { _ = $0.removeValue(forKey: id) }
            }
        }
    }

    func publish(_ arrival: LoginCodeArrival) {
        let targets = continuations.withLock { Array($0.values) }
        for continuation in targets { continuation.yield(arrival) }
    }
}

extension AppServices {
    /// Codes and sign-in links of mail that arrives while the app runs, with the account that received them. The content never leaves
    /// the process: only the app's own HUD and menu read this.
    public nonisolated var loginCodes: AsyncStream<LoginCodeArrival> { codeHub.stream() }

    func publishCodes(_ messages: [NewMessage], account: AccountID) {
        for message in messages {
            guard let found = LoginCodeDetector.detect(subject: message.subject, text: message.snippet, sender: message.senderEmail) else { continue }
            let kind: LoginCodeArrival.Kind
            switch found.kind {
            case let .code(value): kind = .code(value)
            case let .link(url): kind = .link(url)
            }
            codeHub.publish(LoginCodeArrival(
                accountID: account, threadID: message.threadID, messageID: message.messageID,
                sender: message.senderName ?? message.senderEmail ?? "Sign-in",
                senderAddress: message.senderEmail, kind: kind, receivedAt: message.receivedAt
            ))
        }
    }
}
