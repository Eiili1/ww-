import SwiftUI
import UIKit
import WidgetKit
import CoreLocation
import MapKit
import Charts

// W控车结构：底部两标签「车辆 / 更多」+ 二级菜单页
// （充电页入口在主页电量百分比、空调页入口在主页空调温度行，点按 push 进入）
// （胎压详情 / 行程 / 小组件状态 / 设置），参考主流控车 App 的
// 信息层级，但配色与排版是 W 自己的：薄荷绿 #1FA87B + W 字标。
// 全 App 跟随系统深浅色：浅色整体浅、深色整体深，顶部卡片也随之切换。
enum Theme {
    private static func dyn(_ light: (Double, Double, Double),
                            _ dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { trait in
            let c = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
    static let bg = dyn((1, 1, 1), (0, 0, 0))   // 浅色纯白，深色纯黑 #000000
    static let surface = dyn((1, 1, 1), (0.110, 0.110, 0.118))   // 深色卡片 #1C1C1E
    static let cardSolid = dyn((0.949, 0.949, 0.969), (0.110, 0.110, 0.118))   // 实色卡：浅色浅灰 #F2F2F7，深色 #1C1C1E
    static let tile = dyn((0.945, 0.961, 0.953), (0.173, 0.173, 0.180))   // 深色按钮底 #2C2C2E
    static let ink = dyn((0.043, 0.043, 0.047), (0.965, 0.965, 0.965))
    static let ink2 = dyn((0.329, 0.318, 0.329), (0.682, 0.682, 0.698))   // 深色 #AEAEB2
    static let ink3 = dyn((0.482, 0.478, 0.490), (0.557, 0.557, 0.576))   // 深色 #8E8E93
    static let mint = dyn((0.122, 0.659, 0.482), (0.169, 0.749, 0.561))
    static let mintSoft = dyn((0.561, 0.816, 0.698), (0.561, 0.816, 0.698))
    static let navy = Color(red: 0.078, green: 0.106, blue: 0.165)   // W 字标底
    static let socLow = Color(red: 0.910, green: 0.271, blue: 0.235)
    static let ok = dyn((0.059, 0.541, 0.302), (0.353, 0.820, 0.573))
    static let stroke = dyn((0.910, 0.922, 0.933), (0.220, 0.220, 0.227))   // 深色描边 #38383A
    static let track = dyn((0.902, 0.902, 0.925), (0.282, 0.282, 0.290))   // 深色轨道 #48484A
    // 顶部主卡：浅色模式浅卡深字，深色模式深卡浅字
    static let heroBg = dyn((1, 1, 1), (0.110, 0.110, 0.118))   // 深色 #1C1C1E
    static let heroInk = dyn((0.043, 0.043, 0.047), (1, 1, 1))
    static let heroSub = dyn((0.329, 0.318, 0.329), (1, 1, 1))
    static let heroChip = dyn((0.945, 0.961, 0.953), (0.173, 0.173, 0.180))   // 深色 #2C2C2E
    static let heroTrack = dyn((0.902, 0.902, 0.925), (1, 1, 1))
}

// MARK: - 液态玻璃（Liquid Glass，iOS 26+）
// TabBar / 导航栏用 iOS 26 SDK 编译后系统自动液态玻璃；
// 自定义控件走下面 helper，iOS 26 以下降级普通材质。只用在
// 控件层（按钮/徽章/状态条），卡片内容区不用，保持克制。
extension View {
    @ViewBuilder
    func liquidGlass(cornerRadius: CGFloat, tint: Color? = nil,
                     interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            if let tint {
                if interactive {
                    self.glassEffect(.regular.tint(tint).interactive(),
                                     in: .rect(cornerRadius: cornerRadius))
                } else {
                    self.glassEffect(.regular.tint(tint),
                                     in: .rect(cornerRadius: cornerRadius))
                }
            } else if interactive {
                self.glassEffect(.regular.interactive(),
                                 in: .rect(cornerRadius: cornerRadius))
            } else {
                self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
            }
        } else {
            self.background(tint ?? Theme.tile)
                .cornerRadius(cornerRadius)
                .overlay(RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(Theme.stroke, lineWidth: 1))
        }
    }
    @ViewBuilder
    func liquidGlassCircle(tint: Color? = nil) -> some View {
        if #available(iOS 26, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint).interactive(), in: .circle)
            } else {
                self.glassEffect(.regular.interactive(), in: .circle)
            }
        } else {
            self.background(tint ?? Theme.surface).clipShape(Circle())
                .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
        }
    }
}

/// 一组相邻玻璃控件的容器（iOS 26 融合渲染，旧系统直通）
struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 12) { content() }
        } else {
            content()
        }
    }
}

// MARK: - 主页车图 → 全屏3D zoom 转场（iOS 18+，旧系统普通 push）
extension View {
    @ViewBuilder
    func car3DZoomSource(_ ns: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            self.matchedTransitionSource(id: "car3d", in: ns)
        } else { self }
    }
    @ViewBuilder
    func car3DZoomDestination(_ ns: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            self.navigationTransition(.zoom(sourceID: "car3d", in: ns))
        } else { self }
    }
}

struct ContentView: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            switch state.phase {
            case .loggedOut, .needAuthSms:
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        brandHeader
                        statusBanner
                        if state.phase == .loggedOut { LoginView() } else { AuthView() }
                        Text("非官方应用，个人自用。控车状态可能延迟，请以车辆实际状态为准。")
                            .font(.footnote).foregroundColor(Theme.ink3)
                    }.padding(.horizontal, 16).padding(.vertical, 12)
                }
            case .ready:
                MainTabView()
            }
        }
        .foregroundColor(Theme.ink)
    }
    private var brandHeader: some View {
        HStack(spacing: 10) {
            WMark()
            VStack(alignment: .leading, spacing: 1) {
                Text("W控车").font(.system(size: 22, weight: .bold))
                Text("自己的车，自己控").font(.caption).foregroundColor(Theme.ink3)
            }
            Spacer()
            if state.phase != .loggedOut {
                Button("退出") { state.logout() }
                    .font(.subheadline).foregroundColor(Theme.ink3)
            }
        }
    }
    @ViewBuilder var statusBanner: some View {
        if state.busy || !state.statusText.isEmpty || !state.errorText.isEmpty {
            HStack(spacing: 8) {
                if state.busy { ProgressView().tint(Theme.mint) }
                VStack(alignment: .leading, spacing: 2) {
                    if !state.statusText.isEmpty || state.busy {
                        Text(state.statusText.isEmpty ? "处理中…" : state.statusText)
                            .font(.subheadline)
                            .foregroundColor(state.busy ? Theme.ink2 : Theme.ok)
                    }
                    if !state.errorText.isEmpty {
                        Text(state.errorText).font(.subheadline)
                            .foregroundColor(Theme.socLow)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .liquidGlass(cornerRadius: 12)
        }
    }
}


struct LoginView: View {
    @EnvironmentObject var state: AppState
    @State private var code = ""
    @State private var showCaptcha = false
    @State private var codeSent = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("登录极狐账号").font(.headline)
            Text("手机号 + 短信验证码，不用密码。发码前要过一次滑块验证。")
                .font(.subheadline).foregroundColor(Theme.ink3)
            field("手机号", text: $state.phone, keyboard: .phonePad)
            if showCaptcha {
                CaptchaView(onTicket: { ticket in
                    showCaptcha = false; codeSent = true
                    Task { await state.sendLoginCode(captchaTicket: ticket) }
                }, onError: { state.errorText = $0 })
                .frame(height: 320).background(Color.white).cornerRadius(12)
            }
            Button(codeSent ? "重新发送验证码（再过滑块）" : "过滑块并发送验证码") { showCaptcha = true }
                .buttonStyle(PrimaryButton()).disabled(state.busy || state.phone.count < 11)
            field("短信验证码", text: $code, keyboard: .numberPad)
            Button("登录") { Task { await state.login(code: code) } }
                .buttonStyle(PrimaryButton()).disabled(state.busy || code.isEmpty)
        }.card()
    }
}

