import SwiftUI
import CoreLocation
import Charts

// W控车自己的结构（参考特斯拉单页车辆主页 + 蔚来/小鹏底部标签的取向）：
// 底部四标签「车辆 / 充电 / 空调 / 更多」，不再左右滑动卡片，
// 与安卓第三方版的五页滑动+左侧指标列完全不同。
// 视觉：深藏青主卡 + 薄荷绿 #1FA87B + W 字标，克制无渐变发光。
enum Theme {
    static let bg = Color(red: 0.949, green: 0.953, blue: 0.957)
    static let surface = Color.white
    static let tile = Color(red: 0.945, green: 0.961, blue: 0.953)
    static let ink = Color(red: 0.043, green: 0.043, blue: 0.047)
    static let ink2 = Color(red: 0.329, green: 0.318, blue: 0.329)
    static let ink3 = Color(red: 0.482, green: 0.478, blue: 0.490)
    static let mint = Color(red: 0.122, green: 0.659, blue: 0.482)   // #1FA87B
    static let mintSoft = Color(red: 0.561, green: 0.816, blue: 0.698)
    static let navy = Color(red: 0.078, green: 0.106, blue: 0.165)   // 深藏青
    static let navy2 = Color(red: 0.122, green: 0.157, blue: 0.243)
    static let soc = Color(red: 0.353, green: 0.729, blue: 0.180)
    static let socLow = Color(red: 0.910, green: 0.271, blue: 0.235)
    static let ok = Color(red: 0.059, green: 0.541, blue: 0.302)
    static let stroke = Color(red: 0.910, green: 0.922, blue: 0.933)
    static let track = Color(red: 0.902, green: 0.902, blue: 0.925)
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
        .preferredColorScheme(.light)
    }
    private var brandHeader: some View {
        HStack(spacing: 10) {
            wMark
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
            .background(Theme.surface).cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.stroke, lineWidth: 1))
        }
    }
}

var wMark: some View {
    Text("W").font(.system(size: 20, weight: .heavy, design: .rounded))
        .foregroundColor(.white).frame(width: 40, height: 40)
        .background(Theme.navy).cornerRadius(11)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.mint).frame(height: 4)
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .padding(.horizontal, 8).padding(.bottom, 4)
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
    @State private var tab = 0
    @State private var confirm: ArcApi.Control?
    @State private var address = ""
    var body: some View {
        VStack(spacing: 0) {
            if state.busy || !state.errorText.isEmpty || !state.statusText.isEmpty {
                statusLine.padding(.horizontal, 16).padding(.top, 8)
            }
            TabView(selection: $tab) {
                VehiclePage(confirm: $confirm, address: address)
                    .tabItem { Label("车辆", systemImage: "car.fill") }.tag(0)
                ChargePage()
                    .tabItem { Label("充电", systemImage: "bolt.fill") }.tag(1)
                AcPage()
                    .tabItem { Label("空调", systemImage: "fan.fill") }.tag(2)
                MorePage()
                    .tabItem { Label("更多", systemImage: "ellipsis.circle.fill") }.tag(3)
            }
            .tint(Theme.mint)
        }
        .task {
            if state.car == nil { await state.refresh() }
            await loadAddress()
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
        let loc = CLLocation(latitude: lat, longitude: lon)
        if let place = try? await CLGeocoder().reverseGeocodeLocation(loc).first {
            let parts = [place.administrativeArea, place.locality, place.subLocality,
                         place.thoroughfare, place.subThoroughfare, place.name]
                .compactMap { $0 }
            var seen: [String] = []
            for p in parts where !seen.contains(p) { seen.append(p) }
            address = seen.joined()
        }
    }
}

// MARK: - 通用小件

@ViewBuilder
func carImage(_ img: UIImage?, height: CGFloat) -> some View {
    if let img {
        Image(uiImage: img).resizable().scaledToFit().frame(height: height)
    } else {
        Image(systemName: "car.fill").font(.system(size: 60))
            .foregroundColor(Theme.ink3).frame(height: height)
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
            wMark
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 20, weight: .bold))
                Text(subtitle).font(.caption).foregroundColor(Theme.ink3)
            }
            Spacer()
            Button { Task { await state.refresh() } } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(Theme.surface).clipShape(Circle())
                    .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
                    .foregroundColor(Theme.navy)
            }.disabled(state.busy)
        }
    }
    private var subtitle: String {
        let model = Prefs.modelName.isEmpty ? "我的车" : Prefs.modelName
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
        .padding(14).background(Theme.surface).cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.stroke, lineWidth: 1))
    }
}

