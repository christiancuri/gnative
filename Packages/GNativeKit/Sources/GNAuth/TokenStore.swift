import Foundation
import Security
import Synchronization

/// The Keychain service shared by all accounts (contract: do not change).
public let keychainService = "dev.christiancuri.gnative"

/// Account key: the e-mail without surrounding spaces, in lower case.
public func normalizedAccountKey(_ email: String) -> String {
    email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}

/// What is persisted per account: the refresh token and granted scopes, as `{version:1, refresh_token, scopes}`.
public struct StoredCredential: Sendable, Equatable, CustomDebugStringConvertible {
    public static let formatVersion = 1
    public var refreshToken: String
    public var scopes: [String]

    public init(refreshToken: String, scopes: [String]) {
        self.refreshToken = refreshToken
        self.scopes = scopes
    }

    public var debugDescription: String { "StoredCredential(refreshToken: <redacted>, scopes: \(scopes))" }

    private struct Wire: Codable {
        var version: Int
        var refresh_token: String
        var scopes: [String]?
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Wire(version: Self.formatVersion, refresh_token: refreshToken, scopes: scopes))
    }

    public init(decoding data: Data) throws {
        guard let wire = try? JSONDecoder().decode(Wire.self, from: data),
              wire.version == Self.formatVersion, !wire.refresh_token.isEmpty else {
            throw StoreError.corrupt
        }
        self.init(refreshToken: wire.refresh_token, scopes: wire.scopes ?? [])
    }
}

/// Where the credential of each account is kept. Calls are synchronous and may block (the Keychain can prompt).
public protocol TokenStore: Sendable {
    func save(account: String, credential: StoredCredential) throws
    func load(account: String) throws -> StoredCredential?
    /// Does not fail when the account has no entry.
    func delete(account: String) throws
}

/// The user's login keychain, generic-password items: service `dev.christiancuri.gnative`, account = normalized e-mail.
public struct KeychainTokenStore: TokenStore {
    public let service: String

    public init(service: String = keychainService) {
        self.service = service
    }

    private func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: normalizedAccountKey(account),
        ]
    }

    public func save(account: String, credential: StoredCredential) throws {
        let data = try credential.encoded()
        let update = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        switch update {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var item = query(account)
            item[kSecValueData as String] = data
            let status = SecItemAdd(item as CFDictionary, nil)
            guard status == errSecSuccess else { throw StoreError.keychain(status) }
        default:
            throw StoreError.keychain(update)
        }
    }

    public func load(account: String) throws -> StoredCredential? {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw StoreError.keychain(status) }
        return try StoredCredential(decoding: data)
    }

    public func delete(account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw StoreError.keychain(status) }
    }
}

/// Keeps everything in memory (tests and previews). Stores the encoded JSON, so the wire format is exercised too.
public final class InMemoryTokenStore: TokenStore {
    private let items = Mutex<[String: Data]>([:])

    public init() {}

    public func save(account: String, credential: StoredCredential) throws {
        let data = try credential.encoded()
        items.withLock { $0[normalizedAccountKey(account)] = data }
    }

    public func load(account: String) throws -> StoredCredential? {
        guard let data = items.withLock({ $0[normalizedAccountKey(account)] }) else { return nil }
        return try StoredCredential(decoding: data)
    }

    public func delete(account: String) throws {
        items.withLock { _ = $0.removeValue(forKey: normalizedAccountKey(account)) }
    }

    /// The raw JSON held for an account (tests check the format).
    public func rawValue(account: String) -> Data? {
        items.withLock { $0[normalizedAccountKey(account)] }
    }
}