struct AuthView: View {
    @EnvironmentObject var state: AppState
    @State private var code = ""
    @State private var sent = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("车况授权").font(.headline)
            Text("主登录已完成。查车况还要第二条授权短信，这是官方接口的要求。")
                .font(.subheadline).foregroundColor(Theme.ink3)
            Button(sent ? "重新发送授权短信" : "发送授权短信") {
                sent = true; Task { await state.sendAuthCode() }
            }.buttonStyle(PrimaryButton()).disabled(state.busy)
            field("授权验证码", text: $code, keyboard: .numberPad)
            Button("完成授权") { Task { await state.authLogin(code: code) } }
                .buttonStyle(PrimaryButton()).disabled(state.busy || code.isEmpty)
        }.card()
    }
}

// MARK: - 底部标签主结构

struct MainTabView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @State private var confirm: ArcApi.Control?
    @State private var address = ""
    var body: some View {
        VStack(spacing: 0) {
            if !state.immersive3D
                && (state.busy || !state.errorText.isEmpty || !state.statusText.isEmpty) {
                statusLine.padding(.horizontal, 16).padding(.top, 8)
            }
            TabView(selection: $tab) {
                NavigationStack {
                    VehiclePage(confirm: $confirm, address: address)
                        .toolbar(.hidden, for: .navigationBar)
                }
                .tabItem { Label("车辆", systemImage: "car.fill") }.tag(0)
                NavigationStack {
                    MorePage().toolbar(.hidden, for: .navigationBar)
                }
                .tabItem { Label("更多", systemImage: "ellipsis.circle.fill") }.tag(1)
            }
            .tint(Theme.mint)
        }
        .task {
            // 只冷启动自动刷新一次；之后切页/回前台都不自动刷，
            // 靠右上角刷新按钮或下拉手动刷新
            await state.refreshOnColdStart()
            await loadAddress()
        }
        .task {
            // 主页停留约 1 秒后空闲预热 3D 场景（建模/贴图/shader 编译
            // 提前做完并缓存），进 3D 页直接复用，不再卡一下。
            // 独立任务不阻塞冷启动刷新；立刻进 3D 则现场建并缓存后续复用。
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            CarSceneCache.prewarm()
        }
        .onChange(of: scenePhase) { phase in
            // 回前台只预热连接（控车省握手），不刷新车况
            if phase == .active { ArcApi.prewarm() }
            // 切后台/退回主页前强制把当前状态（含刚下发的乐观状态）
            // 写进小组件快照并 reload，桌面小组件按钮立刻最新
            if phase == .inactive || phase == .background {
                state.syncWidgetOnBackground()
            }
        }
        .onChange(of: state.car?.latitude) { _ in Task { await loadAddress() } }
        .confirmationDialog(confirm.map { "确认\($0.name)？" } ?? "",
                            isPresented: Binding(get: { confirm != nil },
                                                 set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible) {
            if let c = confirm {
                Button(c.name, role: .destructive) {
                    confirm = nil; Task { await state.operate(c) }
                }
            }
            Button("取消", role: .cancel) { confirm = nil }
        }
    }
    private var statusLine: some View {
        HStack(spacing: 8) {
            if state.busy { ProgressView().tint(Theme.mint) }
            Text(state.errorText.isEmpty ? state.statusText : state.errorText)
                .font(.footnote)
                .foregroundColor(state.errorText.isEmpty ? Theme.ok : Theme.socLow)
                .lineLimit(2)
            Spacer()
        }
    }
    private func loadAddress() async {
        guard let lat = state.car?.latitude, let lon = state.car?.longitude else { return }
        // 车端上报的是原始 GPS 坐标（WGS-84，TSP 标准口径）；
        // 官方软件是转 GCJ-02 后走高德逆地理，苹果逆地理本身吃 WGS-84，
        // 所以直接喂原始坐标。之前误以为车端是 GCJ-02 又反转一次，
        // 偏了几百米（显示天山北路，与实际/官方都对不上），已去掉转换。
        let loc = CLLocation(latitude: lat, longitude: lon)
        if let place = try? await CLGeocoder().reverseGeocodeLocation(loc).first {
            // 省名占位又没信息量，去掉省，让路名+小区名（place.name）
            // 在小组件一行里露得出来，不被尾部截断
            var parts = [place.locality, place.subLocality,
                         place.thoroughfare, place.subThoroughfare, place.name]
                .compactMap { $0 }
            if parts.isEmpty, let admin = place.administrativeArea {
                parts = [admin]
            }
            var seen: [String] = []
            for p in parts where !seen.contains(p) { seen.append(p) }
            address = seen.joined()
            state.updateWidgetAddress(address)
        }
    }
}

// MARK: - 通用小件

@ViewBuilder
func carImage(_ img: UIImage?, height: CGFloat) -> some View {
    if let img {
        Image(uiImage: img).resizable().aspectRatio(contentMode: .fit)
            .frame(height: height)   // 只定高、宽随原图比例，不拉伸变形
    } else {
        Image(systemName: "car.fill").font(.system(size: 60))
            .foregroundColor(Theme.ink3).frame(height: height)
    }
}
/// 主页车图跑动动画：白车固定，车下方路面车道虚线沿车身轴线流动。
/// 车图左前45°：车头在左、车尾在右，路面 markings 须从车头向车尾
/// 移动（左→右，沿轮胎接地线微上斜），方向反了就不像车在往前跑。
/// 60fps TimelineView，相位按时间连续推进，无跳帧；不可见暂停。
struct HomeCarRoadView: View {
    let dark: Bool
    @State private var visible = false
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !visible)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            ZStack(alignment: .bottom) {
                Canvas { ctx, size in
                    let w = size.width, h = size.height
                    // 路面：车底一条透视路面带，上沿沿车身轴线微上斜
                    var road = Path()
                    road.move(to: CGPoint(x: 0, y: h - 18))
                    road.addLine(to: CGPoint(x: w, y: h - 28))
                    road.addLine(to: CGPoint(x: w, y: h))
                    road.addLine(to: CGPoint(x: 0, y: h))
                    road.closeSubpath()
                    ctx.fill(road, with: .color(dark
                        ? Color(red: 0.15, green: 0.15, blue: 0.17)
                        : Color(red: 0.89, green: 0.89, blue: 0.91)))
                    ctx.clip(to: road)
                    // 路面上下边线（沿轴线方向）
                    for dy: CGFloat in [18, 2] {
                        var edge = Path()
                        edge.move(to: CGPoint(x: 0, y: h - dy))
                        edge.addLine(to: CGPoint(x: w, y: h - dy - 10))
                        ctx.stroke(edge, with: .color(Theme.ink3.opacity(0.55)),
                                   style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    }
                    // 车道虚线：粗长虚线沿轴线从车头(左)流向车尾(右)
                    let period: CGFloat = 34      // 虚线长20 + 间隔14
                    let dashLen: CGFloat = 20
                    let speed: CGFloat = 68       // pt/s，连续相位
                    let phase = CGFloat(t).truncatingRemainder(dividingBy: Double(period / speed)) * speed
                    var x = -period + phase
                    while x < w {
                        let x2 = x + dashLen
                        // 虚线 y 随 x 沿轴线上斜，与轮胎接地线平行
                        let y1 = h - 10 - 10 * (x / w)
                        let y2 = h - 10 - 10 * (x2 / w)
                        var dash = Path()
                        dash.move(to: CGPoint(x: x, y: y1))
                        dash.addLine(to: CGPoint(x: x2, y: y2))
                        ctx.stroke(dash, with: .color(dark
                            ? Color.white.opacity(0.85)
                            : Color(red: 0.45, green: 0.45, blue: 0.48).opacity(0.8)),
                            style: StrokeStyle(lineWidth: 3.6, lineCap: .butt))
                        x += period
                    }
                }
                .frame(width: 168, height: 76)
                carImage(dark ? CarFront45Image.front45Dark
                              : CarFront45Image.front45, height: 64)
                    .frame(maxWidth: 168)
                    .opacity(0.92)
                    .offset(y: -6)   // 车身固定不动，只有车道线流动
            }
            .frame(width: 168, height: 76)
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }
}
func tireBar(_ kpa: Double?) -> String {
    kpa.map { String(format: "%.2f", $0 / 100) } ?? "--"
}
func tireKpa(_ kpa: Double?) -> String {
    kpa.map { "\(Int($0.rounded())) kPa" } ?? "- kPa"
}
func intText(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))" } ?? "--" }
func tempText(_ v: Double?) -> String { v.map { String(format: "%.1f℃", $0) } ?? "--" }

