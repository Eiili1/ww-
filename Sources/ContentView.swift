import SwiftUI

// 参考安卓版视觉：浅灰底 #F6F6F7、白卡片圆角16细描边、墨色文字、
// 藏青 #1D2338 圆形控车钮、蓝 #1F6FEB 主按钮、电量绿。平色无渐变。
enum Theme {
    static let bg = Color(red: 0.965, green: 0.965, blue: 0.969)       // #F6F6F7
    static let surface = Color.white
    static let tile = Color(red: 0.973, green: 0.973, blue: 0.984)     // #F8F8FB
    static let ink = Color(red: 0.043, green: 0.043, blue: 0.047)      // #0B0B0C
    static let ink2 = Color(red: 0.329, green: 0.318, blue: 0.329)     // #545154
    static let ink3 = Color(red: 0.482, green: 0.478, blue: 0.490)     // #7B7A7D
    static let accent = Color(red: 0.122, green: 0.435, blue: 0.922)   // #1F6FEB
    static let navy = Color(red: 0.114, green: 0.137, blue: 0.220)     // #1D2338
    static let soc = Color(red: 0.353, green: 0.729, blue: 0.180)      // 电量绿(压暗保可读)
    static let socLow = Color(red: 0.910, green: 0.271, blue: 0.235)   // #E8453C
    static let ok = Color(red: 0.059, green: 0.541, blue: 0.302)       // #0F8A4D
    static let warn = Color(red: 0.706, green: 0.376, blue: 0.039)     // #B4600A
    static let stroke = Color(red: 0.925, green: 0.933, blue: 0.945)   // #ECEEF1
    static let track = Color(red: 0.902, green: 0.902, blue: 0.925)    // #E6E6EC
    static let btnCircle = Color(red: 0.961, green: 0.965, blue: 0.980)// #F5F6F8
}

struct ContentView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    statusBar
                    switch state.phase {
                    case .loggedOut: LoginView()
                    case .needAuthSms: AuthView()
                    case .ready: CarView()
                    }
                    Text("非官方应用，个人自用。控车状态可能延迟，请以车辆实际状态为准。")
                        .font(.footnote).foregroundColor(Theme.ink3)
                        .padding(.top, 6)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .foregroundColor(Theme.ink)
        .preferredColorScheme(.light)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Prefs.modelName.isEmpty ? "W控车" : Prefs.modelName)
                    .font(.system(size: 22, weight: .semibold))
                Text(Prefs.plate.isEmpty ? "W控车" : Prefs.plate)
                    .font(.caption).foregroundColor(Theme.ink3)
            }
            Spacer()
            if state.phase == .ready {
                Button { Task { await state.refresh() } } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 36, height: 36)
                        .background(Theme.surface).clipShape(Circle())
                        .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
                }.disabled(state.busy)
            }
            if state.phase != .loggedOut {
                Button("退出") { state.logout() }
                    .font(.subheadline).foregroundColor(Theme.ink3)
                    .padding(.leading, 10)
            }
        }
    }

    @ViewBuilder
    private var statusBar: some View {
        if state.busy || !state.statusText.isEmpty || !state.errorText.isEmpty {
            HStack(spacing: 8) {
                if state.busy { ProgressView().tint(Theme.accent) }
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

// MARK: 登录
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
                .buttonStyle(PrimaryButton())
                .disabled(state.busy || state.phone.count < 11)
            field("短信验证码", text: $code, keyboard: .numberPad)
            Button("登录") { Task { await state.login(code: code) } }
                .buttonStyle(PrimaryButton())
                .disabled(state.busy || code.isEmpty)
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
                .buttonStyle(PrimaryButton())
                .disabled(state.busy || code.isEmpty)
        }.card()
    }
}

