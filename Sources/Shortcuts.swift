import AppIntents
import AudioToolbox
import Foundation
import UIKit
import UserNotifications

/// 快捷指令 / Siri：App 侧 AppIntent（小组件那套在扩展里，
/// 快捷指令 App 只能发现主 App 的意图）。无参数、不用打开 App，
/// 走同一条 ArcApi.operate 真指令；未登录明确报错不假成功。
enum ShortcutControl {
    // MARK: 按下反馈 / 防连按 / 后台续等回执（v1.5.82）
    // AppIntent 后台运行：震动用系统声音服务 peek 触感（1519，
    // 小组件同款）+ 提示音，静音开关下可能只震不响，如实降级。
    static func pressFeedback() {
        AudioServicesPlaySystemSound(1519)
        AudioServicesPlaySystemSound(1104)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// 防连按：锁车类指令下发后未终态期间再次触发不重复反向
    /// 执行。状态存 UserDefaults 带过期时间（40 秒），进程被杀
    /// 也不会永久锁死，到期自动失效。
    private static let guardKey = "shortcutLockPendingUntil"
    static var lockPending: Bool {
        Date().timeIntervalSince1970
            < UserDefaults.standard.double(forKey: guardKey)
    }
    private static func setLockPending(_ seconds: TimeInterval) {
        UserDefaults.standard.set(Date().timeIntervalSince1970 + seconds,
                                  forKey: guardKey)
    }
    private static func clearLockPending() {
        UserDefaults.standard.removeObject(forKey: guardKey)
    }

    /// 回执确认后把最新锁状态写回共享快照（软件/小组件/快捷指令
    /// 共用一份），下次切换直接读它提速。只在车辆终态确认成功
    /// 后写，未确认/失败不写，不冒充已生效。
    static func updateSnapshotLock(_ locked: Bool) {
        var snap = CarSnapshot.load()
        snap.locked = locked
        snap.updatedAt = Date()
        snap.save()
    }

    /// 查云端真实锁状态（只查 S3/S4 最小键，5 秒超时；失败续期
    /// 后重试一次）。拉不到/状态不明返回 nil，绝不猜。靠近雷达
    /// 解锁后监测车辆超时重锁用它。
    static func queryLocked() async -> Bool? {
        let vin = Prefs.vin
        guard !vin.isEmpty else { return nil }
        func query() async throws -> ApiResult {
            try await ArcApi.carState(vin: vin, token: Keychain.get("tspToken"),
                                      keys: "status.S3,status.S4", timeout: 5)
        }
        var r: ApiResult? = try? await query()
        if r?.ok != true {
            let rt = Keychain.get("refreshToken")
            if !rt.isEmpty,
               let rr = try? await ArcApi.refreshTsp(vin: vin, refreshToken: rt),
               rr.ok {
                let tsp = anyText(deepFind(rr.json, keys: ["tspToken", "token", "accessToken"]))
                if !tsp.isEmpty { Keychain.set(tsp, for: "tspToken") }
                let nrt = anyText(deepFind(rr.json, keys: ["refreshToken"]))
                if !nrt.isEmpty { Keychain.set(nrt, for: "refreshToken") }
            }
            r = try? await query()
        }
        guard let r, r.ok else { return nil }
        return CarState.parse(r.json).locked
    }

    private static func notify(title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "shortcut-lock-\(Int(Date().timeIntervalSince1970))",
            content: c, trigger: nil))
    }

    /// 短等未确认后后台续等终态回执（只轮询不重发指令）：
    /// beginBackgroundTask 争取约 30 秒后台时间，确认成功补成功
    /// 通知，明确失败/等不到也如实通知，不误报。系统若提前
    /// 回收进程则通知可能发不出——这是系统限制，防连按锁靠
    /// 过期时间自动失效，不会卡死。
    private static func continueWaitingReceipt(locked: Bool) {
        let name = locked ? "上锁" : "解锁"
        var bg: UIBackgroundTaskIdentifier = .invalid
        bg = UIApplication.shared.beginBackgroundTask(withName: "wcar-lock-receipt") {
            if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid }
        }
        Task {
            defer {
                clearLockPending()
                if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid }
            }
            do {
                let r = try await ArcApi.pollReceipt(
                    .lock(locked), token: Keychain.get("mainToken"),
                    maxPollSeconds: 25) { _ in }
                if r.confirmed {
                    updateSnapshotLock(locked)
                    AudioServicesPlaySystemSound(1519)
                    notify(title: "\(name)成功", body: "车辆已确认\(name)")
                } else {
                    notify(title: "\(name)还没确认",
                           body: "指令已下发但车辆没回终态，请看车上实际状态")
                }
            } catch {
                notify(title: "\(name)没确认",
                       body: "\(error.localizedDescription)")
            }
        }
    }

    /// maxPollSeconds 默认 30 与原来一致，其他意图行为不变；锁车类
    /// 意图传 8 秒短等——快捷指令 AppIntent 有系统超时上限，车休眠
    /// 唤醒慢时等满 30 秒会被系统杀掉报 timeout 失灵。短等内没拿到
    /// 终态回执不抛错，返回 unconfirmedMessage 如实说已下发确认中，
    /// 不冒充成功；CR=257/259/异常仍由 operate 抛错。
    static func run(_ control: ArcApi.Control, maxPollSeconds: Int = 30,
                    unconfirmedMessage: String? = nil) async throws -> String {
        // 分享授权同查：未激活/过期/错车/被停用，快捷指令也控不了车
        guard LicenseCore.isAuthorized else {
            throw ApiError("还没激活：\(LicenseCore.unauthorizedMessage)")
        }
        let vin = Prefs.vin
        guard !Keychain.get("mainToken").isEmpty, !vin.isEmpty else {
            throw ApiError("还没登录：先打开 W控车登录并刷新一次车况")
        }
        let msg = try await ArcApi.operate(control, vin: vin,
                                           maxPollSeconds: maxPollSeconds,
                                           waitReceipt: true) { _ in }
        if !msg.confirmed, let unconfirmedMessage { return unconfirmedMessage }
        return msg.message
    }

    /// 锁车/解锁/切换共用：按下先反馈，防连按，短等 8 秒回执；
    /// 未确认先如实提示已下发，后台续等终态补通知。
    /// feedback=false 给切换意图用（它在查状态前已反馈过）。
    static func runLock(locked: Bool, feedback: Bool = true, manual: Bool = true) async throws -> String {
        if feedback { pressFeedback() }
        guard !lockPending else {
            throw ApiError("上次锁车指令还在确认中，等一下再按，避免反向执行")
        }
        setLockPending(40)
        do {
            let msg = try await run(.lock(locked), maxPollSeconds: 8,
                          unconfirmedMessage: locked
                            ? "上锁已下发，车辆确认中，确认后会通知你"
                            : "解锁已下发，车辆确认中，确认后会通知你")
            if msg.contains("确认中") {
                // 补通知需要通知权限：没授权过就在此申请一次
                UNUserNotificationCenter.current()
                    .requestAuthorization(options: [.alert, .sound]) { _, _ in }
                continueWaitingReceipt(locked: locked)
            } else {
                updateSnapshotLock(locked)
                // 手动上锁记时间，雷达范围保持不许补解锁打架；
                // 手动解锁清掉，雷达自己发的（manual=false）不记
                if manual { ProximityPrefs.manualLockAt = locked ? Date() : nil }
                clearLockPending()
            }
            return msg
        } catch {
            clearLockPending()
            throw error
        }
    }
}

