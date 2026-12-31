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

    @discardableResult
    static func setPassword(_ password: String, for account: String) -> Bool {
        guard !UpshotStorage.isRenderingStates else { return true }
        guard !password.isEmpty else {
            return removePassword(for: account)
        }
        let encoded = Data(password.utf8)
        let query = itemQuery(account: account)
        let attributes: [String: Any] = [kSecValueData as String: encoded]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        if updateStatus == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = encoded
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            if addStatus == errSecSuccess {
                return true
            }
            AppLog.event("security", "keychain_add_failed", fields: ["account": account, "status": String(addStatus)])
            return false
        }
        AppLog.event("security", "keychain_update_failed", fields: ["account": account, "status": String(updateStatus)])
        return false
    }

    @discardableResult
    static func removePassword(for account: String) -> Bool {
        guard !UpshotStorage.isRenderingStates else { return true }
        let status = SecItemDelete(itemQuery(account: account) as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound {
            return true
        }
        AppLog.event("security", "keychain_delete_failed", fields: ["account": account, "status": String(status)])
        return false
    }

    private static func itemQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecAttrService as String: service,
        ]
    }
}
