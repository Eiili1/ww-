import AppIntents
import WidgetKit
import SwiftUI

/// 桌面小组件（iOS 17 交互式），三种尺寸布局：
/// 小：电量/续航/进度条 + 四钮；中：参考图式（大电量+闪电续航、进度条、
/// 右侧自绘车图、驻车/更新时间、位置、底部五钮）；大：中版 + 状态行。
/// 外观三种（长按小组件 → 编辑小组件切换）：
/// 智能 = 跟随系统深浅色；透明 = 无底色融入壁纸；深色 = 恒定深藏青。
/// 数据与 token 走 App Group 共享区；读不到时提示打开 App 同步。

enum WidgetAppearance: String, AppEnum {
    case smart
    case transparent
    case dark

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "外观"
    static var caseDisplayRepresentations: [WidgetAppearance: DisplayRepresentation] = [
        .smart: "智能（深浅色跟随系统）",
        .transparent: "透明",
        .dark: "深色",
    ]
}

struct WCarWidgetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "W控车小组件"
    static var description = IntentDescription("选择小组件外观：智能跟随系统深浅色、透明、或恒定深色")

    @Parameter(title: "外观", default: .smart)
    var appearance: WidgetAppearance

    init() { appearance = .smart }
}

struct Entry: TimelineEntry {
    let date: Date
    let snap: CarSnapshot
    let appearance: WidgetAppearance
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(),
              snap: CarSnapshot(soc: 92, rangeKm: 410, odoKm: 77655,
                                locked: true, acOn: false, windowOpen: false,
                                charging: false, speedKmh: 0,
                                address: "车辆位置", modelName: "阿尔法S5",
                                ready: true, updatedAt: Date()),
              appearance: .smart)
    }
    func snapshot(for configuration: WCarWidgetConfigIntent,
                  in context: Context) async -> Entry {
        Entry(date: Date(), snap: CarSnapshot.load(),
              appearance: configuration.appearance)
    }
    func timeline(for configuration: WCarWidgetConfigIntent,
                  in context: Context) async -> Timeline<Entry> {
        let entry = Entry(date: Date(), snap: CarSnapshot.load(),
                          appearance: configuration.appearance)
        // 系统预算内约 30 分钟请求刷新一次；数据由 App 刷新时写入共享区并主动 reload，
        // 小组件控车后也会立即 reload 显示结果
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        return Timeline(entries: [entry], policy: .after(next))
    }
}

// MARK: - 配色（智能跟随系统 / 透明 / 恒定深色）

private struct Palette {
    var ink: Color        // 主文字
    var ink2: Color       // 次文字
    var track: Color      // 进度条底
    var buttonBg: Color   // 按钮底
    var carBody: Color
    var carGlass: Color
    var shadow: Bool      // 透明模式文字加阴影保证壁纸上可读

    static func resolve(_ appearance: WidgetAppearance, scheme: ColorScheme) -> Palette {
        switch appearance {
        case .smart:
            return Palette(ink: .primary, ink2: .secondary,
                           track: Color.primary.opacity(0.12),
                           buttonBg: Color.primary.opacity(0.07),
                           carBody: scheme == .dark
                               ? Color(red: 0.62, green: 0.66, blue: 0.72)
                               : Color(red: 0.42, green: 0.46, blue: 0.52),
                           carGlass: scheme == .dark
                               ? Color(red: 0.16, green: 0.20, blue: 0.26)
                               : Color(red: 0.20, green: 0.26, blue: 0.34),
                           shadow: false)
        case .transparent:
            // 无底色：文字用白色+阴影，多数壁纸上可读
            return Palette(ink: .white, ink2: Color.white.opacity(0.85),
                           track: Color.white.opacity(0.35),
                           buttonBg: Color.white.opacity(0.18),
                           carBody: Color(red: 0.78, green: 0.81, blue: 0.86),
                           carGlass: Color(red: 0.18, green: 0.22, blue: 0.28),
                           shadow: true)
        case .dark:
            return Palette(ink: .white, ink2: Color.white.opacity(0.65),
                           track: Color.white.opacity(0.16),
                           buttonBg: Color.white.opacity(0.10),
                           carBody: Color(red: 0.66, green: 0.70, blue: 0.76),
                           carGlass: Color(red: 0.14, green: 0.18, blue: 0.24),
                           shadow: false)
        }
    }
}

