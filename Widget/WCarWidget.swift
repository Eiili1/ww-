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
/// - 点按轻震动（意图里 soft 低强度）+ 单钮动画过渡：每个钮有各自
///   点按计数，只递增被点的钮，动画触发值只变那一个，其它钮不动
/// - 锁车/空调图标乐观切换，执行中防重复点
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
        // 小组件自拉云端车况（2026-12-18）：以前只读 App 写的快照、
        // 30 分钟重排，行驶中自动锁车等车端变化要等开 App 手动刷新
        // 才同步。现在每次 timeline 先拉一次真值（5 秒超时退回快照），
        // 1 分钟后请求系统再排（5 分钟→2 分钟→1 分钟，v1.4.5
        // Yard 要求再快一点）。如实说：这是向系统申请的最早
        // 重排时间，WidgetKit 有预算、系统可能推迟，做不到秒级
        // 实时；再短只会更快耗光预算被系统拉得更长。软件打开/
        // 切后台/重要变化时 App 主动 reload，不受此间隔限制。
        Task {
            let snap = await Self.fetchFreshSnapshot()
            Self.finish(snap: snap, completion: completion)
        }
    }

    private static func fetchFreshSnapshot() async -> CarSnapshot {
        var snap = CarSnapshot.load()
        let vin = Prefs.vin, token = Keychain.get("tspToken")
        guard snap.ready == true, !vin.isEmpty, !token.isEmpty else { return snap }
        let fetched: CarState? = await withTaskGroup(of: CarState?.self) { group in
            group.addTask {
                guard let r = try? await ArcApi.carState(vin: vin, token: token),
                      r.ok else { return nil }
                return CarState.parse(r.json)
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let st = fetched else { return snap }
        // 拉云端这几秒里 App/小组件可能刚下发指令写了乐观状态
        // （锁车/后备箱等）：以最新快照为底合并，只覆盖云端字段，
        // 保留最新快照的保护表/pending/后备箱/提示。以前直接拿
        // 拉取前的旧快照保存，会把刚点的锁车/后备箱打回旧状态，
        // 表现为小组件与软件锁车、后备箱状态不一致。
        snap = CarSnapshot.load()
        snap.soc = st.soc.map { $0.rounded() } ?? snap.soc
        snap.rangeKm = st.rangeKm.map { $0.rounded() } ?? snap.rangeKm
        snap.odoKm = st.odoKm.map { $0.rounded() } ?? snap.odoKm
        snap.locked = st.locked ?? snap.locked
        // 车辆上报时间必须同步：以前自拉只更新 updatedAt 不写它，
        // lockStateStale 永远判过期（状态行常显待确认、旧逻辑还把
        // 解锁改发锁车），只有进一次 App 刷新才恢复。
        snap.vehicleReportedAt = st.reportedAt ?? snap.vehicleReportedAt
        snap.acOn = st.acOn ?? snap.acOn
        snap.windowOpen = st.windowOpen ?? snap.windowOpen
        // 充电功率模块字段（v1.5.1 纯文字）：小组件自拉
        // 同步实时/需求功率、剩余、上限，未充电清空隐藏。
        if st.charging != nil {
            snap.updateChargeFields(charging: st.charging,
                                    powerKw: st.effectivePowerKw,
                                    demandKw: st.chargeDemandKw,
                                    leftMin: st.chargeLeftMin,
                                    limit: st.chargeLimit)
        }
        snap.charging = st.charging ?? snap.charging
        snap.speedKmh = st.speedKmh.map { $0.rounded() } ?? snap.speedKmh
        snap.tiresKpa = st.tiresKpa.map { $0.map { $0.rounded() } }
        // 刚下发指令的保护期内不让云端旧值覆盖下发值
        let now = Date()
        if let values = snap.controlGuardValues, let untils = snap.controlGuardUntil {
            for (key, value) in values where (untils[key] ?? .distantPast) > now {
                switch key {
                case "lock": snap.locked = value
                case "ac": snap.acOn = value
                case "window": snap.windowOpen = value
                case "trunk": snap.trunkOpen = value
                default: break
                }
            }
        }
        // 后备箱云端无字段、只靠下发乐观值：车已行驶（>5km/h）
        // 后备箱必然关着，清掉残留的「已开」（保护期内刚下发开
        // 后备箱除外，上面保护已覆盖）。手动关后备箱再开车，
        // 小组件不再一直假显已开。
        let trunkGuarded = (snap.controlGuardUntil?["trunk"] ?? .distantPast) > now
        if !trunkGuarded, (st.speedKmh ?? 0) > 5 {
            snap.trunkOpen = false
        }
        snap.updatedAt = now
        snap.save()
        return snap
    }

    private static func finish(snap: CarSnapshot,
                               completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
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
        let next = Calendar.current.date(byAdding: .minute, value: 1,
                                         to: now) ?? now
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

struct WCarWidgetView: View {
    var entry: Entry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    private let mint = Color(red: 0.122, green: 0.659, blue: 0.482)
    private let orange = Color(red: 0.949, green: 0.545, blue: 0.106)
    private let red = Color(red: 0.91, green: 0.42, blue: 0.38)

    private var snap: CarSnapshot { entry.snap }
    private var ready: Bool { snap.ready == true }
    /// 深色底（强制深色/系统深色）用白字，浅色一律深字深图标。
    /// 以前透明外观强制白字，浅色壁纸/浅色模式下白字看不清。
    private var darkBg: Bool { forceDark || scheme == .dark }
    private var ink: Color { darkBg ? .white : .black }
    private var ink2: Color { ink.opacity(darkBg ? 0.78 : 0.68) }
    private var buttonBg: Color {
        transparent
            ? (darkBg ? Color.white.opacity(0.18) : Color.black.opacity(0.08))
            : ink.opacity(0.08)
    }
    private var isSmall: Bool { family == .systemSmall }
    private var isMedium: Bool { family == .systemMedium }
    private var style: String { snap.widgetStyle ?? "smart" }
    /// 本尺寸自定义配置（样式/车图与按钮大小/显示开关）
    private var cfg: WidgetSizeConfig {
        snap.widgetConfig(size: isSmall ? "small"
                          : (isMedium ? "medium" : "large"))
    }
    private func shows(_ key: String) -> Bool { cfg.shows(key) }
    private var carScale: CGFloat { cfg.carScaleValue }
    private var btnScale: CGFloat { mcfg.module("buttons").scaleValue }
    private var carDX: CGFloat { cfg.carDX }
    private var carDY: CGFloat { cfg.carDY }
    private var btnDY: CGFloat { cfg.buttonDY }
    private var dataScale: CGFloat { cfg.dataScaleValue }
    private var dataDX: CGFloat { cfg.dataDX }
    private var dataDY: CGFloat { cfg.dataDY }
    private var transparent: Bool { style == "transparent" }
    private var forceDark: Bool { style == "dark" }
    private var pending: Bool {
        // 用条目时间判断，timeline 预排的到期条目才能正确切换状态
        if let until = snap.pendingUntil { return until > entry.date }
        return false
    }

    var body: some View {
        // v1.5.64：明确点按打开地址。此前没写 widgetURL、靠系统
        // 默认打开，点车图等非按钮区有时没反应。根视图统一挂
        // wcar://open，桌面小/中/大与锁屏三种尺寸、所有样式
        // （含旧布局）都覆盖；快捷按钮 Button(intent:) 在自己
        // 格子内仍优先执行指令、不打开软件。scheme 已在
        // project.yml 的 CFBundleURLTypes 注册（wcar）。
        Group {
            if family == .accessoryCircular || family == .accessoryRectangular
                || family == .accessoryInline {
                accessoryBody
            } else {
                moduleBody
            }
        }
        .widgetURL(URL(string: "wcar://open"))
    }

    /// 锁屏小组件（新增尺寸）：圆形电量环 / 矩形电量+锁状态 / 内联一行
    @ViewBuilder private var accessoryBody: some View {
        let soc = snap.soc.map { Int($0.rounded()) }
        switch family {
        case .accessoryCircular:
            Gauge(value: min(max(snap.soc ?? 0, 0), 100), in: 0...100) {
                Image(systemName: snap.charging == true ? "bolt.fill" : "car.fill")
            } currentValueLabel: {
                Text(soc.map { "\($0)" } ?? "--")
            }
            .gaugeStyle(.accessoryCircular)
            .containerBackground(for: .widget) { Color.clear }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: snap.charging == true ? "bolt.fill" : "car.fill")
                    Text(soc.map { "\($0)% · \(Int((snap.rangeKm ?? 0).rounded()))km" } ?? "--%")
                        .font(.headline)
                }
                Text(statusText).font(.caption2).lineLimit(1)
            }
            .containerBackground(for: .widget) { Color.clear }
        default:
            Label(soc.map { "电量 \($0)% \(snap.locked == true ? "已锁" : "未锁")" } ?? "W控车",
                  systemImage: snap.charging == true ? "bolt.fill" : "car.fill")
                .containerBackground(for: .widget) { Color.clear }
        }
    }

    // MARK: - 模块化渲染（v1.3.0，v1.4.9 关互锁）
    // 与软件内预览共用 WidgetModules 设计坐标：三层不变
    // （背景最下、车图中间、功能模块最上），功能模块之间
    // 可以互相重叠；旧配置只在出界时渲染前收回画布内。

    private var sizeKey: String {
        isSmall ? "small" : (isMedium ? "medium" : "large")
    }
    private var mcfg: WidgetSizeConfig {
        cfg.sanitized(size: sizeKey, layout: layout)
    }
    /// 快捷按钮模块基础高（按钮高度 = 基础高 × 模块尺寸）
    private var btnBaseHeight: CGFloat {
        switch layout {
        case "capsule": return 38
        case "ticket": return 32
        case "tire": return 44
        default: return isMedium ? 34 : (isSmall ? 36 : 40)
        }
    }

    private var moduleBody: some View {
        GeometryReader { g in
            let canvas = WidgetModules.canvas(size: sizeKey)
            let sx = g.size.width / canvas.width
            let sy = g.size.height / canvas.height
            let rects = WidgetModules.rects(size: sizeKey, layout: layout,
                                            cfg: mcfg)
            ZStack(alignment: .topLeading) {
                // 装饰层（斜切面/胎压面板/齿孔）只画不抢点按
                decoration(canvas: canvas, sx: sx, sy: sy)
                    .allowsHitTesting(false)
                // 车图最下层先画，其他模块都在它上方
                ForEach(["car"] + WidgetModules.order.filter { $0 != "car" },
                        id: \.self) { key in
                    if let r = rects[key] {
                        let sr = CGRect(x: r.minX * sx, y: r.minY * sy,
                                        width: r.width * sx,
                                        height: r.height * sy)
                        moduleView(key, rect: sr, sx: sx)
                            .frame(width: sr.width, height: sr.height)
                            .position(x: sr.midX, y: sr.midY)
                            // 三层：车图中间层不抢点按，功能模块
                            // 永远在车图上可见。v1.5.64：只有快捷
                            // 按钮模块可点，其余展示模块（电量/
                            // 续航/充电/位置/反馈/胎压）全部不抢
                            // 点按——此前它们的大框（含未充电时
                            // 透明的充电框）压在放大后的车图上
                            // 吞掉点按，点车图打不开软件。未同步
                            // 时按钮区是提示文字，同样放行点按
                            // 打开软件刷新。
                            .zIndex(key == "car" ? 0 : 1)
                            .allowsHitTesting(key == "buttons" && ready)
                    }
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
        }
        .shadow(color: (transparent && darkBg) ? .black.opacity(0.45) : .clear,
                radius: (transparent && darkBg) ? 3 : 0, y: 1)
        .containerBackground(for: .widget) {
            if transparent {
                Color.clear
            } else if layout == "capsule" && !darkBg {
                LinearGradient(colors: [Color(red: 0.93, green: 0.97, blue: 0.98),
                                        .white],
                               startPoint: .topLeading,
                               endPoint: .bottomTrailing)
            } else if darkBg {
                Color.black
            } else {
                Color.white
            }
        }
    }

    @ViewBuilder
    private func decoration(canvas: CGSize, sx: CGFloat, sy: CGFloat) -> some View {
        if layout == "diagonal" {
            Path { p in
                p.move(to: CGPoint(x: canvas.width * 0.42 * sx,
                                   y: canvas.height * sy))
                p.addLine(to: CGPoint(x: canvas.width * sx,
                                      y: canvas.height * 0.08 * sy))
                p.addLine(to: CGPoint(x: canvas.width * sx,
                                      y: canvas.height * sy))
                p.closeSubpath()
            }
            .fill(LinearGradient(colors: [mint.opacity(0.45),
                                          Color(red: 0.55, green: 0.92,
                                                blue: 0.78)],
                                 startPoint: .top, endPoint: .bottom))
            Path { p in
                p.move(to: CGPoint(x: canvas.width * 0.18 * sx,
                                   y: canvas.height * sy))
                p.addLine(to: CGPoint(x: canvas.width * 0.78 * sx, y: 0))
                p.addLine(to: CGPoint(x: canvas.width * sx, y: 0))
                p.addLine(to: CGPoint(x: canvas.width * 0.42 * sx,
                                      y: canvas.height * sy))
                p.closeSubpath()
            }.fill(mint.opacity(0.14))
        } else if layout == "tire" {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(darkBg ? Color(red: 0.10, green: 0.23, blue: 0.20)
                             : Color(red: 0.90, green: 0.96, blue: 0.94))
                .frame(width: 140 * sx, height: 302 * sy)
                .position(x: 84 * sx, y: 165 * sy)
            VStack(spacing: 0) {
                HStack { tirePill(0); Spacer(); tirePill(1) }
                Spacer()
                HStack {
                    wheelMark(0); Spacer(); wheelMark(1)
                }.frame(height: 24)
                Spacer()
                HStack {
                    wheelMark(2); Spacer(); wheelMark(3)
                }.frame(height: 24)
                Spacer()
                HStack { tirePill(2); Spacer(); tirePill(3) }
                Text(tireAllNormal ? "胎压正常" : "胎压待确认")
                    .font(.caption)
                    .foregroundColor(darkBg ? .white.opacity(0.85) : ink2)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(width: 140 * sx, height: 302 * sy)
            .position(x: 84 * sx, y: 165 * sy)
        } else if layout == "ticket" {
            VStack(spacing: 5) {
                ForEach(0..<13, id: \.self) { _ in
                    Circle().fill(ink.opacity(0.22)).frame(width: 3, height: 3)
                }
            }
            .position(x: 208 * sx, y: canvas.height * sy / 2)
        }
    }

    @ViewBuilder
    private func moduleView(_ key: String, rect: CGRect,
                            sx: CGFloat) -> some View {
        let m = mcfg.module(key)
        let k = m.scaleValue * sx
        switch key {
        case "soc":
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(socText)
                        .font(.system(size: (isSmall ? 30
                                             : (layout == "tire" ? 30 : 32)) * k * m.fontScaleValue,
                                      weight: m.fontWeight, design: .rounded))
                        .foregroundColor(ink)
                    Text("%")
                        .font(.system(size: 15 * k * m.fontScaleValue, weight: m.fontWeight,
                                      design: .rounded))
                        .foregroundColor(ink2)
                    if snap.charging == true {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 11 * k, weight: .semibold))
                            .foregroundColor(mint)
                    }
                }.lineLimit(1).minimumScaleFactor(0.5)
                if shows("bar")
                    && ["classic", "capsule", "ticket"].contains(layout) {
                    if layout == "classic" {
                        ZStack(alignment: .leading) {
                            Capsule().fill(ink.opacity(0.12))
                                .frame(width: rect.width, height: 5)
                            Capsule().fill(lowSoc ? red : mint)
                                .frame(width: max(rect.width
                                    * CGFloat(min(max(snap.soc ?? 0, 0), 100)) / 100, 5),
                                       height: 5)
                        }
                    } else {
                        dottedBar(total: rect.width)
                    }
                }
            }
            .frame(width: rect.width, height: rect.height, alignment: .leading)
        case "range":
            VStack(alignment: .leading, spacing: 1) {
                Text(rangeText)
                    .font(.system(size: 15 * k * m.fontScaleValue, weight: m.fontWeight,
                                  design: .rounded))
                    .foregroundColor(layout == "diagonal" ? ink : ink2)
                    .lineLimit(1).minimumScaleFactor(0.5)
                if layout == "diagonal" {
                    Text("可续航里程").font(.caption2).foregroundColor(ink2)
                        .lineLimit(1).minimumScaleFactor(0.5)
                } else if layout == "sticker" && shows("tire") {
                    Text(actionText != " " ? actionText
                         : "胎压 \(tireBarText(0)) bar")
                        .font(.system(size: 11 * k, design: .rounded))
                        .foregroundColor(actionText != " " ? actionColor : ink2)
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
            }
            .frame(width: rect.width, height: rect.height, alignment: .leading)
        case "car":
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if layout == "tire" {
                        if let img = CarTopImage.top(isT5: Prefs.isT5,
                                                     dark: darkBg) {
                            Image(uiImage: img).resizable().scaledToFit()
                        }
                    } else if let img = CustomCarImage.load(isT5: Prefs.isT5)
                        ?? (Prefs.isT5 ? CarT5Image.front45
                            : (darkBg ? CarFront45Image.front45Dark
                                      : CarFront45Image.front45)) {
                        Image(uiImage: img).resizable().scaledToFit()
                            .shadow(color: layout == "sticker" ? .white : .clear,
                                    radius: 0, x: 0, y: -2)
                            .shadow(color: layout == "sticker" ? .white : .clear,
                                    radius: 0, x: 0, y: 2)
                            .rotationEffect(.degrees(layout == "sticker" ? -2 : 0))
                    }
                }
                .frame(width: rect.width, height: rect.height)
                if layout == "ticket" {
                    Text(snap.locked == true ? "已锁车" : "未锁车")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(snap.locked == true ? mint : orange)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 5)
                            .stroke(snap.locked == true ? mint : orange,
                                    lineWidth: 1.4))
                        .rotationEffect(.degrees(-10))
                }
            }
        case "charge":
            // 中号充电功率（v1.5.1 纯文字）：真充电才显示，
            // 未充电整模块隐藏不占位；背景透明、无卡片底。
            if snap.charging == true {
                ChargeTextModuleView(
                    powerKw: snap.chargePowerKw,
                    demandKw: snap.chargeDemandKw,
                    leftMin: snap.chargeLeftMin,
                    limit: snap.chargeLimit,
                    ink: ink, ink2: ink2, accent: mint, k: k,
                    fontScale: m.fontScaleValue)
                    .frame(width: rect.width, height: rect.height,
                           alignment: .topLeading)
            } else {
                Color.clear
                    .frame(width: rect.width, height: rect.height)
            }
        case "location":
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 10 * k, weight: .semibold))
                        .foregroundColor(mint)
                    Text(snap.address?.isEmpty == false
                         ? snap.address! : "位置未知，打开 App 刷新")
                        .font(.system(size: 12 * k))
                        .foregroundColor(ink2).lineLimit(1)
                        .truncationMode(.tail).minimumScaleFactor(0.5)
                }
                if family == .systemLarge && shows("odo") {
                    Text(snap.odoKm.map { "总里程 \(Int($0.rounded())) km" }
                         ?? "总里程 --")
                        .font(.system(size: 12 * k))
                        .foregroundColor(ink2).lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
            .frame(width: rect.width, height: rect.height, alignment: .leading)
        case "tire":
            TireModuleView(tiresKpa: snap.tiresKpa,
                           style: m.tireStyleValue,
                           ink: ink, ink2: ink2, red: red, k: k)
                .frame(width: rect.width, height: rect.height,
                       alignment: .leading)
        case "buttons":
            moduleButtons(rect: rect, sx: sx)
        default:
            moduleFeedback(rect: rect, k: k)
        }
    }

    @ViewBuilder
    private func moduleFeedback(rect: CGRect, k: CGFloat) -> some View {
        if layout == "sticker" {
            HStack(spacing: 4) {
                Image(systemName: snap.locked == true
                      ? "lock.fill" : "lock.open.fill")
                    .font(.system(size: 11 * k, weight: .bold))
                Text((snap.locked == true ? "锁车" : "未锁")
                     + ((snap.vehicleReportedAt ?? snap.updatedAt)
                        .map { " · \($0.formatted(.dateTime.hour().minute()))" }
                        ?? ""))
                    .font(.system(size: 12 * k, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .foregroundColor(snap.locked == true ? mint : orange)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background((snap.locked == true ? mint : orange).opacity(0.16))
            .clipShape(Capsule())
            .rotationEffect(.degrees(-3))
            .frame(width: rect.width, height: rect.height, alignment: .leading)
        } else if layout == "tire" {
            VStack(spacing: 8) {
                if shows("status") {
                    statusCard(icon: snap.locked == true
                               ? "lock.fill" : "lock.open.fill",
                               text: (snap.locked == true ? "已锁车" : "未锁车")
                                   + (snap.lockStateStale ? "（待确认）" : ""),
                               tint: snap.locked == true ? mint : orange, k: k)
                    statusCard(icon: "fan.fill",
                               text: snap.acOn == true
                                   ? "空调开" + (snap.insideTemp
                                       .map { " · \(Int($0.rounded()))°C" } ?? "")
                                   : "空调关",
                               tint: snap.acOn == true ? mint : ink2, k: k)
                }
                if actionText != " " {
                    Text(actionText).font(.caption)
                        .foregroundColor(actionColor).lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 0)
            }
            .frame(width: rect.width, height: rect.height)
        } else if layout == "diagonal" {
            HStack(spacing: 5) {
                Circle().fill(lowSoc ? red : mint).frame(width: 7, height: 7)
                Text(snap.charging == true ? "充电中"
                     : (lowSoc ? "电量偏低" : "续航充足"))
                    .font(.system(size: 12 * k)).foregroundColor(ink2)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Spacer(minLength: 0)
                Text(snap.locked == true ? "已锁车" : "未锁车")
                    .font(.system(size: 12 * k)).foregroundColor(ink2)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .frame(width: rect.width, height: rect.height)
        } else {
            // 回执产生时反馈模块先显回执（成功绿/失败红），
            // 几秒消失后恢复已驻车/已锁车；胎压在同一模块右侧
            // v1.5.62：虚线框按平时短状态贴合（96pt），点快捷
            // 按钮后反馈变长（如「没拉到最新锁状态，未下发
            // 指令」）时文字自适应向右伸出框外完整显示、不
            // 截断不缩小，只受小组件边缘裁剪。
            Text(actionText != " " ? actionText : statusText)
                .font(.system(size: 12 * k))
                .foregroundColor(actionText != " " ? actionColor : ink2)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .frame(width: rect.width, height: rect.height,
                       alignment: .leading)
        }
    }

    /// 快捷按钮小模块格子（空格保留占位，位置不乱）
    private var buttonSlots: [String?] {
        WidgetModules.buttonSlots(size: sizeKey, layout: layout,
                                  cfg: mcfg, fallback: snap.widgetButtons)
    }

    @ViewBuilder
    private func moduleButtons(rect: CGRect, sx: CGFloat) -> some View {
        let spacing = mcfg.module("buttons").spacingValue * sx
        let slots = buttonSlots
        if !ready {
            Text("打开 W控车刷新车况后同步")
                .font(.caption).foregroundColor(ink2).lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: rect.width, height: rect.height,
                       alignment: .leading)
        } else if layout == "tire" {
            VStack(spacing: spacing) {
                HStack(spacing: spacing) {
                    ForEach(Array(slots.prefix(2).enumerated()),
                            id: \.offset) { _, key in
                        slotButton(key, capsule: true)
                    }
                }
                HStack(spacing: spacing) {
                    ForEach(Array(slots.dropFirst(2).enumerated()),
                            id: \.offset) { _, key in
                        slotButton(key, capsule: true)
                    }
                }
            }
            .frame(width: rect.width, height: rect.height)
        } else if layout == "capsule" {
            HStack(spacing: spacing) {
                ForEach(Array(slots.enumerated()), id: \.offset) { _, key in
                    slotButton(key, capsule: true)
                }
            }
            .frame(width: rect.width, height: rect.height)
        } else if layout == "ticket" {
            HStack(spacing: spacing) {
                ForEach(Array(slots.enumerated()), id: \.offset) { _, key in
                    slotButton(key, capsule: true)
                }
                if let t = snap.vehicleReportedAt ?? snap.updatedAt {
                    Text("更新于 \(t.formatted(.dateTime.hour().minute()))")
                        .font(.caption2).foregroundColor(ink2).lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .allowsHitTesting(false)  // 按钮模块内的纯文字不抢点按
                }
            }
            .frame(width: rect.width, height: rect.height)
        } else if layout == "sticker" {
            HStack(spacing: spacing) {
                ForEach(Array(slots.enumerated()), id: \.offset) { _, key in
                    slotButton(key, capsule: false)
                }
            }
            .frame(width: rect.width, height: rect.height)
        } else {
            HStack(spacing: spacing) {
                ForEach(Array(slots.enumerated()), id: \.offset) { _, key in
                    slotButton(key, capsule: false)
                }
            }
            .frame(width: rect.width, height: rect.height)
        }
    }

    /// 一个按钮格子：有功能画按钮，空格只占位不画（位置保留）
    @ViewBuilder
    private func slotButton(_ key: String?, capsule: Bool) -> some View {
        if let key {
            if capsule {
                capsuleButton(key, baseHeight: btnBaseHeight).id(key)
            } else {
                button(for: key).id(key)
            }
        } else {
            // 空格只占位：透明色块本身也可被点中，必须放行，
            // 否则空格压住车图时点那里打不开软件
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
        }
    }

    private var homeBody: some View {
        // 中号加实时位置行：整体行高/间距收紧一档塞下地址，
        // 小号不显示地址保持原布局，大号地址+里程不变
        VStack(alignment: .leading, spacing: isMedium ? 4 : 6) {
            headerRow
                .frame(height: (isSmall ? 56 : (isMedium ? 62 : 66))
                       * max(1, carScale * 0.92))
            if shows("bar") {
                progressBar
                    .frame(height: isMedium ? 4 : 5)
            }
            if isMedium {
                // 胎压与左侧两行同排对齐：第一行对「已驻车」行，
                // 第二行对地址行（行高/间距与左侧一致，不再靠叠加偏移猜）
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 4) {
                        if shows("status") || actionText != " " { statusRow }
                        if shows("address") { addressRow }
                    }
                    Spacer(minLength: 0)
                    if shows("tire") { tireTempInfo }
                }
            } else if shows("status") || actionText != " " {
                statusRow
            }
            if family == .systemLarge {
                if shows("address") { addressRow }
                if shows("odo") {
                    Text(snap.odoKm.map { "总里程 \(Int($0.rounded())) km" } ?? "总里程 --")
                        .font(.caption).foregroundColor(ink2).lineLimit(1)
                        .frame(height: 16, alignment: .leading)
                }
                Spacer(minLength: 0)
            }
            // 快捷按钮往下挪：回执已挪到状态行（见 statusRow），
            // 底部不再留回执占位行，剩余高度给按钮上方，
            // 上方车图区随之放大（headerRow 高度已加）
            Spacer(minLength: 2)
            if ready && shows("buttons") {
                buttonRow
                    .frame(height: btnBaseHeight * btnScale)
                    .offset(x: cfg.buttonDX, y: btnDY)
            } else if !ready {
                Text("打开 W控车刷新车况后同步")
                    .font(.caption)
                    .foregroundColor(ink2)
                    .lineLimit(1)
                    .frame(height: isMedium ? 36 : 40, alignment: .leading)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isMedium ? 8 : 10)
        // 透明外观只在深色（白字）时加阴影托字，浅色深字不加
        .shadow(color: (transparent && darkBg) ? .black.opacity(0.45) : .clear,
                radius: (transparent && darkBg) ? 3 : 0, y: 1)
        .containerBackground(for: .widget) {
            if transparent {
                Color.clear
            } else if forceDark || scheme == .dark {
                Color.black   // 纯黑，与 App 深色底一致
            } else {
                Color.white
            }
        }
    }

    /// 状态行（已驻车/已锁车/更新于）：中号与胎压第一行对齐。
    /// 回执（执行中/成功/失败）产生时让位先显回执（成功绿/失败红），
    /// 回执几秒消失后恢复已驻车/已锁车；底部不再单独留回执占位行。
    private var statusRow: some View {
        let showingAction = actionText != " "
        return Text(showingAction ? actionText : statusText)
            .font(isSmall ? .caption2 : .caption)
            .minimumScaleFactor(0.8)
            .foregroundColor(showingAction ? actionColor : ink2)
            .lineLimit(1)
            .frame(height: isMedium ? 14 : 16, alignment: .leading)
    }

    /// 中号车图下空白：四轮胎压（bar，异常红字）。
    /// 两行行高 14 + 间距 4，与左侧状态行/地址行逐行对齐。
    /// 车内/车外温度不显示（Yard 2026-12-16：不用显示，占地方）
    private var tireTempInfo: some View {
        let tires = snap.tiresKpa ?? []
        func bar(_ i: Int) -> String {
            guard i < tires.count, let v = tires[i] else { return "--" }
            return String(format: "%.2f", v / 100)
        }
        func warn(_ i: Int) -> Bool {
            guard i < tires.count, let v = tires[i] else { return false }
            return v < 200 || v > 320  // 定版: 超过3.2bar才红
        }
        return VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Text("胎压").foregroundColor(ink2)
                Text(bar(0)).foregroundColor(warn(0) ? red : ink)
                Text(bar(1)).foregroundColor(warn(1) ? red : ink)
            }
            .frame(height: 14, alignment: .trailing)
            HStack(spacing: 6) {
                Text("bar").foregroundColor(ink2)
                Text(bar(2)).foregroundColor(warn(2) ? red : ink)
                Text(bar(3)).foregroundColor(warn(3) ? red : ink)
            }
            .frame(height: 14, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .medium, design: .rounded))
        .lineLimit(1)
        .frame(width: 118, alignment: .trailing)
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
                if shows("soc") {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    // 百分号改小（跟主页 hero 一样）：数字大、% 小一号次级色，
                    // 基线对齐。以前单个 Text 同字号，% 太大抢眼。
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(snap.soc.map { "\(Int($0.rounded()))" } ?? "--")
                            .font(.system(size: isSmall ? 25 : (isMedium ? 30 : 34),
                                          weight: cfg.socFontWeight, design: .rounded))
                            .foregroundColor(ink)
                        Text("%")
                            .font(.system(size: isSmall ? 12 : (isMedium ? 14 : 16),
                                          weight: cfg.socFontWeight, design: .rounded))
                            .foregroundColor(ink2)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(1)
                    // 电池符号去掉（Yard 2026-12-16）；只保留充电中闪电，
                    // 未充电不留空位，布局自然收紧
                    if snap.charging == true {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: isSmall ? 10 : 11, weight: .semibold))
                            .foregroundColor(mint)
                    }
                }
                }
                if shows("range") {
                    Text(snap.rangeKm.map { "\(Int($0.rounded())) km" } ?? "-- km")
                        .font(.system(size: isSmall ? 13 : 15, weight: .medium, design: .rounded))
                        .minimumScaleFactor(0.8)
                        .foregroundColor(ink2)
                        .lineLimit(1)
                        .scaleEffect(cfg.rangeScaleValue, anchor: .leading)
                        .offset(x: cfg.rangeDX, y: cfg.rangeDY)
                }
            }
            .scaleEffect(dataScale, anchor: .leading)
            .offset(x: dataDX, y: dataDY)
            .frame(width: isSmall ? 58 : nil, alignment: .leading)
            Spacer(minLength: 0)
            // 用户自制车图（3D 页皮肤/涂鸦保存，App Group）按车型优先
            if shows("car"), let img = CustomCarImage.load(isT5: Prefs.isT5)
                ?? (Prefs.isT5 ? CarT5Image.front45
                    : (darkBg ? CarFront45Image.front45Dark : CarFront45Image.front45)) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    // 车图宽高比约 1.89：中号旧框 184×66 里实际车宽
                    // 只有约 124、居中留白显太靠左，右移 16 又有裁右
                    // 风险。改适中尺寸贴右：小号布局框 76、视觉放大
                    // 到约 82 宽右移 1（v1.1.62 左移一点，右端不裁右、
                    // 左端不压 58 宽数据区）；中号框收至 132×66，
                    // 实际车宽约 124 由 Spacer 推贴右再右移 5、下移 8，整车
                    // 完整不裁右。scaledToFit 等比不拉伸。
                    // 回执占位行取消后车图区放大：默认图与自定义图
                    // 同一显示框、scaledToFit 同比例完整显示不裁剪
                    .frame(width: (isSmall ? 84 : (isMedium ? 146 : 160)) * carScale,
                           height: (isSmall ? 58 : (isMedium ? 73 : 64)) * carScale)
                    .scaleEffect(isSmall ? 88.0 / 84.0 : 1)
                    .offset(x: (isSmall ? 1 : (isMedium ? 5 : 0)) + carDX,
                            y: (isSmall ? 3 : (isMedium ? 4 : 5)) + carDY)
            }
        }
    }

    /// 固定宽度进度条（不用 GeometryReader，避免归档渲染问题）
    private var progressBar: some View {
        // 电量条缩短（比原 232 更短）：右端到近车头为止，
        // 不伸到车模下方、不与车模重合
        let total: CGFloat = isSmall ? 100 : (isMedium ? 190 : 255)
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
        s += (snap.locked == true ? " · 已锁车" : " · 未锁车") + (snap.lockStateStale ? "（待确认）" : "")
        if snap.acOn == true { s += " · 空调开" }
        if let t = snap.vehicleReportedAt ?? snap.updatedAt {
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
        (actionText.contains("成功") || actionText.contains("已下发"))
            ? mint : (pending ? ink2 : red)
    }

    /// 某个钮是否正在执行（pendingKey 形如 "20:C1"）。
    /// 执行中的钮薄荷高亮，寻车这种无状态钮也有即时反馈；
    /// 只高亮被点的钮，不串到空调等其它钮。
    private func isPending(_ key: String) -> Bool {
        guard pending, let pk = snap.pendingKey else { return false }
        let cmd = ["lock": "4", "unlock": "4", "lockonly": "4",
                   "ac": "2", "trunk": "20",
                   "find": "5", "window": "6"][key] ?? ""
        return pk.hasPrefix(cmd + ":")
    }

    /// 软件内自定义的按钮顺序；小号取前 3 个，中号/大号取前 4 个
    private var buttonKeys: [String] {
        let all = ["lock", "unlock", "lockonly", "ac", "trunk", "find", "window"]
        var keys = (snap.widgetButtons ?? ["lock", "ac", "trunk", "find"])
            .filter { all.contains($0) }
        if keys.isEmpty { keys = ["lock", "ac", "trunk", "find"] }
        return Array(keys.prefix(isSmall ? 3 : 4))
    }

    /// 某个钮的点按计数（单钮动画触发值）。
    /// 以前整组钮共用 symbol 替换动画，timeline 一刷新全组一起动，
    /// 点后备箱/寻车空调风扇也跟着动画，像串钮。现在每个钮计数独立，
    /// 只递增被点的钮，其它钮触发值不变、保持静止。
    private func tapCount(_ key: String) -> Int {
        snap.widgetTapCounts?[key] ?? 0
    }

    private var buttonRow: some View {
        HStack(spacing: 8) {
            ForEach(buttonKeys, id: \.self) { key in
                // 固定 id：timeline 刷新时每个钮身份不变，
                // 状态变化只落到被点的钮，不串动画到空调钮
                button(for: key).id(key)
            }
        }
        // 不再整组关动画：动画只挂在单个钮上、触发值只含该钮
        // 自己的状态与点按计数（见 iconButton/trunkButton/windowButton）
    }

    @ViewBuilder
    private func button(for key: String) -> some View {
        switch key {
        case "ac":
            iconButton(key: "ac", icon: "fan.fill",
                       active: snap.acOn == true || isPending("ac"),
                       intent: AcCarIntent(on: snap.acOn != true))
        case "trunk":
            // 后备箱原图裁切图标：关=尾盖齐平跟随 ink（浅黑/深白），开=薄荷绿尾盖上掀+箭头
            // （Shared/TrunkIcon.swift，SF 图标太像普通车，模棱两可）
            trunkButton(open: snap.trunkOpen == true)
        case "find":
            iconButton(key: "find", icon: "speaker.wave.2.fill",
                       active: isPending("find"),
                       intent: FindCarIntent())
        case "unlock":
            // 单独解锁（v1.5.45 Yard 定）：只发解锁，已解锁不重复下发
            // （执行时拉最新状态判定，见 WidgetControl.run）；已解锁时绿色提醒
            iconButton(key: "unlock", icon: "lock.open.fill",
                       active: isPending("unlock"),
                       intent: LockCarIntent(lock: false, source: "unlock"))
        case "lockonly":
            // 单独上锁：只发上锁，已上锁不重复下发；已上锁中性色（与空调关一致），解锁才绿色提醒
            iconButton(key: "lockonly", icon: "lock.fill",
                       active: snap.locked == true || isPending("lockonly"),
                       intent: LockCarIntent(lock: true, source: "lockonly"))
        case "window":
            // 车窗自绘图标：上升（关闭）薄荷绿上箭头，下降（打开）灰下箭头
            windowButton(open: snap.windowOpen == true)
        default:
            // 意图=显示状态的反面（显示已锁点它=想解锁）。以前上报
            // 超过 3 分钟就把意图强改成锁车，停久了的车小组件永远
            // 解不开；现在执行时先拉最新状态再决定发不发、发哪条
            // （见 WidgetControl.run），视图只如实传用户意图。
            iconButton(key: "lock",
                       icon: snap.locked == true ? "lock.fill" : "lock.open.fill",
                       active: snap.locked == true || isPending("lock"),
                       intent: LockCarIntent(lock: snap.locked != true))
        }
    }

    /// SF 图标钮（锁/空调/寻车）：单钮动画过渡。
    /// - 图标切换走 symbol replace 过渡（锁↔解锁形态变化看得见）
    /// - 点按计数变化触发一次 bounce 脉冲（空调风扇/寻车喇叭图标
    ///   本身不变，靠脉冲确认点到了；寻车无状态也一样）
    /// - 底色/图标色随 active 平滑过渡，不再硬切
    /// 触发值只含本钮 active 与本钮计数：点别的钮时本钮值不变、
    /// 不会跟着动（以前整组共用动画像串钮，就是这么修的）。
    private func iconButton<I: AppIntent>(key: String, icon: String,
                                          active: Bool,
                                          intent: I) -> some View {
        let isLock = ["lock", "unlock", "lockonly"].contains(key)
        // 单独按钮是动作钮：文字写动作（解锁/上锁），颜色表状态——
        // 已上锁上锁钮绿、解锁钮中性；未上锁解锁钮橙、上锁钮中性。
        // 二合一钮文字写状态（已上锁/未上锁）+绿/橙。执行中薄荷高亮。
        let lockLabel = key == "unlock" ? "解锁" : key == "lockonly" ? "上锁"
            : (snap.locked == true ? "已上锁" : "未上锁")
        let lockColor: Color = isPending(key) ? mint
            : key == "unlock" ? (snap.locked == true ? ink : orange)
            : key == "lockonly" ? (snap.locked == true ? mint : ink)
            : (snap.locked == true ? mint : orange)
        let lockBg: Color = (key == "unlock" && snap.locked == true && !isPending(key))
            || (key == "lockonly" && snap.locked != true && !isPending(key))
            ? buttonBg : lockColor.opacity(0.16)
        return Button(intent: intent) {
            VStack(spacing: 1) {
            Image(systemName: icon)
                .font(.system(size: 18 * btnScale, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: tapCount(key))
                .id("\(icon)-\(tapCount(key))")
                .transition(.scale(scale: 0.72).combined(with: .opacity))
            if isLock {
                Text(lockLabel)
                    .font(.system(size: 9 * btnScale, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            }
                .frame(maxWidth: .infinity)
                .frame(height: btnBaseHeight * btnScale)
                .background(isLock ? lockBg
                            : active ? mint.opacity(0.16) : buttonBg)
                .foregroundColor(isLock ? lockColor : active ? mint : ink)
                .clipShape(RoundedRectangle(cornerRadius: 13,
                                            style: .continuous))
                // 热区收回到按钮圆角格子本身，不撑出格子外
                .contentShape(RoundedRectangle(cornerRadius: 13,
                                               style: .continuous))
                .animation(.spring(response: 0.35, dampingFraction: 0.8),
                           value: "\(active)-\(tapCount(key))")
        }
        .buttonStyle(.plain)
    }

    private func trunkButton(open: Bool) -> some View {
        Button(intent: TrunkCarIntent(open: !open)) {
            // 原图等比 28×23.3，与 18pt 的锁/空调/寻车钮视觉一致；
            // 模板染色：关闭 ink 黑/白跟随其它钮，开启/执行中薄荷绿。
            // 开/关两图 id 不同，切换时淡入+微缩放过渡，只动后备箱钮；
            // 底色随状态平滑过渡。触发值只含后备箱状态与它的计数。
            TrunkIcon(open: open,
                      color: (open || isPending("trunk")) ? mint : ink)
                .scaleEffect(btnScale)
                .id(open)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
                .frame(maxWidth: .infinity)
                .frame(height: btnBaseHeight * btnScale)
                .background((open || isPending("trunk"))
                            ? mint.opacity(0.16) : buttonBg)
                .foregroundColor(open ? mint : ink)
                .clipShape(RoundedRectangle(cornerRadius: 13,
                                            style: .continuous))
                // 热区收回到按钮圆角格子本身，不撑出格子外
                .contentShape(RoundedRectangle(cornerRadius: 13,
                                               style: .continuous))
                .animation(.spring(response: 0.35, dampingFraction: 0.8),
                           value: "\(open)-\(tapCount("trunk"))")
        }
        .buttonStyle(.plain)
    }

    private func windowButton(open: Bool) -> some View {
        Button(intent: WindowCarIntent(open: !open)) {
            // 上升/下降两态 id 不同，切换淡入+微缩放，只动车窗钮
            WindowIcon(up: !open,
                       color: (open && !isPending("window")) ? ink : mint)
                .scaleEffect(btnScale)
                .id(open)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
                .frame(maxWidth: .infinity)
                .frame(height: btnBaseHeight * btnScale)
                .background((open && !isPending("window"))
                            ? buttonBg : mint.opacity(0.16))
                .clipShape(RoundedRectangle(cornerRadius: 13,
                                            style: .continuous))
                // 热区收回到按钮圆角格子本身，不撑出格子外
                .contentShape(RoundedRectangle(cornerRadius: 13,
                                               style: .continuous))
                .animation(.spring(response: 0.35, dampingFraction: 0.8),
                           value: "\(open)-\(tapCount("window"))")
        }
        .buttonStyle(.plain)
    }

    // MARK: - 新增可选样式（2026-12-20 Yard 参考图）
    // 胶囊(中)/斜切(小)/票据(中)/胎压(大)/贴纸(小)，软件内选，
    // 尺寸不匹配回经典。数据与按钮意图与经典款同一套，不另造状态。

    private var layout: String { cfg.layout ?? "classic" }
    private var socText: String { snap.soc.map { "\(Int($0.rounded()))" } ?? "--" }
    private var rangeText: String { snap.rangeKm.map { "\(Int($0.rounded())) km" } ?? "-- km" }
    private var lowSoc: Bool { (snap.soc ?? 100) <= 20 }

    @ViewBuilder private var customBody: some View {
        switch (layout, family) {
        case ("capsule", .systemMedium): capsuleMedium
        case ("diagonal", .systemSmall): diagonalSmall
        case ("ticket", .systemMedium): ticketMedium
        case ("tire", .systemLarge): tireLarge
        case ("sticker", .systemSmall): stickerSmall
        default: EmptyView()
        }
    }
    private var hasCustom: Bool {
        switch (layout, family) {
        case ("capsule", .systemMedium), ("diagonal", .systemSmall),
             ("ticket", .systemMedium), ("tire", .systemLarge),
             ("sticker", .systemSmall): return true
        default: return false
        }
    }

    @ViewBuilder private func carImg(w: CGFloat, h: CGFloat) -> some View {
        if shows("car"), let img = CustomCarImage.load(isT5: Prefs.isT5)
            ?? (Prefs.isT5 ? CarT5Image.front45
                : (darkBg ? CarFront45Image.front45Dark : CarFront45Image.front45)) {
            Image(uiImage: img).resizable().scaledToFit()
                .frame(width: w * carScale, height: h * carScale)
                .offset(x: carDX, y: carDY)
        }
    }

    private func dottedBar(total: CGFloat) -> some View {
        let frac = CGFloat(min(max(snap.soc ?? 0, 0), 100)) / 100
        return ZStack(alignment: .leading) {
            Capsule().fill(ink.opacity(0.12)).frame(width: total, height: 6)
            Capsule().fill(lowSoc ? red : mint)
                .frame(width: max(total * frac, 6), height: 6)
            HStack(spacing: 7) {
                ForEach(0..<Int(total / 11), id: \.self) { _ in
                    Circle().fill(Color.white.opacity(0.55)).frame(width: 3, height: 3)
                }
            }.padding(.leading, 5)
        }.frame(width: total, height: 6, alignment: .leading).clipped()
    }

    /// 胶囊锁钮颜色：单独按钮文字写动作、颜色表状态（同 iconButton 口径）
    private func lockCapsuleFg(_ key: String, active: Bool) -> Color {
        switch key {
        case "unlock": return isPending(key) ? mint : (snap.locked == true ? ink : orange)
        case "lockonly": return snap.locked == true || isPending(key) ? mint : ink
        case "lock": return snap.locked == true ? mint : orange
        default: return active ? mint : ink
        }
    }
    private func lockCapsuleBg(_ key: String, active: Bool) -> Color {
        switch key {
        case "unlock": return snap.locked == true && !isPending(key) ? buttonBg : lockCapsuleFg(key, active: active).opacity(0.16)
        case "lockonly": return snap.locked != true && !isPending(key) ? buttonBg : mint.opacity(0.16)
        case "lock": return (snap.locked == true ? mint : orange).opacity(0.16)
        default: return active ? mint.opacity(0.16) : buttonBg
        }
    }

    /// 胶囊钮：图标+文字（锁车/空调/寻车等），状态色与经典款一致
    @ViewBuilder private func capsuleButton(_ key: String,
                                            baseHeight: CGFloat = 36) -> some View {
        let label: String = ["lock": snap.locked == true ? "已上锁" : "未上锁",
                             "unlock": "解锁", "lockonly": "上锁",
                             "ac": "空调", "trunk": "后备箱",
                             "find": "寻车", "window": "车窗"][key] ?? key
        let active: Bool = key == "lock"
            ? (snap.locked == true || isPending(key))
            : key == "lockonly" ? (snap.locked == true || isPending(key))
            : key == "unlock" ? isPending(key)
            : key == "ac" ? (snap.acOn == true || isPending(key))
            : key == "trunk" ? (snap.trunkOpen == true || isPending(key))
            : key == "window" ? (snap.windowOpen == true || isPending(key))
            : isPending(key)
        let content = HStack(spacing: 5) {
            if key == "trunk" {
                TrunkIcon(open: snap.trunkOpen == true, color: active ? mint : ink)
                    .scaleEffect(0.72).frame(width: 22, height: 18)
            } else if key == "window" {
                WindowIcon(up: snap.windowOpen != true, color: active ? mint : ink)
                    .scaleEffect(0.8).frame(width: 20, height: 18)
            } else {
                Image(systemName: key == "lock"
                      ? (snap.locked == true ? "lock.fill" : "lock.open.fill")
                      : key == "unlock" ? "lock.open.fill"
                      : key == "lockonly" ? "lock.fill"
                      : key == "ac" ? "fan.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 14 * btnScale, weight: .semibold))
            }
            Text(label).font(.system(size: 13 * btnScale, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.55)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity).frame(height: baseHeight * btnScale)
        .background(lockCapsuleBg(key, active: active))
        .foregroundColor(lockCapsuleFg(key, active: active))
        .clipShape(Capsule())
        .contentShape(Capsule())
        .shadow(color: .black.opacity(darkBg ? 0 : 0.06), radius: 4, y: 2)
        .id("\(key)-\(tapCount(key))")
        .transition(.scale(scale: 0.88).combined(with: .opacity))
        .animation(.spring(response: 0.32, dampingFraction: 0.62),
                   value: tapCount(key))
        switch key {
        case "ac": Button(intent: AcCarIntent(on: snap.acOn != true)) { content }.buttonStyle(.plain)
        case "trunk": Button(intent: TrunkCarIntent(open: snap.trunkOpen != true)) { content }.buttonStyle(.plain)
        case "find": Button(intent: FindCarIntent()) { content }.buttonStyle(.plain)
        case "window": Button(intent: WindowCarIntent(open: snap.windowOpen != true)) { content }.buttonStyle(.plain)
        case "unlock": Button(intent: LockCarIntent(lock: false, source: "unlock")) { content }.buttonStyle(.plain)
        case "lockonly": Button(intent: LockCarIntent(lock: true, source: "lockonly")) { content }.buttonStyle(.plain)
        default: Button(intent: LockCarIntent(lock: snap.locked != true)) { content }.buttonStyle(.plain)
        }
    }

    private var capsuleMedium: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    if shows("soc") {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(socText).font(.system(size: 32, weight: cfg.socFontWeight, design: .rounded))
                        Text("%").font(.system(size: 15, weight: cfg.socFontWeight, design: .rounded))
                            .foregroundColor(ink2)
                        if snap.charging == true {
                            Image(systemName: "bolt.fill").font(.system(size: 11, weight: .semibold))
                                .foregroundColor(mint)
                        }
                    }.foregroundColor(ink).lineLimit(1)
                    }
                    if shows("range") {
                        Text(rangeText).font(.system(size: 15, weight: .medium, design: .rounded)).scaleEffect(cfg.rangeScaleValue, anchor: .leading).offset(x: cfg.rangeDX, y: cfg.rangeDY)
                            .foregroundColor(ink2).lineLimit(1)
                    }
                }
                .scaleEffect(dataScale, anchor: .leading)
                .offset(x: dataDX, y: dataDY)
                Spacer(minLength: 0)
                carImg(w: 150, h: 62)
            }.frame(height: 64 * max(1, carScale * 0.92))
            if shows("bar") { dottedBar(total: 190) }
            if shows("status") || actionText != " " { statusRow }
            Spacer(minLength: 2)
            if ready && shows("buttons") {
                HStack(spacing: 10) {
                    ForEach(Array(buttonKeys.prefix(3)), id: \.self) { capsuleButton($0).id($0) }
                }.frame(height: 36 * btnScale).offset(x: cfg.buttonDX, y: btnDY)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .containerBackground(for: .widget) {
            if transparent { Color.clear }
            else if darkBg { Color.black }
            else { LinearGradient(colors: [Color(red: 0.93, green: 0.97, blue: 0.98), .white],
                                  startPoint: .topLeading, endPoint: .bottomTrailing) }
        }
    }

    private var diagonalSmall: some View {
        ZStack(alignment: .topLeading) {
            // 斜切渐变：右下薄荷斜面，左上留白放电量
            GeometryReader { g in
                Path { p in
                    p.move(to: CGPoint(x: g.size.width * 0.42, y: g.size.height))
                    p.addLine(to: CGPoint(x: g.size.width, y: g.size.height * 0.08))
                    p.addLine(to: CGPoint(x: g.size.width, y: g.size.height))
                    p.closeSubpath()
                }.fill(LinearGradient(colors: [mint.opacity(0.45),
                                               Color(red: 0.55, green: 0.92, blue: 0.78)],
                                      startPoint: .top, endPoint: .bottom))
                Path { p in
                    p.move(to: CGPoint(x: g.size.width * 0.18, y: g.size.height))
                    p.addLine(to: CGPoint(x: g.size.width * 0.78, y: 0))
                    p.addLine(to: CGPoint(x: g.size.width, y: 0))
                    p.addLine(to: CGPoint(x: g.size.width * 0.42, y: g.size.height))
                    p.closeSubpath()
                }.fill(mint.opacity(0.14))
            }
            VStack(alignment: .leading, spacing: 3) {
                if shows("soc") {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(socText).font(.system(size: 34, weight: cfg.socFontWeight, design: .rounded))
                    Text("%").font(.system(size: 15, weight: cfg.socFontWeight, design: .rounded))
                        .foregroundColor(ink2)
                    if snap.charging == true {
                        Image(systemName: "bolt.fill").font(.system(size: 11, weight: .semibold))
                            .foregroundColor(mint)
                    }
                }.foregroundColor(ink).lineLimit(1)
                .scaleEffect(dataScale, anchor: .leading)
                .offset(x: dataDX, y: dataDY)
                }
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 4) {
                    if shows("range") {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(rangeText).font(.system(size: 16, weight: .semibold, design: .rounded)).scaleEffect(cfg.rangeScaleValue, anchor: .leading).offset(x: cfg.rangeDX, y: cfg.rangeDY)
                            .foregroundColor(ink).lineLimit(1)
                        Text("可续航里程").font(.caption2).foregroundColor(ink2)
                    }
                    }
                    Spacer(minLength: 0)
                    carImg(w: 72, h: 38)
                }
                if shows("status") {
                Divider().opacity(0.5)
                HStack(spacing: 5) {
                    Circle().fill(lowSoc ? red : mint).frame(width: 7, height: 7)
                    Text(snap.charging == true ? "充电中"
                         : (lowSoc ? "电量偏低" : "续航充足"))
                        .font(.caption).foregroundColor(ink2)
                    Spacer(minLength: 0)
                    Text(snap.locked == true ? "已锁车" : "未锁车")
                        .font(.caption).foregroundColor(ink2)
                }
                }
            }.padding(14)
        }
        .containerBackground(for: .widget) {
            if transparent { Color.clear }
            else if darkBg { Color.black }
            else { Color.white }
        }
    }

    private func tireBarText(_ i: Int) -> String {
        guard let t = snap.tiresKpa, i < t.count, let v = t[i] else { return "--" }
        return String(format: "%.2f", v / 100)
    }
    private func tireWarn(_ i: Int) -> Bool {
        guard let t = snap.tiresKpa, i < t.count, let v = t[i] else { return false }
        return v < 200 || v > 320
    }
    private var tireAllNormal: Bool {
        guard let t = snap.tiresKpa, t.count >= 4, t.allSatisfy({ $0 != nil })
        else { return false }
        return !(0..<4).contains { tireWarn($0) }
    }

    private var ticketMedium: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    if shows("soc") {
                        Text(socText).font(.system(size: 30, weight: cfg.socFontWeight, design: .rounded))
                            .foregroundColor(ink)
                    }
                    if shows("soc") {
                        Text("%").font(.system(size: 14, weight: cfg.socFontWeight, design: .rounded))
                            .foregroundColor(ink2)
                    }
                    if shows("range") {
                        Text(rangeText).font(.system(size: 13, weight: .medium, design: .rounded)).scaleEffect(cfg.rangeScaleValue, anchor: .leading).offset(x: cfg.rangeDX, y: cfg.rangeDY)
                            .foregroundColor(ink2)
                    }
                }.lineLimit(1)
                .scaleEffect(dataScale, anchor: .leading)
                .offset(x: dataDX, y: dataDY)
                if shows("bar") { dottedBar(total: 168) }
                Text(actionText != " " ? actionText
                     : (snap.charging == true ? "充电中"
                        : (lowSoc ? "剩余电量 · 电量偏低" : "剩余电量 · 续航充足")))
                    .font(.caption2)
                    .foregroundColor(actionText != " " ? actionColor : ink2).lineLimit(1)
                if shows("address") { addressRow }
                Spacer(minLength: 2)
                if ready && shows("buttons") {
                    HStack(spacing: 8) {
                        capsuleButton("lock", baseHeight: 32).frame(width: 86)
                        capsuleButton("ac", baseHeight: 32).frame(width: 78)
                        if let t = snap.vehicleReportedAt ?? snap.updatedAt {
                            Text("更新于 \(t.formatted(.dateTime.hour().minute()))")
                                .font(.caption2).foregroundColor(ink2).lineLimit(1)
                        }
                    }.frame(height: 32 * btnScale).offset(x: cfg.buttonDX, y: btnDY)
                }
            }
            .padding(.leading, 14).padding(.vertical, 9).frame(width: 196, alignment: .leading)
            // 票据齿孔虚线
            VStack(spacing: 5) {
                ForEach(0..<13, id: \.self) { _ in
                    Circle().fill(ink.opacity(0.22)).frame(width: 3, height: 3)
                }
            }.frame(width: 12)
            VStack(alignment: .trailing, spacing: 2) {
                ZStack(alignment: .bottomTrailing) {
                    carImg(w: 118, h: 58)
                    Text(snap.locked == true ? "已锁车" : "未锁车")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(snap.locked == true ? mint : orange)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 5)
                            .stroke(snap.locked == true ? mint : orange, lineWidth: 1.4))
                        .rotationEffect(.degrees(-10))
                        .offset(x: -2, y: 4)
                }.frame(height: 62)
                Spacer(minLength: 0)
                if shows("tire") {
                HStack(spacing: 6) {
                    Text("胎压").foregroundColor(ink2)
                    Text(tireBarText(0)).foregroundColor(tireWarn(0) ? red : ink)
                    Text(tireBarText(1)).foregroundColor(tireWarn(1) ? red : ink)
                }
                HStack(spacing: 6) {
                    Text("bar").foregroundColor(ink2)
                    Text(tireBarText(2)).foregroundColor(tireWarn(2) ? red : ink)
                    Text(tireBarText(3)).foregroundColor(tireWarn(3) ? red : ink)
                }
                }
            }
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .padding(.trailing, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .containerBackground(for: .widget) {
            if transparent { Color.clear }
            else if darkBg { Color.black } else { Color.white }
        }
    }

    private var tireLarge: some View {
        HStack(spacing: 12) {
            // 左：深绿胎压面板，俯视车形+四轮数值
            if shows("tire") {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(darkBg ? Color(red: 0.10, green: 0.23, blue: 0.20)
                                 : Color(red: 0.90, green: 0.96, blue: 0.94))
                VStack(spacing: 6) {
                    HStack {
                        tirePill(0); Spacer(); tirePill(1)
                    }
                    // 胎压页同款俯视车图：跟车型切换、深浅自适应、
                    // 位置自适应居中（车图大小/位置滑杆生效）
                    ZStack {
                        if shows("car"),
                           let img = CarTopImage.top(isT5: Prefs.isT5,
                                                     dark: darkBg) {
                            Image(uiImage: img).resizable().scaledToFit()
                                .frame(width: 96 * carScale,
                                       height: 200 * carScale)
                                .offset(x: carDX, y: carDY)
                        }
                        VStack {
                            HStack { wheelMark(0); Spacer(); wheelMark(1) }
                            Spacer()
                            HStack { wheelMark(2); Spacer(); wheelMark(3) }
                        }.frame(width: 118, height: 168)
                    }.frame(height: 204)
                    HStack {
                        tirePill(2); Spacer(); tirePill(3)
                    }
                    Text(tireAllNormal ? "胎压正常" : "胎压待确认")
                        .font(.caption)
                        .foregroundColor(darkBg ? .white.opacity(0.85) : ink2)
                }.padding(12)
            }.frame(width: 168)
            }
            // 右：状态卡+快捷
            VStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    if shows("soc") {
                        Text(socText).font(.system(size: 30, weight: cfg.socFontWeight, design: .rounded))
                            .foregroundColor(ink)
                        Text("%").font(.system(size: 14, weight: cfg.socFontWeight, design: .rounded))
                            .foregroundColor(ink2)
                    }
                    Spacer(minLength: 0)
                    if shows("range") {
                        Text(rangeText).font(.system(size: 13, weight: .medium, design: .rounded)).scaleEffect(cfg.rangeScaleValue, anchor: .leading).offset(x: cfg.rangeDX, y: cfg.rangeDY)
                            .foregroundColor(ink2)
                    }
                }.lineLimit(1)
                .scaleEffect(dataScale, anchor: .leading)
                .offset(x: dataDX, y: dataDY)
                if shows("status") {
                statusCard(icon: snap.locked == true ? "lock.fill" : "lock.open.fill",
                           text: (snap.locked == true ? "已锁车" : "未锁车")
                               + (snap.lockStateStale ? "（待确认）" : ""),
                           tint: snap.locked == true ? mint : orange)
                statusCard(icon: "fan.fill",
                           text: snap.acOn == true
                               ? "空调开" + (snap.insideTemp.map { " · \(Int($0.rounded()))°C" } ?? "")
                               : "空调关",
                           tint: snap.acOn == true ? mint : ink2)
                }
                if actionText != " " {
                    Text(actionText).font(.caption).foregroundColor(actionColor).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 0)
                if ready && shows("buttons") {
                    // 右侧快捷按钮 2×2（按软件内自定义顺序取前 4 个）
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            ForEach(Array(buttonKeys.prefix(2)), id: \.self) {
                                capsuleButton($0, baseHeight: 40).id($0)
                            }
                        }.frame(height: 40 * btnScale)
                        HStack(spacing: 10) {
                            ForEach(Array(buttonKeys.dropFirst(2)), id: \.self) {
                                capsuleButton($0, baseHeight: 40).id($0)
                            }
                        }.frame(height: 40 * btnScale)
                    }.offset(x: cfg.buttonDX, y: btnDY)
                }
            }
        }
        .padding(12)
        .containerBackground(for: .widget) {
            if transparent { Color.clear }
            else if darkBg { Color.black } else { Color.white }
        }
    }
    private func tirePill(_ i: Int) -> some View {
        Text("\(tireBarText(i)) bar")
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundColor(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(tireWarn(i) ? red.opacity(0.85) : mint.opacity(0.75))
            .clipShape(Capsule()).lineLimit(1)
    }
    private func wheelMark(_ i: Int) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(tireWarn(i) ? red : mint).frame(width: 7, height: 24)
    }
    private func statusCard(icon: String, text: String, tint: Color,
                            k: CGFloat = 1) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 15 * k, weight: .semibold))
                .foregroundColor(tint)
            Text(text).font(.system(size: 14 * k, weight: .semibold))
                .foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.5)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12 * k).frame(height: 42 * k)
        .background(buttonBg)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .shadow(color: .black.opacity(darkBg ? 0 : 0.05), radius: 4, y: 2)
    }

    private var stickerSmall: some View {
        VStack(alignment: .leading, spacing: 4) {
            if shows("status") {
            HStack(spacing: 4) {
                Image(systemName: snap.locked == true ? "lock.fill" : "lock.open.fill")
                    .font(.system(size: 11, weight: .bold))
                Text((snap.locked == true ? "锁车" : "未锁")
                     + ((snap.vehicleReportedAt ?? snap.updatedAt)
                        .map { " · \($0.formatted(.dateTime.hour().minute()))" } ?? ""))
                    .font(.system(size: 12, weight: .bold)).lineLimit(1)
            }
            .foregroundColor(snap.locked == true ? mint : orange)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background((snap.locked == true ? mint : orange).opacity(0.16))
            .clipShape(Capsule())
            .rotationEffect(.degrees(-3))
            }
            // 贴纸车图：白描边感靠阴影+微旋转，整车完整不裁
            carImg(w: 142, h: 66)
                .shadow(color: .white, radius: 0, x: 0, y: -2)
                .shadow(color: .white, radius: 0, x: 0, y: 2)
                .shadow(color: .black.opacity(0.18), radius: 5, y: 3)
                .rotationEffect(.degrees(-2))
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    if shows("tire") {
                        Text(actionText != " " ? actionText
                             : (tireAllNormal ? "胎压正常" : "胎压待确认"))
                            .font(.caption2)
                            .foregroundColor(actionText != " " ? actionColor : ink2).lineLimit(1)
                        Text("\(tireBarText(0)) bar")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(tireWarn(0) ? red : ink).lineLimit(1)
                    }
                    if shows("soc") || shows("range") {
                        Text([shows("soc") ? "\(socText)%" : nil,
                              shows("range") ? rangeText : nil]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 11, weight: cfg.socFontWeight,
                                          design: .rounded))
                            .foregroundColor(ink2).lineLimit(1)
                    }
                }
                .scaleEffect(dataScale, anchor: .leading)
                .offset(x: dataDX, y: dataDY)
                Spacer(minLength: 0)
                if ready && shows("buttons") {
                    HStack(spacing: 8) {
                        button(for: "lock").frame(width: 40 * btnScale)
                        button(for: "ac").frame(width: 40 * btnScale)
                    }.frame(height: 40 * btnScale).offset(x: cfg.buttonDX, y: btnDY)
                }
            }
        }
        .padding(12)
        .containerBackground(for: .widget) {
            if transparent { Color.clear }
            else if darkBg { Color.black } else { Color.white }
        }
    }


}


