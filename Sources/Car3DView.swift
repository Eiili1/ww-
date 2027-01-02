import SwiftUI
import SceneKit
import PhotosUI
import WidgetKit

// 3D 看车页（2026-12-20 按智行车衣工坊全拆解重做，见
// wrapstudio-full-extract.md）：旧背景/倒影/顶点色皮肤全删。
// 搬入：9 色车漆+联动卡钳轮毂、6 档膜面质感、3 档光影环境（灯箱
// 环境图+主辅光）、卡钳 6 色、轮毂 4 档、车灯开关（材质发光+地面
// 光池）、CSS 渐变时段背景、接触阴影无倒影。彩绘走模型真 UV：
// 自有图案+相册选图（原卡通彩绘为第三方 IP，不内置）。
// 竖屏适配：fov 50°，默认距离按车长占屏宽反算（原横屏 fov35）。
// SceneKit 无虹彩参数：幽灵幻紫/彩虹变色为高金属低粗糙近似。

struct StudioPaint: Identifiable {
    let id: Int
    let name: String
    let hex: UInt32
    let metal: CGFloat
    let rough: CGFloat
    let clearCoat: CGFloat
    let clearCoatRough: CGFloat
    let caliper: Int // 联动卡钳下标
    let wheel: Int   // 联动轮毂下标
}

let studioPaints: [StudioPaint] = [
    StudioPaint(id: 0, name: "液态液银", hex: 0xD0D8E4, metal: 0.94, rough: 0.11, clearCoat: 1, clearCoatRough: 0.04, caliper: 1, wheel: 1),
    StudioPaint(id: 1, name: "幽灵幻紫", hex: 0x3B1F6E, metal: 0.85, rough: 0.10, clearCoat: 1, clearCoatRough: 0.04, caliper: 3, wheel: 0),
    StudioPaint(id: 2, name: "冰川极光绿", hex: 0x2FA890, metal: 0.72, rough: 0.14, clearCoat: 1, clearCoatRough: 0.05, caliper: 0, wheel: 2),
    StudioPaint(id: 3, name: "曜石黑", hex: 0x121418, metal: 0.88, rough: 0.12, clearCoat: 1, clearCoatRough: 0.04, caliper: 1, wheel: 1),
    StudioPaint(id: 4, name: "陶瓷珍珠白", hex: 0xECEEF2, metal: 0.20, rough: 0.28, clearCoat: 1, clearCoatRough: 0.06, caliper: 0, wheel: 2),
    StudioPaint(id: 5, name: "钛空灰", hex: 0x6E7480, metal: 0.88, rough: 0.22, clearCoat: 0.8, clearCoatRough: 0.08, caliper: 2, wheel: 2),
    StudioPaint(id: 6, name: "赛道烈焰红", hex: 0xB3151C, metal: 0.86, rough: 0.11, clearCoat: 1, clearCoatRough: 0.04, caliper: 2, wheel: 2),
    StudioPaint(id: 7, name: "深海电光蓝", hex: 0x1B3A6B, metal: 0.86, rough: 0.10, clearCoat: 1, clearCoatRough: 0.04, caliper: 3, wheel: 1),
    StudioPaint(id: 8, name: "香槟玫瑰金", hex: 0xC9A08A, metal: 0.92, rough: 0.14, clearCoat: 1, clearCoatRough: 0.05, caliper: 1, wheel: 3),
]

struct StudioFinish: Identifiable {
    let id: Int
    let name: String
}

let studioFinishes: [StudioFinish] = [
    StudioFinish(id: 0, name: "标准清漆"),
    StudioFinish(id: 1, name: "超亮镜面"),
    StudioFinish(id: 2, name: "原厂质感"),
    StudioFinish(id: 3, name: "液态电镀"),
    StudioFinish(id: 4, name: "彩虹变色"),
    StudioFinish(id: 5, name: "磨砂质感"),
]

struct StudioSwatch: Identifiable {
    let id: Int
    let name: String
    let hex: UInt32
    let metal: CGFloat
    let rough: CGFloat
}

let studioCalipers: [StudioSwatch] = [
    StudioSwatch(id: 0, name: "原厂绿", hex: 0x2FBF5F, metal: 0.65, rough: 0.24),
    StudioSwatch(id: 1, name: "熔岩红", hex: 0xE52521, metal: 0.65, rough: 0.24),
    StudioSwatch(id: 2, name: "竞速黄", hex: 0xFFD000, metal: 0.65, rough: 0.24),
    StudioSwatch(id: 3, name: "极光青", hex: 0x00E5FF, metal: 0.65, rough: 0.24),
    StudioSwatch(id: 4, name: "香槟金", hex: 0xD9A441, metal: 0.65, rough: 0.24),
    StudioSwatch(id: 5, name: "霓虹粉", hex: 0xFF2E97, metal: 0.65, rough: 0.24),
]

let studioWheels: [StudioSwatch] = [
    StudioSwatch(id: 0, name: "精工亮银", hex: 0xCFD6E2, metal: 0.94, rough: 0.16),
    StudioSwatch(id: 1, name: "枪灰锻造", hex: 0x454C59, metal: 0.90, rough: 0.22),
    StudioSwatch(id: 2, name: "黑武士", hex: 0x17191E, metal: 0.82, rough: 0.28),
    StudioSwatch(id: 3, name: "香槟古铜", hex: 0xC9A054, metal: 0.92, rough: 0.20),
]

enum StudioLightEnv: Int, CaseIterable, Identifiable {
    case studio = 0, sunset = 1, cyber = 2
    var id: Int { rawValue }
    var name: String {
        switch self {
        case .studio: return "极简摄影棚"
        case .sunset: return "日落海岸"
        case .cyber: return "赛博霓虹夜"
        }
    }
}

enum Car3DMode: String {
    case viewControl, draw
}

struct BrushColor {
    let name: String
    let hex: UInt32
}

let brushColors: [BrushColor] = [
    BrushColor(name: "薄荷绿", hex: 0x2FBF8F),
    BrushColor(name: "熔岩红", hex: 0xE52521),
    BrushColor(name: "竞速黄", hex: 0xFFD000),
    BrushColor(name: "极光青", hex: 0x00C8E5),
    BrushColor(name: "霓虹粉", hex: 0xFF2E97),
    BrushColor(name: "纯白", hex: 0xFFFFFF),
    BrushColor(name: "曜石黑", hex: 0x14161A),
]

let stickerOptions: [String] = ["★", "♥", "⚡", "✿", "☀", "☾"]

func uiColor(_ hex: UInt32, alpha: CGFloat = 1) -> UIColor {
    UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func swiftColor(_ hex: UInt32) -> Color {
    Color(uiColor: uiColor(hex))
}

// MARK: - 时段背景（原软件 CSS 渐变参数 §3.1，自写复刻）

struct BgKeyframe {
    let hour: Double
    let sunX: Double, sunY: Double
    let sun: (Double, Double, Double, Double) // r g b 强度
    let haze: (Double, Double, Double, Double)
    let stops: [(Double, Double, Double)]
}

let bgKeyframes: [BgKeyframe] = [
    BgKeyframe(hour: 5, sunX: 50, sunY: 22, sun: (138, 182, 255, 0.18),
               haze: (64, 104, 176, 0.34),
               stops: [(7, 11, 20), (10, 16, 32), (16, 28, 51), (12, 20, 36), (7, 11, 20)]),
    BgKeyframe(hour: 7.5, sunX: 26, sunY: 12, sun: (255, 232, 200, 0.50),
               haze: (246, 240, 232, 0.36),
               stops: [(251, 247, 241), (244, 237, 228), (230, 223, 214), (213, 207, 200), (201, 196, 190)]),
    BgKeyframe(hour: 12, sunX: 52, sunY: 9, sun: (255, 206, 150, 0.95),
               haze: (250, 222, 192, 0.55),
               stops: [(249, 236, 219), (240, 220, 198), (220, 207, 190), (201, 189, 173), (189, 177, 162)]),
    BgKeyframe(hour: 15.5, sunX: 76, sunY: 14, sun: (255, 194, 130, 0.85),
               haze: (248, 214, 178, 0.50),
               stops: [(245, 224, 200), (236, 210, 180), (216, 194, 169), (197, 176, 156), (184, 168, 150)]),
    BgKeyframe(hour: 18, sunX: 84, sunY: 26, sun: (255, 150, 96, 0.55),
               haze: (214, 148, 120, 0.35),
               stops: [(196, 168, 152), (168, 142, 132), (110, 92, 96), (58, 52, 66), (26, 24, 34)]),
    BgKeyframe(hour: 20.5, sunX: 50, sunY: 22, sun: (138, 182, 255, 0.20),
               haze: (64, 104, 176, 0.34),
               stops: [(7, 11, 20), (10, 16, 32), (16, 28, 51), (12, 20, 36), (7, 11, 20)]),
]

/// 背景模式：0=按时间自动，1...6=固定时段（夜里/上午/中午/下午/黄昏/夜晚）
let bgModeNames = ["自动", "夜里", "上午", "中午", "下午", "黄昏", "夜晚"]

func bgHour(mode: Int) -> Double {
    if mode >= 1 && mode <= 6 { return bgKeyframes[mode - 1].hour }
    let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
    return Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60
}

func bgFrame(hour: Double) -> BgKeyframe {
    let frames = bgKeyframes
    var h = hour
    if h < frames[0].hour { h += 24 }
    for i in 0..<frames.count {
        let a = frames[i]
        let b = frames[(i + 1) % frames.count]
        var bh = b.hour
        if bh <= a.hour { bh += 24 }
        if h >= a.hour && h <= bh {
            let t = bh > a.hour ? (h - a.hour) / (bh - a.hour) : 0
            func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
            func mix4(_ x: (Double, Double, Double, Double),
                      _ y: (Double, Double, Double, Double))
                -> (Double, Double, Double, Double) {
                (mix(x.0, y.0), mix(x.1, y.1), mix(x.2, y.2), mix(x.3, y.3))
            }
            return BgKeyframe(
                hour: h, sunX: mix(a.sunX, b.sunX), sunY: mix(a.sunY, b.sunY),
                sun: mix4(a.sun, b.sun), haze: mix4(a.haze, b.haze),
                stops: zip(a.stops, b.stops).map {
                    (mix($0.0, $1.0), mix($0.1, $1.1), mix($0.2, $1.2))
                })
        }
    }
    return frames[0]
}

/// 车灯光池时段系数（§10）：night1 evening.85 dusk.7 afternoon.22 morning.34 noon.14
func poolFactor(hour: Double) -> Double {
    // 原软件 slot: 5-11 morning .34 / 11-14 noon .14 /
    // 14-18 afternoon .22 / 其余 evening .85（night 1 仅外部 setSlot）
    switch hour {
    case 5..<11: return 0.34
    case 11..<14: return 0.14
    case 14..<18: return 0.22
    default: return 0.85
    }
}

struct StudioBackgroundView: View {
    var mode: Int
    var body: some View {
        let f = bgFrame(hour: bgHour(mode: mode))
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: rgb(f.stops[0]), location: 0),
                        .init(color: rgb(f.stops[1]), location: 0.28),
                        .init(color: rgb(f.stops[2]), location: 0.54),
                        .init(color: rgb(f.stops[3]), location: 0.80),
                        .init(color: rgb(f.stops[4]), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom)
                RadialGradient(
                    colors: [rgba(f.haze, scale: 1), rgba(f.haze, scale: 0.35),
                             .clear],
                    center: UnitPoint(x: 0.5, y: 0.32),
                    startRadius: 0,
                    endRadius: max(geo.size.width * 1.2, geo.size.height * 0.72))
                RadialGradient(
                    colors: [sunColor(f, scale: 1), sunColor(f, scale: 0.42),
                             .clear],
                    center: UnitPoint(x: f.sunX / 100, y: f.sunY / 100),
                    startRadius: 0,
                    endRadius: max(geo.size.width * 0.46, geo.size.height * 0.36))
            }
        }
        .ignoresSafeArea()
    }

    private func rgb(_ c: (Double, Double, Double)) -> Color {
        Color(red: c.0 / 255, green: c.1 / 255, blue: c.2 / 255)
    }
    private func rgba(_ c: (Double, Double, Double, Double),
                      scale: Double) -> Color {
        Color(red: c.0 / 255, green: c.1 / 255, blue: c.2 / 255,
              opacity: c.3 * scale)
    }
    private func sunColor(_ f: BgKeyframe, scale: Double) -> Color {
        Color(red: f.sun.0 / 255, green: f.sun.1 / 255, blue: f.sun.2 / 255,
              opacity: f.sun.3 * scale)
    }
}

/// 背景是否深色（悬浮控件前景色）：中段渐变亮度低即深色
func bgIsDark(mode: Int) -> Bool {
    let f = bgFrame(hour: bgHour(mode: mode))
    let mid = f.stops[2]
    return (mid.0 + mid.1 + mid.2) / 3 < 110
}

// MARK: - 彩绘（自有图案程序化生成，走模型 UV；相册图同通道）

enum WrapPattern {
    static let names = ["原车漆", "幻彩渐变", "赛道条纹", "丛林迷彩",
                        "星空", "火焰", "极光波纹", "相册图片", "圣诞限定"]
    static let photoId = 7
    static let christmasId = 8

