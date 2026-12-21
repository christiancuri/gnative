import AppKit
import Foundation
import GNAuth
import GNCore
import GNDesign
import Observation

/// The account the sign-in added, as the steps show it.
struct OnboardingAccount: Equatable {
    var email: String
    var initial: String
    var tint: AccountTint
}

/// What the onboarding asks of the system. The live one is `LiveOnboardingEffects`; the capture and the tests use a fake.
@MainActor
protocol OnboardingEffects: AnyObject {
    /// Runs the Google sign-in (the browser opens) and returns the new account.
    func addAccount() async throws -> OnboardingAccount
    func cancelSignIn()
    func copySignInLink()
    func openSignInLink()
    /// Shows the system permission prompt; `true` when alerts are allowed.
    func requestNotifications() async -> Bool
    /// Asks macOS to make gnative the `mailto:` handler (the system confirms with the user); returns whether it is now.
    func makeDefaultMailApp() async -> Bool
}

/// The view model of the onboarding window: the flow plus what each button does.
@MainActor
@Observable
final class OnboardingModel {
    private(set) var flow = OnboardingFlow()
    private(set) var account: OnboardingAccount?
    private(set) var problem: String?
    private(set) var notificationsAllowed: Bool?
    private(set) var isDefaultMailApp = false
    /// Called once, when the flow ends (any way out).
    @ObservationIgnored var onFinish: (_ addedAccount: Bool) -> Void = { _ in }
    @ObservationIgnored private let effects: any OnboardingEffects
    @ObservationIgnored private var signIn: Task<Void, Never>?

    init(effects: any OnboardingEffects) { self.effects = effects }

    var step: OnboardingStep { flow.step }
    var isWaiting: Bool { flow.isWaitingForBrowser }

    func progress(of step: OnboardingStep) -> OnboardingFlow.Progress { flow.progress(of: step) }

    func start() { flow.start() }

    func addAccount() {
        guard !flow.isWaitingForBrowser else { return }
        problem = nil
        flow.beginSignIn()
        signIn?.cancel()
        signIn = Task { [weak self] in
            guard let self else { return }
            do {
                let added = try await effects.addAccount()
                guard !Task.isCancelled, flow.isWaitingForBrowser else { return }
                account = added
                flow.accountAdded(email: added.email)
            } catch {
                guard !Task.isCancelled else { return }
                flow.cancelSignIn()
                problem = (error as? AuthError) == .timedOut ? "Sign-in timed out. Try again." : "Google sign-in didn’t finish. Try again."
            }
        }
    }

    func cancelSignIn() {
        signIn?.cancel()
        effects.cancelSignIn()
        flow.cancelSignIn()
    }

    func copyLink() { effects.copySignInLink() }

    /// "Open Again": opens the same Google address in the browser again.
    func openAgain() { effects.openSignInLink() }

    func allowNotifications() {
        Task { [weak self] in
            guard let self else { return }
            notificationsAllowed = await effects.requestNotifications()
            flow.completeStep()
        }
    }

    func makeDefault() {
        Task { [weak self] in
            guard let self else { return }
            isDefaultMailApp = await effects.makeDefaultMailApp()
            flow.completeStep()
        }
    }

    /// "Not Now" on any step.
    func skip() {
        signIn?.cancel()
        flow.skip()
        finishIfNeeded()
    }

    func openMailbox() {
        flow.finish()
        finishIfNeeded()
    }

    /// The window was closed: the flow is over.
    func windowClosed() {
        signIn?.cancel()
        guard !flow.isFinished else { return }
        flow.skip()
        if !flow.isFinished { flow.finish() }
        finishIfNeeded()
    }

    private var notified = false

    private func finishIfNeeded() {
        guard flow.isFinished, !notified else { return }
        notified = true
        onFinish(account != nil)
    }
}
