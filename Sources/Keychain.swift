import Foundation
import Security

/// token 存 Keychain，不再明文放 UserDefaults
enum Keychain {
    private static let service = "com.wcard.arcfox"

    static func set(_ value: String, for key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        if value.isEmpty { return }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func clearAll() {
        for k in ["mainToken", "tspToken", "refreshToken"] { set("", for: k) }
    }
}

/// 非敏感信息（VIN、车型、手机号、deviceId）放 UserDefaults
enum Prefs {
    private static let d = UserDefaults.standard
    static var deviceId: String {
        if let s = d.string(forKey: "deviceId"), !s.isEmpty { return s }
        let u = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        d.set(u, forKey: "deviceId")
        return u
    }
    static var phone: String {
        get { d.string(forKey: "phone") ?? "" }
        set { d.set(newValue, forKey: "phone") }
    }
    static var vin: String {
        get { d.string(forKey: "vin") ?? "" }
        set { d.set(newValue, forKey: "vin") }
    }
    static var modelName: String {
        get { d.string(forKey: "modelName") ?? "" }
        set { d.set(newValue, forKey: "modelName") }
    }
    static var plate: String {
        get { d.string(forKey: "plate") ?? "" }
        set { d.set(newValue, forKey: "plate") }
    }
    static var userId: String {
        get { d.string(forKey: "userId") ?? "" }
        set { d.set(newValue, forKey: "userId") }
    }
    static var acTemp: Int {
        get { let v = d.integer(forKey: "acTemp"); return v == 0 ? 24 : v }
        set { d.set(newValue, forKey: "acTemp") }
    }
    static var seq: Int {
        get { d.integer(forKey: "seq") }
        set { d.set(newValue, forKey: "seq") }
    }
    static func clearVehicle() {
        for k in ["vin", "modelName", "plate", "userId"] { d.removeObject(forKey: k) }
    }
}