// MARK: - 车库展柜小组件（v1.6.4 自测，展柜边缘羽化）
// 独立小组件「W控车·车库展柜」，不改原有模块化小组件：
// 小号续航大数字+黄色电量胶囊+锁车/空调两快捷；
// 中号左数据右玻璃展柜车图+四快捷；大号展柜车图+
// 续航电量+温度/总里程/胎压+四快捷。暗底黄强调、
// 斜体大数字，与车库主页同一风格。数据与控车意图
// 与原小组件同一套快照/意图，不另造状态；中/大号
// 车图区完整玻璃盒+车居中+侧面倒影（v1.7.5 照 Gemini 图）。

struct GarageWidgetView: View {
    var entry: Entry
    @Environment(\.widgetFamily) private var family

    private let yellow = Color(red: 1.0, green: 0.84, blue: 0.0)
    private let mint = Color(red: 0.22, green: 0.85, blue: 0.55)
    private let orange = Color(red: 0.98, green: 0.60, blue: 0.15)
    private let bg = Color(red: 0.06, green: 0.06, blue: 0.075)
    private let panel = Color.white.opacity(0.07)
    private let ink2 = Color.white.opacity(0.62)

    private var snap: CarSnapshot { entry.snap }
    private var ready: Bool { snap.ready == true }
    private var socText: String {
        snap.soc.map { "\(Int($0.rounded()))" } ?? "--"
    }
    private var rangeText: String {
        snap.rangeKm.map { "\(Int($0.rounded()))" } ?? "--"
    }
    private func isPending(_ key: String) -> Bool {
        snap.pendingKey == key
            && (snap.pendingUntil ?? .distantPast) > entry.date
    }
    private var actionText: String? {
        guard let at = snap.lastActionAt,
              entry.date.timeIntervalSince(at) < actionDisplaySeconds,
              let t = snap.lastAction, !t.isEmpty else { return nil }
        return t
    }
    private var lockText: String {
        actionText ?? (snap.locked == true ? "已上锁" : "未上锁")
    }
    private var lockColor: Color {
        actionText != nil ? yellow
            : (snap.locked == true ? mint : orange)
    }

