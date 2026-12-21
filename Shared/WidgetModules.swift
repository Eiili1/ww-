import Foundation
import SwiftUI

/// 小组件模块化调节（v1.3.0 起，v1.4.9 Yard 改规矩）：
/// 模块——电量百分比 / 续航里程 / 车图 / 充电曲线（仅中号）/
/// 位置 / 快捷按钮 / 反馈。保持三层：背景最下、车图中间当
/// 底图、功能模块最上（车图可放大盖满、永远不盖功能模块）。
/// v1.4.9 起关掉模块互锁：功能模块之间可以互相重叠，滑杆
/// 不再停在互不重合的边界；同层重叠不会谁盖谁，只是字和
/// 图案叠在一起看不清，那是用户自己调的结果。只保留画布
/// 边界（模块不能被调出小组件外找不回来），旧配置若已
/// 出界，渲染前自动把偏移/缩放往默认收回画布内；重叠的
/// 旧配置原样保留、不再被自动收回。
/// 每个模块的设置都一样：上下位置、左右位置、尺寸大小；
/// 电量/续航另加字体大小和字体粗细（两项分开），
/// 快捷按钮另加按钮间距。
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
    /// 电量/续航字体大小倍率（与模块尺寸大小分开：尺寸调框内整体，
    /// 字体大小只调数字本身，框不变、仍在框内完整显示）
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
         "charge": "充电曲线",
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
                // 充电曲线只在中号电量与车图中间的空位（v1.4.9）；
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

    /// 各模块基础框（设计坐标，默认互不重合）。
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
                    "car": r(92, 78, 62, 38), "feedback": r(14, 136, 140, 18)]
        case ("small", _):
            return ["soc": r(14, 12, 64, 42), "range": r(14, 56, 64, 22),
                    "car": r(82, 18, 72, 58), "feedback": r(14, 92, 140, 18),
                    "buttons": r(14, 118, 140, 36)]
        case ("medium", "capsule"):
            return ["soc": r(14, 10, 84, 46), "range": r(14, 58, 84, 22),
                    "car": r(172, 10, 144, 62), "charge": r(102, 8, 68, 74),
                    "feedback": r(14, 84, 302, 18),
                    "buttons": r(14, 112, 302, 38)]
        case ("medium", "ticket"):
            return ["soc": r(14, 12, 96, 46), "range": r(14, 60, 96, 22),
                    "car": r(216, 12, 100, 58), "charge": r(114, 10, 96, 72),
                    "feedback": r(14, 86, 148, 18), "tire": r(166, 86, 150, 18),
                    "location": r(14, 106, 190, 16),
                    "buttons": r(14, 126, 190, 32)]
        case ("medium", _):
            return ["soc": r(14, 10, 84, 46), "range": r(14, 58, 84, 22),
                    "car": r(172, 10, 144, 66), "charge": r(102, 8, 68, 74),
                    "feedback": r(14, 84, 168, 18), "tire": r(186, 84, 130, 18),
                    "location": r(14, 104, 302, 16),
                    "buttons": r(14, 124, 302, 34)]
        case ("large", "tire"):
            return ["car": r(36, 58, 96, 196), "soc": r(170, 16, 76, 42),
                    "range": r(170, 60, 76, 22),
                    "feedback": r(170, 92, 146, 110),
                    "buttons": r(170, 220, 146, 88)]
        default:
            return ["soc": r(14, 16, 96, 48), "range": r(14, 66, 96, 24),
                    "car": r(154, 16, 162, 72), "feedback": r(14, 104, 302, 20),
                    "location": r(14, 128, 302, 38), "tire": r(14, 176, 160, 20),
                    "buttons": r(14, 276, 302, 40)]
        }
    }

    static func scaleRange(_ key: String) -> ClosedRange<Double> {
        // 车图是底层底图，可以放大到盖满小组件（只受画布边界限制）
        if key == "car" { return 0.5...2.4 }
        return key == "buttons" ? 0.6...1.4 : 0.5...1.6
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
        let all = ["lock", "ac", "trunk", "find", "window"]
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

    /// 合法 = 全部模块在画布内（v1.4.9 关互锁：功能模块之间
    /// 可以互相重叠，只查不出界）。三层不变：背景最下、车图
    /// 中间、功能模块最上，渲染顺序保证车图不盖功能模块。
    /// 车图单独校验：只受画布限制（可贴边盖满）。
    static func isCarValid(size: String, layout: String,
                           cfg: WidgetSizeConfig) -> Bool {
        let c = canvas(size: size)
        guard let r = rects(size: size, layout: layout, cfg: cfg)["car"]
        else { return true }
        return r.minX >= 0 && r.minY >= 0
            && r.maxX <= c.width && r.maxY <= c.height
    }

    /// 非车图模块校验：只查画布内（留 4pt 边），不查彼此
    /// 重叠（v1.4.9 互锁已关），也不看车图。
    static func isOthersValid(size: String, layout: String,
                              cfg: WidgetSizeConfig) -> Bool {
        let c = canvas(size: size)
        let dict = rects(size: size, layout: layout, cfg: cfg)
        for r in dict.filter({ $0.key != "car" }).map({ $0.value }) {
            if r.minX < 4 || r.minY < 4
                || r.maxX > c.width - 4 || r.maxY > c.height - 4 {
                return false
            }
        }
        return true
    }

    static func isValid(size: String, layout: String,
                        cfg: WidgetSizeConfig) -> Bool {
        isCarValid(size: size, layout: layout, cfg: cfg)
            && isOthersValid(size: size, layout: layout, cfg: cfg)
    }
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
    /// 免得其余模块的旧迁移值丢失）
    mutating func materializeModules() {
        guard modules == nil else { return }
        var all: [String: WidgetModuleConfig] = [:]
        for key in WidgetModules.order { all[key] = module(key) }
        modules = all
    }

    /// 渲染前修复：旧配置若已出界，把偏移与缩放往默认
    /// 一步步收回画布内（默认布局本身合法，必收敛）。
    /// 模块互相重叠不再修复（v1.4.9 互锁已关，用户调的
    /// 重叠原样保留）。
    func sanitized(size: String, layout: String) -> WidgetSizeConfig {
        var c = self
        c.materializeModules()
        guard !WidgetModules.isValid(size: size, layout: layout, cfg: c)
        else { return c }
        // 车图只因出画布才收回；其他模块出界只收它们自己，
        // 绝不连带缩小车图。
        for _ in 0..<80 {
            let carBad = !WidgetModules.isCarValid(
                size: size, layout: layout, cfg: c)
            let othersBad = !WidgetModules.isOthersValid(
                size: size, layout: layout, cfg: c)
            if !carBad && !othersBad { break }
            for key in WidgetModules.order {
                if key == "car" && !carBad { continue }
                if key != "car" && !othersBad { continue }
                guard var m = c.modules?[key] else { continue }
                m.dx = (m.dx ?? 0) * 0.9
                m.dy = (m.dy ?? 0) * 0.9
                m.scale = 1 + ((m.scale ?? 1) - 1) * 0.9
                c.modules?[key] = m
            }
        }
        return c
    }
}

