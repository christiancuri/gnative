import Foundation

/// Claims of a Google ID token. The signature is not checked: the token came straight from Google's token endpoint over TLS,
/// and the push relay verifies it again.
public struct IDTokenClaims: Sendable, Equatable {
    public var email: String?
    public var emailVerified: Bool?
    public var subject: String?
    public var audience: String?
    public var expiresAt: Date?

    public init(parsing token: String) throws {
        struct Payload: Decodable {
            var email: String?
            var email_verified: Bool?
            var sub: String?
            var aud: String?
            var exp: Double?
        }
        let pieces = token.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 3, let data = Data(base64URLEncoded: String(pieces[1])),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            throw AuthError.idToken("malformed")
        }
        email = payload.email
        emailVerified = payload.email_verified
        subject = payload.sub
        audience = payload.aud
        expiresAt = payload.exp.map { Date(timeIntervalSince1970: $0) }
    }
}
