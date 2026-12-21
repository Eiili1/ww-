import Foundation
import SwiftUI

/// App 与小组件共享的车况快照（App Group）
struct CarSnapshot: Codable, Equatable {
    var soc: Double?
    var rangeKm: Double?
    var odoKm: Double?
    var locked: Bool?
    var acOn: Bool?
    var windowOpen: Bool?
    var charging: Bool?
    /// 中号小组件充电曲线模块（v1.4.9）：实时功率 kW / 剩余分钟 /
    /// 充电上限 % / 本次充电功率采样（kW，最多 36 点）。
    /// 只在真充电时有值，未充电一律 nil，模块隐藏不占位；
    /// 云端没给的字段保持 nil，不编数据。
    var chargePowerKw: Double?
    var chargeLeftMin: Double?
    var chargeLimit: Double?
    var chargeCurveKw: [Double]?
    var chargeCurveAt: Date?
    var speedKmh: Double?
    /// 四轮胎压 kPa（LF RF LB RB），中号小组件车图下显示
    var tiresKpa: [Double?]?
    /// 车内/车外温度 ℃，中号小组件车图下显示
    var insideTemp: Double?
    var outsideTemp: Double?
    /// 逆地理编码后的车辆位置地址（App 刷新时写入）
    var address: String?
    var modelName: String?
    /// App 已登录并同步过 token/VIN，小组件可直接控车
    var ready: Bool?
    /// 小组件最近一次操作结果（成功/失败原文），底部提示显示几秒后自动消失
    var lastAction: String?
    var lastActionAt: Date?
    var updatedAt: Date?
    /// 车辆数据上报时间（statusDataSendTime）：判断锁状态是否过期用。
    /// updatedAt 是快照写入时间，不能拿它判断车辆状态新不新。
    var vehicleReportedAt: Date?
    /// 单调递增版本号：多候选共享区里取 rev 最大的一份。
    /// 以前按 updatedAt 取最新，小组件乐观更新不改 updatedAt，
    /// 旧共享区里 updatedAt 更新的旧状态会盖掉乐观状态，
    /// 表现为点了锁车图标不切换、空调像没反应。
    var rev: Int?
    /// 小组件指令执行中标记（防重复点）：同指令未过期直接忽略
    var pendingKey: String?
    var pendingUntil: Date?
    /// 后备箱开关状态（小组件乐观切换）
    var trunkOpen: Bool?
    /// 软件内自定义的小组件按钮（lock/ac/trunk/find/window），nil=默认
    var widgetButtons: [String]?
    /// 小组件外观：smart 智能 / transparent 透明 / dark 深色，nil=智能
    var widgetStyle: String?
    /// 小组件布局样式：classic 经典 / capsule 胶囊(中) / diagonal 斜切(小)
    /// / ticket 票据(中) / tire 胎压(大) / sticker 贴纸(小)，nil=经典。
    /// 尺寸不匹配时回经典布局，不裁剪硬套。
    var widgetLayout: String?
    /// 按尺寸（small/medium/large）的小组件自定义：样式/车图大小/
    /// 按钮大小/显示数据开关。nil 时回退旧 widgetLayout 单选口径。
    var widgetSizeConfigs: [String: WidgetSizeConfig]?
    /// 小组件每个钮各自的点按计数（lock/ac/trunk/find/window）。
    /// 只递增被点的那个钮，视图拿它当单钮动画触发值：
    /// 其它钮计数不变，timeline 刷新时不会跟着一起动（防串钮动画）。
    var widgetTapCounts: [String: Int]?
    /// 刚下发控车指令的短期保护（lock/ac/window/trunk -> 目标值/到期时间）。
    /// 云端车况上报常慢半拍：保护期内刷新拿到旧值不得覆盖界面/小组件
    /// 的下发值，否则软件里解锁了、退回主页小组件还显示上锁。
    /// App 与小组件共用同一份保护，谁下发谁写、失败谁清。
    var controlGuardValues: [String: Bool]?
    var controlGuardUntil: [String: Date]?

