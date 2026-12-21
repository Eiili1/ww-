import Foundation
import Security

/// App 与小组件共享区（App Group）。免费侧载重签可能剥离 App Group，
/// suite 为 nil 时自动降级为各自的 standard defaults：
/// App 本体照常工作，小组件读不到数据会提示打开 App。
enum SharedStore {
    /// 代码里声明的 App Group 原名（entitlements 里写的就是它）
    static let declaredGroup = "group.com.wcard.arcfox"

    /// 运行时真正被授权的 App Group 名。
    /// 根因（2026-12-15 实测小组件没数据）：AltStore/SideStore 用免费
    /// Apple ID 重签时，会把 App Group 改名成
    /// "group.com.wcard.arcfox.<TeamID>" 再向苹果申请，并把实际组名
    /// 写进主 App 和每个 appex 的 Info.plist 键 ALTAppGroups。
    /// 代码写死原名的话，UserDefaults(suiteName: 原名) 在两个进程里
    /// 各自落到自己沙盒的孤岛：写得进、读得回（探针误报"已同步"），
    /// 但对方永远读不到。所以必须运行时解析真实组名：
    /// 1) Info.plist 的 ALTAppGroups（AltStore/SideStore 写入，最可靠）
    /// 2) embedded.mobileprovision 里的 application-groups
    /// 3) 从被改写的 bundle id 后缀推 TeamID 拼组名
    /// 4) 原名（付费开发者签名/未改名时）
    /// 每个候选都用 containerURL 验证本进程确实有该组 entitlement。
    static let suiteName: String = resolveGroup()

    /// 全部候选组名（主 App 与小组件 appex 解析结果可能不同：
    /// 侧载工具改名规则不一，截图里组名是 group.<hash>.2 这种怪名）。
    /// 读写都遍历全部「确实有 entitlement」的候选，两边只要有一个
    /// 共同组就能通，不再赌两边解析出同一个名字。
    static let candidateGroups: [String] = allCandidates()
    static var entitledGroups: [String] {
        let filtered = candidateGroups.filter { entitled($0) }
        return filtered.isEmpty ? [suiteName] : filtered
    }
    static var allSuites: [UserDefaults] {
        entitledGroups.compactMap { UserDefaults(suiteName: $0) }
    }