// MARK: - 自绘侧面车图（代码几何，不用任何外部素材）

private struct CarSideView: View {
    var bodyColor: Color
    var glassColor: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            // 设计坐标系 200x72，按实际尺寸等比缩放
            let s = min(w / 200, h / 72)
            let ox = (w - 200 * s) / 2, oy = (h - 72 * s) / 2
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + x * s, y: oy + y * s)
            }
            ZStack {
                // 地面阴影
                Ellipse()
                    .fill(Color.black.opacity(0.18))
                    .frame(width: 182 * s, height: 9 * s)
                    .position(p(100, 66))
                // 车身轮廓（流线轿跑，车头朝左）
                Path { path in
                    path.move(to: p(10, 54))
                    path.addCurve(to: p(26, 40), control1: p(8, 46), control2: p(14, 41))
                    path.addCurve(to: p(62, 33), control1: p(40, 36), control2: p(52, 34))
                    path.addCurve(to: p(92, 17), control1: p(74, 24), control2: p(82, 18))
                    path.addCurve(to: p(126, 15), control1: p(102, 13), control2: p(114, 14))
                    path.addCurve(to: p(168, 34), control1: p(142, 18), control2: p(156, 27))
                    path.addCurve(to: p(190, 40), control1: p(178, 37), control2: p(186, 38))
                    path.addCurve(to: p(192, 54), control1: p(194, 45), control2: p(194, 50))
                    path.addLine(to: p(175, 56))
                    // 后轮拱（贝塞尔拱起，避开轮胎）
                    path.addCurve(to: p(141, 56), control1: p(172, 40), control2: p(144, 40))
                    path.addLine(to: p(65, 56))
                    // 前轮拱
                    path.addCurve(to: p(31, 56), control1: p(62, 40), control2: p(34, 40))
                    path.addLine(to: p(12, 56))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [bodyColor.opacity(0.75), bodyColor],
                                     startPoint: .top, endPoint: .bottom))
                // 玻璃座舱
                Path { path in
                    path.move(to: p(68, 32))
                    path.addCurve(to: p(94, 19), control1: p(78, 24), control2: p(86, 20))
                    path.addCurve(to: p(122, 18), control1: p(102, 16), control2: p(112, 17))
                    path.addCurve(to: p(152, 32), control1: p(134, 21), control2: p(144, 27))
                    path.closeSubpath()
                }
                .fill(glassColor)
                // B 柱
                Path { path in
                    path.move(to: p(110, 18)); path.addLine(to: p(110, 32))
                }
                .stroke(bodyColor, lineWidth: 3 * s)
                // 车门线 + 把手
                Path { path in
                    path.move(to: p(84, 34)); path.addLine(to: p(84, 54))
                    path.move(to: p(128, 34)); path.addLine(to: p(128, 54))
                }
                .stroke(Color.black.opacity(0.18), lineWidth: 1.2 * s)
                Capsule().fill(Color.black.opacity(0.35))
                    .frame(width: 10 * s, height: 2.4 * s).position(p(102, 38))
                Capsule().fill(Color.black.opacity(0.35))
                    .frame(width: 10 * s, height: 2.4 * s).position(p(120, 38))
                // 日行灯带 + 贯穿尾灯
                Capsule().fill(Color(red: 0.75, green: 0.95, blue: 0.88))
                    .frame(width: 16 * s, height: 3 * s)
                    .rotationEffect(.degrees(-8)).position(p(20, 44))
                Capsule().fill(Color(red: 0.92, green: 0.30, blue: 0.28))
                    .frame(width: 13 * s, height: 3 * s).position(p(186, 43))
                // 车轮
                wheel(center: p(48, 56), r: 15 * s)
                wheel(center: p(158, 56), r: 15 * s)
            }
        }
    }

    private func wheel(center: CGPoint, r: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color(red: 0.10, green: 0.10, blue: 0.11))
                .frame(width: r * 2, height: r * 2)
            Circle().fill(Color(red: 0.72, green: 0.74, blue: 0.78))
                .frame(width: r * 1.15, height: r * 1.15)
            ForEach(0..<5, id: \.self) { i in
                Capsule().fill(Color(red: 0.25, green: 0.26, blue: 0.28))
                    .frame(width: r * 0.22, height: r * 1.0)
                    .rotationEffect(.degrees(Double(i) * 72))
            }
            Circle().fill(Color(red: 0.25, green: 0.26, blue: 0.28))
                .frame(width: r * 0.34, height: r * 0.34)
        }
        .position(center)
    }
}

