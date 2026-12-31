import SwiftUI
import CoreBluetooth
import CoreLocation
import UIKit
import UserNotifications

// MARK: - 靠近雷达（v1.5.99 试运行）
// 原理借鉴公开讨论的 BLE 广播测距思路，代码全部自写：
// 用信号强度 RSSI 粗估距离，中位数去野值 + EMA 平滑，
// 迟滞 + 连续帧去抖判定靠近/远离。
// v1.5.92 实机车旁未扫到：写死的 Service UUID 过滤可能把车辆
// 真广播挡在门外。v1.5.93 改为前台/标定页全扫描不过滤 UUID，
// 列出所有设备 RSSI，人站车旁点选哪台是车，之后按它判定；
// 没点选时只认目标 UUID。iOS 后台扫描系统强制要带 Service
// UUID 过滤才给回调/唤醒，后台仍带过滤（目标 UUID + 已选车辆
// 广播的 Service UUID），这是系统限制，如实降级。
// v1.5.94 实机：到车头自动解锁成功，但站着没拉车门约半分钟
// 车辆自己超时重锁，雷达判定一直是「已靠近」没有新的靠近事件，
// 加上 60 秒冷却，不会再解锁。改法：自动解锁后监测云端锁状态，
// 看到「已解锁→又上锁」且人仍靠近就再次解锁（最多 3 次），
// 触发冷却 60 秒缩到 20 秒。
// v1.5.97 实机误触发：隔 4 台车就解锁，截图实时 -98、平滑 -56
// （1 分钟前的残留值不衰减）、判定未靠近。根源平滑值过期不作废
// + 靠近阈值 -72 太松。改法：靠近阈值收紧 -65 且要连续新鲜帧，
// 样本间隔超 5 秒清窗口/平滑重新攒；超 10 秒没扫到平滑作废、
// 判定远离；解锁只认新鲜靠近事件（触发时最近扫到在 5 秒内且
// 平滑仍过 -65），残留状态不触发。
// v1.5.99 实机：站车尾充电口信号只有 -81、判定远，解锁后超时
// 重锁没补解锁（旧逻辑要求判定已靠近，车尾永远不满足）；左后门
// -61、车内 -54。改法：补解锁不看靠近判定，3 分钟内还新鲜扫到
// 车辆广播（-88 内）且云端重锁就补；靠近灵敏度三档可选默认中
// （-72，1.5.97 的 -65 在车尾太严，靠新鲜帧防残留误触发）；
// 距离档位文案按实测改，不再写「8 米外」误导（车尾就 -81）。
// 这不是蓝牙钥匙鉴权：不连车、不读钥匙材料，解锁仍走云端指令；
// iOS 后台扫描会被系统节流，触发可能延迟几秒到几十秒，如实降级。

/// 标定页全扫描看到的一台 BLE 设备（只读广播，不连接）
struct RadarDevice: Identifiable {
    let id: UUID
    var name: String
    var rssi: Int
    /// 最近 60 秒峰值信号（车广播稀疏时强帧一闪而过，
    /// 只看当前值容易错过，标定行同时显示峰值）
    var peakRSSI: Int
    var peakAt: Date
    var serviceUUIDs: [String]
    var manufacturerHex: String
    var connectable: Bool
    var lastSeen: Date
    /// 广播里带写死的目标 Service UUID
    var isTarget: Bool
}

enum ProximityPrefs {
    static var on: Bool {
        get { UserDefaults.standard.bool(forKey: "proximityRadarOn") }
        set { UserDefaults.standard.set(newValue, forKey: "proximityRadarOn") }
    }
    /// 靠近自动云端解锁（雷达降级：新装默认关，已设置过的不强改；关 = 只发通知一键解锁）
    static var autoUnlock: Bool {
        get { UserDefaults.standard.bool(forKey: "proximityAutoUnlock") }
        set { UserDefaults.standard.set(newValue, forKey: "proximityAutoUnlock") }
    }
    /// 远离时发通知提醒上锁（默认关）
    static var farNotify: Bool {
        get { UserDefaults.standard.bool(forKey: "proximityFarNotify") }
        set { UserDefaults.standard.set(newValue, forKey: "proximityFarNotify") }
    }
    /// 远离自动云端上锁（雷达降级：新装默认关，已设置过的不强改；关 = 只发通知，开启后走远直接上锁，
    /// 不用点通知，成功震动提示）
    static var autoLock: Bool {
        get { UserDefaults.standard.bool(forKey: "proximityAutoLock") }
        set { UserDefaults.standard.set(newValue, forKey: "proximityAutoLock") }
    }
    /// 手动上锁时间（软件/小组件/快捷指令/操作按钮锁的）：
    /// 范围内手动锁了就不许雷达补解锁打架，离开范围后清除
    static var manualLockAt: Date? {
        get { let t = UserDefaults.standard.double(forKey: "proximityManualLockAt"); return t > 0 ? Date(timeIntervalSince1970: t) : nil }
        set { if let newValue { UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: "proximityManualLockAt") } else { UserDefaults.standard.removeObject(forKey: "proximityManualLockAt") } }
    }
    /// 靠近解锁/远离上锁成功震动提示（默认开，口袋里不用掏手机看）
    static var vibrate: Bool {
        get { UserDefaults.standard.object(forKey: "proximityVibrate") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "proximityVibrate") }
    }
    /// 标定页人工点选的车辆设备（CBPeripheral identifier，存本机）
    static var vehicleID: String? {
        get { UserDefaults.standard.string(forKey: "proximityVehicleID") }
        set { UserDefaults.standard.set(newValue, forKey: "proximityVehicleID") }
    }
    static var vehicleName: String? {
        get { UserDefaults.standard.string(forKey: "proximityVehicleName") }
        set { UserDefaults.standard.set(newValue, forKey: "proximityVehicleName") }
    }
    /// 已选车辆广播的 Service UUID，后台过滤扫描要用
    /// 靠近灵敏度：0 近 -65 / 1 中 -72（默认）/ 2 远 -78，标定页可选记住
    static var sensitivity: Int {
        get {
            let v = UserDefaults.standard.object(forKey: "proximitySensitivity") as? Int
            return v ?? 1
        }
        set { UserDefaults.standard.set(newValue, forKey: "proximitySensitivity") }
    }
    /// 走近/离开阈值可调（借鉴车友版，默认沿用实测 -72/-82，
    /// 旧三档灵敏度首次升级时迁移为走近阈值）
    static var nearDBm: Int {
        get {
            if let v = UserDefaults.standard.object(forKey: "proximityNearDBm") as? Int { return v }
            switch sensitivity { case 0: return -65; case 2: return -78; default: return -72 }
        }
        set { UserDefaults.standard.set(newValue, forKey: "proximityNearDBm") }
    }
    static var farDBm: Int {
        get { UserDefaults.standard.object(forKey: "proximityFarDBm") as? Int ?? (nearDBm - 10) }
        set { UserDefaults.standard.set(newValue, forKey: "proximityFarDBm") }
    }
    /// 离开确认秒数：判定远离后等这么久才提醒上锁（0/3/5/10，默认 5）
    static var farConfirmSec: Int {
        get { UserDefaults.standard.object(forKey: "proximityFarConfirm") as? Int ?? 5 }
        set { UserDefaults.standard.set(newValue, forKey: "proximityFarConfirm") }
    }
    /// 动作冷却秒数：两次自动动作最小间隔（10/20/60/120，默认 20）
    static var cooldownSec: Int {
        get { UserDefaults.standard.object(forKey: "proximityCooldown") as? Int ?? 20 }
        set { UserDefaults.standard.set(newValue, forKey: "proximityCooldown") }
    }
    /// 省电抑制：时段内完全停扫（默认关，23:00→09:00，可跨午夜）
    static var powerSave: Bool {
        get { UserDefaults.standard.bool(forKey: "proximityPowerSave") }
        set { UserDefaults.standard.set(newValue, forKey: "proximityPowerSave") }
    }
    static var powerSaveStartMin: Int {
        get { UserDefaults.standard.object(forKey: "proximityPowerSaveStart") as? Int ?? 23 * 60 }
        set { UserDefaults.standard.set(newValue, forKey: "proximityPowerSaveStart") }
    }
    static var powerSaveEndMin: Int {
        get { UserDefaults.standard.object(forKey: "proximityPowerSaveEnd") as? Int ?? 9 * 60 }
        set { UserDefaults.standard.set(newValue, forKey: "proximityPowerSaveEnd") }
    }
    /// 现在是否在省电抑制时段内（起止相同视为不抑制）
    static var inPowerSaveNow: Bool {
        guard powerSave else { return false }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let a = powerSaveStartMin, b = powerSaveEndMin
        if a == b { return false }
        return a < b ? (now >= a && now < b) : (now >= a || now < b)
    }
    /// 已选车辆最后一次扫到的信号/时间（离远未扫到时置顶占位显示）
    static var vehicleLastRSSI: Int? {
        get { UserDefaults.standard.object(forKey: "proximityVehicleLastRSSI") as? Int }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: "proximityVehicleLastRSSI") }
            else { UserDefaults.standard.removeObject(forKey: "proximityVehicleLastRSSI") }
        }
    }
    static var vehicleLastSeen: Date? {
        get {
            let t = UserDefaults.standard.double(forKey: "proximityVehicleLastSeen")
            return t > 0 ? Date(timeIntervalSince1970: t) : nil
        }
        set {
            if let newValue { UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: "proximityVehicleLastSeen") }
            else { UserDefaults.standard.removeObject(forKey: "proximityVehicleLastSeen") }
        }
    }
    /// 已选车辆广播指纹：车辆蓝牙标识会轮换，只记 UUID 标签会消失，
    /// 靠名字/仅广播/服务/厂商数据重新认回同一台车
    static var vehicleConnectable: Bool? {
        get { UserDefaults.standard.object(forKey: "proximityVehicleConnectable") as? Bool }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: "proximityVehicleConnectable") }
            else { UserDefaults.standard.removeObject(forKey: "proximityVehicleConnectable") }
        }
    }
    static var vehicleManufacturer: String? {
        get { UserDefaults.standard.string(forKey: "proximityVehicleManufacturer") }
        set { UserDefaults.standard.set(newValue, forKey: "proximityVehicleManufacturer") }
    }
    static var vehicleServiceUUIDs: [String] {
        get { UserDefaults.standard.stringArray(forKey: "proximityVehicleServices") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "proximityVehicleServices") }
    }
}