// MARK: 车况 + 控车（安卓版式：大电量、状态胶囊、四圆钮、信息瓦片）
struct CarView: View {
    @EnvironmentObject var state: AppState
    @State private var confirm: ArcApi.Control?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let car = state.car {
                heroCard(car)
                controlCard(car)
                tilesCard(car)
            } else {
                Text("暂无车况数据，点右上角刷新获取。")
                    .foregroundColor(Theme.ink3).card()
            }
            if let car = state.car, !car.rawStatus.isEmpty {
                Text("原始状态码：\(car.rawStatus)")
                    .font(.caption2).foregroundColor(Theme.ink3)
            }
        }
        .task { if state.car == nil { await state.refresh() } }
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

    private func heroCard(_ car: CarState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(car.soc.map { "\(Int($0.rounded()))" } ?? "--")
                    .font(.system(size: 56, weight: .semibold, design: .rounded))
                Text("%").font(.title3.weight(.medium)).foregroundColor(Theme.ink3)
                Spacer()
                if let locked = car.locked {
                    pill(locked ? "已锁车" : "未锁车", ok: locked)
                }
                if car.charging == true { pill("充电中", ok: true) }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.track).frame(height: 6)
                    RoundedRectangle(cornerRadius: 3)
                        .fill((car.soc ?? 100) <= 20 ? Theme.socLow : Theme.soc)
                        .frame(width: geo.size.width * CGFloat(min(max((car.soc ?? 0) / 100, 0), 1)), height: 6)
                }
            }.frame(height: 6)
            HStack(spacing: 24) {
                metric("续航", car.rangeKm.map { "\(Int($0.rounded())) km" } ?? "--")
                metric("总里程", car.odoKm.map { "\(Int($0.rounded())) km" } ?? "--")
                Spacer()
                if let t = car.updatedText {
                    Text(t).font(.caption).foregroundColor(Theme.ink3)
                }
            }
        }.card()
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption).foregroundColor(Theme.ink3)
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded))
        }
    }

    private func pill(_ text: String, ok: Bool) -> some View {
        Text(text).font(.caption.weight(.medium))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(ok ? Theme.ok.opacity(0.12) : Theme.warn.opacity(0.14))
            .foregroundColor(ok ? Theme.ok : Theme.warn)
            .cornerRadius(10)
    }

    // 四个圆形控车钮，安卓版同款排布；开着的状态藏青实心
    private func controlCard(_ car: CarState) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 0) {
                circleBtn(car.locked == true ? "解锁" : "锁车",
                          icon: car.locked == true ? "lock.open.fill" : "lock.fill",
                          on: car.locked == true) {
                    confirm = .lock(!(car.locked ?? false))
                }
                circleBtn(car.acOn == true ? "关空调" : "空调", icon: "fan.fill",
                          on: car.acOn == true) {
                    Task { await state.operate(.ac(on: !(car.acOn ?? false), temp: state.acTemp)) }
                }
                circleBtn(car.windowOpen == true ? "关窗" : "车窗", icon: "macwindow",
                          on: car.windowOpen == true) {
                    confirm = .window(open: !(car.windowOpen ?? false))
                }
                circleBtn("寻车", icon: "location.fill", on: false) {
                    Task { await state.operate(.find) }
                }
            }
            Divider().background(Theme.stroke)
            HStack {
                Text("空调温度").font(.subheadline).foregroundColor(Theme.ink2)
                Spacer()
                Stepper("\(state.acTemp)℃", value: $state.acTemp, in: 16...32).fixedSize()
            }
        }.card()
    }

    private func circleBtn(_ title: String, icon: String, on: Bool,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 56, height: 56)
                    .background(on ? Theme.navy : Theme.btnCircle)
                    .foregroundColor(on ? .white : Theme.ink2)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(on ? Color.clear : Theme.stroke, lineWidth: 1))
                Text(title).font(.caption).foregroundColor(Theme.ink2)
            }
            .frame(maxWidth: .infinity)
        }.disabled(state.busy)
    }

    private func tilesCard(_ car: CarState) -> some View {
        let tiles: [(String, String, String)] = [
            ("thermometer.medium", "车内温度", car.insideTemp.map { String(format: "%.1f℃", $0) } ?? "--"),
            ("thermometer.sun", "车外温度", car.outsideTemp.map { String(format: "%.1f℃", $0) } ?? "--"),
            ("shield.fill", "哨兵", car.sentryOn.map { $0 ? "开" : "关" } ?? "--"),
            ("bolt.fill", "充电", chargeText(car)),
            ("gauge.medium", "胎压", car.tireText ?? "--"),
            ("speedometer", "车速", car.speedKmh.map { "\(Int($0.rounded())) km/h" } ?? "--"),
        ]
        return VStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 12) {
                    tile(tiles[row * 2]); tile(tiles[row * 2 + 1])
                }
            }
            locationRow(car)
        }.card()
    }

    private func tile(_ item: (String, String, String)) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: item.0).font(.caption).foregroundColor(Theme.ink3)
                Text(item.1).font(.caption).foregroundColor(Theme.ink3)
            }
            Text(item.2).font(.system(size: 16, weight: .semibold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).background(Theme.tile).cornerRadius(12)
    }

    @ViewBuilder
    private func locationRow(_ car: CarState) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "mappin.and.ellipse").font(.caption).foregroundColor(Theme.ink3)
            Text("位置").font(.caption).foregroundColor(Theme.ink3)
            Spacer()
            if let lat = car.latitude, let lon = car.longitude,
               let url = URL(string: "https://maps.apple.com/?ll=\(lat),\(lon)&q=车辆位置") {
                Link(String(format: "%.5f, %.5f ›", lat, lon), destination: url)
                    .font(.subheadline).foregroundColor(Theme.accent)
            } else {
                Text("--").font(.subheadline).foregroundColor(Theme.ink3)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Theme.tile).cornerRadius(12)
    }

    private func chargeText(_ car: CarState) -> String {
        guard let charging = car.charging else { return "--" }
        if !charging { return "未充电" }
        var s = "充电中"
        if let p = car.chargePowerKw, p > 0 { s += " \(String(format: "%.1f", p))kW" }
        if let m = car.chargeLeftMin, m > 0 { s += " · \(Int(m.rounded()))分" }
        return s
    }
}

// MARK: 通用件
func field(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
    TextField(placeholder, text: text)
        .keyboardType(keyboard)
        .padding(13)
        .background(Theme.tile).cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.stroke, lineWidth: 1))
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .frame(maxWidth: .infinity).padding(.vertical, 13)
            .background(Theme.accent.opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.35))
            .foregroundColor(.white).cornerRadius(12)
    }
}

extension View {
    func card() -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).background(Theme.surface).cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.stroke, lineWidth: 1))
    }
}