    /// 圣诞限定彩绘（v1.4.3 Yard 定）：2026-12-31 当天仍可用，
    /// 2027-01-01 起列表里自动消失；已选中的到期恢复原车漆
    /// （页面 onAppear 与场景 applyPaint 双重兜底）。
    static var christmasAvailable: Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let expiry = cal.date(from: DateComponents(
            year: 2027, month: 1, day: 1)) ?? .distantPast
        return Date() < expiry
    }

    /// 彩绘列表实际展示的 id（过期后圣诞限定不出现）
    static var visibleIds: [Int] {
        (0..<names.count).filter { $0 != christmasId || christmasAvailable }
    }

    /// 过期后把圣诞限定当原车漆（0），其余原样
    static func effectiveId(_ id: Int) -> Int {
        id == christmasId && !christmasAvailable ? 0 : id
    }

    static func image(id: Int) -> UIImage? {
        guard id >= 1 && id <= 6 || id == christmasId else { return nil }
        if let cached = cache[id] { return cached }
        if id == christmasId {
            let img = ChristmasWrapImage.image()
            if let img { cache[id] = img }
            return img
        }
        let size = CGSize(width: 1024, height: 1024)
        let img = UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            switch id {
            case 1: // 幻彩渐变
                let colors = [uiColor(0x7B2FF7), uiColor(0xF107A3),
                              uiColor(0xFF8A00), uiColor(0x00C8E5)]
                drawGradient(c, size: size, colors: colors, diagonal: true)
            case 2: // 赛道条纹
                uiColor(0xF2F3F5).setFill()
                c.fill(CGRect(origin: .zero, size: size))
                uiColor(0x14161A).setFill()
                c.fill(CGRect(x: 0, y: 380, width: 1024, height: 90))
                uiColor(0xE52521).setFill()
                c.fill(CGRect(x: 0, y: 470, width: 1024, height: 46))
                c.fill(CGRect(x: 0, y: 334, width: 1024, height: 46))
            case 3: // 丛林迷彩
                uiColor(0x4A5D3A).setFill()
                c.fill(CGRect(origin: .zero, size: size))
                var seed: UInt64 = 12345
                func rnd() -> Double {
                    seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                    return Double(seed % 10000) / 10000
                }
                let cols = [uiColor(0x2E3B26), uiColor(0x6B7F4E),
                            uiColor(0x8A7A52), uiColor(0x1E2A1A)]
                for i in 0..<260 {
                    cols[i % cols.count].setFill()
                    let r = 40 + rnd() * 130
                    c.fillEllipse(in: CGRect(x: rnd() * 1024 - r / 2,
                                             y: rnd() * 1024 - r / 2,
                                             width: r, height: r * 0.62))
                }
            case 4: // 星空
                drawGradient(c, size: size,
                             colors: [uiColor(0x050914), uiColor(0x12224D),
                                      uiColor(0x2B1B4D)], diagonal: false)
                var seed: UInt64 = 98765
                func rnd() -> Double {
                    seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                    return Double(seed % 10000) / 10000
                }
                for _ in 0..<700 {
                    let r = 1 + rnd() * 2.6
                    UIColor.white.withAlphaComponent(0.35 + rnd() * 0.65).setFill()
                    c.fillEllipse(in: CGRect(x: rnd() * 1024, y: rnd() * 1024,
                                             width: r, height: r))
                }
            case 5: // 火焰
                uiColor(0x0D0D10).setFill()
                c.fill(CGRect(origin: .zero, size: size))
                let cols = [uiColor(0xB3151C), uiColor(0xE85D04),
                            uiColor(0xFAA307), uiColor(0xFFD60A)]
                for layer in 0..<4 {
                    cols[layer].setFill()
                    let base = 1024 - CGFloat(layer) * 90
                    let path = UIBezierPath()
                    path.move(to: CGPoint(x: 0, y: 1024))
                    var x: CGFloat = 0
                    var up = true
                    while x < 1024 {
                        let peak = base - (up ? 260 - CGFloat(layer) * 40 : 60)
                        path.addQuadCurve(
                            to: CGPoint(x: x + 128, y: base),
                            controlPoint: CGPoint(x: x + 64, y: peak))
                        x += 128
                        up.toggle()
                    }
                    path.addLine(to: CGPoint(x: 1024, y: 1024))
                    path.close()
                    path.fill()
                }
            default: // 极光波纹
                drawGradient(c, size: size,
                             colors: [uiColor(0x04121E), uiColor(0x07332E)],
                             diagonal: false)
                let cols = [uiColor(0x2FBF8F), uiColor(0x00C8E5),
                            uiColor(0x7B2FF7)]
                for band in 0..<3 {
                    cols[band].withAlphaComponent(0.55).setStroke()
                    let path = UIBezierPath()
                    path.lineWidth = 90 - CGFloat(band) * 18
                    let y0 = 300 + CGFloat(band) * 190
                    path.move(to: CGPoint(x: -60, y: y0))
                    path.addCurve(to: CGPoint(x: 1084, y: y0 - 160),
                                  controlPoint1: CGPoint(x: 300, y: y0 - 260),
                                  controlPoint2: CGPoint(x: 700, y: y0 + 180))
                    path.stroke()
                }
            }
        }
        cache[id] = img
        return img
    }

    private static var cache: [Int: UIImage] = [:]

    private static func drawGradient(_ c: CGContext, size: CGSize,
                                     colors: [UIColor], diagonal: Bool) {
        let cg = colors.map { $0.cgColor } as CFArray
        guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                    colors: cg, locations: nil) else { return }
        c.drawLinearGradient(
            grad, start: .zero,
            end: diagonal ? CGPoint(x: size.width, y: size.height)
                          : CGPoint(x: 0, y: size.height),
            options: [])
    }
}

enum PhotoWrapStore {
    private static var fileURL: URL? {
        FileManager.default.urls(for: .documentDirectory,
                                 in: .userDomainMask).first?
            .appendingPathComponent("car3d-photo-wrap.jpg")
    }
    static func load() -> UIImage? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL)
        else { return nil }
        return UIImage(data: data)
    }
    static func save(_ image: UIImage) -> UIImage? {
        let maxSide: CGFloat = 1024
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale,
                          height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        if let fileURL, let data = resized.jpegData(compressionQuality: 0.85) {
            try? data.write(to: fileURL)
        }
        return resized
    }
}

struct GraffitiPoint3D: Codable {
    var x: Float, y: Float, z: Float
    var nx: Float, ny: Float, nz: Float
    var color: Int
    var radius: Float
    var sticker: String?
}

// MARK: - 页面

