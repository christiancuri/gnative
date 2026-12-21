import Foundation
import Synchronization

/// The Google sign-in address of the flow in progress, so "Copy Link" and "Open Again" can offer it when the browser opened the wrong
/// profile. The address holds the client id, the PKCE challenge and a one-time state: nothing that signs anyone in on its own.
public final class SignInLinks: Sendable {
    public static let shared = SignInLinks()

    private let current = Mutex<URL?>(nil)

    public init() {}

    public func record(_ url: URL) { current.withLock { $0 = url } }
    public var last: URL? { current.withLock { $0 } }
    public func clear() { current.withLock { $0 = nil } }
}