// MARK: - 车辆页（仪表盘式单页）

struct VehiclePage: View {
    @EnvironmentObject var state: AppState
    @Binding var confirm: ArcApi.Control?
    var address: String
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "车辆")
                if let car = state.car {
                    heroCard(car)
                    sectionTitle("快捷控车")
                    controlCard(car)
                    sectionTitle("车况")
                    infoGrid(car)
                    locationCard(car)
                } else {
                    emptyCard
                }
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .refreshable { await state.refresh() }
    }
    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "car").font(.system(size: 40)).foregroundColor(Theme.ink3)
            Text("暂无车况数据，下拉或点右上角刷新。").foregroundColor(Theme.ink3)
        }.frame(maxWidth: .infinity).padding(.vertical, 40).card()
    }
    private func heroCard(_ car: CarState) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("电量").font(.caption).foregroundColor(.white.opacity(0.65))
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(intText(car.soc))
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                    Text("%").font(.title3).foregroundColor(.white.opacity(0.65))
                }
                Text("续航 \(intText(car.rangeKm)) km")
                    .font(.subheadline).foregroundColor(.white.opacity(0.85))
                socBar(car).padding(.vertical, 4)
                HStack(spacing: 6) {
                    heroChip(car.locked == true ? "已锁车" : "未锁车",
                             icon: car.locked == true ? "lock.fill" : "lock.open.fill")
                    heroChip(car.charging == true ? "充电中" : parkText(car),
                             icon: car.charging == true ? "bolt.fill" : "p.square.fill")
                }
                if let t = car.updatedText, t.count >= 16 {
                    Text("\(String(t.dropFirst(11).prefix(5))) 更新")
                        .font(.caption2).foregroundColor(.white.opacity(0.55))
                }
            }
            Spacer(minLength: 0)
            carImage(CarImage.hero, height: 200)
        }
        .padding(18).background(Theme.navy).cornerRadius(22)
        .foregroundColor(.white)
    }
    private func socBar(_ car: CarState) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.18))
                RoundedRectangle(cornerRadius: 3)
                    .fill((car.soc ?? 100) <= 20 ? Theme.socLow : Theme.mintSoft)
                    .frame(width: geo.size.width * CGFloat(min(max((car.soc ?? 0) / 100, 0), 1)))
            }
        }.frame(height: 6)
    }
    private func heroChip(_ text: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.caption2)
            Text(text).font(.caption)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(Color.white.opacity(0.14)).cornerRadius(20)
    }
    private func parkText(_ car: CarState) -> String {
        (car.speedKmh ?? 0) > 0 ? "行驶中 \(intText(car.speedKmh)) km/h" : "已驻车"
    }
    private func controlCard(_ car: CarState) -> some View {
        HStack(spacing: 0) {
            controlBtn(car.locked == true ? "已锁" : "未锁",
                       icon: car.locked == true ? "lock.fill" : "lock.open.fill",
                       on: car.locked == true) {
                confirm = .lock(!(car.locked ?? false))
            }
            controlBtn("空调", icon: "fan.fill", on: car.acOn == true) {
                Task { await state.operate(.ac(on: !(car.acOn ?? false), temp: state.acTemp)) }
            }
            controlBtn("车窗", icon: "macwindow", on: car.windowOpen == true) {
                confirm = .window(open: !(car.windowOpen ?? false))
            }
            controlBtn("寻车", icon: "speaker.wave.2.fill", on: false) {
                Task { await state.operate(.find) }
            }
        }.padding(.vertical, 16).card()
    }
    private func controlBtn(_ title: String, icon: String, on: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 20))
                    .frame(width: 56, height: 56)
                    .background(on ? Theme.mint : Theme.tile)
                    .foregroundColor(on ? .white : Theme.navy)
                    .cornerRadius(18)
                Text(title).font(.caption).foregroundColor(Theme.ink2)
            }.frame(maxWidth: .infinity)
        }.disabled(state.busy)
    }
    private func infoGrid(_ car: CarState) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                InfoTile(icon: "thermometer.medium", label: "车内温度", value: tempText(car.insideTemp))
                InfoTile(icon: "thermometer.snowflake", label: "车外温度", value: tempText(car.outsideTemp))
            }
            HStack(spacing: 12) {
                InfoTile(icon: "gauge.medium", label: "胎压 bar",
                         value: car.tiresKpa.map { tireBar($0) }.joined(separator: " · "))
                InfoTile(icon: "shield.lefthalf.filled", label: "哨兵模式",
                         value: car.sentryOn == true ? "开启" : "关闭")
            }
            HStack(spacing: 12) {
                InfoTile(icon: "speedometer", label: "总里程", value: "\(intText(car.odoKm)) km")
                InfoTile(icon: "gauge.with.needle", label: "车速", value: "\(intText(car.speedKmh)) km/h")
            }
        }
    }
    @ViewBuilder private func locationCard(_ car: CarState) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.circle.fill").font(.system(size: 26))
                .foregroundColor(Theme.mint)
            VStack(alignment: .leading, spacing: 2) {
                Text("车辆位置").font(.caption).foregroundColor(Theme.ink3)
                if let lat = car.latitude, let lon = car.longitude,
                   let url = URL(string: "https://maps.apple.com/?ll=\(lat),\(lon)&q=车辆位置") {
                    Link(address.isEmpty ? String(format: "%.5f, %.5f", lat, lon) : address,
                         destination: url)
                        .font(.subheadline).foregroundColor(Theme.ink).lineLimit(2)
                } else {
                    Text("位置未知").font(.subheadline).foregroundColor(Theme.ink3)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundColor(Theme.ink3)
        }.card()
    }
}

