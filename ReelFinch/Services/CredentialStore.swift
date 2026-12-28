import Foundation
import Security
import ReelFinchProviders

enum CredentialError: LocalizedError {
    case keychain(OSStatus), empty
    var errorDescription: String? {
        switch self {
        case .keychain(let status): "Keychain could not complete this request (\(status)). Unlock your login keychain and try again."
        case .empty: "Enter a credential before saving."
        }
    }
}

enum CredentialPresence: Sendable {
    case pending, missing, saved, unavailable

    var allowsSaving: Bool { self == .missing || self == .saved }
}

/// Credential values are never persisted in app preferences or returned to presentation state.
actor CredentialStore {
    private let service: String
    private let worker = AppStorageWorker()

    init(service: String = "app.reelfinch.catalogs") { self.service = service }

    func presence(of account: String) async -> CredentialPresence {
        do {
            guard let value = try await read(account), !value.isEmpty else { return .missing }
            return .saved
        } catch {
            return .unavailable
        }
    }

    func read(_ account: String) async throws -> String? {
        let service = service
        return try await worker.run {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service, kSecAttrAccount as String: account,
                                        kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
            var value: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &value)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess else { throw CredentialError.keychain(status) }
            guard let data = value as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
    }

    func write(_ value: String, account: String) async throws {
        guard !value.isEmpty else { throw CredentialError.empty }
        let service = service
        try await worker.run {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service, kSecAttrAccount as String: account]
            let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8)]
            let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if status == errSecItemNotFound {
                var insert = query
                insert.merge(attributes) { _, new in new }
                insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                let insertStatus = SecItemAdd(insert as CFDictionary, nil)
                guard insertStatus == errSecSuccess else { throw CredentialError.keychain(insertStatus) }
            } else if status != errSecSuccess { throw CredentialError.keychain(status) }
        }
    }

    func remove(_ account: String) async throws {
        let service = service
        try await worker.run {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service, kSecAttrAccount as String: account]
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw CredentialError.keychain(status) }
        }
    }
}

actor KeychainProviderTokenStore: ProviderTokenStore {
    private let store: CredentialStore
    init(store: CredentialStore) { self.store = store }
    func loadToken() async throws -> String? { try await store.read("tvdb.session") }
    func saveToken(_ token: String) async throws { try await store.write(token, account: "tvdb.session") }
    func removeToken() async throws { try await store.remove("tvdb.session") }
}
