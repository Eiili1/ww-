import Foundation
import CoreLocation
import Combine
import UIKit

/// 后台定位行程记录：官方云端不下发行程轨迹，真路线只能像车友
/// 安卓版那样靠手机 GPS 自采集。开段双条件：手机 GPS 动起来，
/// 还要云端车辆速度（vehSpd）确认自家车也在动——只看手机速度
/// 的话，人带着手机坐别人的车/停车后没满 5 分钟都会显得在记。
/// 轨迹点只存手机本地、不上传任何服务器。
/// 省电：平时只开系统显著位置变化（低功耗哨兵，不持续开 GPS），
/// 哨兵/前台刷新发现云端车速 >3 才开精确 GPS；车速归零且锁车
/// 就收段并关 GPS 回哨兵。iOS 后台不能常驻轮询云端，哨兵是
/// 唤醒查车速的触发器，起步头一小段可能晚几十秒才开记。
/// 权限用途必须在授权前说清（行程页有说明卡 + 开启时弹窗，
/// Info.plist 权限文案同口径）：只用于生成行程路线地图，
/// 可随时在行程页关闭。后台定位会耗电，记录时状态栏有蓝色提示。
struct GPSPoint: Codable {
    var t: Date; var lat: Double; var lon: Double; var speedKmh: Double
    /// 记录时最近一次云端电量（%），供行程电量曲线；旧数据无此
    /// 字段解码为 nil，旧行程不编造电量曲线
    var soc: Double?
}

struct GPSTrip: Codable {
    var start: Date; var end: Date
    var distanceKm: Double; var maxSpeedKmh: Double
    var points: [GPSPoint]
    /// 来源：nil=手机 GPS 记录（点为 GCJ-02），"probe"=车机
    /// 探针扫码同步（点为原始 WGS-84，路线页显示时转 GCJ-02）。
    /// 可选字段，旧数据无此字段解码为 nil，兼容。
    var source: String? = nil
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
        appendMany([trip])
    }
    /// 批量导入（车机探针同步）：与现有行程同一存储；按开始
    /// 时间排序后只留最近 200 段（探针补的是历史行程，
    /// 不能按追加顺序砍，会把刚补的旧行程或手机新行程砍错）
    static func appendMany(_ trips: [GPSTrip]) {
        guard !trips.isEmpty else { return }
        var all = load() + trips
        all.sort { $0.start < $1.start }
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
                           TripTrackPoint(t: $0.t, lat: $0.lat, lon: $0.lon,
                                          speedKmh: $0.speedKmh, soc: $0.soc)
                       },
                       gps: true, maxSpeedKmh: $0.maxSpeedKmh,
                       probe: $0.source == "probe")
        }
    }
}

