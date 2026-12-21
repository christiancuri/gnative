import Foundation

/// The outcome of a completed sign-in. Contains secrets: never log it.
public struct SignInResult: Sendable, CustomDebugStringConvertible {
    public var email: String
    public var refreshToken: String
    public var scopes: [String]
    public var accessToken: String
    public var accessTokenExpiry: Date
    public var idToken: String?

    public var debugDescription: String { "SignInResult(email: \(email), tokens: <redacted>)" }
}

/// Authorization-code flow with PKCE and a loopback redirect.
public struct GoogleSignIn: Sendable {
    public var client: OAuthClient
    public var session: URLSession
    /// How long to wait for the user in the browser.
    public var timeout: Duration
    public var now: @Sendable () -> Date

    public init(client: OAuthClient, session: URLSession = .shared, timeout: Duration = .seconds(300), now: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client
        self.session = session
        self.timeout = timeout
        self.now = now
    }

    /// Opens `openBrowser` with the consent URL and waits for the redirect. Cancelling the calling task cancels the flow
    /// (the loopback port closes and `CancellationError` is thrown; a cancel is never an `AuthError`).
    public func signIn(
        scopes: [String] = GoogleScope.standard,
        loginHint: String? = nil,
        openBrowser: @Sendable (URL) async -> Void
    ) async throws -> SignInResult {
        let server = try await LoopbackServer.start()
        do {
            let result = try await withTaskCancellationHandler {
                try await run(server: server, scopes: scopes, loginHint: loginHint, openBrowser: openBrowser)
            } onCancel: {
                Task { await server.fail(.cancelled) }
            }
            await server.stop()
            return result
        } catch {
            await server.stop()
            throw error is CancellationError || error as? AuthError == .cancelled ? CancellationError() : error
        }
    }

    private func run(
        server: LoopbackServer,
        scopes: [String],
        loginHint: String?,
        openBrowser: @Sendable (URL) async -> Void
    ) async throws -> SignInResult {
        let pkce = PKCE.generate()
        let state = PKCE.randomToken(bytes: 24)
        let redirect = server.redirectURI
        let url = try authorizationURL(scopes: scopes, pkce: pkce, state: state, redirect: redirect, loginHint: loginHint)
        let timer = Task { [timeout] in
            try await Task.sleep(for: timeout)
            await server.fail(.timedOut)
        }
        defer { timer.cancel() }
        await openBrowser(url)
        let callback = try await server.waitForCallback()
        if let error = callback.error { throw AuthError.accessDenied(error) }
        guard callback.state == state else { throw AuthError.stateMismatch }
        guard let code = callback.code else { throw AuthError.invalidResponse("redirect without code") }
        let tokens = try await TokenClient(client: client, session: session)
            .exchange(code: code, verifier: pkce.verifier, redirectURI: redirect)
        guard let refresh = tokens.refreshToken else { throw AuthError.missingRefreshToken }
        guard let idToken = tokens.idToken, let email = try IDTokenClaims(parsing: idToken).email, !email.isEmpty else {
            throw AuthError.idToken("no e-mail in the ID token")
        }
        return SignInResult(
            email: normalizedAccountKey(email),
            refreshToken: refresh,
            scopes: tokens.scopes ?? scopes,
            accessToken: tokens.accessToken,
            accessTokenExpiry: now().addingTimeInterval(tokens.expiresIn),
            idToken: idToken
        )
    }

    func authorizationURL(scopes: [String], pkce: PKCE, state: String, redirect: String, loginHint: String?) throws -> URL {
        guard var components = URLComponents(url: client.authURL, resolvingAgainstBaseURL: false) else {
            throw AuthError.insecureURL("auth_uri")
        }
        var items = [
            URLQueryItem(name: "client_id", value: client.clientID),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]
        if let loginHint { items.append(URLQueryItem(name: "login_hint", value: loginHint)) }
        components.queryItems = items
        // URLComponents leaves "+" and "&"-safe chars alone in values; spaces become %20, which Google accepts.
        guard let url = components.url else { throw AuthError.insecureURL("auth_uri") }
        return url
    }
}
