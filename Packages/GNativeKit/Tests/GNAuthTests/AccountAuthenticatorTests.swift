import Foundation
@testable import GNAuth
import GNGmail
import Testing

@Suite("Account authenticator")
struct AccountAuthenticatorTests {
    private let account = "ana@example.test"

    private func makeStore(refresh: String = "refresh-1") throws -> InMemoryTokenStore {
        let store = InMemoryTokenStore()
        try store.save(account: account, credential: StoredCredential(refreshToken: refresh, scopes: GoogleScope.standard))
        return store
    }

    private func authenticator(_ server: StubServer, store: InMemoryTokenStore, now: FakeNow = FakeNow()) -> AccountAuthenticator {
        AccountAuthenticator(account: account, client: testClient, store: store, session: server.session(), now: { now.date })
    }

    @Test func refreshesWithTheStoredTokenAndCaches() async throws {
        let server = StubServer { _ in StubResponse(json: tokenJSON(access: "a-1")) }
        let auth = authenticator(server, store: try makeStore())
        #expect(try await auth.accessToken() == "a-1")
        #expect(try await auth.accessToken() == "a-1")
        #expect(server.requests.count == 1)
        let fields = formFields(try #require(server.requests.first))
        #expect(fields["grant_type"] == "refresh_token")
        #expect(fields["refresh_token"] == "refresh-1")
        #expect(fields["client_id"] == testClient.clientID)
        #expect(fields["client_secret"] == "client-secret-value")
    }

    @Test func concurrentCallersShareOneRefresh() async throws {
        let server = StubServer { _ in
            Thread.sleep(forTimeInterval: 0.05)
            return StubResponse(json: tokenJSON(access: "shared"))
        }
        let auth = authenticator(server, store: try makeStore())
        let tokens = await withTaskGroup(of: String?.self) { group in
            for _ in 0..<25 { group.addTask { try? await auth.accessToken() } }
            var values: [String?] = []
            for await value in group { values.append(value) }
            return values
        }
        #expect(tokens.allSatisfy { $0 == "shared" })
        #expect(tokens.count == 25)
        #expect(server.requests.count == 1)
    }

    @Test func renewsNearExpiryAndAfterInvalidation() async throws {
        let counter = CallCounter()
        let server = StubServer { _ in StubResponse(json: tokenJSON(access: "a-\(counter.next() + 1)", expiresIn: 3_600)) }
        let now = FakeNow()
        let auth = authenticator(server, store: try makeStore(), now: now)
        #expect(try await auth.accessToken() == "a-1")
        now.advance(3_600 - 30)
        #expect(try await auth.accessToken() == "a-2")
        await auth.invalidateAccessToken()
        #expect(try await auth.accessToken() == "a-3")
        #expect(server.requests.count == 3)
    }

    @Test func invalidGrantMeansReauthAndKeepsTheCredential() async throws {
        let body = "{\"error\":\"invalid_grant\",\"error_description\":\"Token has been expired or revoked.\"}"
        let server = StubServer { _ in StubResponse(status: 400, json: body) }
        let store = try makeStore()
        let auth = authenticator(server, store: store)
        await #expect(throws: AuthError.reauthRequired) { try await auth.accessToken() }
        #expect(try store.load(account: account) != nil)
    }

    @Test func transientFailuresAreMarkedTransient() async throws {
        let offline = StubServer { _ in throw URLError(.notConnectedToInternet) }
        let auth = authenticator(offline, store: try makeStore())
        do {
            _ = try await auth.accessToken()
            Issue.record("expected an error")
        } catch let error as AuthError {
            #expect(error.isTransient)
        }
        let unavailable = StubServer { _ in StubResponse(status: 503, json: "{\"error\":\"backend_error\"}") }
        do {
            _ = try await authenticator(unavailable, store: try makeStore()).accessToken()
            Issue.record("expected an error")
        } catch let error as AuthError {
            #expect(error.isTransient)
        }
    }

    @Test func missingCredentialFailsWithoutCallingGoogle() async throws {
        let server = StubServer { _ in StubResponse(json: tokenJSON()) }
        let auth = authenticator(server, store: InMemoryTokenStore())
        await #expect(throws: AuthError.noCredential(account: account)) { try await auth.accessToken() }
        #expect(server.requests.isEmpty)
    }

    @Test func rotatedRefreshTokenIsPersisted() async throws {
        let server = StubServer { _ in StubResponse(json: tokenJSON(refresh: "refresh-2")) }
        let store = try makeStore()
        _ = try await authenticator(server, store: store).accessToken()
        #expect(try store.load(account: account)?.refreshToken == "refresh-2")
        #expect(try store.load(account: account)?.scopes == GoogleScope.standard)
    }

    @Test func idTokenIsServedFromTheRefreshAndRenewedWhenExpired() async throws {
        let now = FakeNow()
        let fresh = makeIDToken(email: account, expiresAt: now.date.addingTimeInterval(3_600))
        let server = StubServer { _ in StubResponse(json: tokenJSON(idToken: fresh)) }
        let auth = authenticator(server, store: try makeStore(), now: now)
        #expect(try await auth.idToken() == fresh)
        #expect(try await auth.idToken() == fresh)
        #expect(server.requests.count == 1)
        now.advance(7_200)
        _ = try await auth.idToken()
        #expect(server.requests.count == 2)
    }

    @Test func idTokenMissingFromResponseIsAnError() async throws {
        let server = StubServer { _ in StubResponse(json: tokenJSON()) }
        let auth = authenticator(server, store: try makeStore())
        await #expect(throws: AuthError.self) { try await auth.idToken() }
    }

    @Test func signOutRemovesTheKeychainItemAndRevokes() async throws {
        let server = StubServer { _ in StubResponse(json: "{}") }
        let store = try makeStore()
        let auth = authenticator(server, store: store)
        try await auth.signOut()
        #expect(try store.load(account: account) == nil)
        let request = try #require(server.requests.first)
        #expect(request.url.path() == "/revoke")
        #expect(formFields(request)["token"] == "refresh-1")

        let quiet = StubServer { _ in StubResponse(json: "{}") }
        let other = try makeStore()
        try await authenticator(quiet, store: other).signOut(revoke: false)
        #expect(try other.load(account: account) == nil)
        #expect(quiet.requests.isEmpty)
    }

    @Test func conformsToTheGmailTokenProvider() async throws {
        let server = StubServer { _ in StubResponse(json: tokenJSON(access: "via-protocol")) }
        let provider: any AccessTokenProvider = authenticator(server, store: try makeStore())
        #expect(try await provider.accessToken() == "via-protocol")
    }

    @Test func enrollSavesTheCredentialAndPrimesTheCache() async throws {
        let server = StubServer { _ in StubResponse(json: tokenJSON()) }
        let store = InMemoryTokenStore()
        let now = FakeNow()
        let result = SignInResult(
            email: account, refreshToken: "r-new", scopes: ["openid"], accessToken: "primed",
            accessTokenExpiry: now.date.addingTimeInterval(3_000), idToken: nil
        )
        let auth = try await AccountAuthenticator.enroll(result, client: testClient, store: store, session: server.session(), now: { now.date })
        #expect(try await auth.accessToken() == "primed")
        #expect(server.requests.isEmpty)
        #expect(String(bytes: try #require(store.rawValue(account: account)), encoding: .utf8)
            == "{\"refresh_token\":\"r-new\",\"scopes\":[\"openid\"],\"version\":1}")
    }
}
