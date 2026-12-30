import Foundation
import UIKit
import WidgetKit

@MainActor
final class AppState: ObservableObject {
    enum Phase {
        case loggedOut          // 未登录
        case needAuthSms        // 主登录完成，待车况授权短信
        case ready              // 可查车况/控车
    }

    @Published var phase: Phase = .loggedOut
    @Published var busy = false
    @Published var statusText = ""       // 当前步骤，界面常显
    @Published var errorText = ""        // 错误原文，界面常显，不吞
    /// 登录/授权卡内错误：常显不自动消失，下次操作才清（v1.5.79）。
    /// 以前登录错误只在顶部横幅闪 5 秒，点登录像没反应。
    @Published var loginErrorText = ""
    /// 登录/授权分步状态（正在登录/取车辆信息…），显示在卡内按钮下方
    @Published var loginStepText = ""
    @Published var car: CarState?
    @Published var phone = Prefs.phone
    @Published var acTemp = Prefs.acTemp {
        didSet { Prefs.acTemp = acTemp }
    }
    /// 云端设定温度带 .5（S48 半度）：显示 27.5，指令仍整数下发；
    /// 本机齿轮调温后清掉，以本机整数值为准。
    @Published var acTempHalf = false
    /// 舒适档位：先用本机持久化的下发值显示，刷新解析到车辆真值时覆盖。
    /// 以前档位是空调页本地 @State 默认关，重开软件/切页就假显示关。
    @Published var wheelHeatLevel = Prefs.comfortLevel("wheelHeat") {
        didSet { Prefs.setComfortLevel("wheelHeat", wheelHeatLevel) }
    }
    @Published var seatHeatDriver = Prefs.comfortLevel("seatHeatDriver") {
        didSet { Prefs.setComfortLevel("seatHeatDriver", seatHeatDriver) }
    }
    @Published var seatHeatPassenger = Prefs.comfortLevel("seatHeatPassenger") {
        didSet { Prefs.setComfortLevel("seatHeatPassenger", seatHeatPassenger) }
    }
    @Published var seatVentDriver = Prefs.comfortLevel("seatVentDriver") {
        didSet { Prefs.setComfortLevel("seatVentDriver", seatVentDriver) }
    }
    @Published var seatVentPassenger = Prefs.comfortLevel("seatVentPassenger") {
        didSet { Prefs.setComfortLevel("seatVentPassenger", seatVentPassenger) }
    }

    /// 刷新后把车辆上报的空调/座椅/方向盘真值同步到界面；
    /// 未上报的项（nil）保留本机下发值，不假装关。
    private func syncComfort(from state: CarState) {
        if let t = state.acSetTemp {
            acTemp = min(max(Int(t), 16), 32)
            acTempHalf = t - Double(Int(t)) >= 0.4
        }
        // 舒适指令在途（含失败回滚瞬间）不让刷新覆盖档位
        guard comfortInFlight == 0 else { return }
        // S84 只报方向盘加热开关：云端开时至少 1 档，本机下发更高档保留
        if let v = state.wheelHeatLevel {
            wheelHeatLevel = v == 0 ? 0 : max(wheelHeatLevel, v)
        }
        if let v = state.seatHeatDriver { seatHeatDriver = v }
        if let v = state.seatHeatPassenger { seatHeatPassenger = v }
        if let v = state.seatVentDriver { seatVentDriver = v }
        if let v = state.seatVentPassenger { seatVentPassenger = v }
        // 座椅档位云端 S49-S52、方向盘开关 S84 已探针实证同步（v1.5.58）；
        // 云端有值时以下面清档逻辑不覆盖真值。
        // v1.5.46 修：旧判定「行驶/里程增加就清档」会在开车时把真开着
        // 的档位刷成关（Yard 2026-12-22 实机）。改锁车下电一轮才清：
        // 刷新见解锁记一笔，之后见锁车且车速为 0，判定这一轮用车结束、
        // 舒适功能已随下电关闭，清档防假显；行驶中永不清。
        if state.locked == false {
            UserDefaults.standard.set(true, forKey: "comfortSawUnlocked")
        } else if state.locked == true,
                  UserDefaults.standard.bool(forKey: "comfortSawUnlocked"),
                  (state.speedKmh ?? 0) == 0,
                  state.seatHeatDriver == nil && state.seatHeatPassenger == nil
                    && state.seatVentDriver == nil && state.seatVentPassenger == nil
                    && state.wheelHeatLevel == nil {
            wheelHeatLevel = 0; seatHeatDriver = 0; seatHeatPassenger = 0
            seatVentDriver = 0; seatVentPassenger = 0
            UserDefaults.standard.set(false, forKey: "comfortSawUnlocked")
        }
    }

    private var pendingUserIds: [String] = []
    /// 充电功率曲线采样点（充电页画图）
    @Published var chargeSamples: [ChargeSample] = ChargeCurveStore.load()
    /// 小组件同步诊断（更多→小组件状态页常显，不吞）
    @Published var widgetSyncText = "尚未同步"
    /// 最近一次成功刷新车况的本地时间（与车辆数据时间区分显示）
    @Published var lastRefreshAt: Date?
    /// 手动点刷新进行中（按钮转圈明示，区别于静默轮询）
    @Published var manualRefreshing = false
    /// 手动刷新结果文案+时间：成功但车辆上报仍旧时明示原因，不假装变绿
    @Published var manualRefreshNote = ""
    @Published var manualRefreshNoteAt: Date?
    /// 最近一次刷新是否失败（成功即清）。锁状态简化（v1.4.7 Yard 定）：
    /// 刷新成功就信任云端最后一次上报的锁状态——车停着休眠本来就
    /// 长时间不上报，上报时间旧不等于状态不对，以前超过 3 分钟就标
    /// 橙点「待确认」、点锁还要多选一次，越看越混乱。
    @Published var lastRefreshFailed = false
    /// 锁状态是否需要提示确认：只有真异常才算——没锁状态数据、
    /// 最近一次刷新失败、或状态自相矛盾（显示已锁但车门/后备箱开着）。
    /// 上报时间新旧不再参与判断。
    var lockStateStale: Bool {
        guard let car, let locked = car.locked else { return true }
        if lastRefreshFailed { return true }
        if locked && (car.doorOpen.contains(true)
                      || car.trunkOpenCloud == true) { return true }
        return false
    }
    /// 车辆数据上报时间文案（主页如实显示数据新旧）
    var vehicleReportedText: String? {
        guard let at = car?.reportedAt else { return nil }
        let fmt = DateFormatter(); fmt.dateFormat = "HH:mm"
        return fmt.string(from: at)
    }
    /// 原始状态码全量探取结果（校准座椅/方向盘同步用，原始码页手动触发）
    @Published var rawProbeText = ""
    @Published var rawProbing = false
    /// 空调页舒适卡内执行结果（顶部状态行在空调页容易被忽略，
    /// 方向盘/座椅下发结果必须在卡里看得见）
    @Published var comfortStatusText = ""
    @Published var comfortStatusIsError = false
    /// 空调指令回执成功但车况回读仍报相反状态时的如实提示（空调页显示）
    @Published var acReadbackText = ""
    /// 最近一次回执确认的空调开关（10 分钟内与云端回读对照）
    private var lastConfirmedAc: (value: Bool, at: Date)?
    /// 舒适指令在途计数：期间刷新不得用具名字段覆盖乐观/回滚档位
    private var comfortInFlight = 0
    @Published var trunkOpen: Bool? = CarSnapshot.load().trunkOpen   // 后备箱状态（云端 S39 优先，无上报时靠下发/快照）
    @Published var immersive3D = false   // 3D看车整页沉浸时藏顶部状态行
    /// 反馈改在页面底部显示的页面计数（主页/空调页，Yard 2026-12-20）：
    /// 这两页藏顶部反馈条，避免空调页上下重复、主页顶部遮标题；
    /// 计数而非布尔，进子页时新旧页 appear/disappear 顺序不定也不误藏。
    @Published var bottomFeedbackCount = 0
    var feedbackAtBottom: Bool { bottomFeedbackCount > 0 }
    @Published var acLiveError = ""      // 空调页实时刷新失败小字提示
    /// 行车数据本地推算（估算）：本次行程 / 自充电后，云端不下发
    @Published var tripCurrent: TripEstimate?
    @Published var tripSinceCharge: TripEstimate?
    @Published var tripHasChargeRecord = false
    private var refreshing = false
    private var statusHideTask: Task<Void, Never>?
    /// 刚下发控车指令的短期保护：key=lock/ac/window/trunk。
    /// 云端车况上报慢半拍，保护期内刷新/空调轮询拿到的旧值
    /// 不得覆盖界面与小组件的下发值（实测：软件解锁后退回主页，
    /// 小组件还显示上锁）。真值追上（且已过最初几秒）或 90 秒
    /// 过期后恢复以真值为准；下发失败立即清保护并回滚。
    private struct ControlGuard { var value: Bool; var until: Date; var matches = 0 }
    private var controlGuards: [String: ControlGuard] = [:]
    /// 充电上限下发保护：云端 S47 上报慢半拍，充电页 5 秒刷新
    /// 不得把刚设的上限打回旧值；云端追上或 90 秒后以真值为准。
    private var chargeLimitGuard: (value: Int, setAt: Date, until: Date)?
    /// 小组件 reload 节流：WidgetKit 有系统预算，以前每次同步都
    /// reloadAllTimelines、空调页每 5 秒轮询也 reload，预算耗尽后
    /// 退回主页系统不再及时刷新。重要变化立即 reload，普通变化合并延迟。
    private var lastWidgetReloadAt: Date?
    private var pendingWidgetReloadTask: Task<Void, Never>?
    /// App Group 探针结果缓存：探针每次写共享区，不能每次同步都写
    private var cachedGroupWritable: Bool?

