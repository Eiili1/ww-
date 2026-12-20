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
    case viewControl, draw, adjustPhoto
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
    switch hour {
    case 5..<7.5: return 1
    case 7.5..<12: return 0.34
    case 12..<15.5: return 0.14
    case 15.5..<18: return 0.22
    case 18..<20.5: return 0.7
    default: return hour >= 20.5 ? 0.85 : 1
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
                        "星空", "火焰", "极光波纹", "相册图片"]
    static let photoId = 7

    static func image(id: Int) -> UIImage? {
        guard id >= 1 && id <= 6 else { return nil }
        if let cached = cache[id] { return cached }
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
    @Environment(\.dismiss) private var dismiss
    @AppStorage("car3d.paint.v4") private var paintIndex = 4
    @AppStorage("car3d.finish.v1") private var finishIndex = 5
    @AppStorage("car3d.caliper.v2") private var caliperIndex = 0
    @AppStorage("car3d.wheel.v2") private var wheelIndex = 1
    @AppStorage("car3d.lightEnv.v2") private var lightEnvIndex = 0
    @AppStorage("car3d.lights.v1") private var lightsOn = true
    @AppStorage("car3d.bgMode.v1") private var bgMode = 0
    @AppStorage("car3d.wrap.v1") private var wrapIndex = 0
    @State private var customizeTab = 0 // 0车漆 1卡钳轮毂 2光影 3彩绘
    @State private var panelExpanded = false // 底部面板默认收起，只留页签行
    @State private var photoImage: UIImage?
    @State private var photoVersion = 0
    @AppStorage("car3d.photoX.v1") private var photoX = -0.1
    @AppStorage("car3d.photoY.v1") private var photoY = 0.72
    @AppStorage("car3d.photoScale.v1") private var photoScale = 1.0
    @State private var showPhotoPicker = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var mode: Car3DMode = .viewControl
    @State private var saveToken = 0
    @State private var customNote = ""
    @State private var customExists = false
    @State private var confirm: ConfirmKind?
    @State private var confirmPoint: CGPoint = .zero
    @State private var sceneGlobalFrame: CGRect = .zero
    @State private var brushIndex = 0
    @State private var brushSize: Double = 8
    @State private var sticker: String?
    @State private var graffitiNote = ""
    @State private var clearToken = 0

    enum ConfirmKind: Identifiable {
        case lockToggle, window(Bool), trunk
        var id: String {
            switch self {
            case .lockToggle: return "lock"
            case .window(let o): return o ? "winOpen" : "winClose"
            case .trunk: return "trunk"
            }
        }
    }

    private var car: CarState? { state.car }
    private var dark: Bool { bgIsDark(mode: bgMode) }
    private var ink: Color {
        dark ? .white.opacity(0.92) : Color(red: 0.07, green: 0.10, blue: 0.13)
    }
    private var subInk: Color {
        dark ? .white.opacity(0.68)
             : Color(red: 0.07, green: 0.10, blue: 0.13).opacity(0.62)
    }

    var body: some View {
        ZStack {
            StudioBackgroundView(mode: bgMode)
            CarSceneView(config: sceneConfig,
                         onPartTap: { handlePartTap($0, at: $1) },
                         onWindowSwipe: { open, pt in
                             confirmPoint = pt; confirm = .window(open)
                         },
                         onGraffitiSaved: { graffitiNote = "涂鸦已保存" },
                         onPhotoTransform: { x, y, sc in
                             photoX = x; photoY = y; photoScale = sc
                         },
                         onCustomImageSaved: { ok in
                             customExists = CustomCarImage.exists(isT5: Prefs.isT5)
                             customNote = ok
                                 ? "已保存为我的车图，主页和小组件已换上"
                                 : "保存失败，再试一次"
                         })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .background {
                    GeometryReader { geo in
                        Color.clear
                            .onAppear {
                                sceneGlobalFrame = geo.frame(in: .global)
                            }
                            .onChange(of: geo.frame(in: .global)) { _, f in
                                sceneGlobalFrame = f
                            }
                    }
                }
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
        .statusBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden(true)
        .onAppear {
            state.immersive3D = true
            customExists = CustomCarImage.exists(isT5: Prefs.isT5)
            if photoImage == nil { photoImage = PhotoWrapStore.load() }
            if wrapIndex == WrapPattern.photoId && photoImage == nil {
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
        .onDisappear { state.immersive3D = false }
        .overlay {
            GeometryReader { geo in
                // confirmPoint 是 SCNView 坐标（全屏含安全区），弹窗层
                // 在安全区内、原点下移了一个安全区高度，直接用会让
                // 箭头低一截落到车门。统一换算到全局坐标再减弹窗层
                // 原点，箭头尖正对实际点击处。
                let origin = geo.frame(in: .global).origin
                Color.clear
                    .frame(width: 1, height: 1)
                    .position(
                        x: sceneGlobalFrame.minX + confirmPoint.x - origin.x,
                        y: sceneGlobalFrame.minY + confirmPoint.y - origin.y)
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

    private var sceneConfig: CarSceneConfig {
        CarSceneConfig(paintIndex: paintIndex, finishIndex: finishIndex,
                       caliperIndex: caliperIndex, wheelIndex: wheelIndex,
                       lightEnvIndex: lightEnvIndex, lightsOn: lightsOn,
                       bgMode: bgMode, wrapIndex: wrapIndex,
                       photoVersion: photoVersion, photoX: photoX, photoY: photoY,
                       photoScale: photoScale, mode: mode,
                       brushIndex: brushIndex, brushSize: brushSize,
                       sticker: sticker, locked: car?.locked ?? true,
                       charging: car?.charging ?? false,
                       clearToken: clearToken, saveToken: saveToken)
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
            if car?.windowOpen == true { chip("车窗开着", icon: "wind") }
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
        VStack(alignment: .leading, spacing: 12) {
            customizeTabs
                if panelExpanded {
                    switch customizeTab {
                    case 1: caliperWheelControls
                    case 2: lightControls
                    case 3:
                        wrapRow
                        graffitiToggle
                        if mode == .draw { brushControls }
                        customImageControls
                    default: paintControls
                    }
                    if mode != .draw {
                        Text("拖动旋转 · 点车门锁/解锁 · 点玻璃升降车窗 · 点车尾开后备箱")
                            .font(.caption2).foregroundColor(subInk)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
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
            ForEach(Array(["车漆", "卡钳·轮毂", "光影", "彩绘"].enumerated()),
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
            Text("光影环境").font(.caption).foregroundColor(subInk)
            capsuleRow(StudioLightEnv.allCases, selected: lightEnvIndex,
                       name: { $0.name }) { lightEnvIndex = $0.id }
            Text("背景时段（自动按当前时间渐变）")
                .font(.caption).foregroundColor(subInk)
            capsuleRow(bgModeNames.enumerated().map {
                           StudioFinish(id: $0.offset, name: $0.element)
                       },
                       selected: bgMode, name: { $0.name }) {
                bgMode = $0.id
            }
        }
    }

    private var wrapRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("彩绘（贴合车身曲面）").font(.caption).foregroundColor(subInk)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(0..<WrapPattern.names.count, id: \.self) { i in
                        Button {
                            if i == WrapPattern.photoId {
                                showPhotoPicker = true
                            } else {
                                wrapIndex = i
                            }
                        } label: {
                            VStack(spacing: 5) {
                                wrapThumb(i)
                                    .frame(width: 52, height: 38)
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
            photoAdjustControls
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

    @ViewBuilder
    private var photoAdjustControls: some View {
        if wrapIndex == WrapPattern.photoId {
            HStack(spacing: 10) {
                Button {
                    mode = mode == .adjustPhoto ? .viewControl : .adjustPhoto
                } label: {
                    Text(mode == .adjustPhoto ? "完成调整" : "拖动调整位置")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(mode == .adjustPhoto ? .white : ink)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(mode == .adjustPhoto ? Theme.mint : ink.opacity(0.10),
                                    in: Capsule())
                }
                Button { showPhotoPicker = true } label: {
                    Text("换图").font(.caption.weight(.semibold))
                        .foregroundColor(ink)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(ink.opacity(0.10), in: Capsule())
                }
                Spacer()
            }
            HStack(spacing: 8) {
                Text("大小").font(.caption2).foregroundColor(subInk)
                Slider(value: $photoScale, in: 0.4...1.8)
                Button {
                    photoX = -0.1; photoY = 0.72; photoScale = 1.0
                } label: {
                    Text("复位").font(.caption2.weight(.semibold))
                        .foregroundColor(subInk)
                }
            }
            Text(mode == .adjustPhoto
                 ? "在车身上拖动移动整图，双指捏合缩放"
                 : "整图贴在车身侧面，不再按 UV 碎片平铺")
                .font(.caption2).foregroundColor(subInk)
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

    private func handlePartTap(_ part: String, at point: CGPoint) {
        confirmPoint = point
        switch part {
        case "door": confirm = .lockToggle
        case "window": confirm = .window(!(car?.windowOpen ?? false))
        case "trunk": confirm = .trunk
        case "headlight":
            state.statusText = "车灯没有远程开关接口，右上角按钮只开关模型车灯"
        default: break
        }
    }

    private var confirmTitle: String {
        switch confirm {
        case .lockToggle:
            if state.lockStateStale { return "车辆状态待确认，点按锁定" }
            return (car?.locked ?? true) ? "解锁车辆？" : "锁定车辆？"
        case .window(let open): return open ? "打开车窗？" : "关闭车窗？"
        case .trunk: return "打开后备箱？"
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
            HStack(spacing: 10) {
                Button("取消") { confirm = nil }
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
        .padding(16)
        .presentationCompactAdaptation(.popover)
    }

    private func runConfirm() {
        guard let confirm else { return }
        self.confirm = nil
        Task {
            switch confirm {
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

// MARK: - 场景

struct CarSceneConfig {
    var paintIndex: Int
    var finishIndex: Int
    var caliperIndex: Int
    var wheelIndex: Int
    var lightEnvIndex: Int
    var lightsOn: Bool
    var bgMode: Int
    var wrapIndex: Int
    var photoVersion: Int
    var photoX: Double = -0.1
    var photoY: Double = 0.72
    var photoScale: Double = 1.0
    var mode: Car3DMode
    var brushIndex: Int
    var brushSize: Double
    var sticker: String?
    var locked: Bool
    var charging: Bool
    var clearToken: Int
    var saveToken: Int
}

struct CarSceneView: UIViewRepresentable {
    var config: CarSceneConfig
    var onPartTap: (String, CGPoint) -> Void
    var onWindowSwipe: (Bool, CGPoint) -> Void
    var onGraffitiSaved: () -> Void
    var onPhotoTransform: (Double, Double, Double) -> Void = { _, _, _ in }
    var onCustomImageSaved: (Bool) -> Void = { _ in }

    func makeCoordinator() -> CarSceneCoordinator {
        CarSceneCache.obtain().coordinator
    }

    func makeUIView(context: Context) -> SCNView {
        let cached = CarSceneCache.obtain()
        cached.coordinator.attach(view: cached.view,
                                  clearToken: config.clearToken,
                                  saveToken: config.saveToken)
        cached.coordinator.apply(config, callbacks: callbacks)
        return cached.view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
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
            onPhotoTransform: onPhotoTransform,
            onCustomImageSaved: onCustomImageSaved)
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
            lightsOn: d.object(forKey: "car3d.lights.v1") as? Bool ?? true,
            bgMode: d.object(forKey: "car3d.bgMode.v1") as? Int ?? 0,
            wrapIndex: d.object(forKey: "car3d.wrap.v1") as? Int ?? 0,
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
        var onPhotoTransform: (Double, Double, Double) -> Void = { _, _, _ in }
        var onCustomImageSaved: (Bool) -> Void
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
    private var geometryCache: [Bool: SCNGeometry] = [:]
    private var currentIsT5: Bool?
    private var mainLight = SCNNode()
    private var fillLight = SCNNode()
    private var ambientLight = SCNNode()
    private var shadowNode = SCNNode()
    private var poolFront = SCNNode()
    private var poolRear = SCNNode()
    private var chargeLightNode = SCNNode()
    private var graffitiNode = SCNNode()
    private var photoDecals: [SCNNode] = []
    private var photoDecalVersion = -1
    private var photoDecalKey = ""
    private var panStartPhotoX: Double = 0
    private var panStartPhotoY: Double = 0
    private var pinchStartPhotoScale: Double = 1
    private var config: CarSceneConfig?
    private var callbacks = Callbacks.none
    private var lastClearToken = 0
    private var lastSaveToken = 0
    private var lastPhotoVersion = -1
    private var lastWrapIndex = -1
    private var lastLightEnv = -1
    private var graffiti: [GraffitiPoint3D] = []
    private var lastGraffitiPos: SCNVector3?

    // 相机：竖屏 fov50，默认距离按车长占屏宽 92% 反算约 11m
    private var yaw: Float = 0.52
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

    func setup(view: SCNView) {
        self.view = view
        scene.background.contents = nil
        let camera = SCNCamera()
        camera.fieldOfView = 50
        camera.projectionDirection = .vertical
        camera.zNear = 0.1
        camera.zFar = 120
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)
        scene.rootNode.addChildNode(carNode)
        buildLights()
        buildGround()
        buildHotspots()
        scene.rootNode.addChildNode(graffitiNode)
        buildPhotoDecals()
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
        startInertia()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // 拖动旋转与双指缩放可同时进行；点按仍等双击失败
        let names: Set<String?> = ["wcar.pan", "wcar.pinch"]
        return names.contains(gestureRecognizer.name) && names.contains(other.name)
    }

    func detach(view: SCNView) {
        yawVel = 0
        displayLink?.invalidate()
        displayLink = nil
    }

    // MARK: 灯光（原软件 §6：半球光+主/辅方向光+灯箱环境图）

    private func buildLights() {
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = uiColor(0xDCE8FF)
        ambient.intensity = 340
        ambientLight.light = ambient
        scene.rootNode.addChildNode(ambientLight)

        let main = SCNLight()
        main.type = .directional
        main.intensity = 2000
        mainLight.light = main
        mainLight.position = SCNVector3(-5.5, 8.5, -5)
        mainLight.look(at: SCNVector3(0, 0.6, 0))
        scene.rootNode.addChildNode(mainLight)

        let fill = SCNLight()
        fill.type = .directional
        fill.intensity = 1200
        fillLight.light = fill
        fillLight.position = SCNVector3(6, 4.5, 6)
        fillLight.look(at: SCNVector3(0, 0.6, 0))
        scene.rootNode.addChildNode(fillLight)
    }

    private func applyLightEnv(_ env: StudioLightEnv) {
        // 主/辅光色强（§6 联动表，Three.js 强度×1000 换 SceneKit）
        switch env {
        case .studio:
            mainLight.light?.color = uiColor(0xFFFFFF)
            mainLight.light?.intensity = 2000
            fillLight.light?.color = uiColor(0x98CEFF)
            fillLight.light?.intensity = 1200
            scene.lightingEnvironment.intensity = 1.15
        case .sunset:
            mainLight.light?.color = uiColor(0xFFB46B)
            mainLight.light?.intensity = 2300
            fillLight.light?.color = uiColor(0x88A8FF)
            fillLight.light?.intensity = 1100
            scene.lightingEnvironment.intensity = 1.15
        case .cyber:
            mainLight.light?.color = uiColor(0xB8E6FF)
            mainLight.light?.intensity = 1700
            fillLight.light?.color = uiColor(0xFF33AA)
            fillLight.light?.intensity = 1600
            scene.lightingEnvironment.intensity = 1.25
        }
        scene.lightingEnvironment.contents = envImage(env)
    }

    /// 程序化灯箱环境图（等距柱状投影）：深底+横向亮带，
    /// 车漆长条高光的来源（原软件 PMREM 灯箱的等价复刻）
    private func envImage(_ env: StudioLightEnv) -> UIImage {
        let size = CGSize(width: 1024, height: 512)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            let base: UInt32
            let bars: [(CGFloat, CGFloat, CGFloat, CGFloat, UInt32, CGFloat)]
            switch env {
            case .studio:
                base = 0x0B0E16
                bars = [(0, 40, 1024, 46, 0xFFFFFF, 1),
                        (0, 110, 1024, 26, 0xE8F0FF, 0.85),
                        (60, 210, 360, 30, 0xD8E6FF, 0.8),
                        (610, 210, 360, 30, 0xFFE9D6, 0.75),
                        (0, 330, 1024, 18, 0xDBE4FF, 0.45)]
            case .sunset:
                base = 0x1A101B
                bars = [(0, 30, 1024, 90, 0x7288FF, 0.7),
                        (40, 190, 430, 44, 0xFF9A3D, 1),
                        (300, 250, 430, 34, 0xFFB46B, 0.9),
                        (640, 210, 360, 36, 0x9B6BFF, 0.7)]
            case .cyber:
                base = 0x050611
                bars = [(0, 46, 1024, 30, 0xDCEAFF, 0.85),
                        (30, 200, 400, 40, 0x00F1FF, 1),
                        (600, 200, 400, 40, 0xFF2EA6, 0.95),
                        (250, 320, 520, 24, 0x3B82FF, 0.8)]
            }
            uiColor(base).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            for b in bars {
                uiColor(b.4).withAlphaComponent(b.5).setFill()
                c.fill(CGRect(x: b.0, y: b.1, width: b.2, height: b.3))
            }
        }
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
        // 接触阴影椭圆：原 3.9×6.6（长轴沿车身），竖屏横向放大到 4.4
        let shadowImg = radialImage(stops: [
            (0, UIColor.black.withAlphaComponent(0.85)),
            (0.45, UIColor.black.withAlphaComponent(0.42)),
            (1, .clear),
        ])
        shadowNode = groundPlane(width: 6.6, depth: 4.4,
                                 image: shadowImg, additive: false)
        shadowNode.position = SCNVector3(0, 0.004, 0)
        shadowNode.opacity = 0.82
        scene.rootNode.addChildNode(shadowNode)

        // 前车灯：左右两束放散型扇形光束，近灯亮、远端渐隐（非整片光池）
        let beamImg = UIGraphicsImageRenderer(
            size: CGSize(width: 512, height: 256)).image { ctx in
            let c = ctx.cgContext
            c.translateBy(x: 256, y: 128)
            c.scaleBy(x: 1, y: 0.42)
            c.translateBy(x: -256, y: -128)
            let colors = [UIColor(red: 1, green: 0.99, blue: 0.96,
                                  alpha: 0.42).cgColor,
                          UIColor(red: 0.85, green: 0.90, blue: 1,
                                  alpha: 0.14).cgColor,
                          UIColor.clear.cgColor] as CFArray
            if let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors, locations: [0, 0.45, 1]) {
                c.drawRadialGradient(grad,
                    startCenter: CGPoint(x: 150, y: 128), startRadius: 0,
                    endCenter: CGPoint(x: 150, y: 128), endRadius: 380,
                    options: [])
            }
            // 近端渐隐遮罩：贴图左端（靠车头一侧）透明度归零，
            // 向前约 1/4 处才升满，光束像从车头下漫出来，
            // 不在前唇下方留一道突兀的白边
            c.setBlendMode(.destinationIn)
            let maskColors = [UIColor.clear.cgColor,
                              UIColor.black.cgColor,
                              UIColor.black.cgColor] as CFArray
            if let mask = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: maskColors, locations: [0, 0.26, 1]) {
                c.drawLinearGradient(mask,
                    start: CGPoint(x: 0, y: 128),
                    end: CGPoint(x: 512, y: 128), options: [])
            }
        }
        poolFront = SCNNode()
        for side in [-1.0, 1.0] {
            let beam = groundPlane(width: 7.8, depth: 1.7,
                                   image: beamImg, additive: true)
            // 起点后移：平面近端藏进车头下方（车头约 x=2.41，
            // 平面跨 x=1.6…9.4），配合近端渐隐衔接前唇
            beam.position = SCNVector3(5.5, 0.012, Float(side * 0.85))
            beam.eulerAngles.y = Float(-side * 0.13)
            poolFront.addChildNode(beam)
        }
        scene.rootNode.addChildNode(poolFront)

        let rearImg = radialImage(stops: [
            (0, UIColor(red: 1, green: 0.15, blue: 0.1, alpha: 0.36)),
            (1, .clear),
        ], twin: true)
        // 横向贴合车尾：车宽方向（depth）铺开、车长方向收短
        poolRear = groundPlane(width: 2.2, depth: 3.2,
                               image: rearImg, additive: true)
        poolRear.position = SCNVector3(-3.0, 0.012, 0)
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
        if cfg.lightEnvIndex != lastLightEnv {
            lastLightEnv = cfg.lightEnvIndex
            applyLightEnv(StudioLightEnv(rawValue: cfg.lightEnvIndex)
                          ?? .studio)
        }
        chargeLightNode.isHidden = !cfg.charging
        if cfg.clearToken != lastClearToken {
            lastClearToken = cfg.clearToken
            graffiti = []
            rebuildGraffitiNodes()
            saveGraffiti()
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
            let geometry = CarModelData.makeGeometry(isT5: isT5)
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
        let geometry: SCNGeometry?
        if let cached = geometryCache[isT5] {
            geometry = cached
        } else {
            geometry = CarModelData.makeGeometry(isT5: isT5)
            if let geometry { geometryCache[isT5] = geometry }
        }
        let materials = CarModelData.studioMaterials()
        mats = materials
        lastWrapIndex = -1
        lastPhotoVersion = -1
        guard let geometry else { return }
        geometry.materials = materials.all
        let node = SCNNode(geometry: geometry)
        node.name = "body"
        carNode.addChildNode(node)
    }

    /// 车漆 preset × 膜面质感覆写（§4/§5）+ 彩绘 UV 贴图
    private func applyPaint(_ cfg: CarSceneConfig,
                            mats: CarModelData.StudioMaterials) {
        let paint = studioPaints[min(max(cfg.paintIndex, 0), 8)]
        let m = mats.paint
        var metal = paint.metal
        var rough = paint.rough
        var clearCoat = paint.clearCoat
        var clearCoatRough = paint.clearCoatRough
        var env: CGFloat = 1.25
        switch cfg.finishIndex {
        case 1: // 超亮镜面
            metal = max(metal, 0.55); rough = 0.09
            clearCoat = 1; clearCoatRough = 0.03; env = 1.45
        case 2: // 原厂质感
            metal = 0.55; rough = 0.36
            clearCoat = 0.22; clearCoatRough = 0.30; env = 0.75
        case 3: // 液态电镀
            metal = 0.96; rough = 0.07
            clearCoat = 1; clearCoatRough = 0.02; env = 1.75
        case 4: // 彩虹变色（无虹彩，近似）
            metal = 0.82; rough = 0.10
            clearCoat = 1; clearCoatRough = 0.04; env = 1.30
        case 5: // 磨砂质感（原软件默认档）
            metal = min(metal, 0.12); rough = 0.78
            clearCoat = 0; clearCoatRough = 0.60; env = 0.28
        default: // 标准清漆
            break
        }
        m.metalness.contents = metal
        m.roughness.contents = rough
        m.clearCoat.contents = clearCoat
        m.clearCoatRoughness.contents = clearCoatRough
        // 同 CarModelData.pbr：无材质级 lightingEnvironment，
        // 膜面 env 以 reflective.intensity 近似，场景级强度在 applyLightEnv。
        m.reflective.intensity = env

        if cfg.wrapIndex != lastWrapIndex
            || cfg.photoVersion != lastPhotoVersion {
            lastWrapIndex = cfg.wrapIndex
            lastPhotoVersion = cfg.photoVersion
            switch cfg.wrapIndex {
            case 1...6:
                m.diffuse.contents = WrapPattern.image(id: cfg.wrapIndex)
            case WrapPattern.photoId:
                // 自选图整图贴侧面（贴片），不再走 UV 碎片平铺
                m.diffuse.contents = uiColor(paint.hex)
            default:
                m.diffuse.contents = uiColor(paint.hex)
            }
        } else if cfg.wrapIndex == 0 {
            m.diffuse.contents = uiColor(paint.hex)
        }
        updatePhotoDecals(cfg)
    }

    /// 自选图投影贴合：固定贴合车身侧面轮廓的弯曲网格，
    /// 图片在轮廓内移动/缩放，不再是悬空方块平面。
    private func buildPhotoDecals() {
        for side: Float in [1, -1] {
            let geo = Self.sideDecalGeometry(side: side)
            let mat = SCNMaterial()
            mat.lightingModel = .physicallyBased
            mat.roughness.contents = 0.42
            mat.metalness.contents = 0.0
            mat.isDoubleSided = true
            mat.diffuse.wrapS = .clamp
            mat.diffuse.wrapT = .clamp
            geo.materials = [mat]
            let node = SCNNode(geometry: geo)
            node.name = "photoDecal"
            node.isHidden = true
            node.renderingOrder = 2
            scene.rootNode.addChildNode(node)
            photoDecals.append(node)
        }
    }

    /// 侧面网格：x 车长、y 车高，z 按车身曲面收分（腰线/裙边/两端内收），
    /// 贴在车漆外 1.2cm，避免悬空与穿模。
    private static func sideDecalGeometry(side: Float) -> SCNGeometry {
        let nx = 40, ny = 18
        let x0: Float = -2.42, x1: Float = 2.42
        let y0: Float = 0.16, y1: Float = 1.34
        var pos: [SCNVector3] = []
        var nor: [SCNVector3] = []
        var uv: [CGPoint] = []
        for j in 0...ny {
            let v = Float(j) / Float(ny)
            let y = y0 + (y1 - y0) * v
            for i in 0...nx {
                let u = Float(i) / Float(nx)
                let x = x0 + (x1 - x0) * u
                // 车身半宽轮廓：中段最宽，腰线以上与裙边以下内收，
                // 车头车尾两端再内收，贴合曲面
                let heightProfile: Float
                if y < 0.30 { heightProfile = 0.84 + (y - 0.16) / 0.14 * 0.07 }
                else if y < 0.78 { heightProfile = 0.91 + (y - 0.30) / 0.48 * 0.045 }
                else if y < 1.04 { heightProfile = 0.955 - (y - 0.78) / 0.26 * 0.10 }
                else { heightProfile = 0.855 - (y - 1.04) / 0.30 * 0.16 }
                let endTaper = min(1, max(0.55, (2.42 - abs(x)) / 0.85))
                let z = side * (heightProfile * (0.72 + 0.28 * endTaper) + 0.012)
                pos.append(SCNVector3(x, y, z))
                nor.append(SCNVector3(0, 0, side))
                // 另一侧镜像 UV，保证从该侧看图不反
                uv.append(CGPoint(x: CGFloat(side > 0 ? u : 1 - u),
                                  y: CGFloat(1 - v)))
            }
        }
        var idx: [Int32] = []
        for j in 0..<ny {
            for i in 0..<nx {
                let a = Int32(j * (nx + 1) + i)
                let b = a + 1
                let c = a + Int32(nx + 1)
                let d = c + 1
                if side > 0 { idx += [a, c, b, b, c, d] }
                else { idx += [a, b, c, b, d, c] }
            }
        }
        let sources = [
            SCNGeometrySource(vertices: pos),
            SCNGeometrySource(normals: nor),
            SCNGeometrySource(textureCoordinates: uv),
        ]
        let element = SCNGeometryElement(indices: idx, primitiveType: .triangles)
        return SCNGeometry(sources: sources, elements: [element])
    }

    /// 把自选图按车身侧面轮廓裁剪合成透明贴图：
    /// 画布对应 x∈[-2.42,2.42]、y∈[0.16,1.34]，
    /// 只保留下车身（腰线以下、避开轮拱）内的图，其余透明，
    /// 图外露出原车漆，不再有方形边框悬在车外。
    private static func clippedPhotoTexture(_ img: UIImage,
                                            centerX: Double, centerY: Double,
                                            scale: Double,
                                            isT5: Bool) -> UIImage? {
        let W: CGFloat = 1452, H: CGFloat = 354 // 4.84m × 1.18m，300px/m
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: W, height: H),
                                               format: fmt)
        // 米 → 画布像素（y 向上为正，画布 y 向下）
        func px(_ x: Double) -> CGFloat { CGFloat((x + 2.42) / 4.84) * W }
        func py(_ y: Double) -> CGFloat { CGFloat((1.34 - y) / 1.18) * H }
        return renderer.image { ctx in
            let cg = ctx.cgContext
            // 车身侧面轮廓（下车身）：腰线、车头车尾、裙边、双轮拱
            let belt: Double = isT5 ? 1.10 : 1.04
            let path = CGMutablePath()
            path.move(to: CGPoint(x: px(2.38), y: py(0.42)))
            path.addQuadCurve(to: CGPoint(x: px(2.30), y: py(0.76)),
                              control: CGPoint(x: px(2.42), y: py(0.62)))
            path.addQuadCurve(to: CGPoint(x: px(1.55), y: py(belt - 0.06)),
                              control: CGPoint(x: px(2.05), y: py(0.94)))
            path.addLine(to: CGPoint(x: px(-1.70), y: py(belt)))
            path.addQuadCurve(to: CGPoint(x: px(-2.36), y: py(0.78)),
                              control: CGPoint(x: px(-2.18), y: py(belt - 0.02)))
            path.addQuadCurve(to: CGPoint(x: px(-2.40), y: py(0.44)),
                              control: CGPoint(x: px(-2.42), y: py(0.60)))
            path.addLine(to: CGPoint(x: px(-2.22), y: py(0.30)))
            // 后轮拱（轮心 x≈-1.55，半径 0.40）
            path.addLine(to: CGPoint(x: px(-1.95), y: py(0.30)))
            path.addArc(center: CGPoint(x: px(-1.55), y: py(0.30)),
                        radius: px(-1.15) - px(-1.55),
                        startAngle: .pi, endAngle: 0, clockwise: true)
            path.addLine(to: CGPoint(x: px(1.12), y: py(0.28)))
            // 前轮拱（轮心 x≈1.52，半径 0.40）
            path.addArc(center: CGPoint(x: px(1.52), y: py(0.30)),
                        radius: px(1.92) - px(1.52),
                        startAngle: .pi, endAngle: 0, clockwise: true)
            path.addLine(to: CGPoint(x: px(2.24), y: py(0.30)))
            path.closeSubpath()
            cg.addPath(path)
            cg.clip()
            // 整图等比放进 2.7×0.95m 框内（contain），拖动改中心、捏合改大小
            let aspect = img.size.width / max(1, img.size.height)
            var wM = 2.7 * scale
            var hM = wM / Double(aspect)
            if hM > 0.95 * scale {
                hM = 0.95 * scale
                wM = hM * Double(aspect)
            }
            let rect = CGRect(x: px(centerX - wM / 2), y: py(centerY + hM / 2),
                              width: px(centerX + wM / 2) - px(centerX - wM / 2),
                              height: py(centerY - hM / 2) - py(centerY + hM / 2))
            img.draw(in: rect)
        }
    }

    private func updatePhotoDecals(_ cfg: CarSceneConfig) {
        let show = cfg.wrapIndex == WrapPattern.photoId
        for node in photoDecals { node.isHidden = !show }
        guard show, let img = PhotoWrapStore.load() else { return }
        let key = "\(cfg.photoVersion)|\(Prefs.isT5)|"
            + String(format: "%.3f|%.3f|%.3f",
                     cfg.photoX, cfg.photoY, cfg.photoScale)
        guard key != photoDecalKey else { return }
        photoDecalKey = key
        photoDecalVersion = cfg.photoVersion
        guard let tex = Self.clippedPhotoTexture(
            img, centerX: cfg.photoX, centerY: cfg.photoY,
            scale: cfg.photoScale, isT5: Prefs.isT5) else { return }
        for node in photoDecals {
            node.geometry?.materials.first?.diffuse.contents = tex
        }
    }

    /// 车灯开关（§8 材质发光 + §10 光池时段透明度）
    private func applyLights(_ cfg: CarSceneConfig,
                             mats: CarModelData.StudioMaterials) {
        if cfg.lightsOn {
            mats.lightWhite.diffuse.contents = uiColor(0xF5F9FF, alpha: 0.75)
            mats.lightWhite.emission.contents = uiColor(0xEAF6FF)
            mats.lightWhite.emission.intensity = 3.8
            mats.lightRed.diffuse.contents = uiColor(0xFF1408)
            mats.lightRed.emission.contents = uiColor(0xFF1408)
            mats.lightRed.emission.intensity = 0.4
        } else {
            mats.lightWhite.diffuse.contents = uiColor(0x050607)
            mats.lightWhite.emission.contents = uiColor(0x707070)
            mats.lightWhite.emission.intensity = 1
            mats.lightRed.diffuse.contents = uiColor(0x4A0B0B)
            mats.lightRed.emission.contents = uiColor(0x4A0B0B)
            mats.lightRed.emission.intensity = 0.05
        }
        let factor = poolFactor(hour: bgHour(mode: cfg.bgMode))
        poolFront.isHidden = !cfg.lightsOn
        poolRear.isHidden = !cfg.lightsOn
        poolFront.opacity = CGFloat(0.16 + 0.42 * factor)
        poolRear.opacity = CGFloat(0.05 + 0.17 * factor)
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
            box("door", SCNVector3(1.9, 0.75, 0.12),
                SCNVector3(0.05, 0.62, side * 0.94))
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
                if let name = n.name,
                   ["door", "window", "trunk", "headlight"].contains(name) {
                    return name
                }
                if n.name == "body" { return nil }
                node = n.parent
            }
        }
        return nil
    }

    // MARK: 相机与手势

    private func updateCamera() {
        let target = SCNVector3(0, 0.62, 0)
        let cp = cos(pitch)
        let pos = SCNVector3(
            target.x + distance * cp * sin(yaw),
            target.y + distance * sin(pitch),
            target.z + distance * cp * cos(yaw))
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
        guard abs(yawVel) > 0.0004 else { return }
        yaw += yawVel
        yawVel *= 0.94
        updateCamera()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let view, let config else { return }
        let point = gesture.location(in: view)
        switch gesture.state {
        case .began:
            panStartYaw = yaw
            panStartPitch = pitch
            panStartPoint = point
            panMoved = false
            windowSwipeFired = false
            yawVel = 0
            lastGraffitiPos = nil
            panStartPhotoX = config.photoX
            panStartPhotoY = config.photoY
            if config.mode == .draw { drawGraffiti(at: point) }
        case .changed:
            let dx = Float(point.x - panStartPoint.x)
            let dy = Float(point.y - panStartPoint.y)
            if abs(dx) + abs(dy) > 6 { panMoved = true }
            if config.mode == .draw {
                drawGraffiti(at: point)
                return
            }
            if config.mode == .adjustPhoto {
                let nx = min(1.4, max(-1.6, panStartPhotoX + Double(dx) * 0.005))
                let ny = min(1.15, max(0.3, panStartPhotoY - Double(dy) * 0.005))
                callbacks.onPhotoTransform(nx, ny, config.photoScale)
                return
            }
            // 玻璃上竖直滑动升降车窗（一次手势只触发一次）
            if !windowSwipeFired, abs(dy) > 46, abs(dy) > abs(dx) * 1.6,
               partAt(panStartPoint) == "window" {
                windowSwipeFired = true
                // 弹窗锚点用手势起始点（实际点在玻璃上的位置），
                // 不能用滑动后的 point，否则箭头落到车门上
                callbacks.onWindowSwipe(dy > 0, panStartPoint)
                return
            }
            yaw = panStartYaw - dx * 0.008
            pitch = min(0.85, max(0.05, panStartPitch + dy * 0.005))
            let vel = gesture.velocity(in: view)
            yawVel = Float(-vel.x) * 0.008 / 60
            updateCamera()
        case .ended, .cancelled:
            if config.mode == .draw {
                saveGraffiti()
                callbacks.onGraffitiSaved()
            }
        default:
            break
        }
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            pinchStartDistance = distance
            pinchStartPhotoScale = config?.photoScale ?? 1
        case .changed:
            if config?.mode == .adjustPhoto, let config {
                let sc = min(1.8, max(0.4,
                                       pinchStartPhotoScale * Double(gesture.scale)))
                callbacks.onPhotoTransform(config.photoX, config.photoY, sc)
                return
            }
            distance = min(16, max(2.6,
                                   pinchStartDistance / Float(gesture.scale)))
            updateCamera()
        default:
            break
        }
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let view, config?.mode == .viewControl else { return }
        let point = gesture.location(in: view)
        if let part = partAt(point) {
            callbacks.onPartTap(part, point)
        }
    }

    @objc private func handleDoubleTap() {
        yaw = 0.52
        pitch = 0.24
        distance = 11.0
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
        // 快照是竖屏画幅，横向视野窄：距离 9.2 时整车横向投影
        // 超出快照宽度，车头车尾在快照里就被裁掉（主页等比
        // 适配不裁切，裁的是快照本身）。拉远到 12.6 整车完整
        // 入画且左右留边，抠图后再放大填画布不丢完整性。
        yaw = .pi - 0.72; pitch = 0.30; distance = 12.6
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
        guard opaqueCount < w * h * 85 / 100,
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
