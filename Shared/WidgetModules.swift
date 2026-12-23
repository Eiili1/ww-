import Foundation
import SwiftUI

/// 小组件模块化调节（v1.3.0 起，v1.4.9 Yard 改规矩）：
/// 模块——电量百分比 / 续航里程 / 车图 / 充电功率（仅中号）/
/// 位置 / 快捷按钮 / 反馈。保持三层：背景最下、车图中间当
/// 底图、功能模块最上（车图可放大盖满、永远不盖功能模块）。
/// v1.4.9 起关掉模块互锁，v1.5.62 起再去掉画布边界钳制：
/// 所有模块（车图/电量/续航/胎压/位置/快捷/充电功率等）
/// 都可以互相重叠、超出小组件边界、只露一部分，超出部分
/// 预览与桌面一致裁剪。车图框比实际车图大时不用再缩小
/// 尺寸才能挪。调丢了用「恢复本尺寸默认」找回。
/// 每个模块的设置都一样：上下位置、左右位置、尺寸大小；
/// 电量/续航另加字体大小和字体粗细（两项分开），
/// 充电功率另加字体大小，快捷按钮另加按钮间距。
///
/// 实现口径：预览与桌面小组件共用同一套设计坐标（小 168×164、
/// 中 330×164、大 330×330），桌面按实际尺寸等比映射。
/// 模块框 = 基础框按尺寸缩放（中心锚点）+ 左右/上下偏移。

struct WidgetModuleConfig: Codable, Equatable {
    var dx: Double?
    var dy: Double?
    var scale: Double?
    /// 电量/续航字体粗细 0细/1常规/2中等/3半粗/4粗/5特粗
    var weight: Int?
    /// 电量/续航/充电功率字体大小倍率（与模块尺寸大小分开：
    /// 尺寸调框内整体，字体大小只调文字本身、框不变）
    var fontScale: Double?
    /// 快捷按钮间距（pt）
    var spacing: Double?
    /// 胎压模块排布（v1.4.9）：0 横排四轮（默认）/ 1 四轮 2×2
    var tireStyle: Int?

    var dxValue: CGFloat { CGFloat(dx ?? 0) }
    var dyValue: CGFloat { CGFloat(dy ?? 0) }
    var scaleValue: CGFloat { CGFloat(scale ?? 1) }
    var weightValue: Int { min(max(weight ?? 3, 0), 5) }
    var fontWeight: Font.Weight {
        [.light, .regular, .medium, .semibold, .bold, .heavy][weightValue]
    }
    var spacingValue: CGFloat { CGFloat(min(max(spacing ?? 8, 0), 24)) }
    var fontScaleValue: CGFloat { CGFloat(min(max(fontScale ?? 1, 0.6), 1.6)) }
    var tireStyleValue: Int { tireStyle == 1 ? 1 : 0 }
}

enum WidgetModules {
    /// 模块顺序（调节页第一排就按这个顺序）
    static let order = ["soc", "range", "car", "charge",
                        "location", "buttons", "feedback", "tire"]
    static func name(_ key: String) -> String {
        ["soc": "电量百分比", "range": "续航里程", "car": "车图",
         "charge": "充电功率",
         "location": "位置", "buttons": "快捷按钮", "feedback": "反馈",
         "tire": "胎压"][key] ?? key
    }

    static func canvas(size: String) -> CGSize {
        switch size {
        case "small": return CGSize(width: 168, height: 164)
        case "medium": return CGSize(width: 330, height: 164)
        default: return CGSize(width: 330, height: 330)
        }
    }

    /// 该尺寸/样式下实际存在的模块（没显示的行不摆假模块：
    /// 小号/胶囊/斜切/胎压款没有位置行，斜切没有快捷按钮）。
    static func present(size: String, layout: String,
                        cfg: WidgetSizeConfig) -> [String] {
        order.filter { key in
            switch key {
            case "soc": return cfg.shows("soc")
            case "range": return cfg.shows("range")
            case "car": return cfg.shows("car")
            case "charge":
                // 充电功率只在中号电量与车图中间的空位（v1.4.9）；
                // 未充电时模块隐藏（渲染层判），调节页仍可调位置
                return size == "medium" && cfg.shows("charge")
            case "location":
                return cfg.shows("address")
                    && ((size == "medium" && layout != "capsule")
                        || (size == "large" && layout == "classic"))
            case "tire":
                // 胎压独立模块（v1.4.9 从反馈拆出）：中号经典/票据
                // 与大号经典；小号贴纸/大号胎压款保持原样不拆。
                return cfg.shows("tire")
                    && ((size == "medium" && layout != "capsule")
                        || (size == "large" && layout == "classic"))
            case "buttons":
                return cfg.shows("buttons") && layout != "diagonal"
            case "feedback":
                // 反馈行还要给操作回执让位：经典/票据/贴纸即使
                // 关了状态行，回执出现时也占这块地，不盖别人
                return cfg.shows("status")
                    || ["classic", "ticket", "sticker"].contains(layout)
            default: return false
            }
        }
    }

