import Foundation
import Observation

/// A toast request (HANDOFF-3 §2.1). One toast is shown at a time.
public struct ToastRequest: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        /// An undoable action: "Archived “subject”" with Undo.
        case undoable
        /// Plain information: "Message sent", "Account reconnected."
        case info
        /// Send held for undo: "Sending in N s" with a countdown ring.
        case sending
        /// Failure with Retry.
        case failure
    }

    public var id = UUID()
    public var kind: Kind
    public var message: String
    public var accountID: AccountID?
    public var actionTitle: String?
    /// Seconds on screen: 6 for an action, 3 for "Message sent", the undo-send window for sending.
    public var duration: TimeInterval

    public init(
        kind: Kind,
        message: String,
        accountID: AccountID? = nil,
        actionTitle: String? = nil,
        duration: TimeInterval
    ) {
        self.kind = kind
        self.message = message
        self.accountID = accountID
        self.actionTitle = actionTitle
        self.duration = duration
    }

    public static func archived(_ subject: String, account: AccountID?) -> ToastRequest {
        ToastRequest(kind: .undoable, message: "Archived “\(subject)”", accountID: account, actionTitle: "Undo", duration: 6)
    }

    public static func sent(account: AccountID?) -> ToastRequest {
        ToastRequest(kind: .info, message: "Message sent", accountID: account, duration: 3)
    }

    public static func sending(seconds: Int, account: AccountID?) -> ToastRequest {
        ToastRequest(kind: .sending, message: "Sending in \(seconds) s", accountID: account, actionTitle: "Undo", duration: TimeInterval(seconds))
    }

    public static func failed(_ message: String, account: AccountID?) -> ToastRequest {
        ToastRequest(kind: .failure, message: message, accountID: account, actionTitle: "Retry", duration: 6)
    }

    public static func reconnected(account: AccountID?) -> ToastRequest {
        ToastRequest(kind: .info, message: "Account reconnected.", accountID: account, duration: 3)
    }
}

/// Holds the toast on screen, dismisses it after its duration and runs its action (undo, retry).
@MainActor
@Observable
public final class ToastCenter {
    public private(set) var current: ToastRequest?
    /// Remaining fraction (1 → 0) of a `.sending` toast.
    public private(set) var remaining: Double = 1

    @ObservationIgnored private var action: (@MainActor () -> Void)?
    @ObservationIgnored private var timer: Task<Void, Never>?

    public init() {}

    /// Shows `request`, replacing the current toast. `action` runs when the action button is used.
    public func show(_ request: ToastRequest, action: (@MainActor () -> Void)? = nil) {
        timer?.cancel()
        current = request
        self.action = action
        remaining = 1
        let id = request.id
        let duration = request.duration
        timer = Task { [weak self] in
            let steps = max(Int(duration * 20), 1)
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(50))
                if Task.isCancelled { return }
                self?.tick(id: id, fraction: 1 - Double(step) / Double(steps))
            }
            self?.dismiss(id: id)
        }
    }

    public func performAction() {
        let run = action
        dismiss()
        run?()
    }

    public func dismiss() {
        timer?.cancel()
        current = nil
        action = nil
    }

    private func tick(id: UUID, fraction: Double) {
        guard current?.id == id else { return }
        remaining = fraction
    }

    private func dismiss(id: UUID) {
        guard current?.id == id else { return }
        dismiss()
    }
}
