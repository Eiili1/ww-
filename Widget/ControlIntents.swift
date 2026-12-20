import AppIntents
import Foundation
import UIKit
import WidgetKit

/// 小组件控车执行器：复用 App 的 ArcApi.operate，
/// token/VIN/seq/deviceId 走 App Group 共享区（SharedStore/Prefs）。
/// 读不到（未登录、没打开过新版 App 同步、或免费签名剥离 App Group）
/// 时明确报错并把原因写进快照显示，不静默失败。
enum WidgetControl {
    /// 点按轻震动：soft + 低强度，只确认「点到了」，不抢戏。
    /// 在 perform 一开始就触发，不等下发/回执，手感跟手指同步。
    /// 注意：小组件扩展进程里系统可能抑制震动，真机实测为准；
    /// 被抑制时也无副作用，动画反馈仍在。
    private static func lightHaptic() {
        let generator = UIImpactFeedbackGenerator(style: .soft)
        generator.prepare()
        generator.impactOccurred(intensity: 0.6)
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
        lightHaptic()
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