    /// 各模块基础框（设计坐标，默认互不重合；v1.5.62 框贴合
    /// 实际内容：反馈文字框 168/302→96、续航 84/96→72，
    /// 左缘不变默认位置不漂；电量含电量条、位置地址可长、
    /// 胎压四值、充电功率四行、按钮整行本就贴合不收）。
    /// 电量框含电量条、反馈框含胎压/状态卡、位置框含总里程、
    /// 续航框含贴纸胎压/斜切标签——框内就是全部显示地方。
    static func baseRects(size: String, layout: String) -> [String: CGRect] {
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: x, y: y, width: w, height: h)
        }
        switch (size, layout) {
        case ("small", "sticker"):
            return ["feedback": r(14, 10, 92, 24), "soc": r(14, 42, 62, 40),
                    "range": r(14, 84, 62, 28), "car": r(82, 40, 72, 62),
                    "buttons": r(14, 118, 140, 36)]
        case ("small", "diagonal"):
            return ["soc": r(14, 14, 76, 42), "range": r(14, 92, 72, 38),
                    "car": r(92, 78, 62, 38), "feedback": r(14, 136, 120, 18)]
        case ("small", _):
            return ["soc": r(14, 12, 64, 42), "range": r(14, 56, 64, 22),
                    "car": r(82, 18, 72, 58), "feedback": r(14, 92, 96, 18),
                    "buttons": r(14, 118, 140, 36)]
        case ("medium", "capsule"):
            return ["soc": r(14, 10, 84, 46), "range": r(14, 58, 72, 22),
                    "car": r(172, 10, 144, 62), "charge": r(102, 8, 68, 74),
                    "feedback": r(14, 84, 96, 18),
                    "buttons": r(14, 112, 302, 38)]
        case ("medium", "ticket"):
            return ["soc": r(14, 12, 96, 46), "range": r(14, 60, 72, 22),
                    "car": r(216, 12, 100, 58), "charge": r(114, 10, 96, 72),
                    "feedback": r(14, 86, 96, 18), "tire": r(166, 86, 150, 18),
                    "location": r(14, 106, 190, 16),
                    "buttons": r(14, 126, 190, 32)]
        case ("medium", _):
            return ["soc": r(14, 10, 84, 46), "range": r(14, 58, 72, 22),
                    "car": r(172, 10, 144, 66), "charge": r(102, 8, 68, 74),
                    "feedback": r(14, 84, 96, 18), "tire": r(186, 84, 130, 18),
                    "location": r(14, 104, 302, 16),
                    "buttons": r(14, 124, 302, 34)]
        case ("large", "tire"):
            return ["car": r(36, 58, 96, 196), "soc": r(170, 16, 76, 42),
                    "range": r(170, 60, 76, 22),
                    "feedback": r(170, 92, 146, 110),
                    "buttons": r(170, 220, 146, 88)]
        default:
            return ["soc": r(14, 16, 96, 48), "range": r(14, 66, 72, 24),
                    "car": r(154, 16, 162, 72), "feedback": r(14, 104, 96, 20),
                    "location": r(14, 128, 302, 38), "tire": r(14, 176, 160, 20),
                    "buttons": r(14, 276, 302, 40)]
        }
    }

    static func scaleRange(_ key: String) -> ClosedRange<Double> {
        // v1.5.62 尺寸范围放宽，配合无边界位置自由排版
        if key == "car" { return 0.4...3.0 }
        return key == "buttons" ? 0.5...1.8 : 0.4...2.0
    }

    /// 快捷按钮小模块格子数：有几个按钮就几个格子
    static func buttonSlotCount(size: String, layout: String) -> Int {
        switch layout {
        case "diagonal": return 0
        case "sticker", "ticket": return 2
        case "capsule": return 3
        default: return size == "small" ? 3 : 4
        }
    }

    /// 解析快捷按钮格子：有新格子配置用新的（空格保留）；
    /// 没有则由旧全局按钮顺序迁移，升级不丢已排好的顺序。
    static func buttonSlots(size: String, layout: String,
                            cfg: WidgetSizeConfig,
                            fallback: [String]?) -> [String?] {
        let n = buttonSlotCount(size: size, layout: layout)
        guard n > 0 else { return [] }
        let all = ["lock", "unlock", "lockonly", "ac", "trunk", "find", "window"]
        if let saved = cfg.buttonSlots {
            var out = saved.map { $0.flatMap { all.contains($0) ? $0 : nil } }
            while out.count < n { out.append(nil) }
            return Array(out.prefix(n))
        }
        var keys = (fallback ?? ["lock", "ac", "trunk", "find"])
            .filter { all.contains($0) }
        if keys.isEmpty { keys = ["lock", "ac", "trunk", "find"] }
        if layout == "sticker" || layout == "ticket" { keys = ["lock", "ac"] }
        var out: [String?] = Array(keys.prefix(n)).map { $0 }
        while out.count < n { out.append(nil) }
        return out
    }

    /// 模块实际框：基础框按尺寸缩放（中心锚点）+ 偏移
    static func rects(size: String, layout: String,
                      cfg: WidgetSizeConfig) -> [String: CGRect] {
        let base = baseRects(size: size, layout: layout)
        var out: [String: CGRect] = [:]
        for key in present(size: size, layout: layout, cfg: cfg) {
            guard let b = base[key] else { continue }
            let m = cfg.module(key)
            let w = b.width * m.scaleValue
            // 胎压 2×2 需要两行高：框高自动长到 34pt（中心锚点），
            // 横排保持单行高；切换排布不用再手动拉尺寸。
            let h = key == "tire" && m.tireStyleValue == 1
                ? max(b.height * m.scaleValue, 34 * m.scaleValue)
                : b.height * m.scaleValue
            out[key] = CGRect(x: b.midX - w / 2 + m.dxValue,
                              y: b.midY - h / 2 + m.dyValue,
                              width: w, height: h)
        }
        return out
    }

    /// v1.5.62：不再校验画布边界，所有模块位置/尺寸合法，
    /// 允许出界只露一部分、互相重叠。保留函数签名兼容调用处。
    static func isCarValid(size: String, layout: String,
                           cfg: WidgetSizeConfig) -> Bool { true }

    static func isModuleValid(_ key: String, size: String,
                              layout: String,
                              cfg: WidgetSizeConfig) -> Bool { true }

    static func isOthersValid(size: String, layout: String,
                              cfg: WidgetSizeConfig) -> Bool { true }

    static func isValid(size: String, layout: String,
                        cfg: WidgetSizeConfig) -> Bool { true }
}

