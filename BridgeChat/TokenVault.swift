import Foundation
import Security

enum TokenVault {
    private static let service = "app.bridgechat.ios.session"
    static func save(_ token: String, server: String) throws {
        clear()
        let data = try JSONSerialization.data(withJSONObject: ["token": token, "server": server])
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: "device",
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: data]
        guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else {
            throw APIError(status: 0, message: "无法安全保存登录令牌，请重新登录。")
        }
    }
    static func load() -> (token: String, server: String)? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let object = try? JSONSerialization.jsonObject(with: data),
              let value = object as? [String: String],
              let token = value["token"], let server = value["server"] else { return nil }
        return (token, server)
    }
    static func clear() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: service] as CFDictionary)
    }
}
