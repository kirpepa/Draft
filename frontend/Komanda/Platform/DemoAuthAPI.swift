#if DEBUG
import Foundation
import CommonCrypto

/// A device-local fixture for the shared Demo scheme. Its accounts and sessions survive relaunch.
actor DemoAuthAPI: AuthAPI {
    let vault: KeychainVault

    init(vault: KeychainVault) { self.vault = vault }

    func checkContact(firstName: String, lastName: String, contact: Contact) async throws {
        try await Task.sleep(for: .milliseconds(260))
        if try vault.read("account/" + contact.value) != nil { throw APIError.contactTaken }
    }

    func register(firstName: String, lastName: String, credentials: Credentials) async throws -> String {
        try await Task.sleep(for: .milliseconds(260))
        let account = "account/" + credentials.contact.value
        guard try vault.read(account) == nil else { throw APIError.contactTaken }
        let salt = withUnsafeBytes(of: UUID().uuid) { Data($0) }
        let hash = try verifier(credentials.password, salt: salt)
        try vault.write(salt + hash, for: account)
        return try issueSession()
    }

    func login(_ credentials: Credentials) async throws -> String {
        try await Task.sleep(for: .milliseconds(260))
        guard let record = try vault.read("account/" + credentials.contact.value), record.count == 48,
              try verifier(credentials.password, salt: record.prefix(16)) == record.suffix(32) else {
            throw APIError.unauthorized
        }
        return try issueSession()
    }

    func checkSession(token: String) async throws {
        guard try vault.read("activeSession") == Data(token.utf8) else { throw APIError.unauthorized }
    }

    func logout(token: String) async throws {
        try await checkSession(token: token)
        try vault.remove("activeSession")
    }

    private func issueSession() throws -> String {
        let token = UUID().uuidString
        try vault.write(Data(token.utf8), for: "activeSession")
        return token
    }

    private func verifier(_ password: String, salt: Data) throws -> Data {
        let bytes = Data(password.utf8)
        var hash = [UInt8](repeating: 0, count: 32)
        let status = bytes.withUnsafeBytes { passwordBuffer in
            salt.withUnsafeBytes { saltBuffer in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBuffer.bindMemory(to: Int8.self).baseAddress, bytes.count,
                    saltBuffer.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 210_000, &hash, 32)
            }
        }
        guard status == kCCSuccess else { throw APIError.unavailable }
        return Data(hash)
    }
}
#endif