struct PageHeader: View {
    @EnvironmentObject var state: AppState
    var title: String
    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                WMark()
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 22, weight: .bold))
                    Text(subtitle).font(.caption).foregroundColor(Theme.ink3)
                }
            }
            Spacer()
            Button { Task { await state.refresh() } } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .liquidGlassCircle()
                    .foregroundColor(Theme.ink)
            }.disabled(state.busy)
        }
    }
    private var subtitle: String {
        var model = Prefs.modelName.isEmpty ? "阿尔法S5" : Prefs.modelName
        if model.contains("阿尔法") && !model.uppercased().contains("ARCFOX") {
            model = "ARCFOX·" + model
        }
        return Prefs.plate.isEmpty ? model : "\(model) · \(Prefs.plate)"
    }
}

func sectionTitle(_ text: String) -> some View {
    HStack(spacing: 8) {
        Rectangle().fill(Theme.mint).frame(width: 3, height: 15)
            .clipShape(RoundedRectangle(cornerRadius: 1.5))
        Text(text).font(.system(size: 16, weight: .semibold))
        Spacer()
    }
}

struct InfoTile: View {
    var icon: String
    var label: String
    var value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.caption).foregroundColor(Theme.mint)
                Text(label).font(.caption).foregroundColor(Theme.ink3)
            }
            Text(value).font(.system(size: 20, weight: .semibold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .liquidGlass(cornerRadius: 16)
    }
}

/// 二级菜单行（点进详情页）
struct MenuLink<Destination: View>: View {
    var icon: String
    var title: String
    var note: String = ""
    @ViewBuilder var destination: () -> Destination
    var body: some View {
        NavigationLink(destination: destination) {
            menuRow(icon: icon, title: title, note: note)
        }
    }
}

func menuRow(icon: String, title: String, note: String, chevron: Bool = true) -> some View {
    HStack(spacing: 12) {
        Image(systemName: icon).font(.system(size: 16))
            .foregroundColor(Theme.mint)
            .frame(width: 36, height: 36)
            .background(Theme.tile).cornerRadius(10)
        Text(title).font(.body).foregroundColor(Theme.ink)
        Spacer()
        if !note.isEmpty {
            Text(note).font(.caption).foregroundColor(Theme.ink3)
                .lineLimit(1)
        }
        if chevron {
            Image(systemName: "chevron.right").font(.caption).foregroundColor(Theme.ink3)
        }
    }.padding(.vertical, 10)
        .contentShape(Rectangle())
}

func menuDivider() -> some View {
    Divider().padding(.leading, 48)
}

/// 二级页容器：统一背景与标题
struct DetailPage<Content: View>: View {
    var title: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                content()
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 车辆页
// 新语言（Yard 自制车况卡片）：浅灰/墨绿底、左对齐超大数字、
// 小灰说明、细线图标、右侧短小竖电量条、右下车小图、
// 胎压左下两列两行标题在数据下方。无卡片堆叠。

struct VehiclePage: View {
    @EnvironmentObject var state: AppState
    @Binding var confirm: ArcApi.Control?
    var address: String
    @Environment(\.colorScheme) private var scheme
    @Namespace private var car3DZoom   // 主页车图 → 全屏3D车模 zoom 转场
    var body: some View {
        ZStack(alignment: .topTrailing) {
            // 内容弹性分布填满一屏：组间 Spacer 均分剩余高度，
            // 底部不留大片空白，也不用滑动（下拉刷新保留）
            GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    PageHeader(title: "车况")
                    if let car = state.car {
                        Spacer(minLength: 12)
                        // 点电量百分比进充电页（底部充电标签已删）
                        NavigationLink {
                            ChargePage()
                        } label: {
                            bigRow(icon: "battery.50", iconColor: socColor(car.soc),
                                   value: intText(car.soc), unit: "%",
                                   caption: socCaption(car), showChevron: true)
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 12)
                        bigRow(icon: "road.lanes",
                               iconColor: Color(red: 0.10, green: 0.55, blue: 0.85),
                               value: intText(car.rangeKm),
                               unit: "km",
                               caption: rangeCaption(car))
                        Spacer(minLength: 12)
                        bigRow(icon: "gauge.medium",
                               iconColor: Color(red: 0.45, green: 0.35, blue: 0.85),
                               value: intText(car.odoKm), unit: "km",
                               caption: odoCaption(car))
                        Spacer(minLength: 12)
                        // 点空调温度行进空调页（底部空调标签已删）；
                        // 大数字为车内温度真实回读
                        NavigationLink {
                            AcPage()
                        } label: {
                            bigRow(icon: "fan.fill",
                                   iconColor: Color(red: 0.05, green: 0.70, blue: 0.75),
                                   value: car.insideTemp.map { "\(Int($0.rounded()))" } ?? "--",
                                   unit: "℃",
                                   caption: acCaption(car), showChevron: true)
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 12)
                        tireAndCar(car)
                        Spacer(minLength: 12)
                        controlRow(car)
                        Spacer(minLength: 10)
                        locationRow(car)
                    } else {
                        emptyCard
                        Spacer(minLength: 0)
                    }
                }.padding(.horizontal, 22).padding(.vertical, 8)
                    .frame(minHeight: geo.size.height - 16)
            }
            .refreshable { await state.refresh() }
            }
            if let car = state.car {
                socPillar(car).padding(.trailing, 14).padding(.top, 82)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
    }

    /// 电量分段色：0-20红 / 21-40橙 / 41-60蓝 / 61-80紫 / 81-100绿
    /// 电量图标与右侧短电量条共用，随百分比实时变
    private func socColor(_ soc: Double?) -> Color {
        switch soc ?? 100 {
        case ...20: return Color(red: 0.91, green: 0.27, blue: 0.24)
        case ...40: return Color(red: 0.95, green: 0.55, blue: 0.10)
        case ...60: return Color(red: 0.10, green: 0.50, blue: 0.90)
        case ...80: return Color(red: 0.55, green: 0.35, blue: 0.90)
        default:    return Color(red: 0.20, green: 0.75, blue: 0.40)
        }
    }

    /// 右侧短小竖电量条：灰轨道 + 分段色填充，高度 = 电量百分比实时跟随
    private func socPillar(_ car: CarState) -> some View {
        let frac = CGFloat(min(max((car.soc ?? 0) / 100, 0), 1))
        return ZStack(alignment: .bottom) {
            Capsule().fill(Theme.track)
            Capsule()
                .fill(socColor(car.soc))
                .frame(height: 92 * frac)
        }
        .frame(width: 5, height: 92)
        .animation(.easeInOut(duration: 0.5), value: frac)
        .accessibilityLabel("电量 \(intText(car.soc))%")
    }

