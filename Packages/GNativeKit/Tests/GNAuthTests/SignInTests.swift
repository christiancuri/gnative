import Foundation
@testable import GNAuth
import Testing

private func fetch(_ url: URL) async -> Int? {
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    return (try? await session.data(from: url)).flatMap { ($0.1 as? HTTPURLResponse)?.statusCode }
}

@Suite("Loopback server")
struct LoopbackServerTests {
    @Test func receivesTheRedirectOnLoopback() async throws {
        let server = try await LoopbackServer.start()
        #expect(server.port > 0)
        #expect(server.redirectURI == "http://127.0.0.1:\(server.port)/")
        let status = Task { await fetch(URL(string: server.redirectURI + "?code=abc%2F1&state=xyz")!) } // swiftlint:disable:this force_unwrapping
        let callback = try await server.waitForCallback()
        #expect(callback == OAuthCallback(code: "abc/1", state: "xyz", error: nil))
        #expect(await status.value == 200)
        await server.stop()
    }

    @Test func ignoresFaviconAndKeepsWaiting() async throws {
        let server = try await LoopbackServer.start()
        let favicon = await fetch(URL(string: "http://127.0.0.1:\(server.port)/favicon.ico")!) // swiftlint:disable:this force_unwrapping
        #expect(favicon == 404)
        let status = Task { await fetch(URL(string: server.redirectURI + "?error=access_denied&state=s")!) } // swiftlint:disable:this force_unwrapping
        let callback = try await server.waitForCallback()
        #expect(callback.error == "access_denied")
        #expect(await status.value == 400)
    }

    @Test func cancellingTheWaitingTaskClosesTheServer() async throws {
        let server = try await LoopbackServer.start()
        let waiting = Task { try await server.waitForCallback() }
        try await Task.sleep(for: .milliseconds(50))
        waiting.cancel()
        await #expect(throws: CancellationError.self) { try await waiting.value }
        try await Task.sleep(for: .milliseconds(100))
        let status = await fetch(URL(string: "http://127.0.0.1:\(server.port)/?code=late&state=s")!) // swiftlint:disable:this force_unwrapping
        #expect(status == nil)
    }

    @Test func failEndsTheWaitWithThatError() async throws {
        let server = try await LoopbackServer.start()
        let waiting = Task { try await server.waitForCallback() }
        try await Task.sleep(for: .milliseconds(50))
        await server.fail(.timedOut)
        await #expect(throws: AuthError.timedOut) { try await waiting.value }
    }

    @Test func parsesOnlyTheRootCallback() {
        #expect(LoopbackServer.parseRequest("GET /?code=1&state=2 HTTP/1.1\r\nHost: x\r\n\r\n")
            == .callback(OAuthCallback(code: "1", state: "2", error: nil)))
        #expect(LoopbackServer.parseRequest("GET /other?code=1 HTTP/1.1\r\n\r\n") == .other)
        #expect(LoopbackServer.parseRequest("POST /?code=1 HTTP/1.1\r\n\r\n") == .other)
        #expect(LoopbackServer.parseRequest("GET / HTTP/1.1\r\n\r\n") == .other)
        #expect(LoopbackServer.parseRequest("") == .other)
    }
}

@Suite("Google sign-in")
struct SignInTests {
    private func makeSignIn(_ server: StubServer, timeout: Duration = .seconds(30)) -> GoogleSignIn {
        GoogleSignIn(client: testClient, session: server.session(), timeout: timeout, now: { Date(timeIntervalSince1970: 1_800_000_000) })
    }

