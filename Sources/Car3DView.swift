import SwiftUI
import SceneKit
import WidgetKit
import PhotosUI

/// 部件热点（圆形图标按钮锚点）。具名结构体替代元组，
/// 减轻 SwiftUI 表达式类型推断负担（v1.1.39 编译超时修复）。
struct PartHotspot: Identifiable {
    let id: String
    let point: CGPoint
    let visible: Bool
}

/// 部件圆形图标按钮，独立子视图（原内联在 body 的 ForEach 里，
/// 条件分支 Group 让编译器 unable to type-check in reasonable time）。
struct PartHotspotButton: View {
    let spot: PartHotspot
    let iconName: String
    let windowUp: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { icon }
            .position(spot.point)
            .accessibilityLabel(label)
    }

    private var icon: some View {
        Group {
            if spot.id == "trunk" {
                TrunkIcon(open: false, color: .white)
                    .frame(width: 15, height: 15)
            } else if spot.id == "window" {
                WindowIcon(up: windowUp, color: .white)
                    .frame(width: 15, height: 15)
            } else {
                Image(systemName: iconName)
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundColor(.white.opacity(0.92))
        // 视觉直径 30pt 克制不挡车身，透明外框把热区撑到 44pt 好点
        .frame(width: 30, height: 30)
        .background(Color.black.opacity(0.32), in: Circle())
        .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 0.8))
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
}

// MARK: - 真 3D 看车（智行工坊 S5/T5 真模 CarModelData，按车型切换，S5 长 4820）
// 手指上下左右拖动跟随旋转（带惯性），双指缩放；
// 交互控车融合在车模上：点车门锁/解锁、点/滑玻璃升降车窗、点车尾开后备箱、点车灯提示；
// 涂鸦直接画在车身表面（3D 笔触点贴在车身上，旋转跟随，持久化）；
// 换色改车漆材质颜色（清漆层），不糊、不 multiply。

struct CarPaint: Identifiable {
    let id: Int
    let name: String
    let ui: UIColor
    // 每色独立材质参数：粗糙度/金属度/清漆粗糙度/环境反射倍率。
    // 星钻黑靠压低环境反射黑得正（旧版偏蓝灰是环境反射过强），
    // 低清漆粗糙度出星钻细闪高光；幻视白带珠光金属感与极狐白纯白区分。
    let roughness: CGFloat
    let metalness: CGFloat
    let clearCoatRoughness: CGFloat
    let envScale: CGFloat
    var color: Color { Color(uiColor: ui) }
}

// 2024 款阿尔法 S5 原厂五色（星云粉/幻视白/星钻黑/极狐白/冰灰）。
// 官方未公开色号数值，色值按官方宣传图/实车图车身主色采样近似校准，
// 非官方色号：星钻黑实车深邃纯黑（采样受光面偏蓝灰是天空反射，底色取近黑中性），
// 星云粉为浅暖粉陶（采样门板约 #C7BAB4 受光，底色略深），冰灰冷灰，
// 幻视白微蓝紫珠光白，极狐白纯白。
// v1.1.35 照智行车衣工坊功能结构扩充：工坊 9 色 + 原厂星云粉/幻视白共 11 色。
// 对应色（钛空灰=冰灰、陶瓷珍珠白=极狐白、曜石黑=星钻黑）沿用已校准色值与
// 材质参数不倒退，只换工坊叫法；特殊色色值按工坊截图色卡采样近似，
// 质感靠金属度/粗糙度/环境反射倍率区分（SceneKit 无虹彩参数，
// 幽灵幻紫用高金属+低粗糙+强环境反射近似变色龙感，不冒充真虹彩）。
// id 0-4 为旧存选择不重排，新色 id 5 起，查找按 id 不按下标。
let carPaints: [CarPaint] = [
    CarPaint(id: 5, name: "液态液银", ui: UIColor(red: 0.72, green: 0.76, blue: 0.80, alpha: 1),
             roughness: 0.16, metalness: 0.85, clearCoatRoughness: 0.02, envScale: 1.15),
    CarPaint(id: 6, name: "幽灵幻紫", ui: UIColor(red: 0.30, green: 0.14, blue: 0.52, alpha: 1),
             roughness: 0.18, metalness: 0.65, clearCoatRoughness: 0.02, envScale: 1.25),
    CarPaint(id: 7, name: "冰川极光绿", ui: UIColor(red: 0.10, green: 0.55, blue: 0.48, alpha: 1),
             roughness: 0.20, metalness: 0.55, clearCoatRoughness: 0.03, envScale: 1.1),
    CarPaint(id: 2, name: "曜石黑", ui: UIColor(red: 0.043, green: 0.047, blue: 0.055, alpha: 1),
             roughness: 0.22, metalness: 0.35, clearCoatRoughness: 0.03, envScale: 0.45),
    // 陶瓷珍珠白/幻视白参数回滚 v1.1.35（v1.1.36 压曝光实机发青白斑驳，Yard 要求恢复）
    CarPaint(id: 1, name: "陶瓷珍珠白", ui: UIColor(red: 0.949, green: 0.949, blue: 0.961, alpha: 1),
             roughness: 0.28, metalness: 0.0, clearCoatRoughness: 0.08, envScale: 1.0),
    CarPaint(id: 0, name: "钛空灰", ui: UIColor(red: 0.60, green: 0.65, blue: 0.68, alpha: 1),
             roughness: 0.32, metalness: 0.55, clearCoatRoughness: 0.06, envScale: 0.9),
    CarPaint(id: 8, name: "赛道烈焰红", ui: UIColor(red: 0.72, green: 0.06, blue: 0.05, alpha: 1),
             roughness: 0.24, metalness: 0.30, clearCoatRoughness: 0.03, envScale: 1.0),
    CarPaint(id: 9, name: "深海电光蓝", ui: UIColor(red: 0.05, green: 0.22, blue: 0.62, alpha: 1),
             roughness: 0.20, metalness: 0.50, clearCoatRoughness: 0.02, envScale: 1.1),
    CarPaint(id: 10, name: "香槟玫瑰金", ui: UIColor(red: 0.78, green: 0.58, blue: 0.44, alpha: 1),
             roughness: 0.22, metalness: 0.70, clearCoatRoughness: 0.03, envScale: 1.1),
    CarPaint(id: 3, name: "星云粉", ui: UIColor(red: 0.83, green: 0.72, blue: 0.68, alpha: 1),
             roughness: 0.30, metalness: 0.25, clearCoatRoughness: 0.04, envScale: 0.9),
    CarPaint(id: 4, name: "幻视白", ui: UIColor(red: 0.910, green: 0.929, blue: 0.949, alpha: 1),
             roughness: 0.24, metalness: 0.15, clearCoatRoughness: 0.06, envScale: 1.05),
]

func carPaint(id: Int) -> CarPaint {
    carPaints.first { $0.id == id } ?? carPaints[4] // 兜底陶瓷珍珠白
}

/// 卡钳颜色（材质 6 类独立分区，S5/T5 同类，换色只改该材质 diffuse）
struct CarCaliper: Identifiable {
    let id: Int
    let name: String
    let ui: UIColor
    var color: Color { Color(uiColor: ui) }
}

let carCalipers: [CarCaliper] = [
    CarCaliper(id: 0, name: "原厂绿", ui: UIColor(red: 0.30, green: 0.72, blue: 0.18, alpha: 1)),
    CarCaliper(id: 1, name: "熔岩红", ui: UIColor(red: 0.85, green: 0.10, blue: 0.06, alpha: 1)),
    CarCaliper(id: 2, name: "竞速黄", ui: UIColor(red: 0.98, green: 0.78, blue: 0.08, alpha: 1)),
    CarCaliper(id: 3, name: "极光青", ui: UIColor(red: 0.10, green: 0.80, blue: 0.78, alpha: 1)),
    CarCaliper(id: 4, name: "香槟金", ui: UIColor(red: 0.85, green: 0.66, blue: 0.30, alpha: 1)),
    CarCaliper(id: 5, name: "霓虹粉", ui: UIColor(red: 0.98, green: 0.30, blue: 0.65, alpha: 1)),
    CarCaliper(id: 6, name: "曜石黑", ui: UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1)),
]

/// 轮毂颜色。模型轮毂造型是固定几何、没有可换的轮毂款式分区，
/// 只能换色不换造型（界面明示）。轮毂面在 3 类（明银）/4 类（枪灰）
/// 里与镀铬件混着，靠顶点色只染轮区顶点，镀铬/车标不动。
/// id 0 = 原厂双色（3/4 类原色），其余整轮一色、4 类压暗保留层次。
struct CarWheelStyle: Identifiable {
    let id: Int
    let name: String
    let rgb: (Float, Float, Float)? // nil = 原厂双色
    var color: Color {
        guard let rgb else {
            return Color(red: 0.55, green: 0.58, blue: 0.62)
        }
        return Color(red: Double(rgb.0), green: Double(rgb.1),
                     blue: Double(rgb.2))
    }
}

let carWheelStyles: [CarWheelStyle] = [
    CarWheelStyle(id: 0, name: "原厂双色", rgb: nil),
    CarWheelStyle(id: 1, name: "精工亮银", rgb: (0.78, 0.82, 0.86)),
    CarWheelStyle(id: 2, name: "枪灰锻造", rgb: (0.20, 0.22, 0.25)),
    CarWheelStyle(id: 3, name: "黑武士", rgb: (0.04, 0.04, 0.045)),
    CarWheelStyle(id: 4, name: "香槟古铜", rgb: (0.62, 0.45, 0.28)),
]

/// 灯光环境（与背景切换分开：背景管底色，灯光管打在车上的光）。
/// 照工坊光影环境思路：摄影棚中性强光 / 日落暖光 / 霓虹夜冷光。
enum Car3DLightEnv: Int, CaseIterable, Identifiable {
    case studio, sunsetGlow, neonNight
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .studio: return "摄影棚"
        case .sunsetGlow: return "日落海岸"
        case .neonNight: return "霓虹夜"
        }
    }
    var icon: String {
        switch self {
        case .studio: return "lightbulb.max.fill"
        case .sunsetGlow: return "sunset.fill"
        case .neonNight: return "moon.stars.fill"
        }
    }
}

/// 3D 页背景档位（悬浮按钮循环切换，AppStorage 记住）
/// 程序化渐变 + 光效绘制：极光带 / 星野 / 落日光晕
enum Car3DBackground: Int, CaseIterable, Identifiable {
    // rawValue 不重排保旧存档：0落日 1雾面(旧,迁移浅灰) 2纯黑 3浅灰 4五段 5深蓝 6霓虹
    case sunset, mist, deepSpace, lightHall, aurora, deepBlueHall, neonNight
    static let pickerCases: [Car3DBackground] = [.deepBlueHall, .aurora, .sunset, .neonNight, .lightHall, .deepSpace]
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .sunset: return "落日海岸"
        case .mist: return "雾面场景"
        case .deepSpace: return "纯黑影棚"
        case .lightHall: return "极简浅灰"
        case .aurora: return "五段光影"
        case .deepBlueHall: return "深蓝展厅"
        case .neonNight: return "霓虹夜"
        }
    }
    var icon: String {
        switch self {
        case .sunset: return "sunset.fill"
        case .mist: return "cloud.fog.fill"
        case .deepSpace: return "sparkles"
        case .lightHall: return "sun.max.fill"
        case .aurora: return "bolt.fill"
        case .deepBlueHall: return "building.columns.fill"
        case .neonNight: return "moon.stars.fill"
        }
    }
    func resolved(systemDark: Bool) -> Car3DBackground {
        self == .mist ? Car3DBackground.lightHall : self // 旧雾面存档迁移极简浅灰
    }
    /// 地面倒影强度按背景：浅灰弱、展厅中、纯黑强
    var floorReflectivity: CGFloat {
        switch self {
        case .lightHall, .mist: return 0.13
        case .aurora: return 0.20
        case .sunset: return 0.24
        case .neonNight: return 0.28
        case .deepBlueHall: return 0.34
        case .deepSpace: return 0.42
        }
    }
    var floorAlpha: CGFloat {
        switch self {
        case .lightHall, .mist: return 0.30
        case .deepSpace: return 0.45
        default: return 0.36
        }
    }
    /// 渐变三色 + 反射地面色 + 是否深色（环境反射强度用）
    func palette(systemDark: Bool, soc: Double? = nil)
        -> (top: UIColor, mid: UIColor, bot: UIColor, floor: UIColor, dark: Bool) {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
            UIColor(red: r, green: g, blue: b, alpha: 1)
        }
        switch self {
        case .sunset:
            // 落日海岸: 深紫天顶 -> 暖橙地平 -> 深梅地面, 全程渐变无硬线
            return (c(0.13, 0.09, 0.28), c(0.72, 0.34, 0.30),
                    c(0.16, 0.09, 0.16), c(0.16, 0.09, 0.16), true)
        case .neonNight:
            // 霓虹夜: 深紫蓝底, 青/品红光带只作柔光点缀不喧宾
            return (c(0.03, 0.02, 0.10), c(0.10, 0.06, 0.24),
                    c(0.02, 0.01, 0.06), c(0.04, 0.03, 0.10), true)
        case .mist:
            // 蓝灰雾面: 冷灰渐变, 白车靠清漆反射勾边
            return (c(0.42, 0.50, 0.60), c(0.62, 0.68, 0.75),
                    c(0.36, 0.42, 0.50), c(0.36, 0.42, 0.50), false)
        case .deepSpace:
            return (c(0.02, 0.02, 0.02), c(0.07, 0.07, 0.07),
                    c(0.01, 0.01, 0.01), c(0.03, 0.03, 0.03), true)
        case .lightHall:
            // 极简浅灰影棚: 上浅下稍深的无缝灰, 白车靠阴影/倒影分层
            return (c(0.88, 0.89, 0.90), c(0.80, 0.82, 0.84),
                    c(0.68, 0.70, 0.73), c(0.68, 0.70, 0.73), false)
        case .deepBlueHall:
            // 深蓝展厅（自写重做工坊式效果，不复制其背景素材）：
            // 深蓝渐变天幕 + 地面深蓝反光，车漆靠轮廓光勾边
            return (c(0.015, 0.05, 0.14), c(0.05, 0.14, 0.32),
                    c(0.01, 0.03, 0.09), c(0.02, 0.06, 0.15), true)
        case .aurora:
            // 五段光影（与充电页 ChargeBgLight 同口径）：按当前电量段取色，
            // 深色深底+段色光幕、浅色段色淡染；地面色与光影下部融合，
            // 白车靠轮廓光/倒影与背景分开，不糊。
            let stage = ChargeStage.index(soc: soc)
            let deep: [(CGFloat, CGFloat, CGFloat)] = [
                (0.20, 0.04, 0.03), (0.20, 0.10, 0.02), (0.02, 0.10, 0.22),
                (0.13, 0.05, 0.22), (0.02, 0.16, 0.18)]
            let glow: [(CGFloat, CGFloat, CGFloat)] = [
                (1.00, 0.45, 0.25), (1.00, 0.65, 0.30), (0.35, 0.75, 1.00),
                (0.75, 0.55, 1.00), (0.30, 1.00, 0.70)]
            let d = deep[stage], g = glow[stage]
            if systemDark {
                return (c(d.0, d.1, d.2), c(g.0 * 0.35, g.1 * 0.35, g.2 * 0.35),
                        c(0.01, 0.01, 0.01), c(d.0 * 0.45, d.1 * 0.45, d.2 * 0.45), true)
            }
            return (c(0.97, 0.97, 0.98),
                    c(1 - (1 - g.0) * 0.22, 1 - (1 - g.1) * 0.22, 1 - (1 - g.2) * 0.22),
                    c(1 - (1 - g.0) * 0.14, 1 - (1 - g.1) * 0.14, 1 - (1 - g.2) * 0.14),
                    c(1 - (1 - g.0) * 0.14, 1 - (1 - g.1) * 0.14, 1 - (1 - g.2) * 0.14),
                    false)
        }
    }
}

enum Car3DMode: String, CaseIterable, Identifiable {
    // 旋转看车与交互控车已合并：拖动旋转、点部位控车，不用切换
    case viewControl, draw
    var id: String { rawValue }
    var title: String {
        switch self {
        case .viewControl: return "看车控车"
        case .draw: return "涂鸦"
        }
    }
}

struct BrushColor {
    let name: String
    let ui: UIColor
    var color: Color { Color(uiColor: ui) }
}

let brushColors: [BrushColor] = [
    BrushColor(name: "薄荷", ui: UIColor(red: 0.12, green: 0.66, blue: 0.48, alpha: 1)),
    BrushColor(name: "红", ui: UIColor(red: 0.90, green: 0.22, blue: 0.20, alpha: 1)),
    BrushColor(name: "黄", ui: UIColor(red: 0.98, green: 0.78, blue: 0.12, alpha: 1)),
    BrushColor(name: "蓝", ui: UIColor(red: 0.16, green: 0.42, blue: 0.95, alpha: 1)),
    BrushColor(name: "白", ui: UIColor.white),
    BrushColor(name: "黑", ui: UIColor.black),
]

let stickerOptions = ["★", "♥", "W", "✦"]

