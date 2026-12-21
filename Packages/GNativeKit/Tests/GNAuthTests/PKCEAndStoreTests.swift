import Foundation
@testable import GNAuth
import Testing

@Suite("PKCE")
struct PKCETests {
    @Test func matchesTheRFC7636Vector() {
        let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        #expect(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func generatesUniqueUnpaddedVerifiers() {
        let first = PKCE.generate()
        let second = PKCE.generate()
        #expect(first.verifier != second.verifier)
        #expect(first.verifier.count == 43)
        #expect(!first.verifier.contains("="))
        #expect(PKCE.challenge(for: first.verifier) == first.challenge)
        #expect(PKCE.randomToken(bytes: 24).count == 32)
    }
}

@Suite("Token store")
struct TokenStoreTests {
    @Test func credentialJSONHasTheContractFormat() throws {
        let credential = StoredCredential(refreshToken: "r-1", scopes: ["openid", "email"])
        let json = String(bytes: try credential.encoded(), encoding: .utf8) ?? ""
        #expect(json == "{\"refresh_token\":\"r-1\",\"scopes\":[\"openid\",\"email\"],\"version\":1}")
        #expect(try StoredCredential(decoding: Data(json.utf8)) == credential)
    }

    @Test func rejectsCorruptOrForeignVersions() throws {
        for text in ["nope", "{\"version\":2,\"refresh_token\":\"x\"}", "{\"version\":1,\"refresh_token\":\"\"}", "{\"version\":1}"] {
            #expect(throws: StoreError.corrupt) { try StoredCredential(decoding: Data(text.utf8)) }
        }
        #expect(try StoredCredential(decoding: Data("{\"version\":1,\"refresh_token\":\"x\"}".utf8)).scopes.isEmpty)
    }

    @Test func inMemoryStoreNormalizesAccountsAndDeletes() throws {
        let store = InMemoryTokenStore()
        try store.save(account: "  Ana@Example.TEST ", credential: StoredCredential(refreshToken: "r", scopes: []))
        #expect(try store.load(account: "ana@example.test")?.refreshToken == "r")
        #expect(store.rawValue(account: "ANA@example.test") != nil)
        try store.delete(account: "ana@example.test")
        #expect(try store.load(account: "ana@example.test") == nil)
        try store.delete(account: "ana@example.test")
    }

    @Test func debugDescriptionHidesTheToken() {
        let text = String(reflecting: StoredCredential(refreshToken: "super-secret", scopes: []))
        #expect(!text.contains("super-secret"))
    }

    @Test func accountKeyIsTrimmedAndLowercased() {
        #expect(normalizedAccountKey("  Ana@X.Test\n") == "ana@x.test")
        #expect(keychainService == "dev.christiancuri.gnative")
    }
}

@Suite("OAuth client")
struct OAuthClientTests {
    private let desktop = """
    {"installed":{"client_id":"id.example.test","client_secret":"sec","auth_uri":"https://accounts.google.com/o/oauth2/auth",
     "token_uri":"https://oauth2.googleapis.com/token","redirect_uris":["http://localhost"]}}
    """

    @Test func parsesTheDesktopClientFile() throws {
        let client = try OAuthClient.parse(Data(desktop.utf8))
        #expect(client.clientID == "id.example.test")
        #expect(client.clientSecret == "sec")
        #expect(client.revokeURL.absoluteString == "https://oauth2.googleapis.com/revoke")
        #expect(!String(reflecting: client).contains("sec\""))
        #expect(String(reflecting: client).contains("<redacted>"))
    }

    @Test func rejectsWebClientsAndInsecureEndpoints() {
        #expect(throws: AuthError.self) { try OAuthClient.parse(Data("{\"web\":{\"client_id\":\"x\"}}".utf8)) }
        #expect(throws: AuthError.self) { try OAuthClient.parse(Data("{}".utf8)) }
        #expect(throws: AuthError.self) { try OAuthClient.parse(Data("not json".utf8)) }
        let insecure = "{\"installed\":{\"client_id\":\"x\",\"token_uri\":\"http://evil.example.test/token\"}}"
        #expect(throws: AuthError.insecureURL("token_uri")) { try OAuthClient.parse(Data(insecure.utf8)) }
        let loopback = "{\"installed\":{\"client_id\":\"x\",\"token_uri\":\"http://127.0.0.1:9/token\"}}"
        #expect(throws: Never.self) { try OAuthClient.parse(Data(loopback.utf8)) }
    }

    @Test func environmentWinsOverFileAndEmbeddedIsLast() throws {
        let missing = URL(fileURLWithPath: "/nonexistent/gnative/oauth-client.json")
        let fromEnvironment = try OAuthClient.load(
            environment: [OAuthClient.idVariable: "env-id", OAuthClient.secretVariable: "env-secret"], fileURL: missing
        )
        #expect(fromEnvironment.clientID == "env-id")
        #expect(fromEnvironment.clientSecret == "env-secret")

        let embedded = OAuthClient(clientID: "embedded-id")
        #expect(try OAuthClient.load(environment: [:], fileURL: missing, embedded: embedded).clientID == "embedded-id")
        #expect(throws: AuthError.self) { try OAuthClient.load(environment: [:], fileURL: missing) }
    }

    @Test func readsTheFileAndChecksPermissions() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "gn-auth-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "oauth-client.json")
        try Data(desktop.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        #expect(OAuthClient.hasStrictPermissions(file))
        #expect(try OAuthClient.load(environment: [:], fileURL: file).clientID == "id.example.test")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        #expect(!OAuthClient.hasStrictPermissions(file))
    }

    @Test func idTokenClaims() throws {
        let expiry = Date(timeIntervalSince1970: 1_900_000_000)
        let claims = try IDTokenClaims(parsing: makeIDToken(email: "a@example.test", expiresAt: expiry))
        #expect(claims.email == "a@example.test")
        #expect(claims.expiresAt == expiry)
        #expect(throws: AuthError.self) { try IDTokenClaims(parsing: "not-a-jwt") }
    }
}
