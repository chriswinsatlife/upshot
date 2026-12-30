import Foundation
import Security

nonisolated enum KeychainPasswordStore {
    private static let service = "co.chrisyork.upshot"

    static func password(for account: String) -> String? {
        guard !UpshotStorage.isRenderingStates else { return nil }
        var query = itemQuery(account: account)
        query[kSecReturnData as String] = true
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func setPassword(_ password: String, for account: String) {
        guard !UpshotStorage.isRenderingStates else { return }
        removePassword(for: account)
        guard !password.isEmpty else { return }
        var item = itemQuery(account: account)
        item[kSecValueData as String] = Data(password.utf8)
        SecItemAdd(item as CFDictionary, nil)
    }

    static func removePassword(for account: String) {
        guard !UpshotStorage.isRenderingStates else { return }
        SecItemDelete(itemQuery(account: account) as CFDictionary)
    }

    private static func itemQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecAttrService as String: service,
        ]
    }
}
