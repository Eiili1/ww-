import AppIntents
import Foundation

/// 快捷指令 / Siri：App 侧 AppIntent（小组件那套在扩展里，
/// 快捷指令 App 只能发现主 App 的意图）。无参数、不用打开 App，
/// 走同一条 ArcApi.operate 真指令；未登录明确报错不假成功。
enum ShortcutControl {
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

    /// 锁车/解锁/切换共用：短等 8 秒回执，未确认如实文案
    static func runLock(locked: Bool) async throws -> String {
        try await run(.lock(locked), maxPollSeconds: 8,
                      unconfirmedMessage: locked
                        ? "上锁已下发，车辆确认中，请看小组件/车上实际状态"
                        : "解锁已下发，车辆确认中，请看小组件/车上实际状态")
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

/// 操作按钮切换锁车：绑 iPhone 操作按钮长按触发。先拉云端真实
/// 锁状态（S4/S3）再反向执行，不用本地文件/快照记状态冒充真值；
/// 云端拉不到或状态不明绝不猜方向、不发指令。提速防系统超时：
/// 查锁状态只请求 status.S3,S4 最小键，下发后只短等 8 秒回执，
/// 没终态如实报已下发确认中（见 ShortcutControl.runLock）。
struct ShortcutToggleLockIntent: AppIntent {
    static var title: LocalizedStringResource = "锁车/解锁切换"
    static var description = IntentDescription(
        "按云端真实锁状态自动切换：已上锁就解锁，未上锁就上锁。可绑到 iPhone 操作按钮长按触发（设置→操作按钮→快捷指令→选本动作），息屏盲按当车钥匙用。")
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard LicenseCore.isAuthorized else {
            throw ApiError("还没激活：\(LicenseCore.unauthorizedMessage)")
        }
        let vin = Prefs.vin
        guard !Keychain.get("mainToken").isEmpty, !vin.isEmpty else {
            throw ApiError("还没登录：先打开 W控车登录并刷新一次车况")
        }
        var r = try await ArcApi.carState(vin: vin, token: Keychain.get("tspToken"),
                                          keys: "status.S3,status.S4", timeout: 6)
        if !r.ok {
            // tspToken 可能过期：续期后重试一次（同软件内刷新口径）
            let rt = Keychain.get("refreshToken")
            if !rt.isEmpty,
               let rr = try? await ArcApi.refreshTsp(vin: vin, refreshToken: rt),
               rr.ok {
                let tsp = anyText(deepFind(rr.json, keys: ["tspToken", "token", "accessToken"]))
                if !tsp.isEmpty { Keychain.set(tsp, for: "tspToken") }
                let nrt = anyText(deepFind(rr.json, keys: ["refreshToken"]))
                if !nrt.isEmpty { Keychain.set(nrt, for: "refreshToken") }
                r = try await ArcApi.carState(vin: vin, token: Keychain.get("tspToken"),
                                              keys: "status.S3,status.S4", timeout: 6)
            }
        }
        guard r.ok else {
            throw ApiError("云端车况没拉到（\(r.errorMessage)），这次没执行。打开 W控车刷新确认后再试")
        }
        guard let locked = CarState.parse(r.json).locked else {
            throw ApiError("云端锁状态不明，这次没执行。先打开 W控车刷新确认锁状态后再试")
        }
        let msg = try await ShortcutControl.runLock(locked: !locked)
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
