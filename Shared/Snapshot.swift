import Foundation

/// App 与小组件共享的车况快照（App Group）
struct CarSnapshot: Codable {
    var soc: Double?
    var rangeKm: Double?
    var odoKm: Double?
    var locked: Bool?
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