struct ShortcutLockIntent: AppIntent {
    static var title: LocalizedStringResource = "锁车"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.runLock(locked: true)))
    }
}

struct ShortcutUnlockIntent: AppIntent {
    static var title: LocalizedStringResource = "解锁"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.runLock(locked: false)))
    }
}

/// 操作按钮切换锁车：绑 iPhone 操作按钮长按触发。v1.5.91 提速开关（默认关）：
/// 读共享快照最新锁状态（软件/小组件/快捷指令共用一份，谁操作
/// 成功谁更新）直接反向发指令，跳过查云端那一步；快照没状态、
/// 超过 24 小时太旧、或状态自相矛盾（已锁但后备箱开）时回退
/// 查云端真实状态再决定，云端拉不到绝不猜方向。注意：用官方
/// 软件/车钥匙改的锁状态快照不知道，那种情况可能发反方向，
/// 回执确认后会把快照纠正回来。下发后只短等 8 秒回执。
struct ShortcutToggleLockIntent: AppIntent {
    static var title: LocalizedStringResource = "锁车/解锁切换"
    static var description = IntentDescription(
        "按记住的最新锁状态自动切换：已上锁就解锁，未上锁就上锁，状态太旧会自动查云端确认。可绑到 iPhone 操作按钮长按触发（设置→操作按钮→快捷指令→选本动作），息屏盲按当车钥匙用。操作按钮需 iPhone 15 Pro、15 Pro Max 及以后带操作按钮的机型，系统 iOS 17 以上；旧机型可用小组件或快捷指令。")
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // 按下立刻反馈，先知道按上了，再查状态
        ShortcutControl.pressFeedback()
        guard !ShortcutControl.lockPending else {
            throw ApiError("上次锁车指令还在确认中，等一下再按，避免反向执行")
        }
        guard LicenseCore.isAuthorized else {
            throw ApiError("还没激活：\(LicenseCore.unauthorizedMessage)")
        }
        let vin = Prefs.vin
        guard !Keychain.get("mainToken").isEmpty, !vin.isEmpty else {
            throw ApiError("还没登录：先打开 W控车登录并刷新一次车况")
        }
        // 提速快路径：快照有状态且 24 小时内、状态不矛盾，
        // 直接反向发，不查云端。防连按已在上面查过，
        // runLock 里还会再查一次并置 40 秒防连按。
        let snap = CarSnapshot.load()
        let snapAt = snap.updatedAt ?? snap.vehicleReportedAt
        if UserDefaults.standard.bool(forKey: "toggleLockFast"),
           let locked = snap.locked, !snap.lockStateStale,
           let snapAt, Date().timeIntervalSince(snapAt) < 24 * 3600 {
            let msg = try await ShortcutControl.runLock(locked: !locked, feedback: false)
            return .result(dialog: IntentDialog(stringLiteral: msg))
        }
        // 回退查云端：只查 S3/S4 最小键；失败续期后自动重试一次，
        // 仍失败不猜状态、不发指令，明确报错。
        func query() async throws -> ApiResult {
            try await ArcApi.carState(vin: vin, token: Keychain.get("tspToken"),
                                      keys: "status.S3,status.S4", timeout: 5)
        }
        var r: ApiResult? = try? await query()
        if r?.ok != true {
            let rt = Keychain.get("refreshToken")
            if !rt.isEmpty,
               let rr = try? await ArcApi.refreshTsp(vin: vin, refreshToken: rt),
               rr.ok {
                let tsp = anyText(deepFind(rr.json, keys: ["tspToken", "token", "accessToken"]))
                if !tsp.isEmpty { Keychain.set(tsp, for: "tspToken") }
                let nrt = anyText(deepFind(rr.json, keys: ["refreshToken"]))
                if !nrt.isEmpty { Keychain.set(nrt, for: "refreshToken") }
            }
            r = try? await query()
        }
        guard let r, r.ok else {
            throw ApiError("云端车况没拉到，这次没执行。打开 W控车刷新确认后再试")
        }
        guard let locked = CarState.parse(r.json).locked else {
            throw ApiError("云端锁状态不明，这次没执行。先打开 W控车刷新确认锁状态后再试")
        }
        let msg = try await ShortcutControl.runLock(locked: !locked, feedback: false)
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

struct ShortcutAcOnIntent: AppIntent {
    static var title: LocalizedStringResource = "开空调"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(
                .ac(on: true, temp: min(max(Prefs.acTemp, 16), 32)))))
    }
}

