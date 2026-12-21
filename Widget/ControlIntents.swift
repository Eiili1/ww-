import AppIntents
import AudioToolbox
import Foundation
import UIKit
import WidgetKit

/// 小组件控车执行器：复用 App 的 ArcApi.operate，
/// token/VIN/seq/deviceId 走 App Group 共享区（SharedStore/Prefs）。
/// 读不到（未登录、没打开过新版 App 同步、或免费签名剥离 App Group）
/// 时明确报错并把原因写进快照显示，不静默失败。
enum WidgetControl {
    /// 点按触控反馈（v1.5.4 Yard 要求）：中等强度震动 + 一声短
    /// 提示音，在 perform 一开始触发、不等下发，手感跟手指同步。
    /// 提示音走系统声音服务（AudioServicesPlaySystemSound）：跟随
    /// 手机响铃/静音模式，响铃出声、静音不出声，音量跟铃声走，
    /// 不用读静音开关（iOS 也没有公开 API 读）。样本是自合成
    /// 880Hz 短音内嵌 base64，首次点按写临时文件注册成系统声音。
    /// 限制如实说：小组件按钮在扩展进程执行，系统可能抑制震动
    /// 和声音，出不出以实机为准；被抑制无副作用，动画反馈仍在。
    private static var tapSoundID: SystemSoundID = 0
    private static func tapFeedback() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred(intensity: 0.8)
        if tapSoundID == 0 {
            let b64 = ""
        + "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"
        + "lPw7/Q7+//4="
            if let data = Data(base64Encoded: b64) {
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("wcar-tap.wav")
                try? data.write(to: url)
                AudioServicesCreateSystemSoundID(url as CFURL, &tapSoundID)
            }
        }
        if tapSoundID != 0 { AudioServicesPlaySystemSound(tapSoundID) }
    }

    /// 指令对应的小组件钮 key（与视图 buttonKeys 一致）
    private static func buttonKey(_ control: ArcApi.Control) -> String? {
        switch control {
        case .lock: return "lock"
        case .ac: return "ac"
        case .trunk: return "trunk"
        case .find: return "find"
        case .window: return "window"
        default: return nil
        }
    }

    /// 控车保护 key/目标值（与 App 共用快照里的保护表）：
    /// 小组件下发后 App 刷新拿到云端旧值也不得打回旧状态
    private static func guardEntry(_ control: ArcApi.Control)
        -> (key: String, value: Bool)? {
        switch control {
        case .lock(let l): return ("lock", l)
        case .ac(let on, _): return ("ac", on)
        case .window(let o): return ("window", o)
        case .trunk(let o): return ("trunk", o)
        default: return nil
        }
    }

    /// 点锁前先拉云端最新锁状态（6 秒超时）。
    /// 以前快照上报超过 3 分钟就判「过期」，解锁一律改发锁车——
    /// 停着的车本来就长时间不上报，结果小组件连按几次全是锁车、
    /// 解不开，进一次 App 刷新上报时间后才恢复。拉不到返回 nil，
    /// 调用方不下发任何指令，绝不再拿旧快照乱发锁车。
    private static func fetchLatestLockState(vin: String)
        async -> (locked: Bool, reportedAt: Date?)? {
        let token = Keychain.get("tspToken")
        guard !token.isEmpty else { return nil }
        let fetched: CarState? = await withTaskGroup(of: CarState?.self) { group in
            group.addTask {
                guard let r = try? await ArcApi.carState(vin: vin, token: token),
                      r.ok else { return nil }
                return CarState.parse(r.json)
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let st = fetched, let locked = st.locked else { return nil }
        return (locked, st.reportedAt)
    }

    /// 锁钮点按计数 +1（单钮动画触发），失败/未下发时也给反馈
    private static func bumpLockTapCount(_ snap: inout CarSnapshot) {
        var counts = snap.widgetTapCounts ?? [:]
        counts["lock", default: 0] += 1
        snap.widgetTapCounts = counts
    }

    static func run(_ control: ArcApi.Control) async throws {
        tapFeedback()
        // 分享授权同查：未激活/过期/错车/被停用，小组件也控不了车
        guard LicenseCore.isAuthorized else {
            record("未激活：打开 W控车完成激活后再试", control: control, ok: false, prev: nil)
            throw ApiError("还没激活：\(LicenseCore.unauthorizedMessage)")
        }
        let vin = Prefs.vin
        guard !Keychain.get("mainToken").isEmpty, !vin.isEmpty else {
            record("未同步：打开 W控车登录并刷新车况后再试", control: control, ok: false, prev: nil)
            throw ApiError("还没同步登录信息：请打开 W控车，登录并刷新一次车况，再用小组件控车")
        }
        // 防重复点：同一指令还在执行中（pending 未过期）直接忽略，
        // 不重复下发（以前图标不切换，用户以为没解锁反复点）。
        // 锁车/解锁是同一把锁：任一方向执行中，另一方向也先忽略，
        // 等执行完图标落地再点，不让两条反向指令打架。
        let initial = CarSnapshot.load()
        let isLock: Bool = {
            if case .lock = control { return true }
            return false
        }()
        if let until = initial.pendingUntil, until > Date(),
           initial.pendingKey == control.key
            || (isLock && (initial.pendingKey ?? "").hasPrefix("4:")) {
            return
        }
        // 锁钮：意图是显示状态的反面（显示已锁点它=想解锁）。
        // 下发前先拉最新状态再决定：最新已是目标状态就不重复下发
        // （只把显示纠正过来）；不是目标才发对应指令；拉不到最新
        // 状态则一条都不发并明示，绝不按过期快照改发锁车。
        // 刚下发过锁/解锁的保护期内云端还是旧值，以保护值为准。
        if case .lock(let target) = control {
            guard let latest = await fetchLatestLockState(vin: vin) else {
                var snap = CarSnapshot.load()
                bumpLockTapCount(&snap)
                snap.lastAction = "没拉到最新锁状态，未下发指令"
                snap.lastActionAt = Date()
                snap.updatedAt = Date()
                snap.save()
                WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
                throw ApiError("没拉到最新锁状态，未下发指令：打开 W控车刷新车况后再试")
            }
            var snap = CarSnapshot.load()
            let guarded = (snap.controlGuardUntil?["lock"] ?? .distantPast) > Date()
                ? snap.controlGuardValues?["lock"] : nil
            let current = guarded ?? latest.locked
            snap.locked = current
            if guarded == nil {
                snap.vehicleReportedAt = latest.reportedAt ?? snap.vehicleReportedAt
            }
            snap.updatedAt = Date()
            if current == target {
                bumpLockTapCount(&snap)
                snap.lastAction = target ? "已是锁定状态，未重复下发"
                                         : "已是解锁状态，未重复下发"
                snap.lastActionAt = Date()
                snap.save()
                WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
                return
            }
            snap.save()
        }
        let existing = CarSnapshot.load()
        // 操作前真值（失败回滚到它，不假设一定是目标值的反面：
        // 快照已是目标值时取反会滚错方向）
        let prev = (locked: existing.locked, acOn: existing.acOn,
                    windowOpen: existing.windowOpen, trunkOpen: existing.trunkOpen)
        // 先乐观更新小组件显示（点了立刻变图标），失败再回滚
        var snap = existing
        snap.pendingKey = control.key
        snap.pendingUntil = Date().addingTimeInterval(10)
        // 只递增被点钮的计数：视图以它为单钮动画触发值，
        // 其它钮不变、不会跟着动。失败回滚状态但不回滚计数，
        // 回滚那一下同样有过渡动画，看得出变回去了。
        if let key = buttonKey(control) {
            var counts = snap.widgetTapCounts ?? [:]
            counts[key, default: 0] += 1
            snap.widgetTapCounts = counts
        }
        switch control {
        case .lock(let l): snap.locked = l
        case .ac(let on, _): snap.acOn = on
        case .window(let o): snap.windowOpen = o
        case .trunk(let o): snap.trunkOpen = o
        default: break
        }
        if let g = guardEntry(control) {
            var values = snap.controlGuardValues ?? [:]
            var untils = snap.controlGuardUntil ?? [:]
            values[g.key] = g.value
            untils[g.key] = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) + 90)
            snap.controlGuardValues = values
            snap.controlGuardUntil = untils
        }
        snap.lastAction = "\(control.name)：已发送，执行中…"
        snap.lastActionAt = Date()
        snap.updatedAt = Date()
        snap.save()
        WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
        do {
            // 只等下发、不等车辆回执：perform 一返回系统就落地乐观图标，
            // 以前等回执最长 18 秒，空调/后备箱/寻车点了像没反应。
            // 下发失败仍抛错回滚；已下发后车辆终态靠 App 刷新纠正。
            let msg = try await ArcApi.operate(control, vin: vin,
                                               waitReceipt: false) { _ in }
            record(msg.message, control: control, ok: true, prev: prev)
        } catch {
            let m = (error as? ApiError)?.message ?? error.localizedDescription
            record(m, control: control, ok: false, prev: prev)
            throw ApiError(m)
        }
    }

    private static func record(_ text: String, control: ArcApi.Control, ok: Bool,
                               prev: (locked: Bool?, acOn: Bool?,
                                      windowOpen: Bool?, trunkOpen: Bool?)?) {
        var snap = CarSnapshot.load()
        snap.lastAction = text
        snap.lastActionAt = Date()
        snap.pendingKey = nil
        snap.pendingUntil = nil
        if !ok {
            // 失败回滚到操作前真值（无 prev 时才取反兜底），不误导
            switch control {
            case .lock(let l): snap.locked = prev?.locked ?? !l
            case .ac(let on, _): snap.acOn = prev?.acOn ?? !on
            case .window(let o): snap.windowOpen = prev?.windowOpen ?? !o
            case .trunk(let o): snap.trunkOpen = prev?.trunkOpen ?? !o
            default: break
            }
        }
        if let g = guardEntry(control) {
            var values = snap.controlGuardValues ?? [:]
            var untils = snap.controlGuardUntil ?? [:]
            if ok {
                values[g.key] = g.value
                untils[g.key] = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) + 90)
            } else {
                values.removeValue(forKey: g.key)
                untils.removeValue(forKey: g.key)
            }
            snap.controlGuardValues = values.isEmpty ? nil : values
            snap.controlGuardUntil = untils.isEmpty ? nil : untils
        }
        snap.updatedAt = Date()
        if ok {
            // 乐观更新锁车/空调状态，保护期内 App 刷新旧值不打回
            switch control {
            case .lock(let l): snap.locked = l
            case .ac(let on, _): snap.acOn = on
            case .window(let o): snap.windowOpen = o
            case .trunk(let o): snap.trunkOpen = o
            default: break
            }
            snap.ready = true
        }
        snap.save()
        WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
    }
}