struct Car3DPage: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var license: LicenseManager
    @Environment(\.dismiss) private var dismiss
    @AppStorage("car3d.paint.v4") private var paintIndex = 4
    @AppStorage("car3d.finish.v1") private var finishIndex = 5
    @AppStorage("car3d.caliper.v2") private var caliperIndex = 0
    @AppStorage("car3d.wheel.v2") private var wheelIndex = 1
    @AppStorage("car3d.lightEnv.v2") private var lightEnvIndex = 0
    @AppStorage("car3d.lightEnvOn.v1") private var lightEnvOn = true
    @AppStorage("car3d.chargeFxOn.v1") private var chargeFxOn = false
    @AppStorage("car3d.lights.v1") private var lightsOn = true
    @AppStorage("car3d.bgMode.v1") private var bgMode = 0
    @AppStorage("car3d.wrap.v1") private var wrapIndex = 0
    @State private var customizeTab = 0 // 0车漆 1卡钳轮毂 2光影 3彩绘
    @State private var panelExpanded = false // 底部面板默认收起，只留页签行
    @State private var photoImage: UIImage?
    @State private var photoVersion = 0
    @State private var showPhotoPicker = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var mode: Car3DMode = .viewControl
    @State private var saveToken = 0
    @State private var customNote = ""
    @State private var customExists = false
    @State private var confirm: ConfirmKind?
    // confirmPoint 是手势当刻换算好的全局（窗口）坐标，
    // 不再依赖场景视图的布局帧，避免背景撑宽时帧偏移带偏锚点
    @State private var confirmPoint: CGPoint = .zero
    @State private var brushIndex = 0
    @State private var brushSize: Double = 8
    @State private var sticker: String?
    @State private var graffitiNote = ""
    @State private var clearToken = 0
    @State private var demoParts = [Bool](repeating: false, count: 9) // 门4窗4后备箱1 演示
    @State private var liveTask: Task<Void, Never>? // 本页实时刷新轮询
    @Environment(\.scenePhase) private var scenePhase

    enum ConfirmKind: Identifiable {
        case lockToggle(door: Int?), window(Bool), trunk
        var id: String {
            switch self {
            case .lockToggle(let d): return "lock\(d ?? -1)"
            case .window(let o): return o ? "winOpen" : "winClose"
            case .trunk: return "trunk"
            }
        }
    }

    private var car: CarState? { state.car }
    private var dark: Bool { chargeFxOn || bgIsDark(mode: bgMode) }
    private var ink: Color {
        dark ? .white.opacity(0.92) : Color(red: 0.07, green: 0.10, blue: 0.13)
    }
    private var subInk: Color {
        dark ? .white.opacity(0.68)
             : Color(red: 0.07, green: 0.10, blue: 0.13).opacity(0.62)
    }

    var body: some View {
        ZStack {
            // 五段充电光影与光影环境互斥（开关在光影页）：开五段时
            // 背景换充电页同款按电量五段变色动画，光影环境自动关
            if chargeFxOn {
                ChargeBgLight(soc: car?.soc)
                    .environment(\.colorScheme, .dark)
                    .ignoresSafeArea()
            } else {
                StudioBackgroundView(mode: bgMode)
            }
            CarSceneView(config: sceneConfig,
                         onPartTap: { handlePartTap($0, at: $1) },
                         onWindowSwipe: { open, pt in
                             showConfirm(.window(open), at: pt)
                         },
                         onGraffitiSaved: { graffitiNote = "涂鸦已保存" },
                         onCustomImageSaved: { ok in
                             customExists = CustomCarImage.exists(isT5: Prefs.isT5)
                             customNote = ok
                                 ? "已保存为我的车图，主页和小组件已换上"
                                 : "保存失败，再试一次"
                         })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            VStack(spacing: 10) {
                topBar
                Spacer().allowsHitTesting(false)
                statusChips.allowsHitTesting(false)
                bottomPanel
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.colorScheme,
                         dark ? ColorScheme.dark : ColorScheme.light)
        }
        // 根布局限宽在安全区内：五段光带等子视图再宽也撑不偏
        // 整页（含弹窗锚点层）。不能加 clipped——背景和场景靠
        // ignoresSafeArea 延伸到上下安全区外铺满全屏，裁剪会把
        // 延伸部分切掉，上下露出白边（v1.1.83 实机问题）
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .statusBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden(true)
        .onAppear {
            license.refresh()  // 校验点分散：进 3D 页复查激活
            state.immersive3D = true
            startLiveRefresh()
            customExists = CustomCarImage.exists(isT5: Prefs.isT5)
            if photoImage == nil { photoImage = PhotoWrapStore.load() }
            if wrapIndex == WrapPattern.photoId && photoImage == nil {
                wrapIndex = 0
            }
            // 圣诞限定到期：已选中的自动恢复原车漆
            if wrapIndex == WrapPattern.christmasId
                && !WrapPattern.christmasAvailable {
                wrapIndex = 0
            }
        }
        .photosPicker(isPresented: $showPhotoPicker,
                      selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let img = UIImage(data: data),
                      let saved = PhotoWrapStore.save(img)
                else { return }
                await MainActor.run {
                    photoImage = saved
                    photoVersion += 1
                    wrapIndex = WrapPattern.photoId
                    pickerItem = nil
                }
            }
        }
        .onDisappear {
            state.immersive3D = false
            liveTask?.cancel(); liveTask = nil
        }
        .onChange(of: scenePhase) { phase in
            // 切后台停轮询，回前台恢复（与主页同口径）
            if phase == .active { startLiveRefresh() }
            else { liveTask?.cancel(); liveTask = nil }
        }
        .overlay {
            // 自绘确认气泡：与场景视图同为全屏 ignoresSafeArea，
            // confirmPoint 直接用手势在 SCNView 内的本地坐标，
            // 两者原点同为屏幕左上角，不做窗口/全局/安全区换算。
            // 旧法系统 popover + 全局坐标减弹窗层原点，安全区
            // 原点差叠加后箭头偏到车门下方（v1.1.83/84 实机）。
            GeometryReader { geo in
                if confirm != nil {
                    // 后备箱开/关两选项、车门演示+锁车标题较长，气泡加宽
                    let bw: CGFloat = {
                        if case .window = confirm { return 236 }
                        return 292
                    }()
                    let bh: CGFloat = 112
                    let cx = min(max(confirmPoint.x, bw / 2 + 10),
                                 geo.size.width - bw / 2 - 10)
                    let cy = max(confirmPoint.y - bh / 2 - 16, bh / 2 + 12)
                    // 箭头尖在气泡内的横向位置：弹出缩放以箭头尖
                    // 为锚点，气泡像从点到的部位长出来
                    let arrowOffset = min(max(confirmPoint.x - cx,
                                              -bw / 2 + 26), bw / 2 - 26)
                    let anchor = UnitPoint(x: 0.5 + arrowOffset / bw, y: 1)
                    ZStack {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { dismissConfirm() }
                        confirmPopover
                            .frame(width: bw, height: bh, alignment: .top)
                            .confirmBubbleGlass(arrowOffset: arrowOffset)
                            .shadow(color: .black.opacity(0.16),
                                    radius: 14, y: 6)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.5, anchor: anchor)
                                    .combined(with: .opacity),
                                removal: .scale(scale: 0.8, anchor: anchor)
                                    .combined(with: .opacity)))
                            .position(x: cx, y: cy)
                    }
                    .animation(.spring(response: 0.38,
                                       dampingFraction: 0.78),
                               value: confirm?.id)
                }
            }
            .ignoresSafeArea()
        }
    }

    private var sceneConfig: CarSceneConfig {
        CarSceneConfig(paintIndex: paintIndex, finishIndex: finishIndex,
                       caliperIndex: caliperIndex, wheelIndex: wheelIndex,
                       lightEnvIndex: lightEnvIndex,
                       lightEnvOn: lightEnvOn, lightsOn: lightsOn,
                       bgMode: bgMode, wrapIndex: WrapPattern.effectiveId(wrapIndex),
                       photoVersion: photoVersion, mode: mode,
                       brushIndex: brushIndex, brushSize: brushSize,
                       sticker: sticker, locked: car?.locked ?? true,
                       charging: car?.charging ?? false,
                       clearToken: clearToken, saveToken: saveToken,
                       partsOpen: effectiveParts,
                       panelExpanded: panelExpanded)
    }

    /// 本页实时刷新：与空调/充电页同口径，停留在 3D 页时每 3 秒
    /// 静默回读车况，离开/切后台立即停。此前本页不刷新、主页进
    /// 子页又停轮询，停在 3D 页开门（S42 已上报为 1）车模永远
    /// 停在进页那一刻的旧状态——联动数据链是通的，断在没人拉。
    /// 云端是车辆上报缓存，实车动作后车辆上报才到，车模
    /// 跟随延迟取决于车端上报间隔，轮询 3 秒只是不让软件再叠加等待。
    private func startLiveRefresh() {
        liveTask?.cancel()
        liveTask = Task {
            while !Task.isCancelled {
                await state.refresh(silent: true, quietFail: true)
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    /// 部件开合真联动(2026-12-20 实车探针确认):四门 S42/S46/S43/S44、
    /// 四窗 S74-S77(对应门开时该码也为 1,消歧在 CarState 解析层,
    /// 门开时窗记未知不降)、后备箱 S39。演示开关与真实状态叠加,
    /// 真实开时部件页开关显开。云端未上报的部件只看演示开关。
    private var effectiveParts: [Bool] {
        var v = demoParts
        if let car {
            for i in 0..<4 where car.doorOpen[i] == true { v[i] = true }
            for i in 0..<4 where car.windowOpenEach[i] == true { v[4 + i] = true }
        }
        if state.trunkOpen == true { v[8] = true }
        return v
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(ink)
                    .frame(width: 38, height: 38)
                    .liquidGlassCircle()
            }
            Spacer()
            // 车灯开关：原软件右上常驻按钮，材质发光+地面光池
            Button { lightsOn.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: lightsOn
                          ? "lightbulb.fill" : "lightbulb")
                        .font(.system(size: 13, weight: .semibold))
                    Text(lightsOn ? "车灯开" : "车灯关")
                        .font(.footnote.weight(.semibold))
                }
                .foregroundColor(ink)
                .padding(.horizontal, 12)
                .frame(height: 38)
                .liquidGlass(cornerRadius: 19, interactive: true)
            }
        }
        .opacity(0.92)
    }

    private var statusChips: some View {
        HStack(spacing: 6) {
            if car?.locked == false { chip("未锁车", icon: "lock.open.fill") }
            if car?.doorOpen.contains(true) == true { chip("车门开着", icon: "car.fill") }
            if car?.windowOpen == true { chip("车窗开着", icon: "wind") }
            if state.trunkOpen == true { chip("后备箱开着", icon: "car.fill") }
            if car?.charging == true { chip("充电中", icon: "bolt.fill") }
            Spacer()
        }
    }

    private func chip(_ text: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
            Text(text).font(.caption.weight(.semibold))
        }
        .foregroundColor(ink)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .liquidGlass(cornerRadius: 14)
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            customizeTabs
                if panelExpanded {
                    switch customizeTab {
                    case 1: caliperWheelControls
                    case 2: lightControls
                    case 4: partControls
                    case 3:
                        wrapRow
                        graffitiToggle
                        if mode == .draw { brushControls }
                        customImageControls
                    default: paintControls
                    }
                    if mode != .draw {
                        Text("拖动旋转 · 点车门/玻璃/车尾操作")
                            .font(.caption2).foregroundColor(subInk)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .liquidGlass(cornerRadius: 22)
        .opacity(0.94)
        .animation(.spring(response: 0.32, dampingFraction: 0.86),
                   value: panelExpanded)
        // 上滑打开、下滑收起（点击页签/箭头也行，见 customizeTabs）
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { v in
                    guard abs(v.translation.height)
                            > abs(v.translation.width) else { return }
                    if v.translation.height < -24 {
                        panelExpanded = true
                    } else if v.translation.height > 24 {
                        panelExpanded = false
                        mode = .viewControl
                    }
                })
    }

    private var customizeTabs: some View {
        HStack(spacing: 8) {
            ForEach(Array(["车漆", "卡钳·轮毂", "光影", "彩绘", "部件"].enumerated()),
                    id: \.offset) { i, title in
                Button {
                    // 收起时点任意页签展开并切到该页；
                    // 展开时点当前页签收起，点其他页签只切换
                    if panelExpanded && customizeTab == i {
                        panelExpanded = false
                        mode = .viewControl
                    } else {
                        if i != 3 { mode = .viewControl }
                        customizeTab = i
                        panelExpanded = true
                    }
                } label: {
                    Text(title).font(.caption.weight(.semibold))
                        .foregroundColor(customizeTab == i ? .white : ink)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(customizeTab == i
                                    ? Theme.mint : ink.opacity(0.10),
                                    in: Capsule())
                }
            }
            Spacer()
            Button { panelExpanded.toggle(); if !panelExpanded { mode = .viewControl } } label: {
                Image(systemName: panelExpanded
                      ? "chevron.down" : "chevron.up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(subInk)
                    .frame(width: 28, height: 24)
                    .contentShape(Rectangle())
            }
        }
    }

    private var partControls: some View {
        let names = ["主驾门", "副驾门", "左后门", "右后门",
                     "主驾窗", "副驾窗", "左后窗", "右后窗", "后备箱"]
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)],
                      spacing: 8) {
                ForEach(0..<9, id: \.self) { i in
                    Button { demoParts[i].toggle() } label: {
                        Text(names[i]).font(.caption.weight(.semibold))
                            .foregroundColor(effectiveParts[i] ? .white : ink)
                            .frame(maxWidth: .infinity).padding(.vertical, 7)
                            .background(effectiveParts[i]
                                        ? Theme.mint : ink.opacity(0.10),
                                        in: Capsule())
                    }
                }
            }
            Text(Prefs.isT5
                 ? "T5 模型无独立门窗部件，动画仅 S5；开关为演示。"
                 : "开关为演示，与真实状态叠加。真实联动已接：四门/四窗/后备箱按云端逐部件状态开合（实车探针确认）；某扇门开着时该窗开没开云端分不清，关门后若窗还开着会再降下来。点车门也可演示该门开合，实车门开着时以真实状态为准、不演示关门。")
                .font(.caption2).foregroundColor(subInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func swatchRow<T: Identifiable>(
        _ items: [T], selected: Int, name: @escaping (T) -> String,
        hex: @escaping (T) -> UInt32, pick: @escaping (T) -> Void) -> some View
        where T.ID == Int {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(items) { item in
                    Button { pick(item) } label: {
                        VStack(spacing: 5) {
                            Circle().fill(swiftColor(hex(item)))
                                .frame(width: 30, height: 30)
                                .overlay(Circle().stroke(
                                    selected == item.id
                                        ? Theme.mint : subInk.opacity(0.55),
                                    lineWidth: selected == item.id ? 2.5 : 1))
                            Text(name(item)).font(.caption2)
                                .foregroundColor(selected == item.id
                                                 ? ink : subInk)
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func capsuleRow<T: Identifiable>(
        _ items: [T], selected: Int, name: @escaping (T) -> String,
        pick: @escaping (T) -> Void) -> some View where T.ID == Int {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items) { item in
                    Button { pick(item) } label: {
                        Text(name(item))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(selected == item.id ? .white : ink)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(selected == item.id
                                        ? Theme.mint : ink.opacity(0.10),
                                        in: Capsule())
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var paintControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("高定纯色（选色联动卡钳与轮毂）")
                .font(.caption).foregroundColor(subInk)
            swatchRow(studioPaints, selected: paintIndex,
                      name: { $0.name }, hex: { $0.hex }) { p in
                paintIndex = p.id
                caliperIndex = p.caliper
                wheelIndex = p.wheel
                wrapIndex = 0
            }
            Text("膜面质感").font(.caption).foregroundColor(subInk)
            capsuleRow(studioFinishes, selected: finishIndex,
                       name: { $0.name }) { finishIndex = $0.id }
            if paintIndex == 1 || finishIndex == 4 {
                Text("幽灵幻紫/彩虹变色为近似效果（系统无真虹彩）")
                    .font(.caption2).foregroundColor(subInk)
            }
        }
    }

    private var caliperWheelControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("卡钳配色").font(.caption).foregroundColor(subInk)
            swatchRow(studioCalipers, selected: caliperIndex,
                      name: { $0.name }, hex: { $0.hex }) {
                caliperIndex = $0.id
            }
            Text("轮毂风格（造型为模型固定款，只换颜色与质感）")
                .font(.caption).foregroundColor(subInk)
            swatchRow(studioWheels, selected: wheelIndex,
                      name: { $0.name }, hex: { $0.hex }) {
                wheelIndex = $0.id
            }
        }
    }

    private var lightControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 光影环境开关与五段充电光影互斥：开一个自动关另一个
            Toggle(isOn: Binding(
                get: { lightEnvOn },
                set: { v in
                    lightEnvOn = v
                    if v { chargeFxOn = false }
                })) {
                Text("光影环境").font(.caption).foregroundColor(subInk)
            }
            .tint(Theme.mint)
            capsuleRow(StudioLightEnv.allCases, selected: lightEnvIndex,
                       name: { $0.name }) {
                lightEnvIndex = $0.id
                lightEnvOn = true
                chargeFxOn = false
            }
            .opacity(lightEnvOn ? 1 : 0.45)
            Toggle(isOn: Binding(
                get: { chargeFxOn },
                set: { v in
                    chargeFxOn = v
                    if v { lightEnvOn = false }
                })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("五段充电光影").font(.caption)
                        .foregroundColor(subInk)
                    Text("背景按电量五段变色（与充电页同款），开启后光影环境自动关闭")
                        .font(.caption2).foregroundColor(subInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .tint(Theme.mint)
            Text("背景时段（自动按当前时间渐变）")
                .font(.caption).foregroundColor(subInk)
            capsuleRow(bgModeNames.enumerated().map {
                           StudioFinish(id: $0.offset, name: $0.element)
                       },
                       selected: bgMode, name: { $0.name }) {
                bgMode = $0.id
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var wrapRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(WrapPattern.christmasAvailable
                 ? "彩绘（贴合车身曲面）· 圣诞限定到 12 月 31 日"
                 : "彩绘（贴合车身曲面）")
                .font(.caption).foregroundColor(subInk)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(WrapPattern.visibleIds, id: \.self) { i in
                        Button {
                            if i == WrapPattern.photoId {
                                showPhotoPicker = true
                            } else {
                                wrapIndex = i
                            }
                        } label: {
                            VStack(spacing: 5) {
                                wrapThumb(i)
                                    .frame(width: 46, height: 32)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8)
                                        .stroke(wrapIndex == i
                                                ? Theme.mint
                                                : subInk.opacity(0.4),
                                                lineWidth: wrapIndex == i
                                                    ? 2.5 : 1))
                                Text(WrapPattern.names[i]).font(.caption2)
                                    .foregroundColor(wrapIndex == i
                                                     ? ink : subInk)
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func wrapThumb(_ i: Int) -> some View {
        if i == 0 {
            ZStack {
                swiftColor(studioPaints[paintIndex].hex)
                Image(systemName: "car.fill")
                    .foregroundColor(subInk)
            }
        } else if i == WrapPattern.photoId {
            if let photoImage {
                Image(uiImage: photoImage).resizable().scaledToFill()
            } else {
                ZStack {
                    ink.opacity(0.10)
                    Image(systemName: "photo.badge.plus")
                        .foregroundColor(subInk)
                }
            }
        } else if let img = WrapPattern.image(id: i) {
            Image(uiImage: img).resizable().scaledToFill()
        } else {
            ink.opacity(0.10)
        }
    }

    private var customImageControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button { saveToken += 1 } label: {
                    Text("保存为我的车图")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Theme.mint, in: Capsule())
                }
                if customExists {
                    Button {
                        CustomCarImage.delete(isT5: Prefs.isT5)
                        WidgetCenter.shared.reloadTimelines(
                            ofKind: "WCarWidget")
                        customExists = false
                        customNote = "已恢复默认车图"
                    } label: {
                        Text("恢复默认车图")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(ink)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(ink.opacity(0.10), in: Capsule())
                    }
                }
                Spacer()
            }
            if !customNote.isEmpty {
                Text(customNote).font(.caption2).foregroundColor(subInk)
            }
        }
    }

    private var graffitiToggle: some View {
        HStack(spacing: 10) {
            Button {
                mode = mode == .draw ? .viewControl : .draw
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: mode == .draw
                          ? "checkmark" : "paintbrush.pointed.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text(mode == .draw ? "完成涂鸦" : "涂鸦")
                        .font(.caption.weight(.semibold))
                }
                .foregroundColor(mode == .draw ? .white : ink)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(mode == .draw ? Theme.mint : ink.opacity(0.10),
                            in: Capsule())
            }
            Text(mode == .draw ? "在车身上拖动涂鸦" : "画笔/贴纸画在车身上")
                .font(.caption2).foregroundColor(subInk)
            Spacer()
        }
    }

    private var brushControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ForEach(Array(brushColors.enumerated()), id: \.offset) { i, c in
                    Button {
                        brushIndex = i
                        sticker = nil
                    } label: {
                        Circle().fill(swiftColor(c.hex))
                            .frame(width: 28, height: 28)
                            .overlay(Circle().stroke(
                                brushIndex == i && sticker == nil
                                    ? Theme.mint : subInk.opacity(0.5),
                                lineWidth: brushIndex == i && sticker == nil
                                    ? 2.5 : 1))
                    }
                }
                Spacer()
            }
            HStack(spacing: 10) {
                Text("粗细").font(.caption).foregroundColor(subInk)
                Slider(value: $brushSize, in: 3...20)
                    .tint(Theme.mint)
                ForEach(stickerOptions, id: \.self) { s in
                    Button { sticker = sticker == s ? nil : s } label: {
                        Text(s).font(.system(size: 17))
                            .foregroundColor(sticker == s ? Theme.mint : ink)
                    }
                }
            }
            HStack(spacing: 10) {
                Text(graffitiNote.isEmpty
                     ? "在车身上拖动涂鸦，自动保存" : graffitiNote)
                    .font(.caption2).foregroundColor(subInk)
                Spacer()
                Button { clearToken += 1 } label: {
                    Text("清除涂鸦")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(ink)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(ink.opacity(0.10), in: Capsule())
                }
            }
        }
    }

    // MARK: 控车确认弹窗（跟随点击部位，箭头指回部位）

    /// 弹出确认气泡：弹簧动画驱动插入过渡（以箭头尖为锚点
    /// 缩放+淡入）；已弹出时换部位，位置和箭头平滑移过去
    private func showConfirm(_ kind: ConfirmKind, at point: CGPoint) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
            confirmPoint = point
            confirm = kind
        }
    }

    private func dismissConfirm() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            confirm = nil
        }
    }

    /// 点车门：该门立即演示开合动画（无远程开门指令，演示
    /// 不冒充实车；实车该门真开着时不演示关门，清掉演示位，
    /// 关门后模型按真实状态自动关），同时弹锁/解锁确认。
    /// T5 无独立门部件，只弹锁车确认。
    private func handleDoorTap(_ idx: Int?, at point: CGPoint) {
        if let idx, !Prefs.isT5 {
            if car?.doorOpen[idx] == true {
                demoParts[idx] = false
            } else {
                demoParts[idx].toggle()
            }
        }
        showConfirm(.lockToggle(door: idx), at: point)
    }

    private func handlePartTap(_ part: String, at point: CGPoint) {
        switch part {
        case "door": handleDoorTap(nil, at: point)
        case "door1", "door2", "door3", "door4":
            handleDoorTap(Int(part.dropFirst(4)).map { $0 - 1 }, at: point)
        case "window":
            showConfirm(.window(!(car?.windowOpen ?? false)), at: point)
        case "trunk": showConfirm(.trunk, at: point)
        case "headlight":
            state.showTransientStatus("车灯没有远程开关接口，右上角按钮只开关模型车灯")
        default: break
        }
    }

    private var confirmTitle: String {
        switch confirm {
        case .lockToggle(let door):
            if state.lockStateStale { return "锁车状态异常，点按锁定" }
            let lockText = (car?.locked ?? true) ? "解锁车辆？" : "锁定车辆？"
            guard let door, !Prefs.isT5 else { return lockText }
            let name = ["主驾门", "副驾门", "左后门", "右后门"][door]
            if car?.doorOpen[door] == true {
                return "\(name)实车开着 · \(lockText)"
            }
            return "\(name)演示\(demoParts[door] ? "开门" : "关门") · \(lockText)"
        case .window(let open): return open ? "打开车窗？" : "关闭车窗？"
        case .trunk:
            // 按 S39 优先的后备箱状态（无上报时本机下发值）标当前状态
            switch state.trunkOpen {
            case true: return "后备箱开着"
            case false: return "后备箱关着"
            case nil: return "后备箱状态未知，选开或关"
            }
        case nil: return ""
        }
    }

    private var confirmActionTitle: String {
        switch confirm {
        case .lockToggle:
            if state.lockStateStale { return "锁定" }
            return (car?.locked ?? true) ? "解锁" : "锁定"
        case .window(let open): return open ? "开窗" : "关窗"
        case .trunk: return "打开"
        case nil: return ""
        }
    }

    private var confirmPopover: some View {
        VStack(spacing: 12) {
            Text(confirmTitle).font(.subheadline.weight(.semibold))
            if case .trunk = confirm {
                // 开/关两选项都在：当前状态那侧禁用，另一侧可点，
                // 打开了能关、状态未知也不猜方向（旧版只有打开）
                HStack(spacing: 10) {
                    Button("取消") { dismissConfirm() }
                        .font(.subheadline)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                    Button("关闭") { runTrunk(open: false) }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(state.trunkOpen == false
                                         ? Color.primary.opacity(0.35) : .white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(state.trunkOpen == false
                                    ? Color.primary.opacity(0.08) : Theme.mint,
                                    in: Capsule())
                        .disabled(state.trunkOpen == false)
                    Button("打开") { runTrunk(open: true) }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(state.trunkOpen == true
                                         ? Color.primary.opacity(0.35) : .white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(state.trunkOpen == true
                                    ? Color.primary.opacity(0.08) : Theme.mint,
                                    in: Capsule())
                        .disabled(state.trunkOpen == true)
                }
            } else {
            HStack(spacing: 10) {
                Button("取消") { dismissConfirm() }
                    .font(.subheadline)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                Button(confirmActionTitle) { runConfirm() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Theme.mint, in: Capsule())
            }
            }
        }
        .padding(16)
    }

    private func runTrunk(open: Bool) {
        dismissConfirm()
        Task { _ = await state.operate(.trunk(open: open)) }
    }

    private func runConfirm() {
        guard let kind = confirm else { return }
        dismissConfirm()
        Task {
            switch kind {
            case .lockToggle:
                let target = state.lockStateStale
                    ? true : !(car?.locked ?? true)
                _ = await state.operate(.lock(target))
            case .window(let open):
                _ = await state.operate(.window(open: open))
            case .trunk:
                _ = await state.operate(.trunk(open: true))
            }
        }
    }
}

/// 确认气泡整体形状：圆角本体+底部箭头一条轮廓，
/// 液态玻璃才能把本体和箭头当一块玻璃渲染（旧法本体
/// 圆角矩形和箭头三角分开填毛玻璃，拼缝明显、不是液态玻璃）
private struct ConfirmBubbleShape: Shape {
    var arrowOffset: CGFloat
    var animatableData: CGFloat {
        get { arrowOffset }
        set { arrowOffset = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 22
        let arrowH: CGFloat = 12
        let bodyH = rect.height - arrowH
        let ax = min(max(rect.midX + arrowOffset, 26), rect.width - 26)
        var p = Path()
        p.move(to: CGPoint(x: r, y: 0))
        p.addLine(to: CGPoint(x: rect.width - r, y: 0))
        p.addQuadCurve(to: CGPoint(x: rect.width, y: r),
                       control: CGPoint(x: rect.width, y: 0))
        p.addLine(to: CGPoint(x: rect.width, y: bodyH - r))
        p.addQuadCurve(to: CGPoint(x: rect.width - r, y: bodyH),
                       control: CGPoint(x: rect.width, y: bodyH))
        p.addLine(to: CGPoint(x: ax + 11, y: bodyH))
        p.addLine(to: CGPoint(x: ax, y: rect.height))
        p.addLine(to: CGPoint(x: ax - 11, y: bodyH))
        p.addLine(to: CGPoint(x: r, y: bodyH))
        p.addQuadCurve(to: CGPoint(x: 0, y: bodyH - r),
                       control: CGPoint(x: 0, y: bodyH))
        p.addLine(to: CGPoint(x: 0, y: r))
        p.addQuadCurve(to: CGPoint(x: r, y: 0),
                       control: CGPoint(x: 0, y: 0))
        p.closeSubpath()
        return p
    }
}

private extension View {
    /// 气泡液态玻璃背景（iOS 26 真玻璃，旧系统降级毛玻璃+描边）
    @ViewBuilder
    func confirmBubbleGlass(arrowOffset: CGFloat) -> some View {
        let shape = ConfirmBubbleShape(arrowOffset: arrowOffset)
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.35),
                                      lineWidth: 1))
        }
    }
}

