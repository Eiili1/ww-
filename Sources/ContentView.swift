import SwiftUI

// 深色 + 薄荷绿，克制仪表风：平色块、细分隔线、无渐变无发光
enum Theme {
    static let bg = Color(red: 0.043, green: 0.051, blue: 0.055)       // #0B0D0E
    static let surface = Color(red: 0.082, green: 0.094, blue: 0.102)  // #15181A
    static let mint = Color(red: 0.561, green: 0.816, blue: 0.698)     // #8FD0B2
    static let text = Color(red: 0.910, green: 0.925, blue: 0.918)
    static let muted = Color(red: 0.545, green: 0.580, blue: 0.565)
    static let danger = Color(red: 0.910, green: 0.420, blue: 0.380)
    static let line = Color(red: 0.145, green: 0.165, blue: 0.165)
}

struct ContentView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    statusBar
                    switch state.phase {
                    case .loggedOut: LoginView()
                    case .needAuthSms: AuthView()
                    case .ready: CarView()
                    }
                    Spacer(minLength: 24)
                    Text("非官方应用，个人自用。接口为官方 App 私有接口，随时可能失效。")
                        .font(.footnote)
                        .foregroundColor(Theme.muted)
                }
                .padding(20)
            }
        }
        .foregroundColor(Theme.text)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("W控车")
                .font(.system(size: 28, weight: .semibold))
            if !Prefs.modelName.isEmpty {
                Text(Prefs.modelName + (Prefs.plate.isEmpty ? "" : " · \(Prefs.plate)"))
                    .font(.subheadline)
                    .foregroundColor(Theme.muted)
            }
            Spacer()
            if state.phase != .loggedOut {
                Button("退出") { state.logout() }
                    .font(.subheadline)
                    .foregroundColor(Theme.muted)
            }
        }
    }

    @ViewBuilder
    private var statusBar: some View {
        if state.busy || !state.statusText.isEmpty || !state.errorText.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if state.busy {
                    HStack(spacing: 8) {
                        ProgressView().tint(Theme.mint)
                        Text(state.statusText.isEmpty ? "处理中…" : state.statusText)
                            .font(.subheadline)
                    }
                } else if !state.statusText.isEmpty {
                    Text(state.statusText)
                        .font(.subheadline)
                        .foregroundColor(Theme.mint)
                }
                if !state.errorText.isEmpty {
                    Text(state.errorText)
                        .font(.subheadline)
                        .foregroundColor(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Theme.surface)
            .cornerRadius(10)
        }
    }
}

// MARK: 登录（第一段）
struct LoginView: View {
    @EnvironmentObject var state: AppState
    @State private var code = ""
    @State private var showCaptcha = false
    @State private var codeSent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("登录极狐账号").font(.headline)
            Text("手机号 + 短信验证码，不用密码。发码前要过一次滑块验证。")
                .font(.subheadline).foregroundColor(Theme.muted)

            field("手机号", text: $state.phone, keyboard: .phonePad)

            if showCaptcha {
                CaptchaView(onTicket: { ticket in
                    showCaptcha = false
                    codeSent = true
                    Task { await state.sendLoginCode(captchaTicket: ticket) }
                }, onError: { msg in
                    state.errorText = msg
                })
                .frame(height: 320)
                .background(Color.white)
                .cornerRadius(10)
            }

            Button(codeSent ? "重新发送验证码（再过滑块）" : "过滑块并发送验证码") {
                showCaptcha = true
            }
            .buttonStyle(MintButton())
            .disabled(state.busy || state.phone.count < 11)

            field("短信验证码", text: $code, keyboard: .numberPad)

            Button("登录") { Task { await state.login(code: code) } }
                .buttonStyle(MintButton())
                .disabled(state.busy || code.isEmpty)
        }
        .card()
    }
}

// MARK: 车况授权（第二段）
struct AuthView: View {
    @EnvironmentObject var state: AppState
    @State private var code = ""
    @State private var sent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("车况授权").font(.headline)
            Text("主登录已完成。查车况还要第二条授权短信，这是官方接口的要求。")
                .font(.subheadline).foregroundColor(Theme.muted)
            Button(sent ? "重新发送授权短信" : "发送授权短信") {
                sent = true
                Task { await state.sendAuthCode() }
            }
            .buttonStyle(MintButton())
            .disabled(state.busy)

            field("授权验证码", text: $code, keyboard: .numberPad)
            Button("完成授权") { Task { await state.authLogin(code: code) } }
                .buttonStyle(MintButton())
                .disabled(state.busy || code.isEmpty)
        }
        .card()
    }
}

// MARK: 车况 + 控车
struct CarView: View {
    @EnvironmentObject var state: AppState
    @State private var confirm: ArcApi.Control?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let car = state.car {
                socCard(car)
                detailGrid(car)
            } else {
                Text("暂无车况数据，点刷新获取。")
                    .foregroundColor(Theme.muted)
                    .card()
            }

            controlGrid

            Button("刷新车况") { Task { await state.refresh() } }
                .buttonStyle(MintButton())
                .disabled(state.busy)

