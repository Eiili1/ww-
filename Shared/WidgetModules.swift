import Foundation
import SwiftUI

/// 小组件模块化调节（v1.3.0，Yard 定规矩）：
/// 小组件就六个模块——电量百分比 / 续航里程 / 车图 / 位置 /
/// 快捷按钮 / 反馈。每个模块有自己的一块地（虚线框就是它能
/// 显示的全部地方，内容必须在框内完整显示），模块之间不能
/// 相互重合：位置冲突时只能调某一个模块的尺寸或位置，
/// 不能直接盖住另一个模块。车图例外（v1.3.3 Yard 定）：
/// 车图放在所有模块最下方当底图，其他模块都能在车图上方
/// 显示、车图不能盖住其他模块，这样车图可以调得更大，
/// 不再和其他模块挤占小组件里有限的位置。每个模块的设置都一样：
/// 上下位置、左右位置、尺寸大小；电量/续航另加字体大小和字体粗细（两项分开），
/// 快捷按钮另加按钮间距。
///
/// 实现口径：预览与桌面小组件共用同一套设计坐标（小 168×164、
/// 中 330×164、大 330×330），桌面按实际尺寸等比映射。
/// 模块框 = 基础框按尺寸缩放（中心锚点）+ 左右/上下偏移。
/// 调节时新位置若与别的模块重合或出界，滑杆只走到刚好
/// 不重合的边界（二分逼近），盖不住别人；旧配置若已重合，
/// 渲染前自动把偏移/缩放往默认收，直到互不重合。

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

    var dxValue: CGFloat { CGFloat(dx ?? 0) }
    var dyValue: CGFloat { CGFloat(dy ?? 0) }
    var scaleValue: CGFloat { CGFloat(scale ?? 1) }
    var weightValue: Int { min(max(weight ?? 3, 0), 5) }
    var fontWeight: Font.Weight {
        [.light, .regular, .medium, .semibold, .bold, .heavy][weightValue]
    }
    var spacingValue: CGFloat { CGFloat(min(max(spacing ?? 8, 0), 24)) }
    var fontScaleValue: CGFloat { CGFloat(min(max(fontScale ?? 1, 0.6), 1.6)) }
}

enum WidgetModules {
    /// 模块顺序（调节页第一排就按这个顺序）
    static let order = ["soc", "range", "car", "location", "buttons", "feedback"]
    static func name(_ key: String) -> String {
        ["soc": "电量百分比", "range": "续航里程", "car": "车图",
         "location": "位置", "buttons": "快捷按钮", "feedback": "反馈"][key] ?? key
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
            case "location":
                return cfg.shows("address")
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
                    "car": r(172, 10, 144, 62), "feedback": r(14, 84, 302, 18),
                    "buttons": r(14, 112, 302, 38)]
        case ("medium", "ticket"):
            return ["soc": r(14, 12, 96, 46), "range": r(14, 60, 96, 22),
                    "car": r(216, 12, 100, 58), "feedback": r(14, 86, 302, 18),
                    "location": r(14, 106, 190, 16),
                    "buttons": r(14, 126, 190, 32)]
        case ("medium", _):
            return ["soc": r(14, 10, 84, 46), "range": r(14, 58, 84, 22),
                    "car": r(172, 10, 144, 66), "feedback": r(14, 84, 302, 18),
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
                    "location": r(14, 128, 302, 38),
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
            let w = b.width * m.scaleValue, h = b.height * m.scaleValue
            out[key] = CGRect(x: b.midX - w / 2 + m.dxValue,
                              y: b.midY - h / 2 + m.dyValue,
                              width: w, height: h)
        }
        return out
    }

    /// 合法 = 全部模块在画布内，且除车图外两两不重合（贴边可以）。
    /// 车图是底层底图，允许被其他模块压在上方、可以放大盖满，
    /// 只要求不出画布；其他模块之间仍不能重合、不能被车图盖住
    /// （渲染顺序保证车图永远在最下层）。
    /// 车图单独校验：只受画布限制（可贴边盖满），
    /// 与其他模块的位置/尺寸完全无关。
    static func isCarValid(size: String, layout: String,
                           cfg: WidgetSizeConfig) -> Bool {
        let c = canvas(size: size)
        guard let r = rects(size: size, layout: layout, cfg: cfg)["car"]
        else { return true }
        return r.minX >= 0 && r.minY >= 0
            && r.maxX <= c.width && r.maxY <= c.height
    }

    /// 非车图模块校验：画布内（留 4pt 边）且两两不重合，
    /// 不看车图——车图多大都不影响它们。
    static func isOthersValid(size: String, layout: String,
                              cfg: WidgetSizeConfig) -> Bool {
        let c = canvas(size: size)
        let dict = rects(size: size, layout: layout, cfg: cfg)
        let rs = dict.filter { $0.key != "car" }.map { $0.value }
        for r in rs {
            if r.minX < 4 || r.minY < 4
                || r.maxX > c.width - 4 || r.maxY > c.height - 4 {
                return false
            }
        }
        for i in rs.indices {
            for j in rs.indices where j > i {
                let inter = rs[i].intersection(rs[j])
                if !inter.isNull && inter.width > 0.5 && inter.height > 0.5 {
                    return false
                }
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

    /// 把六个模块全部物化进 modules（编辑任一模块前先调用，
    /// 免得其余模块的旧迁移值丢失）
    mutating func materializeModules() {
        guard modules == nil else { return }
        var all: [String: WidgetModuleConfig] = [:]
        for key in WidgetModules.order { all[key] = module(key) }
        modules = all
    }

    /// 渲染前修复：旧配置若已重合/出界（车图压别人不算，
    /// 它是底层），把偏移与缩放往默认一步步收回，直到合法
    /// （默认布局本身合法，必收敛）。
    func sanitized(size: String, layout: String) -> WidgetSizeConfig {
        var c = self
        c.materializeModules()
        guard !WidgetModules.isValid(size: size, layout: layout, cfg: c)
        else { return c }
        // 车图只因出画布才收回；其他模块重合/出界只收它们自己，
        // 绝不连带缩小车图（v1.3.6 Yard 反馈：拖车图大小仍被
        // 其他模块影响，根源就是旧修复整组一起收）。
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
