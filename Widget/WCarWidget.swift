import AppIntents
import WidgetKit
import SwiftUI

/// 桌面小组件（iOS 17 交互式）：电量/续航/锁车状态 +
/// 锁车、解锁、开/关空调、寻车四个按钮，桌面直接点。
/// 数据与 token 走 App Group 共享区；读不到时提示打开 App 同步。
struct Entry: TimelineEntry {
    let date: Date
    let snap: CarSnapshot
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), snap: CarSnapshot(soc: 80, rangeKm: 420, odoKm: 12345,
                                              locked: true, acOn: false,
                                              modelName: "阿尔法S5", ready: true,
                                              updatedAt: Date()))
    }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), snap: CarSnapshot.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entry = Entry(date: Date(), snap: CarSnapshot.load())
        // 系统预算内约 30 分钟请求刷新一次；数据由 App 刷新时写入共享区并主动 reload，
        // 小组件控车后也会立即 reload 显示结果
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct WCarWidgetView: View {
    var entry: Entry
    @Environment(\.widgetFamily) private var family

    private let mint = Color(red: 0.122, green: 0.659, blue: 0.482)   // #1FA87B
    private let navy = Color.primary
    private let muted = Color.secondary
    private let red = Color(red: 0.91, green: 0.42, blue: 0.38)

    private var snap: CarSnapshot { entry.snap }
    private var ready: Bool { snap.ready == true }

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 5 : 7) {
            header
            if ready {
                buttons
                footer
            } else {
                Text(snap.soc == nil
                     ? "还没同步到数据：打开 W控车 → 更多 → 桌面小组件，看同步状态；同步后删掉本小组件重新添加"
                     : "数据已同步但登录态未同步：打开 W控车刷新一次车况")
                    .font(.caption)
                    .foregroundColor(muted)
                    .fixedSize(horizontal: false, vertical: true)
                footer
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(Color(.systemBackground), for: .widget)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(snap.soc.map { "\(Int($0.rounded()))%" } ?? "--%")
                .font(.system(size: family == .systemSmall ? 30 : 34,
                              weight: .semibold, design: .rounded))
                .foregroundColor(mint)
            VStack(alignment: .leading, spacing: 1) {
                Text(snap.modelName ?? "W控车")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(navy)
                    .lineLimit(1)
                Text("续航 \(snap.rangeKm.map { "\(Int($0.rounded())) km" } ?? "--")")
                    .font(.caption2)
                    .foregroundColor(muted)
            }
            Spacer()
            if let locked = snap.locked {
                Label(locked ? "已锁" : "未锁",
                      systemImage: locked ? "lock.fill" : "lock.open.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(locked ? mint : red)
                    .labelStyle(.titleAndIcon)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            controlButton(title: "锁车", icon: "lock.fill",
                          active: snap.locked == true,
                          intent: LockCarIntent(lock: true))
            controlButton(title: "解锁", icon: "lock.open.fill",
                          active: snap.locked == false,
                          intent: LockCarIntent(lock: false))
            controlButton(title: snap.acOn == true ? "关空调" : "开空调",
                          icon: "fanblades.fill",
                          active: snap.acOn == true,
                          intent: AcCarIntent(on: snap.acOn != true))
            controlButton(title: "寻车", icon: "speaker.wave.2.fill",
                          active: false,
                          intent: FindCarIntent())
        }
    }

    private func controlButton<I: AppIntent>(title: String, icon: String,
                                             active: Bool, intent: I) -> some View {
        Button(intent: intent) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, family == .systemSmall ? 7 : 9)
            .background(active ? mint : Color(.secondarySystemBackground))
            .foregroundColor(active ? Color.white : navy)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var footer: some View {
        if let action = snap.lastAction, let at = snap.lastActionAt,
           Date().timeIntervalSince(at) < 3600 {
            Text(action)
                .font(.caption2)
                .foregroundColor(action.contains("成功") ? mint : red)
                .lineLimit(2)
        } else if let t = snap.updatedAt {
            Text("更新 \(t, style: .time) · 点空白处打开 App")
                .font(.caption2)
                .foregroundColor(muted)
        }
    }
}

@main
struct WCarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WCarWidget", provider: Provider()) { entry in
            WCarWidgetView(entry: entry)
        }
        .configurationDisplayName("W控车")
        .description("电量、续航、锁车状态，桌面直接锁车/解锁/空调/寻车")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
