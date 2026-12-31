import Foundation
import SwiftUI
import UserNotifications
import MapKit
import CoreLocation
import UIKit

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

/// 行程记录：后台 GPS 自采集（真轨迹）+ 本地刷新快照推算（估算）。
/// GPS 行程与估算行程时间重叠时只显示 GPS 的，不重复。
struct TripHistoryPage: View {
    @ObservedObject private var recorder = TripRecorder.shared
    @State private var showExplain = false
    /// 长说明默认收起，只留开关行+一行状态，免得占地方
    @State private var showDetail = false
    /// 日历当前显示的月份（该月 1 日零点）；selectedDay=nil 表示看全部
    @State private var displayedMonth: Date = {
        let cal = Calendar.current
        return cal.date(from: cal.dateComponents([.year, .month],
                                                 from: Date())) ?? Date()
    }()
    @State private var selectedDay: Date?
    /// 从车机探针同步页返回时刷新列表（导入的行程立刻可见）
    @State private var refreshTick = 0

    private var trips: [TripRecord] {
        _ = recorder.livePointCount   // 记录中点数变化时刷新列表
        _ = refreshTick
        let gps = GPSTripStore.records()
        // 已确认开段、未收段的 GPS 行程也先显示；待车辆速度
        // 确认的移动不显示，免得没开车也冒充「记录中」
        let live = recorder.liveRecord()
        let gpsAll = (live.map { [$0] } ?? []) + gps
        // 日历要能翻到旧日子，估算行程多取一些（快照上限内）
        let est = TripStore.tripHistory(limit: 200).filter { e in
            !gpsAll.contains { e.start < $0.end && e.end > $0.start }
        }
        return (gpsAll + est).sorted { $0.start > $1.start }
    }

    /// 按出发日分组（跨零点的行程算出发那天）
    private func trips(on day: Date, from all: [TripRecord]) -> [TripRecord] {
        let cal = Calendar.current
        return all.filter { cal.isDate($0.start, inSameDayAs: day) }
    }

    private var statusText: String {
        if !recorder.enabled { return "未开启" }
        switch recorder.authStatus {
        case .authorizedAlways:
            if recorder.recording {
                return "记录中 · 已记 \(recorder.livePointCount) 个轨迹点"
                    + " · " + String(format: "%.1f km", recorder.liveKm)
                    + "，停车锁车后自动收段"
            }
            if recorder.livePointCount >= 2 {
                return "检测到手机移动，正在用车辆速度确认是不是开自家车…"
            }
            return "已开启 · 省电守候中，车辆动起来才开 GPS"
        case .authorizedWhenInUse:
            return "只有「使用期间」权限，后台记不了，请改成「始终」"
        case .denied, .restricted:
            return "定位权限被拒绝，去系统设置里打开"
        default:
            return "等待授权"
        }
    }

