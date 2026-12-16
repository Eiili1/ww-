import Foundation

/// 行车数据本地推算（估算）：官方云端接口不下发本次行程/自充电后
/// 统计（2026-12-16 已核实车况接口无对应字段），只能靠 App 每次
/// 刷新时记快照自己推算。没打开 App/没刷新的时段会漏记，电耗用
/// SOC 变化 × 电池容量估算，界面必须标注「估算」，不冒充车机真值。
/// 电池容量：Yard 的车 63%≈350km、60%≈338km，满电约 560km，
/// 对应 24 款 560 版 65kWh（磷酸铁锂）。
enum TripEstimateConfig {
    static let batteryKwh = 65.0
}

struct TripSnapshot: Codable {
    var t: Date
    var odoKm: Double
    var soc: Double
    var charging: Bool
    var speedKmh: Double
    var locked: Bool
}

struct TripEstimate {
    var distanceKm: Double
    var durationSec: Double
    var avgKmh: Double?
    var kwhPer100: Double?
    /// 记录不完整（中间没刷新/没打开 App，时长或距离是下限）
    var partial: Bool
}

private struct TripAnchor: Codable {
    var t: Date
    var odoKm: Double
    var soc: Double
    var partial: Bool
}

private struct TripPersist: Codable {
    var snapshots: [TripSnapshot] = []
    var chargeEnd: TripAnchor?        // 最近一次充电结束锚点
    var tripStart: TripAnchor?        // 当前行程起点
    var lastTrip: TripAnchor?         // 上一段已结束行程起点
    var lastTripEnd: TripAnchor?      // 上一段已结束行程终点
    var drivingSecSinceCharge: Double = 0
    var drivingSecTrip: Double = 0
    var drivingSecLastTrip: Double = 0
}

enum TripStore {
    private static let key = "tripEstimateV1"
    private static let maxSnapshots = 3000

    private static func load() -> TripPersist {
        guard let d = UserDefaults.standard.data(forKey: key),
              let p = try? JSONDecoder().decode(TripPersist.self, from: d)
        else { return TripPersist() }
        return p
    }
    private static func save(_ p: TripPersist) {
        if let d = try? JSONEncoder().encode(p) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }

    /// 每次刷新成功后调用：记快照、更新锚点，返回当前估算。
    /// 返回 (本次行程, 自充电后, 是否已有充电结束记录)
    static func record(car: CarState, at date: Date = Date())
        -> (current: TripEstimate?, sinceCharge: TripEstimate?, hasCharge: Bool) {
        guard let odo = car.odoKm, let soc = car.soc else {
            let p = load()
            return (estimate(p: p, car: car), sinceCharge(p: p, car: car),
                    p.chargeEnd != nil)
        }
        var p = load()
        let snap = TripSnapshot(t: date, odoKm: odo, soc: soc,
                                charging: car.charging == true,
                                speedKmh: car.speedKmh ?? 0,
                                locked: car.locked == true)
        let prev = p.snapshots.last
        // 20 秒内重复刷新只更新最后一个点，避免空调页 5 秒轮询刷爆
        if let prev, date.timeIntervalSince(prev.t) < 20 {
            p.snapshots[p.snapshots.count - 1] = snap
        } else {
            p.snapshots.append(snap)
            if p.snapshots.count > maxSnapshots {
                p.snapshots.removeFirst(p.snapshots.count - maxSnapshots)
            }
        }

        if let prev, prev.t < date {
            let dt = date.timeIntervalSince(prev.t)
            let moved = odo - prev.odoKm
            let driving = snap.speedKmh > 0.5 || prev.speedKmh > 0.5 || moved > 0.05
            // 行驶时长累计：间隔太长（>30 分钟没刷新）不计入，标不完整
            if driving, dt <= 1800 {
                if p.chargeEnd != nil { p.drivingSecSinceCharge += dt }
                if p.tripStart != nil { p.drivingSecTrip += dt }
            }
            // 充电结束：充电中 → 未充电，记锚点，清零自充电后时长
            if prev.charging, !snap.charging {
                p.chargeEnd = TripAnchor(t: date, odoKm: odo, soc: soc, partial: false)
                p.drivingSecSinceCharge = 0
            }
            // 行程开始：车速起来，或里程涨了但之前没在行程中（漏记时段）
            if p.tripStart == nil, !snap.charging,
               snap.speedKmh > 0.5 || moved > 0.05 {
                let missed = moved > 0.05 && prev.speedKmh <= 0.5 && dt > 1800
                p.tripStart = TripAnchor(t: prev.t, odoKm: prev.odoKm,
                                         soc: prev.soc, partial: missed)
                p.drivingSecTrip = driving && dt <= 1800 ? dt : 0
            }
            // 行程结束：驻车且已锁车，且里程不再涨
            if let start = p.tripStart, snap.speedKmh <= 0.5, snap.locked,
               moved <= 0.05, odo > start.odoKm {
                p.lastTrip = start
                p.lastTripEnd = TripAnchor(t: date, odoKm: odo, soc: soc,
                                           partial: start.partial)
                p.drivingSecLastTrip = p.drivingSecTrip
                p.tripStart = nil
                p.drivingSecTrip = 0
            }
        }
        save(p)
        return (estimate(p: p, car: car), sinceCharge(p: p, car: car),
                p.chargeEnd != nil)
    }

    /// 不记快照，只按现有锚点算（冷启动用缓存车况先显示）
    static func estimates(car: CarState?)
        -> (current: TripEstimate?, sinceCharge: TripEstimate?, hasCharge: Bool) {
        let p = load()
        guard let car else { return (nil, nil, p.chargeEnd != nil) }
        return (estimate(p: p, car: car), sinceCharge(p: p, car: car),
                p.chargeEnd != nil)
    }

    private static func make(distance: Double, duration: Double,
                             socDrop: Double, partial: Bool) -> TripEstimate? {
        guard distance > 0.05 else { return nil }
        let avg = duration > 60 ? distance / (duration / 3600) : nil
        var kwh: Double?
        if socDrop > 0, distance >= 1 {
            kwh = socDrop / 100 * TripEstimateConfig.batteryKwh / distance * 100
            if let k = kwh, k < 5 || k > 60 { kwh = nil }  // 离谱值不显示
        }
        return TripEstimate(distanceKm: distance, durationSec: duration,
                            avgKmh: avg, kwhPer100: kwh, partial: partial)
    }

    private static func estimate(p: TripPersist, car: CarState) -> TripEstimate? {
        guard let odo = car.odoKm, let soc = car.soc else { return nil }
        if let start = p.tripStart {
            return make(distance: odo - start.odoKm,
                        duration: p.drivingSecTrip,
                        socDrop: start.soc - soc, partial: start.partial)
        }
        if let start = p.lastTrip, let end = p.lastTripEnd {
            return make(distance: end.odoKm - start.odoKm,
                        duration: p.drivingSecLastTrip,
                        socDrop: start.soc - end.soc,
                        partial: start.partial || end.partial)
        }
        return nil
    }

    private static func sinceCharge(p: TripPersist, car: CarState) -> TripEstimate? {
        guard let anchor = p.chargeEnd, let odo = car.odoKm, let soc = car.soc,
              car.charging != true else { return nil }
        return make(distance: odo - anchor.odoKm,
                    duration: p.drivingSecSinceCharge,
                    socDrop: anchor.soc - soc, partial: anchor.partial)
    }
}