final class ProximityRadar: NSObject, ObservableObject,
    CBCentralManagerDelegate, CLLocationManagerDelegate {
    static let shared = ProximityRadar()

    /// 车辆广播 Service UUID（公开嗅探确认的数字钥匙广播特征）
    static let serviceUUID = CBUUID(string: "0D0C0B0A-0908-0706-0504-030201001000")
    // 靠近门限三档（v1.5.99）：近 -65 / 中 -72（默认）/ 远 -78。
    // 1.5.97 的 -65 在车尾（实测 -81）永远判定不了靠近；隔 4 台车
    // 误触发的真根源是残留平滑值，已靠新鲜帧+过期作废防住，
    // 默认回到 -72，嫌灵敏/迟钝标定页自己切档。
    var nearThreshold: Double { Double(ProximityPrefs.nearDBm) }
    var farThreshold: Double { Double(min(ProximityPrefs.farDBm, ProximityPrefs.nearDBm - 3)) }
    private let staleAfter: TimeInterval = 10   // 超 10 秒没扫到 = 过期/远离
    private let freshGap: TimeInterval = 5      // 样本间隔超 5 秒不算连续帧
    private let framesNeeded = 3          // 远离：3 帧弱于离开线才判定
    private let nearFramesNeeded = 2      // 靠近：6 秒内 2 帧过靠近线（广播稀疏攒不够 3 帧）
    private var triggerCooldown: TimeInterval { TimeInterval(ProximityPrefs.cooldownSec) }

    @Published var bluetoothText = "蓝牙初始化中…"
    @Published var rawRSSI: Int?
    @Published var smoothRSSI: Double?
    @Published var isNear = false
    @Published var lastSeen: Date?
    @Published var locationText = "未确认"
    /// 信号曲线采样（平滑值，最近约 2 分钟，标定页画曲线用）
    @Published var signalSamples: [(Date, Double)] = []
    /// 省电抑制中（时段内停扫，标定页明示）
    @Published var powerSaveActive = false
    /// 上次自动动作（成功/失败/被挡原因），技术细节里显示，
    /// 实测时一眼能看出动作发没发、被什么挡住，不静默吞掉。
    @Published var lastAutoActionText = "暂无"
    /// 全扫描看到的全部设备，信号强的排前面（标定页找车辆广播用）。
    /// 发布节流：扫描回调只写内部缓存，最多每 0.5 秒发布一次，
    /// 附近几十台设备帧很密，每帧发布会让标定列表跳动重叠。
    @Published var devices: [RadarDevice] = []
    private var deviceCache: [UUID: RadarDevice] = [:]
    private var lastDevicesPublishAt: Date?
    /// 已点选车辆的设备 id / 名字（没选为 nil，只认目标 UUID）
    @Published var selectedID: UUID? =
        ProximityPrefs.vehicleID.flatMap { UUID(uuidString: $0) }
    @Published var selectedName: String? = ProximityPrefs.vehicleName
    /// 已选车辆最后信号（扫不到时置顶占位显示，不参与判定）
    @Published var lastVehicleRSSI: Int? = ProximityPrefs.vehicleLastRSSI
    @Published var lastVehicleSeen: Date? = ProximityPrefs.vehicleLastSeen
    private var lastVehiclePersistAt: Date?

    private var central: CBCentralManager?
    private let location = CLLocationManager()
    private var window: [Double] = []     // 最近样本，中位数去野值
    private var ema: Double?
    private var nearStreak = 0
    private var farStreak = 0
    // 最近 6 秒内过靠近线、3 秒内弱于离开线的帧时刻：
    // 广播稀疏时中间一帧落在迟滞区间不许把已攒的强帧清零
    // （车旁 -57 仍判定未靠近就是这么来的），按时间窗计数
    // 代替连续帧。靠近窗放宽到 6 秒/2 帧：实测 120 走回
    // 车旁 -64 平滑 -70 已过 -71 靠近线，3 秒 3 帧仍攒不够。
    private var nearFrameTimes: [Date] = []
    private var farFrameTimes: [Date] = []
    // 本次会话真扫到过已选车辆强信号（近过）：信号消失
    // 远离上锁的防误锁门槛，没近过（在家打开软件）不锁。
    private var wasNearThisSession = false
    // 远离动作已排队/已执行标记，防 stale 定时器每 2 秒重复触发
    private var farActionDone = false
    private var nearRetryTask: Task<Void, Never>?
    private var farRetryTask: Task<Void, Never>?
    private var lastTriggerAt: Date?
    private var previewing = false        // 标定页临时扫描（开关关着也能看）
    private var relockWatch: Task<Void, Never>?   // 解锁后监测车辆超时重锁
    private var relockUntil: Date?        // 范围保持截止（离开范围/手动锁即停，不再限 3 分钟）
    private var relockStartedAt: Date?    // 本次范围保持开始时间，手动锁在此之后算手动
    private var relockSawUnlocked = false // 亲眼看到已解锁后才认重锁
    private var relockCount = 0           // 已补解锁次数（最多 3 次）
    private var relockLastCheck: Date?    // 上次查锁状态时间（10 秒节流）
    private var relockChecking = false    // 正在查/补发，防重入
    private var staleTimer: Timer?
    private var farConfirmTask: Task<Void, Never>?  // 离开确认延时
    private var farConfirmPending = false  // 离开确认已排队，弱帧反复到达不许重置计时
    private var farBlockedRecorded = false // 本次信号消失被挡原因只记一次
    private var wasPowerSave = false
    // 打开软件/回前台后的第一次靠近只作基线，不自动解锁：
    // 几百米外在家打开软件曾误解锁（2026-12-30 实测），
    // 前台全扫描会扫到别家未命名仅广播设备，空特征认回+
    // 残留判定叠加就可能把路人设备当车。必须先判定一次
    // 远离、之后真走近，才允许自动动作。
    private var suppressNearActionUntilFar = false
    private var nearStreakStart: Date?   // 靠近须持续够久，防一闪而过的强帧
    private var weakCandidateID: UUID?   // 空特征认回候选，须持续扫到才认
    private var weakCandidateSince: Date?
    // 已选旧标识连续弱于离开线的起始时间：车辆广播标识
    // 几分钟就轮换，旧标识变弱（-90）后新标识强信号出现，
    // 旧逻辑只看旧标识永不解锁。旧标识弱/消失超 10 秒
    // 才允许空特征认回新标识，防新旧并存时误认路人设备。
    private var selectedWeakSince: Date?

    private override init() {
        super.init()
        location.delegate = self
        refreshLocationText()
        // 前台全扫描找车、后台带 UUID 过滤保唤醒，进出后台切换扫法
        NotificationCenter.default.addObserver(
            self, selector: #selector(appStateChanged),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appStateChanged),
            name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @objc private func appStateChanged(_ note: Notification) {
        guard ProximityPrefs.on || previewing else { return }
        if note.name == UIApplication.willEnterForegroundNotification {
            // 回前台先清残留判定：后台挂起期间定时器停摆，
            // 旧 isNear/平滑/连续帧都是过期状态，不许带进
            // 前台全扫描的新样本流；范围保持也停，防旧盯锁
            // 被前台扫到的别家设备帧触发补解锁。
            stopRelockWatch()
            resetSignal()
            suppressNearActionUntilFar = true
        }
        central?.stopScan()
        startScanIfReady()
    }

    /// 标定页点选哪台是车；再点同一台取消。选后判定只看它，
    /// 它的 Service UUID 也进后台过滤名单。
    func toggleSelect(_ device: RadarDevice) {
        if selectedID == device.id {
            clearSelection()
            return
        }
        selectedID = device.id; selectedName = device.name
        ProximityPrefs.vehicleID = device.id.uuidString
        ProximityPrefs.vehicleName = device.name
        ProximityPrefs.vehicleServiceUUIDs = device.serviceUUIDs
        ProximityPrefs.vehicleConnectable = device.connectable
        ProximityPrefs.vehicleManufacturer = device.manufacturerHex
        lastVehicleRSSI = device.rssi; lastVehicleSeen = device.lastSeen
        ProximityPrefs.vehicleLastRSSI = device.rssi
        ProximityPrefs.vehicleLastSeen = device.lastSeen
        resetSignal(keepDevices: true)
        selectedWeakSince = nil
        // 换选时按新车峰值评估近过没有：峰值过靠近线就算
        // 本次近过车，走远消失上锁不被防误锁挡住（刚换选
        // 判定还没切靠近时 wasNear 为 false 就是这么漏的）。
        wasNearThisSession = Double(device.peakRSSI) >= nearThreshold
            && Date().timeIntervalSince(device.peakAt) <= 60
        central?.stopScan()
        startScanIfReady()
    }

    /// 取消已选车辆（置顶占位行点按也走这里）
    func clearSelection() {
        selectedID = nil; selectedName = nil
        lastVehicleRSSI = nil; lastVehicleSeen = nil
        ProximityPrefs.vehicleID = nil
        ProximityPrefs.vehicleName = nil
        ProximityPrefs.vehicleServiceUUIDs = []
        ProximityPrefs.vehicleConnectable = nil
        ProximityPrefs.vehicleManufacturer = nil
        ProximityPrefs.vehicleLastRSSI = nil
        ProximityPrefs.vehicleLastSeen = nil
        resetSignal(keepDevices: true)
        selectedWeakSince = nil
        central?.stopScan()
        startScanIfReady()
    }

    // MARK: 启停

    /// 冷启动/被系统唤醒时恢复：开关开着才建蓝牙中心并扫描。
    /// 带 restore identifier，App 被系统回收后车辆广播出现可被拉起。
    func resume() {
        registerNotificationActions()
        // 用户主动打开软件（前台冷启动）：第一次靠近只作
        // 基线不自动解锁，打开软件本身不该把车解开；
        // 被车辆广播在后台拉起则不抑制，照常走近解锁。
        if UIApplication.shared.applicationState == .active {
            suppressNearActionUntilFar = true
        }
        guard ProximityPrefs.on else { return }
        ensureCentral()
        startScanIfReady()
        startStaleTimer()
    }

    func setEnabled(_ on: Bool) {
        ProximityPrefs.on = on
        if on {
            requestPermissions()
            ensureCentral()
            startScanIfReady()
            startStaleTimer()
        } else if !previewing {
            stopRelockWatch()
            central?.stopScan()
            staleTimer?.invalidate(); staleTimer = nil
            resetSignal()
        }
    }

    /// 标定页打开时临时扫描看实时信号，关页且开关没开就停。
    func beginPreview() {
        previewing = true
        ensureCentral()
        startScanIfReady()
        startStaleTimer()
    }

    func endPreview() {
        previewing = false
        if !ProximityPrefs.on {
            central?.stopScan()
            staleTimer?.invalidate(); staleTimer = nil
            resetSignal()
        }
    }

    private func ensureCentral() {
        guard central == nil else { return }
        central = CBCentralManager(
            delegate: self, queue: .main,
            options: [CBCentralManagerOptionRestoreIdentifierKey: "wcar-proximity-radar"])
    }

    private func startScanIfReady() {
        guard let central, central.state == .poweredOn else { return }
        // 省电抑制时段内完全停扫最省电，期间走近不自动解锁；
        // 标定页打开时放行，方便人站车旁看信号调阈值
        powerSaveActive = ProximityPrefs.inPowerSaveNow
        if powerSaveActive, !previewing {
            central.stopScan()
            return
        }
        // 前台/标定页全扫描不过滤 UUID：车辆广播到底带什么特征
        // 还没实证，过滤会把真广播挡在门外（1.5.92 车旁未扫到）。
        // 后台 iOS 强制带 Service UUID 过滤才给回调和唤醒，
        // 后台用目标 UUID + 已选车辆的 Service UUID 过滤；
        // 允许重复广播拿实时 RSSI，后台系统合并重复包是节流。
        let foreground = previewing
            || UIApplication.shared.applicationState == .active
        if foreground {
            central.scanForPeripherals(
                withServices: nil,
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        } else {
            var services = [Self.serviceUUID]
            for s in ProximityPrefs.vehicleServiceUUIDs {
                let u = CBUUID(string: s)
                if !services.contains(u) { services.append(u) }
            }
            central.scanForPeripherals(
                withServices: services,
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        }
    }

    private func resetSignal(keepDevices: Bool = false) {
        window.removeAll(); ema = nil
        nearStreak = 0; farStreak = 0; nearStreakStart = nil
        nearFrameTimes.removeAll(); farFrameTimes.removeAll()
        wasNearThisSession = false; farActionDone = false
        nearRetryTask?.cancel(); farRetryTask?.cancel()
        rawRSSI = nil; smoothRSSI = nil; isNear = false; lastSeen = nil
        signalSamples.removeAll(); farConfirmTask?.cancel()
        farConfirmPending = false; farBlockedRecorded = false
        weakCandidateID = nil; weakCandidateSince = nil
        if !keepDevices {
            deviceCache.removeAll()
            devices.removeAll()
            lastDevicesPublishAt = nil
        }
    }

    /// 把内部设备缓存节流发布到标定列表：清掉 30 秒没扫到的、
    /// 峰值超 60 秒的回落到当前值；排序按 5dB 分档+峰值+名字，
    /// 信号小幅抖动不换位，列表不再每帧跳动重叠。
    private func publishDevices(force: Bool = false) {
        let now = Date()
        if !force, let last = lastDevicesPublishAt,
           now.timeIntervalSince(last) < 0.5 { return }
        lastDevicesPublishAt = now
        let cutoff = now.addingTimeInterval(-30)
        deviceCache = deviceCache.filter { $0.value.lastSeen >= cutoff }
        devices = deviceCache.values.map { d in
            var d = d
            if now.timeIntervalSince(d.peakAt) > 60 {
                d.peakRSSI = d.rssi
                d.peakAt = d.lastSeen
            }
            return d
        }.sorted {
            let a = Int(floor(Double($0.rssi) / 5))
            let b = Int(floor(Double($1.rssi) / 5))
            if a != b { return a > b }
            if $0.peakRSSI != $1.peakRSSI { return $0.peakRSSI > $1.peakRSSI }
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    // MARK: 权限

    func requestPermissions() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { _, _ in }
        // 定位「始终」：保证后台判定/唤醒可靠；只申请权限不持续定位，不耗 GPS 电
        if location.authorizationStatus == .notDetermined
            || location.authorizationStatus == .authorizedWhenInUse {
            location.requestAlwaysAuthorization()
        }
        refreshLocationText()
    }

    private func refreshLocationText() {
        switch location.authorizationStatus {
        case .authorizedAlways: locationText = "始终允许"
        case .authorizedWhenInUse: locationText = "使用期间（建议改始终）"
        case .denied, .restricted: locationText = "已拒绝（去系统设置改）"
        case .notDetermined: locationText = "未申请"
        @unknown default: locationText = "未知"
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        refreshLocationText()
    }

    // MARK: 蓝牙回调

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: bluetoothText = "蓝牙已开启"
        case .poweredOff: bluetoothText = "蓝牙已关闭（雷达不工作）"
        case .unauthorized: bluetoothText = "蓝牙权限被拒（去系统设置改）"
        case .unsupported: bluetoothText = "此设备不支持蓝牙"
        default: bluetoothText = "蓝牙状态确认中…"
        }
        if central.state == .poweredOn, ProximityPrefs.on || previewing {
            startScanIfReady()
        }
    }

    func centralManager(_ central: CBCentralManager,
                        willRestoreState dict: [String: Any]) {
        // 被系统回收后因车辆广播拉起：恢复扫描即可，判定走正常样本流
        if ProximityPrefs.on { startScanIfReady() }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let value = RSSI.doubleValue
        guard value < 0, value > -127 else { return }   // 127 = 无效读数
        // 全扫描先记进设备列表（标定页找车辆广播），信号强排前面
        let svcUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey]
            as? [CBUUID])?.map { $0.uuidString } ?? []
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        var mfrHex = ""
        if let mfr = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data {
            mfrHex = mfr.prefix(16).map { String(format: "%02X", $0) }
                .joined(separator: " ")
            if mfr.count > 16 { mfrHex += " …" }
        }
        let now = Date()
        // 峰值保留 60 秒：稀疏强帧记下来，标定行显示当前+峰值
        var peakRSSI = RSSI.intValue
        var peakAt = now
        if let old = deviceCache[peripheral.identifier],
           now.timeIntervalSince(old.peakAt) <= 60,
           old.peakRSSI > peakRSSI {
            peakRSSI = old.peakRSSI
            peakAt = old.peakAt
        }
        let device = RadarDevice(
            id: peripheral.identifier,
            name: localName ?? peripheral.name ?? "未命名设备",
            rssi: RSSI.intValue,
            peakRSSI: peakRSSI,
            peakAt: peakAt,
            serviceUUIDs: svcUUIDs,
            manufacturerHex: mfrHex,
            connectable: (advertisementData[CBAdvertisementDataIsConnectable]
                as? NSNumber)?.boolValue ?? false,
            lastSeen: now,
            isTarget: svcUUIDs.contains {
                CBUUID(string: $0) == Self.serviceUUID
            })
        // 只写内部缓存，列表发布节流到 0.5 秒一次；
        // 下面已选车辆的判定路径仍按每帧实时处理，不节流。
        deviceCache[device.id] = device
        publishDevices()
        // 已选旧标识弱信号计时：连续弱于离开线超 10 秒，
        // 或超 10 秒没扫到，才算旧标识已轮换走。
        if let sel = selectedID, peripheral.identifier == sel {
            if value <= farThreshold {
                if selectedWeakSince == nil { selectedWeakSince = now }
            } else {
                selectedWeakSince = nil
            }
        }
        // 标识轮换认回：已选 UUID 没扫到、但广播特征对得上，
        // 就把新标识认作同一台车，标签/置顶不消失。
        // 有真特征（名字/服务/厂商数据）对上直接认；车广播常是
        // 未命名+仅广播+无服务无厂商数据的空特征，实测标识
        // 几分钟就轮换，旧标识变 -90、新标识 -62 却认不回，
        // 靠近永不解锁。空特征认回放宽为：旧标识弱/消失超
        // 10 秒 + 新候选峰值过靠近线 + 持续扫到 3 秒 + 同类
        // 最强（比第二名强 3dB 以上），且只在雷达页打开或
        // 后台走近时认；普通打开软件前台全扫描仍不认，
        // 基线抑制保留，守住在家误解锁。
        if let sel = selectedID, peripheral.identifier != sel,
           matchesSelectedFingerprint(device) {
            let namedVehicle = (ProximityPrefs.vehicleName.map {
                !$0.isEmpty && $0 != "未命名设备"
            } ?? false)
            // 空特征指已选车辆本身没特征；候选带服务/厂商
            // 数据的在指纹匹配处已被挡下，不走这条
            let weak = !namedVehicle
                && ProximityPrefs.vehicleServiceUUIDs.isEmpty
                && (ProximityPrefs.vehicleManufacturer ?? "").isEmpty
            var adopt = false
            if !weak {
                // 有真特征：旧标识没扫到才认，防新旧并存误认
                adopt = !(deviceCache[sel].map {
                    now.timeIntervalSince($0.lastSeen) < 10
                } ?? false)
            } else if previewing
                || UIApplication.shared.applicationState != .active {
                let oldGone = !(deviceCache[sel].map {
                    now.timeIntervalSince($0.lastSeen) < 10
                } ?? false)
                let oldWeakLong = selectedWeakSince.map {
                    now.timeIntervalSince($0) >= 10
                } ?? false
                // 同类第二名：未命名仅广播空特征、10 秒内扫到，
                // 按峰值比，候选须强 3dB 以上才是明显最强
                let peers = deviceCache.values.filter {
                    $0.id != device.id && $0.id != sel
                        && $0.name == device.name
                        && $0.connectable == device.connectable
                        && $0.serviceUUIDs.isEmpty
                        && $0.manufacturerHex.isEmpty
                        && now.timeIntervalSince($0.lastSeen) < 10
                }
                let strongest = peers.allSatisfy {
                    device.peakRSSI >= $0.peakRSSI + 3
                }
                if (oldGone || oldWeakLong),
                   Double(device.peakRSSI) >= nearThreshold,
                   now.timeIntervalSince(device.peakAt) <= 60,
                   strongest {
                    if weakCandidateID != peripheral.identifier {
                        weakCandidateID = peripheral.identifier
                        weakCandidateSince = now
                    } else if let since = weakCandidateSince,
                              now.timeIntervalSince(since) >= 3 {
                        adopt = true
                    }
                } else if weakCandidateID == peripheral.identifier {
                    weakCandidateID = nil; weakCandidateSince = nil
                }
            }
            if adopt {
                selectedID = peripheral.identifier
                selectedName = device.name
                ProximityPrefs.vehicleID = peripheral.identifier.uuidString
                ProximityPrefs.vehicleName = device.name
                ProximityPrefs.vehicleConnectable = device.connectable
                ProximityPrefs.vehicleServiceUUIDs = device.serviceUUIDs
                ProximityPrefs.vehicleManufacturer = device.manufacturerHex
                weakCandidateID = nil; weakCandidateSince = nil
                selectedWeakSince = nil
                if weak {
                    // 认回后清旧标识的弱信号平滑/帧计数，
                    // 立刻用新标识信号重新判定靠近；当前帧
                    // 随后走正常判定路径，强信号满足时间窗
                    // 即触发解锁（查云端/冷却重试都在原路径）。
                    window.removeAll(); ema = nil
                    nearFrameTimes.removeAll(); farFrameTimes.removeAll()
                    isNear = false
                    wasNearThisSession = true
                    farActionDone = false
                    recordAutoAction("标识轮换已认回新广播（旧标识弱/消失超10秒，新候选最强且持续3秒）")
                } else if Double(device.peakRSSI) >= nearThreshold {
                    wasNearThisSession = true
                }
            }
        }
        // 判定只认已点选车辆；没点选只认目标 UUID，不拿路人设备触发
        let isVehicle = selectedID != nil
            ? peripheral.identifier == selectedID
            : device.isTarget
        guard isVehicle else { return }
        if selectedID != nil {
            lastVehicleRSSI = RSSI.intValue; lastVehicleSeen = Date()
            // 落盘节流 10 秒，广播帧密不反复写 UserDefaults
            if lastVehiclePersistAt.map({ Date().timeIntervalSince($0) > 10 }) ?? true {
                lastVehiclePersistAt = Date()
                ProximityPrefs.vehicleLastRSSI = RSSI.intValue
                ProximityPrefs.vehicleLastSeen = lastVehicleSeen
            }
        }
        // 样本间隔太久：旧窗口/平滑是残留值，清掉重新攒，
        // 不让 1 分钟前的强信号混进现在的判定（v1.5.97 误触发根源）
        if let last = lastSeen, Date().timeIntervalSince(last) > freshGap {
            window.removeAll(); ema = nil; nearStreak = 0; farStreak = 0
            nearFrameTimes.removeAll(); farFrameTimes.removeAll()
        }
        lastSeen = Date()
        rawRSSI = RSSI.intValue
        // 中位数去野值（开门瞬间多径反射会打出假强信号）
        window.append(value)
        if window.count > 5 { window.removeFirst(window.count - 5) }
        let sorted = window.sorted()
        let median = sorted[sorted.count / 2]
        // EMA 平滑
        ema = ema.map { $0 * 0.6 + median * 0.4 } ?? median
        smoothRSSI = ema
        signalSamples.append((Date(), ema ?? median))
        let cutoff = Date().addingTimeInterval(-120)
        signalSamples.removeAll { $0.0 < cutoff }
        judge(ema ?? median, raw: value)
        // 盯重锁期间每次扫到车辆广播也顺带查锁状态：后台定时
        // 轮询会被系统挂起，蓝牙广播唤醒时查才靠谱（10 秒节流）
        if relockUntil != nil { Task { await self.checkRelock() } }
    }

    private func matchesSelectedFingerprint(_ d: RadarDevice) -> Bool {
        guard let name = ProximityPrefs.vehicleName else { return false }
        // 旧版本选的车没存指纹：未命名默认按仅广播空特征认回，认回后补存
        let conn = ProximityPrefs.vehicleConnectable ?? false
        guard d.name == name, d.connectable == conn else { return false }
        // 有真名字（蓝牙钥匙名）即强指纹：名字+可连接一致
        // 就认，不受空特征认回门槛限制（真车站车旁
        // 也可能只有 -79，标识轮换后旧门槛会把真车挡在外面，
        // 置顶行一直显示未扫到）。只留 -90 下限防极弱误认；
        // 靠近解锁仍须过靠近线判定，认回不等于解锁。
        if !name.isEmpty, name != "未命名设备" {
            return d.rssi >= -90
        }
        let svc = ProximityPrefs.vehicleServiceUUIDs
        let mfr = ProximityPrefs.vehicleManufacturer ?? ""
        if !svc.isEmpty || !mfr.isEmpty {
            return d.serviceUUIDs == svc && d.manufacturerHex == mfr
        }
        // 空特征（未命名仅广播）：这里只确认同类，
        // 认回门槛（旧标识弱/消失超 10 秒、峰值过靠近线、
        // 持续 3 秒、同类最强强 3dB、只在雷达页/后台）
        // 在调用处把关，普通打开软件前台不认回。
        return d.serviceUUIDs.isEmpty && d.manufacturerHex.isEmpty
    }

    // MARK: 靠近/远离判定（迟滞 + 去抖）

    private func judge(_ rssi: Double, raw: Double) {
        let now = Date()
        // 时间窗计数：最近 6 秒内原始或平滑过靠近线满 2 帧
        // 即靠近；或单帧原始强于靠近线 6dB 以上（如靠近线
        // -71 时扫到 -65）且新鲜即靠近。中间帧落在迟滞区间
        // 不清零（广播稀疏/EMA 滞后时帧数永远攒不够，
        // 实测 120 车旁 -64 平滑 -70 已过线仍判定未靠近）。
        // 防家里误解锁不靠帧数：靠基线抑制（打开软件第一次
        // 靠近不解锁）+ 认回保守 + onBecameNear 新鲜信号
        // 与原始过线把关，这几道都不放松。
        if raw >= nearThreshold || rssi >= nearThreshold {
            nearFrameTimes.append(now)
            wasNearThisSession = true
            farActionDone = false   // 又近了，下次离开重新允许远离动作
            farBlockedRecorded = false
        }
        if rssi <= farThreshold { farFrameTimes.append(now) }
        nearFrameTimes.removeAll { now.timeIntervalSince($0) > 6 }
        farFrameTimes.removeAll { now.timeIntervalSince($0) > 3 }
        nearStreak = nearFrameTimes.count
        farStreak = farFrameTimes.count
        let strongSingleFrame = raw >= nearThreshold + 6
        if !isNear, nearFrameTimes.count >= nearFramesNeeded || strongSingleFrame {
            isNear = true
            nearFrameTimes.removeAll(); farFrameTimes.removeAll()
            farConfirmTask?.cancel(); farConfirmPending = false   // 又走近了，取消离开确认
            onBecameNear()
        } else if farFrameTimes.count >= framesNeeded {
            let wasNear = isNear
            isNear = false
            nearFrameTimes.removeAll(); farFrameTimes.removeAll()
            // 判定远离 = 基线成立，之后真走近允许自动解锁
            suppressNearActionUntilFar = false
            if wasNear || wasNearThisSession { scheduleFar() }
        }
    }

    /// 超 10 秒扫不到广播 = 平滑过期作废 + 判定远离（走远后广播
    /// 自然消失，没有弱信号帧；残留平滑值不许再参与判定/显示）
    private func startStaleTimer() {
        staleTimer?.invalidate()
        staleTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            // 设备列表清掉 30 秒没再扫到的、峰值过期的回落，
            // 走远的设备自动消失好认车（发布仍走节流入口）
            self.publishDevices(force: true)
            // 省电抑制进出时段：进时段停扫，出时段恢复扫描
            let ps = ProximityPrefs.inPowerSaveNow
            if ps != self.wasPowerSave {
                self.wasPowerSave = ps
                self.powerSaveActive = ps
                if ps, !self.previewing { self.central?.stopScan() }
                else if ProximityPrefs.on || self.previewing { self.startScanIfReady() }
            }
            guard let last = self.lastSeen,
                  Date().timeIntervalSince(last) > self.staleAfter else { return }
            self.window.removeAll(); self.ema = nil
            self.nearStreak = 0; self.farStreak = 0
            self.rawRSSI = nil; self.smoothRSSI = nil
            // 信号消失 = 基线解除，之后走回车旁允许自动解锁
            self.suppressNearActionUntilFar = false
            self.nearFrameTimes.removeAll(); self.farFrameTimes.removeAll()
            // 远离不漏：不依赖 isNear 是否成立过（前台基线
            // 抑制时判定可能从未切靠近，走开信号消失旧逻辑
            // 直接漏上锁）。防在家误锁：本次会话真近过
            // （扫到强信号）才允许消失上锁，没近过不锁。
            if self.wasNearThisSession, !self.farActionDone {
                self.isNear = false
                self.scheduleFar()
            } else {
                self.isNear = false
                if !self.farBlockedRecorded {
                    self.farBlockedRecorded = true
                    self.recordAutoAction("远离上锁被挡：本次未扫到过强信号（防在家误锁）")
                }
            }
        }
    }

    private func cooldownOK() -> Bool {
        if let last = lastTriggerAt,
           Date().timeIntervalSince(last) < triggerCooldown { return false }
        lastTriggerAt = Date()
        return true
    }

    /// 冷却剩余秒数（0 = 可立即动作）：被冷却挡住的
    /// 靠近/远离动作排队到冷却结束重试，不直接丢弃。
    private func cooldownRemaining() -> TimeInterval {
        guard let last = lastTriggerAt else { return 0 }
        return max(0, triggerCooldown - Date().timeIntervalSince(last))
    }

    private func recordAutoAction(_ text: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        lastAutoActionText = "\(f.string(from: Date())) \(text)"
    }

    private func onBecameNear() {
        // 只认新鲜靠近事件：触发这一刻必须刚扫到（2 秒内）且
        // 原始信号仍过靠近门限，残留状态/过期平滑不许解锁
        guard let seen = lastSeen, Date().timeIntervalSince(seen) < 2,
              Double(rawRSSI ?? -999) >= nearThreshold else {
            recordAutoAction("靠近解锁被挡：信号不新鲜或原始信号未过靠近线")
            return
        }
        // 打开软件/回前台后的第一次靠近只作基线，不解锁不通知；
        // 信号消失或判定远离后基线解除（stale/judge 两处清）
        guard !suppressNearActionUntilFar else {
            recordAutoAction("靠近解锁被挡：打开软件后第一次靠近只作基线")
            return
        }
        guard ProximityPrefs.on else {
            recordAutoAction("靠近解锁被挡：靠近雷达开关未开")
            return
        }
        // 冷却挡住排队重试，不丢弃（判定靠近却没动作
        // 多半是被冷却或快照残留吞了）
        let wait = cooldownRemaining()
        if wait > 0 {
            recordAutoAction("靠近解锁冷却重试中（约 \(Int(wait.rounded())) 秒后）")
            nearRetryTask?.cancel()
            nearRetryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64((wait + 0.2) * 1_000_000_000))
                guard let self, !Task.isCancelled, self.isNear else { return }
                self.onBecameNear()
            }
            return
        }
        _ = cooldownOK()
        Task { await self.performNearAction() }
    }

    /// 靠近动作真执行：快照锁状态不可靠（门上按键/钥匙
    /// 手动锁后快照仍显示未锁，旧逻辑据此跳过解锁，
    /// 判定已靠近车却不解）。查云端真状态再决定：
    /// 真锁着必发解锁，真未锁不打扰，查不到按快照兜底。
    private func performNearAction() async {
        let cloudLocked = await ShortcutControl.queryLocked()
        if let cloudLocked {
            ShortcutControl.updateSnapshotLock(cloudLocked)
            if !cloudLocked {
                recordAutoAction("靠近未发解锁：云端显示已解锁")
                return
            }
        } else if CarSnapshot.load().locked == false {
            recordAutoAction("靠近未发解锁：云端查不到，快照显示已解锁")
            return
        }
        if ProximityPrefs.autoUnlock {
            do {
                _ = try await ShortcutControl.runLock(locked: false, manual: false)
                RadarHaptics.unlocked()
                recordAutoAction("靠近自动解锁成功")
                startRelockWatch()
            } catch {
                recordAutoAction("靠近自动解锁失败：\(error.localizedDescription)")
                notify(title: "靠近自动解锁没成功",
                       body: "\(error.localizedDescription)，点通知可再试解锁",
                       category: "WCAR_NEAR")
            }
        } else {
            recordAutoAction("已靠近车辆，已发提醒通知（自动解锁未开）")
            notify(title: "已靠近车辆",
                   body: "点「解锁」即可云端解锁，不用打开软件",
                   category: "WCAR_NEAR")
        }
    }

    /// 自动解锁后监测车辆超时重锁：解锁后盯 3 分钟，每 10 秒
    /// 查一次云端锁状态（前台定时查 + 后台靠车辆广播唤醒时查）。
    /// 必须先亲眼看到「已解锁」，之后再看到「又上锁」才再次解锁，
    /// 没看到解锁过不补发，避免首发还在执行时重复下发。
    /// v1.5.99：不看靠近判定——车尾信号 -81 判定永远是远，
    /// 只要 3 分钟内还新鲜扫得到车辆广播（-88 内、15 秒内扫到）
    /// 就说明人还在车边，云端重锁就补解锁；广播扫不到（真走远）
    /// 不补，盯到 3 分钟自动停。最多补 3 次，关开关立即停盯。
    func startRelockWatch() {
        // 范围保持（Yard 2026-12-30）：只要人还在信号范围内，
        // 哪怕没拉车门、车辆超时自己重锁，也立刻补解锁保持
        // 未锁，不限次数不限时长；离开范围才停并自动上锁。
        // 车内手动上锁不受影响（见 checkRelock 手动锁抑制）。
        relockUntil = Date().addingTimeInterval(86400)
        relockStartedAt = Date()
        relockSawUnlocked = false
        relockCount = 0
        relockLastCheck = nil
        relockWatch?.cancel()
        relockWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self, !Task.isCancelled else { return }
                if self.relockUntil == nil { return }
                await self.checkRelock()
            }
        }
    }

    private func stopRelockWatch() {
        relockWatch?.cancel(); relockWatch = nil
        relockUntil = nil
    }

    private func checkRelock() async {
        guard let until = relockUntil, Date() < until,
              !suppressNearActionUntilFar,
              ProximityPrefs.on, ProximityPrefs.autoUnlock,
              let seen = lastSeen,
              Date().timeIntervalSince(seen) < 15,
              Double(rawRSSI ?? -999) >= farThreshold else { return }
        // 手动上锁抑制：本次保持开始后人手动锁过（软件/小组件/
        // 快捷指令），雷达绝不补解锁跟人打架，停保持等离开范围
        if let manual = ProximityPrefs.manualLockAt,
           let started = relockStartedAt, manual > started {
            stopRelockWatch(); return
        }
        if let last = relockLastCheck,
           Date().timeIntervalSince(last) < 10 { return }
        guard !relockChecking else { return }
        relockChecking = true
        relockLastCheck = Date()
        defer { relockChecking = false }
        guard let locked = await ShortcutControl.queryLocked()
        else { return }   // 云端没拉到不猜，下一轮再查
        ShortcutControl.updateSnapshotLock(locked)
        if !locked { relockSawUnlocked = true; return }
        guard relockSawUnlocked else { return }
        // 人还站在车旁车却自己重锁了，再解锁一次
        // 车内手动锁（门上按键/钥匙，软件没记录）：信号强到
        // 车内水平（实测车内 -54，站车门边 -61）时上锁，
        // 按手动锁处理，不补解锁，免得坐车里锁了又被解开
        if (smoothRSSI ?? -999) >= -58 {
            stopRelockWatch(); return
        }
        relockSawUnlocked = false
        relockCount += 1
        do {
            // 范围内保持未锁：补解锁不震动不通知，不反复打扰
            _ = try await ShortcutControl.runLock(locked: false,
                                                  feedback: false, manual: false)
        } catch {
            // 上次指令还在确认中之类没发出去：恢复标记，
            // 下一轮看到仍上锁再试，不连发
            relockSawUnlocked = true
        }
    }

    /// 离开确认：判定远离后等设定秒数才提醒，期间又走近就取消，
    /// 避免信号抖一下就误报离开（借鉴车友版）
    private func scheduleFar() {
        guard !farActionDone else { return }
        // 已排队就不重置计时：走远后弱帧持续到达，每帧
        // 重排离开确认会让它永远等不到点（-88 还扫得到、
        // 判定未靠近却不自动上锁就是这么漏的）。
        guard !farConfirmPending else { return }
        let wait = ProximityPrefs.farConfirmSec
        if wait <= 0 { onBecameFar(); return }
        farConfirmPending = true
        farConfirmTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.farConfirmPending = false
            guard !self.isNear else { return }
            self.onBecameFar()
        }
    }

    private func onBecameFar() {
        guard !farActionDone else { return }
        // 离开范围：停范围保持、清手动锁抑制，下次走近重新解锁
        // （车外手动锁后走开再走回靠这里清抑制，不误伤；
        // 车内手动锁抑制只在范围内保持阶段生效）
        stopRelockWatch()
        ProximityPrefs.manualLockAt = nil
        guard ProximityPrefs.on,
              ProximityPrefs.autoLock || ProximityPrefs.farNotify else {
            recordAutoAction("远离上锁被挡：雷达或远离上锁/提醒开关未开")
            return
        }
        // 冷却挡住排队重试到冷却结束，不丢弃远离上锁
        let wait = cooldownRemaining()
        if wait > 0 {
            recordAutoAction("远离上锁冷却重试中（约 \(Int(wait.rounded())) 秒后）")
            farRetryTask?.cancel()
            farRetryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64((wait + 0.2) * 1_000_000_000))
                guard let self, !Task.isCancelled, !self.isNear else { return }
                self.onBecameFar()
            }
            return
        }
        _ = cooldownOK()
        farActionDone = true
        Task { await self.performFarAction() }
    }

    /// 远离动作真执行：同样查云端真状态，快照残留
    /// 显示已锁但车真未锁时不许漏上锁；真已锁不重复发。
    private func performFarAction() async {
        let cloudLocked = await ShortcutControl.queryLocked()
        if let cloudLocked {
            ShortcutControl.updateSnapshotLock(cloudLocked)
            if cloudLocked {
                recordAutoAction("远离未发上锁：云端显示已上锁")
                return
            }
        } else if CarSnapshot.load().locked == true {
            recordAutoAction("远离未发上锁：云端查不到，快照显示已上锁")
            return
        }
        if ProximityPrefs.autoLock {
            do {
                _ = try await ShortcutControl.runLock(locked: true, manual: false)
                RadarHaptics.locked()
                recordAutoAction("远离自动上锁成功")
            } catch {
                recordAutoAction("远离自动上锁失败：\(error.localizedDescription)")
                notify(title: "远离自动上锁没成功",
                       body: "\(error.localizedDescription)，点「上锁」再试",
                       category: "WCAR_FAR")
            }
        } else {
            recordAutoAction("已远离车辆，已发提醒通知（自动上锁未开）")
            notify(title: "已远离车辆",
                   body: "车可能还没上锁，点「上锁」确认",
                   category: "WCAR_FAR")
        }
    }

    // MARK: 通知（一键解锁/上锁动作）

    private func registerNotificationActions() {
        let unlock = UNNotificationAction(identifier: "WCAR_UNLOCK",
                                          title: "解锁", options: [])
        let lock = UNNotificationAction(identifier: "WCAR_LOCK",
                                        title: "上锁", options: [])
        let near = UNNotificationCategory(identifier: "WCAR_NEAR",
                                          actions: [unlock],
                                          intentIdentifiers: [], options: [])
        let far = UNNotificationCategory(identifier: "WCAR_FAR",
                                         actions: [lock],
                                         intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current()
            .setNotificationCategories([near, far])
    }

    private func notify(title: String, body: String, category: String) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        c.categoryIdentifier = category
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "proximity-\(Int(Date().timeIntervalSince1970))",
            content: c, trigger: nil))
    }

    // MARK: 距离档位（粗估，只作参考）

    var distanceTier: String {
        guard let r = smoothRSSI, let seen = lastSeen,
              Date().timeIntervalSince(seen) <= staleAfter
        else { return "未扫到车辆广播" }
        // 按实测：车内 -54、左后门 -61、车尾充电口 -81，
        // 信号强弱和实际距离不是一条线，别再标米数误导
        if r >= -60.0 { return "很强（车内/贴车）" }
        else if r >= -70.0 { return "强（车门旁）" }
        else if r >= -82.0 { return "弱（车尾或隔一台车）" }
        else { return "很弱（车尾或隔几台车）" }
    }
}