struct LockCarIntent: AppIntent {
    static var title: LocalizedStringResource = "锁车/解锁"
    static var description = IntentDescription("在桌面小组件上锁车或解锁")

    @Parameter(title: "锁车")
    var lock: Bool

    init() { lock = true }
    init(lock: Bool) { self.lock = lock }

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.lock(lock))
        return .result()
    }
}

struct AcCarIntent: AppIntent {
    static var title: LocalizedStringResource = "开/关空调"
    static var description = IntentDescription("在桌面小组件上开或关空调（用 App 里设定的温度）")

    @Parameter(title: "开空调")
    var on: Bool

    init() { on = true }
    init(on: Bool) { self.on = on }

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.ac(on: on, temp: min(max(Prefs.acTemp, 16), 32)))
        return .result()
    }
}

struct FindCarIntent: AppIntent {
    static var title: LocalizedStringResource = "寻车"
    static var description = IntentDescription("在桌面小组件上寻车（鸣笛闪灯）")

    init() {}

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.find)
        return .result()
    }
}

struct WindowCarIntent: AppIntent {
    static var title: LocalizedStringResource = "开/关车窗"
    static var description = IntentDescription("在桌面小组件上开窗或关窗")

    @Parameter(title: "开窗")
    var open: Bool

    init() { open = false }
    init(open: Bool) { self.open = open }

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.window(open: open))
        return .result()
    }
}

struct TrunkCarIntent: AppIntent {
    static var title: LocalizedStringResource = "开/关后备箱"
    static var description = IntentDescription("在桌面小组件上开或关后备箱")

    @Parameter(title: "开后备箱")
    var open: Bool

    init() { open = true }
    init(open: Bool) { self.open = open }

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.trunk(open: open))
        return .result()
    }
}