    private func query(_ url: URL) -> [String: String] {
        Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    @Test func fullFlowExchangesTheCodeWithTheVerifier() async throws {
        let idToken = makeIDToken(email: "Ana@Example.test", expiresAt: Date(timeIntervalSince1970: 1_900_000_000))
        let server = StubServer { _ in
            StubResponse(json: tokenJSON(access: "acc", refresh: "ref", idToken: idToken, scope: "openid email https://www.googleapis.com/auth/gmail.modify"))
        }
        let captured = Capture<URL>()
        let result = try await makeSignIn(server).signIn(loginHint: "ana@example.test") { url in
            captured.set(url)
            let params = self.query(url)
            let redirect = params["redirect_uri"] ?? ""
            _ = await fetch(URL(string: redirect + "?code=auth-code&state=" + (params["state"] ?? ""))!) // swiftlint:disable:this force_unwrapping
        }
        #expect(result.email == "ana@example.test")
        #expect(result.refreshToken == "ref")
        #expect(result.accessToken == "acc")
        #expect(result.scopes == ["openid", "email", "https://www.googleapis.com/auth/gmail.modify"])
        #expect(result.accessTokenExpiry == Date(timeIntervalSince1970: 1_800_003_600))
        #expect(!String(reflecting: result).contains("ref"))

        let params = query(try #require(captured.value))
        #expect(params["response_type"] == "code")
        #expect(params["code_challenge_method"] == "S256")
        #expect(params["access_type"] == "offline")
        #expect(params["login_hint"] == "ana@example.test")
        #expect(params["scope"] == GoogleScope.standard.joined(separator: " "))
        #expect(params["redirect_uri"]?.hasPrefix("http://127.0.0.1:") == true)
        let challenge = try #require(params["code_challenge"])

        let exchange = formFields(try #require(server.requests.first))
        #expect(exchange["grant_type"] == "authorization_code")
        #expect(exchange["code"] == "auth-code")
        #expect(exchange["redirect_uri"] == params["redirect_uri"])
        #expect(PKCE.challenge(for: try #require(exchange["code_verifier"])) == challenge)
    }

    @Test func stateMismatchIsRejectedBeforeTheExchange() async throws {
        let server = StubServer { _ in StubResponse(json: tokenJSON()) }
        await #expect(throws: AuthError.stateMismatch) {
            try await makeSignIn(server).signIn { url in
                let redirect = self.query(url)["redirect_uri"] ?? ""
                _ = await fetch(URL(string: redirect + "?code=c&state=forged")!) // swiftlint:disable:this force_unwrapping
            }
        }
        #expect(server.requests.isEmpty)
    }

    @Test func userDenialSurfacesAsAccessDenied() async throws {
        let server = StubServer { _ in StubResponse(json: tokenJSON()) }
        await #expect(throws: AuthError.accessDenied("access_denied")) {
            try await makeSignIn(server).signIn { url in
                let redirect = self.query(url)["redirect_uri"] ?? ""
                _ = await fetch(URL(string: redirect + "?error=access_denied")!) // swiftlint:disable:this force_unwrapping
            }
        }
    }

    @Test func missingRefreshTokenIsAnError() async throws {
        let idToken = makeIDToken(email: "a@example.test", expiresAt: Date(timeIntervalSince1970: 1_900_000_000))
        let server = StubServer { _ in StubResponse(json: tokenJSON(idToken: idToken)) }
        await #expect(throws: AuthError.missingRefreshToken) {
            try await makeSignIn(server).signIn { url in
                let params = self.query(url)
                let target = (params["redirect_uri"] ?? "") + "?code=c&state=" + (params["state"] ?? "")
                _ = await fetch(URL(string: target)!) // swiftlint:disable:this force_unwrapping
            }
        }
    }

    @Test func cancellingTheTaskStopsTheFlow() async throws {
        let server = StubServer { _ in StubResponse(json: tokenJSON()) }
        let signIn = makeSignIn(server)
        let opened = Capture<URL>()
        let task = Task { try await signIn.signIn { opened.set($0) } }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        let redirect = self.query(try #require(opened.value))["redirect_uri"] ?? ""
        try await Task.sleep(for: .milliseconds(100))
        #expect(await fetch(URL(string: redirect + "?code=late")!) == nil) // swiftlint:disable:this force_unwrapping
        #expect(server.requests.isEmpty)
    }

    @Test func stoppingTheServerEndsTheWaitWithCancellationAndReleasesThePort() async throws {
        let server = try await LoopbackServer.start()
        let port = server.port
        let waiting = Task { try await server.waitForCallback() }
        try await Task.sleep(for: .milliseconds(50))
        await server.stop()
        await #expect(throws: CancellationError.self) { try await waiting.value }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await fetch(URL(string: "http://127.0.0.1:\(port)/?code=late")!) == nil) // swiftlint:disable:this force_unwrapping
    }

    @Test func timesOutWhenTheUserNeverReturns() async throws {
        let server = StubServer { _ in StubResponse(json: tokenJSON()) }
        await #expect(throws: AuthError.timedOut) {
            try await makeSignIn(server, timeout: .milliseconds(100)).signIn { _ in }
        }
    }
}
