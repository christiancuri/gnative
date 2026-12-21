import Foundation

public enum OnboardingStep: Int, CaseIterable, Sendable {
    case welcome, account, notifications, defaultMail, ready

    /// The name in the list on the left.
    public var title: String {
        switch self {
        case .welcome: "Welcome"
        case .account: "Google account"
        case .notifications: "Notifications"
        case .defaultMail: "Default mail app"
        case .ready: "Ready"
        }
    }
}

/// The first-run flow as a state machine: no views, no system calls. "Waiting for browser…" is a state of the account step.
public struct OnboardingFlow: Equatable, Sendable {
    public enum Progress: Equatable, Sendable { case done, current, upcoming }

    public private(set) var step = OnboardingStep.welcome
    public private(set) var isWaitingForBrowser = false
    public private(set) var isFinished = false
    public private(set) var accountEmail: String?

    public init() {}

    public func progress(of other: OnboardingStep) -> Progress {
        if other.rawValue < step.rawValue || (isFinished && other == .ready) { return .done }
        return other == step ? .current : .upcoming
    }

    /// Whether the flow opens: on the first run, and whenever there is no account.
    public static func shouldShow(completedBefore: Bool, accountCount: Int) -> Bool {
        !completedBefore || accountCount == 0
    }

    /// "Continue" on the welcome step.
    public mutating func start() {
        guard step == .welcome else { return }
        step = .account
    }

    /// "Add Account": the browser opens and the step waits.
    public mutating func beginSignIn() {
        guard step == .account else { return }
        isWaitingForBrowser = true
    }

    /// "Cancel" while waiting.
    public mutating func cancelSignIn() { isWaitingForBrowser = false }

    /// The sign-in finished: the account is here and the flow moves on.
    public mutating func accountAdded(email: String) {
        guard step == .account else { return }
        accountEmail = email
        isWaitingForBrowser = false
        step = .notifications
    }

    /// "Not Now" on the account step leaves the flow without an account; on the next steps it skips that step.
    public mutating func skip() {
        isWaitingForBrowser = false
        switch step {
        case .welcome, .account: isFinished = true
        case .notifications: step = .defaultMail
        case .defaultMail: step = .ready
        case .ready: isFinished = true
        }
    }

    /// The step's main action was done ("Allow Notifications", "Make Default"): on to the next step.
    public mutating func completeStep() {
        switch step {
        case .notifications: step = .defaultMail
        case .defaultMail: step = .ready
        default: break
        }
    }

    /// "Open Mailbox".
    public mutating func finish() {
        guard step == .ready else { return }
        isFinished = true
    }
}