extension WidgetSizeConfig {
    /// 取某模块配置：有新模块配置用新的；没有则由旧字段迁移，
    /// 升级不丢已调好的位置/大小/粗细。
    func module(_ key: String) -> WidgetModuleConfig {
        if let m = modules?[key] { return m }
        switch key {
        case "soc":
            return WidgetModuleConfig(dx: dataOffsetX, dy: dataOffsetY,
                                      scale: dataScale, weight: socWeight)
        case "range":
            // 旧版续航嵌在数据列里：有效偏移/缩放是两层叠加
            return WidgetModuleConfig(
                dx: (dataOffsetX ?? 0) + (rangeOffsetX ?? 0),
                dy: (dataOffsetY ?? 0) + (rangeOffsetY ?? 0),
                scale: (dataScale ?? 1) * (rangeScale ?? 1), weight: 2)
        case "car":
            return WidgetModuleConfig(dx: carOffsetX, dy: carOffsetY,
                                      scale: carScale)
        case "buttons":
            return WidgetModuleConfig(dx: buttonOffsetX, dy: buttonOffsetY,
                                      scale: buttonScale, spacing: 8)
        default:
            return WidgetModuleConfig(weight: 2)
        }
    }

    /// 把全部模块物化进 modules（编辑任一模块前先调用，
    /// 免得其余模块的旧迁移值丢失）。v1.5.7 修：旧版保存的
    /// modules 字典里没有后来新增的模块键（胎压 tire /
    /// 充电功率 charge），以前只在 modules 为 nil 时物化，
    /// 缺键时各处 `modules?[key]?.字段 = 值` 的可选链赋值
    /// 被静默吞掉——胎压横排/2×2 切换没反应、胎压位置
    /// 滑杆调不动就是这个根源。现在缺哪个键补哪个键
    /// （补迁移/默认值），已有的原样保留。
    mutating func materializeModules() {
        var all = modules ?? [:]
        for key in WidgetModules.order where all[key] == nil {
            all[key] = module(key)
        }
        modules = all
    }

    /// v1.5.62：渲染前只物化模块键，不再把出界模块收回
    /// 画布——用户调的出界/重叠位置原样保留，预览与桌面
    /// 一致裁剪超出部分。
    func sanitized(size: String, layout: String) -> WidgetSizeConfig {
        var c = self
        c.materializeModules()
        return c
    }
}

