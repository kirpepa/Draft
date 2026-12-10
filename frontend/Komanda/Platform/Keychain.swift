import Foundation
import Security

struct KeychainVault: Sendable {
    let service: String

    struct Failure: Error { let status: OSStatus }

    private func item(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func read(_ account: String) throws -> Data? {
        var query = item(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure(status: status) }
        guard let data = result as? Data else { throw Failure(status: errSecDecode) }
        return data
    }

    func write(_ data: Data, for account: String) throws {
        let query = item(account)
        let values = [kSecValueData as String: data,
                      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [String: Any]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            let newItem = query.merging(values) { _, value in value }
            status = SecItemAdd(newItem as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func remove(_ account: String) throws {
        let status = SecItemDelete(item(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}

struct KeychainTokenStore: TokenStore {
    let vault: KeychainVault

    func read() throws -> String? {
        guard let data = try vault.read("session") else { return nil }
        guard let token = String(data: data, encoding: .utf8), !token.isEmpty else {
            throw KeychainVault.Failure(status: errSecDecode)
        }
        return token
    }

    func save(_ token: String) throws { try vault.write(Data(token.utf8), for: "session") }
    func clear() throws { try vault.remove("session") }
}
