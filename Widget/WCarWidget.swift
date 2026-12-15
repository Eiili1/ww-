import WidgetKit
import SwiftUI

/// 桌面小组件：只展示 SOC/续航/里程/锁车状态，点开 App 控车
/// （WidgetKit 控车按钮需 App Intents + 后台网络，第一版不做，避免静默失败）
struct Entry: TimelineEntry {
    let date: Date
    let snap: CarSnapshot
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), snap: CarSnapshot(soc: 80, rangeKm: 420, odoKm: 12345, locked: true, updatedAt: Date()))
    }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), snap: CarSnapshot.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entry = Entry(date: Date(), snap: CarSnapshot.load())
        // 系统预算内约 30 分钟请求刷新一次；数据由 App 刷新时写入共享区并主动 reload
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct WCarWidgetView: View {
    var entry: Entry
    private let mint = Color(red: 0.353, green: 0.729, blue: 0.180)
    private let muted = Color(red: 0.482, green: 0.478, blue: 0.490)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("W控车").font(.caption.weight(.semibold))
                Spacer()
                if let locked = entry.snap.locked {
                    Text(locked ? "已锁车" : "未锁车")
                        .font(.caption2)
                        .foregroundColor(locked ? mint : Color(red: 0.91, green: 0.42, blue: 0.38))
                }
            }
            Text(entry.snap.soc.map { "\(Int($0.rounded()))%" } ?? "--%")
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .foregroundColor(mint)
            Text("续航 \(entry.snap.rangeKm.map { "\(Int($0.rounded())) km" } ?? "--") · 里程 \(entry.snap.odoKm.map { "\(Int($0.rounded())) km" } ?? "--")")
                .font(.caption)
                .foregroundColor(muted)
            if let t = entry.snap.updatedAt {
                Text("更新 \(t, style: .time)").font(.caption2).foregroundColor(muted)
            } else {
                Text("打开 App 刷新").font(.caption2).foregroundColor(muted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white).foregroundColor(Color(red: 0.043, green: 0.043, blue: 0.047))
    }
}

@main
struct WCarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WCarWidget", provider: Provider()) { entry in
            WCarWidgetView(entry: entry)
        }
        .configurationDisplayName("W控车")
        .description("电量、续航、里程与锁车状态")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
