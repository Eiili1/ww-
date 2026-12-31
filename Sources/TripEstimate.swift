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
    /// 车端原始 GPS（WGS-84），刷新时记录，供行程轨迹连线。
    /// 旧快照无此字段，解码为 nil，老行程无轨迹、补不回来。
    var lat: Double?
    var lon: Double?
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
                                locked: car.locked == true,
                                lat: car.latitude, lon: car.longitude)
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

// MARK: 行程记录 / 用车统计（本地快照推算，估算）
/// 行程轨迹点（车端原始 WGS-84，显示时转 GCJ-02）
struct TripTrackPoint {
    var t: Date; var lat: Double; var lon: Double
    /// 该点速度/电量（行程曲线用）；无记录为 nil 不编造
    var speedKmh: Double?
    var soc: Double?
}

struct TripRecord {
    var start: Date; var end: Date
    var distanceKm: Double; var socDrop: Double
    /// 刷新时记录的轨迹点（去重后）。老行程/没刷新的时段无点，
    /// 点稀疏时连线只是点间直线，不冒充真实道路路线。
    var points: [TripTrackPoint] = []
    /// 后台 GPS 自采集（轨迹点密、贴路）；false=刷新快照推算（估算）
    var gps: Bool = false
    var maxSpeedKmh: Double?
    /// 正在记录、尚未收段的 GPS 行程（停车静止满 5 分钟才落库，
    /// 收段前也要能看路线，不然刚停车打开只看到估算直线）
    var live: Bool = false
    /// 车机探针扫码同步导入（点为原始 WGS-84，显示时转
    /// GCJ-02；手机 GPS 点已是 GCJ-02 不转）
    var probe: Bool = false
    var hasRoute: Bool { points.count >= 2 }
    var startText: String {
        let f = DateFormatter(); f.dateFormat = "M月d日 HH:mm"
        return f.string(from: start)
    }
    var detailText: String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        var s = "\(f.string(from: start))–\(f.string(from: end))"
        if gps {
            let mins = max(Int(end.timeIntervalSince(start) / 60), 1)
            s += " · \(mins)分钟"
            if let m = maxSpeedKmh, m > 0 {
                s += " · 最高\(Int(m.rounded()))km/h"
            }
            s += probe ? " · 车机探针记录"
                : (live ? " · GPS记录中" : " · GPS记录")
        }
        if socDrop > 0 { s += " · 电量 -\(Int(socDrop.rounded()))%" }
        if socDrop > 0, distanceKm >= 1 {
            let k = socDrop / 100 * TripEstimateConfig.batteryKwh / distanceKm * 100
            if k >= 5, k <= 60 { s += String(format: " · 约%.1f kWh/100km", k) }
        }
        return s
    }
}

struct UsageStats {
    var km7: Double?; var km30: Double?
    var chargeSessions: Int; var kwhPer100: Double?; var recordDays: Int
}

extension TripStore {
    /// 段内快照 → 轨迹点：丢无坐标/无效点，相邻 <30m 去重
    /// （空调页 5 秒轮询会攒很多近点），首尾点保留。
    private static func trackPoints(_ segment: [TripSnapshot])
        -> [TripTrackPoint] {
        var pts: [TripTrackPoint] = []
        for s in segment {
            guard let lat = s.lat, let lon = s.lon,
                  abs(lat) <= 90, abs(lon) <= 180,
                  !(lat == 0 && lon == 0) else { continue }
            if let last = pts.last {
                // 近似距离（米）：纬度 1°≈111km，经度按纬度余弦缩
                let dy = (lat - last.lat) * 111_000
                let dx = (lon - last.lon) * 111_000
                    * cos(lat * .pi / 180)
                if dx * dx + dy * dy < 30 * 30 { continue }
            }
            pts.append(TripTrackPoint(t: s.t, lat: lat, lon: lon,
                                  speedKmh: s.speedKmh, soc: s.soc))
        }
        // 终点被去重吃掉时补回，保证路线到停车点
        if let s = segment.last, let lat = s.lat, let lon = s.lon,
           let last = pts.last, last.lat != lat || last.lon != lon {
            pts.append(TripTrackPoint(t: s.t, lat: lat, lon: lon,
                                  speedKmh: s.speedKmh, soc: s.soc))
        }
        return pts
    }

    /// 从快照切行程：里程连续增长段为一段，驻车锁车或长间隔断开
    static func tripHistory(limit: Int = 30) -> [TripRecord] {
        let snaps = load().snapshots
        guard snaps.count > 1 else { return [] }
        var out: [TripRecord] = []
        var start: TripSnapshot?
        var last: TripSnapshot?
        var segment: [TripSnapshot] = []
        func flush() {
            if let s = start, let l = last, l.odoKm - s.odoKm > 0.3 {
                out.append(TripRecord(start: s.t, end: l.t,
                                      distanceKm: l.odoKm - s.odoKm,
                                      socDrop: s.soc - l.soc,
                                      points: trackPoints(segment)))
            }
            start = nil; last = nil; segment = []
        }
        for i in 1..<snaps.count {
            let prev = snaps[i - 1], cur = snaps[i]
            let moved = cur.odoKm - prev.odoKm
            let gap = cur.t.timeIntervalSince(prev.t)
            if moved > 0.05, !cur.charging {
                if start == nil { start = prev; segment = [prev] }
                segment.append(cur)
                last = cur
            } else if start != nil {
                // 行程中的停留/终点快照也记坐标，路线终点更准；
                // 行程结束时间/距离仍按最后里程增长点算，不变
                segment.append(cur)
                if (cur.locked && cur.speedKmh <= 0.5) || gap > 3600 {
                    flush()
                }
            }
        }
        flush()
        return Array(out.reversed().prefix(limit))
    }

    static func usageStats(now: Date = Date()) -> UsageStats {
        let snaps = load().snapshots
        func km(days: Double) -> Double? {
            let from = now.addingTimeInterval(-days * 86400)
            let inWin = snaps.filter { $0.t >= from }
            guard let first = inWin.first, let last = inWin.last,
                  last.t.timeIntervalSince(first.t) > 3600,
                  last.odoKm >= first.odoKm else { return nil }
            return last.odoKm - first.odoKm
        }
        var sessions = 0
        for i in 1..<max(snaps.count, 1) where snaps.count > 1 {
            if !snaps[i - 1].charging, snaps[i].charging { sessions += 1 }
        }
        // 平均电耗：非充电段电量下降总量 / 对应里程（估算）
        var drop = 0.0, dist = 0.0
        for i in 1..<max(snaps.count, 1) where snaps.count > 1 {
            let a = snaps[i - 1], b = snaps[i]
            if !a.charging, !b.charging, b.odoKm > a.odoKm, a.soc > b.soc,
               b.t.timeIntervalSince(a.t) <= 86400 {
                drop += a.soc - b.soc; dist += b.odoKm - a.odoKm
            }
        }
        var kwh: Double?
        if dist >= 20, drop > 0 {
            let k = drop / 100 * TripEstimateConfig.batteryKwh / dist * 100
            if k >= 5, k <= 60 { kwh = k }
        }
        let days = Set(snaps.map {
            Calendar.current.startOfDay(for: $0.t)
        }).count
        return UsageStats(km7: km(days: 7), km30: km(days: 30),
                          chargeSessions: sessions, kwhPer100: kwh,
                          recordDays: days)
    }
}
