import Foundation
import Security

/// Generic-password storage for the lab's BYOK OpenRouter key (0039/0040), the
/// first credential in the repo. Deliberately this-device-only: no iCloud
/// sync, not restored to other devices, because a pasted API key should never
/// ride a backup somewhere its owner didn't put it. Not in UserDefaults, ever.
enum KeychainItem {
    private static let service = "com.attentionmirror.review"

    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }

    static func set(_ value: String, for key: String) {
        let data = Data(value.utf8)
        var add = query(key)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecDuplicateItem {
            SecItemUpdate(query(key) as CFDictionary,
                          [kSecValueData as String: data] as CFDictionary)
        }
    }

    static func get(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        SecItemDelete(query(key) as CFDictionary)
    }
}