    var body: some View {
        let all = trips
        let shown = selectedDay.map { trips(on: $0, from: all) } ?? all
        return DetailPage(title: "行程记录") {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { recorder.enabled },
                    set: { v in
                        if v { showExplain = true }
                        else { recorder.disable() }
                    })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("后台记录行程").font(.body)
                            .foregroundColor(Theme.ink)
                        Text(statusText).font(.caption)
                            .foregroundColor(Theme.ink2)
                    }
                }
                Button {
                    withAnimation { showDetail.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text("说明").font(.caption)
                        Image(systemName: showDetail
                              ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                    }.foregroundColor(Theme.ink3)
                }
                if showDetail {
                    Text("开启后平时不开 GPS，只用系统低功耗位置哨兵守着；识别到车辆产生速度才打开 GPS 记录轨迹，车速为 0 且锁车后自动收段并关闭 GPS，回到哨兵省电。定位只用于行程记录，轨迹只存手机本地、不上传；步行、坐别人的车不会记。记录时状态栏有蓝色提示，可随时在这里关闭。不开启则只有靠打开 App 刷新推算的估算行程，轨迹点稀疏。")
                        .font(.footnote).foregroundColor(Theme.ink3)
                }
                if recorder.enabled,
                   recorder.authStatus == .denied
                    || recorder.authStatus == .authorizedWhenInUse {
                    Button("去系统设置改定位权限") {
                        if let u = URL(string:
                            UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(u)
                        }
                    }.font(.subheadline).foregroundColor(Theme.mint)
                }
                if recorder.recording {
                    Button("结束并保存当前行程") { recorder.finishNow() }
                        .font(.subheadline).foregroundColor(Theme.mint)
                }
            }.card()
            .alert("后台记录行程", isPresented: $showExplain) {
                Button("开启并授权") { recorder.enable() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("定位权限只用来在后台记录开车轨迹、生成行程路线，数据只存手机本地、不上传。系统会先问「使用期间」，允许后还会问一次，请选「始终」，否则后台记不了。如果是去系统设置里改的「始终」，改完先打开一次 W控车再开车，不然后台记录起不来。")
            }
            NavigationLink { ProbeSyncPage() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.title3).foregroundColor(Theme.mint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("车机探针同步").font(.body)
                            .foregroundColor(Theme.ink)
                        Text("车机记点，扫码拉回行程；只存手机本地")
                            .font(.caption)
                            .foregroundColor(Theme.ink2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Theme.ink3)
                }.card()
            }.buttonStyle(.plain)
            TripCalendarCard(trips: all,
                             displayedMonth: $displayedMonth,
                             selectedDay: $selectedDay)
            TripStatsCard(trips: all)
            HStack(spacing: 8) {
                Text(listTitle(shown: shown))
                    .font(.headline).foregroundColor(Theme.ink)
                Spacer()
                if selectedDay != nil {
                    Button("全部") { selectedDay = nil }
                        .font(.subheadline).foregroundColor(Theme.mint)
                }
            }
            if shown.isEmpty {
                Text(selectedDay == nil
                     ? "暂无记录。开启上面的后台记录，开车时手机放车上，就会自动记下行程和路线。"
                     : "这一天没有行程记录。点日历里的其他日子，或点「全部」看所有行程。")
                    .font(.subheadline).foregroundColor(Theme.ink2).card()
            } else {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, t in
                    NavigationLink { TripRoutePage(trip: t) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(t.startText).font(.headline)
                                    .foregroundColor(Theme.ink)
                                Spacer()
                                Text(String(format: "%.1f km", t.distanceKm))
                                    .font(.headline).foregroundColor(Theme.mint)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(Theme.ink3)
                            }
                            HStack(spacing: 6) {
                                Text(t.detailText)
                                    .font(.caption).foregroundColor(Theme.ink2)
                                Spacer(minLength: 0)
                                Text(t.hasRoute ? "查看路线" : "无轨迹记录")
                                    .font(.caption)
                                    .foregroundColor(t.hasRoute
                                                     ? Theme.mint : Theme.ink3)
                            }
                        }.card()
                    }.buttonStyle(.plain)
                }
                Text("标「GPS记录」的是后台定位记下的真实轨迹，标「车机探针记录」的是车机记点、扫码同步回来的轨迹；其余是本地快照推算（估算），没打开 App 的时段可能漏记或合并。日历按出发日归类，跨零点的行程算出发那天。")
                    .font(.footnote).foregroundColor(Theme.ink3)
            }
        }
        .onAppear { refreshTick += 1 }
    }
}

extension TripHistoryPage {
    fileprivate func listTitle(shown: [TripRecord]) -> String {
        let km = shown.reduce(0) { $0 + $1.distanceKm }
        if let day = selectedDay {
            let f = DateFormatter(); f.dateFormat = "M月d日"
            if shown.isEmpty { return f.string(from: day) }
            return "\(f.string(from: day)) · \(shown.count)段 · 共 "
                + String(format: "%.1f km", km)
        }
        return "全部行程 · \(shown.count)段"
    }
}

/// 行程月历：翻月看每一天，有行程的日子下方标当天总里程，
/// 点某天只看那天的行程，再点一次或点「全部」恢复。周一为一周开始。
struct TripCalendarCard: View {
    var trips: [TripRecord]
    @Binding var displayedMonth: Date
    @Binding var selectedDay: Date?

    private var cal: Calendar { Calendar.current }

    /// 某天的行程总里程（按出发日），无行程为 nil
    private func dayKm(_ day: Date) -> Double? {
        let list = trips.filter { cal.isDate($0.start, inSameDayAs: day) }
        guard !list.isEmpty else { return nil }
        return list.reduce(0) { $0 + $1.distanceKm }
    }

    private var monthTitle: String {
        let f = DateFormatter(); f.dateFormat = "yyyy年M月"
        return f.string(from: displayedMonth)
    }