    private static func entitled(_ group: String) -> Bool {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: group) != nil
    }

    private static func allCandidates() -> [String] {
        var candidates: [String] = []
        // 1) ALTAppGroups：可能是 [String] 或单个 String
        if let arr = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            candidates += arr
        } else if let one = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? String {
            candidates.append(one)
        }
        // 2) embedded.mobileprovision
        candidates += groupsFromProvisioningProfile()
        // 3) bundle id 后缀推 TeamID：主 App 是 com.wcard.arcfox.<TEAM>，
        //    小组件是 com.wcard.arcfox.widget.<TEAM>
        if let bid = Bundle.main.bundleIdentifier {
            let base = "com.wcard.arcfox"
            if bid.hasPrefix(base + ".") {
                let rest = bid.dropFirst(base.count + 1).split(separator: ".")
                if let team = rest.last, rest.count >= 1,
                   !(rest.count == 1 && team == "widget") {
                    candidates.append(declaredGroup + "." + team)
                }
            }
        }
        // 4) 原名兜底
        candidates.append(declaredGroup)
        // 去重保序
        var seen = Set<String>()
        return candidates.filter { seen.insert($0).inserted }
    }

    private static func resolveGroup() -> String {
        let candidates = allCandidates()
        // 优先选以原名为前缀且确实有 entitlement 的候选
        let ordered = candidates.filter { $0.hasPrefix(declaredGroup) }
            + candidates.filter { !$0.hasPrefix(declaredGroup) }
        for c in ordered where entitled(c) { return c }
        return candidates.first ?? declaredGroup
    }

    private static func groupsFromProvisioningProfile() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded",
                                        withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>") else { return [] }
        let xml = String(text[start.lowerBound..<end.upperBound])
        guard let plistData = xml.data(using: .utf8),
              let obj = try? PropertyListSerialization.propertyList(
                  from: plistData, format: nil),
              let dict = obj as? [String: Any],
              let ent = dict["Entitlements"] as? [String: Any],
              let groups = ent["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return groups
    }

    /// 本进程是否真的拿到 App Group entitlement（containerURL 为准，
    /// 不能只看 UserDefaults 写读探针——没 entitlement 也写得进孤岛）
    static var groupEntitled: Bool { entitled(suiteName) }

    static var suite: UserDefaults? { UserDefaults(suiteName: suiteName) }

    static func string(_ key: String) -> String {
        for suite in allSuites {
            if let s = suite.string(forKey: key), !s.isEmpty { return s }
        }
        let local = UserDefaults.standard.string(forKey: key) ?? ""
        if !local.isEmpty { allSuites.forEach { $0.set(local, forKey: key) } }
        return local
    }

    static func setString(_ value: String, for key: String) {
        if value.isEmpty {
            allSuites.forEach { $0.removeObject(forKey: key) }
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            allSuites.forEach { $0.set(value, forKey: key) }
            UserDefaults.standard.set(value, forKey: key)
        }
    }

    static func int(_ key: String) -> Int {
        for suite in allSuites {
            let v = suite.integer(forKey: key)
            if v != 0 { return v }
        }
        return UserDefaults.standard.integer(forKey: key)
    }

    static func setInt(_ value: Int, for key: String) {
        allSuites.forEach { $0.set(value, forKey: key) }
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
    /// 车型选择（外观与关于）：s5=阿尔法S5 / t5=阿尔法T5，空=按云端车型名推断。
    /// 存 App Group，小组件同步换车图。
    static var carModelChoice: String {
        get { SharedStore.string("carModelChoice") }
        set { SharedStore.setString(newValue, for: "carModelChoice") }
    }
    static var isT5: Bool {
        if carModelChoice == "t5" { return true }
        if carModelChoice == "s5" { return false }
        return modelName.uppercased().contains("T5")
    }
    static var displayModelName: String { isT5 ? "阿尔法T5" : "阿尔法S5" }
    /// 3D看车开关（外观与关于）：默认开，关掉隐藏全部3D入口且不预热
    static var enable3D: Bool {
        get { SharedStore.string("enable3D") != "0" }
        set { SharedStore.setString(newValue ? "1" : "0", for: "enable3D") }
    }
    /// 充电特效款式：curtain=竖线光帘（默认）/ aurora=五段光影，
    /// 记住选择。底图叠字已删（Yard 定）：旧存值 poster 与更早的
    /// curtain/curtain2/dots/未存一律迁移到竖线光帘，
    /// aurora/silhouette 保持五段光影。
    static var chargeFxStyle: String {
        get { let v = SharedStore.string("chargeFxStyle")
              return (v == "aurora" || v == "silhouette") ? "aurora" : "curtain" }
        set { SharedStore.setString(newValue, for: "chargeFxStyle") }
    }
    /// 充电页调色（v1.5.23）：页面重点色/百分比颜色分开存 hex，
    /// 空=默认，百分比 "accent"=跟随页面重点色
    static var chargeAccentHex: String {
        get { SharedStore.string("chargeAccentHex") }
        set { SharedStore.setString(newValue, for: "chargeAccentHex") }
    }
    static var chargePercentHex: String {
        get { SharedStore.string("chargePercentHex") }
        set { SharedStore.setString(newValue, for: "chargePercentHex") }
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
    /// 舒适档位（方向盘/座椅加热通风）：服务端未必上报，先持久化本机下发值，
    /// 刷新解析到车辆真值时由 AppState 覆盖。0=关 1/2/3 档。
    static func comfortLevel(_ key: String) -> Int {
        min(max(SharedStore.int("comfort." + key), 0), 3)
    }
    static func setComfortLevel(_ key: String, _ level: Int) {
        SharedStore.setInt(min(max(level, 0), 3), for: "comfort." + key)
    }
    /// 舒适档位下发时的里程：刷新里程增加说明开过车、车内已接管，
    /// 本机档位显示清零（云端无座椅回读，防车内关了软件还显开）
    static var comfortBaseOdo: Int {
        get { SharedStore.int("comfortBaseOdo") }
        set { SharedStore.setInt(newValue, for: "comfortBaseOdo") }
    }
    static var seq: Int {
        get { SharedStore.int("seq") }
        set { SharedStore.setInt(newValue, for: "seq") }
    }
    static func clearVehicle() {
        for k in ["vin", "modelName", "plate", "userId"] { SharedStore.setString("", for: k) }
    }
}
