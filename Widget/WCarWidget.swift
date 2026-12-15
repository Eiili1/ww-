import AppIntents
import WidgetKit
import SwiftUI

/// 桌面小组件（iOS 17 交互式）——极简可靠版。
/// 2026-12-15 实测灰色占位块（系统 placeholder 遮罩）：上一版用了
/// AppIntentConfiguration 外观配置 + AI 车图 + GeometryReader + 阴影等
/// 复杂布局，timeline 渲染失败时系统只显示灰块、刷新删重加都无效。
/// 本版排除全部嫌疑：StaticConfiguration、无图片（SF 图标）、
/// 无 GeometryReader（固定宽度进度条）、无阴影、无 Link，
/// 只保留电量/续航/状态/地址 + 四个控车按钮。
/// 深浅色跟随系统（智能）；透明/深色外观切换待确认渲染稳定后再加回。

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
        let entry = Entry(date: Date(), snap: CarSnapshot.load())
        let next = Calendar.current.date(byAdding: .minute, value: 30,
                                         to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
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
    private var ink: Color { scheme == .dark ? .white : .black }
    private var ink2: Color { ink.opacity(0.6) }
    private var buttonBg: Color { ink.opacity(0.08) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(snap.soc.map { "\(Int($0.rounded()))%" } ?? "--%")
                    .font(.system(size: family == .systemSmall ? 34 : 38,
                                  weight: .semibold, design: .rounded))
                    .foregroundColor(ink)
                Image(systemName: snap.charging == true ? "bolt.fill" : "bolt")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(mint)
                Text(snap.rangeKm.map { "\(Int($0.rounded())) km" } ?? "-- km")
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundColor(ink2)
                Spacer(minLength: 0)
                Image(systemName: "car.fill")
                    .font(.system(size: 22))
                    .foregroundColor(ink2)
            }
            progressBar
            Text(statusText)
                .font(.caption)
                .foregroundColor(ink2)
                .lineLimit(1)
            if family != .systemSmall {
                Text(snap.address?.isEmpty == false
                     ? snap.address! : "位置未知，打开 App 刷新")
                    .font(.caption)
                    .foregroundColor(ink2)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if ready {
                buttonRow
            } else {
                Text(snap.soc == nil
                     ? "打开 W控车刷新车况后同步"
                     : "打开 W控车刷新一次车况")
                    .font(.caption)
                    .foregroundColor(ink2)
            }
            if let action = snap.lastAction, let at = snap.lastActionAt,
               Date().timeIntervalSince(at) < 3600 {
                Text(action)
                    .font(.caption2)
                    .foregroundColor(action.contains("成功") ? mint : red)
                    .lineLimit(1)
            }
        }
        .containerBackground(for: .widget) {
            scheme == .dark
                ? Color(red: 0.07, green: 0.10, blue: 0.16)
                : Color.white
        }
    }

    /// 固定宽度进度条（不用 GeometryReader，避免归档渲染问题）
    private var progressBar: some View {
        let total: CGFloat = family == .systemSmall ? 120 : 300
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
        if let t = snap.updatedAt {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            s += " · 更新于 \(f.string(from: t))"
        }
        return s
    }

    private var buttonRow: some View {
        HStack(spacing: 8) {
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
        }
    }

    private func iconButton<I: AppIntent>(icon: String, active: Bool,
                                          intent: I) -> some View {
        Button(intent: intent) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(active ? mint.opacity(0.16) : buttonBg)
                .foregroundColor(active ? mint : ink)
                .clipShape(RoundedRectangle(cornerRadius: 13,
                                            style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

@main
struct WCarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WCarWidget", provider: Provider()) { entry in
            WCarWidgetView(entry: entry)
        }
        .configurationDisplayName("W控车")
        .description("电量、续航、位置，桌面直接锁车/空调/车窗/寻车")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