// MARK: - 场景

struct CarSceneConfig {
    var paintIndex: Int
    var finishIndex: Int
    var caliperIndex: Int
    var wheelIndex: Int
    var lightEnvIndex: Int
    var lightEnvOn: Bool
    var lightsOn: Bool
    var bgMode: Int
    var wrapIndex: Int
    var photoVersion: Int
    var mode: Car3DMode
    var brushIndex: Int
    var brushSize: Double
    var sticker: String?
    var locked: Bool
    var charging: Bool
    var clearToken: Int
    var saveToken: Int
    var partsOpen: [Bool] = [Bool](repeating: false, count: 9)
    var panelExpanded: Bool = false
    var homeFraming: Bool = false // 主页：初始前45度、占宽约88%
    var garageFraming: Bool = false // 车库主页：平视大车占宽85%+
    var resetToken: Int = 0 // 递增触发旋转复位（车库右侧按钮）
    var garageBgIndex: Int = 0 // 车库背景序号，光色按场景融
    var garageOffsetX: Double = 0 // 车库手动挪位置（SwiftUI 层偏移，阴影同步）
    var garageOffsetY: Double = 0
    var garageEditMode: Bool = false // 车库编辑模式才可调角度/大小/位置
}

struct CarSceneView: UIViewRepresentable {
    var config: CarSceneConfig
    var onPartTap: (String, CGPoint) -> Void
    var onWindowSwipe: (Bool, CGPoint) -> Void
    var onGraffitiSaved: () -> Void
    var onCustomImageSaved: (Bool) -> Void = { _ in }
    var onGarageViewLocked: () -> Void = {}
    var onGarageMove: (Double, Double) -> Void = { _, _ in }
    var onGarageDistance: (Double) -> Void = { _ in }

    func makeCoordinator() -> CarSceneCoordinator {
        CarSceneCache.obtain().coordinator
    }

    func makeUIView(context: Context) -> SCNView {
        // 归属锁：谁 make 谁是当前页，被盖住的旧页刷新不许再套配置
        context.coordinator.claimOwner(config)
        let cached = CarSceneCache.obtain()
        cached.coordinator.attach(view: cached.view,
                                  clearToken: config.clearToken,
                                  saveToken: config.saveToken)
        cached.coordinator.apply(config, callbacks: callbacks)
        return cached.view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        // 共用 SCNView：被导航盖住的页面仍会刷新 apply，
        // framing 来回切换会把 3D 页旋转扯回默认。只让
        // 在窗口里的页面套用配置，转到哪停哪。
        guard uiView.window != nil,
              context.coordinator.isOwner(config) else { return }
        context.coordinator.apply(config, callbacks: callbacks)
    }

    static func dismantleUIView(_ uiView: SCNView,
                                coordinator: CarSceneCoordinator) {
        coordinator.detach(view: uiView)
    }

    private var callbacks: CarSceneCoordinator.Callbacks {
        CarSceneCoordinator.Callbacks(
            onPartTap: onPartTap, onWindowSwipe: onWindowSwipe,
            onGraffitiSaved: onGraffitiSaved,
            onCustomImageSaved: onCustomImageSaved,
            onGarageViewLocked: onGarageViewLocked,
            onGarageMove: onGarageMove,
            onGarageDistance: onGarageDistance)
    }
}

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
        v.backgroundColor = .clear
        let c = CarSceneCoordinator()
        c.setup(view: v)
        cachedView = v
        cachedCoordinator = c
        return (v, c)
    }

    static func prewarm() {
        guard cachedView == nil else { return }
        let d = UserDefaults.standard
        let cached = obtain()
        cached.view.frame = UIScreen.main.bounds
        cached.coordinator.attach(view: cached.view,
                                  clearToken: 0, saveToken: 0)
        let config = CarSceneConfig(
            paintIndex: d.object(forKey: "car3d.paint.v4") as? Int ?? 4,
            finishIndex: d.object(forKey: "car3d.finish.v1") as? Int ?? 5,
            caliperIndex: d.object(forKey: "car3d.caliper.v2") as? Int ?? 0,
            wheelIndex: d.object(forKey: "car3d.wheel.v2") as? Int ?? 1,
            lightEnvIndex: d.object(forKey: "car3d.lightEnv.v2") as? Int ?? 0,
            lightEnvOn: d.object(forKey: "car3d.lightEnvOn.v1") as? Bool ?? true,
            lightsOn: d.object(forKey: "car3d.lights.v1") as? Bool ?? true,
            bgMode: d.object(forKey: "car3d.bgMode.v1") as? Int ?? 0,
            wrapIndex: WrapPattern.effectiveId(
                d.object(forKey: "car3d.wrap.v1") as? Int ?? 0),
            photoVersion: 0, mode: .viewControl, brushIndex: 0,
            brushSize: 8, sticker: nil, locked: true, charging: false,
            clearToken: 0, saveToken: 0)
        // 几何解码（base64+解压+逐顶点还原）是最重的一步，放后台
        // 线程做，不卡主页；解码完回主线程组装场景+编译 shader。
        // 用户抢先点进 3D 时 apply 会同步解码兜底并缓存，不重复做。
        cached.coordinator.preloadGeometry(isT5: Prefs.isT5) {
            cached.coordinator.apply(config, callbacks: .none)
            if let scene = cached.view.scene {
                _ = cached.view.prepare(scene, shouldAbortBlock: nil)
            }
            _ = cached.view.snapshot()
            cached.coordinator.detach(view: cached.view)
        }
    }
}

final class CarSceneCoordinator: NSObject, UIGestureRecognizerDelegate {
    struct Callbacks {
        var onPartTap: (String, CGPoint) -> Void
        var onWindowSwipe: (Bool, CGPoint) -> Void
        var onGraffitiSaved: () -> Void
        var onCustomImageSaved: (Bool) -> Void
        var onGarageViewLocked: () -> Void = {}
        var onGarageMove: (Double, Double) -> Void = { _, _ in }
        var onGarageDistance: (Double) -> Void = { _ in }
        static let none = Callbacks(onPartTap: { _, _ in },
                                    onWindowSwipe: { _, _ in },
                                    onGraffitiSaved: {},
                                    onCustomImageSaved: { _ in })
    }

    private weak var view: SCNView?
    private let scene = SCNScene()
    private let cameraNode = SCNNode()
    private let carNode = SCNNode()
    private var mats: CarModelData.StudioMaterials?
    private var geometryCache: [Bool: [(part: Int, geometry: SCNGeometry, classes: [Int])]] = [:]
    private var doorPivots: [Int: SCNNode] = [:]
    private var windowNodes: [Int: SCNNode] = [:]
    private var trunkPivot: SCNNode?
    private var lastParts: [Bool]?
    private var currentIsT5: Bool?
    private var mainLight = SCNNode()
    private var fillLight = SCNNode()
    // 车库页专用光影（不影响 3D 页口径）：轮廓光/红色氛围光/
    // 顶部灯条聚光/地面镜像倒影，离开车库全部撤掉恢复原样
    private var garageRimLight = SCNNode()
    private var garageRedLight = SCNNode()
    private var garageStripLight = SCNNode()
    private var garageLightingOn = false
    private var garageLightingBg = -1
    private var garageBgIndex = 3 // 当前车库场景 3=玻璃展柜 4=模型展柜
    private var garagePanActive = false // 手指拖动中，转台暂停慢转
    private var garageEditMode = false // 编辑模式才放行车库调整手势
    private var garageFixedBg = -1 // 当前固定构图对应的背景序号
    private var shadowNode = SCNNode()
    private var poolFront = SCNNode()
    private var poolRear = SCNNode()
    private var chargeLightNode = SCNNode()
    private var graffitiNode = SCNNode()
    private var config: CarSceneConfig?
    private var callbacks = Callbacks.none
    private var lastClearToken = 0
    private var lastSaveToken = 0
    private var lastResetToken = 0
    private var lastPhotoVersion = -1
    private var lastWrapIndex = -1
    private var lastLightEnv = -1
    private var graffiti: [GraffitiPoint3D] = []
    private var lastGraffitiPos: SCNVector3?
    private var panelExpanded = false
    private var homeFraming = false
    private var garageFraming = false
    private var ownerKey = ""
    func claimOwner(_ cfg: CarSceneConfig) {
        ownerKey = cfg.garageFraming ? "garage"
            : (cfg.homeFraming ? "home" : "3d")
    }
    func isOwner(_ cfg: CarSceneConfig) -> Bool {
        ownerKey == (cfg.garageFraming ? "garage"
            : (cfg.homeFraming ? "home" : "3d"))
    }

    // 相机：竖屏 fov50，默认距离按车长占屏宽 92% 反算约 11m
    private var yaw: Float = Float.pi - 0.72
    private var pitch: Float = 0.24
    private var distance: Float = 11.0
    private var yawVel: Float = 0
    private var displayLink: CADisplayLink?
    private var panStartYaw: Float = 0
    private var panStartPitch: Float = 0
    private var panStartPoint: CGPoint = .zero
    private var panMoved = false
    private var windowSwipeFired = false
    private var pinchStartDistance: Float = 11
    private var moveStartOffsetX: Double = 0
    private var moveStartOffsetY: Double = 0
    private var moveCurrentOffsetX: Double = 0
    private var moveCurrentOffsetY: Double = 0
    private var movePanActive = false
    // 车库手动调整（v1.5.178 恢复）：单指转角度、捏合调
    // 大小、双指拖动挪位置，长按按场景分别锁定记住。