// MARK: - 小组件视图

struct WCarWidgetView: View {
    var entry: Entry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    private let mint = Color(red: 0.122, green: 0.659, blue: 0.482)   // #1FA87B
    private let boltBlue = Color(red: 0.16, green: 0.48, blue: 0.95)
    private let red = Color(red: 0.91, green: 0.42, blue: 0.38)

    private var snap: CarSnapshot { entry.snap }
    private var ready: Bool { snap.ready == true }
    private var pal: Palette { Palette.resolve(entry.appearance, scheme: scheme) }

    var body: some View {
        Group {
            switch family {
            case .systemSmall: smallLayout
            case .systemLarge: largeLayout
            default: mediumLayout
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .shadow(color: pal.shadow ? Color.black.opacity(0.45) : .clear,
                radius: pal.shadow ? 3 : 0, y: 1)
        .containerBackground(for: .widget) { background }
    }

    @ViewBuilder
    private var background: some View {
        switch entry.appearance {
        case .smart: Color(.systemBackground)   // 智能深浅色跟随系统
        case .transparent: Color.clear          // 透明模式融入壁纸
        case .dark: Color(red: 0.07, green: 0.10, blue: 0.16)
        }
    }

    // MARK: 三种尺寸布局

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 6) {
            socLine(size: 34)
            progressBar
            statusLine
            Spacer(minLength: 0)
            if ready { buttonRow(includeOpen: false) } else { syncHint }
        }
    }

