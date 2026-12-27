import Foundation
import Security

/// Account names used by the shared Keychain service. The Settings screen and
/// the voice pipeline both go through these constants so they always read the
/// exact same item.
enum KeychainAccount {
    static let groq = SettingsKeys.groqKeychainAccount
    static let deepSeek = SettingsKeys.deepSeekKeychainAccount
}

/// Errors surfaced by `KeychainStore`. Every case has a user-readable Chinese
/// description because the Settings screen shows `localizedDescription`
/// directly in its feedback label.
enum KeychainError: LocalizedError, Equatable, Sendable {
    case unexpectedData
    case unhandledStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unexpectedData:
            return "API Key 数据格式异常，请重新保存。"
        case .unhandledStatus(let status):
            return "钥匙串操作失败（错误码 \(status)）：\(Self.explanation(for: status))"
        }
    }

    private static func explanation(for status: OSStatus) -> String {
        switch status {
        case errSecAuthFailed:
            return "系统钥匙串拒绝访问。"
        case errSecInteractionNotAllowed:
            return "设备已锁定，暂时无法访问钥匙串，请解锁后重试。"
        case errSecMissingEntitlement:
            return "应用缺少钥匙串访问权限。"
        case errSecDuplicateItem:
            return "该 API Key 已经存在。"
        case errSecItemNotFound:
            return "尚未保存该 API Key。"
        case errSecParam:
            return "参数无效。"
        case errSecNotAvailable:
            return "系统钥匙串暂不可用。"
        default:
            return "未知错误，请稍后重试。"
        }
    }
}

/// Thin wrapper around the data-protection Keychain for the two AI API keys.
///
/// Security notes:
/// - Values only ever live in `kSecClassGenericPassword` items; nothing is
///   written to `UserDefaults`, files, or logs.
/// - Items use `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, so they are
///   unavailable while the device is locked before first unlock and never
///   migrate to another device through backups.
/// - Empty / whitespace-only values are treated as "delete the saved key".
struct KeychainStore: Sendable {
    static let shared = KeychainStore()

    private let service: String

    init(service: String = SettingsKeys.keychainService) {
        self.service = service
    }

    /// Reads the stored API key, or `nil` when it is missing or cannot be read.
    func read(account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves (adding or updating) an API key. Empty or whitespace-only values
    /// remove the existing item instead of storing a blank secret.
    func save(_ value: String, account: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            try delete(account: account)
            return
        }
        guard let data = trimmed.data(using: .utf8) else {
            throw KeychainError.unexpectedData
        }

        let query = baseQuery(account: account)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        switch updateStatus {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            if addStatus == errSecSuccess { return }
            // A concurrent save may have inserted the item between update and
            // add; retry the update once so "save" stays idempotent.
            if addStatus == errSecDuplicateItem {
                let retryStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
                guard retryStatus == errSecSuccess else {
                    throw KeychainError.unhandledStatus(retryStatus)
                }
            } else {
                throw KeychainError.unhandledStatus(addStatus)
            }
        default:
            throw KeychainError.unhandledStatus(updateStatus)
        }
    }

    /// Deletes the stored API key. Deleting a key that does not exist succeeds.
    func delete(account: String) throws {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unhandledStatus(status)
        }
    }

    // MARK: - Private

    private func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true
        ]
    }
}