    /// 刷新成功提示只显示 3 秒就消失（非静默手动刷新），
    /// 不常显在顶部——从 3D 页返回时不再弹旧提示显得动画不流畅。
    func showTransientStatus(_ text: String) {
        statusText = text
        statusHideTask?.cancel()
        statusHideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            if self?.statusText == text { self?.statusText = "" }
        }
    }
    /// 冷启动静默刷新只做一次；之后主页停留期间每5秒实时轮询
    private var didColdStartRefresh = false

    init() {
        // 把 token/VIN 同步进 App Group 共享区，小组件才能直接控车
        _ = Keychain.get("mainToken"); _ = Keychain.get("tspToken")
        _ = Keychain.get("refreshToken"); _ = Prefs.vin; _ = Prefs.deviceId
        if !Keychain.get("mainToken").isEmpty && !Prefs.vin.isEmpty {
            phase = Keychain.get("tspToken").isEmpty ? .needAuthSms : .ready
        }
        // 本地缓存车况先显示（打开即有数据，不等网络），刷新回来再覆盖
        if phase == .ready,
           let d = UserDefaults.standard.data(forKey: "carStateCache"),
           let cached = try? JSONDecoder().decode(CarState.self, from: d) {
            car = cached
            syncComfort(from: cached)
            let est = TripStore.estimates(car: cached)
            tripCurrent = est.current
            tripSinceCharge = est.sinceCharge
            tripHasChargeRecord = est.hasCharge
        }
        // 预热连接：点开关锁时省掉握手
        ArcApi.prewarm()
        syncWidgetSnapshot(car: nil)
    }

    /// 冷启动静默刷新一次（不弹顶部提示）：后台被清、重新进入
    /// 软件时先拉一次最新车况并立即同步小组件；之后主页停留期间
    /// 每5秒实时轮询（VehiclePage），切走/切后台停。
    func refreshOnColdStart() async {
        guard !didColdStartRefresh else { return }
        didColdStartRefresh = true
        await refresh(silent: true, quietFail: true, manual: true)
        preWakeIfNeeded()
    }

    /// 预唤醒（v1.5.54，默认关，「更多→设置」开关）：锁车休眠后
    /// TBOX 短信唤醒最长约 10 秒，正式指令要等它醒。开启后冷启动/
    /// 回前台刷新确认云端已锁时，静默重发一次锁车（已锁再锁无状态
    /// 变化）把车提前唤醒，用户随后点解锁/开空调不用再等唤醒。
    /// 安全口径：已解锁、状态不明/矛盾、刷新失败、行驶中绝不发，
    /// 防误锁；同次前台只发一次；不弹提示、不改锁状态显示、不震动；
    /// 失败静默（正式指令照常走原唤醒路径）。代价：每次打开多一次
    /// 指令、多耗一点 12V 电瓶。
    private var preWakeDoneThisForeground = false
    /// 本次前台已手动控车：预唤醒不再发，防锁车指令排到手动解锁之后反锁
    private var manualOperatedThisForeground = false
    func noteWentBackground() {
        preWakeDoneThisForeground = false
        manualOperatedThisForeground = false
    }
    private func preWakeIfNeeded() {
        guard UserDefaults.standard.bool(forKey: "preWakeOnOpen"),
              !preWakeDoneThisForeground, !manualOperatedThisForeground,
              phase == .ready, LicenseCore.isAuthorized,
              !lastRefreshFailed, !lockStateStale,
              car?.locked == true,
              (car?.speedKmh ?? 0) == 0 else { return }
        preWakeDoneThisForeground = true
        Task {
            // 低优先只下发不等回执（v1.5.63）：旧版等回执轮询最长
            // 30 秒抢连接，手动点解锁还要排在预唤醒下发后面等。
            // 现在手动一来排队中的预唤醒直接放弃、手动插队；
            // 预唤醒下发 2.5 秒超时放弃。唤醒靠指令本身走短信
            // 通道，下发即生效，不需要等终态回执。
            do {
                _ = try await ArcApi.operate(.lock(true), vin: Prefs.vin,
                                              waitReceipt: false,
                                              isPreWake: true) { _ in }
                UserDefaults.standard.set(0, forKey: "preWakeFailCount")
            } catch {
                // 手动抑制/插队取消不算失败；真失败计数，连续 3 次
                // 自动关预唤醒并提示一次，不再全吞装作没事（v1.5.79）。
                if Self.isCancellation(error) { return }
                let n = UserDefaults.standard.integer(forKey: "preWakeFailCount") + 1
                UserDefaults.standard.set(n, forKey: "preWakeFailCount")
                if n >= 3 {
                    UserDefaults.standard.set(false, forKey: "preWakeOnOpen")
                    UserDefaults.standard.set(0, forKey: "preWakeFailCount")
                    showTransientStatus("预唤醒连续失败，已自动关闭。控车登录可能过期了，控不了车请退出重新登录")
                }
            }
        }
    }

    /// 每次从后台切回前台自动刷新一次（v1.4.5 Yard 要求）：
    /// 以前回前台只预热连接、不刷车况，停在更多页/子页回来
    /// 看到的还是切走前的数据。口径与冷启动一致：静默不弹
    /// 提示、manual 真值覆盖锁车保护、刷完立即同步小组件
    /// （refresh 内 reloadNow）。已有刷新在途时等它结束再真
    /// 拉一次，不被 performRefresh 的在途保护吞掉。
    func refreshOnForeground() async {
        var waited = 0
        while refreshing && waited < 50 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }
        await refresh(silent: true, quietFail: true, manual: true)
        preWakeIfNeeded()
    }

    // MARK: 小组件同步（节流 + 控车保护）

    /// 指令对应的小组件钮 key（与小组件视图 buttonKeys 一致）
    private func widgetButtonKey(_ control: ArcApi.Control) -> String? {
        switch control {
        case .lock: return "lock"
        case .ac: return "ac"
        case .window: return "window"
        case .trunk: return "trunk"
        case .find: return "find"
        case .seatHeat, .seatVent, .wheelHeat, .frontDefrost, .rearDefrost, .chargeLimit: return nil
        }
    }

    /// 把快照里（小组件下发的）保护并进本机保护表，取到期更晚的一份
    private func importControlGuards(from snap: CarSnapshot) {
        guard let values = snap.controlGuardValues,
              let untils = snap.controlGuardUntil else { return }
        for (key, value) in values {
            guard let until = untils[key], until > Date() else { continue }
            if let mine = controlGuards[key], mine.until >= until { continue }
            controlGuards[key] = ControlGuard(value: value, until: until)
        }
    }

    /// 把本机保护表写回快照（过期项清掉）
    private func exportControlGuards(to snap: inout CarSnapshot) {
        let now = Date()
        controlGuards = controlGuards.filter { $0.value.until > now }
        snap.controlGuardValues = controlGuards.isEmpty
            ? nil : controlGuards.mapValues { $0.value }
        snap.controlGuardUntil = controlGuards.isEmpty
            ? nil : controlGuards.mapValues {
                Date(timeIntervalSince1970: floor($0.until.timeIntervalSince1970))
            }
    }

    /// 刷新拿到的车况先过保护：保护期内旧值不覆盖下发值。
    /// 真值已追上下发值且下发超过 15 秒，认为云端已稳定，提前解除保护，
    /// 之后车机手动改状态能正常同步进来。
    /// 解除保护必须同步清掉快照里的保护表：只清内存的话，
    /// widgetSnapshot 又会把旧保护导入回来，小组件继续被旧值挡住
    /// （实测：软件解锁、上车后车内手动锁车，软件刷新已显示锁车，
    /// 小组件始终慢一拍显示未锁）。
    private func clearControlGuard(_ key: String) {
        controlGuards.removeValue(forKey: key)
        var stored = CarSnapshot.load()
        stored.controlGuardValues?.removeValue(forKey: key)
        stored.controlGuardUntil?.removeValue(forKey: key)
        if stored.controlGuardValues?.isEmpty == true {
            stored.controlGuardValues = nil
            stored.controlGuardUntil = nil
        }
        stored.save()
    }

    private func applyControlGuards(to state: inout CarState,
                                    manual: Bool = false) {
        importControlGuards(from: CarSnapshot.load())
        let now = Date()
        func guardValue(_ key: String, cloud: Bool?) -> Bool? {
            guard let g = controlGuards[key] else { return cloud }
            if g.until <= now {
                clearControlGuard(key)
                return cloud
            }
            // 手动刷新是用户明确要看真值：保护已过最初 15 秒
            // （保护共 90 秒，剩余 ≤75 秒）且云端与下发值相反时，
            // 判定为车内/钥匙手动改了状态、或指令其实被车拒绝，
            // 以云端为准并解除保护，随后 syncWidgetSnapshot 立即
            // 把真值同步给小组件。锁/空调/车窗同口径（以前只有锁，
            // 空调假亮时手动刷新也刷不掉，2026-12-21 实机）。
            // 静默刷新/空调轮询不走这条，仍防云端旧值打回下发值。
            if manual, let cloud, cloud != g.value,
               g.until.timeIntervalSince(now) <= 75 {
                clearControlGuard(key)
                return cloud
            }
            if cloud == g.value, g.until.timeIntervalSince(now) < 75 {
                // 单次匹配不解除：云端可能先报一次新值又翻回旧值
                // （实测开空调成功后主页绿、空调页轮询又刷回关）。
                // 连续 3 次回读一致才认为云端稳定，提前解除保护。
                controlGuards[key]?.matches += 1
                if (controlGuards[key]?.matches ?? 0) >= 3 {
                    clearControlGuard(key)
                }
                return cloud
            }
            controlGuards[key]?.matches = 0
            return g.value
        }
        state.locked = guardValue("lock", cloud: state.locked)
        state.acOn = guardValue("ac", cloud: state.acOn)
        state.windowOpen = guardValue("window", cloud: state.windowOpen)
        // 逐窗与总状态同口径：刚远程关窗时云端旧值会让 3D 窗还降着，
        // 保护期内总状态为关则逐窗一并归关；远程一键降窗总状态为开
        // 且逐窗还没回读到开时，四窗先一起降（门开着的窗仍记未知）。
        if state.windowOpen == false {
            state.windowOpenEach = state.windowOpenEach.map { $0 == nil ? nil : false }
        } else if state.windowOpen == true,
                  !state.windowOpenEach.contains(true) {
            for i in 0..<4 where state.doorOpen[i] != true {
                state.windowOpenEach[i] = true
            }
        }
    }

    /// 快照比较时忽略不影响小组件显示的字段：rev/updatedAt 每次都变，
    /// 车内/车外温度小组件已不显示——空调页 5 秒轮询只变温度时
    /// 不能触发保存/reload 把 WidgetKit 预算耗光。
    private func normalizedForSave(_ snap: CarSnapshot) -> CarSnapshot {
        var c = snap
        c.rev = nil; c.updatedAt = nil
        c.insideTemp = nil; c.outsideTemp = nil
        return c
    }
    private func normalizedForDisplay(_ snap: CarSnapshot) -> CarSnapshot {
        var c = normalizedForSave(snap)
        c.controlGuardValues = nil; c.controlGuardUntil = nil
        // 上报时间每次刷新都变：只落盘供小组件判过期，不触发 reload
        // 耗 WidgetKit 预算（过期标记靠 timeline 自然刷新跟上）
        c.vehicleReportedAt = nil
        return c
    }

    private func reloadWidgetNow() {
        pendingWidgetReloadTask?.cancel()
        pendingWidgetReloadTask = nil
        lastWidgetReloadAt = Date()
        WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
    }

    /// 普通变化（电量/续航/胎压等）合并节流：只安排一次延迟
    /// reload，不丢更新；期间有重要变化或切后台会立即 reload 并取消它。
    /// （60→5→2→1 秒逐步缩短，v1.4.5 Yard 要求小组件同步
    /// 再快一点；锁/后备箱等重要变化本来就立即 reload，
    /// 手动/冷启动/回前台刷新也立即 reload、不走这里。）
    private func scheduleWidgetReload() {
        guard pendingWidgetReloadTask == nil else { return }
        pendingWidgetReloadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.pendingWidgetReloadTask = nil
            self?.reloadWidgetNow()
        }
    }

    /// 保存快照并按重要性决定 reload：显示没变不保存不 reload；
    /// 只有保护表变了就静默保存；重要字段变了立即 reload；
    /// 普通字段变了延迟合并 reload。force=切后台强制同步。
    private func persistWidgetSnapshot(_ snap: CarSnapshot,
                                       previous: CarSnapshot,
                                       important: Bool = false,
                                       force: Bool = false) {
        let displayChanged = normalizedForDisplay(snap)
            != normalizedForDisplay(previous)
        let saveChanged = normalizedForSave(snap)
            != normalizedForSave(previous)
        if saveChanged || force { snap.save() }
        updateWidgetSyncText(snap)
        if important && displayChanged {
            reloadWidgetNow()
        } else if force {
            // 切后台强制 reload（实测跳过会让小组件滞后到下次刷新）：
            // 退回主页立刻看到最新位置/数据/按钮状态
            reloadWidgetNow()
        } else if displayChanged {
            scheduleWidgetReload()
        }
    }

    private func updateWidgetSyncText(_ snap: CarSnapshot) {
        if cachedGroupWritable == nil {
            cachedGroupWritable = CarSnapshot.groupWritable
        }
        if cachedGroupWritable != true {
            widgetSyncText = "App Group 共享区不可用（当前组名 \(SharedStore.suiteName)）：签名没给共享权限，小组件读不到数据。覆盖安装新版、删掉小组件重新添加再试。"
        } else if snap.ready != true {
            widgetSyncText = "共享区可写，但还没登录/没拿到 VIN，小组件暂不能控车。登录并刷新一次车况后自动同步。"
        } else if snap.soc != nil {
            let t = snap.updatedAt.map {
                DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short)
            } ?? "-"
            widgetSyncText = "已同步：共享区 \(SharedStore.suiteName) 可写，电量 \(Int((snap.soc ?? 0).rounded()))%、续航 \(Int((snap.rangeKm ?? 0).rounded())) km（\(t) 更新）。小组件若还显示 --%，长按删掉小组件重新添加。"
        } else {
            widgetSyncText = "共享区可写、已登录，但车况快照还没写进去。点右上角刷新一次车况。"
        }
    }

    /// 以当前车况为底生成小组件快照（保留后备箱/按钮/外观/地址等
    /// 车况里没有的字段），控车保护覆盖锁/空调/车窗/后备箱。
    private func widgetSnapshot(car state: CarState?) -> CarSnapshot {
        var snap = CarSnapshot.load()
        importControlGuards(from: snap)
        if let state {
            // 数值按小组件显示精度取整：云端小数抖动不算显示变化，
            // 免得空调页 5 秒轮询每次都保存/安排 reload
            snap.soc = state.soc.map { $0.rounded() }
            snap.rangeKm = state.rangeKm.map { $0.rounded() }
            snap.odoKm = state.odoKm.map { $0.rounded() }
            snap.locked = state.locked
            snap.vehicleReportedAt = state.reportedAt
            snap.acOn = state.acOn; snap.windowOpen = state.windowOpen
            // 中号充电功率模块字段（v1.5.1 纯文字）：实时/
            // 需求功率、剩余、上限同步给小组件；未充电清空
            // 全部字段，模块隐藏不占位。
            snap.updateChargeFields(
                charging: state.charging,
                powerKw: state.effectivePowerKw,
                demandKw: state.chargeDemandKw,
                leftMin: state.chargeLeftMin,
                limit: state.chargeLimit)
            snap.charging = state.charging
            snap.speedKmh = state.speedKmh.map { $0.rounded() }
            snap.tiresKpa = state.tiresKpa.map { $0.map { $0.rounded() } }
            snap.insideTemp = state.insideTemp
            snap.outsideTemp = state.outsideTemp
        }
        // 保护期内下发值优先（后备箱车况里根本没有，只靠保护/乐观值）
        let now = Date()
        for (key, g) in controlGuards where g.until > now {
            switch key {
            case "lock": snap.locked = g.value
            case "ac": snap.acOn = g.value
            case "window": snap.windowOpen = g.value
            case "trunk": snap.trunkOpen = g.value
            default: break
            }
        }
        // 行驶中后备箱必然已关（无保护时）：快照与软件一起纠正，
        // 不让小组件残留假显已开
        if controlGuards["trunk"] == nil, (state?.speedKmh ?? 0) > 5 {
            snap.trunkOpen = false
            trunkOpen = false
        }
        exportControlGuards(to: &snap)
        snap.modelName = Prefs.carModelChoice.isEmpty ? (Prefs.modelName.isEmpty ? snap.modelName : Prefs.modelName) : Prefs.displayModelName
        snap.ready = !Keychain.get("mainToken").isEmpty && !Prefs.vin.isEmpty
        return snap
    }

    /// 把登录态/车况写进 App Group 共享区供小组件读取。
    /// car 为 nil 时只更新 ready 标记、保留已有车况快照。
    /// reloadNow：手动/冷启动刷新立即 reload；静默刷新与空调页
    /// 5 秒轮询只在重要字段变化时立即 reload，普通变化延迟合并。
    func syncWidgetSnapshot(car state: CarState?, reloadNow: Bool = false,
                            force: Bool = false) {
        let previous = CarSnapshot.load()
        var snap = widgetSnapshot(car: state)
        let displayChanged = normalizedForDisplay(snap)
            != normalizedForDisplay(previous)
        if displayChanged && state != nil { snap.updatedAt = Date() }
        let importantChanged = snap.locked != previous.locked
            || snap.acOn != previous.acOn
            || snap.windowOpen != previous.windowOpen
            || snap.trunkOpen != previous.trunkOpen
            || snap.charging != previous.charging
            || snap.ready != previous.ready
        // 手动/冷启动刷新（reloadNow）强制落盘+reload，哪怕数值没变，
        // 小组件更新时间也跟上，不再等下一次变化才同步
        persistWidgetSnapshot(snap, previous: previous,
                              important: reloadNow || importantChanged,
                              force: force || reloadNow)
    }

    /// App 切到 inactive/background 时强制同步一次：
    /// 当前车况（含刚下发的乐观状态）落盘 + reload，
    /// 退回主页小组件按钮立刻是最新状态。
    func syncWidgetOnBackground() {
        syncWidgetSnapshot(car: car, force: true)
    }

    /// 逆地理编码地址写进小组件快照（小组件位置行显示）。
    /// 地址变化不频繁，立即 reload（原节流延迟实测位置明显滞后）。
    func updateWidgetAddress(_ address: String) {
        guard !address.isEmpty else { return }
        let previous = CarSnapshot.load()
        guard previous.address != address else { return }
        var snap = previous
        snap.address = address
        persistWidgetSnapshot(snap, previous: previous, important: true)
    }

    /// 是否任务取消（下拉刷新松手/切页/回后台都会取消请求，不是真错误）
    static func isCancellation(_ e: Error) -> Bool {
        if e is CancellationError { return true }
        if let u = e as? URLError, u.code == .cancelled { return true }
        let ns = e as NSError
        return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled
    }

    private func fail(_ e: Error) {
        busy = false
        if Self.isCancellation(e) {
            // 取消不算错误：不红字、不清已有状态，只给中文提示
            errorText = ""
            if statusText.isEmpty || statusText.contains("正在") {
                showTransientStatus("已取消，可下拉或点刷新重试")
            }
            return
        }
        let msg = (e as? ApiError)?.message ?? e.localizedDescription
        statusText = ""
        if phase != .ready {
            // 登录/授权错误常显在卡内，下次操作才清，不闪 5 秒消失
            loginErrorText = msg
            loginStepText = ""
            errorText = ""
            return
        }
        errorText = msg
        // 错误提示同样几秒自动消失，不常显占顶部
        statusHideTask?.cancel()
        statusHideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            if self?.errorText == msg { self?.errorText = "" }
        }
    }

    // MARK: 第一段：滑块票据 -> 短信 -> 主登录
    func sendLoginCode(captchaTicket: String) async {
        busy = true; errorText = ""; loginErrorText = ""
        phone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        loginStepText = "正在发送登录验证码…"
        statusText = loginStepText
        do {
            let r = try await ArcApi.sendCode(phone: phone, captchaTicket: captchaTicket)
            guard r.ok else { throw ApiError("验证码发送失败：\(r.errorMessage)") }
            Prefs.phone = phone
            loginStepText = "验证码已发送，查收短信后填入"
            statusText = loginStepText
            busy = false
        } catch { fail(error) }
    }

    func login(code: String) async {
        busy = true; errorText = ""; loginErrorText = ""
        phone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            busy = false; loginErrorText = "先填短信验证码"; return
        }
        loginStepText = "正在登录…"
        statusText = loginStepText
        do {
            let r = try await ArcApi.login(phone: phone, code: code)
            guard r.ok else { throw ApiError("登录失败：\(r.errorMessage)") }
            let token = anyText(deepFind(r.json, keys: ["token", "mainToken", "accessToken"]))
            guard !token.isEmpty else { throw ApiError("登录返回里没有 token：\(String(r.text.prefix(200)))") }
            Keychain.set(token, for: "mainToken")
            pendingUserIds = ["tspUid", "sdsTspId", "userId", "uid"]
                .map { anyText(deepFind(r.json, keys: [$0])) }
                .filter { !$0.isEmpty }

            loginStepText = "登录成功，正在取车辆信息…"
            statusText = loginStepText
            let v = try await ArcApi.defaultVehicle()
            guard v.ok else { throw ApiError("取车辆失败：\(v.errorMessage)") }
            let vin = anyText(deepFind(v.json, keys: ["vin", "VIN"]))
            guard !vin.isEmpty else { throw ApiError("车辆信息里没有 VIN：\(String(v.text.prefix(200)))") }
            Prefs.vin = vin
            Prefs.modelName = anyText(deepFind(v.json, keys: ["modelName", "vehicleModelName", "carModel"]))
            let cloudPlate = anyText(deepFind(v.json, keys: ["plateNumber", "licensePlate", "plate"]))
            if !cloudPlate.isEmpty { Prefs.plate = cloudPlate }

            if let info = try? await ArcApi.tspAccountInfo(), info.ok {
                for k in ["tspUid", "sdsTspId", "userId"] {
                    let id = anyText(deepFind(info.json, keys: [k]))
                    if !id.isEmpty && !pendingUserIds.contains(id) { pendingUserIds.append(id) }
                }
            }
            phase = .needAuthSms
            loginStepText = "主登录完成。下一步发车况授权短信（第二条）"
            statusText = loginStepText
            busy = false
        } catch { fail(error) }
    }

    // MARK: 第二段：车况授权短信 -> tspToken
    func sendAuthCode() async {
        busy = true; errorText = ""; loginErrorText = ""
        loginStepText = "正在发送车况授权短信…"
        statusText = loginStepText
        var lastError = ""
        for uid in candidateUserIds() {
            do {
                let r = try await ArcApi.signinSms(vin: Prefs.vin, userId: uid)
                if r.ok {
                    Prefs.userId = uid
                    loginStepText = "授权短信已发送，填入验证码完成授权"
                    statusText = loginStepText
                    busy = false
                    return
                }
                lastError = r.errorMessage
            } catch { lastError = (error as? ApiError)?.message ?? error.localizedDescription }
        }
        fail(ApiError("授权短信发送失败（试了 \(candidateUserIds().count) 个 userId）：\(lastError)"))
    }

    func authLogin(code: String) async {
        busy = true; errorText = ""; loginErrorText = ""
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            busy = false; loginErrorText = "先填授权验证码"; return
        }
        loginStepText = "正在完成车况授权…"
        statusText = loginStepText
        var lastError = ""
        for uid in candidateUserIds() {
            do {
                let r = try await ArcApi.signin(vin: Prefs.vin, userId: uid, code: code)
                guard r.ok else { lastError = r.errorMessage; continue }
                let tsp = anyText(deepFind(r.json, keys: ["tspToken", "token", "accessToken"]))
                guard !tsp.isEmpty else { lastError = "授权返回里没有 tspToken"; continue }
                Keychain.set(tsp, for: "tspToken")
                Keychain.set(anyText(deepFind(r.json, keys: ["refreshToken"])), for: "refreshToken")
                Prefs.userId = uid
                phase = .ready
                loginStepText = ""
                statusText = "授权完成，正在刷新车况…"
                busy = false
                await refresh()
                return
            } catch { lastError = (error as? ApiError)?.message ?? error.localizedDescription }
        }
        fail(ApiError("车况授权失败：\(lastError)"))
    }

    private func candidateUserIds() -> [String] {
        var ids = pendingUserIds
        if !Prefs.userId.isEmpty && !ids.contains(Prefs.userId) { ids.insert(Prefs.userId, at: 0) }
        return ids
    }

    /// 原始码页手动探取全部状态码：座椅/方向盘档位不在日常请求的
    /// 已知码里，车机手动开的加热同步不过来。探一次 S1–S160 全量，
    /// 复制发回对照当时档位，就能定出映射、下一版直连真值同步。
    func probeRawStatus() async {
        guard phase == .ready, !rawProbing else { return }
        rawProbing = true
        defer { rawProbing = false }
        let r = await ArcApi.probeStatusCodes(
            vin: Prefs.vin, token: Keychain.get("tspToken"))
        if r.text.isEmpty {
            rawProbeText = "没探到（\(r.okChunks)/\(r.totalChunks) 段成功）。"
                + "先刷新一次车况确认登录没过期，再点探取。"
        } else {
            rawProbeText = r.text
                + "\n（\(r.okChunks)/\(r.totalChunks) 段成功）"
        }
    }

    // MARK: 车况刷新（含 tspToken 续期）
    /// quietFail: 主页/空调/充电实时轮询用，失败只记 acLiveError 小字，
    /// 不弹顶部错误/不覆盖状态（每5秒弹一次错很恼火）。
    /// manual: 用户明确要看真值（主页点刷新/下拉/冷启动）——即使
    /// 静默不弹窗，也走锁车保护真值覆盖+小组件立即同步，
    /// 不回退 v1.1.2「车内手动锁车后刷新立刻同步」修复。
    @discardableResult
    func refresh(silent: Bool = false, quietFail: Bool = false,
                 manual: Bool = false) async -> Bool {
        // 用非结构化 Task 跑：下拉刷新松手/切标签/页面消失取消调用方时，
        // 不连带取消网络请求（此前会报 cancelled 且数据时间不更新）
        await Task { @MainActor [weak self] in
            await self?.performRefresh(silent: silent, quietFail: quietFail,
                                       manual: manual) ?? false
        }.value
    }

    /// 主页右上角刷新钮：立即拉取（不等 5 秒轮询），全程有反馈——
    /// 刷新中按钮转圈，成功振动一次，失败振动区分+文案提示。
    /// 拉取成功只代表拿到云端缓存；车辆上报时间新鲜状态点变绿，
    /// 上报仍旧则橙点保留并明示「已刷新，车辆数据更新于 X」，
    /// 原因是车没上报新数据，不是没刷新——不假装变绿。
    func manualRefresh() async {
        guard !manualRefreshing else { return }
        manualRefreshing = true
        manualRefreshNote = "正在刷新车况…"
        manualRefreshNoteAt = Date()
        // 轮询在途时等它结束再真拉一次：旧版点按直接被吞，像没按一样
        var waited = 0
        while refreshing && waited < 100 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }
        let ok = await refresh(silent: true, quietFail: true, manual: true)
        manualRefreshing = false
        manualRefreshNoteAt = Date()
        if ok {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            // 刷新成功即信任最后一次上报状态，不再因上报时间旧
            // 提示「车未上报新数据」；只有状态自相矛盾才提醒
            manualRefreshNote = lockStateStale
                ? "已刷新，但锁车状态与车门/后备箱对不上，请确认"
                : "已刷新 · 车辆数据最新"
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            manualRefreshNote = "刷新没成功，显示的是上次数据，稍后再试"
        }
    }

    private func performRefresh(silent: Bool = false, quietFail: Bool = false,
                                manual: Bool = false) async -> Bool {
        guard phase == .ready else { return false }
        if refreshing {
            if !silent { statusText = "正在刷新车况…" }
            return false
        }
        refreshing = true
        defer { refreshing = false }
        // 静默刷新不锁按钮（busy 会禁用全部控车钮，点锁没反应很恼火）
        if !silent { busy = true }
        errorText = ""
        if !silent { statusText = "正在刷新车况…" }
        do {
            var r = try await ArcApi.carState(vin: Prefs.vin, token: Keychain.get("tspToken"))
            if !r.ok {
                // 先试续期再重试一次
                let rt = Keychain.get("refreshToken")
                if !rt.isEmpty {
                    if !silent { statusText = "登录可能过期了，正在自动续上…" }
                    let rr = try await ArcApi.refreshTsp(vin: Prefs.vin, refreshToken: rt)
                    if rr.ok {
                        let tsp = anyText(deepFind(rr.json, keys: ["tspToken", "token", "accessToken"]))
                        if !tsp.isEmpty { Keychain.set(tsp, for: "tspToken") }
                        let nrt = anyText(deepFind(rr.json, keys: ["refreshToken"]))
                        if !nrt.isEmpty { Keychain.set(nrt, for: "refreshToken") }
                        r = try await ArcApi.carState(vin: Prefs.vin, token: Keychain.get("tspToken"))
                    }
                }
            }
            guard r.ok else {
                // 人话提示：说清现在显示的是旧数据、接下来怎么办
                throw ApiError("车况没刷出来（\(r.errorMessage)），先显示上次的数据。等会儿点右上角刷新再试；一直刷不出来，再退出重新登录")
            }
            var state = CarState.parse(r.json)
            // 空调回读对照：回执已确认成功、云端却仍报相反状态时如实提示，
            // 不把「指令成功」和「车况回读」混成一件事
            if let lc = lastConfirmedAc,
               Date().timeIntervalSince(lc.at) < 600,
               let cloudAc = state.acOn {
                acReadbackText = cloudAc == lc.value ? ""
                    : "开/关空调指令已成功，但车况回读仍显示\(cloudAc ? "开" : "关")，请以车上实际状态为准"
            } else if lastConfirmedAc != nil,
                      Date().timeIntervalSince(lastConfirmedAc!.at) >= 600 {
                lastConfirmedAc = nil
                acReadbackText = ""
            }
            // 刚下发的锁/空调/车窗受短期保护：云端旧值不覆盖下发值，
            // 界面与小组件保持一致（空调页 5 秒轮询同样受保护）
            // 本机空调下发值持久记忆（v1.5.46）：回执成功后 4 小时内，
            // 云端 S80 旧状态不翻回（实机：车上空调开着 S80 仍报关）。
            // 云端与本机一致时照常；过期后恢复只认云端，防车内手动改后假显。
            // v1.5.51 修：旧版 4 小时本机值无条件覆盖云端，车上手动
            // 开空调 S80=1 也被旧的「关」压掉（Yard 原始状态实证）。
            // 改：云端报开永远以云端为准；本机记忆只挡云端旧「关」
            // 打回本机刚开的空调；手动刷新明确看真值，直接清记忆。
            let acLocalAt = UserDefaults.standard.double(forKey: "acLocalAt")
            if manual || !silent {
                UserDefaults.standard.removeObject(forKey: "acLocalAt")
            } else if acLocalAt > 0,
                      Date().timeIntervalSince1970 - acLocalAt < 4 * 3600,
                      state.acOn == false,
                      UserDefaults.standard.bool(forKey: "acLocalValue") {
                state.acOn = true
            }
            applyControlGuards(to: &state, manual: manual || !silent)
            if let g = chargeLimitGuard {
                if g.until <= Date() {
                    chargeLimitGuard = nil
                } else if let cloud = state.chargeLimit,
                          Int(cloud.rounded()) == g.value {
                    chargeLimitGuard = nil
                } else if (manual || !silent),
                          Date().timeIntervalSince(g.setAt) > 15 {
                    // 手动刷新明确要看真值且已过最初 15 秒：以云端为准
                    chargeLimitGuard = nil
                } else {
                    state.chargeLimit = Double(g.value)
                }
            }
            car = state
            // 车速喂给行程记录做开/收段确认：只看手机 GPS 会把
            // 坐别人的车、停车未满 5 分钟都误判成还在记录
            TripRecorder.shared.noteVehicleSpeed(
                state.speedKmh, locked: state.locked, soc: state.soc)
            // 后备箱：2026-12-20 实车探针确认云端 S39=1 为开，
            // 有上报就以云端为准（手动开关也能跟上）；无上报
            // （如 T5 未验证）退回共享快照下发值。刚下发指令的
            // 保护期内以指令值为准，等云端回读稳定。
            // 行驶中必然已关，清残留假显（保护期内除外）。
            let snapNow = CarSnapshot.load()
            if let g = controlGuards["trunk"], g.until > Date(),
               !((manual || !silent)
                 && g.until.timeIntervalSinceNow <= 75
                 && state.trunkOpenCloud != nil
                 && state.trunkOpenCloud != g.value) {
                trunkOpen = g.value
            } else if let cloudTrunk = state.trunkOpenCloud {
                // 手动刷新且云端与保护值相反：真值优先并解除保护
                if controlGuards["trunk"] != nil {
                    clearControlGuard("trunk")
                }
                trunkOpen = cloudTrunk
            } else if (state.speedKmh ?? 0) > 5 {
                trunkOpen = false
            } else if snapNow.trunkOpen != nil {
                trunkOpen = snapNow.trunkOpen
            }
            syncComfort(from: state)
            if let d = try? JSONEncoder().encode(state) {
                UserDefaults.standard.set(d, forKey: "carStateCache")
            }
            // 行车数据本地推算：每次刷新记快照（本次行程/自充电后，估算）
            let est = TripStore.record(car: state)
            tripCurrent = est.current
            tripSinceCharge = est.sinceCharge
            tripHasChargeRecord = est.hasCharge
            // 充电中采样功率画曲线（每次刷新记一个点；不再定时自动刷新采样）
            if state.charging == true, let kw = state.effectivePowerKw {
                ChargeCurveStore.record(kw: kw, soc: state.soc,
                                        estimated: state.powerEstimated)
                chargeSamples = ChargeCurveStore.load()
            }
            // 手动/冷启动刷新立即同步小组件；实时轮询/控车后纠正
            // 只在重要字段真变化时 reload，普通变化节流合并
            syncWidgetSnapshot(car: state, reloadNow: manual || !silent)
            ChargeReminder.check(car: state)
            lastRefreshAt = Date()
            lastRefreshFailed = false
            // 刷新提示只在非静默刷新（其它页面手动刷）后显示 3 秒；
            // 主页实时轮询/手动刷/冷启动都静默，只更新「实时刷新中」时间。
            if !silent {
                let fmt = DateFormatter()
                fmt.dateFormat = "HH:mm"
                var msg = "车况已更新（\(fmt.string(from: Date())) 刷新）"
                // 车辆数据时间明显旧于刷新时间时说清：是车没上报新数据，不是没刷新
                if let t = state.updatedText, t.count >= 16 {
                    msg += "，车辆数据 \(String(t.dropFirst(11).prefix(5)))"
                }
                showTransientStatus(msg)
            }
            busy = false
            acLiveError = ""
            return true
        } catch {
            if !Self.isCancellation(error) { lastRefreshFailed = true }
            if quietFail {
                acLiveError = "实时刷新没成功，稍后自动重试（显示的是上次数据）"
                busy = false
            } else { fail(error) }
            return false
        }
    }

    // MARK: 控车
    private var lastOperateAt: [String: Date] = [:]
    private var inFlight: Set<String> = []

    @discardableResult
    func operate(_ control: ArcApi.Control,
                 explicitUnlock: Bool = false) async -> Bool {
        // 手动控车最高优先（v1.5.63）：标记后本次前台不再预唤醒，
        // 下发门里排队中的预唤醒会被手动插队取消（见 Api.DispatchGate）
        manualOperatedThisForeground = true
        // 安全兜底：只有锁状态真异常（刷新失败/状态矛盾/没数据）且
        // 非明确解锁意图时才不发解锁、改发锁车（已锁再锁无害）。
        // 正常刷新成功后信任最后状态，点锁直接按反方向执行。
        var control = control
        var staleLockNote = false
        if case .lock(false) = control, !explicitUnlock, lockStateStale {
            control = .lock(true)
            staleLockNote = true
        }
        // 分享授权门禁（与主界面/小组件/快捷指令同查，防绕过界面直发指令）
        guard LicenseCore.isAuthorized else {
            errorText = "还没激活：\(LicenseCore.unauthorizedMessage)"
            return false
        }
        // 防抖：同一指令 700ms 内重复点只发一次；同一指令在途时再点直接忽略，
        // 避免连点把 SEQ 顶撞、或锁/解锁指令互相打架。不同指令可并行。
        let now = Date()
        if inFlight.contains(control.key) {
            // 同一指令在途（休眠唤醒常需数秒）再点不重复下发，
            // 但要给反馈，别让用户以为点了没反应。
            showTransientStatus("\(control.name)：上一条还在执行（车辆唤醒中），稍等…")
            return false
        }
        if let last = lastOperateAt[control.key], now.timeIntervalSince(last) < 0.7 { return false }
        lastOperateAt[control.key] = now
        inFlight.insert(control.key)
        defer { inFlight.remove(control.key) }
        let isComfortControl: Bool = {
            switch control {
            case .seatHeat, .seatVent, .wheelHeat: return true
            default: return false
            }
        }()
        if isComfortControl { comfortInFlight += 1 }
        defer { if isComfortControl { comfortInFlight -= 1 } }
        if case .ac = control {
            lastConfirmedAc = nil
            acReadbackText = ""
        }

        // 无感反馈：点了立刻震一下+乐观更新界面，不等网络、不锁按钮
        // （以前 busy=true 会把全部控车钮禁用到回执回来，连锁带解锁要等好几秒）
        let prevComfort = (wheelHeatLevel, seatHeatDriver, seatHeatPassenger,
                           seatVentDriver, seatVentPassenger)
        let prevCar = car
        let prevSnap = CarSnapshot.load()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        errorText = ""
        statusText = staleLockNote
            ? "锁车状态异常，正在确认锁车…"
            : "\(control.name)：已发送，执行中…"
        let isComfort: Bool
        switch control {
        case .seatHeat, .seatVent, .wheelHeat: isComfort = true
        default: isComfort = false
        }
        // 空调关着开加热的前置提示：编码 CMD17 已核实且曾实车成功，
        // 但远程舒适执行可能依赖空调/上电状态。先提示不擅自联动开空调
        // （耗电，待 Yard 决定）；回执确认成功则不加这句。
        let acOffHeatHint: Bool = {
            guard car?.acOn != true else { return false }
            switch control {
            case .wheelHeat(let l), .seatHeat(let l, _): return l > 0
            default: return false
            }
        }()
        if isComfort {
            comfortStatusText = "\(control.name)：已发送，执行中…"
            comfortStatusIsError = false
        } else {
            // 空调页底部统一显示最新一条反馈：非舒适指令清掉旧舒适
            // 文案，底部改显 statusText，不让旧结果冒充新指令反馈
            comfortStatusText = ""
            comfortStatusIsError = false
        }

        // 锁/空调/车窗/后备箱下发即建 90 秒保护：之后后台静默刷新/
        // 空调轮询拿到云端旧值，不得把界面与小组件打回旧状态。
        // 以前没保护，解锁成功后静默刷新拿到旧的「已锁」覆盖快照，
        // 退回主页小组件还是上锁图标（实测）。
        let guardKey: String?
        let guardValue: Bool?
        switch control {
        case .lock(let l): guardKey = "lock"; guardValue = l
        case .ac(let on, _): guardKey = "ac"; guardValue = on
        case .window(let o): guardKey = "window"; guardValue = o
        case .trunk(let o): guardKey = "trunk"; guardValue = o
        case .find, .seatHeat, .seatVent, .wheelHeat, .frontDefrost, .rearDefrost, .chargeLimit:
            guardKey = nil; guardValue = nil
        }
        // 软件内手动锁/解锁同步给雷达：手动锁了范围内不补解锁
        if case .lock(let l) = control { ProximityPrefs.manualLockAt = l ? Date() : nil }
        if let guardKey, let guardValue {
            controlGuards[guardKey] = ControlGuard(
                value: guardValue, until: Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) + 90))
        }
        if case .chargeLimit(let percent) = control {
            chargeLimitGuard = (percent, Date(), Date().addingTimeInterval(90))
        }
        if var c = car {
            switch control {
            case .ac(let on, _): c.acOn = on
            case .lock(let l): c.locked = l
            case .window(let o): c.windowOpen = o
            case .trunk(let o): trunkOpen = o
            case .find: break
            case .seatHeat, .seatVent, .wheelHeat, .frontDefrost, .rearDefrost: break
            case .chargeLimit(let percent): c.chargeLimit = Double(percent)
            }
            car = c
        }
        // 小组件同步（锁/空调/车窗/后备箱/寻车）：状态、lastAction、
        // pending、只递增被点钮的 tapCount，一起落盘并立即 reload。
        // 以前后备箱根本没写 trunkOpen，软件里开后备箱小组件纹丝不动。
        if let buttonKey = widgetButtonKey(control) {
            var snap = widgetSnapshot(car: car)
            switch control {
            case .lock(let l): snap.locked = l
            case .ac(let on, _): snap.acOn = on
            case .window(let o): snap.windowOpen = o
            case .trunk(let o): snap.trunkOpen = o
            default: break
            }
            snap.pendingKey = control.key
            snap.pendingUntil = Date().addingTimeInterval(25)
            var counts = snap.widgetTapCounts ?? [:]
            counts[buttonKey, default: 0] += 1
            snap.widgetTapCounts = counts
            snap.lastAction = "\(control.name)：已发送，执行中…"
            snap.lastActionAt = Date()
            snap.updatedAt = Date()
            persistWidgetSnapshot(snap, previous: prevSnap, important: true)
        }
        // 舒适档位乐观更新并持久化：点了立刻显示新档位，重开软件不丢
        if isComfort { Prefs.comfortBaseOdo = Int(car?.odoKm ?? Double(Prefs.comfortBaseOdo)) }
        switch control {
        case .wheelHeat(let level): wheelHeatLevel = level
        case .seatHeat(let level, let seat):
            if seat == 2 { seatHeatPassenger = level } else { seatHeatDriver = level }
        case .seatVent(let level, let seat):
            if seat == 2 { seatVentPassenger = level } else { seatVentDriver = level }
        case .ac, .lock, .window, .find, .trunk, .frontDefrost, .rearDefrost, .chargeLimit: break
        }
        do {
            let result = try await ArcApi.operate(control, vin: Prefs.vin) { [weak self] s in
                Task { @MainActor in
                    self?.statusText = s
                    if isComfort { self?.comfortStatusText = s }
                }
            }
            var msg = result.message
            if !result.confirmed {
                // 无终态回执不是成功：回滚乐观档位/状态并如实提示未确认。
                // 以前把「已下发无回执」当成功保留 3 档，车上没开界面
                // 还常显 3 档（2026-12-16 实测方向盘加热假成功）。
                if acOffHeatHint {
                    msg += "。空调当前关着，若车上没生效，先开空调再试"
                }
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                showTransientStatus(msg)
                if isComfort {
                    comfortStatusText = msg
                    comfortStatusIsError = true
                }
                if let guardKey {
                    controlGuards.removeValue(forKey: guardKey)
                    var stored = CarSnapshot.load()
                    stored.controlGuardValues?.removeValue(forKey: guardKey)
                    stored.controlGuardUntil?.removeValue(forKey: guardKey)
                    if stored.controlGuardValues?.isEmpty == true {
                        stored.controlGuardValues = nil
                        stored.controlGuardUntil = nil
                    }
                    stored.save()
                }
                if case .chargeLimit = control { chargeLimitGuard = nil }
                (wheelHeatLevel, seatHeatDriver, seatHeatPassenger,
                 seatVentDriver, seatVentPassenger) = prevComfort
                if var c = car {
                    switch control {
                    case .ac: c.acOn = prevCar?.acOn
                    case .lock: c.locked = prevCar?.locked
                    case .window: c.windowOpen = prevCar?.windowOpen
                    case .chargeLimit: c.chargeLimit = prevCar?.chargeLimit
                    default: break
                    }
                    car = c
                }
                if widgetButtonKey(control) != nil {
                    let before = CarSnapshot.load()
                    var snap = widgetSnapshot(car: car)
                    switch control {
                    case .lock: snap.locked = prevSnap.locked
                    case .ac: snap.acOn = prevSnap.acOn
                    case .window: snap.windowOpen = prevSnap.windowOpen
                    case .trunk: snap.trunkOpen = prevSnap.trunkOpen; trunkOpen = prevSnap.trunkOpen
                    default: break
                    }
                    snap.pendingKey = nil
                    snap.pendingUntil = nil
                    snap.lastAction = msg
                    snap.lastActionAt = Date()
                    snap.updatedAt = Date()
                    persistWidgetSnapshot(snap, previous: before, important: true)
                }
                Task { [weak self] in await self?.refresh(silent: true) }
                return false
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            showTransientStatus(msg)
            if isComfort {
                comfortStatusText = msg
                comfortStatusIsError = false
            }
            // 成功后保护从现在起再续 90 秒，并把终态再同步一次小组件
            if let guardKey, let guardValue {
                controlGuards[guardKey] = ControlGuard(
                    value: guardValue, until: Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) + 90))
            }
            if widgetButtonKey(control) != nil {
                let before = CarSnapshot.load()
                var snap = widgetSnapshot(car: car)
                switch control {
                case .lock(let l): snap.locked = l
                case .ac(let on, _): snap.acOn = on
                case .window(let o): snap.windowOpen = o
                    case .trunk(let o): snap.trunkOpen = o
                default: break
                }
                snap.pendingKey = nil
                snap.pendingUntil = nil
                snap.lastAction = msg
                snap.lastActionAt = Date()
                snap.updatedAt = Date()
                persistWidgetSnapshot(snap, previous: before, important: true)
            }
            if case .ac(let on, _) = control {
                lastConfirmedAc = (value: on, at: Date())
                UserDefaults.standard.set(on, forKey: "acLocalValue")
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "acLocalAt")
            }
            if case .chargeLimit(let percent) = control {
                chargeLimitGuard = (percent, Date(), Date().addingTimeInterval(90))
            }
            // 后台静默刷新纠正状态，不阻塞界面、不锁按钮；
            // 保护期内云端旧值不会覆盖刚下发的状态
            Task { [weak self] in
                await self?.refresh(silent: true)
                // 锁/解锁回执成功后再多回读几次确认；刷新成功即信任
                // 最后状态，不再因上报时间旧提示待更新。只有刷新失败/
                // 状态矛盾时才如实提示看车上实际状态。
                if case .lock(let target) = control {
                    for delay in [2.0, 5.0, 10.0] {
                        if self?.car?.locked == target { break }
                        try? await Task.sleep(
                            nanoseconds: UInt64(delay * 1_000_000_000))
                        await self?.refresh(silent: true)
                    }
                    if self?.lockStateStale == true,
                       self?.errorText.isEmpty == true {
                        self?.showTransientStatus(
                            "\(control.name)指令已成功，但状态刷新异常，请看车上实际状态")
                        return
                    }
                }
                if self?.errorText.isEmpty == true { self?.showTransientStatus(msg) }
            }
            return true
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            // 失败：清保护、档位与锁/空调/车窗回滚到操作前，
            // 小组件同步回滚（后备箱恢复操作前值），不误导
            if let guardKey {
                controlGuards.removeValue(forKey: guardKey)
                // 快照里的保护也要清掉，否则下面 widgetSnapshot 会
                // 把它重新导入、回滚被保护值盖回去
                var stored = CarSnapshot.load()
                stored.controlGuardValues?.removeValue(forKey: guardKey)
                stored.controlGuardUntil?.removeValue(forKey: guardKey)
                if stored.controlGuardValues?.isEmpty == true {
                    stored.controlGuardValues = nil
                    stored.controlGuardUntil = nil
                }
                stored.save()
            }
            if case .chargeLimit = control { chargeLimitGuard = nil }
            (wheelHeatLevel, seatHeatDriver, seatHeatPassenger,
             seatVentDriver, seatVentPassenger) = prevComfort
            if var c = car {
                switch control {
                case .ac: c.acOn = prevCar?.acOn
                case .lock: c.locked = prevCar?.locked
                case .window: c.windowOpen = prevCar?.windowOpen
                case .chargeLimit: c.chargeLimit = prevCar?.chargeLimit
                default: break
                }
                car = c
            }
            if widgetButtonKey(control) != nil {
                let before = CarSnapshot.load()
                var snap = widgetSnapshot(car: car)
                switch control {
                case .lock: snap.locked = prevSnap.locked
                case .ac: snap.acOn = prevSnap.acOn
                case .window: snap.windowOpen = prevSnap.windowOpen
                case .trunk: snap.trunkOpen = prevSnap.trunkOpen; trunkOpen = prevSnap.trunkOpen
                default: break
                }
                snap.pendingKey = nil
                snap.pendingUntil = nil
                snap.lastAction = (error as? ApiError)?.message
                    ?? error.localizedDescription
                snap.lastActionAt = Date()
                snap.updatedAt = Date()
                persistWidgetSnapshot(snap, previous: before, important: true)
            }
            if isComfort {
                comfortStatusText = (error as? ApiError)?.message
                    ?? error.localizedDescription
                comfortStatusIsError = true
            }
            fail(error)
            // 失败后后台刷新，把乐观更新纠正回真实状态
            Task { [weak self] in await self?.refresh(silent: true) }
            return false
        }
    }

    func logout() {
        Keychain.clearAll()
        controlGuards = [:]
        var snap = CarSnapshot.load()
        snap.ready = false; snap.lastAction = nil; snap.lastActionAt = nil
        snap.pendingKey = nil; snap.pendingUntil = nil
        snap.controlGuardValues = nil; snap.controlGuardUntil = nil
        snap.save()
        reloadWidgetNow()
        Prefs.clearVehicle()
        car = nil
        phase = .loggedOut
        statusText = "已退出登录"
        errorText = ""
    }
}