            if let car = state.car, !car.rawStatus.isEmpty {
                Text("原始状态码：\(car.rawStatus)")
                    .font(.caption2)
                    .foregroundColor(Theme.muted)
            }
        }
        .task { if state.car == nil { await state.refresh() } }
        .confirmationDialog(confirm.map { "确认\($0.name)？" } ?? "",
                            isPresented: Binding(get: { confirm != nil },
                                                 set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible) {
            if let c = confirm {
                Button(c.name, role: .destructive) {
                    confirm = nil
                    Task { await state.operate(c) }
                }
            }
            Button("取消", role: .cancel) { confirm = nil }
        }
    }

    private func socCard(_ car: CarState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(car.soc.map { "\(Int($0.rounded()))%" } ?? "--%")
                    .font(.system(size: 52, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.mint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("续航 \(car.rangeKm.map { "\(Int($0.rounded())) km" } ?? "--")")
                    Text("总里程 \(car.odoKm.map { "\(Int($0.rounded())) km" } ?? "--")")
                        .foregroundColor(Theme.muted)
                }
                .font(.subheadline)
                Spacer()
                if let locked = car.locked {
                    Text(locked ? "已锁车" : "未锁车")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(locked ? Theme.mint : Theme.danger)
                }
            }
            // 电量条：平色，无渐变
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.line).frame(height: 6)
                    RoundedRectangle(cornerRadius: 3).fill(Theme.mint)
                        .frame(width: geo.size.width * CGFloat(min(max((car.soc ?? 0) / 100, 0), 1)),
                               height: 6)
                }
            }
            .frame(height: 6)
            if let t = car.updatedText {
                Text("数据时间 \(t)").font(.caption).foregroundColor(Theme.muted)
            }
        }
        .card()
    }

    private func detailGrid(_ car: CarState) -> some View {
        let items: [(String, String)] = [
            ("车内温度", car.insideTemp.map { String(format: "%.1f℃", $0) } ?? "--"),
            ("车外温度", car.outsideTemp.map { String(format: "%.1f℃", $0) } ?? "--"),
            ("空调", car.acOn.map { $0 ? "开" : "关" } ?? "--"),
            ("车窗", car.windowOpen.map { $0 ? "开" : "关" } ?? "--"),
            ("哨兵", car.sentryOn.map { $0 ? "开" : "关" } ?? "--"),
            ("充电", chargeText(car)),
            ("胎压", car.tireText ?? "--"),
            ("车速", car.speedKmh.map { "\(Int($0.rounded())) km/h" } ?? "--"),
            ("位置", locationText(car)),
        ]
        return VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                HStack {
                    Text(item.0).foregroundColor(Theme.muted)
                    Spacer()
                    if item.0 == "位置", let lat = car.latitude, let lon = car.longitude,
                       let url = URL(string: "https://maps.apple.com/?ll=\(lat),\(lon)&q=车辆位置") {
                        Link(item.1 + " ›", destination: url).foregroundColor(Theme.mint)
                    } else {
                        Text(item.1)
                    }
                }
                .font(.subheadline)
                .padding(.vertical, 9)
                if i < items.count - 1 { Divider().background(Theme.line) }
            }
        }
        .card()
    }

    private func chargeText(_ car: CarState) -> String {
        guard let charging = car.charging else { return "--" }
        if !charging { return "未充电" }
        var s = "充电中"
        if let p = car.chargePowerKw, p > 0 { s += " · \(String(format: "%.1f", p)) kW" }
        if let m = car.chargeLeftMin, m > 0 { s += " · 还需 \(Int(m.rounded())) 分钟" }
        return s
    }

    private func locationText(_ car: CarState) -> String {
        guard let lat = car.latitude, let lon = car.longitude else { return "--" }
        return String(format: "%.5f, %.5f", lat, lon)
    }

    private var controlGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("远程控制").font(.headline)
            HStack(spacing: 12) {
                ctrlButton(state.car?.locked == true ? "解锁" : "锁车", icon: "lock.fill") {
                    confirm = .lock(!(state.car?.locked ?? false))
                }
                ctrlButton("寻车", icon: "location.fill") { Task { await state.operate(.find) } }
            }
            HStack(spacing: 12) {
                ctrlButton(state.car?.acOn == true ? "关空调" : "开空调", icon: "fan.fill") {
                    Task { await state.operate(.ac(on: !(state.car?.acOn ?? false), temp: state.acTemp)) }
                }
                ctrlButton(state.car?.windowOpen == true ? "关窗" : "开窗", icon: "macwindow") {
                    confirm = .window(open: !(state.car?.windowOpen ?? false))
                }
            }
            HStack {
                Text("空调温度").foregroundColor(Theme.muted)
                Spacer()
                Stepper("\(state.acTemp)℃", value: $state.acTemp, in: 16...32)
                    .fixedSize()
            }
            .font(.subheadline)
        }
        .card()
    }

    private func ctrlButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.subheadline.weight(.medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.bg)
            .foregroundColor(Theme.text)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line, lineWidth: 1))
        }
        .disabled(state.busy)
    }
}

// MARK: 通用件
func field(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
    TextField(placeholder, text: text)
        .keyboardType(keyboard)
        .padding(12)
        .background(Theme.bg)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line, lineWidth: 1))
}

struct MintButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(Theme.mint.opacity(configuration.isPressed ? 0.7 : 1))
            .foregroundColor(Color(red: 0.043, green: 0.051, blue: 0.055))
            .cornerRadius(10)
    }
}

extension View {
    func card() -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Theme.surface)
            .cornerRadius(12)
    }
}