final class TripRecorder: NSObject, ObservableObject,
                          CLLocationManagerDelegate {
    static let shared = TripRecorder()

    @Published private(set) var authStatus: CLAuthorizationStatus =
        CLLocationManager().authorizationStatus
    @Published private(set) var recording = false
    /// 正在记的轨迹点数/里程，行程页实时显示，让人能确认真在记
    @Published private(set) var livePointCount = 0
    @Published private(set) var liveKm = 0.0
    @Published private(set) var enabled =
        UserDefaults.standard.bool(forKey: "tripGPSEnabled")
    /// 最近一次云端车辆速度（km/h），行程页状态行可对照
    @Published private(set) var vehicleSpeedKmh: Double?

    private let manager = CLLocationManager()
    private var askedAlways = false

    // 切段状态（持久化，App 被系统杀掉后能续上/收尾）
    private var pending: [GPSPoint] = []     // 手机动了、等车辆速度确认
    private var current: [GPSPoint] = []     // 正在记录的行程
    private var lastMoving: Date?
    private var lastFix: GPSPoint?
    // 车辆速度确认状态：云端 vehSpd 是不是自家车在动的真值
    private var vehicleConfirmed = false     // 本段见过车辆速度 >3
    private var lastVehicleSpeedAt: Date?    // 最近一次拿到车速的时刻
    private var lastVehicleMovingAt: Date?   // 最近一次车速 >3 的时刻
    private var vehicleZeroSince: Date?      // 车速连续 ≤1 的起点
    private var suppressUntil: Date?         // 车速为 0 被否后暂不开段
    private var lastSpeedCheckAt: Date?      // 后台查车速节流
    private var lastSoc: Double?             // 最近一次云端电量 %
    private var lastSocAt: Date?
    private var checkingVehicleSpeed = false
    private var gpsOn = false            // 精确 GPS 是否开着（省电开关）
    private var gpsStartedAt: Date?      // 本次开 GPS 时刻（防空转）
    private var phoneMovedSinceGPS = false
    private var gpsSuppressUntil: Date?  // 手机没上车时防 GPS 反复空转

    private static let stateKey = "tripGPSStateV1"
    private struct State: Codable {
        var pending: [GPSPoint]; var current: [GPSPoint]
        var lastMoving: Date?; var lastFix: GPSPoint?
        var vehicleConfirmed: Bool?
        var lastVehicleMovingAt: Date?
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 10
        manager.activityType = .automotiveNavigation
        // 精确 GPS 只在车速 >3 时开、锁车归零就关，开启期间
        // 停等红灯不能被系统暂停后醒不过来，所以不自动暂停。
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        authStatus = manager.authorizationStatus
        restore()
        // 去系统设置改定位权限后回 App：授权回调不一定送达，
        // 回前台时主动恢复一次，不然改成「始终」也起不来记录
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
            self?.resume()
        }
    }

    /// 冷启动调用：已开启且有始终权限就恢复后台记录
    func resume() {
        authStatus = manager.authorizationStatus
        // 停车后隔一阵才打开 App：静止已满 5 分钟的直接收段落库，
        // 不用再等下一个定位点
        if recording, let lm = lastMoving,
           Date().timeIntervalSince(lm) >= 300 {
            finishCurrent()
            saveState()
        }
        if enabled { startSentinel() }
        // 回前台/冷启动查一次车速：车已在动就开 GPS，停稳锁车就关
        if enabled { checkVehicleSpeed(force: true) }
    }

    /// 手动结束并保存当前行程（行程页按钮），不用等静止满 5 分钟
    func finishNow() {
        if !recording, pending.count >= 2 {
            // 用户手动结束保存 = 本人确认这段是开车，绕过车速确认
            current = pending; pending = []; recording = true
            vehicleConfirmed = true
            lastMoving = current.last?.t
        }
        finishCurrent()
        stopGPS()
        saveState()
    }

    /// 正在记（或刚起步确认中）的行程，未收段也先给列表/路线看。
    /// 手机定位在中国区返回 GCJ-02，存的也是 GCJ-02，路线页
    /// 对 GPS 行程不再做 WGS-84 转换（车端坐标才需要转）。
    func liveRecord() -> TripRecord? {
        // 只显示已确认开段的行程：pending 只是手机在动、车辆速度
        // 还没确认，列表里冒充「GPS记录中」正是 Yard 截图的问题
        guard recording else { return nil }
        let pts = current
        guard pts.count >= 2, let first = pts.first,
              let last = pts.last else { return nil }
        let km = Self.distanceKm(pts)
        guard km >= 0.05 else { return nil }
        return TripRecord(start: first.t, end: last.t,
                          distanceKm: km, socDrop: 0,
                          points: pts.map {
                              TripTrackPoint(t: $0.t, lat: $0.lat,
                                             lon: $0.lon,
                                             speedKmh: $0.speedKmh,
                                             soc: $0.soc)
                          },
                          gps: true,
                          maxSpeedKmh: pts.map(\.speedKmh).max(),
                          live: true)
    }

    private static func distanceKm(_ pts: [GPSPoint]) -> Double {
        var dist = 0.0
        for i in 1..<max(pts.count, 1) where pts.count > 1 {
            dist += CLLocation(latitude: pts[i].lat,
                               longitude: pts[i].lon)
                .distance(from: CLLocation(latitude: pts[i - 1].lat,
                                           longitude: pts[i - 1].lon))
        }
        return dist / 1000
    }

    private func publishLive() {
        let pts = recording ? current : pending
        livePointCount = pts.count
        liveKm = pts.count >= 2 ? Self.distanceKm(pts) : 0
    }

    // MARK: 车辆速度确认（vehSpd）
    // 手机 GPS 速度只能证明手机在动，证明不了自家车在动。开段前
    // 必须见过云端车速 >3km/h；停车后车速归零就提前收段，不再
    // 干等手机静止满 5 分钟。云端完全查不到（没网/token 过期）
    // 时保留兜底开段，不让真行程整段丢掉。

    /// AppState 每次刷新车况、或后台自查拿到车速时调用
    func noteVehicleSpeed(_ speed: Double?, locked: Bool? = nil,
                          soc: Double? = nil, at: Date = Date()) {
        if let soc, soc >= 0, soc <= 100 {
            lastSoc = soc; lastSocAt = at
        }
        guard enabled, let speed else { return }
        vehicleSpeedKmh = speed
        lastVehicleSpeedAt = at
        if speed > 3 {
            startGPS()   // 识别到车辆产生速度才开精确 GPS
            lastVehicleMovingAt = at
            vehicleZeroSince = nil
            suppressUntil = nil
            if recording {
                vehicleConfirmed = true
            } else if pending.count >= 2,
                      let last = pending.last,
                      at.timeIntervalSince(last.t) <= 180 {
                promotePending(at: at)   // 双条件齐了，正式开段
            }
        } else if speed <= 1 {
            if vehicleZeroSince == nil { vehicleZeroSince = at }
            let zeroFor = at.timeIntervalSince(vehicleZeroSince ?? at)
            if recording {
                let phoneStillFor = lastMoving
                    .map { at.timeIntervalSince($0) } ?? 999
                if (locked == true && phoneStillFor >= 30
                        && zeroFor >= 10)
                    || (phoneStillFor >= 180 && zeroFor >= 60) {
                    // 停车锁车（或手机静止满 3 分钟）+ 车速归零：
                    // 提前收段，不用等静止满 5 分钟还显示「记录中」。
                    // 只凭车速归零不能收——等红灯也会归零。
                    finishCurrent()
                    if locked == true { stopGPS() }
                } else if phoneStillFor < 30, zeroFor >= 120 {
                    // 手机还在高速移动、自家车速却持续为 0：
                    // 人已不在自家车上（换乘/坐别人的车）。
                    if vehicleConfirmed {
                        trimAndFinish()  // 保留自家车那段，截掉尾巴
                    } else {
                        discardCurrent() // 从未确认过，整段作废
                    }
                    suppressUntil = at.addingTimeInterval(180)
                }
            } else if let first = pending.first,
                      at.timeIntervalSince(first.t) >= 150,
                      zeroFor >= 90 {
                // 手机动了两分半、自家车速一直为 0：不是开自家车，
                // 待确认轨迹作废，3 分钟内不再重复开段确认
                pending = []
                suppressUntil = at.addingTimeInterval(180)
                publishLive()
            }
            // 车速为 0 且已锁车：不管记没记，关精确 GPS 回哨兵省电
            // （等红灯车速归零但没锁车，不关，免得切段）
            let phoneStill = lastMoving
                .map { at.timeIntervalSince($0) } ?? 999
            if locked == true, zeroFor >= 10,
               !recording || phoneStill >= 30 {
                // 记录中还要手机静止满 30 秒：行车中车门也是锁着的，
                // 等红灯车速归零不能误关 GPS 切段
                if recording { finishCurrent() }
                pending = []
                stopGPS()
                publishLive()
            } else if !recording, pending.isEmpty, zeroFor >= 180 {
                stopGPS()   // 未锁车但长时间停稳也不空转 GPS
            }
        } else {
            vehicleZeroSince = nil       // 1~3km/h 挪车，不算停稳
        }
        saveState()
    }

    private func promotePending(at: Date) {
        guard !pending.isEmpty else { return }
        current = pending; pending = []
        recording = true
        vehicleConfirmed = true
        lastMoving = current.last?.t ?? at
        publishLive()
        saveState()
    }

    /// 截掉换乘后多记的尾巴：只留车速归零后 1 分钟内的点
    private func trimAndFinish() {
        if let zero = vehicleZeroSince {
            let cut = zero.addingTimeInterval(60)
            let kept = current.filter { $0.t <= cut }
            if kept.count >= 2 { current = kept }
        }
        finishCurrent()
    }

    private func discardCurrent() {
        current = []; recording = false
        vehicleConfirmed = false; lastMoving = nil
        publishLive()
        saveState()
    }

    /// 后台自查车速：手机动起来（pending/recording）时每约 45 秒
    /// 查一次云端车况，只取 vehSpd。App 在前台时 AppState 的
    /// 5 秒刷新也会喂 noteVehicleSpeed，两条路共用同一判断。
    private func checkVehicleSpeed(force: Bool = false) {
        guard enabled, !checkingVehicleSpeed else { return }
        if !force, let last = lastSpeedCheckAt,
           Date().timeIntervalSince(last) < 45 { return }
        let vin = Prefs.vin
        guard !vin.isEmpty, !Keychain.get("tspToken").isEmpty else {
            lastSpeedCheckAt = Date()    // 没登录不刷接口，走兜底
            return
        }
        checkingVehicleSpeed = true
        lastSpeedCheckAt = Date()
        Task { [weak self] in
            var speed: Double?
            var locked: Bool?
            var soc: Double?
            if var r = try? await ArcApi.carState(
                vin: vin, token: Keychain.get("tspToken")) {
                if !r.ok {
                    // 与 AppState 同口径：先续期再重试一次
                    let rt = Keychain.get("refreshToken")
                    if !rt.isEmpty,
                       let rr = try? await ArcApi.refreshTsp(
                           vin: vin, refreshToken: rt), rr.ok {
                        let tsp = anyText(deepFind(
                            rr.json, keys: ["tspToken", "token",
                                            "accessToken"]))
                        if !tsp.isEmpty {
                            Keychain.set(tsp, for: "tspToken")
                        }
                        if let r2 = try? await ArcApi.carState(
                            vin: vin, token: Keychain.get("tspToken")) {
                            r = r2
                        }
                    }
                }
                if r.ok {
                    let st = CarState.parse(r.json)
                    speed = st.speedKmh; locked = st.locked; soc = st.soc
                }
            }
            await MainActor.run {
                guard let self else { return }
                self.checkingVehicleSpeed = false
                self.noteVehicleSpeed(speed, locked: locked, soc: soc)
            }
        }
    }

    /// 用户在行程页确认说明后调用：先要「使用期间」，拿到后再
    /// 升级「始终」（iOS 规定不能一步到位，说明弹窗已提前告知）。
    func enable() {
        askedAlways = false
        enabled = true
        UserDefaults.standard.set(true, forKey: "tripGPSEnabled")
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            askedAlways = true
            manager.requestAlwaysAuthorization()
            startSentinel()
            checkVehicleSpeed(force: true)
        case .authorizedAlways:
            startSentinel()
            checkVehicleSpeed(force: true)
        default:
            break   // 被拒绝：界面引导去系统设置
        }
    }

    func disable() {
        enabled = false
        UserDefaults.standard.set(false, forKey: "tripGPSEnabled")
        finishCurrent()          // 正在记的先收尾保存，不丢
        pending = []
        publishLive()
        stopGPS()
        manager.stopMonitoringSignificantLocationChanges()
        saveState()
    }

    /// 平时只开显著位置变化哨兵：系统靠基站/Wi-Fi 判断大移动，
    /// 不持续开 GPS 芯片，耗电低得多；哨兵触发时查云端车速，
    /// 车在动才开精确 GPS。App 被杀后哨兵也能把 App 拉起来。
    private func startSentinel() {
        let s = manager.authorizationStatus
        guard s == .authorizedAlways || s == .authorizedWhenInUse
        else { return }
        manager.allowsBackgroundLocationUpdates = (s == .authorizedAlways)
        manager.startMonitoringSignificantLocationChanges()
        if recording { startGPS() }   // 续记中的行程不能断 GPS
    }

    private func startGPS() {
        let s = manager.authorizationStatus
        guard enabled,
              s == .authorizedAlways || s == .authorizedWhenInUse
        else { return }
        if !recording, let until = gpsSuppressUntil, Date() < until {
            return   // 手机没上车刚关过，哨兵再触发也不反复开
        }
        manager.allowsBackgroundLocationUpdates = (s == .authorizedAlways)
        if !gpsOn {
            gpsOn = true
            gpsStartedAt = Date()
            phoneMovedSinceGPS = recording
            manager.startUpdatingLocation()
        }
    }

    private func stopGPS() {
        if gpsOn { manager.stopUpdatingLocation() }
        gpsOn = false
        gpsStartedAt = nil
        // 哨兵保持开着，下次开车靠它唤醒查车速
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        authStatus = m.authorizationStatus
        guard enabled else { return }
        if m.authorizationStatus == .authorizedWhenInUse, !askedAlways {
            askedAlways = true
            m.requestAlwaysAuthorization()
        }
        startSentinel()
        checkVehicleSpeed(force: true)
    }

    func locationManager(_ m: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        guard enabled else { return }
        if !gpsOn {
            // 哨兵触发（显著位置变化）：这时没开精确 GPS，
            // 先查云端车速，车在动 noteVehicleSpeed 会开 GPS；
            // 车没动（步行/坐别人的车）就不开，继续省电。
            if let loc = locations.max(by: {
                $0.timestamp < $1.timestamp }) {
                lastFix = GPSPoint(
                    t: loc.timestamp,
                    lat: loc.coordinate.latitude,
                    lon: loc.coordinate.longitude, speedKmh: 0)
            }
            checkVehicleSpeed(force: true)
            saveState()
            return
        }
        for loc in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            feed(loc)
        }
    }

    // MARK: 切段（手机 GPS + 车辆速度双条件）
    // 手机速度 >10km/h 进待确认，云端车速 >3km/h 才正式开段；
    // 云端查不到时手机持续移动满 3 分钟兜底开段（防漏记）；
    // 停车车速归零提前收段，手机静止满 5 分钟兜底收段；
    // 间隔 >10 分钟断段；精度 >50m 的点丢弃；不足 0.3km 的段丢弃。
    private func feed(_ loc: CLLocation) {
        guard loc.horizontalAccuracy >= 0,
              loc.horizontalAccuracy <= 50 else { return }
        var speed = loc.speed >= 0 ? loc.speed * 3.6 : 0
        // 速度字段偶尔无效/为 0（刚起步、信号弱），用相邻点位移
        // 兜底取大者，不然明明在开车却迟迟不开段
        if let prev = lastFix {
            let dt = loc.timestamp.timeIntervalSince(prev.t)
            if dt >= 2 {
                let d = loc.distance(from: CLLocation(
                    latitude: prev.lat, longitude: prev.lon))
                let derived = d / dt * 3.6
                if derived <= 200 { speed = max(speed, derived) }
            }
        }
        if speed > 200 { return }        // 漂移点
        // 电量只认 10 分钟内的云端值，太旧宁可留空不冒充
        let freshSoc = lastSocAt.map {
            loc.timestamp.timeIntervalSince($0) <= 600
        } == true ? lastSoc : nil
        let pt = GPSPoint(t: loc.timestamp,
                          lat: loc.coordinate.latitude,
                          lon: loc.coordinate.longitude,
                          speedKmh: speed, soc: freshSoc)
        if let prev = lastFix {
            if pt.t <= prev.t { return }
            if pt.t.timeIntervalSince(prev.t) > 600 {
                finishCurrent()          // 长间隔断段
                pending = []
            }
        }
        lastFix = pt
        if speed > 10 { phoneMovedSinceGPS = true }
        // 车在动开了 GPS、但手机一直没动（车被别人开走/手机没上车）：
        // 3 分钟后关 GPS 防空转，10 分钟内哨兵触发也不再开
        if !recording, !phoneMovedSinceGPS,
           let started = gpsStartedAt,
           pt.t.timeIntervalSince(started) >= 180 {
            gpsSuppressUntil = pt.t.addingTimeInterval(600)
            stopGPS()
            publishLive(); saveState()
            return
        }

        if recording {
            if speed >= 5 { lastMoving = pt.t }
            appendPoint(pt, to: &current)
            checkVehicleSpeed()          // 节流约 45 秒查一次车速
            if let lm = lastMoving,
               pt.t.timeIntervalSince(lm) >= 300 {
                finishCurrent()          // 静止满 5 分钟兜底收段
            }
        } else if speed > 10 {
            // 车速刚被否（自家车没动）：抑制期内不开新段，
            // 但继续查车速，真开自家车时 noteVehicleSpeed 解抑制
            if let until = suppressUntil, pt.t < until {
                checkVehicleSpeed()
                publishLive(); saveState()
                return
            }
            // 起步后长时间没再动过：旧的确认中轨迹作废重来
            if let last = pending.last,
               pt.t.timeIntervalSince(last.t) > 180 {
                pending = []
            }
            appendPoint(pt, to: &pending)
            checkVehicleSpeed()
            if let first = pending.first {
                let age = pt.t.timeIntervalSince(first.t)
                let vehicleMovingFresh = lastVehicleMovingAt
                    .map { pt.t.timeIntervalSince($0) <= 90 } ?? false
                let cloudBlind = lastVehicleSpeedAt
                    .map { pt.t.timeIntervalSince($0) > 300 } ?? true
                if vehicleMovingFresh,
                   age >= 20 || Self.distanceKm(pending) >= 0.15 {
                    // 双条件齐：手机在动 + 自家车速 >3，正式开段，
                    // 待确认期间的点全保留，不丢开头一段
                    promotePending(at: pt.t)
                } else if cloudBlind, age >= 180,
                          Self.distanceKm(pending) >= 0.8 {
                    // 云端 5 分钟没给过车速（没网/token 过期）：
                    // 兜底开段防漏记，之后车速回来再校正真伪
                    current = pending; pending = []
                    recording = true
                    vehicleConfirmed = false
                    lastMoving = pt.t
                } else if age > 360 {
                    pending = []         // 确认太久没结果，作废重来
                    stopGPS()            // 车速一直没确认，关 GPS 省电
                }
            }
        } else if speed < 5 {
            // 起步确认中途等个红灯不该清掉，3 分钟没动静才清
            if let last = pending.last,
               pt.t.timeIntervalSince(last.t) > 180 {
                pending = []
            }
        }
        publishLive()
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
        defer {
            current = []; recording = false; lastMoving = nil
            vehicleConfirmed = false
            publishLive()
        }
        guard current.count >= 2,
              let first = current.first, let last = current.last
        else { return }
        let km = Self.distanceKm(current)
        // 与估算行程同口径（>0.3km 就留）：短途试开也要能看到，
        // 1km 门槛会让人以为后台记录没生效
        guard km >= 0.3, last.t.timeIntervalSince(first.t) >= 45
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
                      lastMoving: lastMoving, lastFix: lastFix,
                      vehicleConfirmed: vehicleConfirmed,
                      lastVehicleMovingAt: lastVehicleMovingAt)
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
        vehicleConfirmed = s.vehicleConfirmed ?? false
        lastVehicleMovingAt = s.lastVehicleMovingAt
        recording = !current.isEmpty
        publishLive()
        // 上次记录已是 10 分钟前：该收尾的收尾，不挂着假行程
        if recording, let last = current.last,
           Date().timeIntervalSince(last.t) > 600 {
            finishCurrent()
            pending = []
            saveState()
        }
    }
}