// MARK: - 充电页

struct ChargePage: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "充电")
                if let car = state.car {
                    ringCard(car)
                    sectionTitle(car.charging == true ? "实时充电功率" : "充电功率曲线")
                    curveCard(car)
                    sectionTitle("充电详情")
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            InfoTile(icon: "bolt.fill",
                                     label: car.powerEstimated ? "充电功率（估算）" : "充电功率",
                                     value: car.effectivePowerKw.map { String(format: "%.1f kW", $0) } ?? "- kW")
                            InfoTile(icon: "clock.fill", label: "剩余时间",
                                     value: car.chargeLeftMin.map { $0 > 0 ? "\(Int($0.rounded())) 分钟" : "-" } ?? "-")
                        }
                        HStack(spacing: 12) {
                            InfoTile(icon: "thermometer.medium", label: "电池温度",
                                     value: car.batteryTemp.map { "\(Int($0.rounded()))℃" } ?? "-")
                            InfoTile(icon: "waveform.path", label: "充电电流",
                                     value: car.chargeCurrent.map { String(format: "%.1f A", abs($0)) } ?? "- A")
                        }
                        HStack(spacing: 12) {
                            InfoTile(icon: "battery.100", label: "充电上限",
                                     value: car.chargeLimit.map { "\(Int($0.rounded()))%" } ?? "--")
                            InfoTile(icon: "gauge.with.needle", label: "预计续航",
                                     value: "\(intText(car.rangeKm)) km")
                        }
                    }
                    Text("数据来自车辆上报，仅作参考。")
                        .font(.footnote).foregroundColor(Theme.ink3)
                } else {
                    Text("暂无数据，下拉刷新。").foregroundColor(Theme.ink3).padding(.top, 40)
                }
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .refreshable { await state.refresh() }
    }
    private func ringCard(_ car: CarState) -> some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().stroke(Theme.track, lineWidth: 14)
                Circle()
                    .trim(from: 0, to: CGFloat(min(max((car.soc ?? 0) / 100, 0), 1)))
                    .stroke((car.soc ?? 100) <= 20 ? Theme.socLow : Theme.mint,
                            style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(intText(car.soc))
                            .font(.system(size: 56, weight: .bold, design: .rounded))
                        Text("%").foregroundColor(Theme.ink3)
                    }
                    Text(car.charging == true ? "充电中"
                         : (car.plugged == true ? "已插枪 · 未充电" : "未充电"))
                        .font(.subheadline)
                        .foregroundColor(car.charging == true ? Theme.mint : Theme.ink3)
                }
            }.frame(width: 210, height: 210)
            Text("预计续航 \(intText(car.rangeKm)) km · 总里程 \(intText(car.odoKm)) km")
                .font(.subheadline).foregroundColor(Theme.ink2)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 24).card()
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
                     ? "充电中打开 App 时每分钟采样一次；切到后台会暂停采样。"
                     : "非充电状态显示上次充电曲线；下次充电打开 App 会继续记录。")
                    .font(.footnote).foregroundColor(Theme.ink3)
            } else {
                Text(car.charging == true
                     ? "正在采样充电功率，攒够两个点就画曲线（每分钟一个点）。"
                     : "暂无充电曲线。下次充电时打开 App 停留在本页，会自动记录功率曲线。")
                    .font(.subheadline).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).card()
    }
}

