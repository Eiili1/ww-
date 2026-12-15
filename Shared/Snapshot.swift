import Foundation

/// App 与小组件共享的车况快照（App Group）
struct CarSnapshot: Codable {
    var soc: Double?
    var rangeKm: Double?
    var odoKm: Double?
    var locked: Bool?
    var acOn: Bool?
    var modelName: String?
    /// App 已登录并同步过 token/VIN，小组件可直接控车
    var ready: Bool?
    /// 小组件最近一次操作结果（成功/失败原文），界面常显不吞
    var lastAction: String?
    var lastActionAt: Date?
    var updatedAt: Date?

    static let suiteName = "group.com.wcard.arcfox"
    private static let key = "carSnapshot"

    static func load() -> CarSnapshot {
        guard let d = UserDefaults(suiteName: suiteName)?.data(forKey: key),
              let s = try? JSONDecoder().decode(CarSnapshot.self, from: d) else {
            return CarSnapshot()
        }
        return s
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) {
            UserDefaults(suiteName: Self.suiteName)?.set(d, forKey: Self.key)
        }
    }
}