    private func bigRow(icon: String, iconColor: Color, value: String,
                        unit: String, caption: String,
                        showChevron: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .light))
                .foregroundColor(iconColor)
                .frame(width: 28)
                .padding(.top, 8)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value).font(.system(size: 40, weight: .bold))
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    Text(unit).font(.system(size: 15, weight: .medium))
                        .foregroundColor(Theme.ink3)
                    if showChevron {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Theme.ink3)
                    }
                }
                Text(caption).font(.footnote).foregroundColor(Theme.ink3)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private func socCaption(_ car: CarState) -> String {
        let charge = car.charging == true ? "充电中"
            : (car.plugged == true ? "已插枪未充电" : "未充电")
        return "电量 · \(charge)"
    }
    private func rangeCaption(_ car: CarState) -> String {
        let temp = car.insideTemp.map { "\(Int($0.rounded()))℃" } ?? "--"
        return "续航里程 · 车内\(temp) · 空调\(car.acOn == true ? "开启" : "关闭")"
    }
    private func acCaption(_ car: CarState) -> String {
        let temp = car.insideTemp.map { "\(Int($0.rounded()))℃" } ?? "--"
        return "空调温度 · 车内\(temp) · 空调\(car.acOn == true ? "开启" : "关闭")"
    }
    private func odoCaption(_ car: CarState) -> String {
        var parts = ["总里程",
                     car.locked == true ? "已锁车" : "未锁车",
                     (car.speedKmh ?? 0) > 0
                        ? "行驶中 \(intText(car.speedKmh)) km/h" : "已驻车"]
        if let at = state.lastRefreshAt {
            let fmt = DateFormatter(); fmt.dateFormat = "HH:mm"
            parts.append("\(fmt.string(from: at))更新")
        }
        return parts.joined(separator: " · ")
    }

    /// 胎压左下两列两行（标题在数据下方）+ 右下车小图（点进 3D）
    private func tireAndCar(_ car: CarState) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            // 点主页胎压区进大胎压详情页（俯视车四角胎压，无底色框）
            NavigationLink {
                TireDetailPage()
            } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 16) {
                    tireCell(car.tiresKpa[0])
                    tireCell(car.tiresKpa[1])
                }
                HStack(spacing: 16) {
                    tireCell(car.tiresKpa[2])
                    tireCell(car.tiresKpa[3])
                }
                // 标题行左移 40：图标与上方电量/续航/里程图标列对齐，
                // 「胎压卡片」文字与胎压数值左边缘对齐（数值块不动）
                HStack(spacing: 12) {
                    Image(systemName: "circle.circle")
                        .font(.system(size: 15, weight: .light))
                        .foregroundColor(Theme.mint)
                        .frame(width: 28)
                    Text("胎压卡片").font(.footnote).foregroundColor(Theme.ink3)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.ink3)
                }
                .offset(x: -40)
            }
            // 与上方大数字/说明文字左边缘对齐：图标列 28 + 间距 12
            .padding(.leading, 40)
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("胎压卡片，点击查看胎压详情")
            Spacer(minLength: 0)
            NavigationLink {
                Car3DPage().car3DZoomDestination(car3DZoom)
            } label: {
                HomeCarRoadView(dark: scheme == .dark)
                    .car3DZoomSource(car3DZoom)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("点击进入3D看车")
        }
    }
    private func tireCell(_ kpa: Double?) -> some View {
        let warn = kpa.map { $0 < 200 || $0 > 285 } ?? false
        return HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(tireBar(kpa))
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(warn ? Theme.socLow : Theme.ink)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            Text("bar").font(.caption2).foregroundColor(Theme.ink3)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
    }

    /// 底部圆形快捷按钮：状态靠图标本身，锁上薄荷绿高亮
    private func controlRow(_ car: CarState) -> some View {
        GlassGroup {
        HStack(spacing: 0) {
            roundBtn(title: "车锁", sub: car.locked == true ? "已锁" : "未锁",
                     icon: car.locked == true ? "lock.fill" : "lock.open.fill",
                     on: car.locked == true) {
                confirm = .lock(!(car.locked ?? false))
            }
            roundBtn(title: "空调", sub: car.acOn == true ? "开启" : "关闭",
                     icon: "fan.fill", on: car.acOn == true) {
                Task { await state.operate(.ac(on: !(car.acOn ?? false), temp: state.acTemp)) }
            }
            roundBtn(title: "后备箱",
                     sub: state.trunkOpen == true ? "已开" : "已关",
                     on: state.trunkOpen == true) {
                TrunkIcon(open: state.trunkOpen == true,
                          color: state.trunkOpen == true ? .white : Theme.ink,
                          scale: 1.15)
            } action: {
                confirm = .trunk(open: !(state.trunkOpen ?? false))
            }
            roundBtn(title: "寻车", sub: "", icon: "speaker.wave.2.fill", on: false) {
                Task { await state.operate(.find) }
            }
        }
        }
        .padding(.top, 2)
    }
    private func roundBtn(title: String, sub: String, icon: String, on: Bool,
                          action: @escaping () -> Void) -> some View {
        roundBtn(title: title, sub: sub, on: on) {
            Image(systemName: icon).font(.system(size: 21))
                .foregroundColor(on ? .white : Theme.ink)
        } action: { action() }
    }
    private func roundBtn<Icon: View>(title: String, sub: String, on: Bool,
                                       @ViewBuilder icon: () -> Icon,
                                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                icon()
                    .frame(width: 56, height: 56)
                    .liquidGlassCircle(tint: on ? Theme.mintSoft : nil)
                VStack(spacing: 1) {
                    Text(title).font(.footnote).foregroundColor(Theme.ink)
                    Text(sub.isEmpty ? " " : sub).font(.caption2)
                        .foregroundColor(on ? Theme.mint : Theme.ink3)
                }
            }.frame(maxWidth: .infinity)
        }.disabled(state.busy)
    }

    @ViewBuilder private func locationRow(_ car: CarState) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "mappin.circle.fill").font(.system(size: 16))
                .foregroundColor(Theme.mint)
            if let lat0 = car.latitude, let lon0 = car.longitude {
                // 软件内 MapKit 地图页查看，不跳外部地图软件
                NavigationLink {
                    VehicleMapPage(latitude: lat0, longitude: lon0,
                                   address: address)
                } label: {
                    Text(address.isEmpty
                         ? String(format: "%.5f, %.5f", lat0, lon0) : address)
                        .font(.footnote).foregroundColor(Theme.ink3)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }.buttonStyle(.plain)
            } else {
                Text("位置未知").font(.footnote).foregroundColor(Theme.ink3)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption2).foregroundColor(Theme.ink3)
        }.frame(height: 24)
    }

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "car").font(.system(size: 40)).foregroundColor(Theme.ink3)
            Text("暂无车况数据，下拉或点右上角刷新。").foregroundColor(Theme.ink3)
        }.frame(maxWidth: .infinity).padding(.vertical, 40).card()
    }
}


/// 软件内车辆位置地图（MapKit）：原始 WGS-84 坐标直接喂，
/// 与逆地理一致不做转换；标记+地址，可缩放拖动，系统返回。
struct VehicleMapPage: View {
    var latitude: Double
    var longitude: Double
    var address: String
    @State private var camera: MapCameraPosition = .automatic
    private var coord: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $camera) {
                Marker("车辆位置", systemImage: "car.fill", coordinate: coord)
                    .tint(Theme.mint)
            }
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .ignoresSafeArea(edges: .bottom)
            HStack(spacing: 8) {
                Image(systemName: "mappin.circle.fill")
                    .foregroundColor(Theme.mint)
                Text(address.isEmpty
                     ? String(format: "%.5f, %.5f", latitude, longitude)
                     : address)
                    .font(.subheadline).foregroundColor(Theme.ink)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(14)
            .liquidGlass(cornerRadius: 16)
            .padding(.horizontal, 16).padding(.bottom, 18)
        }
        .navigationTitle("车辆位置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            camera = .region(MKCoordinateRegion(
                center: coord,
                span: MKCoordinateSpan(latitudeDelta: 0.01,
                                       longitudeDelta: 0.01)))
        }
    }
}

// MARK: - 充电页

struct ChargePage: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                if let car = state.car {
                    ChargeContentView(car: car)
                } else {
                    Text("暂无数据，下拉刷新。").foregroundColor(Theme.ink3).padding(.top, 40)
                }
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.bg.ignoresSafeArea())
        .refreshable { await state.refresh() }
        // 系统导航栏 inline 标题：与返回按钮、右侧刷新同一行，不再占第二行往下压
        .navigationTitle("充电")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await state.refresh() } } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                }.disabled(state.busy)
            }
        }
    }
}