// MARK: - 空调页

struct AcPage: View {
    @EnvironmentObject var state: AppState
    @State private var wheelHeat = 0
    @State private var seatHeat = 0
    @State private var seatVent = 0
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "空调")
                if let car = state.car {
                    tempCard(car)
                    sectionTitle("座椅与方向盘")
                    VStack(spacing: 18) {
                        segmentRow(icon: "steeringwheel", title: "方向盘加热",
                                   options: ["关", "1", "2", "3"], selection: $wheelHeat) { level in
                            Task { await state.operate(.wheelHeat(level: level)) }
                        }
                        segmentRow(icon: "sun.max.fill", title: "主驾座椅加热",
                                   options: ["关", "1", "2", "3"], selection: $seatHeat) { level in
                            Task { await state.operate(.seatHeat(level: level)) }
                        }
                        segmentRow(icon: "fan.fill", title: "主驾座椅通风",
                                   options: ["关", "1", "2", "3"], selection: $seatVent) { level in
                            Task { await state.operate(.seatVent(level: level)) }
                        }
                        Text("已接官方指令编码，点档位直接下发；状态看顶部提示。")
                            .font(.footnote).foregroundColor(Theme.ink3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.card()
                } else {
                    Text("暂无数据，下拉刷新。").foregroundColor(Theme.ink3).padding(.top, 40)
                }
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .refreshable { await state.refresh() }
    }
    private func tempCard(_ car: CarState) -> some View {
        VStack(spacing: 18) {
            HStack {
                Label("车内 \(tempText(car.insideTemp))", systemImage: "thermometer.medium")
                Spacer()
                Label("车外 \(tempText(car.outsideTemp))", systemImage: "thermometer.snowflake")
            }.font(.subheadline).foregroundColor(Theme.ink2)
            HStack {
                roundStep("minus") { state.acTemp = max(16, state.acTemp - 1) }
                Spacer()
                VStack(spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(state.acTemp)")
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.navy)
                        Text("℃").font(.title3).foregroundColor(Theme.ink3)
                    }
                    Text("设定温度").font(.caption).foregroundColor(Theme.ink3)
                }
                Spacer()
                roundStep("plus") { state.acTemp = min(32, state.acTemp + 1) }
            }
            HStack(spacing: 12) {
                Button(car.acOn == true ? "关空调" : "开空调") {
                    Task { await state.operate(.ac(on: !(car.acOn ?? false), temp: state.acTemp)) }
                }.buttonStyle(GrayPill(on: car.acOn == true)).disabled(state.busy)
                Button(car.windowOpen == true ? "关窗" : "一键降窗") {
                    Task { await state.operate(.window(open: !(car.windowOpen ?? false))) }
                }.buttonStyle(GrayPill(on: car.windowOpen == true)).disabled(state.busy)
            }
        }.card()
    }
    private func roundStep(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .frame(width: 54, height: 54)
                .background(Theme.tile).clipShape(Circle())
                .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
                .foregroundColor(Theme.navy)
        }
    }
    private func segmentRow(icon: String, title: String, options: [String],
                            selection: Binding<Int>,
                            action: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundColor(Theme.mint).frame(width: 22)
            Text(title).font(.subheadline).lineLimit(1).fixedSize()
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                ForEach(options.indices, id: \.self) { i in
                    Button {
                        selection.wrappedValue = i
                        action(i)
                    } label: {
                        Text(options[i])
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1).fixedSize()
                            .frame(width: 42, height: 34)
                    }
                    .disabled(state.busy)
                        .background(selection.wrappedValue == i ? Theme.surface : Color.clear)
                        .foregroundColor(selection.wrappedValue == i ? Theme.mint : Theme.ink2)
                        .cornerRadius(16)
                }
            }.padding(3).background(Theme.tile).cornerRadius(19)
        }
    }
}

