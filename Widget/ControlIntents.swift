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

    static func run(_ control: ArcApi.Control) async throws {
        lightHaptic()
        // 安全兜底：小组件锁钮按快照状态取反，快照过期时显示已锁
        // 可能实际已手动解锁，取反发解锁会把车真打开。状态不可信
        // 时一律改发锁车（已锁再锁无害）；明确解锁走快捷指令/App 内选择。
        var control = control
        if case .lock(false) = control, CarSnapshot.load().lockStateStale {
            control = .lock(true)
        }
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
        // 不重复下发（以前图标不切换，用户以为没解锁反复点）
        let existing = CarSnapshot.load()
        if existing.pendingKey == control.key,
           let until = existing.pendingUntil, until > Date() {
            return
        }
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