struct ShortcutAcOffIntent: AppIntent {
    static var title: LocalizedStringResource = "关空调"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(.ac(on: false, temp: Prefs.acTemp))))
    }
}

struct ShortcutFindIntent: AppIntent {
    static var title: LocalizedStringResource = "寻车"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(.find)))
    }
}

struct ShortcutTrunkIntent: AppIntent {
    static var title: LocalizedStringResource = "开后备箱"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(.trunk(open: true))))
    }
}

struct ShortcutWindowCloseIntent: AppIntent {
    static var title: LocalizedStringResource = "关车窗"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(.window(open: false))))
    }
}

struct ShortcutSocIntent: AppIntent {
    static var title: LocalizedStringResource = "查电量"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let snap = CarSnapshot.load()
        guard let soc = snap.soc else {
            return .result(dialog: "还没同步到电量，先打开 W控车刷新一次")
        }
        var s = "电量 \(Int(soc.rounded()))%"
        if let r = snap.rangeKm { s += "，续航约 \(Int(r.rounded())) 公里" }
        s += snap.locked == true ? "，已锁车" : "，未锁车"
        if snap.charging == true { s += "，充电中" }
        if let t = snap.updatedAt {
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            s += "（\(f.string(from: t)) 的数据）"
        }
        return .result(dialog: IntentDialog(stringLiteral: s))
    }
}