    private var isCurrentMonth: Bool {
        cal.isDate(displayedMonth, equalTo: Date(), toGranularity: .month)
    }

    /// 本月格子：月初空白（周一开头）+ 每一天
    private var cells: [Date?] {
        guard let range = cal.range(of: .day, in: .month,
                                    for: displayedMonth),
              let first = cal.date(from: cal.dateComponents(
                [.year, .month], from: displayedMonth)) else { return [] }
        // weekday: 1=周日 … 7=周六；换算成周一开头的偏移
        let offset = (cal.component(.weekday, from: first) + 5) % 7
        var out: [Date?] = Array(repeating: nil, count: offset)
        for d in range {
            out.append(cal.date(byAdding: .day, value: d - 1, to: first))
        }
        return out
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button { moveMonth(-1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                }.foregroundColor(Theme.ink2)
                Text(monthTitle).font(.headline).foregroundColor(Theme.ink)
                Button { moveMonth(1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                }.foregroundColor(isCurrentMonth ? Theme.ink3 : Theme.ink2)
                    .disabled(isCurrentMonth)
                Spacer()
                if !isCurrentMonth || selectedDay != nil {
                    Button("今天") {
                        displayedMonth = cal.date(from: cal.dateComponents(
                            [.year, .month], from: Date())) ?? Date()
                        selectedDay = cal.startOfDay(for: Date())
                    }.font(.subheadline).foregroundColor(Theme.mint)
                }
            }
            HStack(spacing: 4) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"],
                        id: \.self) { w in
                    Text(w).font(.caption).foregroundColor(Theme.ink3)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(),
                                                         spacing: 4),
                                     count: 7), spacing: 4) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
            }
        }.card()
    }

    private func moveMonth(_ delta: Int) {
        if let m = cal.date(byAdding: .month, value: delta,
                            to: displayedMonth) {
            displayedMonth = m
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let km = dayKm(day)
        let selected = selectedDay.map {
            cal.isDate($0, inSameDayAs: day)
        } ?? false
        let isToday = cal.isDateInToday(day)
        let future = day > cal.startOfDay(for: Date())
        return Button {
            // 再点已选中的日子 = 取消筛选，看全部
            selectedDay = selected ? nil : cal.startOfDay(for: day)
        } label: {
            VStack(spacing: 1) {
                Text("\(cal.component(.day, from: day))")
                    .font(.subheadline.weight(isToday || selected
                                              ? .bold : .regular))
                    .foregroundColor(selected ? .white
                                     : future ? Theme.ink3 : Theme.ink)
                if let km {
                    Text(km >= 100 ? String(format: "%.0fkm", km)
                         : String(format: "%.1fkm", km))
                        .font(.system(size: 9))
                        .foregroundColor(selected ? .white : Theme.mint)
                        .lineLimit(1).minimumScaleFactor(0.7)
                } else {
                    Text(" ").font(.system(size: 9))
                }
            }
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(selected ? Theme.mint : Color.clear,
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                if isToday && !selected {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Theme.mint, lineWidth: 1)
                }
            }
        }.buttonStyle(.plain)
    }
}

/// 行程路线地图：轨迹点（GCJ-02 口径，同车辆位置页）连线 + 起终点
/// 标记。点在刷新时记录，稀疏时是点间直线、不是真实道路轨迹，
/// 页内如实说明，不冒充。
///
/// 底图恢复苹果地图（MKMapView 标准图层，深浅色跟随系统，
/// v1.5.43 Yard 拍板）：此前 v1.2.5 因苹果瓦片偶发整页灰网格
/// 换成高德瓦片+深色反色，深色下反色成棕绿底太丑，撤掉。
/// 轨迹坐标已是 GCJ-02，与苹果中国区地图同口径不偏移。
struct TripRoutePage: View {
    var trip: TripRecord
    @Environment(\.colorScheme) private var scheme

    private var coords: [CLLocationCoordinate2D] {
        // 车端/探针坐标是原始 WGS-84，要转 GCJ-02；手机 GPS
        // 在中国区本来就是 GCJ-02，再转一次路线会偏出几百米。
        // 探针行程 gps=true 但点是 WGS-84，按 probe 标记走
        // 转换分支，只转一次。
        trip.points.map {
            (trip.gps && !trip.probe)
                ? CLLocationCoordinate2D(latitude: $0.lat,
                                         longitude: $0.lon)
                : CoordinateTransform.wgs84ToGCJ02(lat: $0.lat,
                                                   lon: $0.lon)
        }
    }

