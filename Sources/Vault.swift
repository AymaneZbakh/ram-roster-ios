import Foundation
import Security

/// The RAM login, in the iPhone's Keychain: on this device only, never in a backup, readable for checks in the background.
enum Vault {
    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "RAM login", kSecAttrAccount: "roster"]

    static func read() -> Login? {
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(Login.self, from: data)
    }

    @discardableResult static func save(_ login: Login) -> Bool {
        guard let data = try? JSONEncoder().encode(login) else { return false }
        SecItemDelete(item as CFDictionary)
        let new = item.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }

    static func clear() { SecItemDelete(item as CFDictionary) }
}
