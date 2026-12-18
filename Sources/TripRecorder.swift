import Foundation
import CoreLocation
import Combine

/// 后台定位行程记录：官方云端不下发行程轨迹，真路线只能像车友
/// 安卓版那样靠手机 GPS 自采集。手机在车上时，后台按速度阈值
/// 自动开/收段，轨迹点只存手机本地、不上传任何服务器。
/// 权限用途必须在授权前说清（行程页有说明卡 + 开启时弹窗，
/// Info.plist 权限文案同口径）：只用于生成行程路线地图，
/// 可随时在行程页关闭。后台定位会耗电，记录时状态栏有蓝色提示。
struct GPSPoint: Codable {
    var t: Date; var lat: Double; var lon: Double; var speedKmh: Double
}

struct GPSTrip: Codable {
    var start: Date; var end: Date
    var distanceKm: Double; var maxSpeedKmh: Double
    var points: [GPSPoint]
}

enum GPSTripStore {
    private static let key = "gpsTripsV1"
    static func load() -> [GPSTrip] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let v = try? JSONDecoder().decode([GPSTrip].self, from: d)
        else { return [] }
        return v
    }
    static func append(_ trip: GPSTrip) {
        var all = load(); all.append(trip)
        if all.count > 200 { all.removeFirst(all.count - 200) }
        if let d = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }
    /// 转成行程列表统一模型（GPS 轨迹点密，路线贴路）
    static func records() -> [TripRecord] {
        load().map {
            TripRecord(start: $0.start, end: $0.end,
                       distanceKm: $0.distanceKm, socDrop: 0,
                       points: $0.points.map {
                           TripTrackPoint(t: $0.t, lat: $0.lat, lon: $0.lon)
                       },
                       gps: true, maxSpeedKmh: $0.maxSpeedKmh)
        }
    }
}

