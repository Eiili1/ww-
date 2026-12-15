import AppIntents
import WidgetKit
import SwiftUI

/// 桌面小组件（iOS 17 交互式）。
/// 2026-12-15 实测修复：
/// - 右侧放左前 45° 实车图（384px 量化小图约 14KB，防灰块）
/// - 固定布局：每行固定高度、结果行常驻占位，点控车不再撑高变形
/// - 小号 3 钮 / 中号大号 4 钮（含后备箱），按钮可在软件内自定义
/// - 外观智能/透明/深色在软件内切换（不用长按编辑，避免渲染灰块）
/// - 车图水平翻转（原图车头朝右，翻成左前 45° 朝向）
/// - 锁车/空调图标乐观切换带 symbol 替换动画，执行中防重复点
/// - 底部结果提示只显示几秒自动消失，不常显（状态主要看按钮图标）

/// 操作结果提示显示时长（秒），到时 timeline 自动切到隐藏条目
private let actionDisplaySeconds: TimeInterval = 6

struct Entry: TimelineEntry {
    let date: Date
    let snap: CarSnapshot
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(),
              snap: CarSnapshot(soc: 92, rangeKm: 410, odoKm: 77655,
                                locked: true, acOn: false, windowOpen: false,
                                charging: false, speedKmh: 0,
                                address: "车辆位置", modelName: "阿尔法S5",
                                ready: true, updatedAt: Date()))
    }
    func getSnapshot(in context: Context,
                     completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), snap: CarSnapshot.load()))
    }
    func getTimeline(in context: Context,
                     completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        let snap = CarSnapshot.load()
        var entries = [Entry(date: now, snap: snap)]
        // 结果提示显示几秒后自动消失：预排一条到期条目，
        // 系统到时切过去隐藏提示，不用再 reload。
        // 执行中（pending 未过期）不排，等回执写入后重新生成 timeline。
        let executing = (snap.pendingUntil ?? .distantPast) > now
        if !executing, let at = snap.lastActionAt {
            let expiry = at.addingTimeInterval(actionDisplaySeconds)
            if expiry > now {
                entries.append(Entry(date: expiry, snap: snap))
            }
        }
        let next = Calendar.current.date(byAdding: .minute, value: 30,
                                         to: now) ?? now
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

struct WCarWidgetView: View {
    var entry: Entry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    private let mint = Color(red: 0.122, green: 0.659, blue: 0.482)
    private let red = Color(red: 0.91, green: 0.42, blue: 0.38)

    private var snap: CarSnapshot { entry.snap }
    private var ready: Bool { snap.ready == true }
    private var ink: Color { (transparent || forceDark || scheme == .dark) ? .white : .black }
    private var ink2: Color { ink.opacity(0.6) }
    private var buttonBg: Color { transparent ? Color.white.opacity(0.18) : ink.opacity(0.08) }
    private var isSmall: Bool { family == .systemSmall }
    private var isMedium: Bool { family == .systemMedium }
    private var style: String { snap.widgetStyle ?? "smart" }
    private var transparent: Bool { style == "transparent" }
    private var forceDark: Bool { style == "dark" }
    private var pending: Bool {
        // 用条目时间判断，timeline 预排的到期条目才能正确切换状态
        if let until = snap.pendingUntil { return until > entry.date }
        return false
    }

    var body: some View {
        // 中号加实时位置行：整体行高/间距收紧一档塞下地址，
        // 小号不显示地址保持原布局，大号地址+里程不变
        VStack(alignment: .leading, spacing: isMedium ? 4 : 6) {
            headerRow
                .frame(height: isSmall ? 44 : (isMedium ? 52 : 58))
            progressBar
                .frame(height: isMedium ? 4 : 5)
            Text(statusText)
                .font(isSmall ? .caption2 : .caption)
                .minimumScaleFactor(0.8)
                .foregroundColor(ink2)
                .lineLimit(1)
                .frame(height: isMedium ? 14 : 16, alignment: .leading)
            if isMedium {
                addressRow
            }
            if family == .systemLarge {
                addressRow
                Text(snap.odoKm.map { "总里程 \(Int($0.rounded())) km" } ?? "总里程 --")
                    .font(.caption).foregroundColor(ink2).lineLimit(1)
                    .frame(height: 16, alignment: .leading)
                Spacer(minLength: 0)
            }
            if ready {
                buttonRow
                    .frame(height: isMedium ? 36 : 40)
            } else {
                Text("打开 W控车刷新车况后同步")
                    .font(.caption)
                    .foregroundColor(ink2)
                    .lineLimit(1)
                    .frame(height: isMedium ? 36 : 40, alignment: .leading)
            }
            // 结果行固定高度占位：提示几秒后消失，整体比例不变
            Text(actionText)
                .font(.caption2)
                .foregroundColor(actionColor)
                .lineLimit(1)
                .frame(height: isMedium ? 12 : 14, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isMedium ? 8 : 10)
        .shadow(color: transparent ? .black.opacity(0.45) : .clear,
                radius: transparent ? 3 : 0, y: 1)
        .containerBackground(for: .widget) {
            if transparent {
                Color.clear
            } else if forceDark || scheme == .dark {
                Color(red: 0.07, green: 0.10, blue: 0.16)
            } else {
                Color.white
            }
        }
    }

    private var addressRow: some View {
        HStack(spacing: 4) {
            Image(systemName: "location.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(mint)
            Text(snap.address?.isEmpty == false
                 ? snap.address! : "位置未知，打开 App 刷新")
                .font(.caption).foregroundColor(ink2)
                .lineLimit(1).truncationMode(.tail)
        }
        .frame(height: isMedium ? 14 : 16, alignment: .leading)
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(snap.soc.map { "\(Int($0.rounded()))%" } ?? "--%")
                        .font(.system(size: isSmall ? 25 : (isMedium ? 30 : 34),
                                      weight: .semibold, design: .rounded))
                        .foregroundColor(ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                    // 闪电只表示充电中；未充电显示按电量分档的电池图标，
                    // 避免误以为正在充电
                    // 电池图标竖起来（尖端朝上）；闪电保持原样
                    Image(systemName: socIcon)
                        .font(.system(size: isSmall ? 10 : 11, weight: .bold))
                        .foregroundColor(socIconColor)
                        .rotationEffect(.degrees(snap.charging == true ? 0 : -90))
                        .frame(width: isSmall ? 10 : 11,
                               height: isSmall ? 14 : 16)
                }
                Text(snap.rangeKm.map { "\(Int($0.rounded())) km" } ?? "-- km")
                    .font(.system(size: isSmall ? 13 : 15, weight: .medium, design: .rounded))
                    .minimumScaleFactor(0.8)
                    .foregroundColor(ink2)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let img = (transparent || forceDark || scheme == .dark)
                ? CarFront45Image.front45Dark : CarFront45Image.front45 {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: isSmall ? 62 : (isMedium ? 128 : 140),
                           height: isSmall ? 40 : (isMedium ? 48 : 56))
                    // 车图下移，与电量条拉开距离不贴在一起
                    .offset(y: isSmall ? 5 : (isMedium ? 10 : 9))
            }
        }
    }

    /// 电量图标：充电中才闪电，未充电按电量分档显示电池
    private var socIcon: String {
        if snap.charging == true { return "bolt.fill" }
        switch snap.soc ?? 0 {
        case 88...: return "battery.100"
        case 63...: return "battery.75"
        case 38...: return "battery.50"
        case 13...: return "battery.25"
        default: return "battery.0"
        }
    }
    private var socIconColor: Color {
        if snap.charging == true { return mint }
        return (snap.soc ?? 0) <= 20 ? red : ink2
    }

    /// 固定宽度进度条（不用 GeometryReader，避免归档渲染问题）
    private var progressBar: some View {
        // 电量条缩短（中号不满宽），给右侧车图下移留空间
        let total: CGFloat = isSmall ? 118 : (isMedium ? 232 : 306)
        let frac = CGFloat(min(max(snap.soc ?? 0, 0), 100)) / 100
        return ZStack(alignment: .leading) {
            Capsule().fill(ink.opacity(0.12))
                .frame(width: total, height: 5)
            Capsule().fill((snap.soc ?? 0) <= 20 ? red : mint)
                .frame(width: max(total * frac, 5), height: 5)
        }
    }

    private var statusText: String {
        var s: String
        if snap.charging == true { s = "充电中" }
        else if let v = snap.speedKmh, v > 1 {
            s = "行驶中 \(Int(v.rounded())) km/h"
        } else { s = "已驻车" }
        s += snap.locked == true ? " · 已锁车" : " · 未锁车"
        if snap.acOn == true { s += " · 空调开" }
        if let t = snap.updatedAt {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            s += " · 更新于 \(f.string(from: t))"
        }
        return s
    }

    private var actionText: String {
        guard let action = snap.lastAction, let at = snap.lastActionAt
        else { return " " }
        // 执行中提示保留到回执；结果（成功/失败）只显示几秒，
        // 之后靠按钮图标样式判断状态，不常显
        if pending, action.contains("执行中") { return action }
        return entry.date.timeIntervalSince(at) < actionDisplaySeconds
            ? action : " "
    }
    private var actionColor: Color {
        actionText.contains("成功") ? mint
            : (pending ? ink2 : red)
    }

    /// 软件内自定义的按钮顺序；小号取前 3 个，中号/大号取前 4 个
    private var buttonKeys: [String] {
        let all = ["lock", "ac", "trunk", "find", "window"]
        var keys = (snap.widgetButtons ?? ["lock", "ac", "trunk", "find"])
            .filter { all.contains($0) }
        if keys.isEmpty { keys = ["lock", "ac", "trunk", "find"] }
        return Array(keys.prefix(isSmall ? 3 : 4))
    }

    private var buttonRow: some View {
        HStack(spacing: 8) {
            ForEach(buttonKeys, id: \.self) { key in
                button(for: key)
            }
        }
    }

    @ViewBuilder
    private func button(for key: String) -> some View {
        switch key {
        case "ac":
            iconButton(icon: "snowflake",
                       active: snap.acOn == true,
                       intent: AcCarIntent(on: snap.acOn != true))
        case "trunk":
            // 后备箱自绘图标：车尾轮廓+尾门，关=尾门合上，开=尾门上掀+箭头，
            // 一眼能认（SF 的 car.side.fill 太像普通车，模棱两可）
            trunkButton(open: snap.trunkOpen == true)
        case "find":
            iconButton(icon: "speaker.wave.2.fill",
                       active: false,
                       intent: FindCarIntent())
        case "window":
            iconButton(icon: "macwindow",
                       active: snap.windowOpen == true,
                       intent: WindowCarIntent(open: snap.windowOpen != true))
        default:
            iconButton(icon: snap.locked == true ? "lock.fill" : "lock.open.fill",
                       active: snap.locked == true,
                       intent: LockCarIntent(lock: snap.locked != true))
        }
    }

    private func iconButton<I: AppIntent>(icon: String, active: Bool,
                                          intent: I) -> some View {
        Button(intent: intent) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity)
                .frame(height: isMedium ? 36 : 40)
                .background(active ? mint.opacity(0.16) : buttonBg)
                .foregroundColor(active ? mint : ink)
                .clipShape(RoundedRectangle(cornerRadius: 13,
                                            style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func trunkButton(open: Bool) -> some View {
        Button(intent: TrunkCarIntent(open: !open)) {
            TrunkIcon(open: open, color: open ? mint : ink)
                .frame(maxWidth: .infinity)
                .frame(height: isMedium ? 36 : 40)
                .background(open ? mint.opacity(0.16) : buttonBg)
                .foregroundColor(open ? mint : ink)
                .clipShape(RoundedRectangle(cornerRadius: 13,
                                            style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// 后备箱图标（自绘）：侧面车尾 + 尾门。关：尾门与车身齐平；
/// 开：尾门上掀露出开口 + 上箭头。
struct TrunkIcon: View {
    var open: Bool
    var color: Color
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w / 2, cy = h / 2
            var path = Path()
            // 车身侧面轮廓（车头在左，车尾在右）
            path.move(to: CGPoint(x: cx - 13, y: cy + 5))
            path.addLine(to: CGPoint(x: cx - 12, y: cy - 1))
            path.addQuadCurve(to: CGPoint(x: cx - 5, y: cy - 6),
                              control: CGPoint(x: cx - 10, y: cy - 5))
            path.addLine(to: CGPoint(x: cx + 3, y: cy - 6))
            if open {
                // 尾门上掀
                path.addLine(to: CGPoint(x: cx + 12, y: cy - 11))
                path.move(to: CGPoint(x: cx + 4, y: cy - 2))
                path.addLine(to: CGPoint(x: cx + 12, y: cy + 1))
                path.addLine(to: CGPoint(x: cx + 12, y: cy + 5))
            } else {
                path.addQuadCurve(to: CGPoint(x: cx + 12, y: cy + 1),
                                  control: CGPoint(x: cx + 10, y: cy - 5))
                path.addLine(to: CGPoint(x: cx + 12, y: cy + 5))
            }
            path.addLine(to: CGPoint(x: cx - 13, y: cy + 5))
            ctx.stroke(path, with: .color(color),
                       style: StrokeStyle(lineWidth: 1.8, lineCap: .round,
                                          lineJoin: .round))
            // 车轮
            for dx in [-7.0, 7.0] {
                let r: CGFloat = 2.6
                ctx.fill(Path(ellipseIn: CGRect(x: cx + dx - r, y: cy + 5 - r,
                                                width: r * 2, height: r * 2)),
                         with: .color(color))
            }
            if open {
                // 上箭头提示开启
                var arrow = Path()
                arrow.move(to: CGPoint(x: cx + 9, y: cy - 6))
                arrow.addLine(to: CGPoint(x: cx + 9, y: cy - 12))
                arrow.move(to: CGPoint(x: cx + 6.5, y: cy - 9.5))
                arrow.addLine(to: CGPoint(x: cx + 9, y: cy - 12))
                arrow.addLine(to: CGPoint(x: cx + 11.5, y: cy - 9.5))
                ctx.stroke(arrow, with: .color(color),
                           style: StrokeStyle(lineWidth: 1.8, lineCap: .round,
                                              lineJoin: .round))
            }
        }
        .frame(width: 34, height: 26)
    }
}

@main
struct WCarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WCarWidget", provider: Provider()) { entry in
            WCarWidgetView(entry: entry)
        }
        .configurationDisplayName("W控车")
        .description("电量、续航，桌面直接锁车/空调/后备箱/寻车，按钮与外观可在软件内自定义")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
