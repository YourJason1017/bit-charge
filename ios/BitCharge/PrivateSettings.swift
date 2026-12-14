import Foundation
import Security

struct Robot: Codable, Equatable {
    let hook: String
    let secret: String

    static func accepts(_ hook: String) -> Bool {
        hook.range(of: #"^https://open\.feishu\.cn/open-apis/bot/v2/hook/[A-Za-z0-9_-]{16,120}\z"#, options: .regularExpression) != nil
    }
}

enum Vault {
    enum Slot: String { case robot, wechat }
    static func query(_ key: Slot) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "cn.campus.bitpower") + ".preferences",
         kSecAttrAccount as String: key.rawValue]
    }
    static func load<T: Decodable>(_ key: Slot, as type: T.Type) -> T? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var obj: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &obj) == errSecSuccess,
              let data = obj as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    static func save<T: Encodable>(_ value: T, for key: Slot) throws {
        var q = query(key)
        let data = try JSONEncoder().encode(value)
        let change = [kSecValueData as String: data] as [String: Any]
        let code = SecItemUpdate(q as CFDictionary, change as CFDictionary)
        if code == errSecSuccess { return }
        guard code == errSecItemNotFound else { throw ChargeError.keychain }
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw ChargeError.keychain }
    }
    static func remove(_ key: Slot) throws {
        let code = SecItemDelete(query(key) as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else { throw ChargeError.keychain }
    }
}