    var body: some View {
        Group {
            if trip.hasRoute {
                ScrollView {
                  VStack(spacing: 12) {
                    TripRouteMapView(coords: coords,
                                     dark: scheme == .dark)
                        .frame(height: 380)
                        .cornerRadius(16)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(trip.startText).font(.headline)
                                .foregroundColor(Theme.ink)
                            Spacer()
                            Text(String(format: "%.1f km", trip.distanceKm))
                                .font(.headline).foregroundColor(Theme.mint)
                        }
                        Text("\(trip.detailText) · 轨迹点 \(trip.points.count) 个")
                            .font(.caption).foregroundColor(Theme.ink2)
                        Text(trip.probe
                             ? "车机探针记录、扫码同步回来的真实轨迹，只存手机本地、不同步云端。"
                             : trip.gps
                             ? (trip.live
                                ? "后台 GPS 正在记录的真实轨迹，只存手机本地；停车锁车后自动收段，也可在行程页手动结束保存。"
                                : "后台 GPS 记录的真实轨迹，只存手机本地。")
                             : "轨迹点在 App 刷新时记录，连线为点间直线；没打开 App 的时段点稀疏，路线可能抄近道，不代表真实行驶道路。开启后台记录后可记真实轨迹。")
                            .font(.footnote).foregroundColor(Theme.ink3)
                    }
                    .padding(14)
                    .liquidGlass(cornerRadius: 16)
                    TripCurveCard(trip: trip)
                  }.padding(.horizontal, 16).padding(.bottom, 18)
                }
            } else {
                DetailPage(title: "行程路线") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(trip.startText).font(.headline)
                                .foregroundColor(Theme.ink)
                            Spacer()
                            Text(String(format: "%.1f km", trip.distanceKm))
                                .font(.headline).foregroundColor(Theme.mint)
                        }
                        Text(trip.detailText)
                            .font(.caption).foregroundColor(Theme.ink2)
                        Text("这段行程没有轨迹记录：更新前老行程没存坐标，补不回来。在行程记录页开启「后台记录行程」，之后开车时手机放车上，就会自动记下真实路线。")
                            .font(.subheadline).foregroundColor(Theme.ink2)
                    }.card()
                    TripCurveCard(trip: trip)
                }
            }
        }
        .navigationTitle("行程路线")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 起/终点标记（MKAnnotationView 画圆+字，与旧 SwiftUI 标记同样子）
final class RouteEndAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let isStart: Bool
    init(coordinate: CLLocationCoordinate2D, isStart: Bool) {
        self.coordinate = coordinate
        self.isStart = isStart
    }
}

/// 首次布局后回调一次：setVisibleMapRect 要等视图有真实尺寸，
/// 框选边距（底部信息卡+标签栏）才算得准
final class TripMKMapView: MKMapView {
    var onFirstLayout: (() -> Void)?
    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > 0, let cb = onFirstLayout {
            onFirstLayout = nil
            cb()
        }
    }
}

/// 行程地图本体：苹果地图底图 + 轨迹线 + 起终点，可拖动缩放。
/// 记录中的行程点数增长时线和终点跟着更新，相机不跳。
struct TripRouteMapView: UIViewRepresentable {
    var coords: [CLLocationCoordinate2D]
    var dark: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> TripMKMapView {
        let map = TripMKMapView()
        let c = context.coordinator
        map.delegate = c
        map.mapType = .standard
        map.showsCompass = true
        map.showsScale = true
        map.isPitchEnabled = false
        map.overrideUserInterfaceStyle = dark ? .dark : .light
        c.install(on: map, coords: coords, dark: dark)
        // 先给一个能看的区域兜底，布局完成后再按边距精确框选
        if let first = coords.first {
            var minLat = first.latitude, maxLat = first.latitude
            var minLon = first.longitude, maxLon = first.longitude
            for p in coords {
                minLat = min(minLat, p.latitude)
                maxLat = max(maxLat, p.latitude)
                minLon = min(minLon, p.longitude)
                maxLon = max(maxLon, p.longitude)
            }
            map.setRegion(MKCoordinateRegion(
                center: CLLocationCoordinate2D(
                    latitude: (minLat + maxLat) / 2,
                    longitude: (minLon + maxLon) / 2),
                span: MKCoordinateSpan(
                    latitudeDelta: max((maxLat - minLat) * 1.6, 0.012),
                    longitudeDelta: max((maxLon - minLon) * 1.6, 0.012))),
                animated: false)
        }
        map.onFirstLayout = { [weak map, weak c] in
            guard let map, let c else { return }
            c.fit(on: map)
        }
        return map
    }

