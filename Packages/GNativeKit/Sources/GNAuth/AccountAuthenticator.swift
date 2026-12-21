import Foundation
import GNGmail

/// Tokens of **one** account. The access token lives only in memory; the refresh token lives in the `TokenStore`.
/// Only one refresh runs at a time: concurrent callers share it.
public actor AccountAuthenticator: AccessTokenProvider {
    /// Renew this long before the expiry.
    static let expirySkew: TimeInterval = 60

    public nonisolated let account: String
    private let tokenClient: TokenClient
    private let store: any TokenStore
    private let now: @Sendable () -> Date
    private var accessTokenValue: String?
    private var accessExpiry = Date.distantPast
    private var idTokenValue: String?
    private var inflight: Task<String, any Error>?

    public init(
        account: String,
        client: OAuthClient,
        store: any TokenStore,
        session: URLSession = .shared,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.account = normalizedAccountKey(account)
        tokenClient = TokenClient(client: client, session: session)
        self.store = store
        self.now = now
    }

    /// Persists a fresh sign-in (refresh token in the store) and returns the authenticator primed with its access token.
    public static func enroll(
        _ result: SignInResult,
        client: OAuthClient,
        store: any TokenStore,
        session: URLSession = .shared,
        now: @escaping @Sendable () -> Date = { Date() }
    ) async throws -> AccountAuthenticator {
        do {
            try store.save(account: result.email, credential: StoredCredential(refreshToken: result.refreshToken, scopes: result.scopes))
        } catch let error as StoreError {
            throw AuthError.store(error)
        }
        let authenticator = AccountAuthenticator(account: result.email, client: client, store: store, session: session, now: now)
        await authenticator.prime(accessToken: result.accessToken, expiry: result.accessTokenExpiry, idToken: result.idToken)
        return authenticator
    }

    private func prime(accessToken: String, expiry: Date, idToken: String?) {
        accessTokenValue = accessToken
        accessExpiry = expiry
        idTokenValue = idToken
    }

    private var hasValidAccessToken: Bool {
        accessTokenValue != nil && accessExpiry.timeIntervalSince(now()) > Self.expirySkew
    }

    public func accessToken() async throws -> String {
        if hasValidAccessToken, let token = accessTokenValue { return token }
        return try await refreshShared()
    }

    public func invalidateAccessToken() {
        accessTokenValue = nil
        accessExpiry = .distantPast
    }

    /// The ID token for the push relay's `Bearer`; renews when missing or about to expire.
    public func idToken() async throws -> String {
        if let token = idTokenValue, let expiry = (try? IDTokenClaims(parsing: token))?.expiresAt,
           expiry.timeIntervalSince(now()) > Self.expirySkew {
            return token
        }
        _ = try await refreshShared()
        guard let token = idTokenValue else { throw AuthError.idToken("the token response had no id_token") }
        return token
    }

    public func grantedScopes() throws -> [String] {
        do {
            return try store.load(account: account)?.scopes ?? []
        } catch let error as StoreError {
            throw AuthError.store(error)
        }
    }

    /// Removes the account's credential from the store; with `revoke` the refresh token is also revoked at Google (best effort).
    public func signOut(revoke: Bool = true) async throws {
        let credential = try? store.load(account: account)
        invalidateAccessToken()
        idTokenValue = nil
        inflight?.cancel()
        inflight = nil
        do {
            try store.delete(account: account)
        } catch let error as StoreError {
            throw AuthError.store(error)
        }
        if revoke, let credential {
            await tokenClient.revoke(token: credential.refreshToken)
        }
    }

    // MARK: - Single flight

    private func refreshShared() async throws -> String {
        let task: Task<String, any Error>
        if let running = inflight {
            task = running
        } else {
            task = Task { try await self.performRefresh() }
            inflight = task
        }
        defer { if inflight == task { inflight = nil } }
        return try await task.value
    }

    private func performRefresh() async throws -> String {
        let credential: StoredCredential
        do {
            guard let stored = try store.load(account: account) else { throw AuthError.noCredential(account: account) }
            credential = stored
        } catch let error as StoreError {
            throw AuthError.store(error)
        }
        let response = try await tokenClient.refresh(refreshToken: credential.refreshToken)
        accessTokenValue = response.accessToken
        accessExpiry = now().addingTimeInterval(response.expiresIn)
        if let id = response.idToken { idTokenValue = id }
        if let rotated = response.refreshToken, rotated != credential.refreshToken {
            try? store.save(
                account: account,
                credential: StoredCredential(refreshToken: rotated, scopes: response.scopes ?? credential.scopes)
            )
        }
        return response.accessToken
    }
}
