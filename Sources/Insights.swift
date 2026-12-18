import Foundation
import SwiftUI
import UserNotifications

/// 充电提醒：本地通知。无推送服务器，只能在 App/小组件刷新拿到
/// 新车况时判断并提醒；App 长时间不打开、车辆状态变化不会实时
/// 提醒，界面如实说明，不冒充云端推送。
enum ChargeReminder {
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "chargeReminderOn") }
        set { UserDefaults.standard.set(newValue, forKey: "chargeReminderOn") }
    }
    /// 目标电量提醒阈值（%），0=关
    static var targetSoc: Int {
        get { UserDefaults.standard.integer(forKey: "chargeTargetSoc") }
        set { UserDefaults.standard.set(newValue, forKey: "chargeTargetSoc") }
    }
    /// 低电量提醒阈值（%），0=关
    static var lowSoc: Int {
        get { UserDefaults.standard.integer(forKey: "chargeLowSoc") }
        set { UserDefaults.standard.set(newValue, forKey: "chargeLowSoc") }
    }

    static func requestPermission() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private static func notify(id: String, title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }

    /// 每次刷新成功后调用：跨阈值/充电结束才提醒，同状态不重复轰炸
    static func check(car: CarState) {
        guard enabled, let soc = car.soc else { return }
        let d = UserDefaults.standard
        let prevSoc = d.object(forKey: "remindPrevSoc") as? Double
        let prevCharging = d.object(forKey: "remindPrevCharging") as? Bool
        defer {
            d.set(soc, forKey: "remindPrevSoc")
            d.set(car.charging == true, forKey: "remindPrevCharging")
        }
        guard let prevSoc else { return }
        let target = targetSoc
        if target > 0, prevSoc < Double(target), soc >= Double(target) {
            notify(id: "charge-target", title: "充电已达 \(target)%",
                   body: "当前电量 \(Int(soc.rounded()))%，续航约 \(Int((car.rangeKm ?? 0).rounded())) km")
        }
        if prevCharging == true, car.charging != true, soc >= 90 {
            notify(id: "charge-done", title: "充电完成",
                   body: "当前电量 \(Int(soc.rounded()))%，续航约 \(Int((car.rangeKm ?? 0).rounded())) km")
        }
        let low = lowSoc
        if low > 0, prevSoc > Double(low), soc <= Double(low),
           car.charging != true {
            notify(id: "charge-low", title: "电量偏低",
                   body: "当前电量 \(Int(soc.rounded()))%，记得充电")
        }
    }
}

struct ChargeReminderPage: View {
    @State private var on = ChargeReminder.enabled
    @State private var target = ChargeReminder.targetSoc
    @State private var low = ChargeReminder.lowSoc
    var body: some View {
        DetailPage(title: "充电提醒") {
            VStack(spacing: 0) {
                Toggle("开启提醒", isOn: $on)
                    .padding(.vertical, 10)
                    .onChange(of: on) { _, v in
                        ChargeReminder.enabled = v
                        if v { ChargeReminder.requestPermission() }
                    }
                menuDivider()
                Picker("充到提醒", selection: $target) {
                    Text("关").tag(0)
                    ForEach([80, 85, 90, 95, 100], id: \.self) {
                        Text("\($0)%").tag($0)
                    }
                }.padding(.vertical, 6)
                    .onChange(of: target) { _, v in ChargeReminder.targetSoc = v }
                menuDivider()
                Picker("低电量提醒", selection: $low) {
                    Text("关").tag(0)
                    ForEach([10, 15, 20, 30], id: \.self) {
                        Text("\($0)%").tag($0)
                    }
                }.padding(.vertical, 6)
                    .onChange(of: low) { _, v in ChargeReminder.lowSoc = v }
            }.card()
            Text("充电完成（≥90% 且停止充电）也会提醒。提醒靠打开 App 或小组件刷新到新车况时触发，没有云端推送，长时间不打开可能延迟。")
                .font(.footnote).foregroundColor(Theme.ink3)
        }
    }
}

/// 行程记录 + 用车统计：由本地刷新快照推算（估算），
/// 没打开 App 的时段会漏记，界面标注清楚。
struct TripHistoryPage: View {
    var body: some View {
        let trips = TripStore.tripHistory()
        DetailPage(title: "行程记录") {
            if trips.isEmpty {
                Text("暂无记录。开车前后打开 App 刷新几次，就能攒出行程（本地估算）。")
                    .font(.subheadline).foregroundColor(Theme.ink2).card()
            } else {
                ForEach(Array(trips.enumerated()), id: \.offset) { _, t in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(t.startText).font(.headline)
                                .foregroundColor(Theme.ink)
                            Spacer()
                            Text(String(format: "%.1f km", t.distanceKm))
                                .font(.headline).foregroundColor(Theme.mint)
                        }
                        Text(t.detailText)
                            .font(.caption).foregroundColor(Theme.ink2)
                    }.card()
                }
                Text("本地快照推算（估算），没打开 App 的时段可能漏记或合并。")
                    .font(.footnote).foregroundColor(Theme.ink3)
            }
        }
    }
}

struct UsageStatsPage: View {
    var body: some View {
        let s = TripStore.usageStats()
        DetailPage(title: "用车统计") {
            VStack(spacing: 0) {
                menuRow(icon: "calendar", title: "近 7 天里程",
                        note: s.km7.map { String(format: "%.0f km", $0) } ?? "记录不足",
                        chevron: false)
                menuDivider()
                menuRow(icon: "calendar.badge.clock", title: "近 30 天里程",
                        note: s.km30.map { String(format: "%.0f km", $0) } ?? "记录不足",
                        chevron: false)
                menuDivider()
                menuRow(icon: "bolt.fill", title: "记录到充电次数",
                        note: "\(s.chargeSessions) 次", chevron: false)
                menuDivider()
                menuRow(icon: "battery.50", title: "平均电耗（估算）",
                        note: s.kwhPer100.map { String(format: "%.1f kWh/100km", $0) } ?? "记录不足",
                        chevron: false)
                menuDivider()
                menuRow(icon: "clock", title: "本地记录天数",
                        note: "\(s.recordDays) 天", chevron: false)
            }.card()
            Text("全部由本地刷新快照推算（估算）：没打开 App 的时段会漏，电耗按 65kWh 电池与电量变化估算，不冒充车机真值。")
                .font(.footnote).foregroundColor(Theme.ink3)
        }
    }
}
