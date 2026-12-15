import Foundation

/// 充电功率采样点（本地存储，画实时/上次充电曲线）
struct ChargeSample: Codable, Identifiable {
    var t: Date
    var kw: Double
    var soc: Double?
    var estimated: Bool
    var id: Date { t }
}

enum ChargeCurveStore {
    private static let key = "chargeCurveSamples"
    private static let maxPoints = 720          // 1 分钟一个点，约 12 小时
    private static let newSessionGap: TimeInterval = 3600  // 间隔超 1 小时算新一次充电

    static func load() -> [ChargeSample] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let arr = try? JSONDecoder().decode([ChargeSample].self, from: d) else { return [] }
        return arr
    }

    /// 充电中每次刷新车况时调用。20 秒内的重复采样只更新最后一个点。
    static func record(kw: Double, soc: Double?, estimated: Bool, at date: Date = Date()) {
        var arr = load()
        if let last = arr.last, date.timeIntervalSince(last.t) > newSessionGap {
            arr = []  // 新一次充电，旧曲线让位（非充电时显示的即最近一次）
        }
        let sample = ChargeSample(t: date, kw: kw, soc: soc, estimated: estimated)
        if let last = arr.last, date.timeIntervalSince(last.t) < 20 {
            arr[arr.count - 1] = sample
        } else {
            arr.append(sample)
        }
        if arr.count > maxPoints { arr.removeFirst(arr.count - maxPoints) }
        if let d = try? JSONEncoder().encode(arr) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }
}
