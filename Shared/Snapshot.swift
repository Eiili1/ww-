import Foundation

/// App 与小组件共享的车况快照（App Group）
struct CarSnapshot: Codable {
    var soc: Double?
    var rangeKm: Double?
    var odoKm: Double?
    var locked: Bool?
    var acOn: Bool?
    var windowOpen: Bool?
    var charging: Bool?
    var speedKmh: Double?
    /// 逆地理编码后的车辆位置地址（App 刷新时写入）
    var address: String?
    var modelName: String?
    /// App 已登录并同步过 token/VIN，小组件可直接控车
    var ready: Bool?
    /// 小组件最近一次操作结果（成功/失败原文），界面常显不吞
    var lastAction: String?
    var lastActionAt: Date?
    var updatedAt: Date?

    /// 真实组名运行时解析（AltStore/SideStore 重签会改名，见 SharedStore）
    static var suiteName: String { SharedStore.suiteName }
    private static let key = "carSnapshot"

    /// App Group 共享区是否真的可用。
    /// 注意：UserDefaults(suiteName:) 没有 entitlement 时也可能返回非 nil，
    /// 但写进去的是自己沙盒里的孤岛、对方读不到，所以必须写读探针验证
    /// 「写得进且读得回」——不过探针只能证明本进程能用共享区，
    /// 对方进程是否同一共享区，取决于签名时 entitlement 是否被保留。
    static var groupWritable: Bool {
        // 必须先有 entitlement：没 entitlement 时 UserDefaults(suiteName:)
        // 写读探针照样通过（写进自己沙盒孤岛），会误报"已同步"
        guard SharedStore.groupEntitled,
              let suite = UserDefaults(suiteName: suiteName) else { return false }
        let probeKey = "groupProbe"
        let token = UUID().uuidString
        suite.set(token, forKey: probeKey)
        return suite.string(forKey: probeKey) == token
    }

    static func load() -> CarSnapshot {
        // 遍历全部候选共享区（主 App/小组件解析出的组名可能不同），
        // 取有电量且更新时间最新的一份
        var best: CarSnapshot?
        for suite in SharedStore.allSuites {
            if let d = suite.data(forKey: key),
               let s = try? JSONDecoder().decode(CarSnapshot.self, from: d) {
                if best == nil
                    || (s.updatedAt ?? .distantPast) > (best?.updatedAt ?? .distantPast) {
                    best = s
                }
            }
        }
        if let best, best.soc != nil { return best }
        if let d = UserDefaults.standard.data(forKey: key),
           let s = try? JSONDecoder().decode(CarSnapshot.self, from: d),
           s.soc != nil {
            return s
        }
        return best ?? CarSnapshot()
    }

    func save() {
        guard let d = try? JSONEncoder().encode(self) else { return }
        // 写进全部有 entitlement 的候选组，小组件无论解析出哪个组名都能读到
        SharedStore.allSuites.forEach { $0.set(d, forKey: Self.key) }
        UserDefaults.standard.set(d, forKey: Self.key)
    }
}