    private var mediumLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    socLine(size: 34)
                    progressBar.frame(width: 150)
                    statusLine
                }
                Spacer(minLength: 0)
                CarSideView(bodyColor: pal.carBody, glassColor: pal.carGlass)
                    .frame(width: 122, height: 46)
            }
            addressLine
            if ready { buttonRow(includeOpen: true) } else { syncHint }
            actionLine
        }
    }

    private var largeLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(snap.modelName ?? "W控车")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(pal.ink)
                    socLine(size: 48)
                    progressBar.frame(width: 170)
                    statusLine
                }
                Spacer(minLength: 0)
                CarSideView(bodyColor: pal.carBody, glassColor: pal.carGlass)
                    .frame(width: 150, height: 62)
            }
            addressLine
            HStack(spacing: 14) {
                chip(icon: snap.locked == true ? "lock.fill" : "lock.open.fill",
                     text: snap.locked == true ? "已锁车" : "未锁车",
                     active: snap.locked == true)
                chip(icon: "snowflake",
                     text: snap.acOn == true ? "空调开" : "空调关",
                     active: snap.acOn == true)
                chip(icon: "square.grid.2x2",
                     text: snap.windowOpen == true ? "车窗开" : "车窗关",
                     active: snap.windowOpen == true)
                chip(icon: "gauge.with.needle",
                     text: snap.odoKm.map { "\(Int($0.rounded())) km" } ?? "-- km",
                     active: false)
            }
            Spacer(minLength: 0)
            if ready { buttonRow(includeOpen: true) } else { syncHint }
            actionLine
        }
    }

    // MARK: 零件

    private func socLine(size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(snap.soc.map { "\(Int($0.rounded()))%" } ?? "--%")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .foregroundColor(pal.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
            Image(systemName: snap.charging == true ? "bolt.fill" : "bolt")
                .font(.system(size: size * 0.5, weight: .bold))
                .foregroundColor(snap.charging == true ? mint : boltBlue)
            Text(snap.rangeKm.map { "\(Int($0.rounded())) km" } ?? "-- km")
                .font(.system(size: size * 0.48, weight: .medium, design: .rounded))
                .foregroundColor(pal.ink2)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(pal.track)
                Capsule()
                    .fill((snap.soc ?? 0) <= 20 ? red : mint)
                    .frame(width: geo.size.width * CGFloat(min(max(snap.soc ?? 0, 0), 100)) / 100)
            }
        }
        .frame(height: 6)
    }

    private var statusText: String {
        if snap.charging == true { return "充电中" }
        if let v = snap.speedKmh, v > 1 { return "行驶中 \(Int(v.rounded())) km/h" }
        return "已驻车"
    }

    private var statusLine: some View {
        HStack(spacing: 5) {
            Text(statusText)
                .font(.caption.weight(.medium))
                .foregroundColor(pal.ink2)
            if let t = snap.updatedAt {
                Text("更新于 \(t, style: .time)")
                    .font(.caption)
                    .foregroundColor(pal.ink2)
                Image(systemName: "arrow.clockwise")
                    .font(.caption2)
                    .foregroundColor(pal.ink2)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }

    private var addressLine: some View {
        HStack(spacing: 4) {
            Image(systemName: "mappin.and.ellipse")
                .font(.caption)
            Text(snap.address?.isEmpty == false ? snap.address! : "位置未知，打开 App 刷新")
                .font(.caption)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundColor(pal.ink2)
    }

    private func chip(icon: String, text: String, active: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.caption2.weight(.semibold))
            Text(text).font(.caption.weight(.medium))
        }
        .foregroundColor(active ? mint : pal.ink2)
        .lineLimit(1).minimumScaleFactor(0.8)
    }

    @ViewBuilder
    private var actionLine: some View {
        if let action = snap.lastAction, let at = snap.lastActionAt,
           Date().timeIntervalSince(at) < 3600 {
            Text(action)
                .font(.caption2)
                .foregroundColor(action.contains("成功") ? mint : red)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var syncHint: some View {
        Text(snap.soc == nil
             ? "还没同步到数据：打开 W控车 → 更多 → 桌面小组件，看同步状态；同步后删掉本小组件重新添加"
             : "数据已同步但登录态未同步：打开 W控车刷新一次车况")
            .font(.caption)
            .foregroundColor(pal.ink2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 底部一排图标按钮：锁车切换 / 空调 / 车窗 / 寻车 / 打开 App
    private func buttonRow(includeOpen: Bool) -> some View {
        HStack(spacing: family == .systemSmall ? 6 : 10) {
            iconButton(icon: snap.locked == true ? "lock.fill" : "lock.open.fill",
                       active: snap.locked == true,
                       intent: LockCarIntent(lock: snap.locked != true))
            iconButton(icon: "snowflake",
                       active: snap.acOn == true,
                       intent: AcCarIntent(on: snap.acOn != true))
            iconButton(icon: "square.grid.2x2",
                       active: snap.windowOpen == true,
                       intent: WindowCarIntent(open: snap.windowOpen != true))
            iconButton(icon: "speaker.wave.2.fill",
                       active: false,
                       intent: FindCarIntent())
            if includeOpen {
                Link(destination: URL(string: "wcar://open")!) {
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 19, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .foregroundColor(pal.ink)
                }
            }
        }
    }

    private func iconButton<I: AppIntent>(icon: String, active: Bool, intent: I) -> some View {
        Button(intent: intent) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(active ? mint.opacity(0.18) : pal.buttonBg)
                .foregroundColor(active ? mint : pal.ink)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

@main
struct WCarWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WCarWidget",
                               intent: WCarWidgetConfigIntent.self,
                               provider: Provider()) { entry in
            WCarWidgetView(entry: entry)
        }
        .configurationDisplayName("W控车")
        .description("电量、续航、位置，桌面直接锁车/空调/车窗/寻车。长按可切换智能/透明/深色外观")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