struct ChargeContentView: View {
    @EnvironmentObject var state: AppState
    var car: CarState
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            chargeBig(icon: "battery.50", value: intText(car.soc), unit: "%",
                      caption: "电量 · \(car.charging == true ? "充电中" : (car.plugged == true ? "已插枪未充电" : "未充电"))")
            chargeBig(icon: "gauge.medium", value: intText(car.rangeKm), unit: "km",
                      caption: "续航里程 · 总里程 \(intText(car.odoKm)) km")
            VStack(alignment: .leading, spacing: 8) {
                Text(car.charging == true ? "实时充电功率" : "充电功率曲线")
                    .font(.subheadline).foregroundColor(Theme.ink3)
                curveCard(car)
            }
            VStack(spacing: 0) {
                chargeRow(icon: "bolt", title: car.powerEstimated ? "充电功率（估算）" : "充电功率",
                          value: car.effectivePowerKw.map { String(format: "%.1f kW", $0) } ?? "- kW")
                menuDivider()
                chargeRow(icon: "clock", title: "剩余时间",
                          value: car.chargeLeftMin.map { $0 > 0 ? "\(Int($0.rounded())) 分钟" : "-" } ?? "-")
                menuDivider()
                chargeRow(icon: "thermometer.medium", title: "电池温度",
                          value: car.batteryTemp.map { "\(Int($0.rounded()))℃" } ?? "-")
                menuDivider()
                chargeRow(icon: "waveform.path", title: "充电电流",
                          value: car.chargeCurrent.map { String(format: "%.1f A", abs($0)) } ?? "- A")
                menuDivider()
                chargeRow(icon: "battery.100", title: "充电上限",
                          value: car.chargeLimit.map { "\(Int($0.rounded()))%" } ?? "--")
            }.solidCard()
            Text("数据来自车辆上报，仅作参考。")
                .font(.footnote).foregroundColor(Theme.ink3)
        }
    }
    private func chargeBig(icon: String, value: String, unit: String,
                           caption: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .light))
                .foregroundColor(Theme.ink2)
                .frame(width: 30).padding(.top, 14)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value).font(.system(size: 56, weight: .bold))
                    Text(unit).font(.system(size: 20, weight: .medium))
                        .foregroundColor(Theme.ink3)
                }
                Text(caption).font(.subheadline).foregroundColor(Theme.ink3)
            }
            Spacer(minLength: 0)
        }
    }
    private func chargeRow(icon: String, title: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 16, weight: .light))
                .foregroundColor(Theme.ink2).frame(width: 36, height: 36)
            Text(title).foregroundColor(Theme.ink)
            Spacer()
            Text(value).font(.system(size: 19, weight: .bold))
        }.padding(.vertical, 10)
    }

    private func curveCard(_ car: CarState) -> some View {
        let samples = state.chargeSamples
        return VStack(alignment: .leading, spacing: 8) {
            if samples.count >= 2 {
                HStack(alignment: .firstTextBaseline) {
                    if car.charging == true, let kw = car.effectivePowerKw {
                        Text(String(format: "当前 %.1f kW", kw))
                            .font(.headline).foregroundColor(Theme.mint)
                        if car.powerEstimated {
                            Text("电流×电压估算").font(.caption2).foregroundColor(Theme.ink3)
                        }
                    } else if let last = samples.last {
                        Text("上次充电 · 结束时 \(String(format: "%.1f", last.kw)) kW")
                            .font(.headline).foregroundColor(Theme.ink2)
                    }
                    Spacer()
                    Text("\(samples.count) 个采样点")
                        .font(.caption2).foregroundColor(Theme.ink3)
                }
                Chart(samples) { s in
                    AreaMark(x: .value("时间", s.t), y: .value("kW", s.kw))
                        .foregroundStyle(Theme.mint.opacity(0.15))
                    LineMark(x: .value("时间", s.t), y: .value("kW", s.kw))
                        .foregroundStyle(Theme.mint)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    if s.id == samples.last?.id {
                        PointMark(x: .value("时间", s.t), y: .value("kW", s.kw))
                            .foregroundStyle(Theme.mint)
                            .annotation(position: .top) {
                                Text(String(format: "%.1f kW", s.kw))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(Theme.mint)
                            }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.hour().minute())
                    }
                }
                .chartYAxis {
                    AxisMarks { _ in
                        AxisGridLine()
                        AxisValueLabel()
                    }
                }
                .frame(height: 170)
                Text(car.charging == true
                     ? "充电中每次刷新车况记一个采样点；点右上角刷新可多记几点。"
                     : "非充电状态显示上次充电曲线；下次充电打开 App 会继续记录。")
                    .font(.footnote).foregroundColor(Theme.ink3)
            } else {
                Text(car.charging == true
                     ? "正在记录充电功率，攒够两个点就画曲线（每次刷新记一个点）。"
                     : "暂无充电曲线。下次充电时打开 App 并刷新车况，会记录功率曲线。")
                    .font(.subheadline).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).solidCard()
    }
}

/// 车辆页「充电曲线」二级页（复用充电页内容）
struct ChargeDetailPage: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        DetailPage(title: "充电曲线") {
            if let car = state.car {
                ChargeContentView(car: car)
            } else {
                Text("暂无数据，返回车辆页下拉刷新。").foregroundColor(Theme.ink3)
            }
        }
    }
}

// MARK: - 空调页
// 重构：去顶部车模图，只剩「温度」+「方向盘与座椅」两张融合卡；
// 档位行压成单行，横滑（横向占优）才调档，竖滑页面 / 点按都不触发，防误触。