    var body: some View {
        Group {
            switch family {
            case .systemMedium: medium
            case .systemLarge: large
            default: small
            }
        }
        .foregroundColor(.white)
        .widgetURL(URL(string: "wcar://open"))
        .containerBackground(for: .widget) { bg }
    }

    // MARK: 共用零件

    private func bigRange(_ size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(rangeText)
                .font(.system(size: size, weight: .heavy))
                .italic().lineLimit(1).minimumScaleFactor(0.6)
            Text("km")
                .font(.system(size: size * 0.34, weight: .bold))
                .italic().foregroundColor(ink2)
            if snap.charging == true {
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.3, weight: .bold))
                    .foregroundColor(yellow)
            }
        }
    }

    private var socPill: some View {
        HStack(spacing: 4) {
            Image(systemName: snap.charging == true
                  ? "battery.100percent.bolt" : "battery.50percent")
                .font(.system(size: 12, weight: .bold))
            Text("\(socText)%")
                .font(.system(size: 13, weight: .heavy)).italic()
        }
        .foregroundColor(Color(red: 1, green: 0.72, blue: 0.25))
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Color(red: 0.28, green: 0.20, blue: 0.05).opacity(0.85))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.orange.opacity(0.35), lineWidth: 1))
        .lineLimit(1)
    }

    /// 电量进度条（照 Gemini 图）：橙色填充比例=真 SOC。
    private var socProgress: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(LinearGradient(
                    colors: [Color.orange, Color(red: 1, green: 0.75, blue: 0.2)],
                    startPoint: .leading, endPoint: .trailing))
                    .frame(width: geo.size.width
                           * min(max((snap.soc ?? 0) / 100, 0), 1))
            }
        }.frame(height: 5)
    }

    private var lockStatus: some View {
        HStack(spacing: 4) {
            Circle().fill(lockColor).frame(width: 6, height: 6)
            Text(lockText)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(lockColor).lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    /// 完整玻璃盒（v1.7.5 照 Gemini 图）：盒体整图等比
    /// 完整显示不裁边，车居中停在盒内台面上；左右侧面
    /// 玻璃各映一层翻转淡车影（左浓右淡、虚化压暗），
    /// 像真玻璃倒影，不抢主车。
    private var showCase: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let boxW = min(w, h * 1.588), boxH = boxW / 1.588
            let ox = (w - boxW) / 2, oy = (h - boxH) / 2
            let car = CustomCarImage.load(isT5: Prefs.isT5)
                ?? (Prefs.isT5 ? CarT5Image.front45
                    : CarFront45Image.front45Dark)
            ZStack {
                if let bgImg = GarageCaseImage.image {
                    Image(uiImage: bgImg).resizable().scaledToFit()
                        .frame(width: boxW, height: boxH)
                        .position(x: w / 2, y: h / 2)
                }
                if let img = car {
                    // 左侧玻璃倒影
                    Image(uiImage: img).resizable().scaledToFit()
                        .frame(width: boxW * 0.36, height: boxH * 0.52)
                        .scaleEffect(x: -1, y: 1)
                        .opacity(0.17).blur(radius: 1.6)
                        .saturation(0.55).brightness(-0.12)
                        .position(x: ox + boxW * 0.17,
                                  y: oy + boxH * 0.60)
                    // 右侧玻璃倒影（更淡）
                    Image(uiImage: img).resizable().scaledToFit()
                        .frame(width: boxW * 0.32, height: boxH * 0.48)
                        .scaleEffect(x: -1, y: 1)
                        .opacity(0.12).blur(radius: 1.8)
                        .saturation(0.55).brightness(-0.15)
                        .position(x: ox + boxW * 0.87,
                                  y: oy + boxH * 0.60)
                    // 车底淡影贴轮底
                    Ellipse().fill(Color.black.opacity(0.55))
                        .frame(width: boxW * 0.58, height: boxH * 0.09)
                        .blur(radius: 5)
                        .position(x: ox + boxW * 0.53,
                                  y: oy + boxH * 0.80)
                    // 主车居中
                    Image(uiImage: img).resizable().scaledToFit()
                        .frame(width: boxW * 0.66, height: boxH * 0.72)
                        .position(x: ox + boxW * 0.53,
                                  y: oy + boxH * 0.58)
                }
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }

    /// 小号胶囊快捷（锁车/空调）：图标+文字，状态色表状态
    @ViewBuilder private func capsule(_ key: String) -> some View {
        let isLock = key == "lock"
        let active = isLock ? snap.locked == true : snap.acOn == true
        let tint: Color = isPending(key) ? yellow
            : isLock ? (active ? mint : orange)
            : (active ? mint : .white)
        let content = HStack(spacing: 4) {
            Image(systemName: isLock
                  ? (active ? "lock.fill" : "lock.open.fill")
                  : "fan.fill")
                .font(.system(size: 13, weight: .bold))
            Text(isLock ? "锁车" : "空调")
                .font(.system(size: 13, weight: .bold)).lineLimit(1)
        }
        .frame(maxWidth: .infinity).frame(height: 30)
        .background(panel)
        .foregroundColor(tint)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.22),
                                  lineWidth: 1))
        .contentShape(Capsule())
        if isLock {
            Button(intent: LockCarIntent(lock: snap.locked != true)) {
                content
            }.buttonStyle(.plain)
        } else {
            Button(intent: AcCarIntent(on: snap.acOn != true)) {
                content
            }.buttonStyle(.plain)
        }
    }

    /// 中/大号圆形快捷（车门/后备箱/寻车/空调）
    @ViewBuilder private func roundButton(_ key: String) -> some View {
        let label = ["lock": "车门", "trunk": "后备箱",
                     "find": "寻车", "ac": "空调"][key] ?? key
        let active: Bool = key == "lock" ? snap.locked == true
            : key == "trunk" ? snap.trunkOpen == true
            : key == "ac" ? snap.acOn == true : false
        let tint: Color = isPending(key) ? yellow
            : key == "lock" ? (active ? mint : orange)
            : (active ? mint : .white)
        let content = VStack(spacing: 3) {
            ZStack {
                Circle().fill(.ultraThinMaterial)
                    .overlay(Circle().fill(
                        (active ? mint : Color.white).opacity(active ? 0.20 : 0.08)))
                    .overlay(Circle().stroke(
                        Color.white.opacity(0.28), lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                if key == "trunk" {
                    TrunkIcon(open: snap.trunkOpen == true, color: tint)
                        .scaleEffect(0.72)
                } else {
                    Image(systemName: key == "lock"
                          ? (active ? "lock.fill" : "lock.open.fill")
                          : key == "ac" ? "fan.fill"
                          : "speaker.wave.2.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(tint)
                }
            }.frame(width: 42, height: 42)
            Text(label).font(.system(size: 10, weight: .medium))
                .foregroundColor(ink2).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        switch key {
        case "trunk":
            Button(intent: TrunkCarIntent(
                open: snap.trunkOpen != true)) { content }
                .buttonStyle(.plain)
        case "find":
            Button(intent: FindCarIntent()) { content }
                .buttonStyle(.plain)
        case "ac":
            Button(intent: AcCarIntent(on: snap.acOn != true)) {
                content
            }.buttonStyle(.plain)
        default:
            Button(intent: LockCarIntent(lock: snap.locked != true)) {
                content
            }.buttonStyle(.plain)
        }
    }

    private var fourButtons: some View {
        HStack(spacing: 6) {
            roundButton("lock")
            roundButton("trunk")
            roundButton("find")
            roundButton("ac")
        }
    }

    private var notReady: some View {
        Text("打开 W控车登录后控车")
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(ink2).lineLimit(1)
            .frame(maxWidth: .infinity).frame(height: 30)
    }

    // MARK: 小号（预览 v3：续航+电量胶囊+锁车/空调两快捷）

    private var small: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("剩余续航")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(ink2)
            bigRange(42)
            socPill
            Spacer(minLength: 0)
            if ready {
                HStack(spacing: 7) {
                    capsule("lock")
                    capsule("ac")
                }
            } else { notReady }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .topLeading)
    }

    // MARK: 中号（左数据，右展柜车图+四快捷）

    private var medium: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                Text("剩余续航")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(ink2)
                bigRange(38)
                socPill
                Spacer(minLength: 0)
                lockStatus
                socProgress
            }
            .frame(width: 112, alignment: .leading)
            VStack(spacing: 2) {
                showCase.frame(maxHeight: .infinity)
                if ready { fourButtons } else { notReady }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 大号（展柜车图+续航电量+温度/总里程/胎压+四快捷）

    /// 大号胎压四轮全显（前左/前右/后左/后右，bar，
    /// 超 3.2 或低于 2.0 红字），不再只给一个平均值。
    private var tireGrid: some View {
        let tires = snap.tiresKpa ?? []
        let labels = ["前左", "前右", "后左", "后右"]
        func cell(_ i: Int) -> some View {
            let v: Double? = i < tires.count ? tires[i] : nil
            let warn = v.map { $0 < 200 || $0 > 320 } ?? false
            return HStack(spacing: 2) {
                Text(labels[i])
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(ink2).fixedSize()
                Text(v.map { String(format: "%.2f", $0 / 100) } ?? "--")
                    .font(.system(size: 11, weight: .bold)).italic()
                    .fixedSize()
                    .foregroundColor(warn
                        ? Color(red: 1, green: 0.35, blue: 0.3)
                        : .white)
            }.lineLimit(1)
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text("胎压 bar").font(.system(size: 10, weight: .medium))
                .foregroundColor(ink2).lineLimit(1)
            HStack(spacing: 10) { cell(0); cell(1) }
            HStack(spacing: 10) { cell(2); cell(3) }
        }.frame(width: 128, alignment: .leading)
    }

    private func infoCol(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10, weight: .medium))
                .foregroundColor(ink2).lineLimit(1)
            Text(value).font(.system(size: 13, weight: .bold))
                .italic().lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var large: some View {
        VStack(spacing: 9) {
            showCase.frame(height: 138)
            HStack(alignment: .center, spacing: 10) {
                bigRange(40)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    socPill
                    lockStatus
                }
            }
            HStack(spacing: 8) {
                infoCol("车内温度",
                        snap.insideTemp.map {
                            "\(Int($0.rounded()))°C" } ?? "--")
                infoCol("总里程",
                        snap.odoKm.map {
                            "\(Int($0.rounded())) km" } ?? "--")
                tireGrid
            }
            Spacer(minLength: 0)
            if ready { fourButtons } else { notReady }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct GarageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WCarGarageWidget",
                            provider: Provider()) { entry in
            GarageWidgetView(entry: entry)
        }
        .configurationDisplayName("W控车·车库展柜")
        .description("车库玻璃展柜风格：续航电量，桌面直接锁车/空调/后备箱/寻车")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct WCarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WCarWidget", provider: Provider()) { entry in
            WCarWidgetView(entry: entry)
        }
        .configurationDisplayName("W控车")
        .description("电量、续航，桌面直接锁车/空调/后备箱/寻车，按钮与外观可在软件内自定义")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}


@main
struct WCarWidgetBundle: WidgetBundle {
    var body: some Widget {
        WCarWidget()
        GarageWidget()
    }
}
