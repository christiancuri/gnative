import Foundation
@testable import GNAuth
import Synchronization

/// A JWT with an unsigned payload, enough for `IDTokenClaims`.
func makeIDToken(email: String, expiresAt: Date) -> String {
    let header = Data("{\"alg\":\"none\"}".utf8).base64URLEncoded
    let payload = "{\"email\":\"\(email)\",\"sub\":\"s1\",\"aud\":\"client\",\"email_verified\":true,\"exp\":\(Int(expiresAt.timeIntervalSince1970))}"
    return header + "." + Data(payload.utf8).base64URLEncoded + ".sig"
}

func tokenJSON(
    access: String = "access-1",
    refresh: String? = nil,
    idToken: String? = nil,
    scope: String? = nil,
    expiresIn: Int = 3_600
) -> String {
    var fields = ["\"access_token\":\"\(access)\"", "\"expires_in\":\(expiresIn)", "\"token_type\":\"Bearer\""]
    if let refresh { fields.append("\"refresh_token\":\"\(refresh)\"") }
    if let idToken { fields.append("\"id_token\":\"\(idToken)\"") }
    if let scope { fields.append("\"scope\":\"\(scope)\"") }
    return "{" + fields.joined(separator: ",") + "}"
}

func formFields(_ request: RecordedRequest) -> [String: String] {
    var result: [String: String] = [:]
    for pair in request.bodyText.split(separator: "&") {
        let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { continue }
        result[parts[0]] = parts[1].removingPercentEncoding
    }
    return result
}

/// A manually advanced wall clock.
final class FakeNow: Sendable {
    private let value = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
    var date: Date { value.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { value.withLock { $0 = $0.addingTimeInterval(seconds) } }
}

let testClient = OAuthClient(
    clientID: "client-id.example.test",
    clientSecret: "client-secret-value",
    authURL: URL(string: "http://127.0.0.1:1/auth")!, // swiftlint:disable:this force_unwrapping
    tokenURL: URL(string: "https://oauth.example.test/token")!, // swiftlint:disable:this force_unwrapping
    revokeURL: URL(string: "https://oauth.example.test/revoke")! // swiftlint:disable:this force_unwrapping
)