    func updateUIView(_ map: TripMKMapView, context: Context) {
        context.coordinator.update(on: map, coords: coords, dark: dark)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        private var line: MKPolyline?
        private var ends: [RouteEndAnnotation] = []
        private var dark = false
        private var coords: [CLLocationCoordinate2D] = []

        private var mint: UIColor {
            dark ? UIColor(red: 0.169, green: 0.749, blue: 0.561,
                           alpha: 1)
                 : UIColor(red: 0.122, green: 0.659, blue: 0.482,
                           alpha: 1)
        }

        func install(on map: MKMapView,
                     coords: [CLLocationCoordinate2D], dark: Bool) {
            self.dark = dark
            self.coords = coords
            rebuildRoute(on: map)
        }

        func update(on map: MKMapView,
                    coords: [CLLocationCoordinate2D], dark: Bool) {
            map.overrideUserInterfaceStyle = dark ? .dark : .light
            if dark != self.dark {
                // 苹果底图深浅色由 overrideUserInterfaceStyle 自动切换，
                // 只需重画轨迹线换深浅色线色
                self.dark = dark
                rebuildRoute(on: map)
            }
            // 记录中点数/终点变了才重画线，相机不动
            if coords.count != self.coords.count
                || coords.last?.latitude != self.coords.last?.latitude
                || coords.last?.longitude != self.coords.last?.longitude {
                self.coords = coords
                rebuildRoute(on: map)
            }
        }

        private func rebuildRoute(on map: MKMapView) {
            if let old = line { map.removeOverlay(old) }
            map.removeAnnotations(ends)
            ends = []
            guard coords.count >= 2 else { line = nil; return }
            var cs = coords
            let poly = MKPolyline(coordinates: &cs, count: cs.count)
            line = poly
            map.addOverlay(poly, level: .aboveLabels)
            if let first = coords.first {
                ends.append(RouteEndAnnotation(coordinate: first,
                                               isStart: true))
            }
            if let last = coords.last {
                ends.append(RouteEndAnnotation(coordinate: last,
                                               isStart: false))
            }
            map.addAnnotations(ends)
        }

        /// 框住全部轨迹：顶部留导航栏、底部留信息卡+标签栏，
        /// 起终点不再被压住；短行程最小框 1.4km 不过度放大
        func fit(on map: MKMapView) {
            guard coords.count >= 2 else { return }
            var cs = coords
            let poly = MKPolyline(coordinates: &cs, count: cs.count)
            var rect = poly.boundingMapRect
            let centerLat = MKMapPoint(x: rect.midX, y: rect.midY)
                .coordinate.latitude
            let perMeter = MKMapPointsPerMeterAtLatitude(centerLat)
            let minSize = 1400 * perMeter
            if rect.width < minSize {
                rect.origin.x -= (minSize - rect.width) / 2
                rect.size.width = minSize
            }
            if rect.height < minSize {
                rect.origin.y -= (minSize - rect.height) / 2
                rect.size.height = minSize
            }
            map.setVisibleMapRect(
                rect,
                edgePadding: UIEdgeInsets(top: 70, left: 40,
                                          bottom: 260, right: 40),
                animated: false)
        }

        func mapView(_ mapView: MKMapView,
                     rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let p = overlay as? MKPolyline {
                let r = MKPolylineRenderer(polyline: p)
                r.strokeColor = mint
                r.lineWidth = 4
                r.lineCap = .round
                r.lineJoin = .round
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView,
                     viewFor annotation: MKAnnotation)
            -> MKAnnotationView? {
            guard let a = annotation as? RouteEndAnnotation
            else { return nil }
            let id = a.isStart ? "routeStart" : "routeEnd"
            if let v = mapView.dequeueReusableAnnotationView(
                withIdentifier: id) {
                v.annotation = a
                return v
            }
            let v = MKAnnotationView(annotation: a,
                                     reuseIdentifier: id)
            v.frame = CGRect(x: 0, y: 0, width: 26, height: 26)
            v.backgroundColor = a.isStart ? mint : .orange
            v.layer.cornerRadius = 13
            v.layer.borderColor = UIColor.white.cgColor
            v.layer.borderWidth = 2
            v.layer.shadowColor = UIColor.black.cgColor
            v.layer.shadowOpacity = 0.3
            v.layer.shadowRadius = 2
            v.layer.shadowOffset = CGSize(width: 0, height: 1)
            let label = UILabel(frame: v.bounds)
            label.text = a.isStart ? "起" : "终"
            label.font = .boldSystemFont(ofSize: 12)
            label.textColor = .white
            label.textAlignment = .center
            v.addSubview(label)
            v.canShowCallout = false
            return v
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

// MARK: - 行程曲线（速度/电量，自绘 Path，无第三方）
/// 速度 km/h 与电量 % 随时间两条曲线，面积填充，拖动看该点
/// 时间/速度/电量。旧行程无电量点如实提示不编造。
struct TripCurveCard: View {
    var trip: TripRecord
    @State private var sel: Int?

    private var speedPts: [(Date, Double)] {
        trip.points.compactMap { p in p.speedKmh.map { (p.t, $0) } }
    }
    private var socPts: [(Date, Double)] {
        trip.points.compactMap { p in p.soc.map { (p.t, $0) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("行程曲线").font(.headline).foregroundColor(Theme.ink)
            if speedPts.count < 2 {
                Text("轨迹点太少，画不出曲线。")
                    .font(.subheadline).foregroundColor(Theme.ink2)
            } else {
                curve(title: "速度", unit: "km/h", pts: speedPts,
                      color: Theme.mint, minZero: true)
                if socPts.count < 2 {
                    Text("旧行程未记录电量曲线（新行程会自动记录）。")
                        .font(.footnote).foregroundColor(Theme.ink3)
                } else {
                    curve(title: "电量", unit: "%", pts: socPts,
                          color: .orange, minZero: false)
                }
                if let sel, sel < trip.points.count {
                    let p = trip.points[sel]
                    Text(selText(p)).font(.caption)
                        .foregroundColor(Theme.ink2)
                } else {
                    Text("按住曲线拖动可看某一时刻的速度和电量。")
                        .font(.footnote).foregroundColor(Theme.ink3)
                }
            }
        }.card()
    }

    private func selText(_ p: TripTrackPoint) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        var s = f.string(from: p.t)
        if let v = p.speedKmh { s += " · \(Int(v.rounded())) km/h" }
        if let v = p.soc { s += " · 电量 \(Int(v.rounded()))%" }
        return s
    }

    private func curve(title: String, unit: String,
                       pts: [(Date, Double)], color: Color,
                       minZero: Bool) -> some View {
        let vals = pts.map(\.1)
        let lo = minZero ? 0 : max(0, (vals.min() ?? 0) - 2)
        let hi = max((vals.max() ?? 1), lo + 1)
        let t0 = pts.first!.0, t1 = pts.last!.0
        let span = max(t1.timeIntervalSince(t0), 1)
        let tf = DateFormatter(); tf.dateFormat = "HH:mm"
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                    .foregroundColor(Theme.ink)
                Spacer()
                Text("最高 \(Int((vals.max() ?? 0).rounded()))\(unit)"
                     + " · 最低 \(Int((vals.min() ?? 0).rounded()))\(unit)")
                    .font(.caption).foregroundColor(Theme.ink2)
            }
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let xy: (Int) -> CGPoint = { i in
                    CGPoint(
                        x: w * CGFloat(pts[i].0.timeIntervalSince(t0) / span),
                        y: h * CGFloat(1 - (pts[i].1 - lo) / (hi - lo)))
                }
                ZStack {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: h))
                        for i in pts.indices { path.addLine(to: xy(i)) }
                        path.addLine(to: CGPoint(x: w, y: h))
                        path.closeSubpath()
                    }.fill(color.opacity(0.18))
                    Path { path in
                        path.move(to: xy(0))
                        for i in pts.indices.dropFirst() {
                            path.addLine(to: xy(i))
                        }
                    }.stroke(color, lineWidth: 2)
                    if let sel {
                        // 选中点按时间映射到本曲线最近点
                        let target = trip.points.indices.contains(sel)
                            ? trip.points[sel].t : t0
                        let idx = pts.indices.min {
                            abs(pts[$0].0.timeIntervalSince(target))
                                < abs(pts[$1].0.timeIntervalSince(target))
                        } ?? 0
                        Circle().fill(color).frame(width: 8, height: 8)
                            .position(xy(idx))
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    let ratio = min(max(g.location.x / max(w, 1), 0), 1)
                    let target = t0.addingTimeInterval(span * Double(ratio))
                    sel = trip.points.indices.min {
                        abs(trip.points[$0].t.timeIntervalSince(target))
                            < abs(trip.points[$1].t.timeIntervalSince(target))
                    }
                })
            }.frame(height: 90)
            HStack {
                Text(tf.string(from: t0)).font(.caption2)
                    .foregroundColor(Theme.ink3)
                Spacer()
                Text(tf.string(from: t1)).font(.caption2)
                    .foregroundColor(Theme.ink3)
            }
        }
    }
}