// MARK: - 预设皮肤（原创程序化图案）
// 内嵌几何只有顶点+法线、没有 UV（离线转换时未保留），UV 贴图用不了；
// 改用着色器按车身坐标（米，车头 +X、车底 y=0）程序化生成图案，
// 图案长在车身上、旋转不游走，效果与贴皮肤一致。id 0 = 原车漆。
struct CarSkin: Identifiable {
    let id: Int
    let name: String
    let preview: [Color] // 选择器小预览渐变（近似）
}

let carSkins: [CarSkin] = [
    CarSkin(id: 0, name: "原车漆",
            preview: [Color(white: 0.95), Color(white: 0.75)]),
    CarSkin(id: 1, name: "幻彩渐变",
            preview: [.blue, .purple, .pink]),
    CarSkin(id: 2, name: "赛道条纹",
            preview: [.white, Color(red: 0.1, green: 0.75, blue: 0.55), .black]),
    CarSkin(id: 3, name: "丛林迷彩",
            preview: [Color(red: 0.25, green: 0.35, blue: 0.18),
                      Color(red: 0.45, green: 0.42, blue: 0.28), .black]),
    CarSkin(id: 4, name: "星空",
            preview: [Color(red: 0.03, green: 0.05, blue: 0.16), .purple]),
    CarSkin(id: 5, name: "火焰",
            preview: [.black, .red, .orange, .yellow]),
    CarSkin(id: 6, name: "极光波纹",
            preview: [Color(red: 0.02, green: 0.25, blue: 0.30),
                      Color(red: 0.15, green: 0.95, blue: 0.65), .purple]),
]

/// 皮肤图案引擎（CPU 顶点色）：v1.1.33 用 SceneKit shaderModifiers
/// 在实机编译/绑定失败，整车品红且车漆/皮肤切换全被盖掉。
/// 改为按车身坐标逐顶点算颜色写入 .color source，材质 diffuse
/// 乘顶点色显示——不挂任何着色器，失败模式不存在，绝不品红。
/// skinId=0 时顶点色全白，diffuse 走原车漆色。
enum CarSkinPaint {
    private static func hash(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let v = sin(x * 127.1 + y * 311.7 + z * 74.7) * 43758.5453
        return v - floor(v)
    }
    private static func noise(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let ix = floor(x), iy = floor(y), iz = floor(z)
        var fx = x - ix, fy = y - iy, fz = z - iz
        fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy)
        fz = fz * fz * (3 - 2 * fz)
        func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
        return mix(
            mix(mix(hash(ix, iy, iz), hash(ix + 1, iy, iz), fx),
                mix(hash(ix, iy + 1, iz), hash(ix + 1, iy + 1, iz), fx), fy),
            mix(mix(hash(ix, iy, iz + 1), hash(ix + 1, iy, iz + 1), fx),
                mix(hash(ix, iy + 1, iz + 1), hash(ix + 1, iy + 1, iz + 1), fx), fy),
            fz)
    }
    private static func fbm(_ x: Float, _ y: Float, _ z: Float) -> Float {
        var v: Float = 0, a: Float = 0.55
        var px = x, py = y, pz = z
        for _ in 0..<4 {
            v += a * noise(px, py, pz)
            px *= 2.13; py *= 2.13; pz *= 2.13; a *= 0.5
        }
        return v
    }
    private static func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }
    private static func mix3(_ a: (Float, Float, Float),
                             _ b: (Float, Float, Float),
                             _ t: Float) -> (Float, Float, Float) {
        (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
    }

    /// 预设皮肤 1-6 的逐顶点色（与原着色器同图案口径）
    static func color(skin: Int, x: Float, y: Float, z: Float)
        -> (Float, Float, Float) {
        switch skin {
        case 1: // 幻彩渐变
            let t = min(max((x + 2.41) / 4.82, 0), 1)
            var c = mix3((0.10, 0.35, 0.95), (0.55, 0.20, 0.90),
                         smooth(0, 0.55, t))
            c = mix3(c, (0.98, 0.35, 0.65), smooth(0.55, 1, t))
            let n = (noise(x * 90, y * 90, z * 90) - 0.5) * 0.10
            return (c.0 + n, c.1 + n, c.2 + n)
        case 2: // 赛道条纹
            var c: (Float, Float, Float) = (0.93, 0.94, 0.95)
            let az = abs(z)
            if y > 0.72 && az < 0.34 {
                c = (0.05, 0.08, 0.10)
                if az > 0.10 && az < 0.26 { c = (0.08, 0.72, 0.52) }
            }
            if y > 0.30 && y < 0.42 && az > 0.80 { c = (0.08, 0.72, 0.52) }
            return c
        case 3: // 丛林迷彩
            let n = fbm(x * 2.6, y * 2.6, z * 2.6)
            let m = fbm(x * 5.2 + 7.3, y * 5.2 + 7.3, z * 5.2 + 7.3)
            var c: (Float, Float, Float) = (0.32, 0.38, 0.22)
            if n > 0.52 { c = (0.16, 0.24, 0.13) }
            if n > 0.66 { c = (0.45, 0.40, 0.27) }
            if m > 0.68 { c = (0.07, 0.09, 0.06) }
            return c
        case 4: // 星空
            let neb = fbm(x * 1.8 + 3.1, y * 1.8 + 3.1, z * 1.8 + 3.1)
            var c = mix3((0.015, 0.03, 0.10), (0.16, 0.08, 0.38),
                         smooth(0.35, 0.85, neb))
            c = mix3(c, (0.05, 0.25, 0.45),
                     smooth(0.55, 0.95,
                            fbm(x * 2.6 + 11, y * 2.6 + 11, z * 2.6 + 11)) * 0.7)
            let star: Float = hash(floor(x * 46), floor(y * 46),
                                   floor(z * 46)) > 0.985 ? 1 : 0
            return (c.0 + star * 0.9, c.1 + star * 0.95, c.2 + star)
        case 5: // 火焰
            let flow = fbm(x * 1.6 - y * 2.2, y * 3.4, z * 2.0)
            let flame = min(max(1.15 - y * 1.25 + (flow - 0.5) * 1.1
                                - max(x - 0.6, 0) * 0.22, 0), 1)
            var c: (Float, Float, Float) = (0.03, 0.03, 0.04)
            c = mix3(c, (0.75, 0.08, 0.02), smooth(0.25, 0.55, flame))
            c = mix3(c, (0.98, 0.45, 0.05), smooth(0.55, 0.78, flame))
            c = mix3(c, (1.0, 0.85, 0.30), smooth(0.78, 0.97, flame))
            return c
        default: // 6 极光波纹
            let wave = sin(x * 2.4 + fbm(x * 1.5, y * 1.5, z * 1.5) * 6
                           + y * 2.0)
            var c: (Float, Float, Float) = (0.02, 0.10, 0.16)
            c = mix3(c, (0.10, 0.85, 0.55), smooth(0.15, 0.95, wave) * 0.85)
            c = mix3(c, (0.45, 0.25, 0.85), smooth(0.55, 1, -wave) * 0.55)
            return c
        }
    }
}

/// 相册图皮肤存储：选的图压缩后只存本机 Documents，不上传。
/// 退出重进记住；切预设皮肤/原车漆后图还在，再点相册图恢复。
enum PhotoSkinStore {
    static let skinId = 7
    private static var url: URL {
        FileManager.default.urls(for: .documentDirectory,
                                 in: .userDomainMask)[0]
            .appendingPathComponent("car3d-photo-skin.jpg")
    }
    static func load() -> UIImage? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
    /// 压到长边 ≤1024 的 JPEG 存本机，返回存好的图
    @discardableResult
    static func save(_ image: UIImage) -> UIImage? {
        let maxSide: CGFloat = 1024
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale,
                          height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = resized.jpegData(compressionQuality: 0.85),
              (try? data.write(to: url, options: .atomic)) != nil
        else { return nil }
        return resized
    }
}

// 涂鸦 3D 笔触点（车身表面坐标，持久化）
struct GraffitiPoint3D: Codable {
    var x: Double; var y: Double; var z: Double
    var nx: Double; var ny: Double; var nz: Double
    var colorIndex: Int
    var radius: Double
    var sticker: String?
}