    func setup(view: SCNView) {
        self.view = view
        scene.background.contents = nil
        let camera = SCNCamera()
        camera.fieldOfView = 50
        camera.projectionDirection = .vertical
        camera.zNear = 0.1
        camera.zFar = 120
        // 原 ACESFilmicToneMapping + exposure 0.98、无 bloom；
        // SceneKit 无 ACES 曲线，用 HDR 固定曝光偏移 log2(0.98) 映射。
        // fov 50 为竖屏适配（原横屏 35），其余照原参数。
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = CGFloat(log2(0.98))
        camera.wantsDepthOfField = false
        camera.bloomIntensity = 0
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)
        scene.rootNode.addChildNode(carNode)
        buildLights()
        buildGround()
        buildHotspots()
        scene.rootNode.addChildNode(graffitiNode)
        loadGraffiti()
        rebuildGraffitiNodes()
        view.scene = scene
        view.isOpaque = false
        updateCamera()
    }

    func attach(view: SCNView, clearToken: Int, saveToken: Int) {
        self.view = view
        lastClearToken = clearToken
        lastSaveToken = saveToken
        // SCNView 初始化自带相机控制手势（allowsCameraControl=false 时
        // 也不移除），不能用 gestureRecognizers.isEmpty 判断是否装过
        // 自定义手势——那样永远装不上、车模转不动。用 name 标记自有手势。
        view.isUserInteractionEnabled = true
        if !(view.gestureRecognizers ?? []).contains(where: { $0.name == "wcar.pan" }) {
            let pan = UIPanGestureRecognizer(target: self,
                                             action: #selector(handlePan))
            pan.name = "wcar.pan"
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            view.addGestureRecognizer(pan)
            let pinch = UIPinchGestureRecognizer(
                target: self, action: #selector(handlePinch))
            pinch.name = "wcar.pinch"
            pinch.delegate = self
            view.addGestureRecognizer(pinch)
            let tap = UITapGestureRecognizer(target: self,
                                             action: #selector(handleTap))
            tap.name = "wcar.tap"
            let doubleTap = UITapGestureRecognizer(
                target: self, action: #selector(handleDoubleTap))
            doubleTap.name = "wcar.doubleTap"
            doubleTap.numberOfTapsRequired = 2
            tap.require(toFail: doubleTap)
            view.addGestureRecognizer(tap)
            view.addGestureRecognizer(doubleTap)
        }
        // v1.5.178：恢复手动调整——双指拖动挪车模位置
        // （单指转角度、双指捏合调大小、长按锁定）。
        if !(view.gestureRecognizers ?? []).contains(where: { $0.name == "wcar.movePan" }) {
            let move = UIPanGestureRecognizer(
                target: self, action: #selector(handleMovePan))
            move.name = "wcar.movePan"
            move.minimumNumberOfTouches = 2
            move.maximumNumberOfTouches = 2
            move.delegate = self
            view.addGestureRecognizer(move)
        }
        if !(view.gestureRecognizers ?? []).contains(where: { $0.name == "wcar.longPress" }) {
            // 长按锁定当前大小/位置/朝向（只在车库主页生效）
            let longPress = UILongPressGestureRecognizer(
                target: self, action: #selector(handleLongPress))
            longPress.name = "wcar.longPress"
            longPress.minimumPressDuration = 0.6
            longPress.allowableMovement = 12
            view.addGestureRecognizer(longPress)
        }
        startInertia()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // 拖动旋转与双指缩放可同时进行；点按仍等双击失败
        let names: Set<String?> = ["wcar.pan", "wcar.pinch", "wcar.movePan"]
        return names.contains(gestureRecognizer.name) && names.contains(other.name)
    }

    func detach(view: SCNView) {
        yawVel = 0
        garagePanActive = false
        displayLink?.invalidate()
        displayLink = nil
    }

    // MARK: 灯光（原软件 §6：半球光+主/辅方向光+灯箱环境图）

    private func buildLights() {
        // 原软件：HemisphereLight(#dce8ff/#161a24, .85) + 主/补
        // DirectionalLight + PMREM 灯箱环境；无环境光/点光/轮廓光，
        // 阴影关闭。SceneKit intensity 1000 ≙ Three 1.0。
        // 坐标变换 x=-z_orig, z=x_orig。
        // Hemisphere 分解：ambient=天空/地面均色×.85，顶部
        // directional=色差×.425（朝上半球精确、朝下近似）。
        let hemiAmbient = SCNLight()
        hemiAmbient.type = .ambient
        hemiAmbient.color = UIColor(red: 121 / 255.0, green: 129 / 255.0,
                                    blue: 145.5 / 255.0, alpha: 1)
        hemiAmbient.intensity = 850
        let hemiAmbientNode = SCNNode()
        hemiAmbientNode.light = hemiAmbient
        scene.rootNode.addChildNode(hemiAmbientNode)
        let hemiTop = SCNLight()
        hemiTop.type = .directional
        hemiTop.color = UIColor(red: 198 / 255.0, green: 206 / 255.0,
                                blue: 219 / 255.0, alpha: 1)
        hemiTop.intensity = 425
        let hemiTopNode = SCNNode()
        hemiTopNode.light = hemiTop
        hemiTopNode.position = SCNVector3(0, 10, 0)
        hemiTopNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(hemiTopNode)
        // 主光原 (-5.5,8.5,-5) → (5,8.5,-5.5)，色/强随光影档
        let main = SCNLight()
        main.type = .directional
        mainLight.light = main
        mainLight.position = SCNVector3(5, 8.5, -5.5)
        mainLight.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(mainLight)
        // 补光原 (6,4.5,6) → (-6,4.5,6)，色/强随光影档
        let fill = SCNLight()
        fill.type = .directional
        fillLight.light = fill
        fillLight.position = SCNVector3(-6, 4.5, 6)
        fillLight.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(fillLight)
        buildGarageLights()
    }

    /// 车库专用灯（默认隐藏）：后上轮廓光勾车顶/车尾线条、
    /// 红色氛围光融背景墙绘、顶部聚光打展厅灯条高光
    private func buildGarageLights() {
        let rim = SCNLight()
        rim.type = .directional
        rim.color = uiColor(0xDCEAFF)
        rim.intensity = 1100
        garageRimLight.light = rim
        garageRimLight.position = SCNVector3(-7, 5.5, 6)
        garageRimLight.look(at: SCNVector3(0, 0.6, 0))
        let red = SCNLight()
        red.type = .directional
        red.color = uiColor(0xFF2A3C)
        red.intensity = 250
        garageRedLight.light = red
        garageRedLight.position = SCNVector3(-4, 3.2, 8)
        garageRedLight.look(at: SCNVector3(0, 0.5, 0))
        let strip = SCNLight()
        strip.type = .spot
        strip.color = uiColor(0xFFFFFF)
        strip.intensity = 900
        // SCNLight 无 spotFalloffExponent，边缘衰减由内外角差（28°→58°）自然形成
        strip.spotInnerAngle = 28
        strip.spotOuterAngle = 58
        garageStripLight.light = strip
        garageStripLight.position = SCNVector3(0.6, 9, -2.2)
        garageStripLight.look(at: SCNVector3(0, 0, 0))
        for n in [garageRimLight, garageRedLight, garageStripLight] {
            n.isHidden = true
            scene.rootNode.addChildNode(n)
        }
    }

    /// 车库环境图：暗底+顶部两条亮灯带（车漆长条反光）+
    /// 背面红色带（墙绘氛围）+侧面冷光带
    private static var garageEnvCache: UIImage?
    private static func garageEnvImage() -> UIImage {
        if let c = garageEnvCache { return c }
        let size = CGSize(width: 512, height: 256)
        let img = UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            c.setFillColor(UIColor(red: 0.03, green: 0.035, blue: 0.05,
                                   alpha: 1).cgColor)
            c.fill(CGRect(origin: .zero, size: size))
            // 顶部主灯带（展厅反光条）
            c.setFillColor(UIColor.white.cgColor)
            c.fill(CGRect(x: 40, y: 26, width: 432, height: 20))
            c.setFillColor(UIColor(red: 0.85, green: 0.92, blue: 1,
                                   alpha: 1).cgColor)
            c.fill(CGRect(x: 70, y: 58, width: 372, height: 10))
            // 背面中性暗带（原红色氛围带染车身，已去掉）
            c.setFillColor(UIColor(red: 0.10, green: 0.11, blue: 0.14,
                                   alpha: 1).cgColor)
            c.fill(CGRect(x: 300, y: 96, width: 212, height: 52))
            // 侧面冷光带
            c.setFillColor(UIColor(red: 0.55, green: 0.75, blue: 1,
                                   alpha: 1).cgColor)
            c.fill(CGRect(x: 0, y: 88, width: 26, height: 70))
            c.fill(CGRect(x: 486, y: 88, width: 26, height: 70))
            // 地面微光
            c.setFillColor(UIColor(red: 0.10, green: 0.09, blue: 0.10,
                                   alpha: 1).cgColor)
            c.fill(CGRect(x: 0, y: 216, width: 512, height: 40))
        }
        garageEnvCache = img
        return img
    }

    /// 开/关车库光影：曝光压一点防白车过曝、轻 bloom 与暗角、
    /// 环境图换车库灯带版；关时全部恢复 3D 页原口径
    private func applyGarageLighting(_ on: Bool, bg: Int = 0) {
        let bgN = bg == 4 ? 4 : 3
        guard on != garageLightingOn || (on && bgN != garageLightingBg)
        else { return }
        garageLightingOn = on
        garageLightingBg = bgN
        // 玻璃展柜冷白光、模型展柜暖白光；强度克制，
        // 只给车身边缘和顶面染上场景光，不洗白车漆
        let rimColor: UInt32 = bgN == 4 ? 0xFFF0D8 : 0xDCEAFF
        let rimI: CGFloat = bgN == 4 ? 480 : 560
        let stripI: CGFloat = bgN == 4 ? 640 : 720
        let exposure: Double = bgN == 4 ? 0.90 : 0.86
        garageRimLight.light?.color = uiColor(rimColor)
        garageRimLight.light?.intensity = rimI
        garageStripLight.light?.color = uiColor(rimColor)
        garageStripLight.light?.intensity = stripI
        for n in [garageRimLight, garageStripLight] {
            n.isHidden = !on
        }
        garageRedLight.isHidden = true // 红光晕去掉，不染车身
        if let cam = cameraNode.camera {
            // 车库页曝光再压一点，白色车头不过曝；离页恢复
            cam.exposureOffset = CGFloat(log2(on ? exposure : 0.98))
            cam.bloomIntensity = 0
            cam.bloomThreshold = 0.82
            cam.vignettingIntensity = 0
            cam.vignettingPower = 0.6
        }
        // 整车接触阴影跟着车走：车库页和页面整车淡淡黑影
        // 叠出落地感，不做轮胎印小团；离页恢复原接触阴影
        shadowNode.opacity = 1
        lastLightEnv = -999 // 环境图走3D页同一光影档
    }

    private func applyLightEnv(_ env: StudioLightEnv) {
        // 原三档：environmentIntensity 摄影棚/日落 1.15、赛博 1.25；
        // 主/补光色与强度逐档照原表。环境图=原灯箱平面解析烘焙
        // （见 lightboxImage），8 位图按最大倍率归一化、强度补偿。
        let mainColor: UInt32, mainI: CGFloat
        let fillColor: UInt32, fillI: CGFloat
        let envI: CGFloat
        switch env {
        case .studio:
            mainColor = 0xFFFFFF; mainI = 2000
            fillColor = 0x98CEFF; fillI = 1200; envI = 1.15
        case .sunset:
            mainColor = 0xFFB46B; mainI = 2300
            fillColor = 0x88A8FF; fillI = 1100; envI = 1.15
        case .cyber:
            mainColor = 0xB8E6FF; mainI = 1700
            fillColor = 0xFF33AA; fillI = 1600; envI = 1.25
        }
        mainLight.light?.color = uiColor(mainColor)
        mainLight.light?.intensity = mainI
        fillLight.light?.color = uiColor(fillColor)
        fillLight.light?.intensity = fillI
        let (image, maxMul) = Self.lightboxImage(env)
        scene.lightingEnvironment.contents = image
        scene.lightingEnvironment.intensity = envI * maxMul
    }

    /// 原 PMREM 灯箱场景解析烘焙成 equirect 环境图：每像素方向
    /// 与原坐标系灯箱平面求交，命中取 颜色×倍率（线性），
    /// 未命中取场景底色。返回图与最大倍率（归一化补偿）。
    private static var lightboxCache: [Int: (UIImage, CGFloat)] = [:]
    private static func lightboxImage(
        _ env: StudioLightEnv) -> (UIImage, CGFloat) {
        if let cached = lightboxCache[env.rawValue] { return cached }
        // (宽,高,中心,欧拉角,色,倍率) 原坐标系逐项照原软件
        typealias Box = (w: Double, h: Double, c: (Double, Double, Double),
                         r: (Double, Double, Double), hex: UInt32,
                         mul: Double)
        let pi = Double.pi
        let boxes: [Box]
        let bg: UInt32
        switch env {
        case .studio:
            bg = 0x0B0E16
            boxes = [
                (14, 1.8, (0, 8.2, 0), (pi / 2, 0, 0), 0xFFFFFF, 2.5),
                (12, 0.9, (0, 7.6, -4.8), (pi / 2.3, 0, 0), 0xE8F0FF, 2.0),
                (12, 0.9, (0, 7.6, 4.8), (pi / 1.75, 0, 0), 0xFFF3E2, 1.8),
                (14, 1.2, (-9, 3.2, 0), (0, pi / 2, 0), 0xD8E6FF, 1.9),
                (14, 1.2, (9, 3.2, 0), (0, -pi / 2, 0), 0xFFE9D6, 1.8),
                (10, 0.9, (0, 2.2, -9.8), (0, 0, 0), 0xFFFFFF, 1.6),
                (10, 0.9, (0, 2.2, 9.8), (0, pi, 0), 0xDBE4FF, 1.4),
            ]
        case .cyber:
            bg = 0x050611
            boxes = [
                (14, 1.1, (0, 8.2, 0), (pi / 2, 0, 0), 0xDCEAFF, 2.0),
                (14, 1.4, (-8.5, 2.8, 0), (0, pi / 2, 0), 0x00F1FF, 2.9),
                (14, 1.4, (8.5, 2.8, 0), (0, -pi / 2, 0), 0xFF2EA6, 2.7),
                (10, 1, (0, 2.5, -9.5), (0, 0, 0), 0x3B82FF, 2.4),
                (10, 1, (0, 2.5, 9.5), (0, pi, 0), 0xFF4D6D, 2.2),
            ]
        case .sunset:
            bg = 0x1A101B
            boxes = [
                (18, 4.5, (0, 8.5, 0), (pi / 2, 0, 0), 0x7288FF, 1.6),
                (18, 2.4, (-9, 2.6, -4), (0, pi / 3, 0), 0xFF9A3D, 3.2),
                (14, 1.8, (0, 2, -9.8), (0, 0, 0), 0xFFB46B, 2.8),
                (16, 1.8, (9, 2.8, 3), (0, -pi / 2.2, 0), 0x9B6BFF, 1.9),
            ]
        }
        let maxMul = boxes.map { $0.mul }.max() ?? 1
        func linear(_ hex: UInt32) -> (Double, Double, Double) {
            func f(_ v: UInt32) -> Double {
                let c = Double(v) / 255
                return c <= 0.04045 ? c / 12.92
                    : pow((c + 0.055) / 1.055, 2.4)
            }
            return (f((hex >> 16) & 0xFF), f((hex >> 8) & 0xFF),
                    f(hex & 0xFF))
        }
        func encode(_ c: Double) -> UInt8 {
            let v = min(max(c / maxMul, 0), 1)
            let s = v <= 0.0031308 ? v * 12.92
                : 1.055 * pow(v, 1 / 2.4) - 0.055
            return UInt8(min(max(s, 0), 1) * 255)
        }
        // 平面基向量（单轴旋转）：u=宽向 v=高向 n=法线
        func basis(_ r: (Double, Double, Double))
            -> ((Double, Double, Double), (Double, Double, Double),
                (Double, Double, Double)) {
            let (cx, sx) = (cos(r.0), sin(r.0))
            let (cy, sy) = (cos(r.1), sin(r.1))
            // R = Rx * Ry（本表每项至多一轴非零）
            func rot(_ v: (Double, Double, Double))
                -> (Double, Double, Double) {
                let y1 = (v.0 * cy + v.2 * sy, v.1, -v.0 * sy + v.2 * cy)
                return (y1.0, y1.1 * cx - y1.2 * sx,
                        y1.1 * sx + y1.2 * cx)
            }
            return (rot((1, 0, 0)), rot((0, 1, 0)), rot((0, 0, 1)))
        }
        let prepared = boxes.map { box in
            (box: box, basis: basis(box.r), color: linear(box.hex))
        }
        let bgLinear = linear(bg)
        let width = 512, height = 256
        var px = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let lat = (0.5 - (Double(y) + 0.5) / Double(height)) * pi
            for x in 0..<width {
                let lon = ((Double(x) + 0.5) / Double(width) - 0.5)
                    * 2 * pi
                // 本坐标方向 → 原坐标方向 (x_orig=z, z_orig=-x)
                let dOurs = (cos(lat) * cos(lon), sin(lat),
                             cos(lat) * sin(lon))
                let d = (dOurs.2, dOurs.1, -dOurs.0)
                var bestT = Double.greatestFiniteMagnitude
                var color = bgLinear
                for item in prepared {
                    let (u, v, n) = item.basis
                    let denom = d.0 * n.0 + d.1 * n.1 + d.2 * n.2
                    if abs(denom) < 1e-9 { continue }
                    let c = item.box.c
                    let t = (c.0 * n.0 + c.1 * n.1 + c.2 * n.2) / denom
                    if t <= 0 || t >= bestT { continue }
                    let hit = (d.0 * t - c.0, d.1 * t - c.1,
                               d.2 * t - c.2)
                    let a = hit.0 * u.0 + hit.1 * u.1 + hit.2 * u.2
                    let b = hit.0 * v.0 + hit.1 * v.1 + hit.2 * v.2
                    if abs(a) <= item.box.w / 2
                        && abs(b) <= item.box.h / 2 {
                        bestT = t
                        color = (item.color.0 * item.box.mul,
                                 item.color.1 * item.box.mul,
                                 item.color.2 * item.box.mul)
                    }
                }
                let i = (y * width + x) * 4
                px[i] = encode(color.0)
                px[i + 1] = encode(color.1)
                px[i + 2] = encode(color.2)
                px[i + 3] = 255
            }
        }
        let ctx = CGContext(data: &px, width: width, height: height,
                            bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo
                                .premultipliedLast.rawValue)
        let image = ctx.flatMap { $0.makeImage() }
            .map { UIImage(cgImage: $0) } ?? UIImage()
        let result = (image, CGFloat(maxMul))
        lightboxCache[env.rawValue] = result
        return result
    }

    // MARK: 地面（接触阴影+车灯光池，无倒影 §10）

    private func radialImage(stops: [(CGFloat, UIColor)],
                             twin: Bool = false) -> UIImage {
        let size = CGSize(width: 256, height: 256)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            let colors = stops.map { $0.1.cgColor } as CFArray
            let locations = stops.map { $0.0 }
            guard let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors, locations: locations) else { return }
            // twin 沿贴图 v 轴排布：地面平面 v 对应车宽方向，
            // 两团光晕横向跨车尾（此前沿 u 轴排成前后竖列）
            let centers = twin
                ? [CGPoint(x: 128, y: 82), CGPoint(x: 128, y: 174)]
                : [CGPoint(x: 128, y: 128)]
            for center in centers {
                c.drawRadialGradient(grad, startCenter: center, startRadius: 0,
                                     endCenter: center, endRadius: 120,
                                     options: [])
            }
        }
    }

    private func groundPlane(width: CGFloat, depth: CGFloat,
                             image: UIImage, additive: Bool) -> SCNNode {
        let plane = SCNPlane(width: width, height: depth)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.isDoubleSided = true
        m.writesToDepthBuffer = false
        if additive { m.blendMode = .add }
        plane.materials = [m]
        let node = SCNNode(geometry: plane)
        node.eulerAngles.x = -.pi / 2
        return node
    }

    private func buildGround() {
        // 接触阴影椭圆：原 3.9×6.6（长轴沿车身），照原尺寸
        // 整车轮廓淡淡黑影：中心实、边缘长距离柔和渐隐，
        // 不做轮胎位置的小团印子
        let shadowImg = radialImage(stops: [
            (0, UIColor.black.withAlphaComponent(0.80)),
            (0.38, UIColor.black.withAlphaComponent(0.52)),
            (0.72, UIColor.black.withAlphaComponent(0.22)),
            (1, .clear),
        ])
        shadowNode = groundPlane(width: 7.4, depth: 4.4,
                                 image: shadowImg, additive: false)
        shadowNode.position = SCNVector3(0, 0.004, 0)
        shadowNode.opacity = 1
        // 透明排序：阴影/光池垫在车身半透明件（玻璃/灯罩）之下，
        // 侧面低角度时不被排序吞掉（2026-12-25 截图车底无影）
        shadowNode.renderingOrder = -10
        scene.rootNode.addChildNode(shadowNode)

        // 前光池照原软件：单平面 6×9.6（原坐标，中心 z=-5.55
        // → 本坐标 x=5.55、长 9.6 宽 6），双光斑贴图
        // （33%/67% 横排、纵 52%、半径 143.36/512、纵向拉伸 1.3），
        // 色标照原 canvas 渐变。叠加混合、depthWrite 关。
        let frontImg = UIGraphicsImageRenderer(
            size: CGSize(width: 512, height: 512)).image { ctx in
            let c = ctx.cgContext
            let stops: [(CGFloat, UIColor)] = [
                (0, UIColor(red: 1, green: 253 / 255.0, blue: 248 / 255.0,
                            alpha: 1)),
                (0.28, UIColor(red: 236 / 255.0, green: 244 / 255.0,
                               blue: 1, alpha: 0.62)),
                (0.55, UIColor(red: 206 / 255.0, green: 224 / 255.0,
                               blue: 1, alpha: 0.24)),
                (0.78, UIColor(red: 180 / 255.0, green: 205 / 255.0,
                               blue: 1, alpha: 0.07)),
                (1, UIColor(red: 160 / 255.0, green: 190 / 255.0,
                            blue: 1, alpha: 0)),
            ]
            let colors = stops.map { $0.1.cgColor } as CFArray
            guard let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: stops.map { $0.0 }) else { return }
            // 本平面 u=车长 v=车宽，原贴图横轴=车宽，故转置绘制
            for fy in [0.33, 0.67] {
                c.saveGState()
                c.translateBy(x: 512 * 0.52, y: 512 * fy)
                c.scaleBy(x: 1.3, y: 1)
                c.drawRadialGradient(grad, startCenter: .zero,
                                     startRadius: 0, endCenter: .zero,
                                     endRadius: 143.36, options: [])
                c.restoreGState()
            }
        }
        poolFront = groundPlane(width: 9.6, depth: 6,
                                image: frontImg, additive: true)
        poolFront.position = SCNVector3(5.55, 0.012, 0)
        poolFront.renderingOrder = -9
        scene.rootNode.addChildNode(poolFront)

        // 后光池照原软件：平面 4.4×2.9（原中心 z=2.95 → 本
        // x=-2.95、长 2.9 宽 4.4），双光斑（26%/74%、纵 55%、
        // 半径 122.88/384、纵向压缩 .85），色标照原渐变。
        let rearImg = UIGraphicsImageRenderer(
            size: CGSize(width: 384, height: 384)).image { ctx in
            let c = ctx.cgContext
            let stops: [(CGFloat, UIColor)] = [
                (0, UIColor(red: 1, green: 64 / 255.0, blue: 48 / 255.0,
                            alpha: 0.95)),
                (0.35, UIColor(red: 232 / 255.0, green: 26 / 255.0,
                               blue: 26 / 255.0, alpha: 0.45)),
                (0.75, UIColor(red: 180 / 255.0, green: 10 / 255.0,
                               blue: 20 / 255.0, alpha: 0.12)),
                (1, UIColor(red: 120 / 255.0, green: 0, blue: 10 / 255.0,
                            alpha: 0)),
            ]
            let colors = stops.map { $0.1.cgColor } as CFArray
            guard let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: stops.map { $0.0 }) else { return }
            for fy in [0.26, 0.74] {
                c.saveGState()
                c.translateBy(x: 384 * 0.55, y: 384 * fy)
                c.scaleBy(x: 0.85, y: 1)
                c.drawRadialGradient(grad, startCenter: .zero,
                                     startRadius: 0, endCenter: .zero,
                                     endRadius: 122.88, options: [])
                c.restoreGState()
            }
        }
        poolRear = groundPlane(width: 2.9, depth: 4.4,
                               image: rearImg, additive: true)
        poolRear.position = SCNVector3(-2.95, 0.012, 0)
        poolRear.renderingOrder = -9
        scene.rootNode.addChildNode(poolRear)

        // 充电口小灯（真实充电状态回显，非原软件功能，保留）
        let dot = SCNSphere(radius: 0.035)
        let dm = SCNMaterial()
        dm.lightingModel = .constant
        dm.diffuse.contents = uiColor(0x2FBF8F)
        dot.materials = [dm]
        chargeLightNode = SCNNode(geometry: dot)
        chargeLightNode.position = SCNVector3(-1.55, 0.95, 0.93)
        chargeLightNode.isHidden = true
        scene.rootNode.addChildNode(chargeLightNode)
    }

    // MARK: 配置套用

    func apply(_ cfg: CarSceneConfig, callbacks: Callbacks) {
        config = cfg
        self.callbacks = callbacks
        garageEditMode = cfg.garageEditMode
        // 车库非编辑状态直接停用调整手势：单指转角、捏合
        // 大小、双指挪位、长按锁定、双击复位全不响应，
        // 滑动只滚页面不弄乱锁定构图；3D 页不受影响。
        let adjustEnabled = !cfg.garageFraming || cfg.garageEditMode
        for gr in view?.gestureRecognizers ?? []
        where ["wcar.pan", "wcar.pinch", "wcar.movePan",
               "wcar.longPress", "wcar.doubleTap"].contains(gr.name ?? "") {
            gr.isEnabled = adjustEnabled
        }
        if !movePanActive {
            moveCurrentOffsetX = cfg.garageOffsetX
            moveCurrentOffsetY = cfg.garageOffsetY
        }
        // 底部面板展开/收起：车模上移缩小避开面板，收起回正。
        // 只动相机注视点与等效距离，不改用户旋转/缩放状态。
        if cfg.homeFraming != homeFraming || cfg.garageFraming != garageFraming {
            homeFraming = cfg.homeFraming
            garageFraming = cfg.garageFraming
            // 共用 SCNView 串页修复：每次换页都重置相机到该页
            // 默认并清场景背景。之前进 3D 页（homeFraming 关）
            // 不重置，车库近距离相机带过去车模巨大；保存车图
            // 的黑白底也可能残留成白闪/黑底。
            // 先摆正再显示：杀掉车库开出动画残留、关隐式动画，
            // 相机/车位置一次到位，不闪不跳
            carNode.removeAllAnimations()
            shadowNode.removeAllAnimations()
            SCNTransaction.begin()
            SCNTransaction.disableActions = true
            scene.background.contents = nil
            view?.backgroundColor = .clear
            view?.isOpaque = false
            if garageFraming {
                // 开出动画（照 Yard GIF）：车从右后方远处小车
                // 慢慢开上来，放大到默认大小位置停住，约2.5秒。
                // 相机固定默认左前45°，动的是车本身+接触阴影。
                garageBgIndex = cfg.garageBgIndex == 4 ? 4 : 3
                garageFixedBg = garageBgIndex
                applyGarageDefaultView(bg: garageBgIndex)
                yawVel = 0
                panelExpanded = cfg.panelExpanded
                updateCamera()
                // 相机在车头左前(+X/-Z)，画面右方是 -X/-Z、
                // 远处是 -X/+Z；右后方远处取 -X 为主、Z 微正。
                // 旧值 (+3.6,-0.8) 符号反了，车从左边跑出来。
                let start = SCNVector3(-3.4, 0, 0.7)
                carNode.position = start
                carNode.scale = SCNVector3(0.5, 0.5, 0.5)
                shadowNode.position = SCNVector3(start.x, 0.004, start.z)
                shadowNode.scale = SCNVector3(0.5, 0.5, 0.5)
                SCNTransaction.commit() // 摆正事务结束，下面开出动画照常播
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 2.5
                SCNTransaction.animationTimingFunction =
                    CAMediaTimingFunction(controlPoints: 0.16, 0.84, 0.30, 1.0)
                carNode.position = SCNVector3(0, 0, 0)
                carNode.scale = SCNVector3(1, 1, 1)
                shadowNode.position = SCNVector3(0, 0.004, 0)
                shadowNode.scale = SCNVector3(1, 1, 1)
                SCNTransaction.commit()
            } else if homeFraming {
                yaw = 0.72; pitch = 0.24; distance = 12.4
            } else {
                yaw = Float.pi - 0.72; pitch = 0.24; distance = 11.0 // 3D页默认左前45°，车头朝左前
            }
            yawVel = 0
            panelExpanded = cfg.panelExpanded
            if !garageFraming { updateCamera() } // 车库已在动画事务里
            applyGarageLighting(garageFraming, bg: garageBgIndex)
            if !garageFraming {
                carNode.position = SCNVector3(0, 0, 0)
                carNode.scale = SCNVector3(1, 1, 1)
                shadowNode.position = SCNVector3(0, 0.004, 0)
                shadowNode.scale = SCNVector3(1, 1, 1)
            }
            shadowNode.isHidden = false
            if !garageFraming { SCNTransaction.commit() }
        }
        if garageFraming {
            let bg = cfg.garageBgIndex == 4 ? 4 : 3
            if bg != garageBgIndex || bg != garageFixedBg {
                // 切场景：换该场景默认/锁定构图，位置阴影同步
                garageBgIndex = bg
                garageFixedBg = bg
                carNode.removeAllAnimations()
                shadowNode.removeAllAnimations()
                carNode.position = SCNVector3(0, 0, 0)
                carNode.scale = SCNVector3(1, 1, 1)
                shadowNode.position = SCNVector3(0, 0.004, 0)
                shadowNode.scale = SCNVector3(1, 1, 1)
                applyGarageDefaultView(bg: bg)
                yawVel = 0
                updateCamera()
                let locked = garageLockedView(bg: bg)
                callbacks.onGarageMove(locked?.x ?? 0, locked?.y ?? 0)
                callbacks.onGarageDistance(Double(distance))
            }
            applyGarageLighting(true, bg: garageBgIndex)
        }
        if cfg.panelExpanded != panelExpanded {
            panelExpanded = cfg.panelExpanded
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.35
            SCNTransaction.animationTimingFunction =
                CAMediaTimingFunction(name: .easeInEaseOut)
            updateCamera()
            SCNTransaction.commit()
        }
        let isT5 = Prefs.isT5
        if currentIsT5 != isT5 || mats == nil {
            buildCar(isT5: isT5)
        }
        guard let mats else { return }
        applyPaint(cfg, mats: mats)
        let caliper = studioCalipers[min(max(cfg.caliperIndex, 0), 5)]
        mats.caliper.diffuse.contents = uiColor(caliper.hex)
        let wheel = studioWheels[min(max(cfg.wheelIndex, 0), 3)]
        mats.wheel.diffuse.contents = uiColor(wheel.hex)
        mats.wheel.metalness.contents = wheel.metal
        mats.wheel.roughness.contents = wheel.rough
        applyLights(cfg, mats: mats)
        // 光影环境开关：关（或五段充电光影开）时主/补光回中性白、
        // 环境反射压低，只留基础照明，不带三档光影色温
        let envKey = cfg.lightEnvOn ? cfg.lightEnvIndex : -2
        if envKey != lastLightEnv {
            lastLightEnv = envKey
            if cfg.lightEnvOn {
                applyLightEnv(StudioLightEnv(rawValue: cfg.lightEnvIndex)
                              ?? .studio)
            } else {
                mainLight.light?.color = uiColor(0xFFFFFF)
                mainLight.light?.intensity = 1500
                fillLight.light?.color = uiColor(0xDCE8FF)
                fillLight.light?.intensity = 800
                // 必须清掉灯箱环境图本体，不能只压强度：场景是
                // 缓存复用的，开过光影再关（或预热时按默认开装过）
                // 亮环境图会残留，侧面角度下轮胎/轮拱/A柱/下包围
                // 等黑件被环境反射洗成奶白发透（2026-12-25 Yard
                // 截图，图三时环境图未装上所以黑实）。清掉后关
                // 状态与历史无关，只留中性主/补光+半球光。
                scene.lightingEnvironment.contents = nil
                scene.lightingEnvironment.intensity = 0
            }
        }
        // 车库页不做镜像倒影，车底只留一点点透黑接触阴影
        chargeLightNode.isHidden = !cfg.charging
        applyParts(cfg.partsOpen)
        if cfg.clearToken != lastClearToken {
            lastClearToken = cfg.clearToken
            graffiti = []
            rebuildGraffitiNodes()
            saveGraffiti()
        }
        if cfg.resetToken != lastResetToken {
            lastResetToken = cfg.resetToken
            resetViewToLocked(force: true) // 复位按钮/进出编辑内部调用
        }
        if cfg.saveToken != lastSaveToken {
            lastSaveToken = cfg.saveToken
            saveCustomCarImage()
        }
    }

    /// 后台预解码几何进缓存，completion 回主线程
    func preloadGeometry(isT5: Bool, completion: @escaping () -> Void) {
        if geometryCache[isT5] != nil { completion(); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let geometry = CarModelData.makeGeometries(isT5: isT5)
            DispatchQueue.main.async { [weak self] in
                if let geometry, self?.geometryCache[isT5] == nil {
                    self?.geometryCache[isT5] = geometry
                }
                completion()
            }
        }
    }

    private func buildCar(isT5: Bool) {
        currentIsT5 = isT5
        carNode.childNodes.forEach { $0.removeFromParentNode() }
        doorPivots = [:]; windowNodes = [:]; trunkPivot = nil
        lastParts = nil
        let pieces: [(part: Int, geometry: SCNGeometry, classes: [Int])]?
        if let cached = geometryCache[isT5] {
            pieces = cached
        } else {
            pieces = CarModelData.makeGeometries(isT5: isT5)
            if let pieces { geometryCache[isT5] = pieces }
        }
        let materials = CarModelData.studioMaterials(isT5: isT5)
        mats = materials
        lastWrapIndex = -1
        lastPhotoVersion = -1
        guard let pieces else { return }
        let matByClass = Dictionary(uniqueKeysWithValues:
            zip(CarModelData.elementOrder, materials.all))
        // 铰链(车头 +X,左 = -Z):前门铰链 x≈0.95,后门 x≈-0.20,
        // 后备箱铰链在尾门上沿 x≈-1.88/y≈1.20。部件几何顶点是
        // 整车坐标,子节点反向偏移到铰链原点,转铰链即开合。
        let hinges: [Int: SCNVector3] = [
            1: SCNVector3(0.95, 0, -0.88), 2: SCNVector3(0.95, 0, 0.88),
            3: SCNVector3(-0.20, 0, -0.88), 4: SCNVector3(-0.20, 0, 0.88),
            9: SCNVector3(-1.88, 1.20, 0),
        ]
        for piece in pieces {
            piece.geometry.materials = piece.classes.map {
                matByClass[$0] ?? materials.paint
            }
            let node = SCNNode(geometry: piece.geometry)
            node.name = piece.part == 0 ? "body" : "part\(piece.part)"
            switch piece.part {
            case 1...4, 9:
                let hinge = hinges[piece.part] ?? SCNVector3Zero
                let pivot = SCNNode()
                pivot.position = hinge
                node.position = SCNVector3(-hinge.x, -hinge.y, -hinge.z)
                pivot.addChildNode(node)
                carNode.addChildNode(pivot)
                if piece.part == 9 { trunkPivot = pivot }
                else { doorPivots[piece.part] = pivot }
            case 5...8:
                // 车窗挂对应车门铰链下:开门时跟门走,升降单独滑
                let door = piece.part - 4
                let hinge = hinges[door] ?? SCNVector3Zero
                let slide = SCNNode()
                node.position = SCNVector3(-hinge.x, -hinge.y, -hinge.z)
                slide.addChildNode(node)
                (doorPivots[door] ?? carNode).addChildNode(slide)
                windowNodes[piece.part] = slide
            default:
                carNode.addChildNode(node)
            }
        }
    }

    /// 四门绕铰链竖轴开 36°,四窗下滑 0.40m,后备箱绕上沿抬 37°。
    private func applyParts(_ open: [Bool]) {
        guard open.count == 9, open != lastParts else { return }
        let first = lastParts == nil
        lastParts = open
        SCNTransaction.begin()
        SCNTransaction.animationDuration = first ? 0 : 0.9
        SCNTransaction.animationTimingFunction =
            CAMediaTimingFunction(name: .easeInEaseOut)
        for part in 1...4 {
            let left = part == 1 || part == 3
            doorPivots[part]?.eulerAngles.y =
                open[part - 1] ? (left ? -0.62 : 0.62) : 0
        }
        for part in 5...8 {
            windowNodes[part]?.position.y = open[part - 1] ? -0.40 : 0
        }
        trunkPivot?.eulerAngles.z = open[8] ? -0.65 : 0
        SCNTransaction.commit()
    }

    /// 车漆 preset × 膜面质感覆写，逐项照原软件 applyFinish：
    /// 标准清漆=preset 本值 envInt 1.25；超亮镜面 metal
    /// max(preset,.55) rough .09 clearcoat 1 ccRough .03 envInt 1.45；
    /// 原厂质感 metal .55 rough .36 clearcoat .22 ccRough .30
    /// envInt .75；液态电镀 metal .96 rough .07 clearcoat 1
    /// ccRough .02 envInt 1.75；彩虹变色 metal .82 rough .10
    /// clearcoat 1 ccRough .04 envInt 1.30；磨砂质感 metal
    /// min(preset,.12) rough .78 clearcoat 0 ccRough .60 envInt .28。
    /// iridescence/IOR SceneKit 无对应，省略（界面已标注近似）。
    /// 纯色 diffuse=车漆色 multiply 白；彩绘 diffuse=贴图 multiply 白。
    private func applyPaint(_ cfg: CarSceneConfig,
                            mats: CarModelData.StudioMaterials) {
        let paint = studioPaints[min(max(cfg.paintIndex, 0), 8)]
        let m = mats.paint
        var metal = paint.metal
        var rough = paint.rough
        var clearCoat = paint.clearCoat
        var clearCoatRough = paint.clearCoatRough
        var envInt: CGFloat = 1.25
        switch cfg.finishIndex {
        case 1: // 超亮镜面
            metal = max(paint.metal, 0.55); rough = 0.09
            clearCoat = 1; clearCoatRough = 0.03; envInt = 1.45
        case 2: // 原厂质感
            metal = 0.55; rough = 0.36
            clearCoat = 0.22; clearCoatRough = 0.30; envInt = 0.75
        case 3: // 液态电镀
            metal = 0.96; rough = 0.07
            clearCoat = 1; clearCoatRough = 0.02; envInt = 1.75
        case 4: // 彩虹变色（虹彩省略，见上）
            metal = 0.82; rough = 0.10
            clearCoat = 1; clearCoatRough = 0.04; envInt = 1.30
        case 5: // 磨砂质感（原软件默认档）
            metal = min(paint.metal, 0.12); rough = 0.78
            clearCoat = 0; clearCoatRough = 0.60; envInt = 0.28
        default: // 标准清漆 = preset 本值
            break
        }
        if garageFraming {
            // 车库展厅感：清漆托底出灯带反光、粗糙封顶、
            // 环境反射加强；只在车库页，3D 页膜面口径不变
            clearCoat = max(clearCoat, 0.55)
            clearCoatRough = min(clearCoatRough, 0.12)
            rough = min(rough, 0.42)
            envInt *= 1.3
        }
        m.metalness.contents = metal
        m.roughness.contents = rough
        m.clearCoat.contents = clearCoat
        m.clearCoatRoughness.contents = clearCoatRough
        m.reflective.intensity = envInt

        if cfg.wrapIndex != lastWrapIndex
            || cfg.photoVersion != lastPhotoVersion
            || cfg.wrapIndex == 0 {
            lastWrapIndex = cfg.wrapIndex
            lastPhotoVersion = cfg.photoVersion
            switch cfg.wrapIndex {
            case 1...6, WrapPattern.christmasId:
                m.diffuse.contents = WrapPattern.image(id: cfg.wrapIndex)
            case WrapPattern.photoId:
                m.diffuse.contents = PhotoWrapStore.load()
            default:
                m.diffuse.contents = uiColor(paint.hex)
            }
            m.multiply.contents = UIColor.white
        }
    }

    /// 车灯开关照原 setLights：开 前 #f5f9ff/emissive #eaf6ff×3.8，
    /// 尾 #ff1408/emissive #ff0402×.4；关 前 #050607/emissive
    /// #707070×1，尾 #4a0b0b/emissive #ff0402×.05。
    /// 光池透明度照原公式（scale=1）：前 min(1,.34+.85×时段系数)，
    /// 后 .1+.34×时段系数；关灯隐藏。
    private func applyLights(_ cfg: CarSceneConfig,
                             mats: CarModelData.StudioMaterials) {
        if cfg.lightsOn {
            mats.lightWhite.diffuse.contents = uiColor(0xF5F9FF, alpha: 0.75)
            mats.lightWhite.emission.contents = uiColor(0xEAF6FF)
            mats.lightWhite.emission.intensity = 3.8
            mats.lightRed.diffuse.contents = uiColor(0xFF1408)
            mats.lightRed.emission.contents = uiColor(0xFF0402)
            mats.lightRed.emission.intensity = 0.4
        } else {
            mats.lightWhite.diffuse.contents = uiColor(0x050607, alpha: 0.75)
            mats.lightWhite.emission.contents = uiColor(0x707070)
            mats.lightWhite.emission.intensity = 1
            mats.lightRed.diffuse.contents = uiColor(0x4A0B0B)
            mats.lightRed.emission.contents = uiColor(0xFF0402)
            mats.lightRed.emission.intensity = 0.05
        }
        let factor = poolFactor(hour: bgHour(mode: cfg.bgMode))
        poolFront.isHidden = !cfg.lightsOn
        poolRear.isHidden = !cfg.lightsOn
        poolFront.opacity = CGFloat(min(1, 0.34 + 0.85 * factor))
        poolRear.opacity = CGFloat(0.1 + 0.34 * factor)
    }

    // MARK: 控车热区（透明盒，命中沿父链找部位名）

    private func buildHotspots() {
        func box(_ name: String, _ size: SCNVector3, _ pos: SCNVector3) {
            let geo = SCNBox(width: CGFloat(size.x), height: CGFloat(size.y),
                             length: CGFloat(size.z), chamferRadius: 0)
            let m = SCNMaterial()
            m.diffuse.contents = UIColor.clear
            m.isDoubleSided = true
            geo.materials = [m]
            let node = SCNNode(geometry: geo)
            node.name = name
            node.position = pos
            node.opacity = 0.001
            scene.rootNode.addChildNode(node)
        }
        // 车头 +X：两侧车门/玻璃、车尾、车头灯
        for side: Float in [1, -1] {
            // 四门分开热区（左=-Z：1主驾/3左后，右：2副驾/4右后），
            // 点哪扇动画哪扇；前门 x -0.2~1.0，后门 x -1.1~-0.2
            box(side < 0 ? "door1" : "door2", SCNVector3(1.2, 0.75, 0.12),
                SCNVector3(0.4, 0.62, side * 0.94))
            box(side < 0 ? "door3" : "door4", SCNVector3(0.9, 0.75, 0.12),
                SCNVector3(-0.65, 0.62, side * 0.94))
            box("window", SCNVector3(1.7, 0.5, 0.12),
                SCNVector3(-0.05, 1.18, side * 0.88))
        }
        box("trunk", SCNVector3(0.3, 0.8, 1.5), SCNVector3(-2.35, 0.85, 0))
        box("headlight", SCNVector3(0.3, 0.5, 1.6), SCNVector3(2.35, 0.72, 0))
    }

    private func partAt(_ point: CGPoint) -> String? {
        guard let view else { return nil }
        let hits = view.hitTest(point, options: [
            .searchMode: SCNHitTestSearchMode.closest.rawValue,
        ])
        for hit in hits {
            var node: SCNNode? = hit.node
            while let n = node {
                if let name = n.name {
                    // 热区名直达；部件几何名 part1-9 映射到对应部位
                    let mapped: String? = switch name {
                    case "door", "window", "trunk", "headlight",
                         "door1", "door2", "door3", "door4": name
                    case "part1": "door1"
                    case "part2": "door2"
                    case "part3": "door3"
                    case "part4": "door4"
                    case "part5", "part6", "part7", "part8": "window"
                    case "part9": "trunk"
                    default: nil
                    }
                    if let mapped { return mapped }
                }
                if n.name == "body" { return nil }
                node = n.parent
            }
        }
        return nil
    }

    // MARK: 相机与手势

    private func updateCamera() {
        // 面板展开时注视点下移（车在画面里上移）+ 等效距离拉远
        // （车缩小），整车落在面板上方的空区，不被面板挡住；
        // 收起恢复原注视点/距离。底部标签栏不动。
        // 注视点固定：车库车模位置固定在画面里（SwiftUI 层
        // offset 定死），只调大小和角度，不再挪位置。
        let target = SCNVector3(0, panelExpanded ? -0.85 : 0.62, 0)
        let dist = distance * (panelExpanded ? 1.22 : 1)
        let cp = cos(pitch)
        let pos = SCNVector3(
            target.x + dist * cp * sin(yaw),
            target.y + dist * sin(pitch),
            target.z + dist * cp * cos(yaw))
        cameraNode.position = pos
        cameraNode.look(at: target, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
    }

    private func startInertia() {
        displayLink?.invalidate()
        let link = CADisplayLink(target: self,
                                 selector: #selector(inertiaTick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func inertiaTick() {
        if garageFraming, garageBgIndex == 4, !garagePanActive,
           !garageEditMode, view?.window != nil {
            // 模型展柜转台慢转：一圈约 85 秒；手指拖动时暂停，
            // 松手接着转。只动车库页，不影响 3D 页角度口径
            yaw += 0.0012
            updateCamera()
            return
        }
        guard abs(yawVel) > 0.0004 else { return }
        yaw += yawVel
        yawVel *= 0.94
        updateCamera()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        // v1.8.7：车库只有编辑模式单指才转角度，平时不调
        if garageFraming, !garageEditMode { return }
        guard let view, let config else { return }
        let point = gesture.location(in: view)
        switch gesture.state {
        case .began:
            garagePanActive = true
            panStartYaw = yaw
            panStartPitch = pitch
            panStartPoint = point
            panMoved = false
            windowSwipeFired = false
            yawVel = 0
            lastGraffitiPos = nil
            if config.mode == .draw { drawGraffiti(at: point) }
        case .changed:
            if movePanActive { return } // 双指挪车时不转角度，防跳
            let dx = Float(point.x - panStartPoint.x)
            let dy = Float(point.y - panStartPoint.y)
            if abs(dx) + abs(dy) > 6 { panMoved = true }
            if config.mode == .draw {
                drawGraffiti(at: point)
                return
            }
            // 玻璃上竖直滑动升降车窗（一次手势只触发一次）
            if !garageFraming, !windowSwipeFired, abs(dy) > 46,
               abs(dy) > abs(dx) * 1.6,
               partAt(panStartPoint) == "window" {
                windowSwipeFired = true
                // 弹窗锚点用手势起始点（实际点在玻璃上的位置），
                // 不能用滑动后的 point，否则箭头落到车门上；
                // 传全局坐标，弹窗层不再依赖布局帧换算
                callbacks.onWindowSwipe(dy > 0,
                                        panStartPoint)
                return
            }
            yaw = panStartYaw - dx * 0.008
            // 俯仰角限位：车库页默认眼平 pitch 0.07，只在眼平
            // 附近小范围动，不让拖成俯视看车顶/仰视钻车底；
            // 3D 页保留上下转但别翻过头；经典主页居中。
            // 左右旋转 yaw 不限。
            let pitchRange: ClosedRange<Float> = garageFraming
                ? -0.02...0.22
                : (homeFraming ? 0.05...0.50 : 0.02...0.60)
            pitch = min(pitchRange.upperBound,
                        max(pitchRange.lowerBound,
                            panStartPitch + dy * 0.005))
            let vel = gesture.velocity(in: view)
            // 车库调角度停在哪算哪，不带惯性甩动，方便对位置
            yawVel = garageFraming ? 0 : Float(-vel.x) * 0.008 / 60
            updateCamera()
        case .ended, .cancelled:
            garagePanActive = false
            if config.mode == .draw {
                saveGraffiti()
                callbacks.onGraffitiSaved()
            }
        default:
            break
        }
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        // v1.8.7：车库只有编辑模式捏合才调大小
        if garageFraming, !garageEditMode { return }
        switch gesture.state {
        case .began:
            pinchStartDistance = distance
        case .changed:
            let lo: Float = garageFraming ? 5.5 : 2.6
            let hi: Float = garageFraming ? 15 : 16
            distance = min(hi, max(lo,
                                   pinchStartDistance / Float(gesture.scale)))
            updateCamera()
            if garageFraming {
                callbacks.onGarageDistance(Double(distance))
            }
        default:
            break
        }
    }

    /// 双指拖动挪车模位置（只在车库页）：偏移在 SwiftUI 层，
    /// 车模和页面阴影一起动；这里只报总偏移量回去。
    /// 位移用窗口坐标 translation：车模视图本身被 offset
    /// 挪着走，若用视图内 location 算，坐标系跟着车动，
    /// 会反馈跳变；窗口坐标不随车动，拖动连续跟手。
    @objc private func handleMovePan(_ gesture: UIPanGestureRecognizer) {
        guard garageFraming, garageEditMode else { return }
        switch gesture.state {
        case .began:
            movePanActive = true
            garagePanActive = true
            moveStartOffsetX = moveCurrentOffsetX
            moveStartOffsetY = moveCurrentOffsetY
            yawVel = 0
            gesture.setTranslation(.zero, in: nil)
        case .changed:
            let t = gesture.translation(in: nil)
            let x = min(140, max(-140,
                        moveStartOffsetX + Double(t.x)))
            let y = min(110, max(-90,
                        moveStartOffsetY + Double(t.y)))
            moveCurrentOffsetX = x
            moveCurrentOffsetY = y
            callbacks.onGarageMove(x, y)
        case .ended, .cancelled, .failed:
            movePanActive = false
            garagePanActive = false
        default:
            break
        }
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let view, config?.mode == .viewControl else { return }
        let point = gesture.location(in: view)
        if let part = partAt(point) {
            // 传全局坐标给弹窗锚点（partAt 仍用视图坐标做命中）
            callbacks.onPartTap(part, point)
        }
    }

    /// 长按锁定当前场景的大小/位置/角度，每场景分别记。
    /// 之后进车库页、切到这个场景、点复位/双击都按锁定显示；
    /// 再调再长按一次就覆盖这个场景的锁定。
    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard garageFraming, garageEditMode,
              gesture.state == .began else { return }
        let bg = garageBgIndex
        let d = UserDefaults.standard
        let prefix = "garage.lock.v3.\(bg)."
        d.set(Double(yaw), forKey: prefix + "yaw")
        d.set(Double(pitch), forKey: prefix + "pitch")
        d.set(Double(distance), forKey: prefix + "distance")
        d.set(moveCurrentOffsetX, forKey: prefix + "x")
        d.set(moveCurrentOffsetY, forKey: prefix + "y")
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        callbacks.onGarageViewLocked()
    }

    /// 某场景锁定值（没锁过返回 nil，走 176 默认构图）
    private func garageLockedView(bg: Int)
        -> (yaw: Float, pitch: Float, distance: Float,
            x: Double, y: Double)? {
        let bgN = bg == 4 ? 4 : 3 // 玻璃展柜老锁定不丢
        let d = UserDefaults.standard
        let prefix = "garage.lock.v3.\(bgN)."
        guard d.object(forKey: prefix + "distance") != nil else { return nil }
        return (Float(d.double(forKey: prefix + "yaw")),
                Float(d.double(forKey: prefix + "pitch")),
                Float(d.double(forKey: prefix + "distance")),
                d.double(forKey: prefix + "x"),
                d.double(forKey: prefix + "y"))
    }

    /// 车库默认构图回退 v1.5.176（177 竖向大车头太丑作废）；
    /// 该场景长按锁过就用锁定值。进车库页、切背景、点复位、
    /// 双击都走这里。位置偏移在 ContentView 层同步锁定值。
    private func applyGarageDefaultView(bg: Int) {
        if bg == 4 {
            // 模型展柜：车停放大圆地台，略远整车落在台面内
            yaw = Float.pi - 0.55; pitch = 0.18; distance = 13.0
        } else {
            // 玻璃展柜（完整玻璃盒）：略缩小，左后轮不压线
            yaw = Float.pi - 0.40; pitch = 0.14; distance = 10.6
        }
        if let locked = garageLockedView(bg: bg) {
            yaw = locked.yaw; pitch = locked.pitch
            distance = locked.distance
        }
    }

    @objc private func handleDoubleTap() {
        resetViewToLocked(force: false)
    }

    private func resetViewToLocked(force: Bool) {
        // 车库双击复位也算调整：非编辑状态不响应，
        // 只有内部复位（force）放行
        if garageFraming, !garageEditMode, !force { return }
        if garageFraming {
            let bg = garageBgIndex
            applyGarageDefaultView(bg: bg)
            // 双击回锁定/默认样子，位置和阴影大小一起同步回去
            let locked = garageLockedView(bg: bg)
            callbacks.onGarageMove(locked?.x ?? 0, locked?.y ?? 0)
            callbacks.onGarageDistance(Double(distance))
        } else {
            yaw = homeFraming ? 0.72 : Float.pi - 0.72
            pitch = 0.24
            distance = homeFraming ? 12.4 : 11.0
        }
        yawVel = 0
        updateCamera()
    }

    // MARK: 涂鸦

    private var graffitiURL: URL? {
        FileManager.default.urls(for: .documentDirectory,
                                 in: .userDomainMask).first?
            .appendingPathComponent("car-graffiti3d.json")
    }

    private func loadGraffiti() {
        guard let graffitiURL,
              let data = try? Data(contentsOf: graffitiURL),
              let points = try? JSONDecoder().decode(
                  [GraffitiPoint3D].self, from: data)
        else { return }
        graffiti = points
    }

    private func saveGraffiti() {
        guard let graffitiURL,
              let data = try? JSONEncoder().encode(graffiti)
        else { return }
        try? data.write(to: graffitiURL)
    }

    private func drawGraffiti(at point: CGPoint) {
        guard let view, let config, graffiti.count < 4000 else { return }
        let hits = view.hitTest(point, options: [
            .searchMode: SCNHitTestSearchMode.closest.rawValue,
        ])
        guard let hit = hits.first(where: { $0.node.name == "body" })
        else { return }
        let pos = hit.worldCoordinates
        if let last = lastGraffitiPos {
            let dx = pos.x - last.x, dy = pos.y - last.y, dz = pos.z - last.z
            if dx * dx + dy * dy + dz * dz < 0.045 * 0.045 { return }
        }
        lastGraffitiPos = pos
        let n = hit.worldNormal
        let point3d = GraffitiPoint3D(
            x: pos.x, y: pos.y, z: pos.z, nx: n.x, ny: n.y, nz: n.z,
            color: config.brushIndex,
            radius: Float(config.brushSize) * 0.006,
            sticker: config.sticker)
        graffiti.append(point3d)
        addGraffitiNode(point3d)
    }

    private func rebuildGraffitiNodes() {
        graffitiNode.childNodes.forEach { $0.removeFromParentNode() }
        for point in graffiti { addGraffitiNode(point) }
    }

    private func addGraffitiNode(_ point: GraffitiPoint3D) {
        let node: SCNNode
        if let sticker = point.sticker {
            let plane = SCNPlane(width: 0.22, height: 0.22)
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = stickerImage(sticker)
            m.isDoubleSided = true
            plane.materials = [m]
            node = SCNNode(geometry: plane)
        } else {
            let sphere = SCNSphere(radius: CGFloat(point.radius))
            let m = SCNMaterial()
            m.lightingModel = .constant
            let idx = min(max(point.color, 0), brushColors.count - 1)
            m.diffuse.contents = uiColor(brushColors[idx].hex)
            sphere.materials = [m]
            node = SCNNode(geometry: sphere)
            node.scale = SCNVector3(1, 1, 0.35)
        }
        node.position = SCNVector3(point.x + point.nx * 0.012,
                                   point.y + point.ny * 0.012,
                                   point.z + point.nz * 0.012)
        node.look(at: SCNVector3(point.x + point.nx,
                                 point.y + point.ny,
                                 point.z + point.nz))
        graffitiNode.addChildNode(node)
    }

    private func stickerImage(_ text: String) -> UIImage {
        let size = CGSize(width: 128, height: 128)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 96),
                .foregroundColor: UIColor.white,
            ]
            let s = text as NSString
            let rect = s.boundingRect(
                with: size, options: .usesLineFragmentOrigin,
                attributes: attrs, context: nil)
            s.draw(at: CGPoint(x: (size.width - rect.width) / 2,
                               y: (size.height - rect.height) / 2),
                   withAttributes: attrs)
        }
    }

    // MARK: 保存为我的车图（黑白双底差分抠透明）

    private func saveCustomCarImage() {
        guard let view else { return }
        let savedYaw = yaw, savedPitch = pitch, savedDistance = distance
        // 与主页默认图一致的左前 45°：相机在车头左前方，
        // 车头朝画面左侧、露出左侧车身（yaw 取 π-0.72 镜像侧）。
        // 快照是竖屏画幅，横向视野窄：距离太近整车横向投影
        // 超出快照宽度，车头车尾在快照里就被裁掉（主页等比
        // 适配不裁切，裁的是快照本身，旧存图车尾被裁即此因）。
        // 拉远到 14.5 整车完整入画且左右留边，抠图后再放大
        // 填画布不丢完整性；alphaCutout 另加贴边校验兜底。
        yaw = .pi - 0.72; pitch = 0.30; distance = 14.5
        updateCamera()
        shadowNode.isHidden = true
        poolFront.isHidden = true
        poolRear.isHidden = true
        chargeLightNode.isHidden = true
        let isT5 = Prefs.isT5
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // 快照只渲染场景，view.backgroundColor 不进快照（视图
            // 不透明=false 时两张都是透明底，差分算出整幅不透明
            // 黑图）。底色必须设到 scene.background 才进快照。
            self.scene.background.contents = UIColor.black
            let onBlack = view.snapshot()
            self.scene.background.contents = UIColor.white
            let onWhite = view.snapshot()
            self.scene.background.contents = nil
            self.shadowNode.isHidden = false
            self.scene.background.contents = nil
            self.chargeLightNode.isHidden = !(self.config?.charging ?? false)
            if let cfg = self.config, let mats = self.mats {
                self.applyLights(cfg, mats: mats)
            }
            self.yaw = savedYaw
            self.pitch = savedPitch
            self.distance = savedDistance
            self.updateCamera()
            let cut = self.alphaCutout(onBlack: onBlack, onWhite: onWhite)
            // 横向透明画布与主页默认图同为 660x350 比例（2 倍图），
            // 主页与小组件同图等比适配不拉伸；彩绘/涂鸦随场景快照保留
            let framed = cut.map { self.landscapeCanvas($0) }
            let ok = framed.map { CustomCarImage.save($0, isT5: isT5) } ?? false
            if ok {
                WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
            }
            self.callbacks.onCustomImageSaved(ok)
        }
    }

    /// 抠好的车身居中放进 1320x700 横向透明画布（主页默认图
    /// 660x350 的 2 倍），车身占宽约 86%、上下左右都留边距，
    /// 主页/小组件显示时车头车尾不贴边不被裁
    private func landscapeCanvas(_ car: UIImage) -> UIImage {
        let canvas = CGSize(width: 1320, height: 700)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format)
            .image { _ in
                let maxW = canvas.width * 0.86
                let maxH = canvas.height * 0.84
                let scale = min(maxW / car.size.width,
                                maxH / car.size.height)
                let w = car.size.width * scale
                let h = car.size.height * scale
                car.draw(in: CGRect(x: (canvas.width - w) / 2,
                                    y: (canvas.height - h) / 2,
                                    width: w, height: h))
            }
    }

    private func alphaCutout(onBlack: UIImage,
                             onWhite: UIImage) -> UIImage? {
        guard let blackCG = onBlack.cgImage, let whiteCG = onWhite.cgImage
        else { return nil }
        let w = blackCG.width, h = blackCG.height
        guard w == whiteCG.width, h == whiteCG.height, w > 0 else { return nil }
        func pixels(_ cg: CGImage) -> [UInt8]? {
            var buf = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(
                data: &buf, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return buf
        }
        guard let bp = pixels(blackCG), let wp = pixels(whiteCG)
        else { return nil }
        var out = [UInt8](repeating: 0, count: w * h * 4)
        var minX = w, minY = h, maxX = 0, maxY = 0, opaqueCount = 0
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                // alpha = 1 - (白底-黑底)/255（逐通道取最大差）
                let d = max(Int(wp[i]) - Int(bp[i]),
                            Int(wp[i + 1]) - Int(bp[i + 1]),
                            Int(wp[i + 2]) - Int(bp[i + 2]))
                let alpha = max(0, min(255, 255 - d))
                if alpha > 8 {
                    opaqueCount += 1
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
                if alpha > 0 {
                    out[i] = UInt8(min(255, Int(bp[i]) * 255 / alpha))
                    out[i + 1] = UInt8(min(255, Int(bp[i + 1]) * 255 / alpha))
                    out[i + 2] = UInt8(min(255, Int(bp[i + 2]) * 255 / alpha))
                    out[i + 3] = UInt8(alpha)
                }
            }
        }
        // 抠图失效兜底：不透明像素占满整幅说明双底没生效，
        // 宁可保存失败提示重试，也不把整张黑图存成车图
        // 车身贴到快照左右边缘说明整车没入画、车头/车尾已被
        // 裁掉：宁可保存失败提示重试，也不存一张裁尾车图
        guard minX > 2, maxX < w - 3,
              opaqueCount < w * h * 85 / 100,
              maxX > minX, maxY > minY,
              let ctx = CGContext(
                  data: &out, width: w, height: h, bitsPerComponent: 8,
                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = ctx.makeImage()
        else { return nil }
        let margin = 12
        let crop = CGRect(x: max(0, minX - margin), y: max(0, minY - margin),
                          width: min(w, maxX + margin) - max(0, minX - margin),
                          height: min(h, maxY + margin) - max(0, minY - margin))
        guard let cropped = cg.cropping(to: crop) else { return nil }
        return UIImage(cgImage: cropped)
    }
}
