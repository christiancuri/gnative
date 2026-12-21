import AppKit
import GNAppCore
import GNAuth
import GNCore

/// Adding an account and signing in again (SW-72): one attempt at a time, always cancellable.
extension MainWindowModel {
    /// The rail's +, the menu and the No Accounts screen: Google sign-in in the browser, then the account syncs. Starting again while
    /// a sign-in is pending cancels the old one first.
    func addAccount() {
        guard let services else { return }
        let generation = beginSignIn()
        Task { [weak self] in
            do {
                let account = try await services.addAccount()
                self?.toasts.show(ToastRequest(kind: .info, message: "\(account.email) added.", accountID: account.id, duration: 4))
            } catch {
                self?.signInFailed(error, retryTitle: "Couldn’t add the account.", retry: { self?.addAccount() })
            }
            self?.endSignIn(generation)
        }
    }

    /// "Sign in again" on an account whose login expired.
    func reauthenticate(_ account: RailAccount) {
        guard let services else { return }
        let generation = beginSignIn()
        Task { [weak self] in
            do {
                try await services.reauthenticate(account.id)
                self?.toasts.show(ToastRequest(kind: .info, message: "Account reconnected.", accountID: account.id, duration: 4))
            } catch {
                self?.signInFailed(error, retryTitle: "Couldn’t sign in to \(account.email).", retry: { self?.reauthenticate(account) })
            }
            self?.endSignIn(generation)
        }
    }

    /// Cancel while "Waiting for Google in your browser…": stops the loopback server and the pending sign-in, and re-enables the buttons.
    func cancelSignIn() {
        guard isSigningIn else { return }
        signInGeneration += 1
        isSigningIn = false
        SignInLinks.shared.clear()
        if let services { Task { await services.cancelSignIn() } }
    }

    /// "Open the page again": the same Google address, for when the tab was closed or the wrong browser profile opened.
    func openSignInPageAgain() {
        guard let url = SignInLinks.shared.last else { return }
        NSWorkspace.shared.open(url)
    }

    private func beginSignIn() -> Int {
        signInGeneration += 1
        isSigningIn = true
        return signInGeneration
    }

    private func endSignIn(_ generation: Int) {
        if generation == signInGeneration { isSigningIn = false }
    }

    /// A cancel is silent, a timeout is a plain notice, anything else is a failure with Retry.
    private func signInFailed(_ error: any Error, retryTitle: String, retry: @escaping @MainActor () -> Void) {
        if error is CancellationError { return }
        if (error as? AuthError) == .timedOut {
            toasts.show(ToastRequest(kind: .info, message: "Sign-in timed out. Try again.", duration: 6))
            return
        }
        toasts.show(ToastRequest(kind: .failure, message: retryTitle, actionTitle: "Retry", duration: 8), action: retry)
    }
}
