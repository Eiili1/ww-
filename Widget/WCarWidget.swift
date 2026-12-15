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

    // 2024 款阿尔法 S5 侧面：长 4820 / 高 1480 / 轴距 2900，
    // 设计坐标 260x80，车头朝左，前轴 x=51、后轴 x=207（轴距占比 0.60），
    // 低趴车头、大溜背一线到尾、银色窗框、隐藏把手、绿色卡钳。
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let s = min(w / 260, h / 80)
            let ox = (w - 260 * s) / 2, oy = (h - 80 * s) / 2
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + x * s, y: oy + y * s)
            }
            ZStack {
                Ellipse()
                    .fill(Color.black.opacity(0.16))
                    .frame(width: 238 * s, height: 8 * s)
                    .position(p(130, 73))
                // 车身轮廓
                Path { path in
                    path.move(to: p(7, 58))
                    path.addCurve(to: p(16, 47), control1: p(6, 52), control2: p(10, 48))
                    path.addCurve(to: p(52, 40), control1: p(28, 42), control2: p(40, 40.5))
                    path.addCurve(to: p(96, 35), control1: p(68, 37), control2: p(82, 35.5))
                    // 前风挡大斜度上扬至车顶
                    path.addCurve(to: p(140, 13), control1: p(112, 27), control2: p(124, 16))
                    path.addCurve(to: p(172, 15), control1: p(150, 11.5), control2: p(162, 12.5))
                    // 大溜背一线滑到鸭尾
                    path.addCurve(to: p(246, 40), control1: p(202, 20), control2: p(228, 32))
                    path.addCurve(to: p(253, 50), control1: p(251, 43), control2: p(253, 46))
                    path.addCurve(to: p(250, 61), control1: p(253, 56), control2: p(252, 60))
                    path.addLine(to: p(230, 63))
                    path.addCurve(to: p(184, 63), control1: p(226, 42), control2: p(188, 42))
                    path.addLine(to: p(74, 63))
                    path.addCurve(to: p(28, 63), control1: p(70, 42), control2: p(32, 42))
                    path.addLine(to: p(10, 62))
                    path.closeSubpath()
                }
                .fill(LinearGradient(
                    stops: [.init(color: bodyColor.opacity(0.72), location: 0),
                            .init(color: bodyColor, location: 0.45),
                            .init(color: bodyColor.opacity(0.82), location: 1)],
                    startPoint: .top, endPoint: .bottom))
                // 玻璃座舱（全玻璃溜背 + 黑色悬浮车顶）
                Path { path in
                    path.move(to: p(104, 34))
                    path.addCurve(to: p(141, 16), control1: p(118, 25), control2: p(129, 18))
                    path.addCurve(to: p(170, 17.5), control1: p(151, 14.5), control2: p(161, 15.5))
                    path.addCurve(to: p(222, 36), control1: p(192, 22), control2: p(208, 29))
                    path.addCurve(to: p(196, 36.5), control1: p(210, 37), control2: p(200, 37))
                    path.addLine(to: p(112, 35.5))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [glassColor.opacity(0.85), glassColor],
                                     startPoint: .top, endPoint: .bottom))
                // B 柱 + 银色窗框下沿
                Path { path in
                    path.move(to: p(158, 16)); path.addLine(to: p(156, 36))
                }
                .stroke(bodyColor.opacity(0.9), lineWidth: 3.2 * s)
                Path { path in
                    path.move(to: p(102, 35.5))
                    path.addCurve(to: p(224, 37), control1: p(150, 37.5), control2: p(190, 37.5))
                }
                .stroke(Color.white.opacity(0.55), lineWidth: 1.4 * s)
                // 腰线 + 门缝 + 隐藏把手
                Path { path in
                    path.move(to: p(30, 47))
                    path.addCurve(to: p(238, 44), control1: p(110, 43), control2: p(180, 42))
                }
                .stroke(Color.white.opacity(0.28), lineWidth: 1.3 * s)
                Path { path in
                    path.move(to: p(118, 38)); path.addLine(to: p(116, 61))
                    path.move(to: p(168, 38)); path.addLine(to: p(168, 61))
                }
                .stroke(Color.black.opacity(0.16), lineWidth: 1.1 * s)
                Capsule().fill(Color.black.opacity(0.30))
                    .frame(width: 11 * s, height: 2.2 * s).position(p(140, 42))
                Capsule().fill(Color.black.opacity(0.30))
                    .frame(width: 11 * s, height: 2.2 * s).position(p(190, 42))
                // 回旋镖日行灯 + 分段尾灯 + 鸭尾
                Capsule().fill(Color(red: 0.82, green: 0.95, blue: 1.0))
                    .frame(width: 20 * s, height: 3 * s)
                    .rotationEffect(.degrees(-10)).position(p(20, 48))
                Capsule().fill(Color(red: 0.90, green: 0.22, blue: 0.20))
                    .frame(width: 15 * s, height: 3.2 * s)
                    .rotationEffect(.degrees(6)).position(p(245, 47))
                Path { path in
                    path.move(to: p(232, 39)); path.addLine(to: p(252, 42))
                }
                .stroke(bodyColor.opacity(0.9), lineWidth: 2.6 * s)
                wheel(center: p(51, 63), r: 17.5 * s)
                wheel(center: p(207, 63), r: 17.5 * s)
            }
        }
    }

    private func wheel(center: CGPoint, r: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color(red: 0.09, green: 0.09, blue: 0.10))
                .frame(width: r * 2, height: r * 2)
            Circle().stroke(Color(red: 0.30, green: 0.31, blue: 0.33),
                            lineWidth: r * 0.10)
                .frame(width: r * 1.86, height: r * 1.86)
            // 刹车盘 + 荧光绿卡钳
            Circle().fill(Color(red: 0.62, green: 0.63, blue: 0.65))
                .frame(width: r * 0.92, height: r * 0.92)
            Capsule().fill(Color(red: 0.45, green: 0.85, blue: 0.25))
                .frame(width: r * 0.30, height: r * 0.62)
                .offset(x: -r * 0.34)
            // 双五辐
            ForEach(0..<5, id: \.self) { i in
                ForEach([-5.0, 5.0], id: \.self) { off in
                    Capsule().fill(Color(red: 0.78, green: 0.80, blue: 0.83))
                        .frame(width: r * 0.16, height: r * 1.18)
                        .offset(y: -r * 0.28)
                        .rotationEffect(.degrees(Double(i) * 72 + off))
                }
            }
            Circle().fill(Color(red: 0.22, green: 0.23, blue: 0.25))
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
            socLine(size: 36)
            progressBar
            statusLine
            Spacer(minLength: 0)
            if ready { buttonRow(includeOpen: false) } else { syncHint }
        }
    }

    private var mediumLayout: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 6) {
                    socLine(size: 37)
                    progressBar.frame(width: 148)
                    statusLine
                }
                Spacer(minLength: 0)
                CarSideView(bodyColor: pal.carBody, glassColor: pal.carGlass)
                    .frame(width: 140, height: 52)
                    .padding(.top, 2)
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
                    progressBar.frame(width: 178)
                    statusLine
                }
                Spacer(minLength: 0)
                CarSideView(bodyColor: pal.carBody, glassColor: pal.carGlass)
                    .frame(width: 168, height: 64)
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
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .monospacedDigit()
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
        .frame(height: 5)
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
        HStack(spacing: family == .systemSmall ? 6 : 8) {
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
                        .font(.system(size: 18, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(pal.buttonBg)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .foregroundColor(pal.ink)
                }
            }
        }
    }

    private func iconButton<I: AppIntent>(icon: String, active: Bool, intent: I) -> some View {
        Button(intent: intent) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(active ? mint.opacity(0.16) : pal.buttonBg)
                .foregroundColor(active ? mint : pal.ink)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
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
