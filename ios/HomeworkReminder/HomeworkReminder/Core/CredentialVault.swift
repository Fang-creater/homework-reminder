import Foundation
import Security

/// 保存「课程平台 / 统一身份认证」的账号密码，只放在本机 Keychain，用来在登录页自动填写。
///
/// 注意：密码不会被上传、不会写日志；用户可在数据源页随时清空。
final class CredentialVault {
    static let shared = CredentialVault()

    struct Credential: Codable {
        var username: String
        var password: String
    }

    private let service = "com.example.HomeworkReminder.login"

    func save(_ credential: Credential, for sourceID: UUID) {
        guard let data = try? JSONEncoder().encode(credential) else { return }
        let account = sourceID.uuidString
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    func credential(for sourceID: UUID) -> Credential? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sourceID.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Credential.self, from: data)
    }

    func delete(for sourceID: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sourceID.uuidString
        ]
        SecItemDelete(query as CFDictionary)
    }
}
