import Foundation
import os
import Security

/// Where API keys live. The real one is the Keychain; tests and previews inject `InMemoryAPIKeyStore`.
public protocol APIKeyStore: Sendable {
    /// The key of the provider (`anthropic`, `openai`, `openai-compatible`); nil if none is stored.
    func load(_ providerID: String) throws(AIError) -> APIKey?
    /// Stores (or replaces) the key.
    func save(_ key: APIKey, for providerID: String) throws(AIError)
    /// Deletes the key; no error if it did not exist.
    func delete(_ providerID: String) throws(AIError)
}

/// The macOS Keychain: service `dev.christiancuri.gnative.ai`, one generic password item per provider (account = provider id).
public struct KeychainAPIKeyStore: APIKeyStore {
    /// The Keychain service: one item per provider.
    public static let service = "dev.christiancuri.gnative.ai"

    private let service: String

    public init(service: String = KeychainAPIKeyStore.service) { self.service = service }

    private func query(_ providerID: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: providerID]
    }

    public func load(_ providerID: String) throws(AIError) -> APIKey? {
        var request = query(providerID)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw .keychain(status) }
        guard let data = result as? Data, let text = String(bytes: data, encoding: .utf8) else { throw .badOutput }
        return APIKey(text)
    }

    public func save(_ key: APIKey, for providerID: String) throws(AIError) {
        let data = Data(key.expose().utf8)
        let update = SecItemUpdate(query(providerID) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw .keychain(update) }
        var item = query(providerID)
        item[kSecValueData as String] = data
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw .keychain(status) }
    }

    public func delete(_ providerID: String) throws(AIError) {
        let status = SecItemDelete(query(providerID) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .keychain(status) }
    }
}

/// A store in memory, for tests and previews.
public final class InMemoryAPIKeyStore: APIKeyStore {
    private let keys = OSAllocatedUnfairLock<[String: APIKey]>(initialState: [:])

    public init() {}

    public func load(_ providerID: String) throws(AIError) -> APIKey? { keys.withLock { $0[providerID] } }
    public func save(_ key: APIKey, for providerID: String) throws(AIError) { keys.withLock { $0[providerID] = key } }
    public func delete(_ providerID: String) throws(AIError) { keys.withLock { $0[providerID] = nil } }
}