struct AcPage: View {
    @EnvironmentObject var state: AppState
    @State private var seatSide = 1   // 1=主驾 2=副驾，只展开当前一侧的加热/通风
    @State private var liveTask: Task<Void, Never>?      // 空调页实时刷新轮询
    @State private var tempSendTask: Task<Void, Never>?  // 温度步进防抖下发
    @State private var placeholderNote = ""              // 前除霜/后视镜加热占位提示
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if let car = state.car {
                    tempCard(car)
                    // 两模块（空调设置 / 方向盘与座椅）中间留间隔：14+14=28
                    comfortCard().padding(.top, 14)
                } else {
                    Text("暂无数据，下拉刷新。").foregroundColor(Theme.ink3).padding(.top, 40)
                }
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.bg.ignoresSafeArea())
        .refreshable { await state.refresh() }
        // 系统导航栏 inline 标题：与返回按钮、右侧刷新同一行，不再占第二行往下压
        .navigationTitle("空调")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await state.refresh() } } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                }.disabled(state.busy)
            }
        }
        .onAppear { startLiveRefresh() }
        .onDisappear {
            liveTask?.cancel(); liveTask = nil
            tempSendTask?.cancel(); tempSendTask = nil
        }
    }

    /// 空调页实时刷新：只在本页停留时每5秒静默回读车况
    /// （车内温度/空调开关/车窗跟随车机变化），离开本页立即停。
    /// 全局规则不变：其它页面仍只冷启动自动刷一次+手动刷。
    private func startLiveRefresh() {
        liveTask?.cancel()
        liveTask = Task {
            while !Task.isCancelled {
                await state.refresh(silent: true, quietFail: true)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    /// 温度步进：空调开着时防抖0.8秒实时下发新温度，不用关开空调
    private func adjustTemp(_ delta: Int) {
        state.acTemp = min(max(state.acTemp + delta, 16), 32)
        guard state.car?.acOn == true else { return }
        tempSendTask?.cancel()
        let temp = state.acTemp
        tempSendTask = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            await state.operate(.ac(on: true, temp: temp))
        }
    }

    /// 温度卡（保留之前样式）：设定温度小字、27℃ 大数字左、-/+ 圆钮右、
    /// 车内/车外、实时刷新绿点、开空调/一键降窗双钮并排；实色卡不用玻璃
    private func tempCard(_ car: CarState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("设定温度").font(.subheadline).foregroundColor(Theme.ink3)
            HStack(alignment: .center, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(state.acTemp)")
                        .font(.system(size: 64, weight: .bold))
                        .foregroundColor(Theme.ink)
                        .contentTransition(.numericText())
                    Text("°C").font(.title2.weight(.semibold)).foregroundColor(Theme.ink3)
                }
                Spacer()
                HStack(spacing: 12) {
                    roundStep("minus") { adjustTemp(-1) }
                    roundStep("plus") { adjustTemp(1) }
                }
            }
            Text("车内 \(tempText(car.insideTemp)) · 车外 \(tempText(car.outsideTemp))")
                .font(.subheadline).foregroundColor(Theme.ink3)
            HStack(spacing: 5) {
                Circle().fill(state.acLiveError.isEmpty
                              ? Color(red: 0.16, green: 0.78, blue: 0.45)
                              : Color.orange)
                    .frame(width: 6, height: 6)
                Text(state.acLiveError.isEmpty
                     ? "实时刷新中\(liveUpdatedText)"
                     : state.acLiveError)
                    .font(.caption2).foregroundColor(Theme.ink3)
            }
            if !state.acReadbackText.isEmpty {
                Text(state.acReadbackText)
                    .font(.caption).foregroundColor(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 12) {
                Button(car.acOn == true ? "关空调" : "开空调") {
                    Task { await state.operate(.ac(on: !(car.acOn ?? false), temp: state.acTemp)) }
                }.buttonStyle(GrayPill(on: car.acOn == true)).disabled(state.busy)
                Button(car.windowOpen == true ? "关窗" : "一键降窗") {
                    Task { await state.operate(.window(open: !(car.windowOpen ?? false))) }
                }.buttonStyle(GrayPill(on: car.windowOpen == true)).disabled(state.busy)
            }
            // 极速降温/升温：真指令，空调开到极端温度（16℃/32℃）；
            // 前除霜/后视镜加热：本地指令表无语义核实，不猜编码，占位明示
            HStack(spacing: 10) {
                quickAcBtn(icon: "snowflake", title: "极速降温", sub: "16℃",
                           on: car.acOn == true && state.acTemp == 16) {
                    state.acTemp = 16
                    Task { await state.operate(.ac(on: true, temp: 16)) }
                }
                quickAcBtn(icon: "sun.max.fill", title: "极速升温", sub: "32℃",
                           on: car.acOn == true && state.acTemp == 32) {
                    state.acTemp = 32
                    Task { await state.operate(.ac(on: true, temp: 32)) }
                }
                quickAcBtn(icon: "heat.waves", title: "前除霜", sub: "编码待核实",
                           on: false) {
                    placeholderNote = "前除霜：官方有此功能，编码待核实，未下发"
                }
                quickAcBtn(icon: "rectangle.on.rectangle", title: "后视镜加热", sub: "编码待核实",
                           on: false) {
                    placeholderNote = "后视镜加热：官方有此功能，编码待核实，未下发"
                }
            }
            if !placeholderNote.isEmpty {
                Text(placeholderNote)
                    .font(.caption).foregroundColor(Color.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 空调快捷钮：图标+名称+小字说明，等宽一排
    private func quickAcBtn(icon: String, title: String, sub: String,
                            on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 20, weight: .medium))
                Text(title).font(.caption.weight(.medium)).lineLimit(1)
                Text(sub).font(.caption2)
                    .foregroundColor(on ? Color.white.opacity(0.85) : Theme.ink3)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .foregroundColor(on ? .white : Theme.ink)
            .background(on ? Theme.mint : Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(on ? Theme.mint : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(state.busy)
    }

    private var liveUpdatedText: String {
        guard let d = state.lastRefreshAt else { return "" }
        let fmt = DateFormatter(); fmt.dateFormat = "HH:mm:ss"
        return " · \(fmt.string(from: d)) 更新"
    }

    /// 舒适卡：方向盘一行 + 主驾/副驾切换 + 当前侧加热/通风两行，行间细分隔
    private func comfortCard() -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("方向盘与座椅").font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "arrow.left.and.right")
                    .font(.caption2).foregroundColor(Theme.ink3)
                Text("横滑调档").font(.caption).foregroundColor(Theme.ink3)
            }
            .padding(.bottom, 6)
            levelRow(icon: "steeringwheel", title: "方向盘加热",
                     tint: Color(red: 0.91, green: 0.45, blue: 0.16),
                     selection: $state.wheelHeatLevel) { level in
                Task { await state.operate(.wheelHeat(level: level)) }
            }
            rowDivider
            seatSwitcher
            levelRow(icon: "sun.max.fill", title: "加热",
                     tint: Color(red: 0.91, green: 0.38, blue: 0.18),
                     selection: seatHeatBinding,
                     accessibilityTitle: "\(seatSide == 1 ? "主驾" : "副驾")加热") { level in
                Task { await state.operate(.seatHeat(level: level, seat: seatSide)) }
            }
            .id("heat-\(seatSide)")
            rowDivider
            levelRow(icon: "fan.fill", title: "通风",
                     tint: Color(red: 0.16, green: 0.55, blue: 0.86),
                     selection: seatVentBinding,
                     accessibilityTitle: "\(seatSide == 1 ? "主驾" : "副驾")通风") { level in
                Task { await state.operate(.seatVent(level: level, seat: seatSide)) }
            }
            .id("vent-\(seatSide)")
            Text("当前显示本机下发值，车机手动档位读不回")
                .font(.caption2).foregroundColor(Theme.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            if !state.comfortStatusText.isEmpty {
                Text(state.comfortStatusText)
                    .font(.caption)
                    .foregroundColor(state.comfortStatusIsError
                                     ? Theme.socLow : Theme.ok)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 当前侧的加热/通风档位绑定，切换主副驾时读写对应一侧的状态
    private var seatHeatBinding: Binding<Int> {
        Binding(get: { seatSide == 1 ? state.seatHeatDriver : state.seatHeatPassenger },
                set: { if seatSide == 1 { state.seatHeatDriver = $0 } else { state.seatHeatPassenger = $0 } })
    }
    private var seatVentBinding: Binding<Int> {
        Binding(get: { seatSide == 1 ? state.seatVentDriver : state.seatVentPassenger },
                set: { if seatSide == 1 { state.seatVentDriver = $0 } else { state.seatVentPassenger = $0 } })
    }

    /// 主驾/副驾切换：点哪侧，下面两行就调哪侧；另一侧开着时钮上带橙/蓝小点
    private var seatSwitcher: some View {
        HStack(spacing: 4) {
            seatButton(side: 1, title: "主驾", heat: state.seatHeatDriver, vent: state.seatVentDriver)
            seatButton(side: 2, title: "副驾", heat: state.seatHeatPassenger, vent: state.seatVentPassenger)
        }
        .padding(4)
        .background(Theme.tile)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24)
            .stroke(Theme.stroke, lineWidth: 1))
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private func seatButton(side: Int, title: String, heat: Int, vent: Int) -> some View {
        let selected = seatSide == side
        return Button {
            guard !selected else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                seatSide = side
            }
        } label: {
            HStack(spacing: 5) {
                Text(title).font(.subheadline.weight(.semibold))
                if heat > 0 {
                    Circle().fill(Color(red: 0.91, green: 0.38, blue: 0.18))
                        .frame(width: 6, height: 6)
                }
                if vent > 0 {
                    Circle().fill(Color(red: 0.16, green: 0.55, blue: 0.86))
                        .frame(width: 6, height: 6)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .foregroundColor(selected ? .white : Theme.ink2)
            .background(selected ? Theme.mint : Color.clear)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)座椅")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var rowDivider: some View {
        Divider().overlay(Theme.stroke).padding(.leading, 42)
    }

    private func roundStep(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                .frame(width: 54, height: 54)
                .foregroundColor(Theme.ink)
                .background(Theme.tile)
                .clipShape(Circle())
                .overlay(Circle().stroke(Theme.mint.opacity(0.65), lineWidth: 1.5))
        }
    }

    private func levelRow(icon: String, title: String, tint: Color,
                          selection: Binding<Int>,
                          accessibilityTitle: String? = nil,
                          action: @escaping (Int) -> Void) -> some View {
        LevelSliderRow(icon: icon, title: title, tint: tint,
                       selection: selection, busy: state.busy,
                       accessibilityTitle: accessibilityTitle, action: action)
    }
}

/// 档位行（融合单行版）：图标 + 标题 + 右侧四档轨道。
/// 防误触：只有横向占优的横滑才调档（相对位移，每约 34pt 一档），
/// 竖滑页面时手势直接锁定放弃、点按不跳档；松手才下发一次指令。
struct LevelSliderRow: View {
    let icon: String
    let title: String
    let tint: Color
    @Binding var selection: Int
    let busy: Bool
    var accessibilityTitle: String? = nil
    let action: (Int) -> Void
    @State private var previewLevel: Int?
    @State private var startLevel = 0
    @State private var engaged: Bool?
    private let labels = ["关", "1", "2", "3"]
    private let trackW: CGFloat = 172
    private let trackH: CGFloat = 38

    private var displayLevel: Int { previewLevel ?? selection }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(displayLevel == 0 ? Theme.ink3 : tint)
                .frame(width: 30, height: 30)
                .background(displayLevel == 0 ? Theme.tile : tint.opacity(0.14))
                .clipShape(Circle())
            Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
            Spacer(minLength: 8)
            track
        }
        .padding(.vertical, 9)
        .opacity(busy ? 0.55 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle ?? title)
        .accessibilityValue(displayLevel == 0 ? "关闭" : "\(displayLevel)档")
        .accessibilityAdjustableAction { direction in
            let next = min(3, max(0, selection + (direction == .increment ? 1 : -1)))
            if next != selection {
                // 不先写 selection：AppState.operate 要捕获操作前档位
                // 做失败回滚，先写会把 prev 污染成新档位（实测失败后
                // 假显示关、回不到 3 档）。乐观更新由 operate 统一做。
                action(next)
            }
        }
    }

    private var track: some View {
        let seg = trackW / 4
        return ZStack(alignment: .leading) {
            Capsule().fill(Theme.tile)
                .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
            if displayLevel > 0 {
                Capsule().fill(tint.opacity(0.32))
                    .frame(width: seg * CGFloat(displayLevel + 1) - 2)
            }
            Capsule()
                .fill(displayLevel == 0 ? Theme.surface : tint)
                .overlay(Capsule().stroke(
                    displayLevel == 0 ? Theme.stroke : tint.opacity(0.7),
                    lineWidth: 1.5))
                .shadow(color: .black.opacity(0.14), radius: 4, y: 1)
                .frame(width: seg - 4, height: trackH - 6)
                .offset(x: seg * CGFloat(displayLevel) + 2)
            HStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { i in
                    Text(labels[i])
                        .font(.system(size: 14, weight: i == displayLevel ? .bold : .medium,
                                      design: .rounded))
                        .foregroundColor(i == displayLevel
                                         ? (i == 0 ? Theme.ink : Color.white)
                                         : Theme.ink3)
                        .frame(width: seg)
                }
            }
        }
        .frame(width: trackW, height: trackH)
        .contentShape(Capsule())
        .animation(.spring(response: 0.3, dampingFraction: 0.82), value: displayLevel)
        .allowsHitTesting(!busy)
        .simultaneousGesture(
            DragGesture(minimumDistance: 16)
                .onChanged { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    if engaged == nil {
                        if abs(dx) > 12 && abs(dx) > abs(dy) * 1.4 {
                            engaged = true
                            startLevel = selection
                        } else if abs(dy) > 12 {
                            engaged = false
                        }
                    }
                    if engaged == true {
                        let level = min(3, max(0,
                            startLevel + Int((dx / 34).rounded())))
                        if level != displayLevel {
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                        previewLevel = level
                    }
                }
                .onEnded { _ in
                    if engaged == true, let level = previewLevel, level != selection {
                        // 同上：只下发不先写 selection，保住操作前档位供回滚
                        action(level)
                    }
                    engaged = nil
                    previewLevel = nil
                }
        )
    }
}

struct GrayPill: ButtonStyle {
    var on: Bool
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.medium))
            .frame(maxWidth: .infinity).padding(.vertical, 14)
            .foregroundColor(on ? .white : Theme.ink)
            .background(on ? Theme.mint : Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(on ? Theme.mint : Theme.stroke, lineWidth: 1))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }
}

