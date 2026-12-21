import Foundation
@testable import GNAppCore
import GNAuth
import Synchronization
import Testing

/// A sign-in that waits for the browser forever, like the real one with the tab closed: it only ends when its task is cancelled.
private final class PendingSignIn: Sendable {
    let started = Mutex(0)
    let cancelled = Mutex(0)

    var signIn: @Sendable (String?) async throws -> SignInResult {
        { [self] _ in
            started.withLock { $0 += 1 }
            do {
                try await Task.sleep(for: .seconds(60))
            } catch {
                cancelled.withLock { $0 += 1 }
                throw error
            }
            throw AuthError.timedOut
        }
    }
}

struct SignInCancelTests {
    private func waitUntil(_ condition: @Sendable () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func cancelSignInStopsThePendingAttemptAndFreesTheUI() async throws {
        let pending = PendingSignIn()
        let harness = try Harness(signIn: pending.signIn)
        let services = harness.services
        let attempt = Task { try await services.addAccount() }
        await waitUntil { pending.started.withLock { $0 } == 1 }
        #expect(await services.isSigningIn)
        await services.cancelSignIn()
        await #expect(throws: CancellationError.self) { try await attempt.value }
        #expect(pending.cancelled.withLock { $0 } == 1)
        #expect(await !services.isSigningIn)
        #expect(await services.orderedAccounts().isEmpty)
    }

    @Test func aSecondAttemptCancelsTheFirstFirst() async throws {
        let pending = PendingSignIn()
        let harness = try Harness(signIn: pending.signIn)
        let services = harness.services
        let first = Task { try await services.addAccount() }
        await waitUntil { pending.started.withLock { $0 } == 1 }
        let second = Task { try await services.addAccount() }
        await #expect(throws: CancellationError.self) { try await first.value }
        // The first one was closed before the second one started: never two at once.
        await waitUntil { pending.started.withLock { $0 } == 2 }
        #expect(pending.cancelled.withLock { $0 } == 1)
        await services.cancelSignIn()
        await #expect(throws: CancellationError.self) { try await second.value }
        #expect(await !services.isSigningIn)
    }

    @Test func aTimeoutEndsTheAttemptWithTimedOut() async throws {
        let harness = try Harness(signIn: { _ in throw AuthError.timedOut })
        await #expect(throws: AuthError.timedOut) { try await harness.services.addAccount() }
        #expect(await !harness.services.isSigningIn)
    }

    @Test func cancellingTheCallerCancelsTheSignIn() async throws {
        let pending = PendingSignIn()
        let harness = try Harness(signIn: pending.signIn)
        let services = harness.services
        let attempt = Task { try await services.addAccount() }
        await waitUntil { pending.started.withLock { $0 } == 1 }
        attempt.cancel()
        await #expect(throws: CancellationError.self) { try await attempt.value }
        await waitUntil { pending.cancelled.withLock { $0 } == 1 }
        #expect(pending.cancelled.withLock { $0 } == 1)
    }
}