struct GrayPill: ButtonStyle {
    var on: Bool
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.medium))
            .frame(maxWidth: .infinity).padding(.vertical, 14)
            .background(on ? Theme.mint : Theme.tile)
            .foregroundColor(on ? .white : Theme.navy)
            .cornerRadius(16)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }
}

// MARK: - 更多页

struct MorePage: View {
    @EnvironmentObject var state: AppState
    @State private var confirmTrunk = false
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "更多")
                if let car = state.car {
                    sectionTitle("胎压")
                    tireCard(car)
                    sectionTitle("其他功能")
                    VStack(spacing: 0) {
                        moreRow(icon: "car.side.fill", title: "后备箱",
                                note: "点按开启") { confirmTrunk = true }
                        Divider().padding(.leading, 52)
                        moreRow(icon: "wind", title: "尾翼",
                                note: "暂无远程接口") { state.statusText = "尾翼暂无远程接口（只有蓝牙控制）" }
                        Divider().padding(.leading, 52)
                        moreRow(icon: "antenna.radiowaves.left.and.right", title: "蓝牙钥匙",
                                note: "iOS 暂不支持") { state.statusText = "蓝牙钥匙暂不支持" }
                    }.card()
                    sectionTitle("行程")
                    VStack(alignment: .leading, spacing: 6) {
                        Text("行程记录").font(.headline)
                        Text("官方接口暂未开放行程数据，这里先占位。当前总里程 \(intText(car.odoKm)) km。")
                            .font(.subheadline).foregroundColor(Theme.ink3)
                    }.card()
                    if !car.rawStatus.isEmpty {
                        Text("原始状态码：\(car.rawStatus)")
                            .font(.caption2).foregroundColor(Theme.ink3)
                    }
                } else {
                    Text("暂无数据，下拉刷新。").foregroundColor(Theme.ink3).padding(.top, 40)
                }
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
        .refreshable { await state.refresh() }
        .confirmationDialog("确认开后备箱？请确认车后无障碍物",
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
    private func tireCard(_ car: CarState) -> some View {
        HStack(spacing: 16) {
            carImage(CarImage.interior, height: 170)
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    tireCell("左前", car.tiresKpa[0])
                    tireCell("右前", car.tiresKpa[1])
                }
                HStack(spacing: 12) {
                    tireCell("左后", car.tiresKpa[2])
                    tireCell("右后", car.tiresKpa[3])
                }
            }
        }.card()
    }
    private func tireCell(_ label: String, _ kpa: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundColor(Theme.ink3)
            Text(tireBar(kpa)).font(.system(size: 22, weight: .semibold, design: .rounded))
            Text(tireKpa(kpa)).font(.caption2).foregroundColor(Theme.ink3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).background(Theme.tile).cornerRadius(14)
    }
    private func moreRow(icon: String, title: String, note: String,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16))
                    .foregroundColor(Theme.mint)
                    .frame(width: 36, height: 36)
                    .background(Theme.tile).cornerRadius(10)
                Text(title).font(.body).foregroundColor(Theme.ink)
                Spacer()
                Text(note).font(.caption).foregroundColor(Theme.ink3)
                Image(systemName: "chevron.right").font(.caption).foregroundColor(Theme.ink3)
            }.padding(.vertical, 10)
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
            .background(Theme.mint.opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.35))
            .foregroundColor(.white).cornerRadius(12)
    }
}

extension View {
    func card() -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(18).background(Theme.surface).cornerRadius(20)
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.stroke, lineWidth: 1))
    }
}