// MARK: - 更多页（分组二级菜单）

struct MorePage: View {
    @EnvironmentObject var state: AppState
    @State private var confirmTrunk = false
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "更多")
                sectionTitle("车辆详情")
                VStack(spacing: 0) {
                    MenuLink(icon: "rotate.3d", title: "3D看车", note: "可旋转") {
                        Car3DPage()
                    }
                    menuDivider()
                    MenuLink(icon: "gauge.medium", title: "胎压详情",
                             note: state.car?.tireText.map { "\($0) bar" } ?? "") {
                        TireDetailPage()
                    }
                    menuDivider()
                    MenuLink(icon: "square.grid.2x2.fill", title: "桌面小组件", note: "") {
                        WidgetStatusPage()
                    }
                }.card()
                sectionTitle("其他功能")
                VStack(spacing: 0) {
                    Button { confirmTrunk = true } label: {
                        HStack(spacing: 12) {
                            TrunkIcon(open: false, color: Theme.mint)
                                .scaleEffect(0.82)
                                .frame(width: 36, height: 36)
                                .background(Theme.tile).cornerRadius(10)
                            Text("后备箱").font(.body).foregroundColor(Theme.ink)
                            Spacer()
                            Text("点按开启/关闭").font(.caption)
                                .foregroundColor(Theme.ink3).lineLimit(1)
                        }.padding(.vertical, 10).contentShape(Rectangle())
                    }
                    menuDivider()
                    Button { state.statusText = "尾翼暂无远程接口（只有蓝牙控制）" } label: {
                        menuRow(icon: "wind", title: "尾翼", note: "暂无远程接口")
                    }
                    menuDivider()
                    MenuLink(icon: "antenna.radiowaves.left.and.right",
                             title: "蓝牙扫描", note: "钥匙验证") {
                        BluetoothScanPage()
                    }
                }.card()
                sectionTitle("设置")
                VStack(spacing: 0) {
                    MenuLink(icon: "gearshape.fill", title: "外观与关于", note: "") {
                        SettingsPage()
                    }
                    menuDivider()
                    MenuLink(icon: "list.bullet.rectangle", title: "原始状态码", note: "") {
                        RawStatusPage()
                    }
                }.card()
                Button(role: .destructive) { state.logout() } label: {
                    Text("退出登录").frame(maxWidth: .infinity).padding(.vertical, 14)
                }
                .background(Theme.surface).cornerRadius(16)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.stroke, lineWidth: 1))
                Text("W控车 · 非官方应用，个人自用。")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .frame(maxWidth: .infinity)
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.bg.ignoresSafeArea())
        .refreshable { await state.refresh() }
        .confirmationDialog("确认操作后备箱？请确认车后无障碍物",
                            isPresented: $confirmTrunk, titleVisibility: .visible) {
            Button("开后备箱") {
                Task { await state.operate(.trunk(open: true)) }
            }
            Button("关后备箱") {
                Task { await state.operate(.trunk(open: false)) }
            }
            Button("取消", role: .cancel) {}
        }
    }
}

// MARK: - 二级页

