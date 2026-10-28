import Foundation
import Security

protocol TokenStore {
    func load(for server: String) throws -> AuthTokens?
    func save(_ tokens: AuthTokens, for server: String) throws
    func remove(for server: String) throws
}

/// Credentials are isolated by server and stored with device-only Keychain accessibility.
struct KeychainTokenStore: TokenStore {
    private let service = "kr.ac.konkuk.finders.ios.authentication"
    private func query(_ server: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: server]
    }
    func load(for server: String) throws -> AuthTokens? {
        var query = query(server)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return try JSONDecoder().decode(AuthTokens.self, from: data)
    }
    func save(_ tokens: AuthTokens, for server: String) throws {
        let data = try JSONEncoder().encode(tokens)
        let fields: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(query(server) as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            var insertion = query(server)
            fields.forEach { insertion[$0.key] = $0.value }
            let addStatus = SecItemAdd(insertion as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        } else if status != errSecSuccess { throw KeychainError(status: status) }
    }
    func remove(for server: String) throws {
        let status = SecItemDelete(query(server) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

private struct KeychainError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? { "오류가 발생했습니다." }
}