struct Car3DPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("car3d.paint.v3") private var paintIndex = 1
    @AppStorage("car3d.background.v5") private var backgroundIndex = Car3DBackground.aurora.rawValue
    @AppStorage("car3d.skin.v1") private var skinIndex = 0
    @AppStorage("car3d.caliper.v1") private var caliperIndex = 0
    @AppStorage("car3d.wheel.v1") private var wheelIndex = 0
    @AppStorage("car3d.lightEnv.v1") private var lightEnvIndex = 0
    @State private var customizeTab = 0 // 0车漆 1卡钳轮毂 2灯光 3彩绘
    @AppStorage("car3d.photoSkinScale.v1") private var photoSkinScale = 1.0
    @State private var photoSkinImage: UIImage?
    @State private var photoSkinVersion = 0
    @State private var showPhotoPicker = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var mode: Car3DMode = .viewControl
    @State private var saveToken = 0
    @State private var customNote = ""
    @State private var customExists = false
    @State private var confirm: ConfirmKind?
    @State private var confirmPoint: CGPoint = .zero // 点击部位屏幕坐标，弹窗锚点
    @State private var brushIndex = 0
    @State private var brushSize: Double = 8
    @State private var sticker: String?
    @State private var graffitiNote = ""
    @State private var clearToken = 0
    @State private var showBgPicker = false
    // 部件动画（S5）：圆形图标按钮贴部件投影位置，点按镜头推近+部件转动
    @State private var partActionKind = ""
    @State private var partActionToken = 0
    @State private var hotspots: [PartHotspot] = []
    @State private var partNote = ""

    enum ConfirmKind: Identifiable {
        case lockToggle, window(Bool), windowVent, trunk
        var id: String {
            switch self {
            case .lockToggle: return "lock"
            case .window(let o): return o ? "winOpen" : "winClose"
            case .windowVent: return "winVent"
            case .trunk: return "trunk"
            }
        }
    }

    private var car: CarState? { state.car }
    private var paint: CarPaint { carPaint(id: paintIndex) }
    private var background: Car3DBackground {
        Car3DBackground(rawValue: backgroundIndex) ?? Car3DBackground.aurora
    }
    /// 悬浮控件前景跟随当前 3D 背景明暗（浅色展厅深字、夜景白字），
    /// 不能写死白字：浅色背景下返回/模式/芯片全看不见（实测）。
    private var bgDark: Bool {
        background.palette(systemDark: scheme == .dark).dark
    }
    /// 悬浮控件 colorScheme 显式标注 ColorScheme：三目 leading-dot
    /// 写在 .environment(\.colorScheme, ...) 里时编译器推断不出
    /// .dark/.light 属于哪个类型（v1.1.39 编译失败），拆成具名
    /// 计算变量并写全类型名，body 里只传变量。
    private var overlayScheme: ColorScheme {
        bgDark ? ColorScheme.dark : ColorScheme.light
    }
    private var overlayInk: Color {
        bgDark ? Color.white.opacity(0.92)
               : Color(red: 0.07, green: 0.10, blue: 0.13)
    }
    private var overlaySub: Color {
        bgDark ? Color.white.opacity(0.68)
               : Color(red: 0.07, green: 0.10, blue: 0.13).opacity(0.62)
    }

    // 整页沉浸：车模全屏铺满（背景展台全屏），隐藏导航栏与底部标签栏，
    // 返回 / 模式 / 颜色 / 状态芯片全部液态玻璃悬浮在车模上。
    var body: some View {
        // 根容器锁屏宽：ChargeBgLight 内部 560-620pt 固定宽光带会把
        // ZStack 撑宽居中、两侧裁切（右上钮半截/页签左侧被裁根源），
        // .frame(maxWidth:) 限不住固定宽内容，必须按屏宽定框+裁剪。
        GeometryReader { geo in
        ZStack {
            // 五段光影：复用充电页整页光影（同配色/同漂移呼吸动画），
            // SceneKit 背景透明透出这一层，车模/倒影在上层
            if background == .aurora {
                // 光影层光带是 560-620pt 固定宽：不限宽会把 ZStack
                // 撑出屏幕，顶部按钮被推出屏外（v1.1.33 实机半截出屏）
                ChargeBgLight(soc: car?.soc, animated: false)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            }
            if background != .aurora {
                backgroundLayer
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            }
            CarSceneView(paint: paint,
                         background: background,
                         systemDark: scheme == .dark,
                         mode: mode,
                         brushIndex: brushIndex,
                         brushSize: brushSize,
                         sticker: sticker,
                         locked: car?.locked ?? true,
                         windowOpen: car?.windowOpen ?? false,
                         charging: car?.charging ?? false,
                         soc: car?.soc,
                         clearToken: clearToken,
                         skinIndex: skinIndex,
                         caliperIndex: caliperIndex,
                         wheelIndex: wheelIndex,
                         lightEnvIndex: lightEnvIndex,
                         photoSkinScale: photoSkinScale,
                         photoSkinVersion: photoSkinVersion,
                         saveToken: saveToken,
                         partActionKind: partActionKind,
                         partActionToken: partActionToken,
                         onHotspots: { spots in
                             // 投影位置变化超过 1pt 才更新，避免每帧刷 SwiftUI
                             let changed = spots.count != hotspots.count
                                 || zip(spots, hotspots).contains {
                                     $0.id != $1.id || $0.visible != $1.visible
                                         || abs($0.point.x - $1.point.x) > 2
                                         || abs($0.point.y - $1.point.y) > 2
                                 }
                             if changed { hotspots = spots }
                         },
                         onPartTap: { handlePartTap($0, at: $1) },
                         onWindowSwipe: { open, pt in
                             confirmPoint = pt; confirm = .window(open)
                         },
                         onGraffitiSaved: { graffitiNote = "涂鸦已保存" },
                         onCustomImageSaved: { ok in
                             customExists = CustomCarImage.exists(isT5: Prefs.isT5)
                             customNote = ok
                                 ? "已保存为我的车图，主页和小组件已换上"
                                 : "保存失败，再试一次"
                         })
                .frame(width: geo.size.width, height: geo.size.height)
            if showBgPicker {
                Color.black.opacity(0.001)
                    .onTapGesture { showBgPicker = false }
            }
            VStack(spacing: 10) {
                topBar
                if showBgPicker { bgPickerPanel }
                Spacer().allowsHitTesting(false)
                statusChips.allowsHitTesting(false)
                bottomPanel
            }
            .padding(.horizontal, 16)
            // 整页忽略安全区，顶部留 40pt 让返回/背景/涂鸦钮落在
            // 灵动岛下方（原 8pt 与灵动岛同排挤在一起）
            .padding(.top, 40)
            .padding(.bottom, 30)
            .frame(width: geo.size.width, height: geo.size.height)
            // 部件圆形图标按钮：贴部件投影位置跟随旋转（S5 专有，
            // T5 源模型无部件分区不显示、不冒充）
            if mode != .draw {
                hotspotLayer
            }
            if !partNote.isEmpty {
                VStack {
                    Spacer()
                    Text(partNote)
                        .font(.caption.weight(.medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.black.opacity(0.5),
                                    in: Capsule())
                        .padding(.bottom, 190)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .allowsHitTesting(false)
            }
        }
        // 悬浮控件（液态玻璃材质）跟随 3D 背景明暗，只覆写这一棵
        // 子树的 colorScheme。不能用 preferredColorScheme：它改的是
        // 整个窗口的明暗，进出转场时主页还露着，会被一起染成深色、
        // 退出后短暂变深再恢复（实测）。
        // 注意必须挂在 ZStack 闭合括号外：写在 ZStack 内部跟在 if 块
        // 后面会挂到条件内容上、修饰对象不是确定的 View，
        // .environment 推断失败（v1.1.40 编译失败）。
        .environment(\.colorScheme, overlayScheme)
        .frame(width: geo.size.width, height: geo.size.height)
        .clipped()
        }
        .ignoresSafeArea()
        // 状态栏不再靠 preferredColorScheme 跟随背景（见上，会染主页）；
        // 整页沉浸直接隐藏，浅色系统+深色背景时也不会黑字压黑底。
        .statusBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden(true)
        .onAppear {
            state.immersive3D = true
            customExists = CustomCarImage.exists(isT5: Prefs.isT5)
            if photoSkinImage == nil {
                photoSkinImage = PhotoSkinStore.load()
            }
            // 记住的是相册皮肤但图没了（被清过）：退回原车漆，
            // 不让车身贴一张不存在的图
            if skinIndex == PhotoSkinStore.skinId && photoSkinImage == nil {
                skinIndex = 0
            }
        }
        .photosPicker(isPresented: $showPhotoPicker,
                      selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let img = UIImage(data: data),
                      let saved = PhotoSkinStore.save(img)
                else { return }
                await MainActor.run {
                    photoSkinImage = saved
                    photoSkinVersion += 1
                    skinIndex = PhotoSkinStore.skinId
                    pickerItem = nil
                }
            }
        }
        .onDisappear { state.immersive3D = false }
        // 确认弹窗跟随点击部位：隐形锚点放在点击处上方 18pt，
        // popover 在锚点上方弹出、箭头朝下指点击处且不压部位
        .overlay {
            GeometryReader { _ in
                Color.clear
                    .frame(width: 1, height: 1)
                    .position(x: confirmPoint.x, y: confirmPoint.y - 18)
                    .popover(isPresented: Binding(
                        get: { confirm != nil },
                        set: { if !$0 { confirm = nil } }),
                        attachmentAnchor: .point(UnitPoint(x: 0.5, y: 0.5)),
                        arrowEdge: .bottom) {
                        confirmPopover
                    }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    // 部件热点层独立成子视图：v1.1.37/38 内联在 body 里时
    // ForEach+Button+Group 条件分支让编译器类型推断超时
    // （unable to type-check in reasonable time），拆出并显式类型后解决
    private var visibleHotspots: [PartHotspot] {
        hotspots.filter { (spot: PartHotspot) -> Bool in spot.visible }
    }

    private var hotspotLayer: some View {
        ForEach(visibleHotspots) { (spot: PartHotspot) in
            PartHotspotButton(
                spot: spot,
                iconName: hotspotIcon(spot.id),
                windowUp: !(car?.windowOpen ?? false),
                label: hotspotLabel(spot.id),
                action: { tapHotspot(spot.id, at: spot.point) })
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(overlayInk)
                    .frame(width: 38, height: 38)
                    .liquidGlassCircle()
            }
            Spacer()
            // 背景：点开向下展开选项列表点选，不再点一下轮换一个
            Button {
                withAnimation(.easeOut(duration: 0.18)) { showBgPicker.toggle() }
            } label: {
                Image(systemName: background.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(overlayInk)
                    .frame(width: 38, height: 38)
                    .liquidGlassCircle()
            }
            .accessibilityLabel("背景 · \(background.title)")
            // 涂鸦入口：右侧小按钮（画笔+涂鸦），点进涂鸦状态；
            // 进 3D 页默认看车+控车合并，不再有顶部页签排
            Button {
                mode = mode == .draw ? Car3DMode.viewControl : Car3DMode.draw
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: mode == .draw
                          ? "checkmark" : "paintbrush.pointed.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text(mode == .draw ? "完成" : "涂鸦")
                        .font(.footnote.weight(.semibold))
                }
                .foregroundColor(mode == .draw ? Color.white : overlayInk)
                .padding(.horizontal, 12)
                .frame(height: 38)
                .liquidGlass(cornerRadius: 19,
                             tint: mode == .draw ? Theme.mint : nil,
                             interactive: true)
            }
            .accessibilityLabel(mode == .draw ? "完成涂鸦" : "涂鸦")
        }
        .opacity(0.92)
    }

    private var statusChips: some View {
        HStack(spacing: 6) {
            if car?.locked == false { chip("未锁车", icon: "lock.open.fill") }
            if car?.windowOpen == true { windowChip }
            if car?.charging == true { chip("充电中", icon: "bolt.fill") }
            Spacer()
        }
    }


    // MARK: 选择器行子视图（拆出 ForEach 内联复杂表达式，防编译推断超时）

    private func swatchButton(color: Color, name: String,
                              selected: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Circle().fill(color)
                    .frame(width: 28, height: 28)
                    .overlay(Circle().stroke(
                        selected ? Theme.mint : overlaySub.opacity(0.55),
                        lineWidth: selected ? 2.5 : 1))
                Text(name).font(.caption2)
                    .foregroundColor(selected ? overlayInk : overlaySub)
            }
        }
    }

    private func bgPickerRow(_ bg: Car3DBackground) -> some View {
        let selected: Bool =
            background.resolved(systemDark: scheme == .dark) == bg
        return Button {
            backgroundIndex = bg.rawValue
            withAnimation(.easeOut(duration: 0.18)) { showBgPicker = false }
        } label: {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(LinearGradient(colors: bgThumbColors(bg),
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 44, height: 28)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(overlaySub.opacity(0.4), lineWidth: 0.5))
                Text(bg.title).font(.subheadline.weight(.medium))
                    .foregroundColor(overlayInk)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundColor(Theme.mint)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
    }

    private func lightEnvButton(_ env: Car3DLightEnv) -> some View {
        let selected: Bool = lightEnvIndex == env.id
        return Button { lightEnvIndex = env.id } label: {
            HStack(spacing: 5) {
                Image(systemName: env.icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(env.title).font(.caption.weight(.semibold))
            }
            .foregroundColor(selected ? Color.white : overlayInk)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(selected ? Theme.mint : overlayInk.opacity(0.10),
                        in: Capsule())
        }
    }

    private func skinButton(_ skin: CarSkin) -> some View {
        let selected: Bool = skinIndex == skin.id
        return Button { skinIndex = skin.id } label: {
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: skin.preview,
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                    .frame(width: 52, height: 34)
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(selected ? Theme.mint
                                         : overlaySub.opacity(0.45),
                                lineWidth: selected ? 2.5 : 1))
                Text(skin.name).font(.caption2)
                    .foregroundColor(selected ? overlayInk : overlaySub)
            }
        }
    }

    private func brushButton(index: Int, color: BrushColor) -> some View {
        let selected: Bool = brushIndex == index
        return Button { brushIndex = index } label: {
            Circle().fill(color.color)
                .frame(width: 30, height: 30)
                .overlay(Circle().stroke(
                    selected ? Theme.mint : overlaySub.opacity(0.55),
                    lineWidth: selected ? 2.5 : 1))
        }
    }

    private func stickerButton(_ stickerText: String) -> some View {
        let selected: Bool = sticker == stickerText
        return Button {
            sticker = selected ? nil : stickerText
        } label: {
            Text(stickerText).font(.system(size: 20, weight: .bold))
                .frame(width: 38, height: 34)
                .foregroundColor(selected ? Color.white : overlayInk)
                .background(selected ? Theme.mint : overlayInk.opacity(0.08))
                .cornerRadius(10)
        }
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if mode == .draw {
                brushControls
            } else {
                customizeTabs
                switch customizeTab {
                case 1: caliperWheelControls
                case 2: lightEnvControls
                case 3:
                    skinRow
                    customImageControls
                default: paintRow
                }
                Text("拖动旋转 · 点车门锁/解锁 · 点玻璃升降车窗 · 点车尾开后备箱")
                    .font(.caption2).foregroundColor(overlaySub)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .liquidGlass(cornerRadius: 22)
        .opacity(0.94)
    }

    private static let customizeTabTitles: [String] =
        ["车漆", "卡钳·轮毂", "灯光", "彩绘"]

    private func customizeTabButton(index: Int, title: String) -> some View {
        let selected: Bool = customizeTab == index
        return Button { customizeTab = index } label: {
            Text(title).font(.caption.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundColor(selected ? Color.white : overlayInk)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .background(selected ? Theme.mint : overlayInk.opacity(0.10),
                            in: Capsule())
        }
    }

    private var customizeTabs: some View {
        // 四页签等宽一屏全显：每签占满一份宽，不靠内容宽+Spacer 挤裁
        HStack(spacing: 6) {
            ForEach(Self.customizeTabTitles.indices, id: \.self) { (i: Int) in
                customizeTabButton(index: i,
                                   title: Self.customizeTabTitles[i])
            }
        }
    }

    /// 背景选项列表：缩略色块+名称+选中打勾，点选切换，点空白收起
    private var bgPickerPanel: some View {
        HStack {
            Spacer()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(Car3DBackground.pickerCases) { (bg: Car3DBackground) in
                        bgPickerRow(bg)
                    }
                }
                .padding(6)
            }
            .frame(width: 208)
            .frame(maxHeight: 320)
            .liquidGlass(cornerRadius: 18)
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func bgThumbColors(_ bg: Car3DBackground) -> [Color] {
        let pal = bg.palette(systemDark: scheme == .dark, soc: car?.soc)
        return [Color(uiColor: pal.top), Color(uiColor: pal.mid),
                Color(uiColor: pal.bot)]
    }

    /// 非五段背景的 SwiftUI 渐变层：全渐变融合无硬线，
    /// 柔光椭圆点缀（展厅光束/落日光晕/霓虹光带），场景背景透明透出
    private var backgroundLayer: some View {
        let pal = background.resolved(systemDark: scheme == .dark)
            .palette(systemDark: scheme == .dark, soc: car?.soc)
        return ZStack {
            LinearGradient(colors: [Color(uiColor: pal.top),
                                    Color(uiColor: pal.mid),
                                    Color(uiColor: pal.bot)],
                           startPoint: .top, endPoint: .bottom)
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                switch background.resolved(systemDark: scheme == .dark) {
                case .deepBlueHall:
                    // 径向渐变替代大半径模糊：观感同柔光，GPU 成本低得多
                    Ellipse().fill(RadialGradient(
                        colors: [Color(red: 0.45, green: 0.65, blue: 1.0).opacity(0.20), .clear],
                        center: .center, startRadius: 0, endRadius: w * 0.45))
                        .frame(width: w * 0.9, height: h * 0.16)
                        .position(x: w * 0.30, y: h * 0.80)
                    Ellipse().fill(RadialGradient(
                        colors: [Color(red: 0.55, green: 0.75, blue: 1.0).opacity(0.14), .clear],
                        center: .center, startRadius: 0, endRadius: w * 0.40))
                        .frame(width: w * 0.8, height: h * 0.14)
                        .position(x: w * 0.76, y: h * 0.74)
                case .sunset:
                    Circle().fill(RadialGradient(
                        colors: [Color(red: 1.0, green: 0.62, blue: 0.32).opacity(0.55), .clear],
                        center: .center, startRadius: 0, endRadius: w * 0.28))
                        .frame(width: w * 0.55, height: w * 0.55)
                        .position(x: w * 0.72, y: h * 0.58)
                case .neonNight:
                    Capsule().fill(Color(red: 0.20, green: 0.85, blue: 1.0)
                        .opacity(0.35)).blur(radius: 8)
                        .frame(width: w * 1.1, height: 10)
                        .rotationEffect(.degrees(-14))
                        .position(x: w * 0.5, y: h * 0.30)
                    Capsule().fill(Color(red: 0.95, green: 0.30, blue: 0.80)
                        .opacity(0.28)).blur(radius: 8)
                        .frame(width: w * 1.1, height: 10)
                        .rotationEffect(.degrees(-14))
                        .position(x: w * 0.5, y: h * 0.72)
                default:
                    EmptyView()
                }
            }
        }
    }

    private var caliperWheelControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("卡钳颜色").font(.caption).foregroundColor(overlaySub)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(carCalipers) { (c: CarCaliper) in
                        swatchButton(color: c.color, name: c.name,
                                     selected: caliperIndex == c.id) {
                            caliperIndex = c.id
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            Text("轮毂颜色").font(.caption).foregroundColor(overlaySub)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(carWheelStyles) { (w: CarWheelStyle) in
                        swatchButton(color: w.color, name: w.name,
                                     selected: wheelIndex == w.id) {
                            wheelIndex = w.id
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            Text("轮毂造型是模型固定款式，只能换颜色")
                .font(.caption2).foregroundColor(overlaySub)
        }
    }

    private var lightEnvControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("灯光环境（与右上角背景切换分开）")
                .font(.caption).foregroundColor(overlaySub)
            HStack(spacing: 10) {
                ForEach(Car3DLightEnv.allCases) { (env: Car3DLightEnv) in
                    lightEnvButton(env)
                }
                Spacer()
            }
        }
    }

    private var paintRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 16) {
            ForEach(carPaints) { (paintOption: CarPaint) in
                swatchButton(color: paintOption.color, name: paintOption.name,
                             selected: paintIndex == paintOption.id) {
                    paintIndex = paintOption.id
                }
            }
        }
        .padding(.horizontal, 2).padding(.vertical, 2)
        }
    }

    private var skinRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("彩绘（自有图案 + 相册选图）").font(.caption).foregroundColor(overlaySub)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(carSkins) { (skin: CarSkin) in
                        skinButton(skin)
                    }
                    // 相册选图：任意图片当皮肤（大花袄/照片/纹理都行）。
                    // 已有图时点它直接恢复上次图；选了它之后下方
                    // 出现图案大小滑杆和「换一张」。
                    Button {
                        if photoSkinImage != nil {
                            skinIndex = PhotoSkinStore.skinId
                        } else {
                            showPhotoPicker = true
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Group {
                                if let img = photoSkinImage {
                                    Image(uiImage: img)
                                        .resizable().scaledToFill()
                                } else {
                                    ZStack {
                                        Color.white.opacity(0.10)
                                        Image(systemName: "photo.badge.plus")
                                            .foregroundColor(overlayInk)
                                    }
                                }
                            }
                            .frame(width: 52, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .stroke(skinIndex == PhotoSkinStore.skinId
                                        ? Theme.mint
                                        : overlaySub.opacity(0.45),
                                        lineWidth: skinIndex == PhotoSkinStore.skinId
                                            ? 2.5 : 1))
                            Text("相册选图").font(.caption2)
                                .foregroundColor(skinIndex == PhotoSkinStore.skinId
                                                 ? overlayInk : overlaySub)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            if skinIndex == PhotoSkinStore.skinId {
                HStack(spacing: 10) {
                    Text("图案大小").font(.caption).foregroundColor(overlaySub)
                    // 滑杆是平铺密度：往右图案越小越密，
                    // 显示值取倒数让「大」对应大图案
                    Slider(value: Binding(
                        get: { 1.0 / photoSkinScale },
                        set: { photoSkinScale = 1.0 / $0 }),
                           in: 0.34...4.0).tint(Theme.mint)
                    Button("换一张") { showPhotoPicker = true }
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Theme.mint)
                }
                Text("图片只存本机，不上传")
                    .font(.caption2).foregroundColor(overlaySub)
            }
        }
    }

    private var customImageControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button {
                    customNote = "正在生成车图…"
                    saveToken += 1
                } label: {
                    Label("保存为我的车图", systemImage: "photo.badge.checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Theme.mint, in: Capsule())
                }
                if customExists {
                    Button {
                        CustomCarImage.delete(isT5: Prefs.isT5)
                        customExists = false
                        customNote = "已恢复默认车图"
                        WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
                    } label: {
                        Text("恢复默认车图").font(.caption)
                            .foregroundColor(overlayInk)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(overlayInk.opacity(0.10), in: Capsule())
                    }
                }
                Spacer()
            }
            if !customNote.isEmpty {
                Text(customNote).font(.caption2).foregroundColor(overlaySub)
            }
        }
    }

    private var brushControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            skinRow
            customImageControls
            HStack(spacing: 12) {
                ForEach(brushColors.indices, id: \.self) { (i: Int) in
                    brushButton(index: i, color: brushColors[i])
                }
                Spacer()
                Button(role: .destructive) {
                    clearToken += 1
                    graffitiNote = "涂鸦已清除"
                } label: {
                    Label("清除", systemImage: "trash").font(.caption)
                }
            }
            HStack(spacing: 10) {
                Text("画笔").font(.caption).foregroundColor(overlaySub)
                Slider(value: $brushSize, in: 3...24).tint(Theme.mint)
                Text("\(Int(brushSize))").font(.caption).foregroundColor(overlayInk).frame(width: 26)
            }
            HStack(spacing: 10) {
                Text("贴纸").font(.caption).foregroundColor(overlaySub)
                ForEach(stickerOptions, id: \.self) { (st: String) in
                    stickerButton(st)
                }
                Spacer()
                if !graffitiNote.isEmpty {
                    Text(graffitiNote).font(.caption2).foregroundColor(Theme.ok)
                }
            }
        }
    }

    private var windowChip: some View {
        HStack(spacing: 4) {
            WindowIcon(up: false, color: overlayInk)
                .scaleEffect(0.55)
                .frame(width: 20, height: 16)
            Text("车窗开").font(.caption).foregroundColor(overlayInk)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .liquidGlass(cornerRadius: 20)
    }

    private func chip(_ text: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.caption2).foregroundColor(overlayInk)
            Text(text).font(.caption).foregroundColor(overlayInk)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .liquidGlass(cornerRadius: 20)
    }

    // MARK: 控车确认

    private var confirmTitle: String {
        switch confirm {
        case .lockToggle: return state.lockStateStale ? "锁车状态可能不是最新的，确认锁定车辆？" : ((car?.locked ?? true) ? "确认解锁车辆？" : "确认锁车？")
        case .window(let open): return open ? "确认打开车窗？" : "确认关闭车窗？"
        case .windowVent: return "确认车窗通风留缝？"
        case .trunk: return "确认操作后备箱？请确认车后无障碍物"
        case nil: return ""
        }
    }
    private var confirmActionTitle: String {
        switch confirm {
        case .lockToggle: return state.lockStateStale ? "锁定" : ((car?.locked ?? true) ? "解锁" : "锁车")
        case .window(let open): return open ? "开窗" : "关窗"
        case .windowVent: return "通风留缝"
        case .trunk: return "开后备箱"
        case nil: return "确定"
        }
    }
    private func runConfirm() {
        let kind = confirm
        confirm = nil
        switch kind {
        case .lockToggle:
            let target = state.lockStateStale ? true : !(car?.locked ?? true)
            Task {
                let ok = await state.operate(.lock(target))
                if ok {
                    // 指令成功后车门开合动画示意（明示示意，非车门真开）
                    partActionKind = "lockDemo"; partActionToken += 1
                    showPartNote("车门动画为示意，锁车状态以状态显示为准")
                }
            }
        case .window(let open):
            Task {
                let ok = await state.operate(.window(open: open))
                if ok && !Prefs.isT5 {
                    // 指令成功后四门玻璃升降动画示意，失败不演；
                    // 无开度回读，动画不冒充真实开度比例
                    partActionKind = open ? "windowOpenAnim" : "windowCloseAnim"
                    partActionToken += 1
                    showPartNote("车窗动画为示意，开度以车辆为准")
                }
            }
        case .windowVent:
            Task {
                let ok = await state.operate(.windowVent)
                if ok && !Prefs.isT5 {
                    partActionKind = "windowVentAnim"; partActionToken += 1
                    showPartNote("车窗动画为示意，开度以车辆为准")
                }
            }
        case .trunk:
            Task {
                let ok = await state.operate(.trunk(open: true))
                if ok {
                    // 后备箱指令成功才掀开动画，失败不演
                    partActionKind = "trunkOpen"; partActionToken += 1
                }
            }
        case nil: break
        }
    }

    private func showPartNote(_ text: String) {
        partNote = text
        Task {
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            await MainActor.run { if partNote == text { partNote = "" } }
        }
    }

    private func hotspotIcon(_ id: String) -> String {
        switch id {
        case "door": return (car?.locked ?? true) ? "lock.fill" : "lock.open.fill"
        case "cap": return "bolt.fill"
        case "trunk": return "car.side.rear.open"
        case "spoiler": return "wind"
        case "window": return "rectangle.portrait.split.2x1"
        default: return "circle"
        }
    }

    private func hotspotLabel(_ id: String) -> String {
        switch id {
        case "door": return "车门锁解锁"
        case "cap": return "充电口盖演示"
        case "trunk": return "开后备箱"
        case "spoiler": return "尾翼升起演示"
        case "window": return "车窗升降"
        default: return id
        }
    }

    /// 圆形图标按钮：镜头推近部件+部件动画；车门/后备箱仍走原控车
    /// 确认弹窗（动画在指令成功后），充电盖/尾翼无远程指令只演示并标注。
    private func tapHotspot(_ id: String, at point: CGPoint) {
        confirmPoint = point
        switch id {
        case "door":
            partActionKind = "focusDoor"; partActionToken += 1
            confirm = .lockToggle
        case "trunk":
            partActionKind = "focusTrunk"; partActionToken += 1
            confirm = .trunk
        case "cap":
            partActionKind = "capDemo"; partActionToken += 1
            showPartNote("充电口盖动画演示（无远程开盖指令）")
        case "spoiler":
            partActionKind = "spoilerDemo"; partActionToken += 1
            showPartNote("尾翼动画演示（无远程尾翼指令）")
        case "window":
            partActionKind = "focusWindow"; partActionToken += 1
            confirm = .window(!(car?.windowOpen ?? false))
        default: break
        }
    }

    private var confirmPopover: some View {
        VStack(spacing: 12) {
            Text(confirmTitle)
                .font(.headline).foregroundColor(Theme.ink)
                .multilineTextAlignment(.center)
            Button { runConfirm() } label: {
                Text(confirmActionTitle)
                    .font(.body.weight(.semibold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(Theme.mint, in: RoundedRectangle(cornerRadius: 12))
            }
            if case .window = confirm {
                Button { confirm = .windowVent } label: {
                    Text("通风留缝")
                        .font(.body.weight(.semibold)).foregroundColor(Theme.mint)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            Button { confirm = nil } label: {
                Text("取消")
                    .font(.body.weight(.semibold)).foregroundColor(Theme.mint)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(Theme.tile, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(16)
        .frame(width: 260)
        .presentationCompactAdaptation(.popover)
    }

    private func handlePartTap(_ part: String, at point: CGPoint) {
        confirmPoint = point
        switch part {
        case "door": confirm = .lockToggle
        case "window":
            if !Prefs.isT5 {
                partActionKind = "focusWindow"; partActionToken += 1
            }
            confirm = .window(!(car?.windowOpen ?? false))
        case "trunk": confirm = .trunk
        case "headlight":
            state.statusText = "车灯暂无远程接口（官方指令表未核实到车灯指令）"
        default: break
        }
    }
}

// MARK: - SceneKit 视图

struct CarSceneView: UIViewRepresentable {
    var paint: CarPaint
    var background: Car3DBackground
    var systemDark: Bool
    var mode: Car3DMode
    var brushIndex: Int
    var brushSize: Double
    var sticker: String?
    var locked: Bool
    var windowOpen: Bool
    var charging: Bool
    var soc: Double? = nil
    var clearToken: Int
    var skinIndex: Int = 0
    var caliperIndex: Int = 0
    var wheelIndex: Int = 0
    var lightEnvIndex: Int = 0
    var photoSkinScale: Double = 1.0
    var photoSkinVersion: Int = 0
    var saveToken: Int = 0
    var partActionKind: String = ""
    var partActionToken: Int = 0
    var onHotspots: ([PartHotspot]) -> Void = { _ in }
    var onPartTap: (String, CGPoint) -> Void
    var onWindowSwipe: (Bool, CGPoint) -> Void
    var onGraffitiSaved: () -> Void
    var onCustomImageSaved: (Bool) -> Void = { _ in }

    func makeCoordinator() -> CarSceneCoordinator {
        // 复用缓存的 coordinator/scene：主页空闲时已预热建好，
        // 进页不再同步解码模型/编译 shader 卡一下
        CarSceneCache.obtain().coordinator
    }

    func makeUIView(context: Context) -> SCNView {
        let cached = CarSceneCache.obtain()
        cached.coordinator.attach(view: cached.view, clearToken: clearToken)
        cached.coordinator.apply(self)
        return cached.view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.apply(self)
    }

    static func dismantleUIView(_ uiView: SCNView,
                                coordinator: CarSceneCoordinator) {
        // 退出只摘 view、停惯性，场景留在缓存里下次进页直接复用
        coordinator.detach(view: uiView)
    }
}

/// 3D 场景缓存：同一 SCNView/coordinator/scene 全进程复用一份。
/// 以前每次进页 makeUIView 同步 setup/buildCar（解码混元多视角模型/贴图、
/// 内饰、热区、涂鸦、渐变图），首次渲染还要编译 shader/阴影/反射/MSAA，
/// 所以进入明显卡一下、退出不建场景不卡。现在主页停留约 1 秒后
/// 空闲预热并预渲染一帧，进页只 apply 当前车漆/背景/锁状态并重置相机。
/// 用户立刻进 3D（预热还没跑）则现场建一次，之后同样缓存复用。
enum CarSceneCache {
    private static var cachedView: SCNView?
    private static var cachedCoordinator: CarSceneCoordinator?

    static func obtain() -> (view: SCNView, coordinator: CarSceneCoordinator) {
        if let v = cachedView, let c = cachedCoordinator {
            v.removeFromSuperview()
            return (v, c)
        }
        let v = SCNView()
        v.antialiasingMode = .multisampling4X
        v.preferredFramesPerSecond = 60
        v.allowsCameraControl = false
        let c = CarSceneCoordinator()
        c.setup(view: v)
        cachedView = v
        cachedCoordinator = c
        return (v, c)
    }

    /// 空闲预热：按用户记住的车漆/背景建场景并预渲染一帧，
    /// 触发贴图上传与 shader/阴影/反射编译。已建好（用户已进过
    /// 3D）直接返回，绝不覆盖正在用的场景状态。
    static func prewarm() {
        guard cachedView == nil else { return }
        let defaults = UserDefaults.standard
        let paintIndex = defaults.object(forKey: "car3d.paint.v3") as? Int ?? 1
        let paint = carPaint(id: paintIndex)
        let bgIndex = defaults.object(forKey: "car3d.background.v5") as? Int
            ?? Car3DBackground.aurora.rawValue
        let background = Car3DBackground(rawValue: bgIndex) ?? Car3DBackground.aurora
        let systemDark = UITraitCollection.current.userInterfaceStyle == .dark
        let cached = obtain()
        cached.view.frame = UIScreen.main.bounds
        cached.coordinator.attach(view: cached.view, clearToken: 0)
        let skinIndex = defaults.object(forKey: "car3d.skin.v1") as? Int ?? 0
        let photoScale = defaults.object(forKey: "car3d.photoSkinScale.v1")
            as? Double ?? 1.0
        cached.coordinator.apply(CarSceneView(
            paint: paint, background: background, systemDark: systemDark,
            mode: .viewControl, brushIndex: 0, brushSize: 8, sticker: nil,
            locked: true, windowOpen: false, charging: false, clearToken: 0,
            skinIndex: skinIndex,
            caliperIndex: defaults.object(forKey: "car3d.caliper.v1") as? Int ?? 0,
            wheelIndex: defaults.object(forKey: "car3d.wheel.v1") as? Int ?? 0,
            lightEnvIndex: defaults.object(forKey: "car3d.lightEnv.v1") as? Int ?? 0,
            photoSkinScale: photoScale,
            onPartTap: { _, _ in }, onWindowSwipe: { _, _ in },
            onGraffitiSaved: {}))
        // 预渲染一帧：prepare 预编译 shader/上传贴图，snapshot 走完整
        // 渲染管线（含阴影/反射/MSAA），进页第一帧不再现编译
        if let scene = cached.view.scene {
            _ = cached.view.prepare(scene, shouldAbortBlock: nil)
        }
        _ = cached.view.snapshot()
        cached.coordinator.detach(view: cached.view)
    }
}

/// 相册图 CPU 采样器：三平面投影（按法线权重混合侧/顶/前后三组
/// 坐标），与原着色器同口径，但全在 CPU 算顶点色，不依赖 GPU 绑定。
struct PhotoSampler {
    private let pixels: [UInt8]
    private let w: Int
    private let h: Int

    init?(image: UIImage?) {
        guard let cg = image?.cgImage else { return nil }
        w = cg.width; h = cg.height
        guard w > 0, h > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &buf, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        pixels = buf
    }

    private func texel(u: Float, v: Float) -> (Float, Float, Float) {
        let fu = u - floor(u), fv = v - floor(v)
        let px = min(w - 1, max(0, Int(fu * Float(w))))
        let py = min(h - 1, max(0, Int(fv * Float(h))))
        let i = (py * w + px) * 4
        return (Float(pixels[i]) / 255, Float(pixels[i + 1]) / 255,
                Float(pixels[i + 2]) / 255)
    }

    func sample(x: Float, y: Float, z: Float,
                nx: Float, ny: Float, nz: Float,
                scale: Float) -> (Float, Float, Float) {
        var wx = pow(abs(nx), 4), wy = pow(abs(ny), 4), wz = pow(abs(nz), 4)
        let sum = max(wx + wy + wz, 0.0001)
        wx /= sum; wy /= sum; wz /= sum
        let side = texel(u: x * scale, v: -y * scale)
        let top = texel(u: x * scale, v: z * scale)
        let end = texel(u: z * scale, v: -y * scale)
        return (end.0 * wx + top.0 * wy + side.0 * wz,
                end.1 * wx + top.1 * wy + side.1 * wz,
                end.2 * wx + top.2 * wy + side.2 * wz)
    }
}

final class CarSceneCoordinator: NSObject, UIGestureRecognizerDelegate {
    private weak var view: SCNView?
    private let scene = SCNScene()
    private let cameraNode = SCNNode()
    private let carNode = SCNNode()
    private var bodyMaterial = SCNMaterial()
    private var caliperMaterial = SCNMaterial()
    private var ambientNode: SCNNode?
    private var sunNode: SCNNode?
    private var fillNode: SCNNode?
    private var rimNode: SCNNode?
    private var floorNode: SCNNode?
    private var appliedLightEnv: Int?
    private var mirrorL: SCNNode?
    private var mirrorR: SCNNode?
    // S5 可动部件节点（四门/充电盖/后备箱组/尾翼），铰链 pivot 原地转动
    private var partNodes: [String: SCNNode] = [:]
    private var partOpen: [String: Bool] = [:]
    // S5 四门玻璃节点（挂对应门下随门开合，自身下滑入门内）
    private var windowNodes: [String: SCNNode] = [:]
    private var windowDrop: Float = 0 // 0 全升起，1 全降下（示意）
    private static var cachedPartGeometry: [String: SCNGeometry] = [:]
    private var lastPartToken = 0
    private var camTarget = SCNVector3(0, 0.48, 0)
    private var camAnim: (from: (Float, Float, Float, SCNVector3),
                          to: (Float, Float, Float, SCNVector3),
                          start: CFTimeInterval)?
    private var chargeLight: SCNNode?
    private var graffitiNode = SCNNode()
    private var floorMaterial = SCNMaterial()

    // 初始相机：左前 45°、微俯，整车完整入画（竖屏横向视野窄，距离拉够）
    private static let homeYaw: Float = 0.80
    private static let homePitch: Float = 0.25
    private static let homeDistance: Float = 11.6
    private var yaw: Float = CarSceneCoordinator.homeYaw
    private var pitch: Float = CarSceneCoordinator.homePitch
    private var distance: Float = CarSceneCoordinator.homeDistance
    private var velYaw: Float = 0
    private var velPitch: Float = 0
    private var displayLink: CADisplayLink?
    private var lastPanPoint: CGPoint = .zero
    private var panStartPart: String?
    private var panStartPoint: CGPoint = .zero
    private var drawing = false
    private var lastDrawPoint: SCNVector3?

    private var props: CarSceneView?
    private var lastClearToken = 0
    private var lastSaveToken = 0
    private var appliedSkinKey: String?
    private var bodyNode: SCNNode?
    /// 已应用的背景档位/车漆：apply 每次 SwiftUI 更新都会被调用，
    /// 背景/车漆没变就不能重生成渐变图、重设场景背景（以前每帧都生成
    /// 2 张 512x256 渐变图，是进页卡顿的一部分）
    private var appliedStyle: String?
    private var envBaseIntensity: CGFloat = 0.85
    private var appliedPaintKey: String?
    /// 渐变图按档位缓存（深/浅各一份），全进程只生成一次
    private static var gradientCache: [String: UIImage] = [:]
    /// 模型几何缓存按车型各一份：解码只做一次，切换不串
    private static var cachedGeometry: [Bool: SCNGeometry] = [:]
    private static var cachedMirrors: (left: SCNGeometry, right: SCNGeometry)?
    /// 当前场景里建的是哪款车模；Prefs.isT5 变了就重建
    private var builtIsT5: Bool?
    private let modelNode = SCNNode()
    private var graffiti: [GraffitiPoint3D] = []
    // MARK: 建场景

    func setup(view: SCNView) {
        self.view = view
        view.scene = scene
        view.backgroundColor = .clear
        // 背景/环境图由紧接着的 apply 按当前档位设置（渐变图有缓存），
        // setup 不再预先生成两张深空渐变图白白耗时
        scene.lightingEnvironment.intensity = 0.0

        let cam = SCNCamera()
        cam.fieldOfView = 50
        cam.projectionDirection = .vertical
        cam.zNear = 0.1
        cam.zFar = 60
        cam.wantsHDR = true
        cam.wantsDepthOfField = false
        cam.bloomIntensity = 0.03
        cam.bloomThreshold = 1.0
        cam.bloomBlurRadius = 4
        cameraNode.camera = cam
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 430
        ambientNode = ambient
        scene.rootNode.addChildNode(ambient)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 940
        sun.light?.castsShadow = false // 自阴影把整车压黑，改假阴影
        sun.light?.shadowRadius = 6
        sun.light?.shadowSampleCount = 16
        sun.position = SCNVector3(5, 8, 4)
        sun.look(at: SCNVector3(0, 0, 0))
        sunNode = sun
        scene.rootNode.addChildNode(sun)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.intensity = 260
        fill.position = SCNVector3(-6, 3, -5)
        fillNode = fill
        scene.rootNode.addChildNode(fill)

        // 轮廓光：勾黑顶/车尾边缘，深色背景下车身不糊成一团
        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light?.type = .directional
        rim.light?.intensity = 520
        rim.light?.color = UIColor.white
        rim.position = SCNVector3(-7, 4, -6)
        rim.look(at: SCNVector3(0, 0.6, 0))
        rimNode = rim
        scene.rootNode.addChildNode(rim)

        buildGround()
        carNode.addChildNode(modelNode)
        buildCar()
        carNode.addChildNode(graffitiNode)
        scene.rootNode.addChildNode(carNode)
        loadGraffiti()
        updateCamera()

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        view.addGestureRecognizer(pinch)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        view.addGestureRecognizer(tap)
        let doubleTap = UITapGestureRecognizer(target: self,
                                               action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        view.addGestureRecognizer(doubleTap)
        // 单点等双击判定失败才触发：双击回正不误弹控车窗；
        // 拖动旋转时 tap 因位移自动取消，移动小才算点按
        tap.require(toFail: doubleTap)
    }

    /// 进页挂载：换成本次页面的 props 回调（apply 时写入）、重置相机、
    /// 并把 clearToken 基线对齐到新页面。新页面 clearToken 从 0 开始，
    /// 不能拿旧页面的 token 比较，否则会误清已有涂鸦。
    func attach(view: SCNView, clearToken: Int) {
        self.view = view
        if view.scene !== scene { view.scene = scene }
        stopInertia()
        velYaw = 0; velPitch = 0
        yaw = Self.homeYaw; pitch = Self.homePitch
        distance = Self.homeDistance
        camTarget = SCNVector3(0, 0.48, 0)
        camAnim = nil
        closeAllParts(animated: false)
        drawing = false
        lastDrawPoint = nil
        props = nil
        lastClearToken = clearToken
        updateCamera()
    }

    /// 退页摘下：停惯性、清本次回调，场景留缓存复用
    func detach(view: SCNView) {
        stopInertia()
        velYaw = 0; velPitch = 0
        drawing = false
        props = nil
        view.removeFromSuperview()
    }

    func apply(_ p: CarSceneView) {
        let first = props == nil
        props = p
        // 车型切换（S5/T5）后进页：几何缓存按车型取，重建车模节点
        if builtIsT5 != Prefs.isT5 { buildCar() }
        // AI 车模顶点色乘车漆色：与白各半混合，玻璃/轮毂不被压黑。
        // 车漆没变不重设材质（apply 每次 SwiftUI 更新都会进来）
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
        p.paint.ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        let paintKey = "\(p.paint.id)-\(p.skinIndex)"
        if appliedPaintKey != paintKey {
            appliedPaintKey = paintKey
            // 车漆色走 diffuse（顶点色全白时即原车漆）；
            // 皮肤时 diffuse 置白，图案色全在顶点色里
            bodyMaterial.diffuse.contents = p.skinIndex > 0
                ? UIColor.white
                : UIColor(red: min(r / 0.94, 1), green: min(g / 0.94, 1),
                          blue: min(b / 0.94, 1), alpha: 1)
            bodyMaterial.multiply.contents = UIColor.white
            if p.skinIndex > 0 {
                bodyMaterial.roughness.contents = 0.30
                bodyMaterial.metalness.contents = 0.10
                bodyMaterial.clearCoatRoughness.contents = 0.04
            } else {
                bodyMaterial.roughness.contents = p.paint.roughness
                bodyMaterial.metalness.contents = p.paint.metalness
                bodyMaterial.clearCoatRoughness.contents = p.paint.clearCoatRoughness
            }
        }
        // 卡钳换色：6 类独立材质，只改 diffuse，S5/T5 同效
        let caliper = carCalipers[min(max(p.caliperIndex, 0),
                                      carCalipers.count - 1)]
        caliperMaterial.diffuse.contents = caliper.ui
        caliperMaterial.roughness.contents = 0.30
        caliperMaterial.metalness.contents = 0.2
        // 皮肤/轮毂切换：重算顶点色几何并换上（CPU 计算，无着色器）
        let skinKey = "\(p.skinIndex)-\(p.photoSkinVersion)"
            + "-\(String(format: "%.3f", p.photoSkinScale))-\(Prefs.isT5)"
            + "-w\(p.wheelIndex)"
        if appliedSkinKey != skinKey {
            appliedSkinKey = skinKey
            applySkinGeometry(skin: p.skinIndex, scale: Float(p.photoSkinScale),
                              wheelIndex: p.wheelIndex)
        }
        applyLightEnv(p.lightEnvIndex)
        // 环境反射按车漆倍率：星钻黑压低才黑得正，不被背景染成蓝灰
        scene.lightingEnvironment.intensity = envBaseIntensity
            * (p.skinIndex > 0 ? 0.6 : p.paint.envScale)
        // 背景档位没变不重生成/重设渐变图与地面色
        let style = p.background.resolved(systemDark: p.systemDark)
        // 五段光影随电量段换色：段变了才重设环境图/地面色
        let styleKey = style == .aurora
            ? "aurora-\(ChargeStage.index(soc: p.soc))-\(p.systemDark)"
            : "\(style.rawValue)-\(p.systemDark)"
        if appliedStyle != styleKey {
            appliedStyle = styleKey
            let palette = style.palette(systemDark: p.systemDark, soc: p.soc)
            let env = gradientImage(palette, style: style, key: styleKey)
            // 五段光影背景由 SwiftUI 层 ChargeBgLight 动画绘制，
            // 场景背景透明透出；其余档位用渐变图作背景
            scene.background.contents = nil // 背景由 SwiftUI 渐变层绘制，无硬线
            scene.lightingEnvironment.contents = env
            envBaseIntensity = palette.dark ? 0.85 : 0.65
            scene.lightingEnvironment.intensity = envBaseIntensity
            * (p.skinIndex > 0 ? 0.6 : p.paint.envScale)
            // 地面颜色跟随背景档位，与渐变下部融合
            // 地面色去饱和压向中性灰：带色地面会把倒影染成青紫怪色
            // （五段光影地面深青+皮肤顶点色，倒影与车身对不上）
            var fr: CGFloat = 0, fg: CGFloat = 0, fb: CGFloat = 0, fa: CGFloat = 0
            palette.floor.getRed(&fr, green: &fg, blue: &fb, alpha: &fa)
            let lum = (fr + fg + fb) / 3
            floorMaterial.diffuse.contents = UIColor(
                red: lum + (fr - lum) * 0.25,
                green: lum + (fg - lum) * 0.25,
                blue: lum + (fb - lum) * 0.25,
                alpha: style.floorAlpha)
            // 深蓝展厅地面反光更强（工坊式镜面地面），其余档位常规
(floorNode?.geometry as? SCNFloor)?.reflectivity = style.floorReflectivity
        }
        // 锁车折叠后视镜 / 解锁展开
        let fold: Float = p.locked ? 0.55 : 0.0
        mirrorL?.eulerAngles.y = fold
        mirrorR?.eulerAngles.y = -fold
        // 车窗状态由状态芯片显示；座舱为一体玻璃house，不再叠侧窗盒（会错位）
        _ = p.windowOpen
        chargeLight?.isHidden = !p.charging
        if !first && p.clearToken != lastClearToken {
            graffiti = []
            graffitiNode.childNodes.forEach { $0.removeFromParentNode() }
            saveGraffiti()
        }
        lastClearToken = p.clearToken
        if !first && p.saveToken != lastSaveToken {
            let callback = p.onCustomImageSaved
            DispatchQueue.main.async { [weak self] in
                guard let self else { callback(false); return }
                callback(self.saveCustomCarImage())
            }
        }
        lastSaveToken = p.saveToken
        if !first && p.partActionToken != lastPartToken {
            performPartAction(p.partActionKind)
        }
        lastPartToken = p.partActionToken
        publishHotspots()
    }

    // MARK: 部件动画（S5 四门/充电盖/后备箱/尾翼真几何铰链转动）

    /// 铰链（整车坐标，按部件包围盒前缘/上缘量取）：
    /// 前门 x=0.95、后门 x=-0.18（前缘竖轴），充电盖 x=-1.49，
    /// 后备箱 x=-1.90,y=1.18（上缘横轴），尾翼 x=-2.05,y=1.02。
    private static let partHinges: [String: SCNVector3] = [
        "doorFL": SCNVector3(0.95, 0.8, -0.90),
        "doorFR": SCNVector3(0.95, 0.8, 0.90),
        "doorRL": SCNVector3(-0.18, 0.8, -0.90),
        "doorRR": SCNVector3(-0.18, 0.8, 0.90),
        "cap": SCNVector3(-1.49, 0.94, -0.91),
        "trunk": SCNVector3(-1.90, 1.18, 0),
        "spoiler": SCNVector3(-2.05, 1.02, 0),
    ]

    private func closeAllParts(animated: Bool) {
        for (id, node) in partNodes {
            node.removeAllActions()
            if animated {
                node.runAction(.group([
                    .rotateTo(x: 0, y: 0, z: 0, duration: 0.7),
                    .move(to: Self.partHinges[id] ?? node.position,
                          duration: 0.7),
                ]))
            } else {
                node.eulerAngles = SCNVector3Zero
                if let hinge = Self.partHinges[id] { node.position = hinge }
            }
            partOpen[id] = false
        }
        setWindows(drop: 0, animated: animated)
    }

    /// 四门玻璃升降：drop 0 全升起 / 0.18 通风留缝示意 / 1 全降下。
    /// 玻璃高约 0.45m，全降下滑 0.42m 入门内隐藏；缓入缓出。
    /// 只是动画示意，无开度回读不冒充真实比例。
    private func setWindows(drop: Float, animated: Bool) {
        windowDrop = drop
        for (id, node) in windowNodes {
            guard let parent = CarModelData.s5WindowSpecs()
                .first(where: { $0.id == id })?.parent,
                  let hinge = Self.partHinges[parent] else { continue }
            node.removeAllActions()
            let target = SCNVector3(hinge.x, hinge.y - 0.42 * drop, hinge.z)
            if animated {
                let a = SCNAction.move(to: target, duration: 1.1)
                a.timingMode = .easeInEaseOut
                node.runAction(a)
            } else {
                node.position = target
            }
        }
    }

    private func togglePart(_ id: String, open: Bool? = nil) {
        guard let node = partNodes[id] else { return }
        let target = open ?? !(partOpen[id] ?? false)
        partOpen[id] = target
        node.removeAllActions()
        let dur: TimeInterval = 0.9
        func rot(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNAction {
            let a = SCNAction.rotateTo(x: target ? x : 0,
                                       y: target ? y : 0,
                                       z: target ? z : 0, duration: dur)
            a.timingMode = .easeInEaseOut
            return a
        }
        switch id {
        case "doorFL", "doorRL": node.runAction(rot(0, -0.85, 0))
        case "doorFR", "doorRR": node.runAction(rot(0, 0.85, 0))
        case "cap": node.runAction(rot(0, -1.15, 0))
        case "trunk": node.runAction(rot(0, 0, -0.62))
        case "spoiler":
            // 尾翼升起：上抬 0.13 + 后倾，演示动画（无远程指令）
            let hinge = Self.partHinges[id]!
            let move = SCNAction.move(
                to: SCNVector3(hinge.x, hinge.y + (target ? 0.13 : 0),
                               hinge.z), duration: dur)
            move.timingMode = .easeInEaseOut
            node.runAction(.group([move, rot(0, 0, -0.16)]))
        default: break
        }
    }

    /// 镜头平滑推近部件：yaw/pitch/distance/注视点四元组缓动插值
    private func focusCamera(yaw ty: Float, pitch tp: Float,
                             distance td: Float, target tt: SCNVector3) {
        // yaw 走最短弧，避免绕远路转一圈
        var dy = ty - yaw
        while dy > .pi { dy -= 2 * .pi }
        while dy < -.pi { dy += 2 * .pi }
        camAnim = (from: (yaw, pitch, distance, camTarget),
                   to: (yaw + dy, tp, td, tt),
                   start: CACurrentMediaTime())
        startInertia()
    }

    private func performPartAction(_ kind: String) {
        guard !Prefs.isT5 else { return } // T5 无部件分区，不演
        switch kind {
        case "focusDoor":
            focusCamera(yaw: 2.55, pitch: 0.30, distance: 6.4,
                        target: SCNVector3(0.30, 0.75, -0.55))
        case "lockDemo":
            // 锁/解锁成功后左前门开合示意（界面已明示非车门真开）
            focusCamera(yaw: 2.55, pitch: 0.30, distance: 6.4,
                        target: SCNVector3(0.30, 0.75, -0.55))
            togglePart("doorFL", open: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) {
                [weak self] in self?.togglePart("doorFL", open: false)
            }
        case "capDemo":
            focusCamera(yaw: 2.80, pitch: 0.28, distance: 5.4,
                        target: SCNVector3(-1.55, 0.92, -0.85))
            togglePart("cap")
        case "focusTrunk":
            focusCamera(yaw: -1.25, pitch: 0.34, distance: 6.6,
                        target: SCNVector3(-1.95, 0.90, 0))
        case "trunkOpen":
            focusCamera(yaw: -1.25, pitch: 0.34, distance: 6.6,
                        target: SCNVector3(-1.95, 0.90, 0))
            togglePart("trunk", open: true)
        case "focusWindow":
            focusCamera(yaw: 2.55, pitch: 0.26, distance: 6.2,
                        target: SCNVector3(-0.10, 0.95, -0.55))
        case "windowOpenAnim":
            focusCamera(yaw: 2.55, pitch: 0.26, distance: 6.2,
                        target: SCNVector3(-0.10, 0.95, -0.55))
            setWindows(drop: 1, animated: true)
        case "windowCloseAnim":
            focusCamera(yaw: 2.55, pitch: 0.26, distance: 6.2,
                        target: SCNVector3(-0.10, 0.95, -0.55))
            setWindows(drop: 0, animated: true)
        case "windowVentAnim":
            focusCamera(yaw: 2.55, pitch: 0.26, distance: 6.2,
                        target: SCNVector3(-0.10, 0.95, -0.55))
            setWindows(drop: 0.18, animated: true)
        case "spoilerDemo":
            focusCamera(yaw: -1.25, pitch: 0.34, distance: 6.6,
                        target: SCNVector3(-1.95, 0.90, 0))
            togglePart("spoiler")
        default: break
        }
    }

    /// 部件锚点投影到屏幕，圆形图标按钮贴部件跟随旋转；
    /// 背向相机的一侧隐藏（左门/充电盖看左侧，尾部看车尾）。
    private var lastHotspotPublish: CFTimeInterval = 0
    private func publishHotspots(force: Bool = false) {
        // 节流到约 20fps：每帧回调会触发整页 SwiftUI 重算（背景模糊+
        // 玻璃面板），是旋转卡顿主因；按钮跟随 50ms 一跳肉眼无感
        let now = CACurrentMediaTime()
        if !force && now - lastHotspotPublish < 0.05 { return }
        lastHotspotPublish = now
        guard let v = view, let p = props else { return }
        if Prefs.isT5 || p.mode == .draw {
            p.onHotspots([])
            return
        }
        let anchors: [(String, SCNVector3, Bool)] = [
            ("door", SCNVector3(0.10, 0.88, -1.04), cos(yaw) < -0.15),
            ("window", SCNVector3(0.28, 1.24, -1.00), cos(yaw) < -0.15),
            ("cap", SCNVector3(-1.60, 0.98, -1.02), cos(yaw) < -0.15),
            ("trunk", SCNVector3(-2.48, 0.92, 0.45), sin(yaw) < -0.15),
            ("spoiler", SCNVector3(-2.32, 1.28, -0.45), sin(yaw) < -0.15),
        ]
        let spots = anchors.map { id, pos, facing in
            let proj = v.projectPoint(pos)
            let pt = CGPoint(x: CGFloat(proj.x), y: CGFloat(proj.y))
            let inBounds = pt.x > 24 && pt.x < v.bounds.width - 24
                && pt.y > 70 && pt.y < v.bounds.height - 210
            return PartHotspot(id: id, point: pt,
                               visible: facing && inBounds && proj.z < 1)
        }
        p.onHotspots(spots)
    }

    /// 灯光环境：只调四盏灯强度/色温与环境反射倍率，
    /// 不动背景档位，两者可自由组合。摄影棚=原参数。
    private func applyLightEnv(_ index: Int) {
        guard appliedLightEnv != index else { return }
        appliedLightEnv = index
        let env = Car3DLightEnv(rawValue: index) ?? Car3DLightEnv.studio
        func set(_ node: SCNNode?, _ intensity: CGFloat, _ color: UIColor) {
            node?.light?.intensity = intensity
            node?.light?.color = color
        }
        switch env {
        case .studio:
            set(ambientNode, 430, .white)
            set(sunNode, 940, .white)
            set(fillNode, 260, .white)
            set(rimNode, 520, .white)
        case .sunsetGlow:
            let warm = UIColor(red: 1.0, green: 0.72, blue: 0.45, alpha: 1)
            set(ambientNode, 300, UIColor(red: 1.0, green: 0.85, blue: 0.70, alpha: 1))
            set(sunNode, 1050, warm)
            set(fillNode, 150, UIColor(red: 0.75, green: 0.65, blue: 0.90, alpha: 1))
            set(rimNode, 650, UIColor(red: 1.0, green: 0.60, blue: 0.35, alpha: 1))
        case .neonNight:
            set(ambientNode, 220, UIColor(red: 0.55, green: 0.70, blue: 1.0, alpha: 1))
            set(sunNode, 620, UIColor(red: 0.75, green: 0.85, blue: 1.0, alpha: 1))
            set(fillNode, 420, UIColor(red: 0.95, green: 0.35, blue: 0.85, alpha: 1))
            set(rimNode, 800, UIColor(red: 0.25, green: 0.90, blue: 1.0, alpha: 1))
        }
    }

    // MARK: 皮肤顶点色（CPU 计算，替代失败的 shaderModifiers）

    /// 按当前皮肤重算车身/后视镜几何的顶点色并换上。
    /// skin=0 顶点色全白（diffuse 车漆色直出）；1-6 预设图案；
    /// 7 相册图三平面采样。非车漆类顶点保持白色，不染玻璃/轮毂。
    private func applySkinGeometry(skin: Int, scale: Float, wheelIndex: Int) {
        let photo = skin == PhotoSkinStore.skinId
            ? PhotoSampler(image: PhotoSkinStore.load()) : nil
        func recolor(_ node: SCNNode?, base: SCNGeometry?) {
            guard let node, let base else { return }
            node.geometry = Self.coloredGeometry(base, skin: skin,
                                                 scale: scale, photo: photo,
                                                 wheelIndex: wheelIndex)
            node.geometry?.materials = CarModelData.materials(
                body: bodyMaterial, caliper: caliperMaterial,
                vertexColored: true)
        }
        recolor(bodyNode, base: Self.cachedGeometry[Prefs.isT5])
        for (id, node) in partNodes {
            recolor(node, base: Self.cachedPartGeometry[id])
        }
        for (id, node) in windowNodes {
            recolor(node, base: Self.cachedPartGeometry[id])
        }
        if let mirrors = Self.cachedMirrors {
            recolor(mirrorL, base: mirrors.left)
            recolor(mirrorR, base: mirrors.right)
        }
    }

    /// 给基础几何加 .color source：车漆类（class 0）顶点按皮肤图案上色
    /// （skin=0 全白走车漆 diffuse）；3/4 类（明银/枪灰，含轮毂与镀铬）
    /// 顶点色承载原色，轮区顶点按所选轮毂色覆盖，镀铬/车标不在轮区不动；
    /// 其余类白色。3/4 类材质 diffuse 因此置白（vertexColored）。
    /// 读不出位置/索引就原样返回基础几何（纯车漆，绝不品红）。
    private static func coloredGeometry(_ base: SCNGeometry, skin: Int,
                                        scale: Float,
                                        photo: PhotoSampler?,
                                        wheelIndex: Int) -> SCNGeometry {
        guard let posSrc = base.sources(for: .vertex).first,
              let nrmSrc = base.sources(for: .normal).first,
              base.elements.count == CarModelData.elementOrder.count
        else { return base }
        let count = posSrc.vectorCount
        func floats(_ src: SCNGeometrySource) -> [Float] {
            let n = src.vectorCount * src.componentsPerVector
            var out = [Float](repeating: 0, count: n)
            src.data.withUnsafeBytes { buf in
                guard let addr = buf.baseAddress else { return }
                // 本软件几何源均为 Float 紧密排布（makeGeometry 构造）
                memcpy(&out, addr, min(n * 4, src.data.count))
            }
            return out
        }
        let pos = floats(posSrc)
        let nrm = floats(nrmSrc)
        guard pos.count >= count * 3, nrm.count >= count * 3 else { return base }
        // 每顶点材质类：共享顶点车漆类优先，其次 3/4 类
        var vertexClass = [Int](repeating: -1, count: count)
        for (ei, cls) in CarModelData.elementOrder.enumerated()
        where cls != 0 {
            base.elements[ei].data.withUnsafeBytes { buf in
                guard let addr = buf.baseAddress else { return }
                let idx = addr.assumingMemoryBound(to: UInt32.self)
                for i in 0..<(base.elements[ei].data.count / 4) {
                    let v = Int(idx[i])
                    if v < count && vertexClass[v] < 0 { vertexClass[v] = cls }
                }
            }
        }
        if let ei = CarModelData.elementOrder.firstIndex(of: 0) {
            base.elements[ei].data.withUnsafeBytes { buf in
                guard let addr = buf.baseAddress else { return }
                let idx = addr.assumingMemoryBound(to: UInt32.self)
                for i in 0..<(base.elements[ei].data.count / 4) {
                    let v = Int(idx[i])
                    if v < count { vertexClass[v] = 0 }
                }
            }
        }
        let wheel = carWheelStyles[min(max(wheelIndex, 0),
                                       carWheelStyles.count - 1)]
        // 轮区：轮心 S5 ±1.47 / T5 前1.43后-1.50（主页小车模同口径量取）
        let frontX: Float = Prefs.isT5 ? 1.43 : 1.47
        let rearX: Float = Prefs.isT5 ? -1.50 : -1.47
        func inWheel(_ x: Float, _ y: Float, _ z: Float) -> Bool {
            y > 0.02 && y < 0.74 && abs(z) > 0.60
                && (abs(x - frontX) < 0.42 || abs(x - rearX) < 0.42)
        }
        var colors = [Float](repeating: 1, count: count * 3)
        for i in 0..<count {
            let x = pos[i * 3], y = pos[i * 3 + 1], z = pos[i * 3 + 2]
            var c: (Float, Float, Float) = (1, 1, 1)
            switch vertexClass[i] {
            case 0 where skin > 0:
                if skin == PhotoSkinStore.skinId, let photo {
                    c = photo.sample(x: x, y: y, z: z,
                                     nx: nrm[i * 3], ny: nrm[i * 3 + 1],
                                     nz: nrm[i * 3 + 2], scale: scale)
                } else if skin == PhotoSkinStore.skinId {
                    c = (1, 1, 1) // 图丢了退白，不贴不存在的图
                } else {
                    c = CarSkinPaint.color(skin: skin, x: x, y: y, z: z)
                }
            case 3, 4:
                // 原色：3 明银 / 4 枪灰（与旧材质 diffuse 同值）
                c = vertexClass[i] == 3 ? (0.78, 0.82, 0.86)
                                        : (0.16, 0.18, 0.21)
                if let rgb = wheel.rgb, inWheel(x, y, z) {
                    // 4 类压暗一档保留轮毂层次
                    let k: Float = vertexClass[i] == 3 ? 1 : 0.55
                    c = (rgb.0 * k, rgb.1 * k, rgb.2 * k)
                }
            default:
                break
            }
            colors[i * 3] = min(max(c.0, 0), 1)
            colors[i * 3 + 1] = min(max(c.1, 0), 1)
            colors[i * 3 + 2] = min(max(c.2, 0), 1)
        }
        let colorSrc = colors.withUnsafeBufferPointer {
            SCNGeometrySource(data: Data(buffer: $0), semantic: .color,
                              vectorCount: count, usesFloatComponents: true,
                              componentsPerVector: 3, bytesPerComponent: 4,
                              dataOffset: 0, dataStride: 12)
        }
        let sources = base.sources.filter { $0.semantic != .color } + [colorSrc]
        return SCNGeometry(sources: sources, elements: base.elements)
    }

    // MARK: 保存为我的车图（离屏渲染 + 透明抠图 + 自动裁剪）

    /// 按主页车图角度（左前 45°微俯）离屏渲染当前车模（皮肤+涂鸦+车漆），
    /// 黑白双背景差分抠出透明底，自动裁到车身范围存 App Group，
    /// 主页/小组件优先显示。渲染期间隐藏地面/停车线/充电灯，
    /// 保留车底柔影；完事恢复场景与相机，用户当前视角不受影响。
    private func saveCustomCarImage() -> Bool {
        let isT5 = Prefs.isT5
        let size = CGSize(width: 1320, height: 700)
        // 暂存并切到主页角度
        let savedYaw = yaw, savedPitch = pitch, savedDistance = distance
        let savedTarget = camTarget
        closeAllParts(animated: false)
        yaw = Self.homeYaw; pitch = 0.22; distance = 8.8
        camTarget = SCNVector3(0, 0.48, 0)
        updateCamera()
        let groundNodes = scene.rootNode.childNodes.filter { $0.name == "ground" }
        groundNodes.forEach { $0.isHidden = true }
        let chargeWasHidden = chargeLight?.isHidden ?? true
        chargeLight?.isHidden = true
        let savedBackground = scene.background.contents
        defer {
            scene.background.contents = savedBackground
            groundNodes.forEach { $0.isHidden = false }
            chargeLight?.isHidden = chargeWasHidden
            yaw = savedYaw; pitch = savedPitch; distance = savedDistance
            camTarget = savedTarget
            updateCamera()
        }
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = scene
        renderer.pointOfView = cameraNode
        func render(on bg: UIColor) -> UIImage? {
            scene.background.contents = bg
            return renderer.snapshot(atTime: 0, with: size,
                                     antialiasingMode: .multisampling4X)
        }
        guard let onBlack = render(on: .black),
              let onWhite = render(on: .white),
              let cut = Self.alphaCutout(black: onBlack, white: onWhite),
              let trimmed = Self.trimTransparent(cut)
        else { return false }
        let ok = CustomCarImage.save(trimmed, isT5: isT5)
        WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
        return ok || CustomCarImage.exists(isT5: isT5)
    }

    /// 差分抠图：同一画面黑/白底各渲一遍，
    /// alpha = 1 - (白底图 - 黑底图)，前景色 = 黑底图 / alpha。
    /// 不依赖渲染器是否输出透明通道，边缘半透明像素也准。
    private static func alphaCutout(black: UIImage, white: UIImage) -> UIImage? {
        guard let bImg = black.cgImage, let wImg = white.cgImage,
              bImg.width == wImg.width, bImg.height == wImg.height
        else { return nil }
        let w = bImg.width, h = bImg.height
        func pixels(_ img: CGImage) -> [UInt8]? {
            var buf = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(
                data: &buf, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            // Quartz 坐标翻转：不翻读出的像素行序是倒的，成图会上下颠倒
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return buf
        }
        guard let bp = pixels(bImg), let wp = pixels(wImg) else { return nil }
        var out = [UInt8](repeating: 0, count: w * h * 4)
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            // 三通道差取最大估 alpha（彩色边缘不漏）
            let d = max(Int(wp[i]) - Int(bp[i]),
                        Int(wp[i + 1]) - Int(bp[i + 1]),
                        Int(wp[i + 2]) - Int(bp[i + 2]))
            let a = max(0, min(255, 255 - d))
            out[i + 3] = UInt8(a)
            if a > 0 {
                // 输出预乘格式，与 CGContext premultipliedLast 一致：
                // 黑底图本身就是前景*alpha，直接用
                out[i] = bp[i]; out[i + 1] = bp[i + 1]; out[i + 2] = bp[i + 2]
            }
        }
        guard let ctx = CGContext(
            data: &out, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = ctx.makeImage()
        else { return nil }
        return UIImage(cgImage: cg)
    }

    /// 自动裁剪到不透明像素范围（留 2% 边距），长边压到 990px 优化体积
    private static func trimTransparent(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &buf, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where buf[(y * w + x) * 4 + 3] > 8 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let padX = Int(Double(maxX - minX) * 0.02) + 4
        let padY = Int(Double(maxY - minY) * 0.02) + 4
        let rect = CGRect(x: max(0, minX - padX), y: max(0, minY - padY),
                          width: min(w, maxX + padX + 1) - max(0, minX - padX),
                          height: min(h, maxY + padY + 1) - max(0, minY - padY))
        guard let cropped = cg.cropping(to: rect) else { return nil }
        let scale = min(1.0, 990.0 / Double(cropped.width))
        if scale >= 1 { return UIImage(cgImage: cropped) }
        let newSize = CGSize(width: Double(cropped.width) * scale,
                             height: Double(cropped.height) * scale)
        return UIGraphicsImageRenderer(size: newSize).image { _ in
            UIImage(cgImage: cropped).draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    private func gradientImage(
        _ palette: (top: UIColor, mid: UIColor, bot: UIColor,
                    floor: UIColor, dark: Bool),
        style: Car3DBackground, key: String) -> UIImage {
        if let cached = Self.gradientCache[key] { return cached }
        let img = renderGradientImage(palette, style: style)
        Self.gradientCache[key] = img
        return img
    }

    private func renderGradientImage(
        _ palette: (top: UIColor, mid: UIColor, bot: UIColor,
                    floor: UIColor, dark: Bool),
        style: Car3DBackground) -> UIImage {
        let size = CGSize(width: 512, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let colors = [palette.top.cgColor, palette.mid.cgColor,
                          palette.bot.cgColor] as CFArray
            let space = CGColorSpaceCreateDeviceRGB()
            if let grad = CGGradient(colorsSpace: space, colors: colors,
                                     locations: [0, 0.55, 1]) {
                ctx.cgContext.drawLinearGradient(
                    grad, start: .zero,
                    end: CGPoint(x: 0, y: size.height), options: [])
            }
            // 程序化光效（按背景档位）
            let g = ctx.cgContext
            // 确定性伪随机星点（深空/极光共用，极光更疏）
            func stars(count: Int, maxY: CGFloat, alpha: CGFloat) {
                var seed: UInt64 = 0x9E3779B97F4A7C15
                func rand() -> CGFloat {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return CGFloat(seed >> 33) / CGFloat(1 << 31)
                }
                for _ in 0..<count {
                    let x = rand() * size.width
                    let y = rand() * maxY
                    let r = 0.6 + rand() * 1.4
                    g.setFillColor(UIColor.white
                        .withAlphaComponent(alpha * (0.35 + rand() * 0.65)).cgColor)
                    g.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
                }
            }
            switch style {
            case .deepSpace, .lightHall, .neonNight:
                break
            case .deepBlueHall:
                // 地面光束：两道斜射柔光椭圆 + 地平线辉光带，
                // 程序化绘制；地面 SCNFloor 反射出车身倒影
                for (cx, cy, w, h, a) in [(0.22, 0.86, 0.62, 0.13, 0.34),
                                          (0.78, 0.80, 0.50, 0.10, 0.26),
                                          (0.50, 0.94, 0.90, 0.12, 0.20)] {
                    g.setFillColor(UIColor(red: 0.55, green: 0.75, blue: 1.0,
                                           alpha: a).cgColor)
                    g.fillEllipse(in: CGRect(
                        x: size.width * (cx - w / 2),
                        y: size.height * (cy - h / 2),
                        width: size.width * w, height: size.height * h))
                }
                g.setFillColor(UIColor(red: 0.35, green: 0.60, blue: 1.0,
                                       alpha: 0.30).cgColor)
                g.fill(CGRect(x: 0, y: size.height * 0.66,
                              width: size.width, height: 2))
            case .aurora:
                // 环境反射用段色柔光带（背景本体是 SwiftUI 动画层，
                // 这张图只作车漆反射/环境光，色相与光影一致）
                for (i, y) in [0.30, 0.48, 0.66].enumerated() {
                    let w = size.width * (1.15 - CGFloat(i) * 0.14)
                    let h: CGFloat = 52
                    g.setFillColor(palette.mid
                        .withAlphaComponent(palette.dark ? 0.55 : 0.35).cgColor)
                    g.fillEllipse(in: CGRect(
                        x: size.width * (i % 2 == 0 ? 0.08 : 0.30) - w / 2,
                        y: size.height * y - h / 2, width: w, height: h))
                }
            case .mist:
                // 横向雾带: 多层半透明椭圆雾团, 远近错落
                var seed: UInt64 = 0x2545F4914F6CDD1D
                func rand() -> CGFloat {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return CGFloat(seed >> 33) / CGFloat(1 << 31)
                }
                for i in 0..<26 {
                    let w = 130 + rand() * 260
                    let h = 12 + rand() * 26
                    let x = rand() * size.width - w / 2
                    let y = size.height * (0.30 + 0.62 * CGFloat(i) / 26) + rand() * 10
                    g.setFillColor(UIColor.white
                        .withAlphaComponent(0.05 + rand() * 0.10).cgColor)
                    g.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
                }
                // 雾中淡日
                let c = CGPoint(x: size.width * 0.70, y: size.height * 0.34)
                g.setFillColor(UIColor.white.withAlphaComponent(0.35).cgColor)
                g.fillEllipse(in: CGRect(x: c.x - 26, y: c.y - 26, width: 52, height: 52))
            case .sunset:
                // 落日光晕 + 日轮
                let center = CGPoint(x: size.width * 0.72, y: size.height * 0.62)
                let glowColors = [
                    UIColor(red: 1.0, green: 0.62, blue: 0.30, alpha: 0.85).cgColor,
                    UIColor(red: 0.95, green: 0.40, blue: 0.35, alpha: 0.35).cgColor,
                    UIColor(red: 0.90, green: 0.35, blue: 0.40, alpha: 0.0).cgColor,
                ] as CFArray
                if let glow = CGGradient(colorsSpace: space, colors: glowColors,
                                         locations: [0, 0.45, 1]) {
                    g.drawRadialGradient(glow, startCenter: center, startRadius: 0,
                                         endCenter: center, endRadius: 190,
                                         options: [])
                }
                g.setFillColor(UIColor(red: 1.0, green: 0.78, blue: 0.45,
                                       alpha: 0.95).cgColor)
                g.fillEllipse(in: CGRect(x: center.x - 34, y: center.y - 34,
                                         width: 68, height: 68))
                // 落叶粒子: 暖色小点散布下半部
                var seed: UInt64 = 0x9E3779B97F4A7C15
                func rand() -> CGFloat {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return CGFloat(seed >> 33) / CGFloat(1 << 31)
                }
                for _ in 0..<130 {
                    let x = rand() * size.width
                    let y = size.height * (0.42 + rand() * 0.56)
                    let r = 1.2 + rand() * 2.6
                    g.setFillColor(UIColor(red: 0.95, green: 0.55 + rand() * 0.25,
                                           blue: 0.22,
                                           alpha: 0.25 + rand() * 0.5).cgColor)
                    g.fillEllipse(in: CGRect(x: x, y: y, width: r * 1.6, height: r))
                }
            }
            // 环境高光带已移除：会被地面反射成大面积过曝白光柱
        }
    }

    // MARK: 地面倒影

    /// 无圆盘展台：SCNFloor 无限反射地面，车身实时倒影，
    /// 远处反射衰减融入背景。换色/旋转倒影自动跟随。
    private func buildGround() {
        let floor = SCNFloor()
        floor.reflectivity = 0.32 // 车子镜像倒影（环境高光带已移除，不再过曝）
        floor.reflectionFalloffStart = 0.8
        floor.reflectionFalloffEnd = 6.5
        floorMaterial.lightingModel = .constant
floorMaterial.diffuse.contents = UIColor.black.withAlphaComponent(0.55)
        floorMaterial.transparencyMode = .dualLayer
        floorMaterial.roughness.contents = 0.5
        floorMaterial.metalness.contents = 0.0
        floor.materials = [floorMaterial]
        let node = SCNNode(geometry: floor)
        node.position.y = 0
        node.name = "ground"
        floorNode = node
        scene.rootNode.addChildNode(node)
        // 假阴影：柔边椭圆贴地（替代实时自阴影，避免整车压黑）
        let shadowMat = SCNMaterial()
        shadowMat.lightingModel = .constant
        shadowMat.diffuse.contents = UIColor.black.withAlphaComponent(0.20)
        shadowMat.isDoubleSided = true
        let disc = SCNCylinder(radius: 1.0, height: 0.005)
        disc.materials = [shadowMat]
        let shadow = SCNNode(geometry: disc)
        shadow.name = "carShadow" // 保存车图时保留柔影，地面/停车线才隐藏
        shadow.position = SCNVector3(0, 0.006, 0)
        shadow.scale = SCNVector3(2.55, 1, 1.12)
        scene.rootNode.addChildNode(shadow)
        // 停车位线（参考车机原厂场景）：两条纵线 + 车尾横线，贴地薄盒
        let lineMat = SCNMaterial()
        lineMat.lightingModel = .constant
        lineMat.diffuse.contents = UIColor.white.withAlphaComponent(0.06)
        lineMat.isDoubleSided = true
        func parkingLine(_ w: CGFloat, _ l: CGFloat, _ pos: SCNVector3) {
            let g = SCNBox(width: w, height: 0.004, length: l,
                           chamferRadius: 0)
            g.materials = [lineMat]
            let n = SCNNode(geometry: g)
            n.name = "ground"
            n.position = pos
            scene.rootNode.addChildNode(n)
        }
        parkingLine(5.9, 0.045, SCNVector3(0, 0.012, 1.35))
        parkingLine(5.9, 0.045, SCNVector3(0, 0.012, -1.35))
        parkingLine(0.045, 2.80, SCNVector3(-2.95, 0.012, 0))
    }

    // MARK: 材质

    private func pbr(_ color: UIColor, roughness: CGFloat = 0.4,
                     metalness: CGFloat = 0.0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = roughness
        m.metalness.contents = metalness
        return m
    }

    private func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat,
                     _ mat: SCNMaterial, name: String,
                     pos: SCNVector3, euler: SCNVector3 = SCNVector3(0, 0, 0),
                     chamfer: CGFloat = 0.01) -> SCNNode {
        let g = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
        g.materials = [mat]
        let node = SCNNode(geometry: g)
        node.name = name
        node.position = pos
        node.eulerAngles = euler
        return node
    }

    /// 曲面放样车身：沿车长一排截面（半宽/底高/腰线高/顶部收窄比），
    /// 每截面是圆润的半剖面镜像成整圈，截面间平滑插值 + 平滑法线。
    /// 旧版侧面轮廓直挤出是方盒子（侧面全平、车顶一块黑板），已弃。
    private struct LoftSection {
        var x: Float; var w: Float; var bottom: Float
        var top: Float; var ratio: Float
    }

    private func catmull(_ p0: Float, _ p1: Float, _ p2: Float,
                         _ p3: Float, _ t: Float) -> Float {
        let t2 = t * t, t3 = t2 * t
        return 0.5 * ((2 * p1) + (-p0 + p2) * t
                      + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                      + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
    }

    private func interpSection(_ table: [LoftSection], x: Float) -> LoftSection {
        let sorted = table.sorted { $0.x < $1.x }
        if x <= sorted.first!.x { return sorted.first! }
        if x >= sorted.last!.x { return sorted.last! }
        var i = 0
        while i < sorted.count - 2 && sorted[i + 1].x < x { i += 1 }
        let a = sorted[max(i - 1, 0)], b = sorted[i]
        let c = sorted[i + 1], d = sorted[min(i + 2, sorted.count - 1)]
        let t = (x - b.x) / (c.x - b.x)
        return LoftSection(
            x: x,
            w: catmull(a.w, b.w, c.w, d.w, t),
            bottom: catmull(a.bottom, b.bottom, c.bottom, d.bottom, t),
            top: catmull(a.top, b.top, c.top, d.top, t),
            ratio: catmull(a.ratio, b.ratio, c.ratio, d.ratio, t))
    }

    /// 半剖面：v=0 车底中心 → v=1 车顶中心，f=半宽占比（圆润侧围+收窄顶部）
    private func profileF(v: Float, ratio: Float) -> Float {
        let pts: [(Float, Float)] = [
            (0, 0), (0.03, 0.58), (0.08, 0.86), (0.20, 0.97),
            (0.42, 1.0), (0.65, 0.985), (0.84, 0.955), (0.95, ratio), (1, 0),
        ]
        if v <= 0 { return 0 }
        if v >= 1 { return 0 }
        var i = 0
        while i < pts.count - 2 && pts[i + 1].0 < v { i += 1 }
        let a = pts[max(i - 1, 0)], b = pts[i]
        let c = pts[i + 1], d = pts[min(i + 2, pts.count - 1)]
        let t = (v - b.0) / (c.0 - b.0)
        return max(catmull(a.1, b.1, c.1, d.1, t), 0)
    }

    private func loftNode(table: [LoftSection], xs: [Float],
                          archCenters: [Float], mat: SCNMaterial,
                          name: String) -> SCNNode {
        let halfCount = 22
        var sections: [LoftSection] = []
        for x in xs {
            var sec = interpSection(table, x: x)
            // 轮拱切口：靠近轮心抬高截面底部，侧面形成拱形开口
            for cx in archCenters {
                let dx = abs(x - cx)
                if dx < 0.47 {
                    let archY = 0.345 + sqrt(0.47 * 0.47 - dx * dx) - 0.02
                    sec.bottom = max(sec.bottom, archY)
                }
            }
            sections.append(sec)
        }
        // 每截面整圈点（右半 bottom→top + 左半 top→bottom）
        var rings: [[SCNVector3]] = []
        for sec in sections {
            var half: [SCNVector3] = []
            for i in 0..<halfCount {
                let v = Float(i) / Float(halfCount - 1)
                let y = sec.bottom + (sec.top - sec.bottom) * v
                    + (v > 0.9 ? 0.02 * (v - 0.9) / 0.1 : 0)
                let z = sec.w * profileF(v: v, ratio: sec.ratio)
                half.append(SCNVector3(sec.x, y, z))
            }
            var ring = half
            for pt in half.dropFirst().dropLast().reversed() {
                ring.append(SCNVector3(pt.x, pt.y, -pt.z))
            }
            rings.append(ring)
        }
        let ringCount = rings[0].count
        var vertices: [SCNVector3] = rings.flatMap { $0 }
        var indices: [Int32] = []
        for sIdx in 0..<(rings.count - 1) {
            for r in 0..<ringCount {
                let r2 = (r + 1) % ringCount
                let a = Int32(sIdx * ringCount + r)
                let b = Int32(sIdx * ringCount + r2)
                let c = Int32((sIdx + 1) * ringCount + r)
                let d = Int32((sIdx + 1) * ringCount + r2)
                indices += [a, c, b, b, c, d]
            }
        }
        // 两端封盖（扇形）
        for (sIdx, flip) in [(0, true), (rings.count - 1, false)] {
            let sec = sections[sIdx]
            let center = Int32(vertices.count)
            vertices.append(SCNVector3(sec.x, (sec.bottom + sec.top) / 2, 0))
            for r in 0..<ringCount {
                let r2 = (r + 1) % ringCount
                let a = Int32(sIdx * ringCount + r)
                let b = Int32(sIdx * ringCount + r2)
                indices += flip ? [center, a, b] : [center, b, a]
            }
        }
        // 平滑法线：面法线累加到顶点
        var normals = [SCNVector3](repeating: SCNVector3(0, 0, 0),
                                   count: vertices.count)
        for t in stride(from: 0, to: indices.count, by: 3) {
            let ia = Int(indices[t]), ib = Int(indices[t + 1]), ic = Int(indices[t + 2])
            let a = vertices[ia], b = vertices[ib], c = vertices[ic]
            let ux = b.x - a.x, uy = b.y - a.y, uz = b.z - a.z
            let vx = c.x - a.x, vy = c.y - a.y, vz = c.z - a.z
            let nx = uy * vz - uz * vy
            let ny = uz * vx - ux * vz
            let nz = ux * vy - uy * vx
            for idx in [ia, ib, ic] {
                normals[idx].x += nx; normals[idx].y += ny; normals[idx].z += nz
            }
        }
        normals = normals.map { n in
            let len = max(sqrt(n.x * n.x + n.y * n.y + n.z * n.z), 0.0001)
            return SCNVector3(n.x / len, n.y / len, n.z / len)
        }
        let geo = SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices),
                      SCNGeometrySource(normals: normals)],
            elements: [SCNGeometryElement(indices: indices,
                                          primitiveType: .triangles)])
        geo.materials = [mat]
        let node = SCNNode(geometry: geo)
        node.name = name
        node.castsShadow = true
        return node
    }

    /// 沿折线放细管（腰线/窗框镀铬条贴合曲面）
    private func tube(points: [SCNVector3], radius: CGFloat,
                      mat: SCNMaterial, name: String) -> SCNNode {
        let parent = SCNNode()
        parent.name = name
        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z
            let len = sqrt(dx * dx + dy * dy + dz * dz)
            let cyl = SCNCylinder(radius: radius, height: CGFloat(len))
            cyl.materials = [mat]
            let node = SCNNode(geometry: cyl)
            node.name = name
            node.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2,
                                       (a.z + b.z) / 2)
            // 圆柱轴向是 Y，把 Y 轴转到折线方向
            node.simdOrientation = simd_quatf(
                from: SIMD3<Float>(0, 1, 0),
                to: SIMD3<Float>(dx / len, dy / len, dz / len))
            parent.addChildNode(node)
        }
        return parent
    }

    private func buildCar() {
        // 智行车衣工坊 S5/T5 真模（离线转换内嵌分片），按车型切换；
        // 旧高模已移除。S5 后视镜独立节点可折叠，T5 无部件节点不折叠。
        let isT5 = Prefs.isT5
        builtIsT5 = isT5
        modelNode.childNodes.forEach { $0.removeFromParentNode() }
        mirrorL = nil; mirrorR = nil; chargeLight = nil; bodyNode = nil
        partNodes = [:]; partOpen = [:]; windowNodes = [:]; windowDrop = 0
        bodyMaterial = CarModelData.bodyMaterial() // PBR清漆展厅漆面
        caliperMaterial = SCNMaterial()
        caliperMaterial.lightingModel = .physicallyBased
        caliperMaterial.diffuse.contents = carCalipers[0].ui
        // 不挂 shaderModifiers：v1.1.33 着色器实机绑定失败整车品红；
        // 皮肤走 CPU 顶点色（applySkinGeometry），原车漆走 diffuse
        appliedPaintKey = nil // 新材质实例，强制 apply 重设车漆
        appliedSkinKey = nil   // 新节点，强制 apply 重算顶点色几何
        if Self.cachedGeometry[isT5] == nil {
            Self.cachedGeometry[isT5] = CarModelData.makeGeometry(isT5: isT5)
        }
        if let geo = Self.cachedGeometry[isT5] {
            geo.materials = CarModelData.materials(
                body: bodyMaterial, caliper: caliperMaterial,
                vertexColored: true)
            let node = SCNNode(geometry: geo)
            node.name = "body"
            node.castsShadow = true
            bodyNode = node
            modelNode.addChildNode(node)
            // 真内饰透玻璃，不叠座舱暗芯（会挡内饰）
        } else {
            // 模型解码失败兜底（界面可见，不空白）
            let fallback = box(isT5 ? 4.70 : 4.82, 1.1, 1.93,
                               pbr(UIColor(white: 0.85, alpha: 1)),
                               name: "body", pos: SCNVector3(0, 0.65, 0),
                               chamfer: 0.18)
            modelNode.addChildNode(fallback)
        }
        if !isT5 {
            // S5 左右后视镜独立分片：枢轴设镜根，锁车折叠绕 Y 轴
            if Self.cachedMirrors == nil {
                let specs = CarModelData.mirrorSpecs()
                if let l = CarModelData.makeGeometry(spec: specs.left),
                   let r = CarModelData.makeGeometry(spec: specs.right) {
                    Self.cachedMirrors = (l, r)
                }
            }
            if let mirrors = Self.cachedMirrors {
                let specs = CarModelData.mirrorSpecs()
                func mirrorNode(_ geo: SCNGeometry, pivot: SCNVector3) -> SCNNode {
                    geo.materials = CarModelData.materials(
                        body: bodyMaterial, caliper: caliperMaterial,
                        vertexColored: true)
                    let node = SCNNode(geometry: geo)
                    node.name = "body"
                    // 几何是整车坐标：position 必须同设到镜根，
                    // 只设 pivot 会把几何整体偏移 -pivot，镜子掉到车肚子下面
                    node.position = pivot
                    node.pivot = SCNMatrix4MakeTranslation(pivot.x, pivot.y, pivot.z)
                    return node
                }
                mirrorL = mirrorNode(mirrors.left, pivot: specs.leftPivot)
                mirrorR = mirrorNode(mirrors.right, pivot: specs.rightPivot)
                modelNode.addChildNode(mirrorL!)
                modelNode.addChildNode(mirrorR!)
            }
        }

        if !isT5 {
            // S5 可动部件：四门/充电盖/后备箱/尾翼独立节点，
            // pivot 设铰链、position 同设铰链（同后视镜口径防偏移）。
            // 尾翼挂在后备箱组下：后备箱掀开时尾翼跟随，自身还能升起。
            for part in CarModelData.s5PartSpecs() {
                if Self.cachedPartGeometry[part.id] == nil {
                    Self.cachedPartGeometry[part.id] =
                        CarModelData.makeGeometry(spec: part.spec)
                }
                guard let geo = Self.cachedPartGeometry[part.id],
                      let hinge = Self.partHinges[part.id] else { continue }
                geo.materials = CarModelData.materials(
                    body: bodyMaterial, caliper: caliperMaterial,
                    vertexColored: true)
                let node = SCNNode(geometry: geo)
                node.name = "body"
                node.castsShadow = true
                node.position = hinge
                node.pivot = SCNMatrix4MakeTranslation(
                    hinge.x, hinge.y, hinge.z)
                partNodes[part.id] = node
                partOpen[part.id] = false
                if part.id == "spoiler", let trunk = partNodes["trunk"] {
                    trunk.addChildNode(node)
                } else {
                    modelNode.addChildNode(node)
                }
            }
        }

        if !isT5 {
            // S5 四门玻璃：挂对应门节点下（开门跟随），pivot/position
            // 同设门铰链，升降只改 position.y 下滑入门内隐藏。
            for win in CarModelData.s5WindowSpecs() {
                if Self.cachedPartGeometry[win.id] == nil {
                    Self.cachedPartGeometry[win.id] =
                        CarModelData.makeGeometry(spec: win.spec)
                }
                guard let geo = Self.cachedPartGeometry[win.id],
                      let hinge = Self.partHinges[win.parent],
                      let door = partNodes[win.parent] else { continue }
                geo.materials = CarModelData.materials(
                    body: bodyMaterial, caliper: caliperMaterial,
                    vertexColored: true)
                let node = SCNNode(geometry: geo)
                node.name = "body"
                node.position = hinge
                node.pivot = SCNMatrix4MakeTranslation(
                    hinge.x, hinge.y, hinge.z)
                door.addChildNode(node)
                windowNodes[win.id] = node
            }
        }

        // 交互热区（透明盒略外于车身表面，点选优先于车身命中），按车型尺寸
        let blackMat = pbr(UIColor.black)
        func hotZone(_ name: String, _ w: CGFloat, _ h: CGFloat, _ l: CGFloat,
                     _ pos: SCNVector3) {
            let zone = box(w, h, l, blackMat, name: name, pos: pos)
            zone.geometry?.materials = [transparentMat()]
            modelNode.addChildNode(zone)
        }
        // S5 长4.82/高1.50，T5 长4.70/高1.67；车身半宽均约0.97
        let noseX: Float = isT5 ? 2.34 : 2.40
        let windowY: Float = isT5 ? 1.26 : 1.14
        for side: Float in [1, -1] {
            // 车门：点锁/解锁
            hotZone("door", 1.95, 0.66, 0.10, SCNVector3(-0.05, 0.58, side * 0.97))
            // 玻璃：点/滑升降车窗
            hotZone("window", 2.0, 0.48, 0.10, SCNVector3(-0.15, windowY, side * 0.84))
            // 车灯：点提示无远程接口
            hotZone("headlight", 0.16, 0.30, 0.62, SCNVector3(noseX, 0.70, side * 0.56))
        }
        // 车尾：点开后备箱
        hotZone("trunk", 0.18, 0.80, 1.50, SCNVector3(-noseX, 0.70, 0))

        // 充电口呼吸灯（左后翼子板）
        let clMat = SCNMaterial()
        clMat.lightingModel = .constant
        clMat.diffuse.contents = UIColor(red: 0.12, green: 0.85, blue: 0.55, alpha: 1)
        let cl = SCNSphere(radius: 0.035)
        cl.materials = [clMat]
        let clNode = SCNNode(geometry: cl)
        clNode.position = SCNVector3(isT5 ? -1.50 : -1.56, isT5 ? 1.05 : 1.00, -0.93)
        clNode.isHidden = true
        modelNode.addChildNode(clNode)
        chargeLight = clNode
    }

    /// 内饰（玻璃透明后透见）：浅色座椅/头枕、仪表台+中控屏、方向盘、
    /// 中央扶手、门内板、A/B/C 柱。尺寸按座舱实测轮廓内收，不穿玻璃/车顶。
    /// 节点名 interior：点选/涂鸦命中检测跳过它，仍落到玻璃/车身。
    private func buildInterior() {
        let seatMat = pbr(UIColor(red: 0.90, green: 0.89, blue: 0.86, alpha: 1),
                          roughness: 0.85)
        let seat2Mat = pbr(UIColor(red: 0.80, green: 0.78, blue: 0.74, alpha: 1),
                           roughness: 0.85)
        let darkMat = pbr(UIColor(red: 0.15, green: 0.16, blue: 0.18, alpha: 1),
                          roughness: 0.8)
        let dashMat = pbr(UIColor(red: 0.20, green: 0.22, blue: 0.24, alpha: 1),
                          roughness: 0.7)
        let pillarMat = pbr(UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1),
                            roughness: 0.5)
        let screenMat = SCNMaterial()
        screenMat.lightingModel = .constant
        screenMat.diffuse.contents = UIColor(red: 0.12, green: 0.24, blue: 0.32, alpha: 1)
        let root = SCNNode()
        root.name = "interior"
        func add(_ node: SCNNode) { root.addChildNode(node) }
        func ibox(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ mat: SCNMaterial,
                  _ pos: SCNVector3, tiltZ: Float = 0, chamfer: CGFloat = 0.03) {
            add(box(w, h, l, mat, name: "interior", pos: pos,
                    euler: SCNVector3(0, 0, tiltZ), chamfer: chamfer))
        }
        let tilt: Float = 0.21   // 靠背后倾约12°
        // 地板座舱盆 + 后窗台
        ibox(2.30, 0.22, 1.46, darkMat, SCNVector3(-0.35, 0.62, 0), chamfer: 0.05)
        ibox(0.48, 0.06, 1.20, darkMat, SCNVector3(-1.48, 1.00, 0), chamfer: 0.02)
        for side: Float in [1, -1] {
            let z = 0.38 * side
            // 前排座椅：坐垫+靠背+头枕+侧翼
            ibox(0.56, 0.17, 0.54, seatMat, SCNVector3(-0.02, 0.74, z), chamfer: 0.06)
            ibox(0.17, 0.68, 0.54, seatMat, SCNVector3(-0.34, 1.03, z),
                 tiltZ: tilt, chamfer: 0.06)
            ibox(0.14, 0.16, 0.28, seat2Mat, SCNVector3(-0.45, 1.27, z),
                 tiltZ: tilt, chamfer: 0.05)
            for bz: Float in [0.24, -0.24] {
                ibox(0.15, 0.56, 0.10, seat2Mat, SCNVector3(-0.31, 1.00, z + bz),
                     tiltZ: tilt, chamfer: 0.04)
            }
            // 门内板（玻璃下沿内侧，不露空腔）
            ibox(1.85, 0.36, 0.07, dashMat, SCNVector3(-0.18, 0.86, 0.70 * side),
                 chamfer: 0.03)
            // A/B/C 柱（玻璃内侧框边，融合感）
            add(tube(points: [SCNVector3(0.90, 1.03, 0.70 * side),
                              SCNVector3(0.30, 1.35, 0.57 * side)],
                     radius: 0.032, mat: pillarMat, name: "interior"))
            ibox(0.08, 0.40, 0.06, pillarMat, SCNVector3(-0.35, 1.17, 0.73 * side),
                 tiltZ: 0.07, chamfer: 0.02)
            add(tube(points: [SCNVector3(-1.24, 1.29, 0.60 * side),
                              SCNVector3(-1.60, 1.06, 0.72 * side)],
                     radius: 0.045, mat: pillarMat, name: "interior"))
        }
        // 后排长椅
        ibox(0.50, 0.17, 1.16, seatMat, SCNVector3(-0.98, 0.73, 0), chamfer: 0.06)
        ibox(0.16, 0.58, 1.16, seatMat, SCNVector3(-1.22, 0.98, 0),
             tiltZ: 0.24, chamfer: 0.06)
        for side: Float in [1, -1] {
            ibox(0.13, 0.15, 0.27, seat2Mat, SCNVector3(-1.33, 1.20, 0.36 * side),
                 tiltZ: 0.24, chamfer: 0.05)
        }
        // 仪表台 + 中控屏 + 中央扶手箱
        ibox(0.52, 0.26, 1.42, dashMat, SCNVector3(0.70, 0.90, 0), chamfer: 0.06)
        ibox(0.05, 0.28, 0.44, screenMat, SCNVector3(0.50, 1.04, 0),
             tiltZ: -0.21, chamfer: 0.015)
        ibox(0.90, 0.24, 0.30, darkMat, SCNVector3(0.16, 0.74, 0), chamfer: 0.05)
        ibox(0.05, 0.10, 0.30, darkMat, SCNVector3(0.36, 1.29, 0), chamfer: 0.02)
        // 方向盘（主驾左侧 z=-0.38）：圈+轮毂+辐条，轴向朝驾驶员
        let wheelCenter = SCNVector3(0.40, 0.99, -0.38)
        let axis = SIMD3<Float>(-0.877, 0.481, 0)   // 已归一化
        let rim = SCNTorus(ringRadius: 0.185, pipeRadius: 0.024)
        rim.materials = [darkMat]
        let rimNode = SCNNode(geometry: rim)
        rimNode.name = "interior"
        rimNode.position = wheelCenter
        rimNode.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: axis)
        add(rimNode)
        ibox(0.07, 0.11, 0.16, dashMat, wheelCenter, chamfer: 0.03)
        ibox(0.05, 0.20, 0.05, darkMat, SCNVector3(0.42, 0.90, -0.38), chamfer: 0.015)
        carNode.addChildNode(root)
    }

    private func transparentMat() -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = UIColor.clear
        m.transparency = 0.0
        m.writesToDepthBuffer = false
        m.colorBufferWriteMask = []
        return m
    }

    private func makeWheel(x: Float, side: Float) -> SCNNode {
        let wheel = SCNNode()
        wheel.position = SCNVector3(x, 0.345, side * 0.82)
        wheel.name = "body"
        // 轮胎（圆柱胎体，外侧面与车身侧面齐平，不内缩不外飘）
        let tire = SCNCylinder(radius: 0.345, height: 0.24)
        tire.materials = [pbr(UIColor(red: 0.03, green: 0.03, blue: 0.035, alpha: 1),
                              roughness: 0.92)]
        let tireNode = SCNNode(geometry: tire)
        tireNode.eulerAngles.x = .pi / 2
        tireNode.castsShadow = true
        wheel.addChildNode(tireNode)
        // 胎侧环（圆角胎肩）
        let shoulder = SCNTorus(ringRadius: 0.285, pipeRadius: 0.062)
        shoulder.materials = [pbr(UIColor(red: 0.04, green: 0.04, blue: 0.045, alpha: 1),
                                  roughness: 0.9)]
        let shNode = SCNNode(geometry: shoulder)
        shNode.eulerAngles.x = .pi / 2
        shNode.position.z = side * 0.07
        wheel.addChildNode(shNode)
        // 刹车盘 + 绿色卡钳
        let disc = SCNCylinder(radius: 0.17, height: 0.03)
        disc.materials = [pbr(UIColor(red: 0.55, green: 0.57, blue: 0.60, alpha: 1),
                              roughness: 0.35, metalness: 0.85)]
        let discNode = SCNNode(geometry: disc)
        discNode.eulerAngles.x = .pi / 2
        discNode.position.z = side * 0.10
        wheel.addChildNode(discNode)
        let caliper = box(0.09, 0.16, 0.05,
                          pbr(UIColor(red: 0.45, green: 0.85, blue: 0.15, alpha: 1),
                              roughness: 0.4),
                          name: "body",
                          pos: SCNVector3(-0.13, 0.02, side * 0.115), chamfer: 0.015)
        wheel.addChildNode(caliper)
        // 双五辐轮毂（外侧面）
        let rimMat = pbr(UIColor(red: 0.16, green: 0.17, blue: 0.19, alpha: 1),
                         roughness: 0.28, metalness: 0.85)
        let rimRing = SCNTorus(ringRadius: 0.21, pipeRadius: 0.024)
        rimRing.materials = [rimMat]
        let rimNode = SCNNode(geometry: rimRing)
        rimNode.eulerAngles.x = .pi / 2
        rimNode.position.z = side * 0.12
        wheel.addChildNode(rimNode)
        for i in 0..<5 {
            let a = Float(i) * 2 * Float.pi / 5
            for off: Float in [-0.16, 0.16] {
                let spoke = box(0.035, 0.20, 0.035, rimMat, name: "body",
                                pos: SCNVector3(cos(a + off) * 0.10,
                                                sin(a + off) * 0.10,
                                                side * 0.12),
                                euler: SCNVector3(0, 0, a + off - .pi / 2),
                                chamfer: 0.008)
                wheel.addChildNode(spoke)
            }
        }
        let hub = SCNCylinder(radius: 0.045, height: 0.05)
        hub.materials = [rimMat]
        let hubNode = SCNNode(geometry: hub)
        hubNode.eulerAngles.x = .pi / 2
        hubNode.position.z = side * 0.12
        wheel.addChildNode(hubNode)
        return wheel
    }

    // MARK: 相机轨道（上下左右跟随 + 惯性）

    private func updateCamera() {
        let target = camTarget
        let cx = target.x + distance * cos(pitch) * sin(yaw)
        let cy = target.y + distance * sin(pitch)
        let cz = target.z + distance * cos(pitch) * cos(yaw)
        cameraNode.position = SCNVector3(cx, cy, cz)
        cameraNode.look(at: target, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        publishHotspots()
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        guard let v = view, let p = props else { return }
        let loc = g.location(in: v)
        switch g.state {
        case .began:
            camAnim = nil
            stopInertia()
            lastPanPoint = loc
            panStartPoint = loc
            panStartPart = partAt(loc)
            drawing = false
            lastDrawPoint = nil
            if p.mode == .draw, let hit = bodyHit(loc) {
                drawing = true
                addGraffiti(hit: hit, props: p)
            }
        case .changed:
            let dx = Float(loc.x - lastPanPoint.x)
            let dy = Float(loc.y - lastPanPoint.y)
            lastPanPoint = loc
            if drawing {
                if let hit = bodyHit(loc) { addGraffiti(hit: hit, props: p) }
            } else if p.mode != .draw && panStartPart == "window"
                        && abs(loc.y - panStartPoint.y) > 46
                        && abs(loc.y - panStartPoint.y) > abs(loc.x - panStartPoint.x) {
                // 玻璃上下滑：下滑开窗 / 上滑关窗（只触发一次）
                panStartPart = nil
                p.onWindowSwipe(loc.y > panStartPoint.y, panStartPoint)
            } else {
                yaw -= dx * 0.009
                pitch -= dy * 0.007
                pitch = min(max(pitch, 0.06), 0.95)
                velYaw = -dx * 0.009
                velPitch = -dy * 0.007
                updateCamera()
            }
        case .ended, .cancelled:
            if drawing {
                drawing = false
                saveGraffiti()
                p.onGraffitiSaved()
            } else {
                startInertia()
            }
        default: break
        }
    }

    @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
        if g.state == .changed {
            distance = min(max(distance / Float(g.scale), 6.0), 15)
            g.scale = 1
            updateCamera()
        }
    }

    @objc private func handleDoubleTap() {
        stopInertia()
        camAnim = nil
        yaw = Self.homeYaw
        pitch = Self.homePitch
        distance = Self.homeDistance
        camTarget = SCNVector3(0, 0.48, 0)
        closeAllParts(animated: true)
        updateCamera()
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        guard let v = view, let p = props else { return }
        let loc = g.location(in: v)
        if p.mode == .draw {
            if let hit = bodyHit(loc) {
                addGraffiti(hit: hit, props: p, force: true)
                saveGraffiti()
                p.onGraffitiSaved()
            }
            return
        }
        if let part = partAt(loc) {
            p.onPartTap(part, loc)
        }
    }

    private func startInertia() {
        stopInertia()
        let link = CADisplayLink(target: self, selector: #selector(inertiaStep))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }
    private func stopInertia() {
        displayLink?.invalidate()
        displayLink = nil
    }
    @objc private func inertiaStep() {
        if let anim = camAnim {
            let t = min(1, (CACurrentMediaTime() - anim.start) / 0.9)
            let e = Float(t * t * (3 - 2 * t)) // smoothstep 缓入缓出
            yaw = anim.from.0 + (anim.to.0 - anim.from.0) * e
            pitch = anim.from.1 + (anim.to.1 - anim.from.1) * e
            distance = anim.from.2 + (anim.to.2 - anim.from.2) * e
            camTarget = SCNVector3(
                anim.from.3.x + (anim.to.3.x - anim.from.3.x) * e,
                anim.from.3.y + (anim.to.3.y - anim.from.3.y) * e,
                anim.from.3.z + (anim.to.3.z - anim.from.3.z) * e)
            updateCamera()
            if t >= 1 { camAnim = nil; stopInertia() }
            return
        }
        velYaw *= 0.94
        velPitch *= 0.94
        if abs(velYaw) < 0.0004 && abs(velPitch) < 0.0004 {
            stopInertia()
            publishHotspots(force: true)
            return
        }
        yaw += velYaw
        pitch = min(max(pitch + velPitch, 0.06), 0.95)
        updateCamera()
    }

    // MARK: 命中检测

    private func hitResults(_ loc: CGPoint) -> [SCNHitTestResult] {
        guard let v = view else { return [] }
        return v.hitTest(loc, options: [
            SCNHitTestOption.searchMode: SCNHitTestSearchMode.closest.rawValue,
            SCNHitTestOption.ignoreHiddenNodes: true,
        ])
    }

    private func partAt(_ loc: CGPoint) -> String? {
        for hit in hitResults(loc) {
            var node: SCNNode? = hit.node
            while let n = node {
                if let name = n.name,
                   ["door", "window", "trunk", "headlight"].contains(name) {
                    return name
                }
                if n.name == "body" || n.name == "ground" { return nil }
                node = n.parent
            }
        }
        return nil
    }

    private func bodyHit(_ loc: CGPoint) -> SCNHitTestResult? {
        for hit in hitResults(loc) {
            var node: SCNNode? = hit.node
            while let n = node {
                if n.name == "body" || n.name == "door" || n.name == "trunk"
                    || n.name == "window" {
                    return hit
                }
                if n.name == "ground" { return nil }
                node = n.parent
            }
        }
        return nil
    }

    // MARK: 涂鸦（3D 笔触贴车身）

    private func addGraffiti(hit: SCNHitTestResult, props p: CarSceneView,
                             force: Bool = false) {
        let wp = hit.worldCoordinates
        let n = hit.worldNormal
        if !force, let last = lastDrawPoint {
            let d = sqrt(pow(wp.x - last.x, 2) + pow(wp.y - last.y, 2)
                         + pow(wp.z - last.z, 2))
            if d < 0.045 { return }
        }
        lastDrawPoint = wp
        let radius = 0.012 + p.brushSize * 0.004
        let point = GraffitiPoint3D(
            x: Double(wp.x), y: Double(wp.y), z: Double(wp.z),
            nx: Double(n.x), ny: Double(n.y), nz: Double(n.z),
            colorIndex: p.brushIndex, radius: radius, sticker: p.sticker)
        graffiti.append(point)
        if graffiti.count > 4000 { graffiti.removeFirst(graffiti.count - 4000) }
        graffitiNode.addChildNode(makeGraffitiNode(point))
    }

    private func makeGraffitiNode(_ pt: GraffitiPoint3D) -> SCNNode {
        let color = brushColors[min(max(pt.colorIndex, 0),
                                     brushColors.count - 1)].ui
        let pos = SCNVector3(Float(pt.x + pt.nx * 0.012),
                             Float(pt.y + pt.ny * 0.012),
                             Float(pt.z + pt.nz * 0.012))
        if let sticker = pt.sticker {
            let plane = SCNPlane(width: 0.30, height: 0.30)
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = stickerImage(sticker, color: color)
            m.isDoubleSided = true
            plane.materials = [m]
            let node = SCNNode(geometry: plane)
            node.position = pos
            node.look(at: SCNVector3(Float(pt.x + pt.nx),
                                     Float(pt.y + pt.ny),
                                     Float(pt.z + pt.nz)))
            return node
        }
        let sphere = SCNSphere(radius: CGFloat(pt.radius))
        sphere.segmentCount = 10
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        sphere.materials = [m]
        let node = SCNNode(geometry: sphere)
        node.position = pos
        node.scale = SCNVector3(1, 1, 0.45)
        return node
    }

    private func stickerImage(_ text: String, color: UIColor) -> UIImage {
        let size = CGSize(width: 128, height: 128)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 92, weight: .bold),
                .foregroundColor: color,
            ]
            let s = text as NSString
            let ts = s.size(withAttributes: attrs)
            s.draw(at: CGPoint(x: (size.width - ts.width) / 2,
                               y: (size.height - ts.height) / 2),
                   withAttributes: attrs)
        }
    }

    private var graffitiURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("car-graffiti3d.json")
    }
    private func loadGraffiti() {
        if let data = try? Data(contentsOf: graffitiURL),
           let decoded = try? JSONDecoder().decode([GraffitiPoint3D].self, from: data) {
            graffiti = decoded
            for pt in graffiti { graffitiNode.addChildNode(makeGraffitiNode(pt)) }
        }
    }
    private func saveGraffiti() {
        if let data = try? JSONEncoder().encode(graffiti) {
            try? data.write(to: graffitiURL, options: .atomic)
        }
    }
}