struct TireDetailPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        // 不走 DetailPage 的 ScrollView：卡片撑满导航栏与底栏之间的
        // 全部高度，车模在卡片正中，提示钉在底栏上方
        VStack(spacing: 12) {
            if let car = state.car {
                // 俯视图居中透明底：深色带尾灯光晕版，浅色无灯版；
                // 无卡片底色无边框，直接融进页面背景，胎压数据在四轮外侧不压车模
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    // 车高同时受卡片高与宽约束：卡片变高时车只适度放大，
                    // 两侧留足芯片位置不压车；芯片纵向跟随车身四轮高度
                    let carH = min(h - 120, w * 1.18)
                    let chipX = max(46, w * 0.125)
                    ZStack {
                        carImage(scheme == .dark ? CarTopImage.topDark : CarTopImage.top,
                                 height: carH)
                            .shadow(color: .black.opacity(scheme == .dark ? 0.18 : 0.12),
                                    radius: 10, y: 6)
                            .position(x: w / 2, y: h / 2)
                        tireChip("左前", car.tiresKpa[0])
                            .position(x: chipX, y: h / 2 - carH * 0.33)
                        tireChip("右前", car.tiresKpa[1])
                            .position(x: w - chipX, y: h / 2 - carH * 0.33)
                        tireChip("左后", car.tiresKpa[2])
                            .position(x: chipX, y: h / 2 + carH * 0.33)
                        tireChip("右后", car.tiresKpa[3])
                            .position(x: w - chipX, y: h / 2 + carH * 0.33)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text("胎压为车辆上报值，冷胎参考 2.3–2.5 bar，以车门框标签为准。")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer()
                Text("暂无数据，返回上一页下拉刷新。").foregroundColor(Theme.ink3)
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("胎压详情")
        .navigationBarTitleDisplayMode(.inline)
    }
    private func tireChip(_ label: String, _ kpa: Double?) -> some View {
        let warn = kpa.map { $0 < 200 || $0 > 285 } ?? false
        return VStack(spacing: 1) {
            Text(label).font(.caption2).foregroundColor(Theme.ink3)
            Text(tireBar(kpa))
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundColor(warn ? Theme.socLow : Theme.ink)
            Text(tireKpa(kpa)).font(.caption2).foregroundColor(Theme.ink3)
        }
        .frame(width: 72)
        .padding(.vertical, 8)
    }
}

struct WidgetStatusPage: View {
    @EnvironmentObject var state: AppState
    @State private var buttons: [String] =
        CarSnapshot.load().widgetButtons ?? ["lock", "ac", "trunk", "find"]
    @State private var style: String =
        CarSnapshot.load().widgetStyle ?? "smart"

    private let options: [(key: String, title: String, icon: String)] = [
        ("lock", "锁车 / 解锁", "lock.fill"),
        ("ac", "空调开关", "fan.fill"),
        ("trunk", "后备箱开关", ""),
        ("find", "寻车鸣笛", "speaker.wave.2.fill"),
        ("window", "车窗升降", ""),
    ]

    var body: some View {
        DetailPage(title: "桌面小组件") {
            VStack(alignment: .leading, spacing: 10) {
                Text("同步状态").font(.headline)
                Text(state.widgetSyncText)
                    .font(.subheadline).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Button("立即同步并刷新车况") {
                    Task { await state.refresh() }
                }.buttonStyle(PrimaryButton()).disabled(state.busy)
            }.card()
            VStack(alignment: .leading, spacing: 10) {
                Text("快捷按钮").font(.headline)
                Text("勾选要显示的按钮并按顺序排列：小号组件显示前 3 个，中号/大号显示前 4 个。")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(options, id: \.key) { opt in
                    HStack(spacing: 10) {
                        if opt.key == "trunk" {
                            TrunkIcon(open: false, color: Theme.mint)
                                .scaleEffect(0.7)
                                .frame(width: 28, height: 24)
                        } else if opt.key == "window" {
                            WindowIcon(up: true, color: Theme.mint)
                                .scaleEffect(0.82)
                                .frame(width: 28, height: 24)
                        } else {
                            Image(systemName: opt.icon)
                                .frame(width: 24).foregroundColor(Theme.mint)
                        }
                        Text(opt.title)
                        Spacer()
                        if let idx = buttons.firstIndex(of: opt.key) {
                            Text("第 \(idx + 1) 个")
                                .font(.caption).foregroundColor(Theme.ink3)
                            Button {
                                move(opt.key, by: -1)
                            } label: { Image(systemName: "chevron.up") }
                            .disabled(idx == 0)
                            Button {
                                move(opt.key, by: 1)
                            } label: { Image(systemName: "chevron.down") }
                            .disabled(idx == buttons.count - 1)
                        }
                        Toggle("", isOn: Binding(
                            get: { buttons.contains(opt.key) },
                            set: { on in toggle(opt.key, on: on) }))
                            .labelsHidden().tint(Theme.mint)
                    }
                }
            }.card()
            VStack(alignment: .leading, spacing: 10) {
                Text("外观").font(.headline)
                Picker("外观", selection: $style) {
                    Text("智能").tag("smart")
                    Text("透明").tag("transparent")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.segmented)
                .onChange(of: style) { save() }
                Text("透明：无背景、白色文字带阴影，融进壁纸；智能：深浅色跟随系统。改完桌面小组件立即刷新，不用删了重加。")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }.card()
            VStack(alignment: .leading, spacing: 8) {
                Text("怎么添加").font(.headline)
                Text("1. 先在本页点「立即同步并刷新车况」\n2. 回桌面长按空白处 → 左上角「+」→ 搜「W控车」→ 添加（小/中/大三种尺寸）\n3. 按钮和外观在本页改，不用长按编辑小组件\n4. 若小组件还显示 --%，长按删掉旧小组件，重新添加一次")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("小组件数据走 App 与小组件的共享区。AltStore/SideStore 重签会给共享区改名，App 已自动识别真实组名（见上方状态里的组名）；若状态显示不可用，覆盖安装新版后删掉小组件重新添加。")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }.card()
        }
        .onAppear { state.syncWidgetSnapshot(car: state.car) }
    }

    private func toggle(_ key: String, on: Bool) {
        if on {
            if !buttons.contains(key) { buttons.append(key) }
        } else {
            // 至少留一个按钮
            if buttons.count > 1 { buttons.removeAll { $0 == key } }
        }
        save()
    }

    private func move(_ key: String, by delta: Int) {
        guard let i = buttons.firstIndex(of: key) else { return }
        let j = i + delta
        guard buttons.indices.contains(j) else { return }
        buttons.swapAt(i, j)
        save()
    }

    private func save() {
        var snap = CarSnapshot.load()
        snap.widgetButtons = buttons
        snap.widgetStyle = style
        snap.save()
        WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
    }
}

struct SettingsPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        DetailPage(title: "外观与关于") {
            VStack(spacing: 0) {
                menuRow(icon: "circle.lefthalf.filled", title: "外观",
                        note: scheme == .dark ? "深色（跟随系统）" : "浅色（跟随系统）", chevron: false)
                menuDivider()
                menuRow(icon: "car.fill", title: "车型",
                        note: Prefs.modelName.isEmpty ? "-" : Prefs.modelName, chevron: false)
                menuDivider()
                menuRow(icon: "number", title: "车牌",
                        note: Prefs.plate.isEmpty ? "-" : Prefs.plate, chevron: false)
            }.card()
            VStack(alignment: .leading, spacing: 8) {
                Text("关于 W控车").font(.headline)
                Text("非官方应用，个人自用。界面跟随系统深浅色；控车状态可能延迟，请以车辆实际状态为准。免费侧载签名 7 天过期需重签。")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }.card()
        }
    }
}

struct RawStatusPage: View {
    @EnvironmentObject var state: AppState
    @State private var copied = false
    var body: some View {
        DetailPage(title: "原始状态码") {
            VStack(alignment: .leading, spacing: 8) {
                Text(state.car?.rawStatus.isEmpty == false
                     ? (state.car?.rawStatus ?? "") : "暂无数据，先刷新车况。")
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("上面是日常刷新请求到的已知码。S1–S160 已对照确认：副驾加热开/关没有任何码变化，座椅状态不在这批码里；官方座椅状态接口要求客户端证书，云端同步已确认走不通，空调页显示本机下发值。")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await state.probeRawStatus() }
                } label: {
                    Text(state.rawProbing ? "探取中…" : "探取全部状态码（S1–S160）")
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .foregroundColor(.white)
                .background(Theme.mint).cornerRadius(12)
                .disabled(state.rawProbing)
                if !state.rawProbeText.isEmpty {
                    Text(state.rawProbeText)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundColor(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = state.rawProbeText
                        copied = true
                    } label: {
                        Text(copied ? "已复制，粘贴发回并注明当时档位"
                                    : "复制全部状态码")
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(Theme.mint)
                    .background(Theme.tile).cornerRadius(12)
                }
            }.card()
        }
    }
}

// MARK: - 表单小件

func field(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
    TextField(placeholder, text: text).keyboardType(keyboard).padding(13)
        .background(Theme.tile).cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.stroke, lineWidth: 1))
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.medium))
            .frame(maxWidth: .infinity).padding(.vertical, 13)
            .foregroundColor(.white)
            .liquidGlass(cornerRadius: 12, tint: Theme.mint, interactive: true)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
    }
}

extension View {
    /// 实色卡（空调/充电页）：不用液态玻璃，实色底+细描边
    func solidCard() -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.cardSolid)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20)
                .stroke(Theme.stroke, lineWidth: 1))
    }
    func card() -> some View {
        // 卡片走系统 Liquid Glass（iOS 26+），低版本回退普通材质；
        // 内容文字保持 ink 高对比，不堆叠玻璃
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .liquidGlass(cornerRadius: 20)
    }
}


