import Foundation
import Security

/// The one secret the app holds: the Claude API key for calorie estimates.
/// It lives in the Keychain so it stays out of the database, the backups made
/// from it, and anything copied off the phone.
enum KeychainStore {
    private static let service = "dev.carlo.Fittr"
    private static let claudeAccount = "claude-api-key"

    static var claudeAPIKey: String? {
        get { read(claudeAccount) }
        set {
            let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty { delete(claudeAccount) } else { write(trimmed, account: claudeAccount) }
        }
    }

    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    private static func read(_ account: String) -> String? {
        var query = query(account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func write(_ value: String, account: String) {
        delete(account)
        var attributes = query(account)
        attributes[kSecValueData] = Data(value.utf8)
        attributes[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attributes as CFDictionary, nil)
    }

    private static func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