// MARK: - 里程统计（今日/本周/本月/总 + 按天柱状图）
struct TripStatsCard: View {
    var trips: [TripRecord]
    @State private var days = 7

    private func sum(since: Date) -> Double {
        trips.filter { $0.start >= since }.reduce(0) { $0 + $1.distanceKm }
    }

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let week = cal.date(from: cal.dateComponents(
            [.yearForWeekOfYear, .weekOfYear], from: Date())) ?? today
        let month = cal.date(from: cal.dateComponents(
            [.year, .month], from: Date())) ?? today
        let total = trips.reduce(0) { $0 + $1.distanceKm }
        return VStack(alignment: .leading, spacing: 10) {
            Text("里程统计").font(.headline).foregroundColor(Theme.ink)
            HStack(spacing: 8) {
                stat("今日", sum(since: today))
                stat("本周", sum(since: week))
                stat("本月", sum(since: month))
                stat("总里程", total)
            }
            HStack(spacing: 8) {
                Text("按天里程").font(.subheadline)
                    .foregroundColor(Theme.ink2)
                Spacer()
                ForEach([7, 30], id: \.self) { d in
                    Button("近\(d)天") { days = d }
                        .font(.caption.weight(days == d ? .bold : .regular))
                        .foregroundColor(days == d ? Theme.mint : Theme.ink3)
                }
            }
            bars(cal: cal, today: today)
            Text("按行程出发日汇总，无记录的日子为 0。")
                .font(.footnote).foregroundColor(Theme.ink3)
        }.card()
    }

    private func stat(_ label: String, _ km: Double) -> some View {
        VStack(spacing: 2) {
            Text(String(format: "%.1f", km))
                .font(.headline).foregroundColor(Theme.ink)
            Text("\(label) km").font(.caption2)
                .foregroundColor(Theme.ink3)
        }.frame(maxWidth: .infinity)
    }

    private func bars(cal: Calendar, today: Date) -> some View {
        let dayList: [(Date, Double)] = (0..<days).reversed().map { back in
            let day = cal.date(byAdding: .day, value: -back, to: today)!
            let km = trips.filter {
                cal.isDate($0.start, inSameDayAs: day)
            }.reduce(0) { $0 + $1.distanceKm }
            return (day, km)
        }
        let maxKm = max(dayList.map(\.1).max() ?? 1, 1)
        let f = DateFormatter(); f.dateFormat = "M/d"
        return HStack(alignment: .bottom, spacing: days == 7 ? 10 : 3) {
            ForEach(Array(dayList.enumerated()), id: \.offset) { _, item in
                VStack(spacing: 3) {
                    if days == 7 {
                        Text(item.1 > 0
                             ? String(format: "%.0f", item.1) : "0")
                            .font(.caption2).foregroundColor(Theme.ink2)
                    }
                    RoundedRectangle(cornerRadius: 3)
                        .fill(item.1 > 0 ? Theme.mint : Theme.tile)
                        .frame(height: max(3, 80 * item.1 / maxKm))
                    if days == 7 || cal.component(.day, from: item.0) % 5 == 0 {
                        Text(f.string(from: item.0))
                            .font(.system(size: 9))
                            .foregroundColor(Theme.ink3)
                            .lineLimit(1).fixedSize()
                    } else {
                        Text(" ").font(.system(size: 9))
                    }
                }.frame(maxWidth: .infinity)
            }
        }.frame(height: days == 7 ? 118 : 100, alignment: .bottom)
    }
}