    /// 真实组名运行时解析（AltStore/SideStore 重签会改名，见 SharedStore）
    static var suiteName: String { SharedStore.suiteName }
    private static let key = "carSnapshot"

    /// App Group 共享区是否真的可用。
    /// 注意：UserDefaults(suiteName:) 没有 entitlement 时也可能返回非 nil，
    /// 但写进去的是自己沙盒里的孤岛、对方读不到，所以必须写读探针验证
    /// 「写得进且读得回」——不过探针只能证明本进程能用共享区，
    /// 对方进程是否同一共享区，取决于签名时 entitlement 是否被保留。
    static var groupWritable: Bool {
        // 必须先有 entitlement：没 entitlement 时 UserDefaults(suiteName:)
        // 写读探针照样通过（写进自己沙盒孤岛），会误报"已同步"
        guard SharedStore.groupEntitled,
              let suite = UserDefaults(suiteName: suiteName) else { return false }
        let probeKey = "groupProbe"
        let token = UUID().uuidString
        suite.set(token, forKey: probeKey)
        return suite.string(forKey: probeKey) == token
    }

    static func load() -> CarSnapshot {
        // 遍历全部候选共享区（主 App/小组件解析出的组名可能不同），
        // 取 rev 最大的一份（rev 相同再比 updatedAt）
        var best: CarSnapshot?
        var candidates: [CarSnapshot] = []
        for suite in SharedStore.allSuites {
            if let d = suite.data(forKey: key),
               let s = try? JSONDecoder().decode(CarSnapshot.self, from: d) {
                candidates.append(s)
            }
        }
        if let d = UserDefaults.standard.data(forKey: key),
           let s = try? JSONDecoder().decode(CarSnapshot.self, from: d) {
            candidates.append(s)
        }
        best = candidates.max {
            (($0.rev ?? 0), ($0.updatedAt ?? .distantPast))
                < (($1.rev ?? 0), ($1.updatedAt ?? .distantPast))
        }
        if let best, best.soc != nil { return best }
        return candidates.first(where: { $0.soc != nil }) ?? best ?? CarSnapshot()
    }

    func save() {
        var copy = self
        // rev 在现有最大值上 +1，保证这次写入在所有共享区里都是最新
        copy.rev = max(copy.rev ?? 0, CarSnapshot.load().rev ?? 0) + 1
        guard let d = try? JSONEncoder().encode(copy) else { return }
        // 写进全部有 entitlement 的候选组，小组件无论解析出哪个组名都能读到；
        // synchronize 落盘：退回主页立刻看小组件时不能还读到旧快照
        SharedStore.allSuites.forEach { $0.set(d, forKey: Self.key); $0.synchronize() }
        UserDefaults.standard.set(d, forKey: Self.key)
        UserDefaults.standard.synchronize()
    }
}

extension CarSnapshot {
    /// 锁状态是否需要提示确认（v1.4.7 与 App 同口径）：信任最后
    /// 一次上报状态，上报时间旧不再标「待确认」；只有没锁状态数据、
    /// 或已锁但后备箱开着这种自相矛盾才算异常。小组件点锁钮本来
    /// 就是直接按反方向意图执行、执行时先拉云端最新状态再决定，
    /// 拉不到不下发并明示（见 WidgetControl.run）。
    var lockStateStale: Bool {
        guard let locked else { return true }
        return locked && trunkOpen == true
    }
}