/// 预约备车：给快捷指令个人自动化定点触发用。温度+座椅/方向盘
/// 档位一次设好，串行下发、逐条等终态回执；某项失败继续其余项，
/// 最后明确报哪项失败/未确认，不冒充全部成功。档位 0=不调整该项
/// （不下发，避免把车上手动开的关掉）；同座加热与通风不能同开。
struct ShortcutPrepIntent: AppIntent {
    static var title: LocalizedStringResource = "预约备车"
    static var description = IntentDescription(
        "开空调并按档位开座椅加热/通风、方向盘加热。档位填 0 表示不调整该项，1/2/3 为档位。配合快捷指令自动化可每天定点自动备车。")
    static var openAppWhenRun = false

    @Parameter(title: "空调温度（16-32℃）", default: 26)
    var temperature: Int
    @Parameter(title: "主驾座椅加热档位（0不调整）", default: 0)
    var driverHeat: Int
    @Parameter(title: "主驾座椅通风档位（0不调整）", default: 0)
    var driverVent: Int
    @Parameter(title: "副驾座椅加热档位（0不调整）", default: 0)
    var passengerHeat: Int
    @Parameter(title: "副驾座椅通风档位（0不调整）", default: 0)
    var passengerVent: Int
    @Parameter(title: "方向盘加热档位（0不调整）", default: 0)
    var wheelHeat: Int

    static var parameterSummary: some ParameterSummary {
        Summary("空调 \(\.$temperature)℃，主驾加热 \(\.$driverHeat) 通风 \(\.$driverVent)，副驾加热 \(\.$passengerHeat) 通风 \(\.$passengerVent)，方向盘加热 \(\.$wheelHeat)（0=不调整）")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        func clampLevel(_ v: Int) -> Int { min(max(v, 0), 3) }
        let dh = clampLevel(driverHeat), dv = clampLevel(driverVent)
        let ph = clampLevel(passengerHeat), pv = clampLevel(passengerVent)
        let wh = clampLevel(wheelHeat)
        if dh > 0 && dv > 0 { throw ApiError("主驾座椅加热和通风不能同时开，请只填一项") }
        if ph > 0 && pv > 0 { throw ApiError("副驾座椅加热和通风不能同时开，请只填一项") }
        // 空调先下发（顺带唤醒车辆），再座椅、方向盘
        var steps: [ArcApi.Control] = [.ac(on: true, temp: min(max(temperature, 16), 32))]
        if dh > 0 { steps.append(.seatHeat(level: dh, seat: 1)) }
        if dv > 0 { steps.append(.seatVent(level: dv, seat: 1)) }
        if ph > 0 { steps.append(.seatHeat(level: ph, seat: 2)) }
        if pv > 0 { steps.append(.seatVent(level: pv, seat: 2)) }
        if wh > 0 { steps.append(.wheelHeat(level: wh)) }
        var ok: [String] = []
        var bad: [String] = []
        for step in steps {
            do {
                let msg = try await ShortcutControl.run(step)
                if msg.contains("未确认") { bad.append(msg) } else { ok.append(msg) }
            } catch {
                bad.append(error.localizedDescription)
            }
        }
        if bad.isEmpty {
            return .result(dialog: IntentDialog(stringLiteral:
                "预约备车完成：" + ok.joined(separator: "；")))
        }
        throw ApiError("预约备车未全部成功。成功：\(ok.isEmpty ? "无" : ok.joined(separator: "；"))。失败/未确认：\(bad.joined(separator: "；"))")
    }
}

struct WCarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShortcutLockIntent(),
                    phrases: ["用 \(.applicationName) 锁车"],
                    shortTitle: "锁车", systemImageName: "lock.fill")
        AppShortcut(intent: ShortcutUnlockIntent(),
                    phrases: ["用 \(.applicationName) 解锁"],
                    shortTitle: "解锁", systemImageName: "lock.open.fill")
        AppShortcut(intent: ShortcutToggleLockIntent(),
                    phrases: ["用 \(.applicationName) 切换锁车"],
                    shortTitle: "锁车/解锁切换", systemImageName: "lock.rotation")
        AppShortcut(intent: ShortcutAcOnIntent(),
                    phrases: ["用 \(.applicationName) 开空调"],
                    shortTitle: "开空调", systemImageName: "fan.fill")
        AppShortcut(intent: ShortcutFindIntent(),
                    phrases: ["用 \(.applicationName) 寻车"],
                    shortTitle: "寻车", systemImageName: "speaker.wave.2.fill")
        AppShortcut(intent: ShortcutPrepIntent(),
                    phrases: ["用 \(.applicationName) 预约备车"],
                    shortTitle: "预约备车", systemImageName: "calendar.badge.clock")
        AppShortcut(intent: ShortcutSocIntent(),
                    phrases: ["用 \(.applicationName) 查电量"],
                    shortTitle: "查电量", systemImageName: "bolt.fill")
    }
}
