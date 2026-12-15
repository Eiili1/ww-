import Foundation
import Security

/// App 与小组件共享区（App Group）。免费侧载重签可能剥离 App Group，
/// suite 为 nil 时自动降级为各自的 standard defaults：
/// App 本体照常工作，小组件读不到数据会提示打开 App。
enum SharedStore {
    static let suiteName = "group.com.wcard.arcfox"
    static var suite: UserDefaults? { UserDefaults(suiteName: suiteName) }

    static func string(_ key: String) -> String {
        if let s = suite?.string(forKey: key), !s.isEmpty { return s }
        let local = UserDefaults.standard.string(forKey: key) ?? ""
        if !local.isEmpty { suite?.set(local, forKey: key) }  // 旧数据迁移进共享区
        return local
    }

    static func setString(_ value: String, for key: String) {
        if value.isEmpty {
            suite?.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            suite?.set(value, forKey: key)
            UserDefaults.standard.set(value, forKey: key)
        }
    }

    static func int(_ key: String) -> Int {
        let v = suite?.integer(forKey: key) ?? 0
        return v != 0 ? v : UserDefaults.standard.integer(forKey: key)
    }

    static func setInt(_ value: Int, for key: String) {
        suite?.set(value, forKey: key)
        UserDefaults.standard.set(value, forKey: key)
    }
}

/// token 存 Keychain，并镜像一份到 App Group 共享区供小组件控车读取
/// （小组件扩展读不到 App 的 Keychain；共享区在 App 沙盒内，
///  免费签名剥离 App Group 时镜像失效，小组件降级提示打开 App）
enum Keychain {
    private static let service = "com.wcard.arcfox"

    static func set(_ value: String, for key: String) {
        SharedStore.setString(value, for: "token." + key)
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
        if SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
           let data = out as? Data,
           let s = String(data: data, encoding: .utf8), !s.isEmpty {
            // 旧版本只存了 Keychain：顺手镜像进共享区，小组件才能用
            if SharedStore.string("token." + key) != s {
                SharedStore.setString(s, for: "token." + key)
            }
            return s
        }
        return SharedStore.string("token." + key)
    }

    static func clearAll() {
        for k in ["mainToken", "tspToken", "refreshToken"] { set("", for: k) }
    }
}

/// 非敏感信息（VIN、车型、手机号、deviceId、seq、空调温度）
/// 放 App Group 共享区，App 与小组件共用同一份（seq 不共用会撞 CR=257）
enum Prefs {
    static var deviceId: String {
        let s = SharedStore.string("deviceId")
        if !s.isEmpty { return s }
        let u = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        SharedStore.setString(u, for: "deviceId")
        return u
    }
    static var phone: String {
        get { SharedStore.string("phone") }
        set { SharedStore.setString(newValue, for: "phone") }
    }
    static var vin: String {
        get { SharedStore.string("vin") }
        set { SharedStore.setString(newValue, for: "vin") }
    }
    static var modelName: String {
        get { SharedStore.string("modelName") }
        set { SharedStore.setString(newValue, for: "modelName") }
    }
    static var plate: String {
        get { SharedStore.string("plate") }
        set { SharedStore.setString(newValue, for: "plate") }
    }
    static var userId: String {
        get { SharedStore.string("userId") }
        set { SharedStore.setString(newValue, for: "userId") }
    }
    static var acTemp: Int {
        get { let v = SharedStore.int("acTemp"); return v == 0 ? 24 : v }
        set { SharedStore.setInt(newValue, for: "acTemp") }
    }
    static var seq: Int {
        get { SharedStore.int("seq") }
        set { SharedStore.setInt(newValue, for: "seq") }
    }
    static func clearVehicle() {
        for k in ["vin", "modelName", "plate", "userId"] { SharedStore.setString("", for: k) }
    }
}
