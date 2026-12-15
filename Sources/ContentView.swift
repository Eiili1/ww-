import SwiftUI
import CoreLocation

// W控车自己的视觉：借鉴安卓版多页滑动+俯视车图+指标列结构，
// 但用 W卡片一脉的薄荷绿标识、W 字标、自己的排版细节，不照抄。
enum Theme {
    static let bg = Color(red: 0.965, green: 0.965, blue: 0.969)
    static let surface = Color.white
    static let tile = Color(red: 0.949, green: 0.961, blue: 0.957)
    static let ink = Color(red: 0.043, green: 0.043, blue: 0.047)
    static let ink2 = Color(red: 0.329, green: 0.318, blue: 0.329)
    static let ink3 = Color(red: 0.482, green: 0.478, blue: 0.490)
    static let mint = Color(red: 0.122, green: 0.659, blue: 0.482)
    static let mintSoft = Color(red: 0.561, green: 0.816, blue: 0.698)
    static let soc = Color(red: 0.353, green: 0.729, blue: 0.180)
    static let socLow = Color(red: 0.910, green: 0.271, blue: 0.235)
    static let ok = Color(red: 0.059, green: 0.541, blue: 0.302)
    static let stroke = Color(red: 0.925, green: 0.933, blue: 0.945)
    static let track = Color(red: 0.902, green: 0.902, blue: 0.925)
    static let btnCircle = Color(red: 0.847, green: 0.847, blue: 0.855)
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
                        statusBar
                        if state.phase == .loggedOut { LoginView() } else { AuthView() }
                        Text("非官方应用，个人自用。控车状态可能延迟，请以车辆实际状态为准。")
                            .font(.footnote).foregroundColor(Theme.ink3)
                    }.padding(.horizontal, 16).padding(.vertical, 12)
                }
            case .ready:
                CarPagerView()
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
    @ViewBuilder var statusBar: some View {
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
        .background(Theme.mint).cornerRadius(11)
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

struct CarPagerView: View {
    @EnvironmentObject var state: AppState
    @State private var page = 0
    @State private var confirm: ArcApi.Control?
    @State private var address = ""
    private let titles = ["车况", "充电", "空调", "蓝牙", "行程"]
    var body: some View {
        VStack(spacing: 0) {
            topBar
            if state.busy || !state.errorText.isEmpty || !state.statusText.isEmpty {
                statusLine.padding(.horizontal, 16).padding(.bottom, 6)
            }
            TabView(selection: $page) {
                OverviewPage(confirm: $confirm, address: address).tag(0)
                ChargePage().tag(1)
                AcPage().tag(2)
                BluetoothPage(confirm: $confirm).tag(3)
                TripPage().tag(4)
            }.tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 7) {
                ForEach(0..<titles.count, id: \.self) { i in
                    Circle().fill(i == page ? Theme.mint : Theme.track)
                        .frame(width: i == page ? 8 : 6, height: i == page ? 8 : 6)
                }
            }.padding(.vertical, 10)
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
    private var topBar: some View {
        HStack {
            Menu {
                Button("刷新车况") { Task { await state.refresh() } }
                Button("退出登录", role: .destructive) { state.logout() }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(Theme.surface).clipShape(Circle())
                    .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
                    .foregroundColor(Theme.ink)
            }
            Spacer()
            Text(titles[page]).font(.system(size: 19, weight: .medium))
            Spacer()
            Button { Task { await state.refresh() } } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(Theme.surface).clipShape(Circle())
                    .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
                    .foregroundColor(Theme.ink)
            }.disabled(state.busy)
        }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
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

struct OverviewPage: View {
    @EnvironmentObject var state: AppState
    @Binding var confirm: ArcApi.Control?
    var address: String
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if let car = state.car {
                    mainArea(car)
                    addressRow(car)
                    controlRow(car)
                    if !car.rawStatus.isEmpty {
                        Text("原始状态码：\(car.rawStatus)")
                            .font(.caption2).foregroundColor(Theme.ink3).padding(.top, 12)
                    }
                } else {
                    Text("暂无车况数据，点右上角刷新获取。")
                        .foregroundColor(Theme.ink3).padding(.top, 40)
                }
            }.padding(.horizontal, 20).padding(.bottom, 8)
        }
    }
    private func mainArea(_ car: CarState) -> some View {
        ZStack(alignment: .topLeading) {
            HStack { Spacer(); carImage(CarImage.hero, height: 470).offset(x: 46) }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text("W控车").font(.caption.weight(.bold)).foregroundColor(Theme.mint)
                    Text("· \(Prefs.plate.isEmpty ? "极狐" : Prefs.plate)")
                        .font(.caption).foregroundColor(Theme.ink3)
                }
                Text(Prefs.modelName.isEmpty ? "我的车" : Prefs.modelName)
                    .font(.system(size: 34, weight: .semibold)).padding(.top, 4)
                HStack(spacing: 5) {
                    Circle().fill(Theme.soc).frame(width: 7, height: 7)
                    Text(parkText(car)).font(.subheadline).foregroundColor(Theme.ink2)
                }.padding(.top, 6)
                VStack(alignment: .leading, spacing: 20) {
                    metric(icon: "gauge.with.needle",
                           value: car.rangeKm.map { "\(Int($0.rounded()))" } ?? "--",
                           unit: "km",
                           label: "续航 · \(car.sentryOn == true ? "哨兵开启" : "哨兵关闭")")
                    metric(icon: "battery.75",
                           value: car.soc.map { "\(Int($0.rounded()))" } ?? "--",
                           unit: "%",
                           label: "电量 · \(car.charging == true ? "充电中" : "未充电")")
                    metric(icon: "thermometer.medium",
                           value: car.insideTemp.map { String(format: "%.1f°", $0) } ?? "--",
                           unit: "C", label: "车内温度")
                    tireMetric(car)
                    metric(icon: "speedometer",
                           value: car.odoKm.map { "\(Int($0.rounded()))" } ?? "--",
                           unit: "", label: "总里程 km")
                }.padding(.top, 26)
            }
        }
    }
    private func parkText(_ car: CarState) -> String {
        var s = (car.speedKmh ?? 0) > 0 ? "行驶中" : "已驻车"
        if let t = car.updatedText, t.count >= 16 {
            s += " · \(String(t.dropFirst(11).prefix(5))) 更新"
        }
        return s
    }
    private func metric(icon: String, value: String, unit: String, label: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 17)).foregroundColor(Theme.mint)
                .frame(width: 42, height: 42).background(Theme.tile).clipShape(Circle())
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value).font(.system(size: 23, weight: .medium, design: .rounded))
                    if !unit.isEmpty { Text(unit).font(.subheadline).foregroundColor(Theme.ink3) }
                }
                Text(label).font(.caption).foregroundColor(Theme.ink3)
            }
        }
    }
    private func tireMetric(_ car: CarState) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "gauge.medium").font(.system(size: 17)).foregroundColor(Theme.mint)
                .frame(width: 42, height: 42).background(Theme.tile).clipShape(Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text("\(tireBar(car.tiresKpa[0])) · \(tireBar(car.tiresKpa[1]))")
                    .font(.system(size: 19, weight: .medium, design: .rounded))
                Text("\(tireBar(car.tiresKpa[2])) · \(tireBar(car.tiresKpa[3]))")
                    .font(.system(size: 19, weight: .medium, design: .rounded))
                Text("胎压 bar").font(.caption).foregroundColor(Theme.ink3)
            }
        }
    }
    @ViewBuilder private func addressRow(_ car: CarState) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "mappin").font(.caption).foregroundColor(Theme.mint)
            if let lat = car.latitude, let lon = car.longitude,
               let url = URL(string: "https://maps.apple.com/?ll=\(lat),\(lon)&q=车辆位置") {
                Link(address.isEmpty ? String(format: "%.5f, %.5f", lat, lon) : address,
                     destination: url)
                    .font(.subheadline).foregroundColor(Theme.ink2).lineLimit(1)
            } else {
                Text("位置未知").font(.subheadline).foregroundColor(Theme.ink3)
            }
            Spacer()
        }.padding(.top, 14)
    }
    private func controlRow(_ car: CarState) -> some View {
        HStack(spacing: 0) {
            grayBtn(car.locked == true ? "已锁" : "未锁",
                    icon: car.locked == true ? "lock" : "lock.open",
                    on: car.locked == true) { confirm = .lock(!(car.locked ?? false)) }
            grayBtn("空调", icon: "fan", on: car.acOn == true) {
                Task { await state.operate(.ac(on: !(car.acOn ?? false), temp: state.acTemp)) }
            }
            grayBtn("车窗", icon: "macwindow", on: car.windowOpen == true) {
                confirm = .window(open: !(car.windowOpen ?? false))
            }
            grayBtn("寻车", icon: "speaker.wave.2", on: false) {
                Task { await state.operate(.find) }
            }
            grayBtn("W卡片", icon: "rectangle.on.rectangle", on: false) {
                state.statusText = "W卡片在车机上，这里是 W控车"
            }
        }.padding(.top, 16)
    }
    private func grayBtn(_ title: String, icon: String, on: Bool,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 20))
                    .frame(width: 58, height: 58)
                    .background(on ? Theme.mint : Theme.btnCircle)
                    .foregroundColor(on ? .white : Theme.ink2)
                    .clipShape(Circle())
                Text(title).font(.caption).foregroundColor(Theme.ink2)
            }.frame(maxWidth: .infinity)
        }.disabled(state.busy)
    }
}