/// 中号小组件充电曲线模块（v1.4.9，桌面与软件内预览共用）：
/// 背景透明、无卡片底，直接画在小组件背景上。实线是本次
/// 充电真实功率采样、亮点是当前功率；上方实时功率，下方
/// 剩余时间（云端没给剩余时间就显示充电上限，再没有就
/// 只写「充电中」，不编数据）。未充电时桌面不渲染本模块；
/// placeholder 只给调节页预览占位调位置，明示充电时显示。
struct ChargeCurveModuleView: View {
    var powerKw: Double?
    var leftMin: Double?
    var limit: Double?
    var curveKw: [Double]
    var ink: Color
    var ink2: Color
    var accent: Color
    var k: CGFloat = 1
    var placeholder: Bool = false

    private var points: [Double] {
        if placeholder && curveKw.isEmpty {
            return [18, 55, 88, 105, 98, 76, 58, 46]
        }
        return curveKw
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
        VStack(alignment: .leading, spacing: 2 * k) {
            HStack(alignment: .firstTextBaseline, spacing: 2 * k) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10 * k, weight: .semibold))
                    .foregroundColor(accent)
                Text(powerKw.map { String(format: "%.1f", $0) } ?? "--")
                    .font(.system(size: 16 * k, weight: .bold,
                                  design: .rounded))
                    .foregroundColor(ink)
                Text("kW")
                    .font(.system(size: 9 * k, weight: .semibold,
                                  design: .rounded))
                    .foregroundColor(ink2)
            }.lineLimit(1).minimumScaleFactor(0.5)
            curve
            Text(bottomText)
                .font(.system(size: 10 * k, weight: .medium,
                              design: .rounded))
                .foregroundColor(ink2)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .opacity(placeholder && powerKw == nil ? 0.55 : 1)
    }

    private var curve: some View {
        GeometryReader { g in
            let pts = points
            let maxV = max(pts.max() ?? 0, powerKw ?? 0, 10) * 1.15
            let w = g.size.width, h = g.size.height
            func xy(_ i: Int, _ v: Double) -> CGPoint {
                CGPoint(x: pts.count > 1
                            ? w * CGFloat(i) / CGFloat(pts.count - 1) : w,
                        y: h - h * CGFloat(min(max(v, 0), maxV)) / CGFloat(maxV))
            }
            ZStack {
                // 两条淡虚线网格，不加底色
                ForEach([0.33, 0.66], id: \.self) { f in
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h * CGFloat(f)))
                        p.addLine(to: CGPoint(x: w, y: h * CGFloat(f)))
                    }
                    .stroke(ink.opacity(0.14),
                            style: StrokeStyle(lineWidth: 0.7,
                                               dash: [3, 3]))
                }
                if pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h))
                        for (i, v) in pts.enumerated() {
                            p.addLine(to: xy(i, v))
                        }
                        p.addLine(to: CGPoint(x: w, y: h))
                        p.closeSubpath()
                    }.fill(accent.opacity(0.16))
                    Path { p in
                        for (i, v) in pts.enumerated() {
                            if i == 0 { p.move(to: xy(i, v)) }
                            else { p.addLine(to: xy(i, v)) }
                        }
                    }
                    .stroke(accent,
                            style: StrokeStyle(lineWidth: 1.8 * k,
                                               lineCap: .round,
                                               lineJoin: .round))
                }
                if let last = pts.last {
                    let c = xy(pts.count - 1, last)
                    Circle().fill(accent.opacity(0.25))
                        .frame(width: 11 * k, height: 11 * k)
                        .position(c)
                    Circle().fill(Color.white)
                        .overlay(Circle().stroke(accent, lineWidth: 1.6 * k))
                        .frame(width: 6 * k, height: 6 * k)
                        .position(c)
                }
            }
        }
        .frame(minHeight: 26 * k)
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