final class TripRecorder: NSObject, ObservableObject,
                          CLLocationManagerDelegate {
    static let shared = TripRecorder()

    @Published private(set) var authStatus: CLAuthorizationStatus =
        CLLocationManager().authorizationStatus
    @Published private(set) var recording = false
    @Published private(set) var enabled =
        UserDefaults.standard.bool(forKey: "tripGPSEnabled")

    private let manager = CLLocationManager()
    private var askedAlways = false

    // 切段状态（持久化，App 被系统杀掉后能续上/收尾）
    private var pending: [GPSPoint] = []     // 速度起来、未满 30 秒
    private var current: [GPSPoint] = []     // 正在记录的行程
    private var lastMoving: Date?
    private var lastFix: GPSPoint?

    private static let stateKey = "tripGPSStateV1"
    private struct State: Codable {
        var pending: [GPSPoint]; var current: [GPSPoint]
        var lastMoving: Date?; var lastFix: GPSPoint?
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 15
        manager.activityType = .automotiveNavigation
        // 开车途中停等红灯不能被系统暂停后醒不过来；静止时靠
        // 收段逻辑结束行程，代价是开启期间更耗电，说明里写清。
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        authStatus = manager.authorizationStatus
        restore()
    }

    /// 冷启动调用：已开启且有始终权限就恢复后台记录
    func resume() {
        authStatus = manager.authorizationStatus
        if enabled { startUpdates() }
    }

    /// 用户在行程页确认说明后调用：先要「使用期间」，拿到后再
    /// 升级「始终」（iOS 规定不能一步到位，说明弹窗已提前告知）。
    func enable() {
        enabled = true
        UserDefaults.standard.set(true, forKey: "tripGPSEnabled")
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            askedAlways = true
            manager.requestAlwaysAuthorization()
            startUpdates()
        case .authorizedAlways:
            startUpdates()
        default:
            break   // 被拒绝：界面引导去系统设置
        }
    }

    func disable() {
        enabled = false
        UserDefaults.standard.set(false, forKey: "tripGPSEnabled")
        finishCurrent()          // 正在记的先收尾保存，不丢
        pending = []
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        saveState()
    }

    private func startUpdates() {
        let s = manager.authorizationStatus
        guard s == .authorizedAlways || s == .authorizedWhenInUse
        else { return }
        // 只有「始终」才能后台持续记录；「使用期间」只能前台记，
        // 界面会如实提示去改成始终，不假装后台在记。
        manager.allowsBackgroundLocationUpdates = (s == .authorizedAlways)
        manager.startUpdatingLocation()
        if s == .authorizedAlways {
            // 显著位置变化兜底唤醒：App 被杀后移动时系统拉起续记
            manager.startMonitoringSignificantLocationChanges()
        }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        authStatus = m.authorizationStatus
        guard enabled else { return }
        if m.authorizationStatus == .authorizedWhenInUse, !askedAlways {
            askedAlways = true
            m.requestAlwaysAuthorization()
        }
        startUpdates()
    }

    func locationManager(_ m: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        guard enabled else { return }
        for loc in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            feed(loc)
        }
    }

    // MARK: 切段（同车友安卓版口径）
    // 速度 >10km/h 持续 30 秒开段；<5km/h 满 5 分钟收段；
    // 间隔 >10 分钟断段；精度 >50m 的点丢弃；不足 1km 的段丢弃。
    private func feed(_ loc: CLLocation) {
        guard loc.horizontalAccuracy >= 0,
              loc.horizontalAccuracy <= 50 else { return }
        var speed = loc.speed >= 0 ? loc.speed * 3.6 : 0
        if loc.speed < 0, let prev = lastFix {
            let dt = loc.timestamp.timeIntervalSince(prev.t)
            if dt > 0 {
                let d = loc.distance(from: CLLocation(
                    latitude: prev.lat, longitude: prev.lon))
                speed = d / dt * 3.6
            }
        }
        if speed > 200 { return }        // 漂移点
        let pt = GPSPoint(t: loc.timestamp,
                          lat: loc.coordinate.latitude,
                          lon: loc.coordinate.longitude,
                          speedKmh: speed)
        if let prev = lastFix {
            if pt.t <= prev.t { return }
            if pt.t.timeIntervalSince(prev.t) > 600 {
                finishCurrent()          // 长间隔断段
                pending = []
            }
        }
        lastFix = pt

        if recording {
            if speed >= 5 { lastMoving = pt.t }
            appendPoint(pt, to: &current)
            if let lm = lastMoving,
               pt.t.timeIntervalSince(lm) >= 300 {
                finishCurrent()          // 静止满 5 分钟收段
            }
        } else if speed > 10 {
            appendPoint(pt, to: &pending)
            if let first = pending.first,
               pt.t.timeIntervalSince(first.t) >= 30 {
                current = pending; pending = []
                recording = true
                lastMoving = pt.t
            }
        } else if speed < 5 {
            pending = []                 // 没起来就停了，不开段
        }
        saveState()
    }

    /// 轨迹点抽稀：距上一点 <10m 且间隔 <30 秒的不存
    private func appendPoint(_ pt: GPSPoint, to arr: inout [GPSPoint]) {
        if let last = arr.last {
            let d = CLLocation(latitude: pt.lat, longitude: pt.lon)
                .distance(from: CLLocation(latitude: last.lat,
                                           longitude: last.lon))
            if d < 10, pt.t.timeIntervalSince(last.t) < 30 { return }
        }
        arr.append(pt)
    }

    private func finishCurrent() {
        defer { current = []; recording = false; lastMoving = nil }
        guard current.count >= 2,
              let first = current.first, let last = current.last
        else { return }
        var dist = 0.0
        for i in 1..<current.count {
            dist += CLLocation(latitude: current[i].lat,
                               longitude: current[i].lon)
                .distance(from: CLLocation(latitude: current[i - 1].lat,
                                           longitude: current[i - 1].lon))
        }
        let km = dist / 1000
        guard km >= 1, last.t.timeIntervalSince(first.t) >= 60
        else { return }                  // 太短的段丢弃
        GPSTripStore.append(GPSTrip(
            start: first.t, end: lastMoving ?? last.t,
            distanceKm: km,
            maxSpeedKmh: current.map(\.speedKmh).max() ?? 0,
            points: current))
    }

    // MARK: 状态持久化
    private func saveState() {
        let s = State(pending: pending, current: current,
                      lastMoving: lastMoving, lastFix: lastFix)
        if let d = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(d, forKey: Self.stateKey)
        }
    }

    private func restore() {
        guard let d = UserDefaults.standard.data(forKey: Self.stateKey),
              let s = try? JSONDecoder().decode(State.self, from: d)
        else { return }
        pending = s.pending; current = s.current
        lastMoving = s.lastMoving; lastFix = s.lastFix
        recording = !current.isEmpty
        // 上次记录已是 10 分钟前：该收尾的收尾，不挂着假行程
        if recording, let last = current.last,
           Date().timeIntervalSince(last.t) > 600 {
            finishCurrent()
            pending = []
            saveState()
        }
    }
}
