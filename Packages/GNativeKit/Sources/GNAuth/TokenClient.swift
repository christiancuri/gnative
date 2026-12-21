import Foundation

struct TokenResponse: Sendable {
    var accessToken: String
    var expiresIn: TimeInterval
    var refreshToken: String?
    var scopes: [String]?
    var idToken: String?
}

/// Calls Google's token endpoint (authorization-code exchange, refresh, revoke).
struct TokenClient: Sendable {
    var client: OAuthClient
    var session: URLSession

    private struct Wire: Decodable {
        var access_token: String?
        var expires_in: Double?
        var refresh_token: String?
        var scope: String?
        var id_token: String?
        var error: String?
        var error_description: String?
    }

    func exchange(code: String, verifier: String, redirectURI: String) async throws -> TokenResponse {
        try await post([
            "grant_type": "authorization_code", "code": code, "code_verifier": verifier, "redirect_uri": redirectURI,
        ])
    }

    func refresh(refreshToken: String) async throws -> TokenResponse {
        try await post(["grant_type": "refresh_token", "refresh_token": refreshToken])
    }

    /// Best effort: the credential is deleted locally either way.
    func revoke(token: String) async {
        var request = URLRequest(url: client.revokeURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(form(["token": token]).utf8)
        _ = try? await session.data(for: request)
    }

    private func form(_ fields: [String: String]) -> String {
        fields.sorted { $0.key < $1.key }.map { key, value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: Self.unreserved) ?? value)
        }.joined(separator: "&")
    }

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private func post(_ fields: [String: String]) async throws -> TokenResponse {
        var all = fields
        all["client_id"] = client.clientID
        if let secret = client.clientSecret { all["client_secret"] = secret }
        var request = URLRequest(url: client.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(form(all).utf8)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw AuthError.network((error as? URLError)?.localizedDescription ?? "network failure")
        }
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse("not HTTP") }
        guard let wire = try? JSONDecoder().decode(Wire.self, from: data) else {
            throw http.statusCode >= 500
                ? AuthError.tokenEndpoint(status: http.statusCode, code: nil, description: nil)
                : AuthError.invalidResponse("unreadable token response")
        }
        guard (200..<300).contains(http.statusCode) else {
            if wire.error == "invalid_grant" { throw AuthError.reauthRequired }
            throw AuthError.tokenEndpoint(status: http.statusCode, code: wire.error, description: wire.error_description)
        }
        guard let access = wire.access_token, !access.isEmpty else { throw AuthError.invalidResponse("no access_token") }
        return TokenResponse(
            accessToken: access,
            expiresIn: wire.expires_in ?? 3_600,
            refreshToken: wire.refresh_token.flatMap { $0.isEmpty ? nil : $0 },
            scopes: wire.scope?.split(separator: " ").map(String.init),
            idToken: wire.id_token
        )
    }
}