// MARK: - 通知动作处理（点通知里的解锁/上锁，不用打开软件）

final class RadarAppDelegate: NSObject, UIApplicationDelegate,
    UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions:
                        [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        ProximityRadar.shared.resume()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        if action == "WCAR_UNLOCK" || action == "WCAR_LOCK" {
            let locked = action == "WCAR_LOCK"
            Task {
                let ok = (try? await ShortcutControl.runLock(locked: locked)) != nil
                if ok { locked ? RadarHaptics.locked() : RadarHaptics.unlocked() }
                // 点通知解锁后同样盯超时重锁（只在自动解锁开着时补发）
                if ok, !locked, ProximityPrefs.autoUnlock {
                    ProximityRadar.shared.startRelockWatch()
                }
                completionHandler()
            }
        } else {
            completionHandler()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler:
                                    @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

/// 雷达震动提示：解锁两下轻震、上锁一下重震，口袋里靠手感分清
enum RadarHaptics {
    static func unlocked() {
        guard ProximityPrefs.vibrate else { return }
        DispatchQueue.main.async {
            let g = UIImpactFeedbackGenerator(style: .medium)
            g.prepare(); g.impactOccurred()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        }
    }
    static func locked() {
        guard ProximityPrefs.vibrate else { return }
        DispatchQueue.main.async {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            }
        }
    }
}

// MARK: - 靠近雷达设置 + 标定页

struct ProximityRadarPage: View {
    @ObservedObject private var radar = ProximityRadar.shared
    @AppStorage("proximityRadarOn") private var radarOn = false
    @AppStorage("proximityAutoUnlock") private var autoUnlock = false
    @AppStorage("proximityFarNotify") private var farNotify = false
    @AppStorage("proximityAutoLock") private var autoLock = false
    @AppStorage("proximityVibrate") private var vibrate = true
    @AppStorage("proximityNearDBm") private var nearDBm = -72
    @AppStorage("proximityFarDBm") private var farDBm = -82
    @AppStorage("proximityFarConfirm") private var farConfirm = 5
    @AppStorage("proximityCooldown") private var cooldown = 20
    @AppStorage("proximityPowerSave") private var powerSave = false
    @AppStorage("proximityPowerSaveStart") private var powerSaveStart = 23 * 60
    @AppStorage("proximityPowerSaveEnd") private var powerSaveEnd = 9 * 60
    @AppStorage("proximityRadarGuideSeenV1") private var radarGuideSeen = false
    @State private var showRadarGuide = false
    @State private var showTech = false
    // 判定调校默认折叠：设置完大概率不再动，别占页面（Yard 2026-12-31）
    @State private var showTuning = false
    @State private var showEnableConfirm = false
    @State private var showAutoConfirm = false
    @State private var showAutoLockConfirm = false
    @State private var showCancelSelectConfirm = false
    @State private var pendingDevice: RadarDevice?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                Text("靠近雷达").font(.title2.bold()).foregroundColor(Theme.ink)
                Text("补位实验功能：官方蓝牙钥匙是主力，靠近解锁、走远上锁先靠它。雷达只作走远提醒和补位，后台扫描车辆蓝牙广播估距离。靠近解锁受车辆信号标识轮换影响，不保证每次成功，不建议当主力用。不是官方蓝牙钥匙：不连车、不读钥匙，解锁仍走云端，车休眠时照样要等唤醒。")
                    .font(.footnote).foregroundColor(Theme.ink2)

                // 三步引导：第一次用照着做，不用研究（Yard 2026-12-30）
                VStack(alignment: .leading, spacing: 10) {
                    Text("第一次用，照这三步").font(.headline).foregroundColor(Theme.ink)
                    stepRow(1, "站到车旁选车", "站车旁点信号最强、写着「仅广播」的那台。不要选带名字「可连接」的，那是钥匙连接用的。找不到强仅广播时，先点一次解锁把车唤醒再看。", done: radar.selectedID != nil)
                    stepRow(2, "打开开关", "官方钥匙是主力，自动解锁和远离自动上锁默认关、不用开。想试走远提醒的，开「靠近雷达」和「远离提醒上锁」就行。", done: radarOn)
                    stepRow(3, "走开测提醒", "锁车走开十来米，看走远提醒到不到。靠近自动解锁是实验补位，受信号标识轮换影响，不保证每次成功。", done: false)
                    Button("重看设置指引") { showRadarGuide = true }
                        .font(.footnote).foregroundColor(Theme.mint)
                }.card()

                VStack(spacing: 0) {
                    switchRow(title: "靠近雷达",
                              note: radarOn ? "已开 · 后台扫描车辆广播" : "已关 · 默认关",
                              isOn: Binding(
                                get: { radarOn },
                                set: { on in
                                    if on { showEnableConfirm = true }
                                    else { radarOn = false; radar.setEnabled(false) }
                                }))
                    Divider().padding(.leading, 16)
                    switchRow(title: "靠近自动解锁",
                              note: autoUnlock ? "已开 · 实验补位，不保证每次成功" : "已关 · 默认关，官方钥匙是主力",
                              isOn: Binding(
                                get: { autoUnlock },
                                set: { on in
                                    if on { showAutoConfirm = true }
                                    else { autoUnlock = false }
                                }))
                        .disabled(!radarOn)
                        .opacity(radarOn ? 1 : 0.5)
                    Divider().padding(.leading, 16)
                    switchRow(title: "远离提醒上锁",
                              note: farNotify ? "已开 · 走远发通知点一下上锁" : "已关 · 走远不提醒",
                              isOn: $farNotify)
                        .disabled(!radarOn)
                        .opacity(radarOn ? 1 : 0.5)
                    Divider().padding(.leading, 16)
                    switchRow(title: "远离自动上锁",
                              note: autoLock ? "已开 · 离开范围直接上锁" : "已关 · 默认关，走远只提醒",
                              isOn: Binding(
                                get: { autoLock },
                                set: { on in
                                    if on { showAutoLockConfirm = true }
                                    else { autoLock = false }
                                }))
                        .disabled(!radarOn)
                        .opacity(radarOn ? 1 : 0.5)
                    Divider().padding(.leading, 16)
                    switchRow(title: "震动提示",
                              note: vibrate ? "已开 · 解锁震两下，上锁震一下重的" : "已关 · 解锁上锁不震动",
                              isOn: $vibrate)
                        .disabled(!radarOn)
                        .opacity(radarOn ? 1 : 0.5)
                }.card()

                // 判定调校：功能借鉴车友版的思路，排版按 W 自己的
                // 深浅卡片风格——信号走势打头、薄荷绿判定线、
                // 圆钮加减调线，不照抄对方的列表版式（Yard 2026-12-30）。
                VStack(alignment: .leading, spacing: 14) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            showTuning.toggle()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("判定调校").font(.headline).foregroundColor(Theme.ink)
                                Spacer()
                                Text(radar.isNear ? "已靠近" : "未靠近")
                                    .font(.caption.bold())
                                    .foregroundColor(radar.isNear ? Theme.mint : Theme.ink3)
                                Image(systemName: "chevron.down")
                                    .font(.caption.bold())
                                    .foregroundColor(Theme.ink3)
                                    .rotationEffect(.degrees(showTuning ? 180 : 0))
                            }
                            if !showTuning {
                                Text("靠近线 \(nearDBm) · 离开线 \(farDBm)，点开调信号判定和省电时段")
                                    .font(.caption).foregroundColor(Theme.ink3)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if showTuning {
                    signalCurve
                    thresholdRow(title: "靠近线", note: "信号强过这条线算走到车边",
                                 value: $nearDBm, range: -90...(-40), reset: -72)
                    thresholdRow(title: "离开线", note: "信号弱过这条线算已经走远",
                                 value: $farDBm, range: -95...(-45), reset: -82)
                    Text("实测参考：车内约 -54、左后门约 -61、车尾充电口约 -81。靠近线调太弱（比如 -85）隔几台车就会误解锁，调太强（比如 -55）站车门边都不解。离开线会自动保持比靠近线弱至少 3。")
                        .font(.caption2).foregroundColor(Theme.ink3)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("离开后再等").font(.body).foregroundColor(Theme.ink)
                        Picker("离开后再等", selection: $farConfirm) {
                            Text("0 秒").tag(0); Text("3 秒").tag(3)
                            Text("5 秒").tag(5); Text("10 秒").tag(10)
                        }.pickerStyle(.segmented)
                        Text("信号掉下去后等这么久才算离开，期间又走近就取消，防信号抖动误报。")
                            .font(.caption2).foregroundColor(Theme.ink3)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("两次动作间隔").font(.body).foregroundColor(Theme.ink)
                        Picker("两次动作间隔", selection: $cooldown) {
                            Text("10 秒").tag(10); Text("20 秒").tag(20)
                            Text("60 秒").tag(60); Text("120 秒").tag(120)
                        }.pickerStyle(.segmented)
                        Text("两次自动动作（解锁/上锁/远离提醒）的最小间隔，防站车边反复触发。")
                            .font(.caption2).foregroundColor(Theme.ink3)
                    }
                    Divider()
                    switchRow(title: "省电时段",
                              note: powerSave ? "已开 · 时段内完全停扫，最省电，期间走近不自动解锁" : "已关 · 全天扫描",
                              isOn: $powerSave)
                    if powerSave {
                        HStack {
                            Text("停扫时段").font(.body).foregroundColor(Theme.ink)
                            Spacer()
                            timePicker($powerSaveStart)
                            Text("→").foregroundColor(Theme.ink3)
                            timePicker($powerSaveEnd)
                        }
                        Text("可跨午夜，如 23:00 → 09:00；起止相同视为不抑制。时段内打开本页仍能看信号调阈值。\(radar.powerSaveActive ? "现在正处于停扫时段。" : "")")
                            .font(.caption2).foregroundColor(Theme.ink3)
                    }
                    }
                }.card()

                Text("标定（站到车旁看信号）").font(.headline).foregroundColor(Theme.ink)
                VStack(alignment: .leading, spacing: 10) {
                    DisclosureGroup(isExpanded: $showTech) {
                    VStack(alignment: .leading, spacing: 10) {
                    infoRow("蓝牙", radar.bluetoothText)
                    infoRow("定位权限", radar.locationText)
                    infoRow("实时信号 RSSI",
                            radar.rawRSSI.map { "\($0) dBm" } ?? "未扫到")
                    infoRow("平滑后 RSSI",
                            radar.smoothRSSI.map { String(format: "%.0f dBm", $0) } ?? "未扫到")
                    infoRow("距离档位", radar.distanceTier)
                    infoRow("当前判定", radar.isNear ? "已靠近" : "未靠近")
                    infoRow("上次自动动作", radar.lastAutoActionText)
                    infoRow("最后扫到",
                            radar.lastSeen.map {
                                let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
                                return f.string(from: $0)
                            } ?? "—")
                    Text("判定口径：最近 6 秒内有 2 次信号强于 \(Int(radar.nearThreshold)) dBm、或单次强出 6dB 以上，就算走到车边；信号弱于 \(Int(radar.farThreshold)) dBm 或 10 秒扫不到、再等离开确认秒数，算已经走远。打开软件后的第一次靠近只作基线不解锁，走远一次后回来才自动解锁，防在家误触发。实测参考：车内约 -54、左后门约 -61、车尾充电口约 -81，车尾信号天生弱，档位只是粗估。")
                        .font(.caption).foregroundColor(Theme.ink3)
                    }
                    } label: {
                        Text("技术细节（信号数值、判定口径）")
                            .font(.footnote.bold()).foregroundColor(Theme.ink)
                    }
                    Divider()
                    // 最强仅广播候选置顶：车广播稀疏时强帧一闪而过，
                    // 按最近 60 秒峰值把最像车的那台顶出来方便标定；
                    // 只提示不自动选，点它走现有确认框。
                    if radar.selectedID == nil {
                    Text("最强仅广播候选").font(.footnote.bold()).foregroundColor(Theme.ink)
                    if let candidate = strongestBroadcastCandidate {
                        Button { pendingDevice = candidate } label: {
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(candidate.name)
                                        .font(.footnote.weight(.medium))
                                        .foregroundColor(Theme.ink).lineLimit(1)
                                    Text("仅广播 · 点它选为车辆（会先确认）")
                                        .font(.caption2).foregroundColor(Theme.ink3)
                                }
                                Spacer()
                                VStack(spacing: 1) {
                                    Text("\(candidate.rssi)")
                                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                                        .foregroundColor(Double(candidate.peakRSSI) >= radar.nearThreshold ? Theme.mint : Theme.ink2)
                                    Text(candidate.peakRSSI > candidate.rssi
                                         ? "dBm · 峰值 \(candidate.peakRSSI)" : "dBm")
                                        .font(.caption2).foregroundColor(Theme.ink3)
                                }
                            }
                            .padding(.vertical, 8).padding(.horizontal, 10)
                            .background(Theme.tile)
                            .cornerRadius(10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("暂无仅广播候选。站到车旁等几秒；一直没有就先点一次解锁把车唤醒，再回来看候选。")
                            .font(.caption).foregroundColor(Theme.ink3)
                    }
                    }
                    // 已选车辆置顶锁定：不管信号多弱/扫没扫到都占第一行，
                    // 周围设备再多也不会把它挤到下面找不到（Yard 2026-12-30）
                    if radar.selectedID != nil {
                        Text("我的车辆（置顶 · 判定只看它）")
                            .font(.footnote.bold()).foregroundColor(Theme.ink)
                        if let pinned = pinnedVehicle {
                            deviceRow(pinned)
                        } else {
                            pinnedPlaceholderRow
                        }
                        Text("判定只看它。点置顶行会先问你是否取消标定，点下面别的设备会先问你是否换选，不会误触。")
                            .font(.caption).foregroundColor(Theme.ink3)
                    }
                    Text(radar.selectedID == nil
                         ? "附近全部蓝牙设备（\(radar.devices.count)）"
                         : "附近其他蓝牙设备（\(otherDevices.count)）")
                        .font(.footnote.bold()).foregroundColor(Theme.ink)
                    if radar.selectedID == nil {
                        Text("这一页是全扫描，不过滤。站到车旁选信号最强、写着「仅广播」的那台，走远就变弱或消失的就是车，点它选为车辆。不要选带名字「可连接」的，那是钥匙连接用的，连上就停广播，选了会显示未扫到。没选之前只认带「目标UUID」的设备判定。找不到强仅广播时，先点一次解锁把车唤醒再看候选。")
                            .font(.caption).foregroundColor(Theme.ink3)
                    }
                    if otherDevices.isEmpty {
                        Text(radar.selectedID == nil
                             ? "还没扫到任何设备。确认蓝牙开着、站在车旁等几秒；一直空着把这页截图发回来。"
                             : "附近没扫到其他设备。")
                            .font(.caption).foregroundColor(Theme.ink3)
                    } else {
                        ForEach(Array(otherDevices.prefix(30))) { device in
                            deviceRow(device)
                        }
                        if otherDevices.count > 30 {
                            Text("只显示信号最强的 30 台，30 秒没扫到的自动消失。")
                                .font(.caption2).foregroundColor(Theme.ink3)
                        }
                    }
                    Button("去系统设置改权限") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }.font(.footnote)
                }.card()
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear {
            // 旧三档灵敏度迁移：没存过阈值时按旧档位初始化显示
            if UserDefaults.standard.object(forKey: "proximityNearDBm") == nil {
                nearDBm = ProximityPrefs.nearDBm; farDBm = ProximityPrefs.farDBm
            }
            radar.beginPreview()
            if !radarGuideSeen { showRadarGuide = true }
        }
        .fullScreenCover(isPresented: $showRadarGuide) {
            RadarFirstGuideView(onFinish: {
                radarGuideSeen = true
                showRadarGuide = false
            }, enforceReadTime: !radarGuideSeen)
            .interactiveDismissDisabled()
        }
        .onDisappear { radar.endPreview() }
        .alert("开启靠近雷达", isPresented: $showEnableConfirm) {
            Button("取消", role: .cancel) {}
            Button("知道了，开启") { radarOn = true; radar.setEnabled(true) }
        } message: {
            Text("原理：软件在后台扫描车辆的蓝牙广播，用信号强弱粗估你和车的距离，判定靠近后发通知（或按你选的自动解锁）。\n\n需要的权限：蓝牙（扫描车辆广播）、定位「始终」（保证后台判定可靠，只申请权限不持续定位）、通知（靠近提醒和一键解锁）。\n\n耗电：后台蓝牙扫描由系统统一调度，耗电接近官方软件水平，但多少会多耗一点；不要上滑杀掉软件，杀了后台判定就停了。\n\n限制：官方蓝牙钥匙是主力，雷达只是走远提醒/补位实验。这不是官方蓝牙钥匙，解锁仍走云端，车休眠时要等唤醒；iOS 后台扫描会被系统节流，靠近判定可能延迟；车辆信号标识会轮换，靠近解锁不保证每次成功。默认关，自己决定开不开。")
        }
        .alert("取消标定？", isPresented: $showCancelSelectConfirm) {
            Button("不取消", role: .cancel) {}
            Button("取消标定", role: .destructive) { radar.clearSelection() }
        } message: {
            Text("取消后靠近判定不再认这台车，需要站到车旁重新选一次。确定取消吗？")
        }
        .alert(radar.selectedID == nil ? "选为我的车辆？" : "换选这台？",
               isPresented: Binding(get: { pendingDevice != nil },
                                    set: { if !$0 { pendingDevice = nil } })) {
            Button("取消", role: .cancel) { pendingDevice = nil }
            Button(radar.selectedID == nil ? "选为车辆" : "换选") {
                if let d = pendingDevice { radar.toggleSelect(d) }
                pendingDevice = nil
            }
        } message: {
            Text(radar.selectedID == nil
                 ? "把「\(pendingDevice?.name ?? "这台设备")」选为车辆后，靠近判定只看它的信号。站到车旁、信号最强再选。"
                 : "换选后判定改看「\(pendingDevice?.name ?? "这台设备")」，原来标定的车不再认。确定换吗？")
        }
        .alert("远离自动上锁", isPresented: $showAutoLockConfirm) {
            Button("取消", role: .cancel) {}
            Button("知道了，开启") { autoLock = true }
        } message: {
            Text("开启后，判定你走远就直接发云端上锁指令，不用点通知；上锁成功手机震一下重的，口袋里能感觉到。\n\n注意：信号判定是粗估，站在车尾、手机放口袋被身体挡住时信号会变弱，可能人还在车边就被判定走远把车锁上；车里有人、钥匙在车里时别开。判定走远后还会等你设的「离开后再等」秒数，期间走回车边就取消。")
        }
        .alert("靠近自动解锁", isPresented: $showAutoConfirm) {
            Button("取消", role: .cancel) {}
            Button("知道了，开启") { autoUnlock = true }
        } message: {
            Text("开启后，判定你靠近车辆就直接发云端解锁指令，不用点通知。\n\n风险：信号判定是粗估，隔墙、楼上楼下、车停在窗外都可能误判靠近，把车自动解锁；解锁后没人上车，车会一直保持解锁状态，直到你手动上锁或开远离提醒。\n\n实测靠近解锁受车辆信号标识轮换影响，不保证每次成功，官方钥匙正常就不建议开。")
        }
    }

    private func thresholdRow(title: String, note: String,
                              value: Binding<Int>, range: ClosedRange<Int>,
                              reset: Int) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title).font(.body).foregroundColor(Theme.ink)
                    if value.wrappedValue != reset {
                        Button("恢复默认") { value.wrappedValue = reset }
                            .font(.caption2).foregroundColor(Theme.mint)
                    }
                }
                Text(note).font(.caption2).foregroundColor(Theme.ink3)
            }
            Spacer()
            adjustButton("minus") {
                value.wrappedValue = max(range.lowerBound, value.wrappedValue - 1)
            }
            Text("\(value.wrappedValue)")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundColor(Theme.ink)
                .frame(width: 44)
            adjustButton("plus") {
                value.wrappedValue = min(range.upperBound, value.wrappedValue + 1)
            }
        }
    }

    private func adjustButton(_ symbol: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.bold()).foregroundColor(Theme.mint)
                .frame(width: 30, height: 30)
                .background(Theme.tile).cornerRadius(15)
        }.buttonStyle(.plain)
    }

    private func timePicker(_ minutes: Binding<Int>) -> some View {
        DatePicker("", selection: Binding(
            get: {
                Calendar.current.date(bySettingHour: minutes.wrappedValue / 60,
                                      minute: minutes.wrappedValue % 60,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }), displayedComponents: .hourAndMinute)
        .labelsHidden()
    }

    /// 信号曲线：最近 2 分钟平滑信号 + 走近/离开两条阈值线
    private var signalCurve: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("信号走势").font(.body).foregroundColor(Theme.ink)
                Spacer()
                if let smooth = radar.smoothRSSI {
                    Text(String(format: "%.0f", smooth))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.mint)
                    Text("dBm").font(.caption2).foregroundColor(Theme.ink3)
                } else {
                    Text("未扫到").font(.footnote).foregroundColor(Theme.ink3)
                }
            }
            Canvas { ctx, size in
                let top = -30.0, bottom = -100.0
                func y(_ v: Double) -> CGFloat {
                    CGFloat((top - v) / (top - bottom)) * size.height
                }
                for (v, color) in [(Double(nearDBm), Theme.mint),
                                   (Double(farDBm), Theme.ink3)] {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y(v)))
                    line.addLine(to: CGPoint(x: size.width, y: y(v)))
                    ctx.stroke(line, with: .color(color.opacity(0.6)),
                               style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                let samples = radar.signalSamples
                guard samples.count > 1, let first = samples.first?.0,
                      let last = samples.last?.0, last > first else { return }
                var path = Path()
                for (i, s) in samples.enumerated() {
                    let x = CGFloat(s.0.timeIntervalSince(first)
                                    / last.timeIntervalSince(first)) * size.width
                    let pt = CGPoint(x: x, y: y(min(max(s.1, bottom), top)))
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                ctx.stroke(path, with: .color(Theme.mint), lineWidth: 2)
            }
            .frame(height: 90)
            .background(Theme.tile).cornerRadius(10)
            HStack {
                Text("最近 2 分钟").font(.caption2).foregroundColor(Theme.mint)
                Spacer()
                Text("靠近线 \(nearDBm) · 离开线 \(farDBm)")
                    .font(.caption2).foregroundColor(Theme.ink3)
            }
            if radar.signalSamples.count <= 1 {
                Text("暂无信号（未扫到车辆 / 离得太远），站到车旁曲线就动起来。")
                    .font(.caption2).foregroundColor(Theme.ink3)
            }
        }
    }

    private func stepRow(_ n: Int, _ title: String, _ note: String, done: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(done ? "✓" : "\(n)")
                .font(.footnote.bold()).foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(done ? Theme.mint : Theme.ink3).cornerRadius(11)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundColor(Theme.ink)
                Text(note).font(.caption).foregroundColor(Theme.ink3)
            }
        }
    }

    private func switchRow(title: String, note: String,
                           isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundColor(Theme.ink)
                Text(note).font(.caption2).foregroundColor(Theme.ink3).lineLimit(1)
            }
            Spacer()
            Toggle("", isOn: isOn).labelsHidden().tint(Theme.mint)
                .toggleBounce(isOn.wrappedValue)
                .accessibilityLabel("\(title)开关")
        }.padding(.vertical, 10)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.footnote).foregroundColor(Theme.ink2)
            Spacer()
            Text(value).font(.footnote.bold()).foregroundColor(Theme.ink)
        }
    }

    /// 置顶的已选车辆：10 秒内新鲜扫到才显示实时行，
    /// 超过就走占位行（未扫到+最后信号），不拿旧信号冒充实时
    private var pinnedVehicle: RadarDevice? {
        guard let id = radar.selectedID,
              let d = radar.devices.first(where: { $0.id == id }),
              Date().timeIntervalSince(d.lastSeen) < 10 else { return nil }
        return d
    }

    /// 最强仅广播候选：仅广播设备里最近 60 秒峰值最强的那台
    /// （已选车辆不算候选），只提示不自动选中
    private var strongestBroadcastCandidate: RadarDevice? {
        radar.devices
            .filter { !$0.connectable && $0.id != radar.selectedID }
            .max {
                if $0.peakRSSI != $1.peakRSSI { return $0.peakRSSI < $1.peakRSSI }
                return $0.rssi < $1.rssi
            }
    }

    /// 除已选车辆外的其余设备（已选只在置顶出现，不重复）
    private var otherDevices: [RadarDevice] {
        radar.devices.filter { $0.id != radar.selectedID }
    }

    /// 已选车辆离远未扫到时的置顶占位行，点按先弹确认防误触
    private var pinnedPlaceholderRow: some View {
        Button { showCancelSelectConfirm = true } label: {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(radar.selectedName ?? "未命名设备")
                            .font(.footnote.weight(.medium))
                            .foregroundColor(Theme.ink).lineLimit(1)
                        Text("我的车辆").font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.mint).foregroundColor(.white)
                            .cornerRadius(7)
                    }
                    Text("未扫到 · 离车远或广播暂停，靠近会自动恢复实时信号")
                        .font(.caption2).foregroundColor(Theme.ink3)
                    if let seen = radar.lastVehicleSeen {
                        Text("最后扫到 \(seen, format: .dateTime.hour().minute().second())")
                            .font(.caption2).foregroundColor(Theme.ink3)
                    }
                }
                Spacer()
                VStack(spacing: 1) {
                    Text("未扫到")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundColor(Theme.ink3)
                    if let rssi = radar.lastVehicleRSSI {
                        Text("最后 \(rssi) dBm").font(.caption2).foregroundColor(Theme.ink3)
                    }
                }
            }
            .padding(.vertical, 8).padding(.horizontal, 10)
            .background(Theme.tile)
            .cornerRadius(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func deviceRow(_ device: RadarDevice) -> some View {
        let selected = radar.selectedID == device.id
        return Button {
            // 防误触：点已选先问是否取消标定，点其他先问是否换选
            if selected { showCancelSelectConfirm = true }
            else { pendingDevice = device }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(device.name)
                            .font(.footnote.weight(.medium))
                            .foregroundColor(Theme.ink).lineLimit(1)
                        if selected {
                            Text("我的车辆").font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Theme.mint).foregroundColor(.white)
                                .cornerRadius(7)
                        }
                        if device.isTarget {
                            Text("目标UUID").font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Theme.tile).foregroundColor(Theme.mint)
                                .cornerRadius(7)
                        }
                    }
                    if showTech && !device.serviceUUIDs.isEmpty {
                        Text("服务：\(device.serviceUUIDs.joined(separator: ", "))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if showTech && !device.manufacturerHex.isEmpty {
                        Text("厂商数据：\(device.manufacturerHex)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(Theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(device.connectable ? "可连接" : "仅广播")
                        .font(.caption2).foregroundColor(Theme.ink3)
                }
                Spacer()
                VStack(spacing: 1) {
                    Text("\(device.rssi)")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundColor(Double(device.rssi) >= radar.nearThreshold ? Theme.mint : Theme.ink2)
                    Text(device.peakRSSI > device.rssi
                         ? "dBm · 峰值 \(device.peakRSSI)" : "dBm")
                        .font(.caption2).foregroundColor(Theme.ink3)
                }
            }
            .padding(.vertical, 8).padding(.horizontal, 10)
            .background(selected ? Theme.tile : Color.clear)
            .cornerRadius(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