/// 单个尺寸小组件的自定义配置（软件内二级菜单里改）。
struct WidgetSizeConfig: Codable, Equatable {
    var layout: String?
    /// 车图缩放 0.7–1.25，nil=1
    var carScale: Double?
    /// 按钮缩放 0.8–1.25，nil=1
    var buttonScale: Double?
    /// 显示开关：soc/range/bar/status/address/tire/odo/car/buttons，
    /// 缺省（nil 或无此键）=显示
    var show: [String: Bool]?
    /// 车图位置偏移（pt，左右/上下），nil=0
    var carOffsetX: Double?
    var carOffsetY: Double?
    /// 快捷按钮上下偏移（pt），nil=0
    var buttonOffsetY: Double?
    /// 电量/续航数据缩放 0.8–1.3 与位置偏移，nil=1/0
    var dataScale: Double?
    var dataOffsetX: Double?
    var dataOffsetY: Double?
    /// 电量字体粗细 0细/1常规/2中等/3半粗/4粗/5特粗，nil=3（原半粗）
    var socWeight: Int?
    /// 快捷按钮左右偏移、续航相对电量基准的额外偏移/缩放（v1.2.4 元素点选调节）
    var buttonOffsetX: Double?
    var rangeOffsetX: Double?
    var rangeOffsetY: Double?
    var rangeScale: Double?
    /// 模块化调节（v1.3.0）：soc/range/car/charge/location/buttons/feedback
    /// 各模块的位置/大小，电量续航另有粗细、快捷按钮另有间距。
    /// nil 时由旧字段迁移（见 WidgetModules.swift）。
    var modules: [String: WidgetModuleConfig]?
    /// 快捷按钮小模块格子（v1.3.3）：有几个按钮就几个格子，
    /// 每格放一个功能（lock/ac/trunk/find/window）或空（nil=空格），
    /// 格子之间可交换位置。nil 时由旧全局顺序迁移。
    var buttonSlots: [String?]?

    func shows(_ key: String) -> Bool { show?[key] ?? true }
    var carScaleValue: CGFloat { CGFloat(min(max(carScale ?? 1, 0.5), 1.6)) }
    var buttonScaleValue: CGFloat { CGFloat(min(max(buttonScale ?? 1, 0.6), 1.5)) }
    var carDX: CGFloat { CGFloat(min(max(carOffsetX ?? 0, -60), 60)) }
    var carDY: CGFloat { CGFloat(min(max(carOffsetY ?? 0, -60), 60)) }
    var buttonDY: CGFloat { CGFloat(min(max(buttonOffsetY ?? 0, -40), 40)) }
    var dataScaleValue: CGFloat { CGFloat(min(max(dataScale ?? 1, 0.6), 1.8)) }
    var dataDX: CGFloat { CGFloat(min(max(dataOffsetX ?? 0, -50), 50)) }
    var dataDY: CGFloat { CGFloat(min(max(dataOffsetY ?? 0, -50), 50)) }
    var buttonDX: CGFloat { CGFloat(min(max(buttonOffsetX ?? 0, -40), 40)) }
    var rangeDX: CGFloat { CGFloat(min(max(rangeOffsetX ?? 0, -50), 50)) }
    var rangeDY: CGFloat { CGFloat(min(max(rangeOffsetY ?? 0, -50), 50)) }
    var rangeScaleValue: CGFloat { CGFloat(min(max(rangeScale ?? 1, 0.6), 1.8)) }
    var socWeightValue: Int { min(max(socWeight ?? 3, 0), 5) }
    var socFontWeight: Font.Weight {
        [.light, .regular, .medium, .semibold, .bold, .heavy][socWeightValue]
    }
}

