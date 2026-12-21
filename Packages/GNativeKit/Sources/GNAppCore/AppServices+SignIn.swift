import Foundation
import GNAuth

extension AppServices {
    /// Runs one Google sign-in. A new attempt first cancels the pending one and waits until its loopback server is closed, so there are
    /// never two servers. Cancelling the caller (or `cancelSignIn()`) closes the server at once and throws `CancellationError`.
    func runSignIn(loginHint: String?) async throws -> SignInResult {
        while let pending = signInAttempt {
            pending.task.cancel()
            _ = try? await pending.task.value
            if signInAttempt?.id == pending.id { signInAttempt = nil }
        }
        let signIn = configuration.signIn
        let task = Task { try await signIn(loginHint) }
        let id = UUID()
        signInAttempt = (id, task)
        defer {
            if signInAttempt?.id == id {
                signInAttempt = nil
                SignInLinks.shared.clear()
            }
        }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    /// "Cancel" while waiting for Google: stops the loopback server and the pending sign-in at once.
    public func cancelSignIn() {
        signInAttempt?.task.cancel()
    }

    public var isSigningIn: Bool { signInAttempt != nil }
}