/// 中号小组件充电功率模块（v1.5.1 纯文字，桌面与软件内预览
/// 共用）：背景透明、无卡片底、无图标无图表，直接文字排版
/// 在小组件背景上——实时功率大字、需求功率（云端没上报
/// 整行省略）、剩余时间（没给就显示充电上限，再没有只写
/// 「充电中」，不编数据）。未充电桌面不渲染；placeholder 只
/// 给调节页预览占位调位置，明示充电时显示。
struct ChargeTextModuleView: View {
    var powerKw: Double?
    var demandKw: Double?
    var leftMin: Double?
    var limit: Double?
    var ink: Color
    var ink2: Color
    var accent: Color
    var k: CGFloat = 1
    /// 独立字号倍率（v1.5.3）：与模块整体尺寸 k 分开，
    /// 整体尺寸调模块框/间距，字号只调四行文字。
    var fontScale: CGFloat = 1
    var placeholder: Bool = false

    private var shownPower: Double? {
        powerKw ?? (placeholder ? 42.6 : nil)
    }
    private var shownDemand: Double? {
        demandKw ?? (placeholder && powerKw == nil ? 45.0 : nil)
    }
    private var bottomText: String {
        if placeholder && powerKw == nil { return "充电时显示" }
        if let leftMin, leftMin > 0 {
            return leftMin >= 60
                ? "还剩 \(Int(leftMin) / 60)小时\(Int(leftMin) % 60)分"
                : "还剩 \(Int(leftMin.rounded())) 分钟"
        }
        if let limit, limit > 0, limit < 100 {
            return "充至 \(Int(limit.rounded()))%"
        }
        return "充电中"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1 * k * fontScale) {
            Text("实时功率")
                .font(.system(size: 10 * k * fontScale, weight: .medium,
                              design: .rounded))
                .foregroundColor(ink2)
            HStack(alignment: .firstTextBaseline, spacing: 2 * k * fontScale) {
                Text(shownPower.map { String(format: "%.1f", $0) } ?? "--")
                    .font(.system(size: 20 * k * fontScale, weight: .bold,
                                  design: .rounded))
                    .foregroundColor(ink)
                Text("kW")
                    .font(.system(size: 10 * k * fontScale, weight: .semibold,
                                  design: .rounded))
                    .foregroundColor(accent)
            }.lineLimit(1).minimumScaleFactor(0.5)
            if let shownDemand {
                Text("需求 \(String(format: "%.1f", shownDemand)) kW")
                    .font(.system(size: 11 * k * fontScale, weight: .medium,
                                  design: .rounded))
                    .foregroundColor(ink2)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            Text(bottomText)
                .font(.system(size: 11 * k * fontScale, weight: .semibold,
                              design: .rounded))
                .foregroundColor(ink)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .opacity(placeholder && powerKw == nil ? 0.55 : 1)
    }
}

/// 胎压独立模块（v1.4.9 从反馈拆出，桌面与预览共用）：
/// 默认四轮全显，横排一行或 2×2 两行（调节页切换）。
/// 顺序左前/右前/左后/右后，单位 bar；超过 3.2 或低于
/// 2.0 红字（与主页胎压口径一致）。背景透明、无卡片底。
struct TireModuleView: View {
    var tiresKpa: [Double?]?
    var style: Int          // 0 横排 / 1 2×2
    var ink: Color
    var ink2: Color
    var red: Color
    var k: CGFloat = 1

    private func bar(_ i: Int) -> String {
        guard let t = tiresKpa, i < t.count, let v = t[i] else { return "--" }
        return String(format: "%.2f", v / 100)
    }
    private func warn(_ i: Int) -> Bool {
        guard let t = tiresKpa, i < t.count, let v = t[i] else { return false }
        return v < 200 || v > 320
    }
    private func cell(_ i: Int) -> some View {
        Text(bar(i))
            .font(.system(size: 11 * k, weight: .medium, design: .rounded))
            .foregroundColor(warn(i) ? red : ink)
            .lineLimit(1).minimumScaleFactor(0.5)
    }

    var body: some View {
        if style == 1 {
            HStack(alignment: .center, spacing: 6 * k) {
                Text("胎压")
                    .font(.system(size: 11 * k, weight: .medium))
                    .foregroundColor(ink2).lineLimit(1)
                VStack(alignment: .leading, spacing: 2 * k) {
                    HStack(spacing: 8 * k) { cell(0); cell(1) }
                    HStack(spacing: 8 * k) { cell(2); cell(3) }
                }
            }
        } else {
            HStack(spacing: 6 * k) {
                Text("胎压")
                    .font(.system(size: 11 * k, weight: .medium))
                    .foregroundColor(ink2).lineLimit(1)
                cell(0); cell(1); cell(2); cell(3)
            }
        }
    }
}

// v1.5.62 重触发打包（macOS runner 排队取消后重试）

// v1.5.63 重触发打包（runner 长时间排队）
// v1.5.63 再次重触发