extension CarSnapshot {
    /// 各尺寸可选样式（经典款各尺寸都有）
    static func widgetLayouts(forSize size: String) -> [String] {
        switch size {
        case "small": return ["classic", "diagonal", "sticker"]
        case "medium": return ["classic", "capsule", "ticket"]
        default: return ["classic", "tire"]
        }
    }
    static func widgetLayoutName(_ layout: String) -> String {
        ["classic": "经典", "capsule": "胶囊", "diagonal": "斜切渐变",
         "ticket": "票据", "tire": "胎压面板", "sticker": "贴纸"][layout] ?? layout
    }
    /// 取某尺寸配置：有新配置用新配置；没有则把旧单选样式
    /// （尺寸匹配时）当该尺寸样式，其余默认，保证升级不丢选择。
    func widgetConfig(size: String) -> WidgetSizeConfig {
        // 独立配置存储优先：车况快照每 5 秒刷新重写，配置混在快照里
        // 会被刷新覆盖（Yard 实测调节后返回上一级变回默认）。
        if var c = WidgetConfigStore.load()[size] {
            if let l = c.layout,
               !Self.widgetLayouts(forSize: size).contains(l) {
                c.layout = "classic"
            }
            return c
        }
        if var c = widgetSizeConfigs?[size] {
            if let l = c.layout,
               !Self.widgetLayouts(forSize: size).contains(l) {
                c.layout = "classic"
            }
            return c
        }
        var c = WidgetSizeConfig()
        if let l = widgetLayout,
           Self.widgetLayouts(forSize: size).contains(l) {
            c.layout = l
        }
        return c
    }
}


/// 小组件自定义配置独立存储（与车况快照分开的 key）：
/// 快照刷新只写 carSnapshot，永远碰不到这里，调节结果不会被覆盖。
enum WidgetConfigStore {
    private static let key = "widgetSizeConfigsV2"
    static func load() -> [String: WidgetSizeConfig] {
        for suite in SharedStore.allSuites {
            if let d = suite.data(forKey: key),
               let c = try? JSONDecoder().decode(
                   [String: WidgetSizeConfig].self, from: d) {
                return c
            }
        }
        if let d = UserDefaults.standard.data(forKey: key),
           let c = try? JSONDecoder().decode(
               [String: WidgetSizeConfig].self, from: d) {
            return c
        }
        return [:]
    }
    static func save(_ all: [String: WidgetSizeConfig]) {
        guard let d = try? JSONEncoder().encode(all) else { return }
        SharedStore.allSuites.forEach { $0.set(d, forKey: key); $0.synchronize() }
        UserDefaults.standard.set(d, forKey: key)
        UserDefaults.standard.synchronize()
    }
}

extension CarSnapshot {
    /// 写入充电模块字段（App 同步与小组件自拉共用同一口径）：
    /// 未充电清空全部字段（模块隐藏）；充电时功率/剩余/上限以
    /// 本次真值为准（云端没给就 nil、不留旧值冒充），曲线点
    /// 最多每 50 秒追加一个（App 5 秒轮询/小组件频繁 reload
    /// 不把曲线挤成一团），上限 36 点；刚开始充电（上一份
    /// 不是充电中）曲线重新起一条，不接上一次的。
    mutating func updateChargeFields(charging: Bool?, powerKw: Double?,
                                     leftMin: Double?, limit: Double?,
                                     curve: [Double]? = nil,
                                     at date: Date = Date()) {
        // 云端没给充电状态（nil）时保留上一份，不误清曲线；
        // 明确未充电才清空、模块隐藏。
        guard charging != nil else { return }
        guard charging == true else {
            chargePowerKw = nil; chargeLeftMin = nil
            chargeLimit = nil; chargeCurveKw = nil; chargeCurveAt = nil
            return
        }
        let wasCharging = self.charging == true
        chargePowerKw = powerKw.map { ($0 * 10).rounded() / 10 }
        chargeLeftMin = leftMin.flatMap { $0 > 0 ? $0.rounded() : nil }
        chargeLimit = limit
        if let curve, !curve.isEmpty {
            // App 有完整采样时以它为准（已抽稀到 36 点内）
            chargeCurveKw = Array(curve.suffix(36))
            chargeCurveAt = date
        } else if let kw = chargePowerKw {
            var pts = wasCharging ? (chargeCurveKw ?? []) : []
            let due = chargeCurveAt.map {
                date.timeIntervalSince($0) >= 50 } ?? true
            if pts.isEmpty || due {
                pts.append(kw)
                chargeCurveKw = Array(pts.suffix(36))
                chargeCurveAt = date
            }
        }
    }
}