struct ChargePage: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if let car = state.car {
                    ZStack(alignment: .topLeading) {
                        HStack { Spacer(); carImage(CarImage.hero, height: 400).offset(x: 60) }
                        HStack(alignment: .top, spacing: 18) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("当前电量").font(.subheadline).foregroundColor(Theme.ink3)
                                HStack(alignment: .firstTextBaseline, spacing: 2) {
                                    Text(car.soc.map { "\(Int($0.rounded()))" } ?? "--")
                                        .font(.system(size: 64, weight: .semibold, design: .rounded))
                                    Text("%").font(.title3).foregroundColor(Theme.ink3)
                                }
                                Text("预计续航 \(car.rangeKm.map { "\(Int($0.rounded()))" } ?? "--") km")
                                    .font(.title3).foregroundColor(Theme.ink2).padding(.bottom, 26)
                                chargeRow(icon: "bolt",
                                          value: car.charging == true ? "充电中" : "未充电",
                                          label: "充电状态")
                                chargeRow(icon: "battery.100",
                                          value: car.chargeLimit.map { "\(Int($0.rounded()))%" } ?? "--",
                                          label: "充电上限")
                            }
                            socBar(car)
                        }
                    }
                    chargeCard(car)
                } else {
                    Text("暂无数据").foregroundColor(Theme.ink3).padding(.top, 40)
                }
            }.padding(.horizontal, 20).padding(.bottom, 8)
        }
    }
    private func socBar(_ car: CarState) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3).fill(Theme.track).frame(width: 5)
                RoundedRectangle(cornerRadius: 3)
                    .fill((car.soc ?? 100) <= 20 ? Theme.socLow : Theme.soc)
                    .frame(width: 5,
                           height: geo.size.height * CGFloat(min(max((car.soc ?? 0) / 100, 0), 1)))
            }
        }.frame(width: 5, height: 300).padding(.top, 30)
    }
    private func chargeRow(icon: String, value: String, label: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 18)).foregroundColor(Theme.mint)
                .frame(width: 46, height: 46).background(Theme.tile).clipShape(Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.system(size: 20, weight: .medium))
                Text(label).font(.caption).foregroundColor(Theme.ink3)
            }
        }.padding(.bottom, 18)
    }
    private func chargeCard(_ car: CarState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(car.charging == true ? "车辆充电中" : "车辆未充电")
                    .font(.system(size: 19, weight: .medium))
                Spacer()
                Text("仅作参考").font(.caption).foregroundColor(Theme.ink3)
            }
            HStack {
                infoCell("估算充电功率",
                         car.chargePowerKw.map { String(format: "%.1f", $0) } ?? "-", unit: "kW")
                Divider().frame(height: 44)
                infoCell("剩余时间",
                         car.chargeLeftMin.map { $0 > 0 ? "\(Int($0.rounded()))" : "-" } ?? "-",
                         unit: "分钟")
            }
            Divider()
            HStack {
                infoCell("电池温度",
                         car.batteryTemp.map { "\(Int($0.rounded()))" } ?? "-", unit: "℃")
                infoCell("充电电流",
                         car.chargeCurrent.map { String(format: "%.1f", $0) } ?? "-", unit: "A")
            }
        }.card()
    }
    private func infoCell(_ label: String, _ value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.subheadline).foregroundColor(Theme.ink3)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 24, weight: .medium, design: .rounded))
                Text(unit).font(.caption).foregroundColor(Theme.ink3)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AcPage: View {
    @EnvironmentObject var state: AppState
    @State private var wheelHeat = 0
    @State private var seatHeat = 0
    @State private var seatVent = 0
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                if let car = state.car {
                    tireCar(car, img: CarImage.interior, height: 330)
                    acCard(car)
                } else {
                    Text("暂无数据").foregroundColor(Theme.ink3).padding(.top, 40)
                }
            }.padding(.horizontal, 20).padding(.bottom, 8)
        }
    }
    private func acCard(_ car: CarState) -> some View {
        VStack(spacing: 18) {
            HStack {
                Text(car.insideTemp.map { "车内 \(String(format: "%.1f", $0))℃" } ?? "")
                    .font(.caption).foregroundColor(Theme.ink3)
                Spacer()
                Text("加热/通风暂无接口，仅占位").font(.caption).foregroundColor(Theme.ink3)
            }
            HStack {
                roundStep("chevron.left") { state.acTemp = max(16, state.acTemp - 1) }
                Spacer()
                VStack(spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(state.acTemp - 1)").font(.title3).foregroundColor(Theme.ink3)
                        Text("\(state.acTemp)")
                            .font(.system(size: 40, weight: .semibold, design: .rounded))
                        Text("\(state.acTemp + 1)").font(.title3).foregroundColor(Theme.ink3)
                    }
                    Text("设定温度").font(.caption).foregroundColor(Theme.ink3)
                }
                Spacer()
                roundStep("chevron.right") { state.acTemp = min(32, state.acTemp + 1) }
            }
            segmentRow(icon: "steeringwheel", title: "方向盘加热",
                       options: ["关", "开"], selection: $wheelHeat)
            segmentRow(icon: "sun.max", title: "座椅加热",
                       options: ["关", "1", "2", "3"], selection: $seatHeat)
            segmentRow(icon: "fan", title: "座椅通风",
                       options: ["关", "1", "2", "3"], selection: $seatVent)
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
            Image(systemName: icon).font(.system(size: 16, weight: .medium))
                .frame(width: 52, height: 52)
                .background(Theme.tile).clipShape(Circle())
                .overlay(Circle().stroke(Theme.mintSoft, lineWidth: 2))
                .foregroundColor(Theme.ink2)
        }
    }
    private func segmentRow(icon: String, title: String, options: [String],
                            selection: Binding<Int>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundColor(Theme.ink2)
            Text(title).font(.subheadline)
            Spacer()
            HStack(spacing: 0) {
                ForEach(options.indices, id: \.self) { i in
                    Button(options[i]) { selection.wrappedValue = i }
                        .font(.subheadline)
                        .padding(.horizontal, 14).padding(.vertical, 8)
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
        configuration.label.font(.body)
            .frame(maxWidth: .infinity).padding(.vertical, 14)
            .background(on ? Theme.mint : Theme.tile)
            .foregroundColor(on ? .white : Theme.ink)
            .cornerRadius(16)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }
}

func tireCar(_ car: CarState, img: UIImage?, height: CGFloat) -> some View {
    ZStack {
        carImage(img, height: height)
        VStack {
            HStack { Text(tireKpa(car.tiresKpa[0])); Spacer(); Text(tireKpa(car.tiresKpa[1])) }
            Spacer()
            HStack { Text(tireKpa(car.tiresKpa[2])); Spacer(); Text(tireKpa(car.tiresKpa[3])) }
        }
        .font(.subheadline).foregroundColor(Theme.ink2)
        .frame(height: height * 0.72).padding(.horizontal, 6)
    }
}

struct BluetoothPage: View {
    @EnvironmentObject var state: AppState
    @Binding var confirm: ArcApi.Control?
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                if let car = state.car {
                    tireCar(car, img: CarImage.hero, height: 330)
                    HStack(spacing: 5) {
                        Image(systemName: "antenna.radiowaves.left.and.right").font(.caption)
                        Text("蓝牙未连接（iOS 暂不支持蓝牙钥匙）")
                    }.font(.subheadline).foregroundColor(Theme.ink3).padding(.vertical, 12)
                    gridCard(car)
                } else {
                    Text("暂无数据").foregroundColor(Theme.ink3).padding(.top, 40)
                }
            }.padding(.horizontal, 20).padding(.bottom, 8)
        }
    }
    private func gridCard(_ car: CarState) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                gridBtn("车锁", icon: "lock", on: car.locked == true) {
                    confirm = .lock(!(car.locked ?? false))
                }
                gridBtn("车窗", icon: "macwindow", on: car.windowOpen == true) {
                    confirm = .window(open: !(car.windowOpen ?? false))
                }
            }
            HStack(spacing: 12) {
                gridBtn("后备箱", icon: "car.side", on: false) {
                    state.statusText = "后备箱暂无接口"
                }
                gridBtn("寻车", icon: "speaker.wave.2", on: false) {
                    Task { await state.operate(.find) }
                }
            }
            HStack(spacing: 12) {
                gridBtn("尾翼", icon: "wind", on: false) {
                    state.statusText = "尾翼暂无接口"
                }
                gridBtn("W控车", icon: "w.square", on: false) {
                    state.statusText = "W控车 · 自己的车，自己控"
                }
            }
        }.card()
    }
    private func gridBtn(_ title: String, icon: String, on: Bool,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 22, weight: .light))
                Text(title).font(.subheadline)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 22)
            .background(on ? Theme.mint.opacity(0.14) : Theme.tile)
            .foregroundColor(on ? Theme.mint : Theme.ink2)
            .cornerRadius(18)
        }.disabled(state.busy)
    }
}

struct TripPage: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack { Spacer(); carImage(CarImage.hero, height: 340).offset(x: 60) }
                VStack(alignment: .leading, spacing: 8) {
                    Text("行程记录").font(.headline)
                    Text("官方接口暂未开放行程数据，这里先占位。当前总里程 \(state.car?.odoKm.map { "\(Int($0.rounded())) km" } ?? "--")，位置在车况页底部可点开地图。")
                        .font(.subheadline).foregroundColor(Theme.ink3)
                }.card()
            }.padding(.horizontal, 20).padding(.bottom, 8)
        }
    }
}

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
            .padding(18).background(Theme.surface).cornerRadius(22)
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.stroke, lineWidth: 1))
    }
}
