import SwiftUI
import UIKit
import WidgetKit
import CoreLocation
import MapKit
import Charts
import PhotosUI
import AVFoundation

/// 界面机械音效（v1.5.162 调小换清脆）：不用系统提示音，
/// 现场合成短促清脆的金属开关咔哒——高频共振为主、噪声
/// 只打一个极短的头，音量压到上一版约三分之一，不吵。
/// 走 ambient 音频会话，跟随手机静音、与音乐混播。
enum UiSound {
    private static let engine = AVAudioEngine()
    private static let player = AVAudioPlayerNode()
    private static var ready = false
    private static let lock = NSLock()

    // 音量整体压小（上一版太吵）：gain 约为 v1.5.160 的三分之一；
    // 频率抬高、间隔缩短，听感更清脆利落，像小金属拨杆。
    static func click() { play(downHz: 3400, upHz: 4600, gap: 0.022, gain: 0.16) }
    static func toggle() { play(downHz: 2600, upHz: 3600, gap: 0.032, gain: 0.18) }
    static func page() { play(downHz: 1800, upHz: 2500, gap: 0.040, gain: 0.20) }

    private static func play(downHz: Double, upHz: Double, gap: Double, gain: Float) {
        lock.lock()
        defer { lock.unlock() }
        let sampleRate = 44100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        if !ready {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            ready = true
        }
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { try? engine.start() }
        guard engine.isRunning else { return }

        // 两段咔哒：按下（低一点）+ 弹回（高一点、更轻）。
        // 每段以高频金属共振为主快速衰减，噪声只留极短一瞬
        // 打头定「咔」的起音，不再是哗啦啦的噪声主体。
        let duration = gap + 0.055
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = frames
        var seed: UInt32 = 0x9E3779B9
        var lastNoise: Float = 0
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            var sample: Float = 0
            for (start, hz, level) in [(0.0, downHz, Float(1.0)), (gap, upHz, Float(0.55))] {
                let lt = t - start
                guard lt >= 0, lt < 0.055 else { continue }
                seed = seed &* 1664525 &+ 1013904223
                let noise = Float(Int32(bitPattern: seed)) / Float(Int32.max)
                let hp = noise - lastNoise * 0.85   // 高通更狠，只留脆边
                lastNoise = noise
                // 噪声瞬态大幅压低、衰减加快：只定起音，不吵
                let transient = hp * Float(exp(-lt * 520)) * 0.30
                // 金属共振作主体：基频 + 一点高次泛音，衰减快而干净
                let ring = Float(sin(2 * Double.pi * hz * lt) * exp(-lt * 170)
                                 + 0.30 * sin(2 * Double.pi * hz * 2.76 * lt) * exp(-lt * 260))
                sample += level * (transient + ring * 0.55)
            }
            channel[i] = max(-1, min(1, sample * gain))
        }
        player.scheduleBuffer(buffer, at: nil, options: [])
        if !player.isPlaying { player.play() }
    }
}

/// 坐标转换：车端上报原始 GPS（WGS-84）；官方/车机走高德 GCJ-02，
/// 苹果中国区地图瓦片与逆地理同样是 GCJ-02 口径且 MapKit 不自动转换，
/// 原始坐标直喂会偏几百米、路名与官方对不上。显示/逆地理前统一
/// WGS-84 → GCJ-02（标准 eviltransform 公式），存储仍保留原始坐标。
enum CoordinateTransform {
    static func wgs84ToGCJ02(lat: Double, lon: Double)
        -> CLLocationCoordinate2D {
        // 中国大陆范围外不偏移
        guard lon >= 72.004, lon <= 137.8347,
              lat >= 0.8293, lat <= 55.8271 else {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        let a = 6378245.0
        let ee = 0.00669342162296594323
        var dLat = transformLat(x: lon - 105.0, y: lat - 35.0)
        var dLon = transformLon(x: lon - 105.0, y: lat - 35.0)
        let radLat = lat / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = dLat * 180.0 / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        dLon = dLon * 180.0 / (a / sqrtMagic * cos(radLat) * .pi)
        return CLLocationCoordinate2D(latitude: lat + dLat,
                                      longitude: lon + dLon)
    }
    private static func transformLat(x: Double, y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y
            + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }
    private static func transformLon(x: Double, y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x
            + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }
}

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
    static let ink2 = dyn((0.329, 0.318, 0.329), (0.780, 0.780, 0.800))   // 深色提亮保对比
    static let ink3 = dyn((0.482, 0.478, 0.490), (0.660, 0.660, 0.682))   // 深色提亮保对比
    static let mint = dyn((0.122, 0.659, 0.482), (0.169, 0.749, 0.561))
    static let mintSoft = dyn((0.561, 0.816, 0.698), (0.561, 0.816, 0.698))
    static let navy = Color(red: 0.078, green: 0.106, blue: 0.165)   // W 字标底
    static let socLow = Color(red: 0.910, green: 0.271, blue: 0.235)
    static let ok = dyn((0.059, 0.541, 0.302), (0.353, 0.820, 0.573))
    static let stroke = dyn((0.910, 0.922, 0.933), (0.300, 0.300, 0.314))   // 深色描边提亮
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
// 自定义控件走下面 helper，iOS 26 以下降级普通材质。
// 空调/充电/更多（含子页）按钮与卡片统一走液态玻璃（Yard 2026-12-20）。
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
    func liquidGlassCapsule(tint: Color? = nil, interactive: Bool = false,
                            enabled: Bool = true) -> some View {
        if !enabled {
            self
        } else if #available(iOS 26, *) {
            if let tint {
                if interactive {
                    self.glassEffect(.regular.tint(tint).interactive(), in: .capsule)
                } else {
                    self.glassEffect(.regular.tint(tint), in: .capsule)
                }
            } else if interactive {
                self.glassEffect(.regular.interactive(), in: .capsule)
            } else {
                self.glassEffect(.regular, in: .capsule)
            }
        } else {
            self.background(tint ?? Theme.tile).clipShape(Capsule())
                .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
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
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var updater = UpdateChecker()
    @StateObject private var license = LicenseManager()
    @AppStorage("disclaimerAcceptedV1") private var disclaimerAccepted = false
    /// 新手引导（v1.5.87）：全新安装首次登录进主界面后弹一次。
    /// guidePending 在全新安装首启时置位（还没同意过免责声明 =
    /// 新装；老用户升级时免责声明早已同意，直接标记已看不弹）。
    /// 看完/跳过后 guideSeen 置位，以后不再弹；「更多」里可重看。
    @AppStorage("onboardingGuideSeenV1") private var guideSeen = false
    @AppStorage("onboardingGuidePendingV1") private var guidePending = false
    private var showGuide: Bool {
        guidePending && !guideSeen && disclaimerAccepted
            && state.phase == .ready && license.isAuthorized
    }
    /// 更新弹窗只在已登录+已激活+已同意免责声明时展示，
    /// 未激活/激活页/登录页不弹、不遮挡流程；激活后同次启动内正常弹出。
    /// 新手引导在场时更新弹窗让路，引导看完再弹。
    private var showUpdatePrompt: Bool {
        updater.available != nil && disclaimerAccepted
            && state.phase == .ready && license.isAuthorized
            && !showGuide
    }
    /// 激活码到期提醒（v1.5.112）：朋友码到期前 3 天内，每天第一次
    /// 打开软件（冷启动或当天首次回前台进主界面）弹一次，提醒联系
    /// 作者续期；同一天再打开不重复弹，第二天再提醒一次。
    /// 记录键带授权编号+到期时间，续期换新码后按新码重新算，不会被
    /// 旧码当天的提醒记录挡住。作者码不提醒（Yard 自己不用续期）。
    /// 新手引导/更新弹窗在场时先让路、不记已提醒，关掉后同次打开补弹。
    @AppStorage("licenseExpiryRemindedKeyV1") private var expiryRemindedKey = ""
    @State private var showExpiryReminder = false
    @State private var expiryReminderMessage = ""
    private func maybeShowExpiryReminder() {
        guard disclaimerAccepted, state.phase == .ready,
              license.isAuthorized, let p = license.payload, !p.isOwner,
              !showGuide, !showUpdatePrompt, !showExpiryReminder
        else { return }
        let remaining = p.expiryDate.timeIntervalSinceNow
        guard remaining > 0, remaining <= 3 * 24 * 3600 else { return }
        let dayStart = Calendar.current.startOfDay(for: Date())
        let key = "\(p.id)|\(p.exp)|\(Int(dayStart.timeIntervalSince1970))"
        guard expiryRemindedKey != key else { return }
        expiryRemindedKey = key
        let leftText = remaining < 24 * 3600
            ? "不到 1 天"
            : "还剩 \(Int((remaining / (24 * 3600)).rounded(.up))) 天"
        expiryReminderMessage =
            "你的激活码将于 \(LicenseCore.dateText(p.expiryDate)) 到期，\(leftText)。请联系作者续期，拿到新码后在「更多→外观与关于」里更换激活码，避免到期后进不了软件。"
        showExpiryReminder = true
    }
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
                .scrollDismissesKeyboard(.interactively)
            case .ready:
                // 分享授权门禁：登录拿到 VIN 后，未激活/过期/错车/被停用
                // 都进不了主界面（控车入口另在小组件/快捷指令同查）
                if license.isAuthorized {
                    MainTabView()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            brandHeader
                            ActivationView()
                            Text("非官方应用，个人自用。控车状态可能延迟，请以车辆实际状态为准。")
                                .font(.footnote).foregroundColor(Theme.ink3)
                        }.padding(.horizontal, 16).padding(.vertical, 12)
                    }
                }
            }
            if showUpdatePrompt, let info = updater.available {
                UpdatePromptView(info: info,
                                 currentVersionText: updater.currentVersionText,
                                 onUpdate: { updater.openDownload() },
                                 onIgnore: { updater.ignoreThisVersion() },
                                 onClose: { updater.closeThisTime() })
                    .zIndex(10)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85),
                   value: showUpdatePrompt)
        .foregroundColor(Theme.ink)
        .environmentObject(updater)
        .environmentObject(license)
        .sheet(isPresented: .constant(!disclaimerAccepted)) {
            DisclaimerPage(accepting: true) { disclaimerAccepted = true }
                .interactiveDismissDisabled()
        }
        .fullScreenCover(isPresented: Binding(
            get: { showGuide },
            set: { if !$0 { guideSeen = true; guidePending = false } })) {
            OnboardingGuideView(onFinish: {
                guideSeen = true; guidePending = false
            }, enforceReadTime: true)
            .interactiveDismissDisabled()
        }
        .onAppear {
            // 新手引导资格判定只在首启做一次：
            // 还没同意过免责声明 = 全新安装，记待引导，首次登录
            // 进主界面后弹；已同意过 = 老用户升级，直接标记已看不弹。
            if !guideSeen && !guidePending {
                if disclaimerAccepted { guideSeen = true }
                else { guidePending = true }
            }
            maybeShowExpiryReminder()
        }
        .task {
            // 启动查停用名单（拉不到用缓存，不因断网锁人）
            await license.checkDenylist()
            // 启动查云端更新（免责声明同意后才弹，避免与首启弹窗打架）
            if disclaimerAccepted { await updater.checkOnLaunch() }
        }
        .onChange(of: state.phase) { _ in
            license.refresh()
            maybeShowExpiryReminder()
        }
        // 激活状态/引导/更新弹窗变化后补查到期提醒：
        // 登录激活刚完成、或引导/更新弹窗刚关掉时，同次打开也要弹。
        .onChange(of: license.isAuthorized) { _ in maybeShowExpiryReminder() }
        .onChange(of: showGuide) { _ in maybeShowExpiryReminder() }
        .onChange(of: showUpdatePrompt) { _ in maybeShowExpiryReminder() }
        .onOpenURL { _ in
            // 小组件点非按钮区经 wcar://open 打开（v1.5.64）：
            // 只正常进软件、不做页面跳转；冷启动/回前台刷新与
            // 预唤醒抑制走既有 scenePhase 逻辑，这里不重复触发，
            // 避免同次打开刷两次或绕过手动抑制规则。
        }
        .onChange(of: scenePhase) { phase in
            // 回前台复查停用名单（6 小时节流，拉不到静默放行不误锁）
            if phase == .active {
                Task { await license.checkDenylist() }
                // 当天第一次回前台也算当天第一次打开，到期提醒同口径
                maybeShowExpiryReminder()
            }
        }
        .onChange(of: disclaimerAccepted) { accepted in
            if accepted {
                Task { await updater.checkOnLaunch() }
                maybeShowExpiryReminder()
            }
        }
        .alert("检查更新", isPresented: Binding(
            get: { updater.manualMessage != nil },
            set: { if !$0 { updater.manualMessage = nil } })) {
            Button("好", role: .cancel) { updater.manualMessage = nil }
        } message: {
            Text(updater.manualMessage ?? "")
        }
        .alert("激活码即将到期", isPresented: $showExpiryReminder) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(expiryReminderMessage)
        }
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
                    if !state.errorText.isEmpty && state.phase == .ready {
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
    private enum Field { case phone, code }
    @FocusState private var focus: Field?
    @State private var code = ""
    @State private var showCaptcha = false
    @State private var codeSent = false
    /// 登录时选车型：默认上次选择（首次按已存车型推断，默认 S5），
    /// 选择即写同一偏好，进主页直接是所选车型，不用再去设置改。
    @State private var modelChoice: String = Prefs.isT5 ? "t5" : "s5"
    @State private var copiedQQ = false  // 点按底部提示文字复制作者 QQ
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("登录极狐账号").font(.headline)
            Text("手机号 + 短信验证码，不用密码。发码前要过一次滑块验证。")
                .font(.subheadline).foregroundColor(Theme.ink3)
            VStack(alignment: .leading, spacing: 8) {
                Text("你的车型").font(.subheadline).foregroundColor(Theme.ink2)
                Picker("车型", selection: $modelChoice) {
                    Text("阿尔法 S5").tag("s5")
                    Text("阿尔法 T5").tag("t5")
                }.pickerStyle(.segmented)
                .onChange(of: modelChoice) { v in
                    Prefs.carModelChoice = v
                    state.syncWidgetSnapshot(car: state.car, reloadNow: true)
                }
            }
            field("手机号", text: $state.phone, keyboard: .phonePad).focused($focus, equals: .phone)
            if showCaptcha {
                CaptchaView(onTicket: { ticket in
                    showCaptcha = false; codeSent = true
                    Task { await state.sendLoginCode(captchaTicket: ticket) }
                }, onError: { state.loginErrorText = $0 })
                .frame(height: 320).background(Color.white).cornerRadius(12)
            }
            Button(codeSent ? "重新发送验证码（再过滑块）" : "过滑块并发送验证码") { focus = nil; showCaptcha = true }
                .buttonStyle(PrimaryButton()).disabled(state.busy || state.phone.count < 11)
            field("短信验证码", text: $code, keyboard: .numberPad).focused($focus, equals: .code)
            Button {
                focus = nil
                Prefs.carModelChoice = modelChoice
                Task { await state.login(code: code) }
            } label: {
                HStack(spacing: 8) {
                    if state.busy { ProgressView().tint(.white) }
                    Text(state.busy ? "登录中…" : "登录")
                }
            }
            .buttonStyle(PrimaryButton())
            .disabled(state.busy || code.trimmingCharacters(in: .whitespaces).isEmpty)
            if !state.loginStepText.isEmpty {
                Text(state.loginStepText).font(.subheadline)
                    .foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !state.loginErrorText.isEmpty {
                Text(state.loginErrorText).font(.subheadline)
                    .foregroundColor(Theme.socLow)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                UIPasteboard.general.string = "794278625"
                copiedQQ = true
            } label: {
                Text(copiedQQ
                     ? "已复制 QQ 号"
                     : "本软件为极狐车主自制工具，免费使用，非官方出品。使用中有问题或需要授权，联系作者 QQ：794278625（点击复制）")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 2)
        }.card()
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { focus = nil })
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { focus = nil }
            }
        }
        .onAppear { modelChoice = Prefs.isT5 ? "t5" : "s5" }
    }
}

struct AuthView: View {
    @EnvironmentObject var state: AppState
    @FocusState private var codeFocused: Bool
    @State private var code = ""
    @State private var sent = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("车况授权").font(.headline)
            Text("主登录已完成。查车况还要第二条授权短信，这是官方接口的要求。")
                .font(.subheadline).foregroundColor(Theme.ink3)
            Button {
                codeFocused = false
                sent = true; Task { await state.sendAuthCode() }
            } label: {
                HStack(spacing: 8) {
                    if state.busy { ProgressView().tint(.white) }
                    Text(state.busy ? "处理中…"
                         : (sent ? "重新发送授权短信" : "发送授权短信"))
                }
            }.buttonStyle(PrimaryButton()).disabled(state.busy)
            field("授权验证码", text: $code, keyboard: .numberPad).focused($codeFocused)
            Button { codeFocused = false; Task { await state.authLogin(code: code) } } label: {
                HStack(spacing: 8) {
                    if state.busy { ProgressView().tint(.white) }
                    Text(state.busy ? "授权中…" : "完成授权")
                }
            }
            .buttonStyle(PrimaryButton())
            .disabled(state.busy || code.trimmingCharacters(in: .whitespaces).isEmpty)
            if !state.loginStepText.isEmpty {
                Text(state.loginStepText).font(.subheadline)
                    .foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !state.loginErrorText.isEmpty {
                Text(state.loginErrorText).font(.subheadline)
                    .foregroundColor(Theme.socLow)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.card()
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { codeFocused = false })
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { codeFocused = false }
            }
        }
    }
}

/// 分享授权激活页：登录后未激活/过期/错车/被停用时显示。
/// 一人一车一码：朋友码绑这台车的 VIN，转发给别人车上用不了。
struct ActivationView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var license: LicenseManager
    @State private var code = ""
    @State private var error = ""
    @State private var copiedVin = false
    private var vin: String { LicenseCore.normalizeVIN(Prefs.vin) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("激活 W控车").font(.headline)
            Text(license.failure.message)
                .font(.subheadline).foregroundColor(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("这台车的 VIN（后 6 位 …\(String(vin.suffix(6)))）")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                Text("把完整 VIN 发给作者，作者按这台车发码。激活码只对这台车有效，换车要重新发码。")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                Button(copiedVin ? "已复制完整 VIN" : "复制完整 VIN") {
                    UIPasteboard.general.string = vin
                    copiedVin = true
                }.font(.subheadline).foregroundColor(Theme.mint)
            }
            TextEditor(text: $code)
                .font(.system(.footnote, design: .monospaced))
                .frame(minHeight: 84)
                .padding(8)
                .liquidGlass(cornerRadius: 12, interactive: true)
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .stroke(Theme.stroke, lineWidth: 1))
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
            if code.isEmpty {
                Text("把作者给你的整段激活码粘贴到上面（以 WC1. 开头）。")
                    .font(.footnote).foregroundColor(Theme.ink3)
            }
            if !error.isEmpty {
                Text(error).font(.subheadline).foregroundColor(Theme.socLow)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("激活") {
                error = license.activate(code: code) ?? ""
            }.buttonStyle(PrimaryButton())
                .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("退出登录") { state.logout() }
                .font(.subheadline).foregroundColor(Theme.ink3)
        }.card()
    }
}

// MARK: - 底部标签主结构

struct MainTabView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    /// 是否真去过后台：回前台自动刷新只认 background→active，
    /// 拉通知栏/控制中心那种 inactive→active 不重复刷
    @State private var wentBackground = false
    @State private var confirm: ArcApi.Control?
    @State private var address = ""
    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $tab) {
                NavigationStack {
                    VehiclePage(confirm: $confirm, address: address, isActive: tab == 0)
                        .toolbar(.hidden, for: .navigationBar)
                        .toolbar(.visible, for: .tabBar)
                }
                .tabItem { Label("车辆", systemImage: "car.fill") }.tag(0)
                NavigationStack {
                    MorePage().toolbar(.hidden, for: .navigationBar)
                        .toolbar(.visible, for: .tabBar)
                }
                .tabItem { Label("更多", systemImage: "ellipsis.circle.fill") }.tag(1)
            }
            .tint(Theme.mint)
            // 顶部反馈悬浮不占布局, 显示/消失不挤压页面；
            // 主页/空调页反馈在页面底部（位置信息下/舒适卡下），
            // 这两页藏顶部条免重复遮挡，其余页面照常顶部显示
            if !state.immersive3D && !state.feedbackAtBottom
                && (state.busy || !state.errorText.isEmpty || !state.statusText.isEmpty) {
                statusLine
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .liquidGlass(cornerRadius: 12)
                    .padding(.horizontal, 16).padding(.top, 4)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeInOut(duration: 0.25),
                   value: state.busy || !state.errorText.isEmpty
                       || !state.statusText.isEmpty)
        .task {
            // 冷启动先静默刷一次（不弹提示）；之后主页停留期间
            // 每5秒实时自动刷新（VehiclePage 轮询，同空调页口径）
            await state.refreshOnColdStart()
            await loadAddress()
        }
        .task {
            // 主页停留约 0.3 秒后后台预热 3D 场景（建模/贴图/shader 编译
            // 提前做完并缓存），进 3D 页直接复用，不再卡一下。
            // 独立任务不阻塞冷启动刷新；立刻进 3D 则现场建并缓存后续复用。
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, Prefs.enable3D else { return }
            CarSceneCache.prewarm()
        }
        .onChange(of: tab) { _ in UiSound.page() }
        .onChange(of: scenePhase) { phase in
            // 每次打开软件自动刷新一次（v1.4.5 Yard 要求）：冷启动
            // 上面 .task 已刷；从后台切回前台再刷一次，静默不弹
            // 提示，刷完立即同步小组件。只认真去过后台的回前台，
            // 拉通知栏/控制中心回来不重复刷。
            if phase == .background { wentBackground = true; state.noteWentBackground() }
            if phase == .active {
                ArcApi.prewarm()
                if wentBackground {
                    wentBackground = false
                    Task { await state.refreshOnForeground() }
                }
            }
            // 切后台/退回主页前强制把当前状态（含刚下发的乐观状态）
            // 写进小组件快照并 reload，桌面小组件按钮立刻最新
            if phase == .inactive || phase == .background {
                state.syncWidgetOnBackground()
            }
        }
        .onChange(of: state.car?.latitude) { _ in Task { await loadAddress() } }
        // 控车确认弹窗不再挂根视图 confirmationDialog：iPhone 上它
        // 退化成 popover 时锚点不在被点的按钮上（车友 v1.1.30
        // 经典布局点车窗，弹窗箭头指到车况概览、按钮不在车窗钮
        // 那里）。改挂各按钮自身 popover，见 VehiclePage。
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
        // 车端上报原始 GPS（WGS-84）；官方/车机转 GCJ-02 走高德，
        // 苹果中国区逆地理同为 GCJ-02 口径，直喂原始坐标偏几百米、
        // 路名与官方对不上。统一先转 GCJ-02 再逆地理（此前误做
        // GCJ→WGS 反转同样偏，已纠正方向）。
        let gcj = CoordinateTransform.wgs84ToGCJ02(lat: lat, lon: lon)
        let loc = CLLocation(latitude: gcj.latitude, longitude: gcj.longitude)
        if let place = try? await CLGeocoder().reverseGeocodeLocation(loc).first {
            // 详细度对齐官方：省+市+区+街道/路名+门牌+附近地标全拼
            // （如「四川省德阳市旌阳区东湖街道澜沧江路金科·集美公馆」；
            // 街道在苹果逆地理里可能落在 subLocality/thoroughfare，
            // 地标落在 areasOfInterest/name，有什么拼什么、不编造）。
            let parts = [place.administrativeArea, place.locality,
                         place.subLocality, place.thoroughfare,
                         place.subThoroughfare,
                         place.areasOfInterest?.first, place.name]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            var seen: [String] = []
            for p in parts {
                // 去重：完全相同、或已被前面拼出的地址包含（如地标
                // name 与路名重复）的不再拼，避免「澜沧江路澜沧江路」
                if seen.contains(p) || seen.joined().contains(p) { continue }
                seen.append(p)
            }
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
/// 主页静态白车图（24 款阿尔法 S5 前 45°，深浅色各一版）；
/// 点按进 3D 页（外层链接不变）。
struct HomeCarRoadView: View {
    let dark: Bool
    // 自定义车图保存/恢复后版本戳变化，触发主页重绘换图
    @AppStorage("customCarImageRev") private var customRev = 0
    var body: some View {
        // S5/T5 画布同为660x350、固定138x72框等比适配，两车型显示同尺寸不拉伸；
        // 框宽138：胎压块(左移40+两列)加车图不超整列宽；等比适配本身不裁切，
        // 旧自定义车图车尾被裁是存图时快照裁的，已换 v2 文件名作废旧图（见 CustomCarImage）；
        // 深色共用同一张（半透明阴影深底自然变淡，轮下白已清）
        // 用户自制车图（3D 页皮肤/涂鸦保存）按车型优先，没有才用默认图
        if let img = CustomCarImage.load(isT5: Prefs.isT5)
            ?? (Prefs.isT5 ? CarT5Image.front45
                : (dark ? CarFront45Image.front45Dark : CarFront45Image.front45)) {
            Image(uiImage: img).resizable().aspectRatio(contentMode: .fit)
                .frame(width: 138, height: 72)
                .id(customRev)
        } else {
            Image(systemName: "car.fill").font(.system(size: 60))
                .foregroundColor(Theme.ink3).frame(width: 138, height: 72)
        }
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
    var status: String = ""   // 标题下方状态行（主页：锁车/驻车/更新时间）
    var onToggleHomeStyle: (() -> Void)? = nil   // 主页风格切换（仅车辆页传）
    var liveRefresh: Bool = false   // 主页实时刷新：手动点刷新也静默、不弹顶部提示
    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                WMark()
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 22, weight: .bold))
                    Text(subtitle).font(.caption).foregroundColor(Theme.ink3)
                    if !status.isEmpty {
                        Text(status).font(.caption).foregroundColor(Theme.ink3)
                            .lineLimit(1).minimumScaleFactor(0.85)
                    }
                }
            }
            Spacer()
            if let onToggleHomeStyle {
                Button(action: onToggleHomeStyle) {
                    Image(systemName: "rectangle.grid.2x2")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .liquidGlassCircle()
                        .foregroundColor(Theme.ink)
                }
                .accessibilityLabel("切换主页风格")
            }
            Button {
                Task {
                    if liveRefresh {
                        // 立即拉取+转圈/振动/结果文案全反馈，不等轮询
                        await state.manualRefresh()
                    } else {
                        await state.refresh()
                    }
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .rotationEffect(.degrees(state.manualRefreshing ? 360 : 0))
                    .animation(state.manualRefreshing
                               ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                               : .default,
                               value: state.manualRefreshing)
                    .frame(width: 40, height: 40)
                    .liquidGlassCircle()
                    .foregroundColor(Theme.ink)
            }.disabled(state.busy || state.manualRefreshing)
            .accessibilityLabel(state.manualRefreshing ? "正在刷新" : "刷新车况")
        }
        .frame(maxWidth: .infinity)
    }
    private var subtitle: String {
        var model = Prefs.carModelChoice.isEmpty
            ? (Prefs.modelName.isEmpty ? "阿尔法S5" : Prefs.modelName)
            : Prefs.displayModelName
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
            .liquidGlass(cornerRadius: 10, tint: Theme.mint.opacity(0.16))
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
    var isActive: Bool = true   // 当前是否停在「车辆」标签（切到「更多」停轮询）
    @Environment(\.scenePhase) private var scenePhase
    @State private var liveTask: Task<Void, Never>?  // 主页实时刷新轮询
    @AppStorage("homeAutoRefresh") private var autoRefresh = true  // 自动/手动刷新开关（在「更多→设置」里），默认自动
    @Environment(\.colorScheme) private var scheme
    @Namespace private var car3DZoom   // 主页车图 → 全屏3D车模 zoom 转场
    // 主页三风格：0=大数字，1=经典卡片，2=车库（v1.5.123 新增，
    // 切换钮轮换 0→1→2→0，选择记住，旧样式不删）
    @AppStorage("homeStyle") private var homeStyle = 0
    // 车库主页 3D 车模状态：与 3D 页同一套键，两边同步
    @AppStorage("car3d.paint.v4") private var garagePaintIndex = 4
    @AppStorage("car3d.finish.v1") private var garageFinishIndex = 5
    @AppStorage("car3d.caliper.v2") private var garageCaliperIndex = 0
    @AppStorage("car3d.wheel.v2") private var garageWheelIndex = 1
    @AppStorage("car3d.lightEnv.v2") private var garageLightEnvIndex = 0
    @AppStorage("car3d.lightEnvOn.v1") private var garageLightEnvOn = true
    @AppStorage("car3d.lights.v1") private var garageLightsOn = true
    @AppStorage("car3d.bgMode.v1") private var garageBgMode = 0
    @AppStorage("garage.bgIndex.v1") private var garageBgIndex = 0
    @AppStorage("car3d.wrap.v1") private var garageWrapIndex = 0
    @State private var garageSaveToken = 0
    @State private var garageResetToken = 0
    // 车库与 3D 页共用同一台缓存 SCNView：进 3D 页时视图被
    // 那边拿走，返回后 SwiftUI 不会重新 make，车模就消失只剩
    // 背景。每次车库页出现递增 epoch 换 identity，强制重新
    // make 把视图挂回来（v1.5.128 修实机录屏问题）
    @State private var garageSceneEpoch = 0
    @State private var garageDriveIn = false // 进页开出动画
    // v1.5.178 手动调整：双指拖动挪位置的偏移（车模+阴影
    // 一起动）、捏合大小对应的阴影缩放；长按按场景锁定
    @State private var garageCarOffset = CGSize.zero
    @State private var garageShadowScale: CGFloat = 1
    @State private var garageShowPhotoPicker = false
    @State private var garagePickerItem: PhotosPickerItem?
    @State private var garagePhotoImage: UIImage?
    @State private var garagePhotoVersion = 0
    @State private var lockChoice = false  // 锁状态过期时明确选锁/解锁
    @State private var trunkChoice = false  // 后备箱云端无状态字段，明确选开/关不取反
    @State private var confirmAnchor = ""  // 确认弹窗锚哪个按钮 lock/window/trunk
    @State private var countedBottomFeedback = false  // 本页已计入底部反馈计数（防重复加减）
    var body: some View {
        Group {
            if homeStyle == 1 {
                classicPage
            } else if homeStyle == 2 {
                garagePage
            } else {
                currentPage
            }
        }
        .onAppear {
            if isActive {
                startLiveRefresh()
                if !countedBottomFeedback {
                    countedBottomFeedback = true
                    state.bottomFeedbackCount += 1
                }
            }
        }
        .onDisappear {
            stopLiveRefresh()
            if countedBottomFeedback {
                countedBottomFeedback = false
                state.bottomFeedbackCount = max(0, state.bottomFeedbackCount - 1)
            }
        }
        .onChange(of: homeStyle) { _ in UiSound.toggle() }
        .onChange(of: garageBgIndex) { _ in
            UiSound.toggle()
            syncGarageAdjustState() // 切场景载入该场景锁定位置/大小
        }
        .onChange(of: garageWrapIndex) { _ in UiSound.toggle() }
        .onChange(of: garageFinishIndex) { _ in UiSound.click() }
        .onChange(of: isActive) { active in
            if active {
                startLiveRefresh()
                if !countedBottomFeedback {
                    countedBottomFeedback = true
                    state.bottomFeedbackCount += 1
                }
            } else {
                stopLiveRefresh()
                if countedBottomFeedback {
                    countedBottomFeedback = false
                    state.bottomFeedbackCount = max(0, state.bottomFeedbackCount - 1)
                }
            }
        }
        .onChange(of: autoRefresh) { auto in
            // 切到手动立即停轮询；切回自动且在主页立即恢复
            if auto && isActive { startLiveRefresh() } else { stopLiveRefresh() }
        }
        .onChange(of: scenePhase) { phase in
            // 切后台停轮询（后台定位记录行程时 App 可能不被挂起，
            // 不能在后台每5秒打车况接口）；回前台且在主页则恢复
            if phase == .active {
                if isActive { startLiveRefresh() }
            } else {
                stopLiveRefresh()
            }
        }
    }
    /// 锁钮点按（v1.4.7 简化）：刷新成功信任最后状态，点一下直接
    /// 按反方向执行、不再弹确认；只有刷新失败/状态矛盾/没数据时
    /// 才弹明确选择（锁定/解锁），防异常时发反方向。
    private func tapLock(_ car: CarState) {
        if state.lockStateStale {
            lockChoice = true
        } else {
            Task { await state.operate(.lock(!(car.locked ?? false))) }
        }
    }

    /// 锁状态异常选择弹窗：锚定在车锁按钮上（popover 箭头朝下指按钮、
    /// 本体在按钮上方留间隙），紧凑小窗不占半屏、不遮胎压和底部。
    /// 大数字页与经典页共用，样式与 3D 页确认弹窗一致、深浅色适配。
    private var lockChoicePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("锁车状态异常，请确认")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Theme.ink)
            Text("刚才刷新没成功，或锁车状态与车门/后备箱对不上。请直接选要执行的操作。")
                .font(.caption).foregroundColor(Theme.ink3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    lockChoice = false
                    Task { await state.operate(.lock(true)) }
                } label: {
                    Text("锁定")
                        .font(.body.weight(.semibold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(Theme.mint,
                                    in: RoundedRectangle(cornerRadius: 10))
                }
                Button {
                    lockChoice = false
                    Task { await state.operate(.lock(false),
                                               explicitUnlock: true) }
                } label: {
                    Text("解锁")
                        .font(.body.weight(.semibold))
                        .foregroundColor(Theme.socLow)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(Theme.tile,
                                    in: RoundedRectangle(cornerRadius: 10))
                }
            }
            Button { lockChoice = false } label: {
                Text("取消").font(.caption).foregroundColor(Theme.ink3)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(14)
        .frame(width: 252)
        .presentationCompactAdaptation(.popover)
    }

    /// 后备箱明确选择弹窗：以前云端读不到后备箱状态、按显示取反会
    /// 发反方向（T5 车友反馈没法用），改明确选开/关。2026-12-20
    /// S5 实车探针确认云端 S39 可读，显示已优先云端；明确选择保留，
    /// T5 该码未验证、状态仍可能不准时也不会发反。
    private var trunkChoicePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("后备箱")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
            Text("当前显示\(state.trunkOpen == true ? "已开" : "已关")（云端有上报时以云端为准）。请直接选要执行的操作，并确认车后无障碍物。")
                .font(.caption).foregroundColor(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    trunkChoice = false
                    Task { await state.operate(.trunk(open: true)) }
                } label: {
                    Text("开后备箱")
                        .font(.body.weight(.semibold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(Theme.socLow,
                                    in: RoundedRectangle(cornerRadius: 10))
                }
                Button {
                    trunkChoice = false
                    Task { await state.operate(.trunk(open: false)) }
                } label: {
                    Text("关后备箱")
                        .font(.body.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(Color.white.opacity(0.16),
                                    in: RoundedRectangle(cornerRadius: 10))
                }
            }
            Button { trunkChoice = false } label: {
                Text("取消").font(.caption).foregroundColor(.white.opacity(0.8))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(14)
        .frame(width: 252)
        .background(Color(red: 0.08, green: 0.09, blue: 0.11))
        .presentationBackground(Color(red: 0.08, green: 0.09, blue: 0.11))
        .presentationCompactAdaptation(.popover)
    }

    /// 控车确认弹窗：挂在被点按钮自身上（arrowEdge .bottom，
    /// 箭头朝下指按钮、本体在按钮上方），经典/大数字两风格同口径。
    private func confirmBinding(_ anchor: String) -> Binding<Bool> {
        Binding(get: { confirm != nil && confirmAnchor == anchor },
                set: { if !$0 { confirm = nil; confirmAnchor = "" } })
    }
    @ViewBuilder private var confirmPopover: some View {
        if let c = confirm {
            VStack(alignment: .leading, spacing: 10) {
                Text("确认\(c.name)？")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Theme.ink)
                Button {
                    confirm = nil; confirmAnchor = ""
                    Task { await state.operate(c) }
                } label: {
                    Text(c.name)
                        .font(.body.weight(.semibold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(Theme.socLow,
                                    in: RoundedRectangle(cornerRadius: 10))
                }
                Button { confirm = nil; confirmAnchor = "" } label: {
                    Text("取消").font(.caption).foregroundColor(Theme.ink3)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(14)
            .frame(width: 252)
            .presentationCompactAdaptation(.popover)
        }
    }
    /// 锁钮弹窗合并：过期选择与新鲜确认共用一个 popover 挂点，
    /// 避免同一按钮挂两个 popover 互相吞掉。
    private var lockPopoverBinding: Binding<Bool> {
        Binding(get: { lockChoice
                       || (confirm != nil && confirmAnchor == "lock") },
                set: { if !$0 {
                    lockChoice = false; confirm = nil; confirmAnchor = ""
                } })
    }

    /// 主页实时刷新（Yard 2026-12-18 改定版，推翻此前「只冷启动
    /// 刷一次+手动刷」）：停在主页时与空调页同口径，每5秒静默
    /// 回读车况，不弹顶部提示，只在标题下显示绿点「实时刷新中」；
    /// 切标签/进子页/切后台立即停，回来恢复。自动刷新开关关掉
    /// （手动模式）不轮询，靠右上角按钮/下拉手动刷，同样不弹窗。
    private func startLiveRefresh() {
        guard autoRefresh else { return }
        liveTask?.cancel()
        liveTask = Task {
            while !Task.isCancelled {
                await state.refresh(silent: true, quietFail: true)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
    private func stopLiveRefresh() {
        liveTask?.cancel(); liveTask = nil
    }
    /// 实时刷新指示行（与空调页同款）：绿点+「实时刷新中 · 时间更新」；
    /// 刷新失败变橙点+人话小字，不弹顶部提示、不假装在刷。
    /// 顶部精简（Yard 2026-12-19）：自动刷新开关移「更多→设置」，
    /// 原标题下单独的锁车/驻车行并到本行右侧，顶部少一行。
    /// 经典风格已有锁车/驻车标签，传 showStatus=false 不重复。
    private func liveRefreshLine(showStatus: Bool = true) -> some View {
        HStack(spacing: 5) {
            Circle().fill(!state.acLiveError.isEmpty || state.lockStateStale
                          ? Color.orange
                          : (autoRefresh
                             ? Color(red: 0.16, green: 0.78, blue: 0.45)
                             : Theme.ink3))
                .frame(width: 6, height: 6)
            Text(manualNoteFresh ? state.manualRefreshNote
                 : (!state.acLiveError.isEmpty ? state.acLiveError
                 : (state.lockStateStale
                    ? "锁车状态异常 · 请确认"
                    : (autoRefresh ? "实时刷新中\(liveUpdatedText)"
                                   : "手动刷新\(liveUpdatedText)"))))
                .font(.caption2).foregroundColor(Theme.ink3)
                .lineLimit(1).minimumScaleFactor(0.85)
                .layoutPriority(1)
            Spacer(minLength: 8)
            if showStatus, let car = state.car {
                Text(headerStatus(car))
                    .font(.caption2).foregroundColor(Theme.ink3)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
        }
    }
    /// 主页控车反馈行：位置信息正下方，执行中/成功绿字、失败红字，
    /// 与原顶部悬浮条同一份 statusText/errorText，只换位置不换内容。
    /// 无反馈时不占位（Spacer 吸收），有反馈时页面内容略上挤不遮挡。
    @ViewBuilder private var homeFeedbackLine: some View {
        if state.busy || !state.errorText.isEmpty || !state.statusText.isEmpty {
            HStack(spacing: 8) {
                if state.busy { ProgressView().tint(Theme.mint) }
                Text(state.errorText.isEmpty
                     ? (state.statusText.isEmpty ? "处理中…" : state.statusText)
                     : state.errorText)
                    .font(.footnote)
                    .foregroundColor(state.errorText.isEmpty ? Theme.ok : Theme.socLow)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.top, 10)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
    /// 手动刷新结果文案 12 秒内优先显示（成功/上报仍旧/失败都明示）
    private var manualNoteFresh: Bool {
        guard !state.manualRefreshNote.isEmpty,
              let at = state.manualRefreshNoteAt else { return false }
        return state.manualRefreshing
            || Date().timeIntervalSince(at) < 12
    }
    private var liveUpdatedText: String {
        guard let d = state.lastRefreshAt else { return "" }
        let fmt = DateFormatter(); fmt.dateFormat = "HH:mm:ss"
        return " · \(fmt.string(from: d)) 更新"
    }
    private var currentPage: some View {
        ZStack(alignment: .topTrailing) {
            // 内容弹性分布填满一屏：组间 Spacer 均分剩余高度，
            // 底部不留大片空白，也不用滑动（下拉刷新保留）
            GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    PageHeader(title: "车况",
                               onToggleHomeStyle: { homeStyle = 1 },
                               liveRefresh: true)
                    liveRefreshLine().padding(.top, 8)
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
                        // 控车反馈挪到位置信息下面（原顶部悬浮条遮标题）
                        homeFeedbackLine
                    } else {
                        emptyCard
                        homeFeedbackLine
                        Spacer(minLength: 0)
                    }
                }
                // 整列宽度锁定为屏宽减左右边距，防止胎压+车图行
                // 把列撑宽、右上角刷新钮被推出屏幕右边缘裁切；
                // 左右各 22 与左侧图标边距对称
                .frame(width: geo.size.width - 44, alignment: .leading)
                .padding(.horizontal, 22).padding(.vertical, 8)
                .frame(minHeight: geo.size.height - 16)
            }
            .refreshable { await state.refresh(silent: true, quietFail: true, manual: true) }
            }
            if let car = state.car {
                socPillar(car).padding(.trailing, 14).padding(.top, 84)  // 顶部少一行锁车/驻车后上移，与电量行对齐
            }
        }
        .background(Theme.bg.ignoresSafeArea())
    }


    // MARK: - 旧版卡片主页（第二风格，照 Yard 旧截图）
    // 浅灰底白卡（深色纯黑底深灰卡）：顶部电量大卡+俯视车图、
    // 快捷控车四方钮、车况概览 2x2。数据/指令与现行主页同一套，
    // 只换排版；位置/胎压入口保留在概览下方，不丢功能。
    private var classicPage: some View {
        // v1.5.109 恢复改版前经典主页（Yard 判定场景版太丑）
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "车况",
                           onToggleHomeStyle: { homeStyle = 2 },
                           liveRefresh: true)
                liveRefreshLine()
                if let car = state.car {
                    classicHero(car)
                    classicControls(car)
                    classicOverview(car)
                    classicLocationCard(car)
                    homeFeedbackLine
                } else {
                    emptyCard
                    homeFeedbackLine
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 8)
        }
        .refreshable { await state.refresh(silent: true, quietFail: true, manual: true) }
        .background((scheme == .dark ? Color.black
                     : Color(red: 0.949, green: 0.949, blue: 0.961))
            .ignoresSafeArea())
    }
    private func classicCard<Content: View>(
        @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(scheme == .dark
                        ? Color(red: 0.110, green: 0.110, blue: 0.118)
                        : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 20))
    }
    private func classicHero(_ car: CarState) -> some View {
        classicCard {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    NavigationLink { ChargePage() } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("电量").font(.subheadline)
                                .foregroundColor(Theme.ink2)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(intText(car.soc))
                                    .font(.system(size: 64, weight: .bold,
                                                  design: .rounded))
                                    .contentTransition(.numericText(value: car.soc ?? 0))
                                    .animation(.spring(response: 0.45, dampingFraction: 0.90),
                                               value: car.soc)
                                Text("%").font(.title3.weight(.medium))
                                    .foregroundColor(Theme.ink3)
                            }
                            Text("续航 \(intText(car.rangeKm)) km")
                                .font(.body).foregroundColor(Theme.ink2)
                                .contentTransition(.numericText(value: car.rangeKm ?? 0))
                                .animation(.spring(response: 0.45, dampingFraction: 0.90),
                                           value: car.rangeKm)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.track)
                            Capsule().fill(Theme.mint)
                                .frame(width: g.size.width
                                       * CGFloat(min(max((car.soc ?? 0) / 100, 0), 1)))
                                .animation(.spring(response: 0.55, dampingFraction: 0.90),
                                           value: car.soc)
                        }
                    }.frame(height: 6)
                    HStack(spacing: 8) {
                        classicChip(icon: car.locked == true
                                        ? "lock.fill" : "lock.open.fill",
                                    text: (car.locked == true ? "已上锁" : "未上锁") + (state.lockStateStale ? "·待确认" : ""))
                        classicChip(icon: "parkingsign",
                                    text: (car.speedKmh ?? 0) > 0
                                        ? "行驶中 \(intText(car.speedKmh)) km/h"
                                        : "已驻车")
                    }
                    if !classicRefreshText(car).isEmpty {
                        Text(classicRefreshText(car))
                            .font(.footnote).foregroundColor(Theme.ink3)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 0)
                ZStack(alignment: .bottom) {
                    carImage(CarTopImage.top(isT5: Prefs.isT5, dark: scheme == .dark),
                             height: 238)
                        .frame(width: 112, height: 238)
                    if Prefs.enable3D {
                    NavigationLink { Car3DPage() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "globe")
                            Text("3D看车")
                        }
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .liquidGlass(cornerRadius: 16, interactive: true)
                        .foregroundColor(Theme.ink)
                    }.buttonStyle(.plain)
                    .accessibilityLabel("点击进入3D看车")
                    }
                }
            }
        }
    }
    private func classicChip(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption)
            Text(text).font(.footnote)
        }
        .padding(.horizontal, 11).padding(.vertical, 6)
        .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
        .foregroundColor(Theme.ink)
        .lineLimit(1)
    }
    private func classicRefreshText(_ car: CarState) -> String {
        // 刷新时间由标题下「实时刷新中」行显示；这里只留车辆数据
        // 时间（上报串里抽 HH:mm，抽不到不编造、不显示）
        if let t = car.updatedText,
           let r = t.range(of: "[0-9]{1,2}:[0-9]{2}",
                           options: .regularExpression) {
            return "车辆数据 \(t[r])"
        }
        return ""
    }
    private func classicControls(_ car: CarState) -> some View {
        classicCard {
            HStack(spacing: 12) {
                classicBtn(title: state.lockStateStale ? "锁车"
                               : (car.locked == true ? "已上锁" : "未上锁"),
                           icon: car.locked == true
                               ? "lock.fill" : "lock.open.fill",
                           on: car.locked == true && !state.lockStateStale,
                           warn: car.locked == false && !state.lockStateStale) {
                    tapLock(car)
                }
                .popover(isPresented: lockPopoverBinding, arrowEdge: .bottom) {
                    if lockChoice { lockChoicePopover } else { confirmPopover }
                }
                classicBtn(title: "空调", icon: "fan.fill",
                           on: car.acOn == true) {
                    Task { await state.operate(
                        .ac(on: !(car.acOn ?? false), temp: state.acTemp)) }
                }
                classicBtn(title: "车窗", icon: "arrow.up.to.line",
                           on: car.windowOpen == true) {
                    confirmAnchor = "window"
                    confirm = .window(open: !(car.windowOpen ?? false))
                }
                .popover(isPresented: confirmBinding("window"),
                         arrowEdge: .bottom) {
                    confirmPopover
                }
                classicBtn(title: "寻车", icon: "speaker.wave.2.fill",
                           on: false) {
                    Task { await state.operate(.find) }
                }
            }
        }
    }
    private func classicBtn(title: String, icon: String, on: Bool, warn: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundColor(on || warn ? .white : Theme.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .background(on ? Theme.mint : warn ? Color.orange
                                : (scheme == .dark
                                   ? Color(red: 0.173, green: 0.173, blue: 0.180)
                                   : Color.white))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20)
                        .stroke(on ? Color.clear : Theme.stroke, lineWidth: 1))
                Text(title).font(.subheadline).foregroundColor(Theme.ink2)
            }.frame(maxWidth: .infinity)
            .animation(.spring(response: 0.40, dampingFraction: 0.85), value: on)
        }.buttonStyle(SpringPressStyle()).disabled(state.busy)
    }
    private func classicOverview(_ car: CarState) -> some View {
        let cols = [GridItem(.flexible(), spacing: 12),
                    GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: cols, spacing: 12) {
            NavigationLink { AcPage() } label: {
                classicTile(icon: "thermometer.medium", label: "车内温度",
                            value: tempText(car.insideTemp))
            }.buttonStyle(.plain)
            classicTile(icon: "shield.fill", label: "哨兵模式",
                        value: car.sentryOn.map { $0 ? "开启" : "关闭" } ?? "--")
            classicTile(icon: "gauge.medium", label: "总里程",
                        value: "\(intText(car.odoKm)) km")
            NavigationLink { ChargePage() } label: {
                classicTile(icon: "bolt.fill", label: "充电状态",
                            value: car.charging == true ? "充电中"
                                : (car.plugged == true ? "已插枪" : "未充电"))
            }.buttonStyle(.plain)
        }
    }
    private func classicTile(icon: String, label: String,
                             value: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.caption)
                    .foregroundColor(Theme.mint)
                Text(label).font(.subheadline).foregroundColor(Theme.ink3)
            }
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundColor(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(scheme == .dark
                    ? Color(red: 0.110, green: 0.110, blue: 0.118)
                    : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
    private func classicLocationCard(_ car: CarState) -> some View {
        classicCard {
            VStack(alignment: .leading, spacing: 12) {
                NavigationLink { TireDetailPage() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "circle.circle")
                            .foregroundColor(Theme.mint)
                        Text("胎压 \(car.tiresKpa.map { tireBar($0) }.joined(separator: " / ")) bar")
                            .font(.footnote).foregroundColor(Theme.ink2)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption2).foregroundColor(Theme.ink3)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                locationRow(car)
            }
        }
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
                    // NumberFlow 式数字滚动翻转，单位符号不动不跳
                    Text(value).font(.system(size: 40, weight: .bold))
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText(value: Double(value) ?? 0))
                        .animation(.spring(response: 0.45, dampingFraction: 0.90),
                                   value: value)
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
        return "续航里程"
    }
    private func acCaption(_ car: CarState) -> String {
        let temp = car.insideTemp.map { "\(Int($0.rounded()))℃" } ?? "--"
        return "空调温度 · 车内\(temp) · 空调\(car.acOn == true ? "开启" : "关闭")"
    }
    private func odoCaption(_ car: CarState) -> String {
        return "总里程"
    }
    /// 实时刷新行右侧状态：锁车/驻车（原标题下单独一行已并入）
    private func headerStatus(_ car: CarState) -> String {
        // 更新时间由下方「实时刷新中」行显示（带秒），这里不重复
        let lockText = (car.locked == true ? "已锁车" : "未锁车")
            + (state.lockStateStale ? "（待确认）" : "")
        let parts = [lockText,
                     (car.speedKmh ?? 0) > 0
                        ? "行驶中 \(intText(car.speedKmh)) km/h" : "已驻车"]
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
            if Prefs.enable3D {
                NavigationLink {
                    Car3DPage()
                } label: {
                    HomeCarRoadView(dark: scheme == .dark)
                        .car3DZoomSource(car3DZoom)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("点击进入3D看车")
            } else {
                HomeCarRoadView(dark: scheme == .dark)
            }
        }
    }
    private func tireCell(_ kpa: Double?) -> some View {
        let warn = kpa.map { $0 < 200 || $0 > 320 } ?? false   // >3.2bar 才红
        return HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(tireBar(kpa))
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(warn ? Theme.socLow : Theme.ink)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            Text("bar").font(.caption2).foregroundColor(Theme.ink3)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
    }

    /// 底部圆形快捷按钮：状态靠图标本身，高亮为深色底+薄荷绿图标文字
    private func controlRow(_ car: CarState) -> some View {
        GlassGroup {
        HStack(spacing: 0) {
            roundBtn(title: "车锁",
                     sub: state.lockStateStale ? "待确认"
                         : (car.locked == true ? "已上锁" : "未上锁"),
                     icon: car.locked == true ? "lock.fill" : "lock.open.fill",
                     on: car.locked == true && !state.lockStateStale,
                     warn: car.locked == false && !state.lockStateStale) {
                tapLock(car)
            }
            .popover(isPresented: lockPopoverBinding, arrowEdge: .bottom) {
                if lockChoice { lockChoicePopover } else { confirmPopover }
            }
            roundBtn(title: "空调", sub: car.acOn == true ? "开启" : "关闭",
                     icon: "fan.fill", on: car.acOn == true) {
                Task { await state.operate(.ac(on: !(car.acOn ?? false), temp: state.acTemp)) }
            }
            roundBtn(title: "后备箱",
                     sub: state.trunkOpen == true ? "已开" : "已关",
                     on: state.trunkOpen == true) {
                TrunkIcon(open: state.trunkOpen == true,
                          color: state.trunkOpen == true ? Theme.mint : Theme.ink,
                          scale: 1.15)
            } action: {
                trunkChoice = true
            }
            .popover(isPresented: $trunkChoice,
                     arrowEdge: .bottom) {
                trunkChoicePopover
            }
            roundBtn(title: "寻车", sub: "", icon: "speaker.wave.2.fill", on: false) {
                Task { await state.operate(.find) }
            }
        }
        }
        .padding(.top, 2)
    }
    private func roundBtn(title: String, sub: String, icon: String, on: Bool, warn: Bool = false,
                          action: @escaping () -> Void) -> some View {
        roundBtn(title: title, sub: sub, on: on, warn: warn) {
            Image(systemName: icon).font(.system(size: 21))
                .foregroundColor(on ? Theme.mint : warn ? Color.orange : Theme.ink)
        } action: { action() }
    }
    private func roundBtn<Icon: View>(title: String, sub: String, on: Bool, warn: Bool = false,
                                       @ViewBuilder icon: () -> Icon,
                                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                icon()
                    .frame(width: 56, height: 56)
                    // 高亮如底部导航栏：深色底 + 薄荷绿图标，不整圆填充
                    .liquidGlassCircle(tint: on ? Theme.tile : nil)
                VStack(spacing: 1) {
                    Text(title).font(.footnote)
                        .foregroundColor(on ? Theme.mint : warn ? Color.orange : Theme.ink)
                    Text(sub.isEmpty ? " " : sub).font(.caption2)
                        .foregroundColor(on ? Theme.mint : warn ? Color.orange : Theme.ink3)
                }
            }.frame(maxWidth: .infinity)
            .animation(.spring(response: 0.40, dampingFraction: 0.85), value: on)
            .animation(.spring(response: 0.40, dampingFraction: 0.85), value: warn)
        }.buttonStyle(SpringPressStyle()).disabled(state.busy)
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


// MARK: - 车库主页（第三风格，v1.5.123，照 Yard 定版预览）
// 暗色车库场景自绘（墙面分格+灯带+地面透视线+黄色停车线，
// 不搬极氪素材、不画墙绘）；车模用 3D 页同一套 CarSceneView
// 与同一套 AppStorage 状态（车漆/膜面/彩绘/卡钳/轮毂），
// 在这里换彩绘/膜面，3D 页同步；数据全接真车况，车外温度
// 云端有上报才显示（无数据服务端回 0 已在解析层过滤），
// 没上报改显总里程，不编数。车灯无远程指令不摆假按钮，
// 右侧竖排换定位真入口；分类「灯光雨刮」无真功能换充电。
extension VehiclePage {
    private var garageYellow: Color { Color(red: 1.0, green: 0.84, blue: 0.0) }

    private var garagePage: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                garageHeader.padding(.horizontal, 16)
                if let car = state.car {
                    // 场景全幅铺满（无卡片边框圆角），分类行贴场景底部
                    garageScene(car)
                    garageShortcuts(car).padding(.horizontal, 12)
                    garagePaintRow.padding(.horizontal, 16)
                    homeFeedbackLine.padding(.horizontal, 16)
                } else {
                    emptyCard.padding(.horizontal, 16)
                    homeFeedbackLine.padding(.horizontal, 16)
                }
            }
            .padding(.top, 4).padding(.bottom, 96)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await state.refresh(silent: true, quietFail: true, manual: true) }
        .background(Color(red: 0.043, green: 0.047, blue: 0.063).ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .onAppear {
            if garagePhotoImage == nil { garagePhotoImage = PhotoWrapStore.load() }
            if garageWrapIndex == WrapPattern.photoId && garagePhotoImage == nil {
                garageWrapIndex = 0
            }
        }
        .photosPicker(isPresented: $garageShowPhotoPicker,
                      selection: $garagePickerItem, matching: .images)
        .onChange(of: garagePickerItem) { _, item in
            guard let item else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let img = UIImage(data: data),
                      let saved = PhotoWrapStore.save(img)
                else { return }
                await MainActor.run {
                    garagePhotoImage = saved
                    garagePhotoVersion += 1
                    garageWrapIndex = WrapPattern.photoId
                    garagePickerItem = nil
                }
            }
        }
    }

    private var garageHeader: some View {
        HStack(spacing: 8) {
            Text("///").font(.system(size: 20, weight: .black, design: .rounded))
                .foregroundColor(garageYellow)
            Text("车库").font(.system(size: 24, weight: .heavy))
                .foregroundColor(.white)
            Text("GARAGE").font(.caption.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            Spacer()
            HStack(spacing: 8) {
            Button { homeStyle = 0 } label: {
                Image(systemName: "rectangle.grid.2x2")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.10), in: Circle())
                    .foregroundColor(.white)
            }
            .accessibilityLabel("切换主页风格")
            Button {
                Task { await state.manualRefresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .rotationEffect(.degrees(state.manualRefreshing ? 360 : 0))
                    .animation(state.manualRefreshing
                               ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                               : .default,
                               value: state.manualRefreshing)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.10), in: Circle())
                    .foregroundColor(.white)
            }.disabled(state.busy || state.manualRefreshing)
            .accessibilityLabel(state.manualRefreshing ? "正在刷新" : "刷新车况")
            }
        }
    }

    /// 车库场景区：自绘背景 + 左上数据面板 + 右上锁徽标 +
    /// 右侧竖排按钮 + 3D 车模（可拖动旋转，车底接触阴影
    /// 由场景自带，无紫色灯带）
    /// 每张背景单独对车位：背景图地面透视各不相同，
    /// 共用一个偏移车就悬空。carX/carY=车模固定位置，
    /// shadowBottom=透黑阴影中心离场景底的比例（贴轮线），
    /// bgShift=背景图横移让车位线对准车，tint=地面光色
    private var garagePlacement: (carX: CGFloat, carY: CGFloat,
                                  shadowBottom: CGFloat, shadowW: CGFloat,
                                  bgShift: CGFloat, tint: Color) {
        // 默认构图回退 v1.5.176（177 竖向大车头太丑作废）；
        // 手动调整在此基础上挪，长按按场景锁定记住。
        switch ((garageBgIndex % 4) + 4) % 4 {
        case 2: // 改装车间（176 构图），车抬升放在举升机上
                // （carY 上移 44，阴影留在地面，举升机托在车下）
            return (6, 14, 0.272, 0.34, 0,
                    Color(red: 1.0, green: 0.62, blue: 0.38))
        case 3: // 玻璃展柜：发光框保留，车盒内居中，
                // 四轮在发光框内不压线
            return (0, 46, 0.328, 0.44, 0,
                    Color(red: 0.75, green: 0.85, blue: 1.0))
        default: // 红鸟车库：新背景无停车线，车停光池中心
            return (-2, 58, 0.280, 0.48, 0,
                    Color(red: 1.0, green: 0.35, blue: 0.38))
        }
    }

    /// 当前场景序号（旧日式停车场 1 作废回红鸟口径不变）
    private var garageBgNorm: Int { ((garageBgIndex % 4) + 4) % 4 }

    /// 每场景默认距离（与 Car3DView 176 默认构图配对，
    /// 算阴影缩放用：车调大阴影跟着宽、调小跟着窄）
    private func garageDefaultDistance(bg: Int) -> CGFloat {
        switch ((bg % 4) + 4) % 4 {
        case 2: return 9.4
        case 3: return 11.9
        default: return 11.2
        }
    }

    /// 载入当前场景长按锁定的位置/大小（没锁过回默认）；
    /// 进页、切场景、点复位时调，角度由 3D 层同步锁定值
    private func syncGarageAdjustState() {
        let d = UserDefaults.standard
        let prefix = "garage.lock.v3.\(garageBgNorm)."
        if d.object(forKey: prefix + "distance") != nil {
            garageCarOffset = CGSize(
                width: d.double(forKey: prefix + "x"),
                height: d.double(forKey: prefix + "y"))
            let dist = CGFloat(d.double(forKey: prefix + "distance"))
            garageShadowScale = min(1.8, max(0.6,
                garageDefaultDistance(bg: garageBgNorm) / max(dist, 1)))
        } else {
            garageCarOffset = .zero
            garageShadowScale = 1
        }
    }

    private func garageScene(_ car: CarState) -> some View {
        ZStack(alignment: .topLeading) {
            garageBackdrop
            // 玻璃展柜右侧和车尾后面玻璃补反光：斜向光带+
            // 顶部灯带倒影，压在背景上、车模下，不洗车身
            if ((garageBgIndex % 4) + 4) % 4 == 3 {
                garageGlassReflection
                    .frame(maxWidth: .infinity)
                    .frame(height: garageSceneHeight)
                    .allowsHitTesting(false)
            }
            // 车底接触阴影压地面（场景自带阴影在车库背景图上
            // 不明显，补一层椭圆暗影，车模角度大小不变）
            VStack {
                Spacer()
                ZStack {
                    // 整车底部淡淡黑影倒影：整车轮廓一层柔和
                    // 渐隐，不做轮胎印小团。最下层是向下漫开的
                    // 倒影晕，中层整车宽黑影，内层车底暗芯，
                    // 三层叠出淡淡一整片，边缘化进地面
                    Ellipse().fill(Color.black.opacity(0.30))
                        .frame(width: UIScreen.main.bounds.width
                               * garagePlacement.shadowW * garageShadowScale * 1.04,
                               height: 48)
                        .blur(radius: 14)
                        .offset(y: 13)
                    Ellipse().fill(Color.black.opacity(0.52))
                        .frame(width: UIScreen.main.bounds.width
                               * garagePlacement.shadowW * garageShadowScale, height: 36)
                        .blur(radius: 10)
                    Ellipse().fill(Color.black.opacity(0.58))
                        .frame(width: UIScreen.main.bounds.width
                               * garagePlacement.shadowW * garageShadowScale * 0.82,
                               height: 22)
                        .blur(radius: 6)
                        .offset(y: -2)
                    // 车子底部实影芯：紧贴车底一整片压实，
                    // 车压在地面上不飘（整车一片，不做轮胎印）
                    Ellipse().fill(Color.black.opacity(0.62))
                        .frame(width: UIScreen.main.bounds.width
                               * garagePlacement.shadowW * garageShadowScale * 0.72,
                               height: 17)
                        .blur(radius: 5)
                        .offset(y: 3)
                    // 侧面+后面影子：车身两侧和车尾后方各漫一层，
                    // 地面影子不再只有车底一小片
                    Ellipse().fill(Color.black.opacity(0.34))
                        .frame(width: UIScreen.main.bounds.width
                               * garagePlacement.shadowW * garageShadowScale * 0.62,
                               height: 30)
                        .blur(radius: 12)
                        .offset(x: -UIScreen.main.bounds.width
                                * garagePlacement.shadowW * garageShadowScale * 0.30, y: 4)
                    Ellipse().fill(Color.black.opacity(0.34))
                        .frame(width: UIScreen.main.bounds.width
                               * garagePlacement.shadowW * garageShadowScale * 0.62,
                               height: 30)
                        .blur(radius: 12)
                        .offset(x: UIScreen.main.bounds.width
                                * garagePlacement.shadowW * garageShadowScale * 0.30, y: -4)
                    Ellipse().fill(Color.black.opacity(0.30))
                        .frame(width: UIScreen.main.bounds.width
                               * garagePlacement.shadowW * garageShadowScale * 0.90,
                               height: 34)
                        .blur(radius: 13)
                        .offset(y: -16)
                }
                .scaleEffect(garageDriveIn ? 1 : 0.45, anchor: .center)
                .opacity(garageDriveIn ? 1 : 0.35)
                .offset(x: garageDriveIn
                        ? garagePlacement.carX + garageCarOffset.width
                        : garagePlacement.carX + garageCarOffset.width + 60)
                .padding(.bottom, max(4, garageSceneHeight
                         * garagePlacement.shadowBottom
                         - garageCarOffset.height))
            }
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            // 改装车间举升机：双柱+托臂托在车下，车抬升离地；
            // 跟着手动位置偏移一起动，阴影留在地面
            if garageBgNorm == 2 {
                garageLift
                    .frame(maxWidth: .infinity)
                    .frame(height: garageSceneHeight)
                    .opacity(garageDriveIn ? 1 : 0)
                    .allowsHitTesting(false)
            }
            CarSceneView(config: garageSceneConfig(car),
                         onPartTap: { _, _ in },
                         onWindowSwipe: { _, _ in },
                         onGraffitiSaved: {},
                         onCustomImageSaved: { ok in
                             state.showTransientStatus(ok
                                 ? "已保存为我的车图，主页和小组件已换上"
                                 : "保存失败，再试一次")
                         },
                         onGarageViewLocked: {
                             UiSound.click()
                             state.showTransientStatus(
                                 "已锁定这个场景的大小位置角度，下次打开还是这样")
                         },
                         onGarageMove: { x, y in
                             garageCarOffset = CGSize(width: x, height: y)
                         },
                         onGarageDistance: { dist in
                             garageShadowScale = min(1.8, max(0.6,
                                 garageDefaultDistance(bg: garageBgNorm)
                                 / max(CGFloat(dist), 1)))
                         })
                .frame(maxWidth: .infinity)
                .frame(height: garageSceneHeight)
                // 车模下移压地面用 offset 不用 padding：padding 会把
                // ZStack 总高撑过场景框，frame 居中裁切后数据面板
                // 顶部和分类行底部一起被裁（v1.5.128 修）。
                // 比例照定版预览：车缩小（距离 7.6）右移下移，
                // 完全避开左上数据面板，车在面板下方右侧
                // 开出动画走 3D 相机（远处正面开近转左前45°），
                // 这里不再叠缩放假动画，只保留默认位置偏移
                .offset(x: garagePlacement.carX + garageCarOffset.width,
                        y: garagePlacement.carY + garageCarOffset.height)
                .id(garageSceneEpoch)
            HStack(alignment: .top, spacing: 8) {
                garageDataPanel(car)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 10) {
                    garageLockBadge(car)
                    // 右侧竖排只做 3D 相关（与下面分类/快捷行不重复）：
                    // 车灯开关/旋转复位/保存车图，全真功能。
                    // 进 3D 只走分类行「外观内饰」，右侧 3D 钮已删（重复）
                    // 照图右上双圆钮起头（直径约 9.5% 屏宽），
                    // 其下单列右对齐
                    HStack(spacing: 8) {
                        garageRailButton(icon: garageLightsOn
                                         ? "lightbulb.fill" : "lightbulb",
                                         label: garageLightsOn ? "关车模车灯" : "开车模车灯") {
                            garageLightsOn.toggle()
                        }
                        garageRailButton(icon: "arrow.counterclockwise",
                                         label: "复位到锁定样子") {
                            syncGarageAdjustState()
                            garageResetToken += 1
                        }
                    }
                    garageRailButton(icon: "square.and.arrow.down",
                                     label: "保存车图") {
                        garageSaveToken += 1
                    }
                }
            }
            .padding(.horizontal, 14).padding(.top, 22)
            .zIndex(3)
            // 分类行贴场景底部（参考图比例），完整露出可点，
            // 层级在车模之上不被场景挡
            VStack {
                Spacer()
                garageCategories(car)
            }
            .padding(.horizontal, 14).padding(.bottom, 12)
            .zIndex(2)
        }
        .frame(maxWidth: .infinity)
        .frame(height: garageSceneHeight)
        .clipped()
        // 车库手动调整：单指转角度、捏合调大小、双指拖动
        // 挪位置，长按按场景锁定；背景切换只走涂装行右上按钮
        .onAppear {
            syncGarageAdjustState()
            garageSceneEpoch += 1
            garageDriveIn = false
            DispatchQueue.main.async {
                withAnimation(.timingCurve(0.16, 0.84, 0.30, 1.0, duration: 2.0)) {
                    garageDriveIn = true
                }
            }
        }
        .onDisappear { garageDriveIn = false }
    }

    /// 改装车间双柱举升机：两根立柱+黄色托臂+底座，
    /// 托臂顶在车底、车轮离地，地面影子在举升机下方。
    /// 位置跟车模手动偏移走，宽度跟车大小缩放走。
    private var garageLift: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let floorY = h - max(4, h * garagePlacement.shadowBottom
                                 - garageCarOffset.height) - 14
            let platformY = floorY - 52
            let centerX = w / 2 + garagePlacement.carX
                + garageCarOffset.width + (garageDriveIn ? 0 : 60)
            let postDX = w * 0.30 * min(1.4, max(0.7, garageShadowScale))
            let steel = Color(red: 0.16, green: 0.17, blue: 0.20)
            let steelLight = Color(red: 0.32, green: 0.34, blue: 0.38)
            let liftYellow = Color(red: 0.85, green: 0.62, blue: 0.10)
            ZStack {
                // 横梁（两柱之间、车底下方）
                Rectangle().fill(steel)
                    .frame(width: postDX * 2, height: 7)
                    .position(x: centerX, y: platformY + 8)
                ForEach([-1, 1], id: \.self) { side in
                    let postX = centerX + CGFloat(side) * postDX
                    // 立柱
                    Rectangle().fill(LinearGradient(
                        colors: [steelLight, steel],
                        startPoint: .leading, endPoint: .trailing))
                        .frame(width: 15, height: floorY - platformY + 92)
                        .position(x: postX,
                                  y: (platformY - 84 + floorY + 8) / 2)
                    // 立柱黄色警示条
                    Rectangle().fill(liftYellow)
                        .frame(width: 15, height: 10)
                        .position(x: postX, y: platformY - 70)
                    // 托臂（向内伸到车底）+ 托盘
                    Rectangle().fill(liftYellow)
                        .frame(width: w * 0.17, height: 8)
                        .position(x: postX - CGFloat(side) * w * 0.075,
                                  y: platformY + 2)
                    Rectangle().fill(steel)
                        .frame(width: 26, height: 6)
                        .position(x: postX - CGFloat(side) * w * 0.145,
                                  y: platformY - 3)
                    // 底座
                    Rectangle().fill(steel)
                        .frame(width: 48, height: 9)
                        .position(x: postX, y: floorY + 6)
                }
            }
        }
    }

    /// 玻璃盒反光层：右侧玻璃和车尾后方玻璃各一道斜向
    /// 柔光带，顶部再映一条天花灯带，玻璃不再是死黑一片。
    /// 只在玻璃展柜场景叠，位置按盒体在背景图里的占比走
    private var garageGlassReflection: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                // 车尾后方玻璃：斜光带
                Path { p in
                    p.move(to: CGPoint(x: w * 0.60, y: h * 0.30))
                    p.addLine(to: CGPoint(x: w * 0.70, y: h * 0.30))
                    p.addLine(to: CGPoint(x: w * 0.62, y: h * 0.72))
                    p.addLine(to: CGPoint(x: w * 0.54, y: h * 0.72))
                    p.closeSubpath()
                }
                .fill(LinearGradient(
                    colors: [Color.white.opacity(0.16),
                             Color.white.opacity(0.03)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                .blur(radius: 7)
                // 右侧玻璃：斜光带（更亮一点，侧面受光）
                Path { p in
                    p.move(to: CGPoint(x: w * 0.80, y: h * 0.29))
                    p.addLine(to: CGPoint(x: w * 0.90, y: h * 0.28))
                    p.addLine(to: CGPoint(x: w * 0.83, y: h * 0.74))
                    p.addLine(to: CGPoint(x: w * 0.74, y: h * 0.74))
                    p.closeSubpath()
                }
                .fill(LinearGradient(
                    colors: [Color.white.opacity(0.20),
                             Color.white.opacity(0.04)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                .blur(radius: 7)
                // 右侧玻璃第二道窄反光，和主光带错开
                Path { p in
                    p.move(to: CGPoint(x: w * 0.93, y: h * 0.30))
                    p.addLine(to: CGPoint(x: w * 0.965, y: h * 0.30))
                    p.addLine(to: CGPoint(x: w * 0.905, y: h * 0.72))
                    p.addLine(to: CGPoint(x: w * 0.875, y: h * 0.72))
                    p.closeSubpath()
                }
                .fill(Color.white.opacity(0.10))
                .blur(radius: 5)
                // 车尾后方+右侧玻璃顶部映天花灯带
                Path { p in
                    p.move(to: CGPoint(x: w * 0.54, y: h * 0.315))
                    p.addLine(to: CGPoint(x: w * 0.97, y: h * 0.29))
                    p.addLine(to: CGPoint(x: w * 0.97, y: h * 0.345))
                    p.addLine(to: CGPoint(x: w * 0.54, y: h * 0.375))
                    p.closeSubpath()
                }
                .fill(LinearGradient(
                    colors: [Color.white.opacity(0.14),
                             Color.white.opacity(0.02)],
                    startPoint: .top, endPoint: .bottom))
                .blur(radius: 6)
            }
            .blendMode(.screen)
            .clipped()
        }
    }

    /// 场景区高约屏高 52%（定版预览量图：场景 11.5%→69.5% 屏高）
    private var garageSceneHeight: CGFloat {
        UIScreen.main.bounds.height * 0.52
    }

    private var garageBackdrop: some View {
        // 真车库场景图铺满（墙面涂鸦/工具柜/反光地面），
        // 数据面板与按钮浮在上面；图缺失时回退深色底
        Color(red: 0.06, green: 0.07, blue: 0.10)
        .frame(maxWidth: .infinity)
        .frame(height: garageSceneHeight)
        .overlay {
            if let img = GarageBgImage.image(at: garageBgIndex) {
                Image(uiImage: img)
                    .resizable().scaledToFill()
                    // 背景已是竖版完整构图，不放大不横移，
                    // 玻璃柜/台面发光框完整露出不被裁
                    .offset(x: garagePlacement.bgShift)
            }
        }
        .clipped()
        .overlay(LinearGradient(
            colors: [Color.black.opacity(0.35), Color.clear,
                     Color.black.opacity(0.25)],
            startPoint: .top, endPoint: .bottom))
        // 地面光色融合：场景地面光晕漫到车底一带，
        // 车不再像贴在背景前面（暖光停车场/车间、冷光展柜）
        .overlay(LinearGradient(
            colors: [Color.clear, Color.clear,
                     garagePlacement.tint.opacity(0.16),
                     garagePlacement.tint.opacity(0.05)],
            startPoint: .top, endPoint: .bottom))
        .animation(.easeInOut(duration: 0.35), value: garageBgIndex)
    }

    private func garageDataPanel(_ car: CarState) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(garageModelName)
                .font(.system(size: 19, weight: .black)).italic()
                .foregroundColor(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(intText(car.rangeKm))
                    .font(.system(size: 44, weight: .black)).italic()
                    .tracking(-1)
                    .scaleEffect(x: 0.82, anchor: .leading)
                    .foregroundColor(.white)
                    .contentTransition(.numericText(value: car.rangeKm ?? 0))
                    .animation(.spring(response: 0.45, dampingFraction: 0.90),
                               value: car.rangeKm)
                Text("km").font(.system(size: 15, weight: .black)).italic()
                    .scaleEffect(x: 0.85, anchor: .leading)
                    .foregroundColor(.white.opacity(0.7))
            }
            HStack(spacing: 8) {
                Text("电池电量").font(.caption)
                    .foregroundColor(.white.opacity(0.75))
                Text("\(intText(car.soc))%")
                    .font(.system(size: 13, weight: .black)).italic()
                    .scaleEffect(x: 0.85, anchor: .leading)
                    .foregroundColor(.black)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(garageYellow)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            // 黄色分段电量条：10 段按电量点亮
            HStack(spacing: 3) {
                ForEach(0..<10, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill((car.soc ?? 0) >= Double(i + 1) * 10 - 5
                              ? garageYellow : Color.white.opacity(0.18))
                        .frame(width: 10, height: 5)
                }
            }
            garageDataRow("车内温度",
                          car.insideTemp.map { "\(Int($0.rounded()))°C" } ?? "--")
            if let out = car.outsideTemp {
                garageDataRow("车外温度", "\(Int(out.rounded()))°C")
            } else {
                garageDataRow("总里程", "\(intText(car.odoKm)) km")
            }
            Text(liveRefreshNote)
                .font(.caption2.weight(.black)).italic()
                .foregroundColor(.white.opacity(0.5))
                .lineLimit(1).minimumScaleFactor(0.85)
        }
        .padding(12)
        .background(Color.black.opacity(0.65),
                    in: RoundedRectangle(cornerRadius: 4))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.55)).frame(height: 1.5)
        }
    }

    private func garageDataRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 14) {
            Text(label).font(.caption).foregroundColor(.white.opacity(0.75))
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
            Text(value).font(.system(size: 13, weight: .black)).italic()
                .lineLimit(1).minimumScaleFactor(0.6)
                .fixedSize(horizontal: true, vertical: false)
                .scaleEffect(x: 0.85, anchor: .trailing)
                .foregroundColor(.white)
        }
        .frame(width: 128)
    }

    private var garageModelName: String {
        let model = Prefs.carModelChoice.isEmpty
            ? (Prefs.modelName.isEmpty ? "阿尔法S5" : Prefs.modelName)
            : Prefs.displayModelName
        return model
    }

    private var liveRefreshNote: String {
        if state.lockStateStale { return "锁车状态异常 · 请确认" }
        return (autoRefresh ? "实时刷新中" : "手动刷新") + liveUpdatedText
    }

    private func garageLockBadge(_ car: CarState) -> some View {
        let locked = car.locked == true
        return HStack(spacing: 5) {
            Image(systemName: locked ? "lock.fill" : "lock.open.fill")
                .font(.caption.weight(.semibold))
            Text(state.lockStateStale ? "待确认"
                 : (locked ? "已上锁" : "未上锁"))
                .font(.caption.weight(.semibold))
        }
        .foregroundColor(state.lockStateStale ? .orange
                         : (locked ? Color(red: 0.25, green: 0.85, blue: 0.45)
                            : .orange))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color.black.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: 4))
        .overlay(alignment: .leading) {
            Rectangle().fill(garageYellow).frame(width: 3)
        }
        .overlay(RoundedRectangle(cornerRadius: 4)
            .stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    private func garageRailIcon(icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: 38, height: 38)
            .background(Color.black.opacity(0.45), in: Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
    }

    private func garageRailButton(icon: String, label: String,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) { garageRailIcon(icon: icon) }
            .buttonStyle(SpringPressStyle())
            .accessibilityLabel(label)
    }

    private func garageCategories(_ car: CarState) -> some View {
        HStack(spacing: 6) {
            NavigationLink { Car3DPage() } label: {
                garageCategory(icon: "paintpalette.fill", title: "外观内饰")
            }.buttonStyle(.plain).frame(maxWidth: .infinity)
            NavigationLink { ChargePage() } label: {
                garageCategory(icon: "bolt.car.fill", title: "充电")
            }.buttonStyle(.plain).frame(maxWidth: .infinity)
            NavigationLink { AcPage() } label: {
                garageCategory(icon: "carseat.right.fill", title: "车窗座椅")
            }.buttonStyle(.plain).frame(maxWidth: .infinity)
            if let lat = car.latitude, let lon = car.longitude {
                NavigationLink {
                    VehicleMapPage(latitude: lat, longitude: lon,
                                   address: address)
                } label: {
                    garageCategory(icon: "mappin.and.ellipse", title: "定位")
                }.buttonStyle(.plain).frame(maxWidth: .infinity)
            } else {
                garageCategory(icon: "mappin.and.ellipse", title: "定位")
                    .opacity(0.45).frame(maxWidth: .infinity)
            }
        }
    }

    private func garageCategory(icon: String, title: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold))
            Text(title).font(.footnote.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity).frame(height: 40)
        .background(Color.black.opacity(0.72),
                    in: RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2)
            .stroke(Color.white.opacity(0.35), lineWidth: 1))
        .contentShape(Rectangle())
    }

    private func garageShortcuts(_ car: CarState) -> some View {
        HStack(spacing: 0) {
            garageShortcut(icon: car.locked == true ? "lock.fill" : "lock.open.fill",
                           title: "车门",
                           tint: state.lockStateStale ? .orange
                               : (car.locked == true
                                  ? Color(red: 0.25, green: 0.85, blue: 0.45)
                                  : .orange)) {
                tapLock(car)
            }
            .popover(isPresented: lockPopoverBinding, arrowEdge: .bottom) {
                if lockChoice { lockChoicePopover } else { confirmPopover }
            }
            garageShortcut(icon: "car.rear.fill", title: "后备箱",
                           tint: state.trunkOpen == true ? garageYellow : .white) {
                trunkChoice = true
            }
            .popover(isPresented: $trunkChoice, arrowEdge: .bottom) {
                trunkChoicePopover
            }
            garageShortcut(icon: "speaker.wave.2.fill", title: "寻车",
                           tint: .white) {
                Task { await state.operate(.find) }
            }
            NavigationLink { AcPage() } label: {
                garageShortcutLabel(icon: "fan.fill", title: "空调",
                                    tint: car.acOn == true ? garageYellow : .white)
            }.buttonStyle(.plain).frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
    }

    private func garageShortcutLabel(icon: String, title: String,
                                     tint: Color) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 20, weight: .semibold)).frame(width: 28, height: 28)
            Text(title).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundColor(tint)
        .frame(maxWidth: .infinity).frame(height: 62)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.white.opacity(0.14)).frame(width: 1, height: 44)
        }
        .contentShape(Rectangle())
    }

    private func garageShortcut(icon: String, title: String, tint: Color,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            garageShortcutLabel(icon: icon, title: title, tint: tint)
        }
        .buttonStyle(SpringPressStyle())
        .disabled(state.busy)
        .frame(maxWidth: .infinity)
    }

    /// 车身涂装行：亮光/哑光对应膜面（超亮镜面/磨砂质感），
    /// 彩绘卡横滑点选直接换车模彩绘，与 3D 页同一状态
    private var garagePaintRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text("▎车身涂装").font(.headline.weight(.bold))
                    .foregroundColor(.white)
                HStack(spacing: 0) {
                    garageFinishButton(title: "亮光", finish: 1)
                    garageFinishButton(title: "哑光", finish: 5)
                }
                .background(Color.white.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 8))
                Spacer()
                // 日式停车场已删，背景只在红鸟/改装车间/玻璃
                // 展柜三张里轮换（序号 0/2/3，旧序号 1 回红鸟）
                Button {
                    garageBgIndex = garageBgIndex == 0 ? 2
                        : (garageBgIndex == 2 ? 3 : 0)
                } label: {
                    Label(GarageBgImage.names[
                            ((garageBgIndex % 4) + 4) % 4],
                          systemImage: "photo.on.rectangle")
                        .font(.footnote.weight(.semibold)).foregroundColor(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).accessibilityLabel("切换车库背景")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(WrapPattern.visibleIds.prefix(7).enumerated()),
                            id: \.element) { idx, wrapId in
                        garageWrapCard(index: idx, wrapId: wrapId)
                    }
                    garageCustomWrapCard
                }
                .padding(.vertical, 2)
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
    }

    private func garageFinishButton(title: String, finish: Int) -> some View {
        Button { garageFinishIndex = finish } label: {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundColor(garageFinishIndex == finish
                                 ? .black : .white.opacity(0.75))
                .padding(.horizontal, 16).padding(.vertical, 6)
                .background(garageFinishIndex == finish
                            ? garageYellow : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain)
    }

    private func garageWrapCard(index: Int, wrapId: Int) -> some View {
        let selected = WrapPattern.effectiveId(garageWrapIndex) == wrapId
        // 一排露约 4 张半，卡加宽保彩绘名完整显示不截断
        let cardW = (UIScreen.main.bounds.width - 32 - 30) / 4.8
        return Button { garageWrapIndex = wrapId; if wrapId == 0 { garagePaintIndex = 4 } } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    // 选中黄底衬透明抠图车身，未选中深灰底
                    selected ? garageYellow : Color(red: 0.16, green: 0.17, blue: 0.20)
                    // 卡片车图：从 Yard 发的 3D 页彩绘截图抠出的
                    // 透明底完整车身图，静态不动不自绘涂装；等比
                    // 适配留边，整车完整显示不裁车头车尾
                    if let carImg = GarageWrapCardImages.image(wrapId: wrapId, isT5: Prefs.isT5) {
                        Image(uiImage: carImg)
                            .resizable().scaledToFit()
                            .frame(width: cardW - 6, height: cardW * 0.78 - 6)
                            .padding(3)
                    }
                }
                .frame(width: cardW, height: cardW * 0.78)
                .clipped()
                HStack(spacing: 5) {
                    Text(WrapPattern.names[wrapId])
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.heavy))
                            .fixedSize()
                            .padding(.trailing, 2)
                    }
                }
                .foregroundColor(selected ? .black : .white)
                .padding(.horizontal, 7).padding(.vertical, 6)
                .frame(width: cardW, alignment: .leading)
                .background(selected ? Color.white
                            : Color(red: 0.13, green: 0.14, blue: 0.17))
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4)
                .stroke(selected ? garageYellow : Color.white.opacity(0.14),
                        lineWidth: selected ? 2.5 : 1))
        }.buttonStyle(.plain)
    }

    /// 涂装排最后一张「自定义」：点选相册图片作车衣贴图，
    /// 复用 3D 页 PhotoWrapStore 与 photoId 通道，两边同步
    private var garageCustomWrapCard: some View {
        let selected = WrapPattern.effectiveId(garageWrapIndex) == WrapPattern.photoId
        let cardW = (UIScreen.main.bounds.width - 32 - 30) / 4.8
        return Button { UiSound.click(); garageShowPhotoPicker = true } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    selected ? garageYellow : Color(red: 0.16, green: 0.17, blue: 0.20)
                    if let garagePhotoImage {
                        Image(uiImage: garagePhotoImage)
                            .resizable().scaledToFill()
                            .frame(width: cardW - 6, height: cardW * 0.78 - 8)
                            .clipped()
                            .padding(.horizontal, 4).padding(.top, 4)
                    } else {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(.white.opacity(0.75))
                    }
                }
                .frame(width: cardW, height: cardW * 0.78)
                .clipped()
                HStack(spacing: 5) {
                    Text("自定义")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.heavy))
                            .fixedSize()
                            .padding(.trailing, 2)
                    }
                }
                .foregroundColor(selected ? .black : .white)
                .padding(.horizontal, 7).padding(.vertical, 6)
                .frame(width: cardW, alignment: .leading)
                .background(selected ? Color.white
                            : Color(red: 0.13, green: 0.14, blue: 0.17))
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4)
                .stroke(selected ? garageYellow : Color.white.opacity(0.14),
                        lineWidth: selected ? 2.5 : 1))
        }.buttonStyle(.plain)
        .accessibilityLabel("自定义涂装，选相册图片")
    }

    private func garageSceneConfig(_ car: CarState) -> CarSceneConfig {
        var parts = [Bool](repeating: false, count: 9)
        for i in 0..<4 where car.doorOpen[i] == true { parts[i] = true }
        for i in 0..<4 where car.windowOpenEach[i] == true { parts[4 + i] = true }
        if state.trunkOpen == true { parts[8] = true }
        return CarSceneConfig(
            paintIndex: WrapPattern.effectiveId(garageWrapIndex) == 0 ? 4 : garagePaintIndex, finishIndex: garageFinishIndex,
            caliperIndex: garageCaliperIndex, wheelIndex: garageWheelIndex,
            lightEnvIndex: garageLightEnvIndex,
            lightEnvOn: garageLightEnvOn, lightsOn: garageLightsOn,
            bgMode: garageBgMode,
            wrapIndex: WrapPattern.effectiveId(garageWrapIndex),
            photoVersion: garagePhotoVersion, mode: .viewControl,
            brushIndex: 0, brushSize: 8, sticker: nil,
            locked: car.locked ?? true,
            charging: car.charging ?? false,
            clearToken: 0, saveToken: garageSaveToken,
            partsOpen: parts, panelExpanded: false, homeFraming: true, garageFraming: true,
            resetToken: garageResetToken, garageBgIndex: garageBgIndex,
            garageOffsetX: Double(garageCarOffset.width),
            garageOffsetY: Double(garageCarOffset.height))
    }
}



/// 手机定位（仅车辆位置页用）：进页请求授权、持续更新算与车的
/// 直线距离，离页停止。中国区 CoreLocation 返回 GCJ-02 口径，
/// 与车坐标转换后的 GCJ-02 同口径，距离不带坐标偏移误差。
final class PhoneLocation: NSObject, ObservableObject,
                           CLLocationManagerDelegate {
    @Published var coordinate: CLLocationCoordinate2D?
    @Published var denied = false
    private let manager = CLLocationManager()
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 5
    }
    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            denied = true
        default:
            denied = false
            manager.startUpdatingLocation()
        }
    }
    func stop() { manager.stopUpdatingLocation() }
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        switch m.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            denied = false
            m.startUpdatingLocation()
        case .denied, .restricted:
            denied = true
        default:
            break
        }
    }
    func locationManager(_ m: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        coordinate = locations.last?.coordinate
    }
}

/// 软件内车辆位置地图（MapKit）：车端原始 WGS-84 转 GCJ-02 后喂
/// 苹果中国区地图（瓦片 GCJ-02、MapKit 不自动转换），与逆地理、
/// 官方/车机口径一致；标记+地址+与手机大约距离，可缩放拖动，系统返回。
struct VehicleMapPage: View {
    var latitude: Double
    var longitude: Double
    var address: String
    @State private var camera: MapCameraPosition = .automatic
    @State private var showNavFromMarker = false
    @State private var showNavFromButton = false
    @State private var navWalking = true   // 默认步行，可选驾车（打车去取车）
    @StateObject private var phone = PhoneLocation()
    private var coord: CLLocationCoordinate2D {
        CoordinateTransform.wgs84ToGCJ02(lat: latitude, lon: longitude)
    }
    /// 与手机的直线距离文案；没拿到定位/未授权如实显示，不猜数字。
    private var distanceText: String {
        if phone.denied { return "定位未授权" }
        guard let p = phone.coordinate else { return "定位中…" }
        let d = CLLocation(latitude: p.latitude, longitude: p.longitude)
            .distance(from: CLLocation(latitude: coord.latitude,
                                       longitude: coord.longitude))
        if d < 1000 { return "距你约 \(Int(d.rounded()))m" }
        return String(format: "距你约 %.1fkm", d / 1000)
    }
    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $camera) {
                // 点车辆标记弹导航软件选择（与地址条「导航」钮同入口）
                Annotation("车辆位置", coordinate: coord) {
                    Button { showNavFromMarker = true } label: {
                        Image(systemName: "car.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 38)
                            .background(Theme.mint, in: Circle())
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                            .shadow(radius: 3)
                    }
                    .popover(isPresented: $showNavFromMarker,
                             attachmentAnchor: .point(UnitPoint(x: 0.5, y: -0.45)), // 锚点移到触发点上方留间距，箭头不压图标/文字
                             arrowEdge: .bottom) { navPopover }
                }
                UserAnnotation()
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
                Text(distanceText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Theme.mint)
                    .lineLimit(1).fixedSize()
                Button { showNavFromButton = true } label: {
                    Label("导航", systemImage: "location.north.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Theme.mint, in: Capsule())
                }.fixedSize()
                .popover(isPresented: $showNavFromButton,
                         attachmentAnchor: .point(UnitPoint(x: 0.5, y: -0.45)), // 锚点移到触发点上方留间距，箭头不压图标/文字
                         arrowEdge: .bottom) { navPopover }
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
            phone.start()
        }
        .onDisappear { phone.stop() }
    }

    // 导航跳转（步行默认/驾车可选）：目的地统一 GCJ-02（coord 已转换），各家 scheme
    // 按其坐标口径声明，避免二次偏移。未装的软件不出现在选择里
    // （canOpenURL 需 project.yml 的 LSApplicationQueriesSchemes）。
    /// 导航选择 popover：分别锚定车辆标记/导航钮（点哪弹哪旁），
    /// presentationCompactAdaptation(.popover) 阻止 iPhone 上退化成
    /// sheet。方式+软件一屏选完。
    private var navPopover: some View {
        VStack(spacing: 12) {
            Text("导航到车辆")
                .font(.headline).foregroundColor(Theme.ink)
            Picker("导航方式", selection: $navWalking) {
                Text("步行").tag(true)
                Text("驾车").tag(false)
            }
            .pickerStyle(.segmented)
            navAppButton("苹果地图") { openAppleMaps() }
            if canOpen("iosamap://") {
                navAppButton("高德地图") { openGaode() }
            }
            if canOpen("baidumap://") {
                navAppButton("百度地图") { openBaidu() }
            }
            if canOpen("qqmap://") {
                navAppButton("腾讯地图") { openTencent() }
            }
        }
        .padding(16)
        .frame(width: 260)
        .presentationCompactAdaptation(.popover)
    }
    private func navAppButton(_ title: String,
                              action: @escaping () -> Void) -> some View {
        Button {
            showNavFromMarker = false
            showNavFromButton = false
            action()
        } label: {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundColor(Theme.mint)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Theme.tile, in: RoundedRectangle(cornerRadius: 12))
        }
    }
    private func canOpen(_ scheme: String) -> Bool {
        guard let url = URL(string: scheme) else { return false }
        return UIApplication.shared.canOpenURL(url)
    }
    private func open(_ urlString: String) {
        let encoded = urlString.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? urlString
        if let url = URL(string: encoded) {
            UIApplication.shared.open(url)
        }
    }
    private var destName: String {
        address.isEmpty ? "车辆位置" : address
    }
    private func openAppleMaps() {
        // 苹果中国区地图 GCJ-02 口径，直接喂转换后坐标
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coord))
        item.name = destName
        item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: navWalking
                ? MKLaunchOptionsDirectionsModeWalking
                : MKLaunchOptionsDirectionsModeDriving])
    }
    private func openGaode() {
        // dev=0 表示坐标已是 GCJ-02（高德加密口径）
        open("iosamap://path?sourceApplication=WCar&sid=BGVIS1"
             + "&sname=我的位置&did=BGVIS2"
             + "&dlat=\(coord.latitude)&dlon=\(coord.longitude)"
             + "&dname=\(destName)&dev=0&t=\(navWalking ? 2 : 0)")
    }
    private func openBaidu() {
        // coord_type=gcj02 声明坐标口径，百度自行转 BD-09
        open("baidumap://map/direction?origin=我的位置"
             + "&destination=latlng:\(coord.latitude),\(coord.longitude)"
             + "|name:\(destName)&coord_type=gcj02"
             + "&mode=\(navWalking ? "walking" : "driving")"
             + "&src=com.wcard.arcfox")
    }
    private func openTencent() {
        // 腾讯地图默认 GCJ-02 口径
        open("qqmap://map/routeplan?type=\(navWalking ? "walk" : "drive")"
             + "&from=我的位置"
             + "&to=\(destName)"
             + "&tocoord=\(coord.latitude),\(coord.longitude)"
             + "&referer=WCar")
    }
}

// MARK: - 充电页

/// 充电页调色（v1.5.23 Yard 定）：两个选项分开命名——
/// 「页面重点色」只管功率曲线和图标（v1.5.31 Yard 定收窄：
/// 进度线/选中胶囊/卡片染色/辉光/光柱扫光保持默认配色），
/// 「百分比颜色」只管左侧大电量数字（含倒影），互不牵连。
/// 存 hex 字符串，空=默认（重点色深色电蓝/浅色石墨灰，
/// 百分比深色白/浅色石墨灰/五段跟段色），"accent"=百分比跟随页面重点色。
extension Color {
    init?(chargeHex hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xff) / 255,
                  green: Double((v >> 8) & 0xff) / 255,
                  blue: Double(v & 0xff) / 255)
    }
    var chargeHexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X",
                      Int((r * 255).rounded()), Int((g * 255).rounded()),
                      Int((b * 255).rounded()))
    }
}

struct ChargePage: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var license: LicenseManager
    @Environment(\.colorScheme) private var scheme
    @State private var chargeDemo = false  // 充电演示：不充电也能看特效（不假装真充电）
    @State private var fxStyle: String = Prefs.chargeFxStyle
    @State private var demoSoc: Double = 10
    @State private var accentHex: String = Prefs.chargeAccentHex      // 页面重点色，空=默认
    @State private var percentHex: String = Prefs.chargePercentHex    // 百分比颜色，空=默认
    @State private var showPalette = false  // 调色盘入口在右上角刷新旁（v1.5.23）
    private var fxOn: Bool { state.car?.charging == true || chargeDemo }
    private var displaySoc: Double {
        (chargeDemo && state.car?.charging != true) ? demoSoc : (state.car?.soc ?? 0)
    }
    var body: some View {
        // 一页放下不滑动：不用 ScrollView，内容按可用高度自适应压缩
        // （大数字/曲线高度随屏高收），刷新靠右上角按钮+5秒自动回读
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 16) {
                if let car = state.car {
                    ChargeContentView(car: car, demo: $chargeDemo, fxStyle: $fxStyle, demoSoc: $demoSoc,
                                      accentHex: $accentHex, percentHex: $percentHex,
                                      chartHeight: geo.size.height < 640 ? 72 : 84)
                } else {
                    Text("暂无数据，点右上角刷新。").foregroundColor(Theme.ink3).padding(.top, 40)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 72)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .onAppear { license.refresh() }  // 校验点分散：进充电页复查激活
        }
        .background {
            // 竖线光帘（默认，照 Gemini 效果图）/ 五段光影（整页按电量变色）
            if fxStyle == "curtain" {
                // 光帘款未充电也在（代码 idle 光柱 opacity .45 不呼吸），与场景车图同底
                // v1.5.31 光柱扫光不跟重点色，保持默认电蓝
                ChargeCurtainBg(soc: displaySoc, active: fxOn,
                                bakedCharging: fxOn || state.car?.plugged == true).ignoresSafeArea()
            } else {
                // v1.5.32 Yard 定：五段未充电也保留静态背景样式
                // （浅色浅灰白、深色黑灰，保留光带/细纹/星点），
                // 充电时动画从同一背景起，不再纯色突然跳有色背景
                ChargeBgLight(soc: displaySoc, active: fxOn).ignoresSafeArea()
            }
        }
        // 系统导航栏 inline 标题：与返回按钮、右侧刷新同一行，不再占第二行往下压
        .navigationTitle("充电")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPalette) {
            ChargePaletteSheet(accentHex: $accentHex, percentHex: $percentHex)
                .presentationDetents([.medium, .large])
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // v1.5.35 Yard 定：充电特效/演示一行收进右上角图标入口，
                // 与调色盘、刷新并排（三个图标同组胶囊）；原行位置留空
                // 露出百分比倒影，功率卡位置不变（见 ChargeContentView）
                Menu {
                    // v1.5.44 Yard 反馈演示开关挪到顶部后不灵敏、关演示要按很多下：
                    // 菜单里 Toggle 点按不关菜单且与演示动画抢刷新。改普通按钮带对勾，
                    // 点一下立即切换并关菜单
                    Button {
                        withTransaction(Transaction(animation: nil)) {
                            fxStyle = "curtain"; Prefs.chargeFxStyle = "curtain"
                        }
                    } label: {
                        Label("竖线光帘", systemImage: fxStyle == "curtain" ? "checkmark" : "sparkles")
                    }
                    Button {
                        withTransaction(Transaction(animation: nil)) {
                            fxStyle = "aurora"; Prefs.chargeFxStyle = "aurora"
                        }
                    } label: {
                        Label("五段光影", systemImage: fxStyle == "aurora" ? "checkmark" : "waveform")
                    }
                    Divider()
                    Button {
                        withTransaction(Transaction(animation: nil)) { chargeDemo.toggle() }
                    } label: {
                        Label(chargeDemo ? "关闭演示" : "演示",
                              systemImage: chargeDemo ? "checkmark.circle.fill" : "play.circle")
                    }
                } label: {
                    Image(systemName: "sparkles")
                        .font(.system(size: 15, weight: .semibold))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                // 调色盘入口紧挨刷新（v1.5.23）：右上角顺手、不挤特效行
                Button { showPalette = true } label: {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Color(chargeHex: accentHex)
                                         ?? (scheme == .dark
                                             ? Color(red: 0.22, green: 0.68, blue: 1.0)
                                             : Color(red: 0.30, green: 0.34, blue: 0.40)))
                }
            }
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
    @Environment(\.colorScheme) private var scheme
    @State private var liveTask: Task<Void, Never>?  // 充电页实时刷新轮询
    @State private var settingChargeLimit = false
    @State private var demoChargeLimit: Int? = nil  // v1.5.100 演示上限只改本地显示，不发真指令
    @State private var showStopChargeNote = false  // 停止充电无真指令，点按如实说明
    @State private var showNoGaodeNote = false  // 没装高德时弹兜底选择
    var car: CarState
    @Binding var demo: Bool
    @Binding var fxStyle: String  // curtain=竖线光帘（默认）/ aurora=五段光影（旧 dots/silhouette 已在 Prefs 迁移）
    @Binding var demoSoc: Double  // 演示电量 10→100（仅演示且未真充电时用）
    @Binding var accentHex: String    // 页面重点色 hex，空=默认
    @Binding var percentHex: String   // 百分比颜色 hex，空=默认，"accent"=跟随页面重点色
    var chartHeight: CGFloat = 96
    @State private var demoTask: Task<Void, Never>?
    /// 特效是否开启：真充电，或手动开演示（演示只演动画，状态文案仍如实显示未充电）
    private var fxOn: Bool { car.charging == true || demo }
    /// 演示中（未真充电）显示电量自动 10→100 爬升看五段色；真充电永远真实电量
    private var displaySoc: Double {
        (demo && car.charging != true) ? demoSoc : (car.soc ?? 0)
    }
    /// 默认配色（不跟调色盘）：进度线/选中胶囊/卡片染色/辉光
    /// 保持旧口径（光帘深电蓝浅石墨灰，五段跟电量段色）
    private var defaultAccentColor: Color {
        fxStyle == "curtain"
            ? ChargeCurtainBg.accent(scheme: scheme)
            : !fxOn ? Theme.mint
            : ChargeStage.accent(soc: displaySoc, scheme: scheme)
    }
    /// 页面重点色（v1.5.31 Yard 定收窄）：用户选了预设/自定义
    /// 只用在功率曲线和图标上，不再染全页；没选同默认配色
    private var accentColor: Color {
        Color(chargeHex: accentHex) ?? defaultAccentColor
    }
    private var displayRange: Double? {
        guard demo && car.charging != true else { return car.rangeKm }
        let per = (car.soc ?? 0) > 1 && car.rangeKm != nil
            ? car.rangeKm! / car.soc! : 5.6
        return displaySoc * per
    }
    var body: some View {
        ZStack(alignment: .topTrailing) {
        VStack(alignment: .leading, spacing: 8) {
            // 充电页恢复 v1.2.6 版式（Yard 定：后面照参考图/Gemini
            // 改的几版不要了）：续航34+电量64+进度线+倒影，两款
            // 特效共用同一页眉，切换只换背景与强调色、比例不跳。
            // 只保留两处优化：整页动画全覆盖、车图无黑阴影、
            // 百分比倒影贴基线完整渐隐（见 chargeHeader）。
            chargeHeader(car)
            // v1.5.35 特效/演示行已收进右上角图标入口；这里留同高空位，
            // 功率卡位置保持不变，空位正好露出百分比倒影不被挡
            Color.clear.frame(height: 40).allowsHitTesting(false)
            // 功率曲线+充电数据合并一张卡：一页看完，不用上下滑动找
            chargeMergedCard(car, fx: fxOn)
            // v1.5.95 Yard 定：附近充电站入口挪进卡内替换原充电
            // 上限行（卡下整行会被底部导航挡住），充电上限改
            // 百分比旁小胶囊（见 chargeHeader），卡片高度不压缩
        }
        // 百分比行右侧车图（覆盖层，不占布局）：两种特效统一
        // 斜置车图 244×125 靠右、轮底对齐百分比基线（v1.4.6）。
        // 车图下方不叠黑色地面阴影，图内倒影保留、边缘羽化
        // v1.5.16 S5 光帘用烘图整页背景（车已在图里），不再叠车图层；
        // v1.5.33 T5 烘图同口径接入，光帘两车型都不叠车图层；
        // 五段光影两车型都叠车图层不变
        if fxStyle != "curtain" {
        ChargeCarAnim(charging: car.charging == true, plugged: car.plugged == true,
                          soc: displaySoc, fxOn: fxOn, fxStyle: fxStyle, demo: demo)
            // 车图顶距锚死、两种状态同一个值（v1.3.8，Yard 视频反馈
            // 切换充电/演示时车图上下跳）：以前按 fxOn 给两个顶距，
            // 页眉高度又随状态变，车图和百分比一起被顶动。现在页眉
            // 中段固定高度（见 chargeHeader），车图顶距也固定，切换
            // 只交叉淡入换图（带枪/不带枪），位置大小完全不动
            .padding(.top, 91)  // v1.5.8 车图下移23pt：轮底与百分比底齐平、车顶与百分比顶齐平（实机截图量：原轮底比百分比底高23pt）
            .offset(x: 0)  // v1.5.8 车图左移10pt，让百分号右半边压进车头后面
        }
        }
        .onAppear { startLiveRefresh(); syncDemoTask() }
        .onDisappear { liveTask?.cancel(); liveTask = nil
                       demoTask?.cancel(); demoTask = nil }
        .onChange(of: demo) { _ in syncDemoTask() }
        .onChange(of: accentHex) { v in Prefs.chargeAccentHex = v }
        .onChange(of: percentHex) { v in Prefs.chargePercentHex = v }
        .onChange(of: car.charging) { _ in syncDemoTask() }
        .alert("没装高德地图", isPresented: $showNoGaodeNote) {
            Button("用苹果地图搜") { openAppleMapsCharging() }
            Button("去 App Store 装高德") { openGaodeAppStore() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("附近充电站的价格和空闲桩在高德地图里看。没装高德可以先用苹果地图搜充电站（没有价格和空闲桩），或去装一个高德。")
        }
    }

    /// 附近充电站行（v1.5.95 Yard 定）：占卡内原充电上限行位置，
    /// 整行可点跳高德；图标跟页面重点色，深浅色走 Theme 动态色
    private func nearbyChargingRow(accent: Color?) -> some View {
        Button { openGaodeCharging() } label: {
            HStack(spacing: 12) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(accent ?? accentColor)
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("附近充电站")
                        .foregroundColor(Theme.ink)
                    Text("跳高德看价格和空闲桩")
                        .font(.caption)
                        .foregroundColor(Theme.ink3)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.ink3)
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 跳高德周边分类查询搜充电站：官方 iOS URI
    /// iosamap://arroundpoi（官方拼写就是 arround），keywords 必填，
    /// lat/lon 不带默认我的位置。canOpenURL 靠 project.yml 已声明的
    /// LSApplicationQueriesSchemes: iosamap。没装高德弹兜底选择
    private func openGaodeCharging() {
        guard let probe = URL(string: "iosamap://"),
              UIApplication.shared.canOpenURL(probe) else {
            showNoGaodeNote = true
            return
        }
        let raw = "iosamap://arroundpoi?sourceApplication=W控车&keywords=充电站&dev=0"
        let encoded = raw.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? raw
        if let url = URL(string: encoded) {
            UIApplication.shared.open(url)
        }
    }
    private func openAppleMapsCharging() {
        let raw = "https://maps.apple.com/?q=充电站"
        let encoded = raw.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? raw
        if let url = URL(string: encoded) {
            UIApplication.shared.open(url)
        }
    }
    private func openGaodeAppStore() {
        if let url = URL(string: "https://apps.apple.com/cn/app/id461703208") {
            UIApplication.shared.open(url)
        }
    }

    /// 充电页实时刷新：与空调页同口径，只在本页停留时每5秒静默回读
    /// （电量/功率/剩余时间/功率曲线采样点自动更新），离开立即停。
    private func startLiveRefresh() {
        liveTask?.cancel()
        liveTask = Task {
            while !Task.isCancelled {
                await state.refresh(silent: true, quietFail: true)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
    /// 演示电量爬升：10→100 约11秒 smoothstep 缓入缓出+停1秒循环，
    /// 五段色随之平滑过渡；关演示/真充电立即停并恢复真实电量显示
    private func syncDemoTask() {
        demoTask?.cancel(); demoTask = nil
        guard demo && car.charging != true else { return }
        demoSoc = 10
        demoTask = Task {
            while !Task.isCancelled {
                let start = Date()
                while !Task.isCancelled {
                    let t = Date().timeIntervalSince(start)
                    if t >= 12 { break }
                    let u = min(t / 11, 1)
                    demoSoc = 10 + 90 * (u * u * (3 - 2 * u))
                    try? await Task.sleep(nanoseconds: 33_000_000)
                }
                demoSoc = 10
            }
        }
    }
    /// 充电页眉（光帘/五段共用，照整页预览图 1:1）：续航 34pt + 右侧充电信息两行 +
    /// 蓝色电量进度线 + 停止充电/设置小钮（充电时）；电量 64pt 大字
    /// （充电深色白字蓝辉光/浅色蓝字，未充电灰字）+ 下方镜像倒影。
    /// 停止充电没有核实过的远程指令，点按如实说明不假装；设置打开充电上限菜单。
    private func chargeHeader(_ car: CarState) -> some View {
        let charging = car.charging == true
        let stageAccent = ChargeStage.accent(soc: displaySoc, scheme: scheme)
        // 百分比颜色单独设置（v1.5.23）：选了就用选的（深浅色都生效），
        // "accent"=跟随页面重点色，没选保持旧口径
        let socColor: Color = percentHex == "accent" ? accentColor
            : Color(chargeHex: percentHex) ?? (!fxOn ? Theme.ink
            : fxStyle == "curtain"
                ? (scheme == .dark ? .white : Color(red: 0.30, green: 0.34, blue: 0.40))  // v1.5.22 Yard 定浅色蓝不好看：百分比改石墨灰（白字在浅底看不清），深色仍白
                : stageAccent)
        // v1.5.44 Yard 定百分比整体右移、百分号不与车重合，100% 不缩小：
        // 百分号右缘锚定（393 参考系约160，S5 车头168/T5 车头约160+），
        // 位数越多数字越往左展开。两位数 offset22（原-8右移30），
        // 每多一位左移一位数字宽42；倒影同 offset 保持对齐
        let pctDigits = intText(displaySoc).count
        let pctOffsetX = 22 - CGFloat(pctDigits - 2) * 42
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(fxOn && displayRange != nil
                         ? String(format: "%.1f", displayRange!) : intText(displayRange))
                        .font(.system(size: 34, weight: .bold))
                        .contentTransition(.identity)
                    Text("km").font(.system(size: 15, weight: .medium))
                        .foregroundColor(Theme.ink3)
                }
                if charging {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(car.chargeLeftMin.map { $0 > 0 ? "充电剩余\(Int($0.rounded()))分钟" : "充电中" } ?? "充电中")
                        Text("800V快速充电")
                    }.font(.caption).foregroundColor(Theme.ink3).padding(.top, 3)
                } else if demo {
                    Text("演示中 · 未充电").font(.caption)
                        .foregroundColor(Theme.ink3).padding(.top, 6)
                }
                Spacer(minLength: 0)
            }
            .offset(x: 30)  // v1.5.44 页眉与百分比左边缘对齐一起右移
            // 页眉中段固定高度区（v1.3.8，Yard 视频反馈）：充电/演示
            // 是进度线+按钮、未充电是续航副行+电量行，两边自然高度
            // 差约 6pt，以前直接排进 VStack，切换时把百分比和右侧
            // 车图一起顶上顶下。现在中段框高固定 48（取未充电两行
            // 的高度，未充电版式与以前完全一致），内容只在框内换，
            // 百分比基线和车图位置两种状态纹丝不动
            ZStack(alignment: .topLeading) {
            if fxOn {
              VStack(alignment: .leading, spacing: 8) {
                // 电量进度线：蓝填充随电量，尾部渐隐（预览图同款）
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.ink3.opacity(0.18)).frame(width: 168, height: 3)
                    Capsule().fill(LinearGradient(
                        colors: [defaultAccentColor, defaultAccentColor.opacity(0.55)],  // v1.5.31 进度线不跟重点色，保持默认
                        startPoint: .leading, endPoint: .trailing))
                        .frame(width: 168 * min(max(displaySoc, 0), 100) / 100, height: 3)
                }
                HStack(spacing: 10) {
                    // 演示未真充电不显示停止充电，免得误以为在充
                    if charging {
                    Button("停止充电") { showStopChargeNote = true }
                        .font(.subheadline).foregroundColor(Theme.ink)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .liquidGlass(cornerRadius: 9, interactive: true)
                    }
                    chargeLimitCapsule(car)  // v1.5.98 充电时同样小胶囊入口，不压百分比
                }
              }
            } else {
              VStack(alignment: .leading, spacing: 8) {
                Text("续航里程 · 总里程 \(intText(car.odoKm)) km")
                    .font(.subheadline).foregroundColor(Theme.ink3)
                // 未充电行放百分比上方：以前在百分比下方，正压住电量倒影
                Text("电量 · \(car.plugged == true ? "已插枪未充电" : "未充电")")
                    .font(.subheadline).foregroundColor(Theme.ink3)
                // v1.5.98 Yard 选 B 款再小一号：上限胶囊放电量文字
                // 下面，只写图标+充电上限不显示百分比，点开再选；
                // 不再压百分比。frame 高 48 不变，胶囊落在文字与
                // 百分比之间的空档，不推下方布局
                chargeLimitCapsule(car)
              }
            }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 48, alignment: .topLeading)
            .offset(x: 30)  // v1.5.44 两行小字/进度线与百分比对齐右移
            // 大电量 + 镜像倒影（v1.4.6 放大到 72pt；v1.4.8 Yard
            // 定字号粗细差不多、只纵向拉长：72pt 字形高约51pt，
            // 以基线为锚纵向拉伸 1.3 倍到约66pt，顶部多占约15pt
            // 用掉上方空白，基线不动仍对齐轮底，66pt 不超过右侧
            // 车身高（S5 约91pt/T5 约100pt）；宽度不变，100% 三位
            // 数不压车图。倒影同倍数拉伸贴基线）
            ZStack(alignment: .topLeading) {
                // v1.5.8 Yard 实机截图量：百分比字高约70pt、车身
                // （车顶到轮底）约86pt，百分比顶比车顶低38pt、底
                // 比轮底低23pt，不在一个水平面。改法：纵向拉伸
                // 1.12→1.37 以基线为锚，字高约86pt 与车身等高、
                // 底不动；车图下移23pt（顶距68→91）轮底落到百分
                // 比底、车顶升到百分比顶，两者同一水平面。百分比
                // 右移12pt、横向0.9→1.0，车图左移10pt，百分号右
                // 半边压进车头后面被车图盖住（车图是 ZStack 后层）；
                // v1.5.9 Yard 看预览后定再左移一点点（10pt），百分号
                // 右下小圈只被车头挡住一半、露出一半，立体感保留又看得清
                // 有立体感，数字本身不被挡；100% 三位数自动收窄
                // 横向0.82、右移减到4pt，防数字被车头挡。倒影同步
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(intText(displaySoc))
                        .font(.system(size: 120, weight: .bold).width(.condensed).monospacedDigit())  // v1.5.26 Yard 实机定数字像被扯高：根源横向压0.55纵向0.90比例失真。改系统窄体字形本身（width condensed，字体设计即窄）+等比缩放，不再拉扯变形；等宽数字百分号不被挤上车
                        .contentTransition(.identity)
                    Text("%")
                        .font(.system(size: 60, weight: .bold).width(.condensed))  // v1.5.26 百分号同窄体字形、仍为数字一半
                }
                .foregroundColor(socColor)
                .scaleEffect(x: 0.70, y: 0.70, anchor: UnitPoint(x: 0, y: 0.79))  // v1.5.41 Yard 实机定字体稍改小一点：倒影被下方功率模块挡住。等比0.78→0.70（字高约66→60pt），锚点在基线字底仍贴地面线不变，倒影同缩小完整露出在功率卡上方；v1.5.26 等比缩放字形自然不扯高，百分号右缘停在车头左侧
                .offset(x: pctOffsetX, y: -16)  // v1.5.44 右对齐锚定百分号右缘（见 pctOffsetX）；v1.5.26 左移8给自然字宽让位不挡车；v1.5.25 左移 2pt 给百分号让位，纵向不变字底仍贴地面线；v1.5.24 Yard 实机定百分比与车不同高：整体下移 14pt，字底落到轮底/地面线、字顶对齐车顶；v1.5.19 字号变大后上移，基线/字顶/字底与拉伸版同一位置：顶齐车顶、底齐轮底
                .shadow(color: scheme == .dark
                        ? defaultAccentColor.opacity(fxOn ? 0.65 : 0.35) : .clear,  // v1.5.31 辉光不跟重点色，保持默认
                        radius: 16)
                .shadow(color: scheme == .dark ? .white.opacity(0.35) : .clear,
                        radius: 5)
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(intText(displaySoc))
                        .font(.system(size: 120, weight: .bold).width(.condensed).monospacedDigit())  // v1.5.26 Yard 实机定数字像被扯高：根源横向压0.55纵向0.90比例失真。改系统窄体字形本身（width condensed，字体设计即窄）+等比缩放，不再拉扯变形；等宽数字百分号不被挤上车
                        .contentTransition(.identity)
                    Text("%")
                        .font(.system(size: 60, weight: .bold).width(.condensed))  // v1.5.26 百分号同窄体字形、仍为数字一半
                }
                // 倒影与大字同色（v1.4.2 Yard 反馈）：五段深色旧版
                // 倒影写死蓝灰、与橙色大字打架扎眼；改跟随段色只降
                // 透明度。光帘深色大字白色、倒影保留淡蓝；浅色同色
                .foregroundColor(scheme == .dark
                    ? (percentHex.isEmpty ? defaultAccentColor.opacity(0.75) : socColor)
                    : socColor)  // v1.5.23 倒影：百分比选了色就同色，没选深色跟页面重点色淡影
                // 72pt 字盒高约86、基线约68；倒影同倍数翻转拉伸
                // （y -1.3，中心锚）：翻转后基线在盒内约10.5处，
                // 整盒 offset58 使倒影基线贴住大字基线，字形向下
                // 展开约66pt 与大字等高。镜面反射补齐
                // （Yard 实机反馈底图叠字下百分比没有镜面反射）：旧版
                // 透明度低+遮罩 0.68 就淡完，倒影压在车身/地面上被吃掉，
                // 只剩看不见的一截。改提亮（深色充电 .68/未充 .52）、
                // 模糊收小保字形、遮罩拉长到 0.92 才淡完（展开约
                // 46pt 落进 106 高区内、不压下方控件），再加一层蓝
                // 辉光与大字同光源，百分号倒影一并完整露出
                .scaleEffect(x: 0.70, y: -0.70, anchor: UnitPoint(x: 0, y: 0.5))  // v1.5.41 倒影随大字等比0.70缩小，完整露出不被功率卡挡；横向锚点左缘与大字对齐不斜
                .blur(radius: 1.2)
                .opacity(scheme == .dark ? (fxOn ? 0.68 : 0.52) : (fxOn ? 0.36 : 0.28))
                .shadow(color: scheme == .dark
                        ? defaultAccentColor.opacity(fxOn ? 0.40 : 0.25)
                        : .clear, radius: 6)  // v1.5.31 倒影辉光不跟重点色，保持默认
                .mask(LinearGradient(stops: [  // v1.5.24 遮罩顶部不再留透明段，倒影从字底地面线直接展开贴住、不隔空
                            .init(color: .black.opacity(1.0), location: 0),
                            .init(color: .black.opacity(0.55), location: 0.35),
                            .init(color: .clear, location: 0.92)],  // v1.5.39 照旧版12%倒影：贴字底、钢蓝较实、长渐隐到0.92
                            startPoint: .top, endPoint: .bottom))
                .frame(height: 100, alignment: .top)  // v1.5.38 Yard 反馈倒影数字边缘被裁一部分：根源 frame(height:84).clipped() 把倒影模糊/辉光和字形边缘切平。改去掉 clipped、帧高84→100，边缘完整露出靠遮罩渐隐收尾
                .offset(x: pctOffsetX, y: 58)  // v1.5.44 倒影横向与大字同 offset 右移对齐；v1.5.42 照 v1.5.19 B 款预览的镜像口径：那版先裁出字形真实边界再翻转贴到字底线下，所以不重叠。旧预览脚本没裁字形边界、数字底低于地面线，误判重叠后把倒影一路下推到77，实机反而隔空。按120pt字盒高约145、基线约0.79、等比0.70翻转反算，offset58时倒影顶落在字底下方约3pt，只留一条缝；横向-8对齐不变，倒影底在功率卡上方完整露出
                .allowsHitTesting(false)
            }
            .padding(.top, 2)
            // 给倒影留出高度完整露出，不被下方控件盖住；
            // offset 只挪视觉不上移布局（v1.4.6 放大后用顶部空余）
            .frame(height: 106, alignment: .top)
            .offset(y: -6)
        }
        // 页眉内不做布局/数字动画：切换充电/演示时数字直接换、
        // 不渐变不位移。v1.3.8 只加这一行 transaction 没挡住重影——
        // 同一次状态更新里，演示开关自身的动画事务、车图
        // .animation(value: variantKey) 与功率卡 .animation(value:
        // charging) 都在给这次更新注入动画，页眉数字在动画事务里
        // 做内容交叉淡入，新旧数字叠在一起。v1.3.9 从源头关：开关
        // 绑定用无动画事务写入、车图改瞬时换图不再注入动画、功率卡
        // 去掉 charging 动画，数字再加 contentTransition(.identity)
        .transaction { $0.animation = nil }
        .alert("暂无远程停止充电", isPresented: $showStopChargeNote) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("云端没有核实过的停止充电指令，软件不下发猜测编码。需要停充请在车机或充电桩上操作。")
        }
    }
    /// 功率曲线+充电数据合并卡（Yard 要求一页解决、不用上下滑动）：
    /// 上半功率曲线、下半五项数据，同一张卡同一套同色融合——充电时
    /// 曲线/面积/端点/描边/行图标跟随当前电量段颜色、卡底同段色半透明
    /// 让背景光透进来，跨段 1.4 秒平滑过渡；未充电薄荷绿+实色卡，
    /// 不假装在充。排版压缩（曲线 112、行高收紧）保证整页一屏放下。
    /// 演示功率（v1.4.2 Yard 反馈）：演示时上方电量在跑、下方功率
    /// 曲线和数值不动看着怪。按演示电量给一条快充功率曲线：低电量
    /// 爬升到峰值、高电量逐步收尾，带小幅波动；剩余时间/电流/温度
    /// 由它推导，全部随演示电量同步变化。文案明示演示数据，
    /// 不冒充真实充电；真充电完全走真实采样、不受影响
    private func demoPowerKw(soc: Double) -> Double {
        let pts: [(Double, Double)] = [(10, 86), (25, 118), (40, 122),
                                       (60, 96), (80, 62), (92, 38), (100, 17)]
        let v = min(max(soc, 10), 100)
        var kw = pts.last!.1
        for i in 1..<pts.count where v <= pts[i].0 {
            let (x0, y0) = pts[i - 1]; let (x1, y1) = pts[i]
            kw = y0 + (y1 - y0) * (v - x0) / (x1 - x0); break
        }
        return kw + 2.5 * sin(v * 0.9)  // 小幅波动，不是一条死线
    }
    private func chargeMergedCard(_ car: CarState, fx: Bool) -> some View {
        let demoActive = demo && car.charging != true
        // 演示曲线：从 10% 到当前演示电量逐点生成，电量爬升时
        // 曲线同步向右生长；时间轴按演示节奏压缩
        let samples: [ChargeSample] = demoActive
            ? stride(from: 10.0, through: max(displaySoc, 12), by: 4).map { s in
                ChargeSample(t: Date().addingTimeInterval(-(displaySoc - s) * 8),
                             kw: demoPowerKw(soc: s), soc: s, estimated: true)
              } + [ChargeSample(t: Date(), kw: demoPowerKw(soc: displaySoc),
                                soc: displaySoc, estimated: true)]
            : state.chargeSamples
        let demoKw = demoPowerKw(soc: displaySoc)
        let charging = fx
        // v1.2.6 配色：光帘款强调色与光柱同色电蓝（曲线/端点/
        // 图标/小格一起），未充电也电蓝不跟绿打架；五段款跟
        // 电量段色，未充电薄荷绿
        let accent = accentColor  // v1.5.31 曲线/端点/当前功率文字跟页面重点色
        let rowAccent: Color? = charging ? accent : nil  // v1.5.31 图标跟页面重点色
        let tintAccent: Color? = charging ? defaultAccentColor : nil  // v1.5.31 小格/分隔/卡身染色不跟重点色，保持默认；光帘卡身仍无色玻璃透底（v1.5.22）
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(car.charging == true ? "实时充电功率"
                     : demoActive ? "演示功率曲线" : "充电功率曲线")
                    .font(.subheadline.weight(.semibold)).foregroundColor(Theme.ink2)
                if car.charging == true, let kw = car.effectivePowerKw {
                    Text(String(format: "当前 %.1f kW", kw))
                        .font(.subheadline.weight(.semibold)).foregroundColor(accent)
                    if car.powerEstimated {
                        Text("电流×电压估算").font(.caption2).foregroundColor(Theme.ink3)
                    }
                } else if demoActive {
                    Text(String(format: "演示中 · 当前 %.1f kW", demoKw))
                        .font(.subheadline.weight(.semibold)).foregroundColor(accent)
                } else if samples.count >= 2, let last = samples.last {
                    Text("上次充电 · 结束时 \(String(format: "%.1f", last.kw)) kW")
                        .font(.caption).foregroundColor(Theme.ink3)
                }
                Spacer()
                if !demoActive, samples.count >= 2 {
                    Text("\(samples.count) 个采样点")
                        .font(.caption2).foregroundColor(Theme.ink3)
                }
            }
            if samples.count >= 2 {
                Chart(samples) { s in
                    AreaMark(x: .value("时间", s.t), y: .value("kW", s.kw))
                        .foregroundStyle(LinearGradient(
                            colors: [accent.opacity(0.28), accent.opacity(0.0)],
                            startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("时间", s.t), y: .value("kW", s.kw))
                        .foregroundStyle(accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round,
                                               lineJoin: .round))
                    if s.id == samples.last?.id {
                        PointMark(x: .value("时间", s.t), y: .value("kW", s.kw))
                            .foregroundStyle(accent.opacity(0.25))
                            .symbolSize(220)
                        PointMark(x: .value("时间", s.t), y: .value("kW", s.kw))
                            .foregroundStyle(accent)
                            .symbolSize(64)
                            .annotation(position: .top) {
                                Text(String(format: "%.1f kW", s.kw))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(accent)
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
                .frame(height: chartHeight)
                Text(car.charging == true
                     ? "实时刷新中，每5秒自动记一个采样点。"
                     : demoActive
                     ? "演示数据，随演示电量变化，不是真实充电。"
                     : "非充电时显示上次充电曲线；数据来自车辆上报，仅作参考。")
                    .font(.caption2).foregroundColor(Theme.ink3)
            } else {
                Text(car.charging == true
                     ? "正在记录充电功率，攒够两个点就画曲线。"
                     : "暂无充电曲线。下次充电时打开 App 并刷新车况，会记录功率曲线。")
                    .font(.subheadline).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: chartHeight, alignment: .topLeading)
            }
            chargeDivider(tintAccent)
            // 数据改两列小格（原五整行太高，卡片底部压到导航栏）：
            // 功率/剩余/温度/电流 2×2，附近充电站整行在下（v1.5.95 替换原充电上限行）
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10),
                                GridItem(.flexible(), spacing: 10)], spacing: 8) {
                chargeTile(icon: "bolt", title: demoActive ? "充电功率（演示）"
                           : car.powerEstimated ? "充电功率（估算）" : "充电功率",
                           value: demoActive ? String(format: "%.1f kW", demoKw)
                           : car.effectivePowerKw.map { String(format: "%.1f kW", $0) } ?? "- kW",
                           accent: rowAccent, tint: tintAccent)
                chargeTile(icon: "clock", title: "剩余时间",
                           value: demoActive
                           ? "\(max(1, Int(((100 - displaySoc) * 0.8 / max(demoKw, 1) * 60).rounded()))) 分钟"
                           : car.chargeLeftMin.map { $0 > 0 ? "\(Int($0.rounded())) 分钟" : "-" } ?? "-",
                           accent: rowAccent, tint: tintAccent)
                chargeTile(icon: "thermometer.medium", title: demoActive ? "电池温度（演示）" : "电池温度",  // v1.5.42 演示温度是公式生成的假数据，标题明示演示；非演示取云端上报的电池最低温度字段
                           value: demoActive
                           ? "\(Int((27 + displaySoc * 0.09).rounded()))℃"
                           : car.batteryTemp.map { "\(Int($0.rounded()))℃" } ?? "-",
                           accent: rowAccent, tint: tintAccent)
                chargeTile(icon: "waveform.path", title: "充电电流",
                           value: demoActive ? String(format: "%.1f A", demoKw * 1000 / 750)
                           : car.chargeCurrent.map { String(format: "%.1f A", abs($0)) } ?? "- A",
                           accent: rowAccent, tint: tintAccent)
            }
            chargeDivider(tintAccent)
            nearbyChargingRow(accent: rowAccent)  // v1.5.95 附近充电站替换原充电上限行
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        // v1.2.6 液态玻璃卡：电蓝轻染色（0.20）让整页光柱透进来，
        // 圆角24；不再用 Gemini 深色实卡
        // 未充电卡底无色中性（v1.4.2 Yard 反馈）：浅色未充电时
        // 光帘浅蓝/五段浅绿整卡带色不好看；只有真充电/演示动画
        // 激活时卡底才跟随效果色，未充电只留曲线本身的颜色
        .liquidGlass(cornerRadius: 24,
                     tint: (charging && fxStyle != "curtain")
                         ? defaultAccentColor.opacity(scheme == .dark ? 0.20 : 0.14) : nil)  // v1.5.31 五段卡身染色保持段色不跟重点色  // v1.5.22 Yard 定功率卡像一块玻璃反射底图颜色：光帘不染色，液态玻璃无色透出整页烘图（底白透白、底蓝透蓝）；五段保留段色染色
        // v1.5.41 修演示开关时功率卡重影错位（Yard 实机截图）：
        // 原 .animation(1.4, value: 段色index) 在演示开关电量跳变跨段时
        // 把整卡文字/曲线/数值一起动画化，新旧内容交叉淡入叠在一起。
        // 改去掉整卡动画并关动画事务，卡内数字曲线直接换、无过渡帧；
        // 五段背景自身仍有1.4秒平滑上色，不受影响
        .transaction { $0.animation = nil }
    }
    /// 充电上限小胶囊（v1.5.98 Yard 选 B 款：放电量文字下面、再小一号，只写充电上限不显示百分比，点开再选）：点按弹出
    /// 60%–100%（步进 5%）菜单，选后走 CMD16 P1 真指令；
    /// 回执确认才算成功，失败/无回执由 AppState 回滚并提示。
    private func chargeLimitCapsule(_ car: CarState) -> some View {
        // v1.5.100 修菜单按不动：演示中点选只改本地显示立刻生效，
        // 以前演示也走真指令等回执，settingChargeLimit 长时间 true
        // 把整个菜单禁用变灰，看着像按不动。真车才发 CMD16。
        let demoActive = demo && car.charging != true
        let current = demoActive
            ? (demoChargeLimit ?? car.chargeLimit.map { Int($0.rounded()) })
            : car.chargeLimit.map { Int($0.rounded()) }
        return Menu {
            ForEach(Array(stride(from: 60, through: 100, by: 5)), id: \.self) { pct in
                Button {
                    if demoActive {
                        demoChargeLimit = pct
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        return
                    }
                    guard pct != current, !settingChargeLimit else { return }
                    settingChargeLimit = true
                    Task {
                        _ = await state.operate(.chargeLimit(percent: pct))
                        settingChargeLimit = false
                    }
                } label: {
                    if pct == current {
                        Label("\(pct)%（当前）", systemImage: "checkmark")
                    } else {
                        Text("\(pct)%")
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "battery.100")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(accentColor)
                Text(settingChargeLimit ? "设置中…" : "充电上限")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.ink)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundColor(Theme.ink3)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .contentShape(Capsule())
            .liquidGlass(cornerRadius: 999, interactive: true)
        }
        // v1.5.100 不再整菜单 disabled（选项变灰像按不动），
        // 设置中重复点选由 guard 挡住
    }
    private func chargeDivider(_ accent: Color?) -> some View {
        Rectangle()
            .fill(accent?.opacity(0.28) ?? Theme.stroke)
            .frame(height: 0.5)
            .padding(.leading, 42)
    }
    /// 数据小格：图标+名称小字在上、数值大字在下，浅底圆角，两列排布省高度
    private func chargeTile(icon: String, title: String, value: String,
                            accent: Color? = nil, tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 12, weight: .light))
                    .foregroundColor(accent ?? Theme.ink2)
                Text(title).font(.caption).foregroundColor(Theme.ink3).lineLimit(1)
            }
            Text(value).font(.system(size: 19, weight: .bold)).lineLimit(1)
                .contentTransition(.identity)  // v1.5.41 数值直接换不交叉淡入，防演示开关重影
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 7)
        // 数据小格轻染色保持默认配色（v1.5.31 不跟重点色，
        // 只有图标跟）；减淡不抢字
        .background(RoundedRectangle(cornerRadius: 14)
            .fill((tint ?? Theme.ink).opacity(scheme == .dark ? 0.16 : 0.10)))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .stroke((tint ?? Theme.ink).opacity(0.18), lineWidth: 1))
    }

}


/// 充电页调色盘（v1.5.23 Yard 定）：两个选项分开——
/// 「页面重点色」只管功率曲线和图标（v1.5.31 Yard 定收窄，
/// 进度线/胶囊/卡片/辉光/扫光保持默认），「百分比颜色」只管大电量数字。
/// 每项都是预设色块 + 系统取色器自定义（拖动色盘选色），
/// 选完立即生效并记住，关掉弹窗回页面就是新颜色。
struct ChargePaletteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var accentHex: String
    @Binding var percentHex: String
    // 预设：名称 + hex（电蓝/石墨灰是现行默认的两个色）
    private let presets: [(String, String)] = [
        ("电蓝", "0D8CFF"), ("红", "FF3B30"), ("橙", "FF9500"),
        ("金", "FFCC00"), ("薄荷绿", "1FA87B"), ("青", "00C7BE"),
        ("紫", "AF52DE"), ("粉", "FF2D92"), ("石墨灰", "4D5766"),
        ("白", "FFFFFF"), ("黑", "1C1C1E"),
    ]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    section(title: "页面重点色",
                            note: "只管功率曲线和图标；进度线、选中胶囊、卡片、辉光和光柱扫光保持默认配色。",
                            value: $accentHex, followOption: false)
                    section(title: "百分比颜色",
                            note: "只管左侧大电量数字和它的倒影，单独设置。",
                            value: $percentHex, followOption: true)
                    Text("预设点一下就换；自定义点开取色器，在色盘里拖动选色。深色和浅色都按选的颜色显示，选「默认」恢复原来的配色。")
                        .font(.caption).foregroundColor(Theme.ink3)
                }
                .padding(20)
            }
            .navigationTitle("充电页调色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
    private func section(title: String, note: String,
                         value: Binding<String>, followOption: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            Text(note).font(.caption).foregroundColor(Theme.ink3)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6),
                      spacing: 12) {
                swatch(label: "默认", hex: "", value: value)
                if followOption {
                    swatch(label: "跟重点色", hex: "accent", value: value)
                }
                ForEach(presets, id: \.1) { name, hex in
                    swatch(label: name, hex: hex, value: value)
                }
            }
            ColorPicker("自定义颜色", selection: Binding(
                get: { Color(chargeHex: value.wrappedValue) ?? .blue },
                set: { value.wrappedValue = $0.chargeHexString }),
                supportsOpacity: false)
                .font(.subheadline)
        }
    }
    private func swatch(label: String, hex: String,
                        value: Binding<String>) -> some View {
        let selected = value.wrappedValue == hex
        return Button {
            value.wrappedValue = hex
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(hex.isEmpty ? AnyShapeStyle(Color.gray.opacity(0.25))
                              : hex == "accent"
                                ? AnyShapeStyle(LinearGradient(
                                    colors: [.red, .orange, .yellow,
                                             .green, .blue, .purple],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing))
                                : AnyShapeStyle(Color(chargeHex: hex) ?? .gray))
                        .frame(width: 38, height: 38)
                        .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(hex == "FFFFFF" || hex.isEmpty
                                             ? .black : .white)
                    }
                }
                .overlay(Circle().stroke(selected ? Theme.ink : .clear,
                                         lineWidth: 2).padding(-3))
                Text(label).font(.caption2).foregroundColor(Theme.ink2)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }
}

/// 呼吸绿点：充电中/实时刷新同口径，缩放+透明度循环呼吸
struct PulsingGreenDot: View {
    @State private var on = false
    var body: some View {
        Circle().fill(Theme.mint)
            .frame(width: 8, height: 8)
            .scaleEffect(on ? 1.25 : 0.85)
            .opacity(on ? 1 : 0.55)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    on = true
                }
            }
    }
}

/// 充电页电池图标：外壳+正极头自绘，填充宽度=真实电量百分比。
/// 充电时填充从当前电量往前涨约 18 个百分点（封顶 100%）再退回当前电量，循环往返；
/// 实时刷新拿到新电量后起点自动跟随上移。未充电静止，只显示真实电量不假装在充。
struct ChargeBatteryIcon: View {
    @Environment(\.colorScheme) private var scheme
    var soc: Double
    var charging: Bool

    private var base: Double { min(max(soc, 0), 100) / 100 }
    var body: some View {
        // TimelineView 按时间算填充：涨一截→退回循环，不靠状态动画，
        // 实时刷新电量变化时起点直接跟随，不会把循环动画打断
        TimelineView(.animation(minimumInterval: charging ? 1.0 / 30 : nil)) { ctx in
            let shown: Double = {
                guard charging else { return base }
                let cycle = 2.4  // 一涨一退共 2.4 秒
                let t = ctx.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: cycle) / cycle
                let tri = t < 0.5 ? t * 2 : (1 - t) * 2  // 0→1→0
                let eased = tri * tri * (3 - 2 * tri)    // 平滑两端
                return min(base + 0.18 * eased, 1)
            }()
            HStack(spacing: 1.5) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Theme.ink2, lineWidth: 1.4)
                        .frame(width: 26, height: 14)
                    // 填充色跟随电量五段（与背景/点阵同色），充电时一道
                    // 高光在填充内缓慢扫过表示能量流入；未充电静止灰色
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(charging ? ChargeStage.accentSmooth(soc: soc, scheme: scheme)
                                       : Theme.ink2)
                        .frame(width: max(0, (26 - 4) * shown), height: 14 - 4)
                        .padding(.leading, 2)
                        .overlay(alignment: .leading) {
                            if charging {
                                let sweep = ctx.date.timeIntervalSinceReferenceDate
                                    .truncatingRemainder(dividingBy: 1.8) / 1.8
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color.white.opacity(0.55))
                                    .frame(width: 5, height: 14 - 4)
                                    .blur(radius: 2)
                                    .offset(x: 2 + (26 - 4) * shown * sweep - 2.5)
                                    .mask(RoundedRectangle(cornerRadius: 2.5)
                                        .frame(width: max(0, (26 - 4) * shown),
                                               height: 14 - 4)
                                        .padding(.leading, 2))
                            }
                        }
                    if charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 26, height: 14)
                    }
                }
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Theme.ink2)
                    .frame(width: 2.5, height: 6)
            }
        }
        .accessibilityLabel(charging ? "充电中，电量 \(Int(soc.rounded()))%" : "电量 \(Int(soc.rounded()))%")
    }
}

/// 充电页百分比行右侧车图：充电/已插枪用 Yard 新图（侧面插枪+充电桩，原样等比例），
/// 未插枪用无枪侧面图。车图放大，底部原图地面阴影块用渐变遮罩淡掉，
/// 下方叠翻转倒影（渐隐），不再留一块突兀的影子。
struct ChargeCarAnim: View {
    @Environment(\.colorScheme) private var scheme
    var charging: Bool
    var plugged: Bool
    var soc: Double = 0
    var fxOn: Bool = false       // 真充电或演示
    var fxStyle: String = "curtain" // curtain=竖线光帘 / aurora=五段光影
    var demo: Bool = false
    private var isDots: Bool { false }  // 点阵地面已由竖线光帘替换，不再用 45° 点阵图
    /// 未插枪未演示时 S5/T5 各用自家侧面图（无桩）；插枪/演示各用带桩图
    private var isNewSide: Bool { !plugged && !charging && !demo && !isDots }
    private var isPluggedImg: Bool { !isDots && !isNewSide }
    private var img: UIImage? {
        // T5 同步（Yard 2026-12-20 定）：充电页与 S5 同版式同特效，
        // 只换 T5 自家车图——未插枪用 T5 侧面图，充电/已插枪/演示
        // 用 T5 带桩图；任一图缺失只在 T5 两图间回退，绝不回退 S5 图
        if Prefs.isT5 {
            return isNewSide ? CarSideImage.t5Side
                             : (CarT5Image.side ?? CarSideImage.t5Side)
        }
        // 点阵款用 Yard 新图（左前45°插枪+充电桩，车底阴影已去掉、点阵替代）；
        // 五段光影/未开特效用原来那张侧面插枪图（白色光泽+车底倒影）
        if isDots { return CarChargeImage.dots45 ?? CarChargeImage.plugged ?? CarImages.side }
        return (plugged || charging || demo) ? (CarChargeImage.plugged ?? CarImages.side) : CarImages.side
    }
    /// 两种充电特效统一用斜置车图（v1.4.6 Yard 定）：竖线光帘与
    /// 五段光影右侧车图同一套（S5/T5 各充电/未充电×深浅色），
    /// 五段不再用横置左侧侧面图，两款区别只剩背景与百分比颜色。
    /// 已插枪未充电也用充电图（枪已插上），演示用充电图。
    /// 深色图车头底部白色反光带已清理（见 CarCurtainImages）。
    private var sceneImg: UIImage? {
        if Prefs.isT5 {
            // T5 四图按深浅色×充电状态取图（v1.4.0 Yard 提供），
            // 四图已对齐同一画布，切换不跳；已插枪/演示用充电图
            if fxOn || plugged {
                return scheme == .dark ? CarCurtainImages.t5DarkCharging
                                       : CarCurtainImages.t5LightCharging
            }
            return scheme == .dark ? CarCurtainImages.t5DarkIdle
                                   : CarCurtainImages.t5LightIdle
        }
        if fxOn || plugged {
            return scheme == .dark ? CarCurtainImages.s5DarkCharging
                                   : CarCurtainImages.s5Charging
        }
        return scheme == .dark ? CarCurtainImages.s5DarkIdle
                               : CarCurtainImages.s5Idle
    }
    var body: some View {
        Group {
            if let scene = sceneImg {
                // 透明车图放大到 244×125（原场景图舞台 218×122 里
                // 车只占一部分、偏小，与左侧大字比例不协调）；车尾
                // 靠右、轮底对齐百分比基线（顶距固定）。两张图同一画布同一框，
                // 切换只换图、车身位置大小完全一致
                // 瞬时换图不做交叉淡入（v1.3.9）：两图几何已对齐，
                // 淡入只会让车身在过渡帧里看着一高一矮，且
                // .animation(value:) 给同一次更新注入动画事务、
                // 页眉数字跟着交叉淡入重影
                Image(uiImage: scene).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: 244, height: 125)
            } else if let img {
                // 兜底：斜置车图万一解码失败才走旧透明侧面图，
                // 同一舞台 244×125，胎底落点一致不跳位
                let w: CGFloat = 244  // 与光帘同一舞台宽（v1.4.2 对齐）
                let reflAlpha: Double = Prefs.isT5
                    ? (scheme == .dark ? 0.52 : 0.34) : 0.40
                VStack(spacing: 0) {
                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: w, height: 98, alignment: .bottom)
                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: w, height: 98, alignment: .bottom)
                        .scaleEffect(x: 1, y: -1)
                        .frame(height: 27, alignment: .top)
                        .clipped()
                        .mask(LinearGradient(colors: [.black.opacity(reflAlpha), .clear],
                                             startPoint: .top, endPoint: .bottom))
                        .blur(radius: Prefs.isT5 ? 1.4 : 1)
                }
                .frame(width: w, height: 125, alignment: .top)
            }
        }
        .allowsHitTesting(false)
    }
}

/// 充电电量五段：背景光影与功率图共用同一套分段口径，保证永远同色。
/// 0-20 红·余烬 / 21-40 橙·晨曦 / 41-60 蓝·深海 / 61-80 紫·星云 / 81-100 绿·极光。
/// accent 取各段光幕色（浅色压深保对比），功率图曲线/端点/描边用它。
enum ChargeStage {
    static func index(soc: Double?) -> Int {
        switch soc ?? 100 {
        case ...20: return 0
        case ...40: return 1
        case ...60: return 2
        case ...80: return 3
        default:    return 4
        }
    }
    /// 五段色（浅色压深保对比 / 深色光幕亮色，同一色相）
    private static func pair(_ i: Int) -> ((Double, Double, Double), (Double, Double, Double)) {
        switch i {
        case 0:  return ((0.85, 0.22, 0.12), (1.00, 0.45, 0.25))  // 余烬红
        case 1:  return ((0.90, 0.45, 0.05), (1.00, 0.65, 0.30))  // 晨曦橙
        case 2:  return ((0.05, 0.45, 0.90), (0.35, 0.75, 1.00))  // 深海蓝
        case 3:  return ((0.50, 0.30, 0.90), (0.75, 0.55, 1.00))  // 星云紫
        default: return ((0.10, 0.65, 0.40), (0.30, 1.00, 0.70))  // 极光绿
        }
    }
    static func accent(soc: Double?, scheme: ColorScheme) -> Color {
        // 返回静态 Color，跨段时才能被 animation 平滑插值过渡
        let p = pair(index(soc: soc))
        let c = scheme == .dark ? p.1 : p.0
        return Color(red: c.0, green: c.1, blue: c.2)
    }
    /// 点阵专用：颜色随电量连续过渡，段界（20/40/60/80）前后各 4% 内
    /// 两段色 smoothstep 混合。演示电量爬升跨段时点阵与整页背景同色，
    /// 不会出现蓝点阵配橙色整页的打架（背景是 1.4 秒动画、点阵原是硬切）。
    static func accentSmooth(soc: Double?, scheme: ColorScheme) -> Color {
        let v = soc ?? 100
        func rgb(_ i: Int) -> (Double, Double, Double) {
            let p = pair(i); return scheme == .dark ? p.1 : p.0
        }
        for (bound, lo, hi) in [(20.0, 0, 1), (40.0, 1, 2), (60.0, 2, 3), (80.0, 3, 4)]
        where v > bound - 4 && v < bound + 4 {
            let u = (v - (bound - 4)) / 8
            let t = u * u * (3 - 2 * u)
            let a = rgb(lo), b = rgb(hi)
            return Color(red: a.0 + (b.0 - a.0) * t,
                         green: a.1 + (b.1 - a.1) * t,
                         blue: a.2 + (b.2 - a.2) * t)
        }
        return accent(soc: soc, scheme: scheme)
    }
}

/// 竖线光帘（默认充电特效，v1.5.13 Yard 提供整页背景图）：
/// 深色深蓝台面、浅色白台面两张图整页铺满（CurtainBgImages），
/// 图内已有竖线光柱与台面，不再代码逐列画光柱。
/// 车坐台面对齐（v1.5.15 Yard 反馈车没正好在台上）：上一版
/// 轮底量错（308pt 是内容区相对值），实机截图量轮底约
/// 338-343pt（近侧轮 337、远侧后轮 343），而背景台面前缘
/// 只到约 308pt，车等于飘在台面前方。改法：按背景图几何
/// 反算偏移——原图 672×1455、台面前缘在原图 y≈545，缩放
/// 倍率由铺满尺寸决定，偏移 = 342 - 545×倍率（再扣居中
/// 裁切量），台面前缘精确落到轮底线 342pt，轮胎压在台面
/// 前缘内侧；车图/百分比位置高度不变。充电/演示时图上叠
/// 光柱扫光（v1.5.28 Yard 定，取代 v1.5.27 水波浪），
/// 未充电静止不重绘省电。
struct ChargeCurtainBg: View {
    @Environment(\.colorScheme) private var scheme
    var soc: Double?
    var active: Bool = true  // 充电/演示光柱扫光动画；未充电静止
    var bakedCharging: Bool = false  // 烘图取充电图（真充电/演示/已插枪）还是未充电图（S5/T5 同口径）
    var accentOverride: Color? = nil  // v1.5.31 光柱扫光不跟重点色，恒默认电蓝（保留参数未用）
    /// 强调色电蓝（特效选中胶囊/功率卡同色）
    static func accent(scheme: ColorScheme) -> Color {
        // v1.5.22 Yard 定浅色蓝色主题不好看：浅色曲线/文字强调改石墨灰，深色保留电蓝
        scheme == .dark ? Color(red: 0.22, green: 0.68, blue: 1.0)
                        : Color(red: 0.30, green: 0.34, blue: 0.40)
    }
    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 底色与背景图顶部同色：小屏按公式下移时顶部不露白边
                (scheme == .dark
                    ? Color(red: 1/255, green: 3/255, blue: 15/255)
                    : Color(red: 169/255, green: 186/255, blue: 202/255))
                if let baked = bakedCharging
                    ? (scheme == .dark
                        ? (Prefs.isT5 ? CurtainBakedImages.t5DarkCharging
                                      : CurtainBakedImages.darkCharging)
                        : (Prefs.isT5 ? CurtainBakedImages.t5LightCharging
                                      : CurtainBakedImages.lightCharging))
                    : (scheme == .dark
                        ? (Prefs.isT5 ? CurtainBakedImages.t5DarkIdle
                                      : CurtainBakedImages.darkIdle)
                        : (Prefs.isT5 ? CurtainBakedImages.t5LightIdle
                                      : CurtainBakedImages.lightIdle)) {
                    // v1.5.16 S5 / v1.5.33 T5 烘图整页铺满：原图 1344×2910 与屏
                    // 同宽高比，aspectFill 不裁切；整体下移 24pt，
                    // 轮底落到百分比底线、车顶近百分比顶。
                    // v1.5.18 Yard 定背景必须整屏铺满不留空白：
                    // 下移后顶部原先露 24pt 纯色底色，看着像空白
                    // 带。改法：上方再叠一份同图上下镜像延展，
                    // 其下缘正好接主图上缘（镜像接缝无痕，竖线
                    // 光柱上下翻转不变样），顶部 24pt 也全是背景
                    // 图；车与百分比位置一分不动，底部主图已超
                    // 出屏底不露边。任意屏高镜像份都盖满顶部。
                    ZStack {
                        Image(uiImage: baked)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width,
                                   height: geo.size.height)
                            .clipped()
                            .scaleEffect(x: 1, y: -1)
                            .offset(y: 24 - geo.size.height)
                        Image(uiImage: baked)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width,
                                   height: geo.size.height)
                            .clipped()
                            .offset(y: 24)
                    }
                } else if let img = scheme == .dark ? CurtainBgImages.dark
                                             : CurtainBgImages.light {
                    // 台面前缘对齐轮底线 342pt（v1.5.15）：
                    // 框高加 80pt 保证缩放后底部不露边，倍率与
                    // 居中裁切量都算进去，偏移反算出台面前缘落点
                    let frameH = geo.size.height + 80
                    let scale = max(geo.size.width / 672, frameH / 1455)
                    let centerCrop = (frameH - 1455 * scale) / 2
                    let offY = 342 - 545 * scale - centerCrop
                    // v1.5.18 同口径整屏铺满：小屏上 offY 为正时
                    // 顶部会露纯色空白带，上下各叠一份镜像延展
                    // 接住主图上下缘，任意屏高都不留空白区域
                    ZStack {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: frameH)
                            .clipped()
                            .scaleEffect(x: 1, y: -1)
                            .offset(y: offY - frameH)
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: frameH)
                            .clipped()
                            .offset(y: offY)
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: frameH)
                            .clipped()
                            .scaleEffect(x: 1, y: -1)
                            .offset(y: offY + frameH)
                    }
                } else {
                    (scheme == .dark
                        ? Color(red: 0x07/255, green: 0x0d/255, blue: 0x16/255)
                        : Color(red: 0xf4/255, green: 0xf7/255, blue: 0xfb/255))
                }
                if active {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                        Canvas { gc, size in
                            let t = ctx.date.timeIntervalSinceReferenceDate
                            let core = accentOverride ?? (scheme == .dark
                                ? Color(red: 64/255, green: 178/255, blue: 1.0)
                                : Color(red: 34/255, green: 158/255, blue: 1.0))
                            // v1.5.28 Yard 定：不要水波浪涟漪，改光柱扫光——
                            // 一束光从左往右依次扫过背景图的光柱，扫到哪根
                            // 哪根亮起来。关键是正好对准背景上的光柱线条：
                            // 实测烘图光柱网格（393pt 宽参考系）间距约
                            // 9.66pt、首根 x≈3.8，左短右高（柱顶 y 随 x
                            // 从约 254 升到约 113），柱底到地面线 y≈308。
                            // 按烘图/台面图实际铺满几何（缩放+居中裁切+
                            // 下移 24pt）把参考坐标映射到屏幕，任意屏宽
                            // 光线都压在图内光柱上，不另画一排错位竖线。
                            let w = size.width, h = size.height
                            // v1.5.33 两车型都是烘图，扫光几何同口径
                            let sc = max(w / 1344, h / 2910)
                            let dispW = 1344 * sc, dispH = 2910 * sc
                            let ox = (w - dispW) / 2
                            let oy = 24 + (h - dispH) / 2
                            // v1.5.29 Yard 反馈：扫光太快、且扫到车子
                            // 处直接压在车身上很难看，要慢下来带呼吸感。
                            // 扫光位置：约 7.2 秒从左扫到右（旧 3.6 秒
                            // 的一半速度），首尾留白让光束完整进出画面，
                            // 高斯衰减决定每根柱亮度，光束放宽（sigma
                            // 0.085→0.11）让相邻光柱过渡更柔；整体亮度
                            // 再乘一层约 4.5 秒周期的呼吸包络（0.55↔1），
                            // 光束明暗起伏像在呼吸，而不是匀速硬扫。
                            let phase = (t / 7.2).truncatingRemainder(dividingBy: 1)
                            let sweepFx = -0.18 + 1.36 * phase
                            let sigma = 0.11
                            let breath = 0.775 + 0.225 * sin(t * 2 * .pi / 4.5)
                            for n in 0..<42 {
                                let xRef = 3.8 + 9.66 * Double(n)
                                let fx = xRef / 393
                                let d = (fx - sweepFx) / sigma
                                let b = exp(-d * d)
                                if b < 0.012 { continue }
                                let x = ox + fx * dispW
                                if x < -10 || x > w + 10 { continue }
                                let topRef = max(100.0, 262 - 0.383 * xRef)
                                // v1.5.29 不压车：S5 车模烘在背景图里，
                                // 扫光画在图上层，旧版光柱整根画到地面线
                                // 直接压在车身上。改法：按烘图实测车身
                                // 轮廓（393 参考系：车头 x≈168、机盖升到
                                // 风挡、车顶 y≈226、车尾 x≈378）逐根算
                                // 轮廓高度，光柱只画到轮廓上方 3pt 为止，
                                // 像光在车后背景里扫、被车身挡住；车外
                                // 区域仍画到地面线。v1.5.33 T5 同为
                                // 烘图，按 T5 车身轮廓（车顶略低）同裁。
                                var botRef = 308.0
                                // v1.5.30 Yard 反馈：不压车了，但扫到
                                // 左侧电量百分比时光线从数字上划过、
                                // 像少了一道，要让过去。改法同不压车：
                                // 按百分比轮廓逐根裁剪——393 参考系
                                // 数字区 x≈0-102 字顶 y≈242、百分号
                                // 半高 x≈110-145 字顶 y≈275（字底同
                                // 地面线 308），光柱只画到轮廓上方
                                // 3pt，像光在数字后背景里扫、被数字
                                // 挡住；倒影在地面线以下、光柱本就
                                // 到地面线为止，不受影响。百分比位置
                                // 两车型相同，S5/T5 都裁。
                                // v1.5.41 字体缩小后轮廓同步：数字字顶248、百分号字顶278
                                // v1.5.44 百分比右移30、百分号右缘约160，
                                // 轮廓同步右移；100% 数字往左展开左缘约3
                                let pctLeft = 38.0 - Double(max(intText(soc).count - 2, 0)) * 42
                                let pctContour: [(Double, Double)] = [
                                    (pctLeft, 248), (122, 248), (130, 278),
                                    (162, 278), (168, 308)]
                                if xRef > pctLeft - 6 && xRef < 168 {
                                    for i in 1..<pctContour.count
                                    where xRef <= pctContour[i].0 {
                                        let (x0p, y0p) = pctContour[i - 1]
                                        let (x1p, y1p) = pctContour[i]
                                        let u = (xRef - x0p) / (x1p - x0p)
                                        botRef = min(botRef, y0p + u * (y1p - y0p) - 3)
                                        break
                                    }
                                }
                                do {
                                    let contour: [(Double, Double)] = Prefs.isT5
                                        ? [(150, 308), (168, 278), (195, 266),
                                           (220, 248), (245, 240), (300, 240),
                                           (330, 250), (355, 262), (378, 272),
                                           (384, 308)]
                                        : [(150, 308), (168, 272), (195, 258),
                                           (220, 236), (245, 226), (300, 226),
                                           (330, 238), (355, 252), (378, 264),
                                           (384, 308)]
                                    if xRef > contour[0].0 && xRef < 384 {
                                        for i in 1..<contour.count
                                        where xRef <= contour[i].0 {
                                            let (x0c, y0c) = contour[i - 1]
                                            let (x1c, y1c) = contour[i]
                                            let u = (xRef - x0c) / (x1c - x0c)
                                            botRef = min(botRef, y0c + u * (y1c - y0c) - 3)
                                            break
                                        }
                                    }
                                }
                                if botRef <= topRef + 6 { continue }
                                let y0 = oy + (topRef / 852) * dispH
                                let y1 = oy + (botRef / 852) * dispH
                                var path = Path()
                                path.move(to: CGPoint(x: x, y: y0))
                                path.addLine(to: CGPoint(x: x, y: y1))
                                let glowA = (scheme == .dark ? 0.38 : 0.24) * b * breath
                                let coreA = (scheme == .dark ? 0.92 : 0.62) * b * breath
                                // 纵向渐变：柱顶柱底淡出，中段最亮，
                                // 贴合图内光柱本身的明暗走向
                                gc.stroke(path, with: .linearGradient(
                                    Gradient(colors: [
                                        core.opacity(0), core.opacity(glowA),
                                        core.opacity(glowA * 0.85), core.opacity(0)]),
                                    startPoint: CGPoint(x: x, y: y0),
                                    endPoint: CGPoint(x: x, y: y1)),
                                    style: StrokeStyle(lineWidth: 8, lineCap: .round))
                                gc.stroke(path, with: .linearGradient(
                                    Gradient(colors: [
                                        core.opacity(0), core.opacity(coreA),
                                        core.opacity(coreA * 0.85), core.opacity(0)]),
                                    startPoint: CGPoint(x: x, y: y0),
                                    endPoint: CGPoint(x: x, y: y1)),
                                    style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                            }
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .allowsHitTesting(false)
    }
}

/// 充电时整页背景光影，按电量分段换风格与颜色（与主页电量分段色同口径）：
/// 0-20 红·余烬（深红底+上升火星）/ 21-40 橙·晨曦（暖橙横带）/
/// 41-60 蓝·深海（蓝青斜带）/ 61-80 紫·星云（紫幕+星点）/
/// 81-100 绿·极光（现行青绿极光幕帘）。跨段时颜色平滑过渡；
/// 浅色只加同色淡光晕。未充电不显示（ChargePage 控制），布局/功率图不变。
struct ChargeBgLight: View {
    @Environment(\.colorScheme) private var scheme
    @State private var drift = false
    var soc: Double?
    /// v1.5.32 是否充电/演示激活：未激活时静态中性背景
    /// （浅色浅灰白、深色黑灰，只保留光带/细纹/星点样式，
    /// 不带红橙等段色）；激活后同一背景上色并开始漂移，
    /// 避免纯色背景突然跳到有色动画背景。3D 页默认激活不变。
    var active: Bool = true

    /// 分段调色板：底色渐变 / 四层光带色 / 光幕细纹色 / 带倾角 / 漂移周期 / 点缀元素
    private struct Palette {
        var base: [Color]
        var bands: [Color]
        var curtain: Color
        var angle: Double
        var duration: Double
        var sparkle: Bool   // 余烬火星 / 星云星点
    }
    private var stage: Int { ChargeStage.index(soc: soc) }
    private var palette: Palette {
        if !active {
            // 静态中性版：样式（光带倾角/细纹/星点）保留，
            // 颜色只用灰阶——浅色浅灰白、深色黑灰，不带段色
            if scheme == .dark {
                return Palette(
                    base: [Color(red: 0.10, green: 0.10, blue: 0.11),
                           Color(red: 0.05, green: 0.05, blue: 0.06), .black],
                    bands: [Color(red: 0.55, green: 0.56, blue: 0.58),
                            Color(red: 0.42, green: 0.43, blue: 0.45),
                            Color(red: 0.62, green: 0.63, blue: 0.65),
                            Color(red: 0.48, green: 0.49, blue: 0.51)],
                    curtain: Color(red: 0.75, green: 0.76, blue: 0.78),
                    angle: -20, duration: 10, sparkle: true)
            }
            return Palette(
                base: [Color(red: 0.98, green: 0.98, blue: 0.99),
                       Color(red: 0.93, green: 0.94, blue: 0.95),
                       Color(red: 0.96, green: 0.96, blue: 0.97)],
                bands: [Color(red: 0.78, green: 0.80, blue: 0.83),
                        Color(red: 0.68, green: 0.70, blue: 0.73),
                        Color(red: 0.84, green: 0.85, blue: 0.87),
                        Color(red: 0.73, green: 0.75, blue: 0.78)],
                curtain: Color(red: 0.60, green: 0.62, blue: 0.65),
                angle: -20, duration: 10, sparkle: true)
        }
        switch stage {
        case 0:  // 余烬红
            return Palette(
                base: [Color(red: 0.20, green: 0.04, blue: 0.03),
                       Color(red: 0.10, green: 0.02, blue: 0.02), .black],
                bands: [Color(red: 0.95, green: 0.30, blue: 0.15),
                        Color(red: 0.90, green: 0.45, blue: 0.10),
                        Color(red: 0.75, green: 0.15, blue: 0.20),
                        Color(red: 0.95, green: 0.55, blue: 0.20)],
                curtain: Color(red: 1.0, green: 0.45, blue: 0.25),
                angle: -12, duration: 12, sparkle: true)
        case 1:  // 晨曦橙
            return Palette(
                base: [Color(red: 0.20, green: 0.10, blue: 0.02),
                       Color(red: 0.10, green: 0.05, blue: 0.02), .black],
                bands: [Color(red: 0.98, green: 0.60, blue: 0.15),
                        Color(red: 0.95, green: 0.45, blue: 0.20),
                        Color(red: 0.90, green: 0.70, blue: 0.25),
                        Color(red: 0.85, green: 0.35, blue: 0.30)],
                curtain: Color(red: 1.0, green: 0.65, blue: 0.30),
                angle: -8, duration: 11, sparkle: false)
        case 2:  // 深海蓝
            return Palette(
                base: [Color(red: 0.02, green: 0.10, blue: 0.22),
                       Color(red: 0.01, green: 0.05, blue: 0.12), .black],
                bands: [Color(red: 0.15, green: 0.55, blue: 0.95),
                        Color(red: 0.10, green: 0.75, blue: 0.85),
                        Color(red: 0.20, green: 0.40, blue: 0.90),
                        Color(red: 0.15, green: 0.65, blue: 0.75)],
                curtain: Color(red: 0.35, green: 0.75, blue: 1.0),
                angle: -30, duration: 10, sparkle: false)
        case 3:  // 星云紫
            return Palette(
                base: [Color(red: 0.13, green: 0.05, blue: 0.22),
                       Color(red: 0.06, green: 0.03, blue: 0.12), .black],
                bands: [Color(red: 0.60, green: 0.35, blue: 0.95),
                        Color(red: 0.80, green: 0.30, blue: 0.85),
                        Color(red: 0.35, green: 0.30, blue: 0.90),
                        Color(red: 0.70, green: 0.45, blue: 0.95)],
                curtain: Color(red: 0.75, green: 0.55, blue: 1.0),
                angle: -20, duration: 9, sparkle: true)
        default: // 极光绿（现行版）
            return Palette(
                base: [Color(red: 0.02, green: 0.16, blue: 0.18),
                       Color(red: 0.01, green: 0.07, blue: 0.10), .black],
                bands: [Color(red: 0.15, green: 0.95, blue: 0.55),
                        Color(red: 0.10, green: 0.75, blue: 0.85),
                        Color(red: 0.20, green: 0.45, blue: 0.95),
                        Theme.mint],
                curtain: Color(red: 0.3, green: 1.0, blue: 0.7),
                angle: -24, duration: 9, sparkle: false)
        }
    }

    var body: some View {
        let pal = palette
        // 光带椭圆宽 520–620pt，若不约束会把父 ZStack 撑宽于屏，
        // 连带 3D 页底部面板横向溢出。用 GeometryReader 把本层
        // 锁死在父视图给的尺寸内，光带只在层内裁剪。
        GeometryReader { geo in
        ZStack {
            // 深空底（浅色保持纯白，只透淡色光晕）
            if scheme == .dark {
                // 底色不再渐到纯黑：底部导航区保留段色（Yard 反馈动画没覆盖到底）
                LinearGradient(colors: [pal.base[0], pal.base[1], pal.base[1]],
                               startPoint: .top, endPoint: .bottom)
            } else {
                // 浅色融合底：纯白向段色淡染渐变，光带融进底色不贴片
                LinearGradient(colors: active
                                    ? [Theme.bg, pal.curtain.opacity(0.12),
                                       pal.bands[1].opacity(0.07), pal.curtain.opacity(0.10)]
                                    : [pal.base[0], pal.base[1], pal.base[2]],
                               startPoint: .top, endPoint: .bottom)
            }
            // 光带：长椭圆斜铺，缓慢漂移+呼吸；倾角/周期随分段变
            auroraBand(pal.bands[0], width: 560, height: 190, angle: pal.angle,
                       x: drift ? -40 : -130, y: drift ? -300 : -370,
                       opacity: scheme == .dark ? 0.42 : 0.14)
            auroraBand(pal.bands[1], width: 620, height: 220, angle: pal.angle + 6,
                       x: drift ? 90 : 10, y: drift ? -170 : -240,
                       opacity: scheme == .dark ? 0.34 : 0.11)
            auroraBand(pal.bands[2], width: 540, height: 200, angle: pal.angle - 4,
                       x: drift ? -90 : -10, y: drift ? 40 : -30,
                       opacity: scheme == .dark ? 0.26 : 0.08)
            auroraBand(pal.bands[3], width: 520, height: 170, angle: pal.angle + 4,
                       x: drift ? 60 : -50, y: drift ? 380 : 320,
                       opacity: scheme == .dark ? 0.20 : 0.07)
            // 底部光带：覆盖卡片下沿到导航区，整页都有色
            auroraBand(pal.bands[1], width: 580, height: 200, angle: pal.angle - 6,
                       x: drift ? -70 : 40, y: drift ? 520 : 460,
                       opacity: scheme == .dark ? 0.22 : 0.08)
            // 光幕细纹：竖向半透明光柱组，缓慢横移
            HStack(spacing: 26) {
                ForEach(0..<9, id: \.self) { i in
                    LinearGradient(colors: [.clear,
                                            pal.curtain
                                                .opacity(scheme == .dark ? (i % 2 == 0 ? 0.16 : 0.08) : 0.04),
                                            .clear],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(width: i % 2 == 0 ? 34 : 18, height: geo.size.height * 1.5)
                }
            }
            .rotationEffect(.degrees(14))
            .offset(x: drift ? 46 : -46, y: -40)
            .blur(radius: 16)
            // 点缀：余烬火星上升 / 星云星点闪烁（位置由序号确定，不随机跳）
            if pal.sparkle && (scheme == .dark || !active) {
                ForEach(0..<26, id: \.self) { i in
                    Circle()
                        .fill(pal.curtain.opacity(scheme == .dark ? 0.55 : 0.35))
                        .frame(width: i % 3 == 0 ? 3.5 : 2, height: i % 3 == 0 ? 3.5 : 2)
                        .offset(x: CGFloat((i * 67) % 340) - 170,
                                y: CGFloat((i * 113) % 920) - 460
                                   + (stage == 0 ? (drift ? -46 : 46) : 0))
                        .opacity(i % 2 == 0 ? (drift ? 0.25 : 0.8) : (drift ? 0.8 : 0.25))
                }
            }
        }
        .frame(width: geo.size.width, height: geo.size.height)
        .clipped()
        // 跨电量段时整套颜色平滑过渡，不硬切
        .animation(.easeInOut(duration: 1.4), value: stage)
        // v1.5.32 静态↔激活颜色平滑过渡，背景样式不动不跳变
        .animation(.easeInOut(duration: 1.4), value: active)
        .onAppear { if active { startDrift() } }
        .onChange(of: active) { on in
            if on { startDrift() }
            else { withAnimation(.easeInOut(duration: 1.4)) { drift = false } }
        }
        }
    }
    private func startDrift() {
        withAnimation(.easeInOut(duration: palette.duration)
                        .repeatForever(autoreverses: true)) {
            drift = true
        }
    }
    private func auroraBand(_ color: Color, width: CGFloat, height: CGFloat,
                            angle: Double, x: CGFloat, y: CGFloat,
                            opacity: Double) -> some View {
        Ellipse()
            .fill(LinearGradient(colors: [color.opacity(0), color.opacity(opacity),
                                          color.opacity(opacity * 0.55), color.opacity(0)],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(width: width, height: height)
            .rotationEffect(.degrees(angle))
            .blur(radius: 42)
            .offset(x: x, y: y)
    }
}

/// 车辆页「充电曲线」二级页（复用充电页内容）
struct ChargeDetailPage: View {
    @EnvironmentObject var state: AppState
    @State private var chargeDemo = false
    @State private var fxStyle: String = Prefs.chargeFxStyle
    @State private var demoSoc: Double = 10
    @State private var accentHex: String = Prefs.chargeAccentHex
    @State private var percentHex: String = Prefs.chargePercentHex
    var body: some View {
        DetailPage(title: "充电曲线") {
            if let car = state.car {
                ChargeContentView(car: car, demo: $chargeDemo, fxStyle: $fxStyle, demoSoc: $demoSoc,
                                  accentHex: $accentHex, percentHex: $percentHex)
            } else {
                Text("暂无数据，返回车辆页下拉刷新。").foregroundColor(Theme.ink3)
            }
        }
    }
}

/// 空调气流带：三条正弦柔光带横向流动（Canvas+TimelineView），
/// 只在空调真开时显示，低透明度不抢数字。
struct AcAirflow: View {
    var color: Color
    var bands: Int = 3
    var opacityScale: Double = 1
    var lineBase: Double = 7
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            Canvas { gc, size in
                let t = ctx.date.timeIntervalSinceReferenceDate
                for i in 0..<bands {
                    let baseY = bands <= 3
                        ? size.height * (0.28 + 0.22 * Double(i))
                        : size.height * (0.12 + 0.76 * Double(i) / Double(bands - 1))
                    let amp = 5.0 + 2.0 * Double(i % 3)
                    let speed = 1.6 + 0.5 * Double(i)
                    var path = Path()
                    let steps = 40
                    for k in 0...steps {
                        let u = Double(k) / Double(steps)
                        let x = size.width * u
                        let y = baseY + amp * sin(u * 5.2 - t * speed
                                                  + Double(i) * 1.7)
                        if k == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    // 两端渐隐：用水平渐变描边
                    gc.stroke(path,
                              with: .linearGradient(
                                Gradient(colors: [.clear,
                                                  color.opacity((0.30 - 0.05 * Double(i % 3)) * opacityScale),
                                                  .clear]),
                                startPoint: .zero,
                                endPoint: CGPoint(x: size.width, y: 0)),
                              style: StrokeStyle(lineWidth: lineBase - Double(i % 3),
                                                 lineCap: .round))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// 空调整页背景动画：空调真开时整页气流——同色柔光晕缓慢漂移+
/// 五条细气流带横贯全页流动，颜色随设定温度（制冷蓝/适中薄荷/制热暖杏），低饱和低透明不糊成棕色，
/// 与温度数字后的小气流带同色同源。只认云端回读的空调开关：
/// 关空调整页恢复纯白/纯黑底，不冒充状态；低透明度不抢数字、不挡点按。
struct AcPageBg: View {
    @Environment(\.colorScheme) private var scheme
    @State private var drift = false
    var color: Color
    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 底：深色近黑染同色、浅色纯白向同色淡染
                if scheme == .dark {
                    LinearGradient(colors: [color.opacity(0.07), .black, .black],
                                   startPoint: .top, endPoint: .bottom)
                } else {
                    LinearGradient(colors: [Theme.bg, color.opacity(0.06), Theme.bg],
                                   startPoint: .top, endPoint: .bottom)
                }
                // 柔光晕：大椭圆模糊缓慢漂移（锁在层内裁剪，不撑宽页面）
                Ellipse().fill(color.opacity(scheme == .dark ? 0.13 : 0.09))
                    .frame(width: 520, height: 240).blur(radius: 60)
                    .offset(x: drift ? -50 : -140, y: drift ? -260 : -330)
                Ellipse().fill(color.opacity(scheme == .dark ? 0.10 : 0.07))
                    .frame(width: 560, height: 260).blur(radius: 64)
                    .offset(x: drift ? 110 : 20, y: drift ? 60 : -20)
                Ellipse().fill(color.opacity(scheme == .dark ? 0.08 : 0.06))
                    .frame(width: 520, height: 240).blur(radius: 60)
                    .offset(x: drift ? -70 : 30, y: drift ? 340 : 280)
                // 整页气流带：横贯全屏六条，缓慢流动
                AcAirflow(color: color, bands: 5,
                          opacityScale: scheme == .dark ? 0.45 : 0.35,
                          lineBase: 18)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .onAppear {
                withAnimation(.easeInOut(duration: 9)
                                .repeatForever(autoreverses: true)) {
                    drift = true
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// 空调出风三模式（Yard 定版，照 ac-wind-modes 预览）：
/// 判定用设定温度（S48）与车内温度作差——设定≤车内-1 制冷、
/// 设定≥车内+1 制热、中间通风；车内温度缺失回退 22/27 阈值。
/// 不用未核实的模式 S 码猜。分色：制冷蓝、制热橙、
/// 通风浅色灰蓝/深色白；状态文案与整页光晕同步同一判定。
enum AcWindMode {
    case cooling, heating, vent
    var label: String {
        switch self {
        case .cooling: return "制冷运行中"
        case .heating: return "制热运行中"
        case .vent: return "通风运行中"
        }
    }
    func color(dark: Bool) -> Color {
        switch (self, dark) {
        case (.cooling, false): return Color(red: 0.14, green: 0.51, blue: 1.0)
        case (.cooling, true): return Color(red: 0.35, green: 0.71, blue: 1.0)
        case (.heating, false): return Color(red: 1.0, green: 0.43, blue: 0.12)
        case (.heating, true): return Color(red: 1.0, green: 0.59, blue: 0.27)
        case (.vent, false): return Color(red: 0.47, green: 0.59, blue: 0.69)
        case (.vent, true): return Color.white
        }
    }
}

/// 座舱气流楔形扇形雾气（抖音教程定版）：出风口窄、末端宽的
/// 半透明扇形雾带，中心稍亮带丝带状条纹，边缘羽化；动画是气流
/// 在固定范围内原地丝带摆动+翻涌循环，不变长。颜色按三模式
/// 分色（制冷蓝/制热橙/通风中性），透明度低不像毒气。
/// 只在空调真开时由调用方显示。
struct CabinAirflow: View {
    var mode: AcWindMode
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            Canvas { gc, size in
                let t = ctx.date.timeIntervalSinceReferenceDate
                let color = mode.color(dark: scheme == .dark)
                let vents = [(0.295, 0.334, 0.376, 0.500), (0.718, 0.334, 0.631, 0.500)]
                for (vi, v) in vents.enumerated() {
                    let apex = CGPoint(x: size.width * v.0, y: size.height * v.1)
                    let endC = CGPoint(x: size.width * v.2, y: size.height * v.3)
                    let dir: CGFloat = vi == 0 ? -1 : 1
                    // 楔形雾带本体：多层扇形叠加，边缘羽化靠整层模糊
                    for layer in 0..<3 {
                        let spread = CGFloat(0.16 + 0.10 * Double(layer)) * size.width
                        var wedge = Path()
                        wedge.move(to: apex)
                        wedge.addQuadCurve(
                            to: CGPoint(x: endC.x + spread, y: endC.y),
                            control: CGPoint(x: (apex.x + endC.x) / 2 + spread * 0.55,
                                             y: (apex.y + endC.y) / 2))
                        wedge.addQuadCurve(
                            to: CGPoint(x: endC.x - spread, y: endC.y),
                            control: CGPoint(x: endC.x, y: endC.y + size.height * 0.035))
                        wedge.addQuadCurve(
                            to: apex,
                            control: CGPoint(x: (apex.x + endC.x) / 2 - spread * 0.55,
                                             y: (apex.y + endC.y) / 2))
                        let alpha = (scheme == .dark ? (mode == .vent ? 0.08 : 0.10) : 0.11)
                            * (1 - Double(layer) * 0.22)
                        gc.fill(wedge, with: .linearGradient(
                            Gradient(colors: [color.opacity(alpha * 1.6),
                                              color.opacity(alpha),
                                              .clear]),
                            startPoint: apex, endPoint: endC))
                    }
                    // 内部丝带条纹：固定范围原地摆动+翻涌，不变长
                    for stripe in 0..<5 {
                        let frac = Double(stripe) / 4 - 0.5   // -0.5...0.5
                        var path = Path()
                        let steps = 26
                        for k in 0...steps {
                            let u = Double(k) / Double(steps)
                            let cx = apex.x + (endC.x - apex.x) * u
                            let cy = apex.y + (endC.y - apex.y) * u
                            let halfW = (0.015 + 0.20 * u) * size.width
                            let phase: Double = u * 6.0 - t * 1.7
                                + Double(stripe) * 1.25 + Double(vi) * 2.0
                            let sway: Double = 4.5 * sin(phase) * sin(.pi * u)
                            let churnPhase: Double = u * 11.0 + t * 2.3
                                + Double(stripe) * 2.1
                            let churn: Double = 2.2 * sin(churnPhase) * u
                            let x = cx + CGFloat(frac) * halfW
                                + dir * CGFloat(sway + churn) * 0.4
                                + CGFloat(sway)
                            if k == 0 { path.move(to: CGPoint(x: x, y: cy)) }
                            else { path.addLine(to: CGPoint(x: x, y: cy)) }
                        }
                        let centerBoost = 1 - abs(frac) * 1.1
                        let alpha = (scheme == .dark ? (mode == .vent ? 0.20 : 0.24) : 0.28) * centerBoost
                        gc.stroke(path, with: .linearGradient(
                            Gradient(colors: [.clear, color.opacity(alpha), .clear]),
                            startPoint: apex, endPoint: endC),
                            style: StrokeStyle(lineWidth: 5.5 - abs(frac) * 4,
                                               lineCap: .round))
                    }
                }
            }
        }
        .blur(radius: 4)
        .blendMode(scheme == .dark ? .plusLighter : .normal)
        .allowsHitTesting(false)
    }
}

/// 座椅加热/通风：柔和光晕收小贴座椅内（Yard 否掉描边框+波浪线/圆点），
/// 加热暖橙呼吸、通风冰蓝+极淡凉意上流，无硬边框线点。
struct SeatFx: View {
    var heat: Int
    var vent: Int
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let breathe = 0.90 + 0.10 * sin(t * 2 * .pi / 3)
            ZStack {
                if heat > 0 {
                    // 浅色高饱和加深看得清，深色刚好不过亮
                    let c = scheme == .dark
                        ? Color(red: 1, green: 0.43, blue: 0.13)
                        : Color(red: 1, green: 0.28, blue: 0)
                    let peak = scheme == .dark
                        ? 0.28 + 0.16 * Double(heat)
                        : 0.48 + 0.17 * Double(heat)
                    Ellipse().fill(RadialGradient(
                        colors: [c.opacity(peak * breathe),
                                 c.opacity((scheme == .dark ? 0.10 : 0.22) * breathe), .clear],
                        center: .center, startRadius: 2, endRadius: 16))
                        .blur(radius: 6)
                }
                if vent > 0 {
                    let c = scheme == .dark
                        ? Color(red: 0.31, green: 0.73, blue: 1)
                        : Color(red: 0, green: 0.43, blue: 1)
                    let peak = scheme == .dark
                        ? 0.24 + 0.14 * Double(vent)
                        : 0.46 + 0.17 * Double(vent)
                    Ellipse().fill(RadialGradient(
                        colors: [c.opacity(peak * breathe),
                                 c.opacity((scheme == .dark ? 0.09 : 0.20) * breathe), .clear],
                        center: .center, startRadius: 2, endRadius: 16))
                        .blur(radius: 6)
                    // 极淡凉意光带向上流动
                    ForEach(0..<3, id: \.self) { i in
                        let phase = (t / 3.0 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                        Ellipse().fill(c.opacity(0.16 * (1 - phase) * Double(vent) / 3))
                            .frame(width: 22, height: 10).blur(radius: 6)
                            .offset(y: 16 - 32 * phase)
                    }
                }
            }
        }
        .blendMode(scheme == .dark ? .screen : .normal)
        .allowsHitTesting(false)
    }
}

// MARK: - 空调页
// 重构：去顶部车模图，只剩「温度」+「方向盘与座椅」两张融合卡；
// 档位行压成单行，横滑（横向占优）才调档，竖滑页面 / 点按都不触发，防误触。

struct AcCabinPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @State private var seatSide = 1
    @State private var tempDragBase = 24
    @State private var wheelPos: Double = -1  // 滚轮连续位置（-1=跟随设定温度）
    @State private var wheelHapticTemp = -1   // 上次哒哒震动的整数度
    @State private var wheelDragging = false
    @State private var liveTask: Task<Void, Never>?      // 空调页实时刷新轮询
    @State private var tempSendTask: Task<Void, Never>?  // 温度步进防抖下发
    // 前/后除霜本机下发值（云端车况暂无除霜状态字段回读，
    // 与座椅档位同口径：显示的是本机下发、回执确认后的状态）
    @State private var frontDefrostOn = false
    @State private var rearDefrostOn = false
    @State private var defrostSending: Set<String> = []
    @State private var countedBottomFeedback = false  // 本页已计入底部反馈计数
    /// 底部反馈文案：舒适指令优先（其文案与 statusText 同步写入），
    /// 非舒适指令下发时已清 comfortStatusText，落到 statusText/errorText
    private var acFeedbackText: String {
        if !state.comfortStatusText.isEmpty { return state.comfortStatusText }
        return state.errorText.isEmpty ? state.statusText : state.errorText
    }
    private var acFeedbackIsError: Bool {
        !state.comfortStatusText.isEmpty
            ? state.comfortStatusIsError
            : !state.errorText.isEmpty
    }
    var body: some View {
        // 一屏布局禁用滚动：内容按屏高自适应，车图/温度不被挤到顶部
        GeometryReader { geo in
            let k = min(0.94, max(0.76, geo.size.height / 840))
            ZStack(alignment: .topLeading) {
            // 车模层（v1.5.83 预览 v5）：透明座舱放大到可见车宽约屏宽
            // 47% 右贴边，纵向拉满上半区、车尾伸进卡片后方；
            // 素材可见车身占图宽 69%、右缘在图宽 84.5% 处，据此换算。
            // 车头车尾纵向渐暗（头约52%/尾约55%亮度），座舱中间原亮。
            if let car = state.car {
                let imgW = geo.size.width * 0.68
                let imgH = imgW * 4 / 3
                cabinView(car)
                    .frame(width: imgW, height: imgH)
                    .mask(LinearGradient(stops: [
                        .init(color: .white.opacity(0.52), location: 0),
                        .init(color: .white, location: 0.30),
                        .init(color: .white, location: 0.70),
                        .init(color: .white.opacity(0.55), location: 1)],
                        startPoint: .top, endPoint: .bottom))
                    .position(x: geo.size.width - imgW * 0.845 + imgW / 2,
                              y: imgH / 2 + 14 * k)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let car = state.car {
                    cabinHeader(car, scale: k)
                    // 功能卡下移贴近底部导航（Yard：离导航太远头重脚轻），
                    // 弹性间距吃掉中间空白，卡底贴导航上方不重合
                    Spacer(minLength: 6 * k)
                    controlCard(car, scale: k)
                        .padding(.horizontal, 16)
                } else {
                    Text("暂无数据，点右上角刷新。").foregroundColor(Theme.ink3).padding(.top, 40)
                    Spacer(minLength: 0)
                }
            }
            }
            // 卡片再下移露完整前排座椅（Yard 1.5.84 实机截图：
            // 座椅下沿仍被卡片切住，还要往下挪），车模不动；
            // 底部预留 58→22，卡内纵向间距再收紧 8pt，
            // 卡片上沿下移约 28pt、卡底下移约 36pt，
            // 与 Dock 预计留约 16pt，不重合、一屏不滚动
            .padding(.bottom, 22)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .background {
            // 深蓝青氛围底（v1.5.83）：上部蓝青渐暗到下部，
            // 右上/左上柔光；浅色用浅蓝青对应氛围。
            // 空调真开再叠冷暖光晕切色，只认云端真开。
            ZStack {
                LinearGradient(colors: scheme == .dark
                    ? [Color(red: 0.03, green: 0.13, blue: 0.17),
                       Color(red: 0.02, green: 0.07, blue: 0.10),
                       Color(red: 0.01, green: 0.03, blue: 0.05)]
                    : [Color(red: 0.86, green: 0.93, blue: 0.95),
                       Color(red: 0.93, green: 0.97, blue: 0.98),
                       Color(red: 0.97, green: 0.99, blue: 0.99)],
                    startPoint: .top, endPoint: .bottom)
                Ellipse().fill(Color(red: 0.10, green: 0.45, blue: 0.55)
                    .opacity(scheme == .dark ? 0.35 : 0.20))
                    .frame(width: 460, height: 420).blur(radius: 90)
                    .offset(x: 170, y: -320)
                Ellipse().fill(Color(red: 0.08, green: 0.38, blue: 0.48)
                    .opacity(scheme == .dark ? 0.22 : 0.14))
                    .frame(width: 420, height: 380).blur(radius: 90)
                    .offset(x: -180, y: -300)
                if state.car?.acOn == true {
                    Ellipse().fill(acFlowColor.opacity(
                        (scheme == .dark ? 0.20 : 0.16) * (acWindMode == .vent ? 0.55 : 1)))
                        .frame(width: 460, height: 380).blur(radius: 80)
                        .offset(x: -150, y: -300)
                    Ellipse().fill(acFlowColor.opacity(
                        (scheme == .dark ? 0.10 : 0.08) * (acWindMode == .vent ? 0.55 : 1)))
                        .frame(width: 420, height: 340).blur(radius: 90)
                        .offset(x: 170, y: 60)
                }
            }.ignoresSafeArea()
        }
        .animation(.easeInOut(duration: 0.8), value: state.car?.acOn)
        .animation(.easeInOut(duration: 0.8), value: state.car?.insideTemp)
        .navigationTitle("空调")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { PrepGuidePage() } label: {
                    Label("预约备车", systemImage: "calendar.badge.clock")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            ToolbarItem(placement: .topBarTrailing) { AcStyleToggle() }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await state.refresh() } } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                }.disabled(state.busy)
            }
        }
        .onAppear {
            startLiveRefresh()
            if !countedBottomFeedback {
                countedBottomFeedback = true
                state.bottomFeedbackCount += 1
            }
        }
        .onDisappear {
            liveTask?.cancel(); liveTask = nil
            tempSendTask?.cancel(); tempSendTask = nil
            if countedBottomFeedback {
                countedBottomFeedback = false
                state.bottomFeedbackCount = max(0, state.bottomFeedbackCount - 1)
            }
        }
    }

    /// 上半部三等份（Yard 定版）：左温度大数字+倒影、中竖向圆盘
    /// 滚轮、右俯视座舱，各占 1/3。滚轮五个数中心最深、上下
    /// 渐淡、间距拉开、高度与温度齐平；拖动滚动、惯性吸附整数度。
    private func cabinHeader(_ car: CarState, scale k: CGFloat) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, col = w / 3
            HStack(alignment: .top, spacing: 0) {
                // 左 1/3：温度。整块下移靠近下方卡片（Yard 1.5.85
                // 实机：左侧与卡片之间空白太大、居中对齐每行长短
                // 不一看着歪扭），全部左对齐一条线。半度下移 44、
                // 整数下移 24（整数巨号框高多 20，两种底边齐平，
                // 都不与卡片重合）
                VStack(alignment: .leading, spacing: 6 * k) {
                    Text("设定温度").font(.subheadline).foregroundColor(Theme.ink3)
                    ZStack(alignment: .topLeading) {
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text(state.acTempHalf ? "\(state.acTemp).5" : "\(state.acTemp)")
                                .font(.system(size: (state.acTempHalf ? 54 : 70) * k, weight: .bold))
                                .foregroundColor(Theme.ink)
                            Text("°C").font(.system(size: 15 * k, weight: .semibold))
                                .foregroundColor(Theme.ink3)
                        }
                        // 倒影与大字同一排版结构（数字+°C 同字号同宽），
                        // 旧版倒影是「32°」单文本、宽度与大字不同，
                        // 居中后横向错位不对齐（Yard 实测）
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text(state.acTempHalf ? "\(state.acTemp).5" : "\(state.acTemp)")
                                .font(.system(size: (state.acTempHalf ? 54 : 70) * k, weight: .bold))
                            Text("°C").font(.system(size: 15 * k, weight: .semibold))
                        }
                        .foregroundColor(Theme.ink.opacity(scheme == .dark ? 0.55 : 0.45))
                            .mask(LinearGradient(stops: [
                                .init(color: .clear, location: 0.18),
                                .init(color: .black.opacity(0.55), location: 0.50),
                                .init(color: .black, location: 0.79)],
                                startPoint: .top, endPoint: .bottom))
                            .scaleEffect(y: -0.75, anchor: UnitPoint(x: 0.5, y: 0.79))
                            .offset(y: 2 * k)
                            .allowsHitTesting(false)
                    }
                    .frame(height: (state.acTempHalf ? 88 : 108) * k, alignment: .topLeading)
                    .fixedSize(horizontal: true, vertical: false)
                    // 车内/车外/状态三行：标签列+数值列对齐
                    infoRow("车内", tempText(car.insideTemp), scale: k)
                    infoRow("车外", tempText(car.outsideTemp), scale: k)
                    infoRow("状态", car.acOn == true ? acWindMode.label
                            : (car.acOn == false ? "已关" : "--"), scale: k)
                    HStack(spacing: 5) {
                        Circle().fill(state.acLiveError.isEmpty
                                      ? Color(red: 0.16, green: 0.78, blue: 0.45)
                                      : Color.orange)
                            .frame(width: 6, height: 6)
                        Text(state.acLiveError.isEmpty
                             ? "实时刷新中\(liveUpdatedText)"
                             : state.acLiveError)
                            .font(.caption2).foregroundColor(Theme.ink3)
                            .multilineTextAlignment(.leading)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    if !state.acReadbackText.isEmpty {
                        Text(state.acReadbackText)
                            .font(.caption).foregroundColor(Color.orange)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(.leading, 16)
                .frame(width: col, alignment: .leading)
                .padding(.top, (state.acTempHalf ? 58 : 38) * k)
                // 中：圆盘滚轮左移避让放大后的车模（v1.5.83），
                // 数字列不被车身挡；右半边留给车模层。
                // 与左侧整块同步下移 44，提示句去掉（Yard 定版）
                tempWheel(scale: k, width: col * 0.78)
                    .frame(width: col * 0.78)
                    .padding(.top, 54 * k)
                Spacer(minLength: 0)
            }
        }
        .frame(height: 256 * k)
    }

    /// 左侧信息行：标签固定列宽、数值列左对齐，三行成一条线
    private func infoRow(_ label: String, _ value: String, scale k: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text(label).foregroundColor(Theme.ink3)
                .frame(width: 46 * k, alignment: .leading)
            Text(value).foregroundColor(Theme.ink)
        }
        .font(.subheadline)
        .fixedSize(horizontal: true, vertical: false)
    }

    /// 竖向圆盘滚轮：五个数，中心最深、±1 浅一层、±2 淡淡一层，
    /// 间距拉开，圆柱投影压缩边缘（越靠边越挤越淡、若隐若现）。
    /// 拖动连续滚动，松手惯性吸附到整数度，跨度震动刻度感。
    private func tempWheel(scale k: CGFloat, width col: CGFloat) -> some View {
        let pos = wheelPos >= 0 ? wheelPos
            : Double(state.acTemp) + (state.acTempHalf ? 0.5 : 0)
        // 间距放长（30→42）：五个数整体拉长、不挤（Yard 实测反馈）
        let spacing = 42 * k
        return ZStack {
            // 无圆圈轮廓（预览椭圆不进实机，Yard 实测难看已去掉），
            // 只留中心小指示箭头
            HStack(spacing: 0) {
                Image(systemName: "arrowtriangle.right.fill")
                    .font(.system(size: 9 * k))
                    .foregroundColor(Color(red: 0.98, green: 0.48, blue: 0.10))
                Spacer()
            }
            .frame(width: col * 0.86)
            // 全量程常驻渲染（16~32 稳定 id），位置随 pos 连续移动，
            // 不因跨度换批重建而跳帧；只露中心五个数层次，其余透明。
            ForEach(16...32, id: \.self) { temp in
                let rel = Double(temp) - pos
                let a = abs(rel)
                // 圆柱投影：边缘间距压缩、渐淡若隐若现
                let y = CGFloat(sin(rel * 0.55) / sin(0.55)) * spacing
                let opacity = a <= 2.5 ? max(0.08, 1 - a * 0.42) : 0
                // 连续缩放/混色：旧版字号随 a 变、a<0.5 切字重切橙色，
                // 跨中心瞬间跳变不丝滑。改固定字号字重+scaleEffect
                // 连续缩放，颜色按接近程度连续混橙。
                let scale = max(0.55, 1 - a * 0.18)
                let hot = max(0, 1 - a)  // 1=正中心
                // 数字右对齐成一列、刻度线右端对齐（v1.5.86）：
                // 刻度占固定列宽靠右、数字占固定列宽靠右，
                // 缩放锚点在右缘，边缘数变小也不往中间缩
                HStack(spacing: 6 * k) {
                    Rectangle()
                        .fill(Theme.ink3.opacity(opacity * 0.7))
                        .frame(width: (7 + 6 * hot) * k, height: 1.8)
                        .frame(width: 14 * k, alignment: .trailing)
                    Text("\(temp)")
                        .font(.system(size: 28 * k, weight: .semibold,
                                      design: .rounded))
                        .foregroundColor(Color(
                            red: 0.55 + 0.43 * hot,
                            green: 0.55 - 0.07 * hot,
                            blue: 0.58 - 0.48 * hot))
                        .opacity(opacity)
                        .frame(width: 40 * k, alignment: .trailing)
                }
                .frame(width: 60 * k, alignment: .trailing)
                .scaleEffect(scale, anchor: .trailing)
                .offset(y: -y)
                .opacity(opacity > 0 ? 1 : 0)
                .allowsHitTesting(false)
            }
        }
        .frame(width: col, height: 190 * k)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if !wheelDragging {
                    wheelDragging = true
                    tempDragBase = state.acTemp
                    wheelHapticTemp = state.acTemp
                    UIImpactFeedbackGenerator(style: .medium).prepare()
                    UISelectionFeedbackGenerator().prepare()
                }
                // 连续跟手：位置直接随手指，无动画无步进
                let base = Double(tempDragBase)
                    + (state.acTempHalf && tempDragBase == state.acTemp ? 0.5 : 0)
                let p = min(max(base - Double(v.translation.height) / Double(spacing), 16), 32)
                withTransaction(Transaction(animation: nil)) { wheelPos = p }
                let target = Int(p.rounded())
                if target != wheelHapticTemp {
                    // 哒哒感：每跨 1 度 medium 触感 + selection 双震
                    wheelHapticTemp = target
                    let impact = UIImpactFeedbackGenerator(style: .medium)
                    impact.prepare(); impact.impactOccurred(intensity: 0.9)
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                if target != state.acTemp {
                    adjustTemp(target - state.acTemp)
                }
            }
            .onEnded { v in
                wheelDragging = false
                // 惯性：按速度预测落点，弹簧吸附整数度
                let base = Double(tempDragBase)
                let predicted = base - Double(v.predictedEndTranslation.height) / Double(spacing)
                // 惯性落点钳制在当前位 ±6 度内，防甩过头回弹不自然
                let cur = wheelPos >= 0 ? wheelPos : base
                let clamped = min(max(predicted, cur - 6), cur + 6)
                let target = min(max(Int(clamped.rounded()), 16), 32)
                withAnimation(.spring(response: 0.38, dampingFraction: 0.92)) {
                    wheelPos = Double(target)
                }
                if target != wheelHapticTemp {
                    wheelHapticTemp = target
                    let impact = UIImpactFeedbackGenerator(style: .medium)
                    impact.prepare(); impact.impactOccurred(intensity: 0.9)
                }
                if target != state.acTemp {
                    adjustTemp(target - state.acTemp)
                }
                tempDragBase = target
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if !wheelDragging && wheelPos == Double(target) { wheelPos = -1 }
                }
            })
        .onAppear { tempDragBase = state.acTemp }
        .onChange(of: state.acTemp) { _, new in
            if wheelPos < 0 { tempDragBase = new }
        }
    }

    /// 俯视座舱图 + 状态叠层（锚点与预览同一套相对坐标）。
    /// 浅色用浅色座舱图、深色用深色图（Yard 定版，深色图在浅色
    /// 下太扎眼）；部位光收紧贴合轮廓，两光留暗间隔。
    private func cabinView(_ car: CarState) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                if let img = scheme == .dark ? CabinTopImages.dark
                                             : CabinTopImages.light {
                    Image(uiImage: img).resizable().scaledToFit()
                        .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.18),
                                radius: 8, y: 4)
                }
                // 气流扇形雾气：只认云端空调真开，三模式分色
                if car.acOn == true {
                    CabinAirflow(mode: acWindMode)
                        .frame(width: w, height: h)
                }
                // 主/副驾座椅加热通风动画（轮廓+表面动画，clip 座椅内）
                SeatFx(heat: state.seatHeatDriver, vent: state.seatVentDriver)
                    .frame(width: w * 0.165 * 0.60, height: h * 0.135 * 0.62)
                    .position(x: w * 0.376, y: h * 0.473)
                SeatFx(heat: state.seatHeatPassenger, vent: state.seatVentPassenger)
                    .frame(width: w * 0.165 * 0.60, height: h * 0.135 * 0.62)
                    .position(x: w * 0.631, y: h * 0.473)
                // 方向盘加热环形光
                if state.wheelHeatLevel > 0 {
                    Circle()
                        .stroke(Color(red: 1, green: 0.34, blue: 0.14)
                            .opacity(0.45 + 0.18 * Double(state.wheelHeatLevel)),
                                lineWidth: 3)
                        .background(Circle().fill(
                            Color(red: 1, green: 0.34, blue: 0.14)
                                .opacity(0.05 + 0.03 * Double(state.wheelHeatLevel))))
                        .frame(width: w * 0.080, height: w * 0.080)
                        .blur(radius: 2)
                        .blendMode(scheme == .dark ? .screen : .normal)
                        .position(x: w * 0.376, y: h * 0.378)
                        .allowsHitTesting(false)
                }
                // 点座椅切主副驾
                HStack(spacing: 0) {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { seatSide = 1 }
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { seatSide = 2 }
                }
                .frame(width: w * 0.52, height: h * 0.20)
                .position(x: w * 0.503, y: h * 0.473)
            }
        }
        .allowsHitTesting(true)
    }

    /// 下整块蓝灰毛玻璃卡：空调开关/降窗/四格/方向盘座椅/说明
    private func controlCard(_ car: CarState, scale k: CGFloat) -> some View {
        // 卡片下移露前排座椅时微调内间距：行距 4→2（两处共省 4pt）
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 12) {
                circleAcBtn(icon: "power", title: car.acOn == true ? "关空调" : "开空调",
                            sub: "", diameter: 48 * k,
                            on: car.acOn == true, color: Theme.mint) {
                    Task { await state.operate(.ac(on: !(car.acOn ?? false), temp: state.acTemp)) }
                }
                circleAcBtn(icon: "macwindow", title: car.windowOpen == true ? "关窗" : "一键降窗",
                            sub: "", diameter: 48 * k,
                            on: car.windowOpen == true, color: Theme.mint) {
                    Task { await state.operate(.window(open: !(car.windowOpen ?? false))) }
                }
            }
            HStack(spacing: 10) {
                circleAcBtn(icon: "snowflake", title: "极速降温", sub: "16℃",
                           diameter: 38 * k,
                           on: car.acOn == true && state.acTemp == 16,
                           color: Color(red: 0.25, green: 0.72, blue: 1)) {
                    state.acTemp = 16; state.acTempHalf = false
                    Task { await state.operate(.ac(on: true, temp: 16)) }
                }
                circleAcBtn(icon: "sun.max.fill", title: "极速升温", sub: "32℃",
                           diameter: 38 * k,
                           on: car.acOn == true && state.acTemp == 32,
                           color: Color(red: 1, green: 0.55, blue: 0.18)) {
                    state.acTemp = 32; state.acTempHalf = false
                    Task { await state.operate(.ac(on: true, temp: 32)) }
                }
                circleAcBtn(icon: "heat.waves", title: "前除霜",
                           sub: defrostSending.contains("front") ? "执行中…"
                               : (frontDefrostOn ? "已开" : "已关"),
                           diameter: 38 * k,
                           on: frontDefrostOn, color: Color(red: 1, green: 0.55, blue: 0.18)) {
                    toggleDefrost(front: true)
                }
                circleAcBtn(icon: "rectangle.on.rectangle", title: "后除霜",
                           sub: defrostSending.contains("rear") ? "执行中…"
                               : (rearDefrostOn ? "已开" : "已关"),
                           diameter: 38 * k,
                           on: rearDefrostOn, color: Color(red: 1, green: 0.55, blue: 0.18)) {
                    toggleDefrost(front: false)
                }
            }
            comfortCard()
        }
        // 上下内边距 8→6（共省 4pt），左右保持 10
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        // 蓝灰半透明毛玻璃（v1.5.83）：卡片更透，车尾轮廓透过
        // 卡片可见，按钮在卡片内容层完整显示不被车模盖。
        // 只留玻璃自带单线高光边，不再叠描边（叠了就是双线）。
        .liquidGlass(cornerRadius: 26, tint: scheme == .dark
            ? Color(red: 0.10, green: 0.18, blue: 0.24).opacity(0.38)
            : Color(red: 0.75, green: 0.86, blue: 0.90).opacity(0.38))
    }

    /// 圆形按键同主页：玻璃圆钮+SF图标+下方标签，激活发光描边
    private func circleAcBtn(icon: String, title: String, sub: String,
                             diameter: CGFloat, on: Bool, color: Color,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: diameter * 0.34, weight: .medium))
                    .foregroundColor(on ? color : Theme.ink)
                    .frame(width: diameter, height: diameter)
                    .liquidGlassCircle(tint: on ? color.opacity(0.30) : nil)
                    .overlay(Circle().strokeBorder(
                        on ? color.opacity(0.9)
                           : .white.opacity(scheme == .dark ? 0.25 : 0.55),
                        lineWidth: on ? 1.5 : 1))
                    .shadow(color: on ? color.opacity(0.45) : .clear, radius: 10)
                Text(title).font(.caption.weight(.medium)).lineLimit(1)
                    .foregroundColor(on ? color : Theme.ink)
                if !sub.isEmpty {
                    Text(sub).font(.caption2)
                        .foregroundColor(on ? color : Theme.ink3)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain).disabled(state.busy)
    }

    /// 空调页实时刷新：只在本页停留时每5秒静默回读车况
    /// （车内温度/空调开关/车窗跟随车机变化），离开本页立即停。
    /// 主页/充电页同样实时轮询；切到「更多」等其它页面不轮询。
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
        state.acTemp = min(max(state.acTemp + delta, 16), 32); state.acTempHalf = false
        guard state.car?.acOn == true else { return }
        tempSendTask?.cancel()
        let temp = state.acTemp
        tempSendTask = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            await state.operate(.ac(on: true, temp: temp))
        }
    }

    /// 前/后除霜开关：乐观切换、回执未确认/失败回滚，不假装成功。
    /// 显示状态为本机下发值（云端暂无除霜状态回读）。
    private func toggleDefrost(front: Bool) {
        let key = front ? "front" : "rear"
        guard !defrostSending.contains(key) else { return }
        let target = front ? !frontDefrostOn : !rearDefrostOn
        if front { frontDefrostOn = target } else { rearDefrostOn = target }
        defrostSending.insert(key)
        Task {
            let ok = await state.operate(front ? .frontDefrost(on: target)
                                               : .rearDefrost(on: target))
            if !ok {
                if front { frontDefrostOn = !target } else { rearDefrostOn = !target }
            }
            defrostSending.remove(key)
        }
    }

    /// 出风三模式判定：设定温度（S48，含半度）vs 车内温度作差；
    /// 车内温度缺失回退旧 22/27 阈值。气流、状态文案、整页光晕共用。
    private var acWindMode: AcWindMode {
        let set = Double(state.acTemp) + (state.acTempHalf ? 0.5 : 0)
        if let inside = state.car?.insideTemp {
            if set <= inside - 1 { return .cooling }
            if set >= inside + 1 { return .heating }
            return .vent
        }
        if state.acTemp <= 22 { return .cooling }
        if state.acTemp >= 27 { return .heating }
        return .vent
    }
    /// 整页光晕色与出风同模式同色（通风深色白光晕压低防洗白）
    private var acFlowColor: Color { acWindMode.color(dark: scheme == .dark) }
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
            .padding(.bottom, 4)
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
            Text("档位云端同步（方向盘只报开关）")
                .font(.caption2).foregroundColor(Theme.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 5)
            // 底部唯一反馈行：舒适指令显 comfortStatusText，
            // 开空调/降窗/除霜等显 statusText/errorText（顶部条已藏，
            // 不统一的话这些指令在空调页会没反馈）
            if !acFeedbackText.isEmpty {
                Text(acFeedbackText)
                    .font(.caption)
                    .foregroundColor(acFeedbackIsError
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
        .liquidGlassCapsule()
        .padding(.top, 6)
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
            .padding(.vertical, 6)
            .foregroundColor(selected ? Theme.mint : Theme.ink2)
            .background(Capsule().fill(selected
                ? Theme.mint.opacity(scheme == .dark ? 0.18 : 0.14) : .clear))
            .overlay(Capsule().strokeBorder(selected
                ? Theme.mint.opacity(0.85) : .clear, lineWidth: 1.2))
            .shadow(color: selected ? Theme.mint.opacity(0.35) : .clear, radius: 8)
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
                .frame(width: 44, height: 44)
                .foregroundColor(Theme.ink)
                .liquidGlassCircle()
                .overlay(Circle().stroke(.white.opacity(scheme == .dark ? 0.28 : 0.6), lineWidth: 1))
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

/// 空调页双样式（v1.5.55 Yard 定，同主页双样式口径）：默认座舱图版，
/// 经典版为 v1.5.45 前旧样式原样恢复（温度/座椅/方向盘/按钮全功能），
/// 「更多→设置」切换并记住选择。
/// 空调样式切换钮（右上角，座舱/经典两版共用，点一下互切并记住）
/// 预约备车入口（v1.5.82，空调页右上角，双样式共用）：
/// 在本页选好温度/座椅/方向盘档位（0=不调整，与快捷指令
/// 「预约备车」动作参数一致），一键复制参数，再按步骤去
/// 快捷指令 App 建自动化。软件不能替用户建自动化，定时
/// 靠快捷指令触发——页面明说，不冒充软件内预约。
struct PrepGuidePage: View {
    @State private var temp = 26
    @State private var driverHeat = 0
    @State private var driverVent = 0
    @State private var passengerHeat = 0
    @State private var passengerVent = 0
    @State private var wheelHeat = 0
    @State private var copied = false

    private var paramText: String {
        "预约备车参数：空调温度 \(temp)℃，主驾座椅加热 \(driverHeat)，主驾座椅通风 \(driverVent)，副驾座椅加热 \(passengerHeat)，副驾座椅通风 \(passengerVent)，方向盘加热 \(wheelHeat)（0=不调整）"
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                Text("先在这里选好备车参数，再去快捷指令 App 建一个定时自动化，到点自动开空调、座椅和方向盘加热。软件不能替你建自动化，定时是靠快捷指令触发的。")
                    .font(.system(size: 14)).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 0) {
                    Stepper("空调温度 \(temp)℃", value: $temp, in: 16...32)
                    Divider()
                    Stepper("主驾座椅加热 \(driverHeat) 档", value: $driverHeat, in: 0...3)
                    Divider()
                    Stepper("主驾座椅通风 \(driverVent) 档", value: $driverVent, in: 0...3)
                    Divider()
                    Stepper("副驾座椅加热 \(passengerHeat) 档", value: $passengerHeat, in: 0...3)
                    Divider()
                    Stepper("副驾座椅通风 \(passengerVent) 档", value: $passengerVent, in: 0...3)
                    Divider()
                    Stepper("方向盘加热 \(wheelHeat) 档", value: $wheelHeat, in: 0...3)
                }
                .font(.system(size: 15))
                .padding(14)
                .background(Theme.cardSolid, in: RoundedRectangle(cornerRadius: 16))

                Text("档位填 0 表示不调整该项，不会把车上手动开的关掉。同一个座椅加热和通风不能同时开，只填一项。")
                    .font(.system(size: 13)).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    UIPasteboard.general.string = paramText
                    copied = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } label: {
                    Label(copied ? "已复制，去快捷指令填" : "一键复制所选参数",
                          systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                }
                .background(Theme.mint, in: RoundedRectangle(cornerRadius: 14))
                .foregroundColor(.white)

                VStack(alignment: .leading, spacing: 10) {
                    Text("去快捷指令建自动化（只建一次）")
                        .font(.system(size: 16, weight: .bold)).foregroundColor(Theme.ink)
                    step(1, "打开「快捷指令」App，点底部「自动化」→右上角「+」")
                    step(2, "选「特定时间」，设好每天几点备车")
                    step(3, "添加动作，搜索并选 W控车 的「预约备车」")
                    step(4, "把上面选好的温度和档位填进动作参数（刚复制的参数可对照着填）")
                    step(5, "选「立即运行」，并打开「锁定时允许」")
                    step(6, "建好后先手动跑一次，确认空调和座椅都按参数开了")
                }
                Text("到点手机会自己触发备车，车休眠时唤醒要慢几秒，提前几分钟设定更稳。")
                    .font(.system(size: 13)).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 40)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("预约备车")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Theme.mint, in: Circle())
            Text(text).font(.system(size: 14)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

struct AcStyleToggle: View {
    @AppStorage("acStyle") private var acStyle = 0
    var body: some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.easeInOut(duration: 0.25)) { acStyle = acStyle == 1 ? 0 : 1 }
        } label: {
            Text(acStyle == 1 ? "座舱" : "经典")
                .font(.system(size: 13, weight: .semibold))
        }
        .accessibilityLabel("切换空调页样式，当前\(acStyle == 1 ? "经典版" : "座舱版")")
    }
}

struct AcPage: View {
    @EnvironmentObject var license: LicenseManager
    @AppStorage("acStyle") private var acStyle = 0  // 0=座舱版（默认）1=经典版
    var body: some View {
        Group {
            if acStyle == 1 { AcClassicPage() } else { AcCabinPage() }
        }
        .onAppear { license.refresh() }  // 校验点分散：进空调页复查激活
    }
}

struct AcClassicPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @State private var seatSide = 1   // 1=主驾 2=副驾，只展开当前一侧的加热/通风
    @State private var liveTask: Task<Void, Never>?      // 空调页实时刷新轮询
    @State private var tempSendTask: Task<Void, Never>?  // 温度步进防抖下发
    // 前/后除霜本机下发值（云端车况暂无除霜状态字段回读，
    // 与座椅档位同口径：显示的是本机下发、回执确认后的状态）
    @State private var frontDefrostOn = false
    @State private var rearDefrostOn = false
    @State private var defrostSending: Set<String> = []
    @State private var countedBottomFeedback = false  // 本页已计入底部反馈计数
    /// 底部反馈文案：舒适指令优先（其文案与 statusText 同步写入），
    /// 非舒适指令下发时已清 comfortStatusText，落到 statusText/errorText
    private var acFeedbackText: String {
        if !state.comfortStatusText.isEmpty { return state.comfortStatusText }
        return state.errorText.isEmpty ? state.statusText : state.errorText
    }
    private var acFeedbackIsError: Bool {
        !state.comfortStatusText.isEmpty
            ? state.comfortStatusIsError
            : !state.errorText.isEmpty
    }
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if let car = state.car {
                    tempCard(car).card()
                    // 两模块（空调设置 / 方向盘与座椅）中间留间隔：14+14=28
                    comfortCard().card().padding(.top, 14)
                } else {
                    Text("暂无数据，下拉刷新。").foregroundColor(Theme.ink3).padding(.top, 40)
                }
            }.padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 104)
        }
        .background {
            // 整页动画：空调真开时整页气流背景（同充电页整页光影口径），
            // 关空调恢复纯白/纯黑；开/关与温度变色都平滑过渡
            if state.car?.acOn == true {
                AcPageBg(color: acFlowColor).ignoresSafeArea()
                    .transition(.opacity)
            } else {
                Theme.bg.ignoresSafeArea()
            }
        }
        .animation(.easeInOut(duration: 0.8), value: state.car?.acOn)
        .refreshable { await state.refresh() }
        // 系统导航栏 inline 标题：与返回按钮、右侧刷新同一行，不再占第二行往下压
        .navigationTitle("空调")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { PrepGuidePage() } label: {
                    Label("预约备车", systemImage: "calendar.badge.clock")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            ToolbarItem(placement: .topBarTrailing) { AcStyleToggle() }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await state.refresh() } } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                }.disabled(state.busy)
            }
        }
        .onAppear {
            startLiveRefresh()
            // 空调页反馈只留底部一行，藏顶部悬浮条免上下重复
            if !countedBottomFeedback {
                countedBottomFeedback = true
                state.bottomFeedbackCount += 1
            }
        }
        .onDisappear {
            liveTask?.cancel(); liveTask = nil
            tempSendTask?.cancel(); tempSendTask = nil
            if countedBottomFeedback {
                countedBottomFeedback = false
                state.bottomFeedbackCount = max(0, state.bottomFeedbackCount - 1)
            }
        }
    }

    /// 空调页实时刷新：只在本页停留时每5秒静默回读车况
    /// （车内温度/空调开关/车窗跟随车机变化），离开本页立即停。
    /// 主页/充电页同样实时轮询；切到「更多」等其它页面不轮询。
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

    /// 前/后除霜开关：乐观切换、回执未确认/失败回滚，不假装成功。
    /// 显示状态为本机下发值（云端暂无除霜状态回读）。
    private func toggleDefrost(front: Bool) {
        let key = front ? "front" : "rear"
        guard !defrostSending.contains(key) else { return }
        let target = front ? !frontDefrostOn : !rearDefrostOn
        if front { frontDefrostOn = target } else { rearDefrostOn = target }
        defrostSending.insert(key)
        Task {
            let ok = await state.operate(front ? .frontDefrost(on: target)
                                               : .rearDefrost(on: target))
            if !ok {
                if front { frontDefrostOn = !target } else { rearDefrostOn = !target }
            }
            defrostSending.remove(key)
        }
    }

    /// 温度卡（保留之前样式）：设定温度小字、27℃ 大数字左、-/+ 圆钮右、
    /// 车内/车外、实时刷新绿点、开空调/一键降窗双钮并排；实色卡不用玻璃
    /// 空调启动动画色：制冷蓝 / 适中薄荷 / 制热橙，随设定温度走
    private var acFlowColor: Color {
        if state.acTemp <= 22 { return Color(red: 0.25, green: 0.62, blue: 0.98) }
        if state.acTemp >= 27 { return Color(red: 0.98, green: 0.60, blue: 0.34) }
        return Theme.mint
    }
    private func tempCard(_ car: CarState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text("设定温度").font(.subheadline).foregroundColor(Theme.ink3)
                if car.acOn == true {
                    // 空调开着：风扇持续转动（只在真开时转，不冒充）
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                        Image(systemName: "fan.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(acFlowColor)
                            .rotationEffect(.degrees(
                                ctx.date.timeIntervalSinceReferenceDate * 240))
                    }
                    Text("运行中").font(.caption2).foregroundColor(acFlowColor)
                }
            }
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
            .background(alignment: .leading) {
                // 空调启动气流带：开空调后温度数字后三条柔光带缓慢流动，
                // 关空调即消失；颜色随设定温度（冷蓝/适中薄荷/热橙）
                if car.acOn == true {
                    AcAirflow(color: acFlowColor)
                        .frame(width: 230, height: 84)
                        .offset(x: -8)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.6), value: car.acOn)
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
                // 通风留缝已撤：CMD=6 C=3 实测接口不同用不了，
                // 无核实替代编码，不留假按钮
            }
            // 极速降温/升温：真指令，空调开到极端温度（16℃/32℃）；
            // 前除霜 CMD=3 / 后除霜 CMD=22：2026-12-17 北京汽车 App
            // 调用处+SDK 映射双核实，真指令。后视镜加热未确认与
            // 后除霜联动，不冒充，按钮如实叫后除霜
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
                quickAcBtn(icon: "heat.waves", title: "前除霜",
                           sub: defrostSending.contains("front") ? "执行中…"
                               : (frontDefrostOn ? "已开" : "已关"),
                           on: frontDefrostOn) {
                    toggleDefrost(front: true)
                }
                quickAcBtn(icon: "rectangle.on.rectangle", title: "后除霜",
                           sub: defrostSending.contains("rear") ? "执行中…"
                               : (rearDefrostOn ? "已开" : "已关"),
                           on: rearDefrostOn) {
                    toggleDefrost(front: false)
                }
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
            .liquidGlass(cornerRadius: 16, tint: on ? Theme.mint : nil, interactive: true)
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
            Text("档位云端同步（方向盘只报开关）")
                .font(.caption2).foregroundColor(Theme.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            // 底部唯一反馈行：舒适指令显 comfortStatusText，
            // 开空调/降窗/除霜等显 statusText/errorText（顶部条已藏，
            // 不统一的话这些指令在空调页会没反馈）
            if !acFeedbackText.isEmpty {
                Text(acFeedbackText)
                    .font(.caption)
                    .foregroundColor(acFeedbackIsError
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
        .liquidGlassCapsule()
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
            .liquidGlassCapsule(tint: Theme.mint, interactive: true,
                                enabled: selected)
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
                .liquidGlassCircle()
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
                .liquidGlassCircle(tint: displayLevel == 0 ? nil : tint.opacity(0.35))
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
            Color.clear.liquidGlassCapsule()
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

// MARK: - 动效（v1.5.96 借鉴 X 帖 UI 动画原理：数字滚动/弹簧/开关弹跳，克制不花哨）

/// 按钮弹簧按压：按下轻缩、松手弹簧回弹（Motion 式弹簧缓动）
struct SpringPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.30, dampingFraction: 0.55),
                       value: configuration.isPressed)
    }
}

/// 开关弹跳：状态变化时轻微放大再弹簧落回（Animate UI 式）
struct ToggleBounce: ViewModifier {
    let on: Bool
    @State private var scale: CGFloat = 1
    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .onChange(of: on) { _ in
                withAnimation(.spring(response: 0.20, dampingFraction: 0.45)) {
                    scale = 1.10
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) {
                        scale = 1
                    }
                }
            }
    }
}
extension View {
    func toggleBounce(_ on: Bool) -> some View { modifier(ToggleBounce(on: on)) }
}

struct GrayPill: ButtonStyle {
    var on: Bool
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.medium))
            .frame(maxWidth: .infinity).padding(.vertical, 14)
            .foregroundColor(on ? .white : Theme.ink)
            .liquidGlass(cornerRadius: 16, tint: on ? Theme.mint : nil, interactive: true)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
            .animation(.spring(response: 0.30, dampingFraction: 0.60),
                       value: configuration.isPressed)
    }
}

// MARK: - 更多页（分组二级菜单）


// MARK: - 更多页（分组二级菜单）

struct MorePage: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var updater: UpdateChecker
    @AppStorage("homeAutoRefresh") private var autoRefresh = true  // 主页自动刷新开关（原在主页顶部，Yard 2026-12-19 移到这里）
    @AppStorage("preWakeOnOpen") private var preWake = false  // 打开软件提前唤醒（v1.5.54，默认关）
    @AppStorage("toggleLockFast") private var toggleLockFast = false  // 操作按钮切换提速（v1.5.91，默认关，开启先弹说明确认）
    @State private var showPreWakeInfo = false
    @State private var showGuide = false
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "更多")
                sectionTitle("车辆详情")
                VStack(spacing: 0) {
                    // 3D 入口在更多页常显：开关关着时入口全藏、开关又在
                    // 「外观与关于」里，Yard 2026-12-19 反馈找不到车模也
                    // 找不到入口。关着时点此行自动开启并进入，主页入口随之恢复。
                    MenuLink(icon: "rotate.3d", title: "3D看车",
                             note: Prefs.enable3D ? "可旋转" : "已关闭·点此开启") {
                        Car3DPage()
                    }
                    .simultaneousGesture(TapGesture().onEnded {
                        if !Prefs.enable3D { Prefs.enable3D = true }
                    })
                    menuDivider()
                    MenuLink(icon: "gauge.medium", title: "胎压详情",
                             note: state.car?.tireText.map { "\($0) bar" } ?? "") {
                        TireDetailPage()
                    }
                    menuDivider()
                    MenuLink(icon: "square.grid.2x2.fill", title: "桌面小组件", note: "") {
                        WidgetStatusPage()
                    }
                    menuDivider()
                    MenuLink(icon: "bell.badge.fill", title: "充电提醒", note: "") {
                        ChargeReminderPage()
                    }
                    menuDivider()
                    MenuLink(icon: "road.lanes", title: "行程记录", note: "GPS轨迹") {
                        TripHistoryPage()
                    }
                    menuDivider()
                    MenuLink(icon: "chart.bar.fill", title: "用车统计", note: "估算") {
                        UsageStatsPage()
                    }
                }.card()
                sectionTitle("设置")
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.clockwise.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(Theme.mint)
                            .frame(width: 36, height: 36)
                            .liquidGlass(cornerRadius: 10, tint: Theme.mint.opacity(0.16))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("主页自动刷新").font(.body)
                                .foregroundColor(Theme.ink)
                            Text(autoRefresh ? "停留主页每5秒刷新，耗电快可关"
                                             : "已关，主页靠手动刷新")
                                .font(.caption2).foregroundColor(Theme.ink3)
                                .lineLimit(1)
                        }
                        Spacer()
                        Toggle("", isOn: $autoRefresh)
                            .labelsHidden()
                            .tint(Theme.mint)
                            .toggleBounce(autoRefresh)
                            .accessibilityLabel("主页自动刷新开关")
                    }.padding(.vertical, 10)
                    menuDivider()
                    HStack(spacing: 12) {
                        Image(systemName: "bolt.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(Theme.mint)
                            .frame(width: 36, height: 36)
                            .liquidGlass(cornerRadius: 10, tint: Theme.mint.opacity(0.16))
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text("打开软件提前唤醒").font(.body)
                                    .foregroundColor(Theme.ink)
                                Button { showPreWakeInfo = true } label: {
                                    Image(systemName: "exclamationmark.circle")
                                        .font(.system(size: 15))
                                        .foregroundColor(Theme.ink3)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("预唤醒功能介绍")
                            }
                            Text(preWake ? "已开 · 解锁更快" : "已关 · 默认关")
                                .font(.caption2).foregroundColor(Theme.ink3)
                                .lineLimit(1)
                        }
                        Spacer()
                        Toggle("", isOn: $preWake)
                            .labelsHidden()
                            .tint(Theme.mint)
                            .toggleBounce(preWake)
                            .accessibilityLabel("打开软件提前唤醒开关")
                    }.padding(.vertical, 10)
                    .alert("打开软件提前唤醒", isPresented: $showPreWakeInfo) {
                        Button("知道了", role: .cancel) {}
                    } message: {
                        Text("原理：车已锁时，打开软件会静默重发一次锁车，提前把车辆 TBOX 唤醒，之后点解锁、开空调不用再等休眠唤醒。\n\n代价：每次打开多发一次指令，多耗一点电瓶。\n\n防误锁：已解锁、状态不明时绝不发送，不会把车锁上。默认关，自己决定开不开。")
                    }
                    menuDivider()
                    MenuLink(icon: "button.programmable", title: "操作按钮切换锁车",
                             note: toggleLockFast ? "提速已开·绑定说明" : "提速已关·绑定说明") {
                        ActionButtonPage()
                    }
                    menuDivider()
                    MenuLink(icon: "antenna.radiowaves.left.and.right.circle.fill",
                             title: "靠近雷达", note: "试运行·默认关") {
                        ProximityRadarPage()
                    }
                    menuDivider()
                    MenuLink(icon: "gearshape.fill", title: "外观与关于", note: "") {
                        SettingsPage()
                    }
                    menuDivider()
                    MenuLink(icon: "list.bullet.rectangle", title: "原始状态码", note: "") {
                        RawStatusPage()
                    }
                    menuDivider()
                    Button { showGuide = true } label: {
                        menuRow(icon: "hand.wave.fill", title: "新手引导", note: "功能介绍")
                    }
                    menuDivider()
                    MenuLink(icon: "megaphone.fill", title: "使用提示", note: "") {
                        NoticePage()
                    }
                    menuDivider()
                    MenuLink(icon: "doc.text.fill", title: "免责声明", note: "") {
                        DisclaimerPage(accepting: false) {}
                    }
                    menuDivider()
                    MenuLink(icon: "arrow.down.circle.fill", title: "检查更新与日志",
                             note: updater.currentVersionText) {
                        ChangelogPage()
                    }
                }.card()
                Button(role: .destructive) { state.logout() } label: {
                    Text("退出登录").frame(maxWidth: .infinity).padding(.vertical, 14)
                }
                .liquidGlass(cornerRadius: 16, tint: Theme.socLow.opacity(0.35), interactive: true)
                Text("W控车 · 非官方应用，个人自用。")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .frame(maxWidth: .infinity)
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.bg.ignoresSafeArea())
        .sheet(isPresented: $showGuide) {
            OnboardingGuideView { showGuide = false }
        }
    }
}

// MARK: - 操作按钮页（绑定说明 + 提速开关合并一页，v1.5.93）

struct ActionButtonPage: View {
    @AppStorage("toggleLockFast") private var toggleLockFast = false
    @State private var showToggleFastConfirm = false
    var body: some View {
        DetailPage(title: "操作按钮切换锁车") {
            VStack(alignment: .leading, spacing: 10) {
                Text("绑定说明").font(.headline).foregroundColor(Theme.ink)
                Text("机型和系统要求：操作按钮需 iPhone 15 Pro、15 Pro Max 及以后带操作按钮的机型，系统 iOS 17 以上。没有操作按钮的旧机型用不了这个绑法，可以用桌面小组件或快捷指令锁车解锁。")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                Text("绑定方法：打开 iPhone「设置→操作按钮→快捷指令」，选 W控车的「锁车/解锁切换」。之后长按操作按钮即可切换锁车/解锁。")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                Text("提醒：绑了之后操作按钮就不再是静音键；车休眠时解锁会慢几秒，是车辆唤醒的原因，别连按。手机在口袋里按没反应是苹果防误触，要长按久一点。")
                    .font(.subheadline).foregroundColor(Theme.ink2)
            }.frame(maxWidth: .infinity, alignment: .leading).card()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("切换提速").font(.body).foregroundColor(Theme.ink)
                        Text(toggleLockFast ? "已开 · 记住状态直接发" : "已关 · 先查云端再发")
                            .font(.caption2).foregroundColor(Theme.ink3).lineLimit(1)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { toggleLockFast },
                        set: { on in
                            // 开启先弹说明确认，取消保持关；关闭直接关
                            if on { showToggleFastConfirm = true }
                            else { toggleLockFast = false }
                        }))
                        .labelsHidden().tint(Theme.mint)
                        .toggleBounce(toggleLockFast)
                        .accessibilityLabel("操作按钮切换提速开关")
                }
                Text("默认模式（关）：每次按先查云端真实锁状态再发反方向指令，慢一点但方向准，用官方软件或车钥匙锁过也不影响。\n提速模式（开）：按软件记住的最新锁状态直接发，跳过查云端、更快；记住的状态超过一天或对不上时自动回退查云端。")
                    .font(.caption).foregroundColor(Theme.ink3)
            }.frame(maxWidth: .infinity, alignment: .leading).card()
            .alert("操作按钮切换提速", isPresented: $showToggleFastConfirm) {
                Button("取消", role: .cancel) {}
                Button("知道了，开启") { toggleLockFast = true }
            } message: {
                Text("原理：以前每次按操作按钮，都要先查一次云端锁状态再发指令，慢一截。开启后，软件记住上次锁没锁（软件里、小组件、快捷指令锁的都算数），按下直接发反方向指令，跳过查云端这步，更快。\n\n风险：如果你用官方软件或车钥匙锁了车，这边记住的状态不知道，可能还是旧的，下一次按就可能发反方向——比如你想解锁，它却发了上锁。车辆确认后状态会自动纠正，再按一次就对了。\n\n和官方软件的冲突：官方软件和车钥匙改的锁状态，这边没法实时知道，所以两边混着用就容易对不上。\n\n建议：平时只用 W控车锁车解锁的人再开；经常用官方软件或车钥匙的，建议保持关闭，关着时每次先查云端，慢一点但方向准。")
            }
        }
    }
}

// MARK: - 检查更新与更新日志合并页（跟随聊天进度写：问题/改法/原理，未实测的如实标注）

struct ChangelogPage: View {
    @EnvironmentObject var updater: UpdateChecker
    private let entries: [(String, String, String)] = [
        ("v1.5.178", "2027-01-02", "车库回退上一版构图，手动调整恢复。问题：1.5.177 改装车间车竖向后车头太大贴脸、玻璃盒车又缩太小，越改越丑。改法：车库构图整体回退到 1.5.176 的样子，177 的竖向大车头不要了。手动调整权限恢复，自己挪：单指拖动转角度、双指捏合调大小、双指拖动挪位置，车底阴影跟着位置和大小一起动。挪好后长按车模锁定，震一下并提示已锁定；红鸟、改装车间、玻璃展柜三个场景分别锁定、分别记住，切场景自动切到该场景锁定的样子，下次打开也一样。再调再长按一次就覆盖该场景锁定；点复位按钮或双击车模，回到该场景锁定的样子（没锁过回默认构图）。改装车间场景车抬升放在双柱举升机上，托臂托住车底、车轮离地，阴影留在地面，举升机跟着手动位置一起动。待实机确认：举升机托得对不对位、三场景分别挪好锁定后切来切去不串、重开软件还在、阴影跟得上不脱节。"),
        ("v1.5.177", "2027-01-02", "车库照效果图改好：车间车真竖向、车底实阴影。问题：改装车间说好竖向停，车还是横着的；所有场景车子底部都看不到阴影，车像飘在地面上；玻璃盒车位置和玻璃反光也不对。根源查清了：车间车头朝向角度写反了，写的是纯侧面角度，所以怎么调都是横停；地面阴影宽度只有车宽的一半，又被柔边化没了。改法：车间车头转到朝外略带侧面，车身往车间深处竖着停，居中过道；地面阴影按车宽压满一整片实影，紧贴车底；玻璃盒车再收小居中，四轮离发光线留边，右侧和车尾玻璃反光加深。进包前已出合成预览自查构图。固定构图不变，车库页仍不能手动调。待实机确认：车间车竖向、车底阴影压得住、玻璃盒居中不压线、玻璃反光看得见。"),
        ("v1.5.176", "2027-01-02", "玻璃盒左后轮不压线、玻璃补反光，日式停车场删掉。问题：玻璃展柜里左后轮压着展台发光线，右侧和车尾后面的玻璃一片死黑、没有反光，看着不像玻璃；日式停车场场景不要了。改法：展柜车再上移一点、略缩小，阴影跟着上移贴轮线，四个轮子都在发光框内不压线；右侧玻璃和车尾后方玻璃各补一道斜向反光，顶部再映一条天花灯带。车库背景删掉日式停车场，只剩红鸟车库、改装车间、玻璃展柜三张轮换，原来选的是日式停车场的自动回红鸟，选车间/展柜的不受影响；改装车间车改竖向停放，车头朝外略带侧面，居中停在光池里，阴影跟着收窄；车子底部再压一层整车实影，贴地不飘。固定构图不变，车库页仍不能手动调。待实机确认：左后轮离开发光线、右侧和车尾玻璃反光自然不假、背景只剩三张、改装车间车竖向停放顺眼、车底阴影压得住。"),
        ("v1.5.175", "2027-01-02", "车库背景重新生成干净图、玻璃盒车居中。问题：上一版把停车线涂抹擦掉，地面留下一片糊痕，看着太粗糙；玻璃盒里车位置也不对，偏右偏前贴着盒子前沿。改法：红鸟、日式停车场、改装车间三张背景整张重新生成，地面天生没有停车线、没有涂抹痕迹，红鸟眼睛、黄色缴费机、楼梯工具墙都还在，车停地面光池中心、整车淡淡黑影不变；玻璃展柜背景原样保留，车左移回正、上移一点，调到盒内左右和深度都居中，完整落在展台发光框里。固定构图不变，车库页仍不能手动调。待实机确认：三场景地面干净无糊痕、玻璃盒车居中。"),
        ("v1.5.174", "2027-01-02", "车库停车线去掉、玻璃盒车收回盒内。问题：四个场景地上的停车线框怎么对都别扭，车停进去总像压线；玻璃展柜上一版车前移过头，前轮跑出盒子前沿；总里程标签还换行。改法：红鸟、日式停车场、改装车间三张背景前景停车线全部擦掉，只剩干净地面，车停在地面光池中心、整车淡淡黑影不变；玻璃展柜保留完整玻璃盒和展台发光框，车往回收、略缩小，完整落在盒内；总里程标签单行显示。固定构图不变，车库页仍不能手动调。待实机确认：三场景地面无停车线不留痕、玻璃盒车完整在盒内、总里程单行。"),
        ("v1.5.173", "2027-01-02", "车库展柜车前移、地面影子补齐。问题：玻璃展柜里车太靠后、贴着后壁，侧面和后面没有车子影子；日式停车场车位线方向和车子不一致，车像横停在竖车位里；所有场景地面都看不到车子阴影，车像飘着；总里程数字还会换行。改法：展柜车往前挪到盒子前半段、略放大；停车场背景车位线重画成和车子同方向的横向车位，旧线擦掉；四个场景地面整车黑影加深，车身两侧和车尾后方各补一层影子；总里程单行显示不换行。固定构图不变，车库页仍不能手动调。待实机确认：展柜车位置、侧面后面影子、停车线方向、地面阴影、总里程单行。"),
        ("v1.5.172", "2027-01-02", "车库按停车线框停进框里。问题：上一版四个场景车还是没停进地上的停车线框，轮子压着框的前线、车头还越出侧线，看着像停在框外。改法：照每张背景地上线框的位置逐个对——车再缩小、上移进框内，四个轮子都在框里、离前线留一截边不压线；日式停车场车右移，车头收进左侧白线内；红鸟车右移上移，前轮收回黄色框内；改装车间车上移离工位前线留边；玻璃展柜车右移上移，完整落在盒内发光框里。车头朝向略收、更顺着框的前线。车底整车淡淡黑影跟着轮线一起上移收窄。固定构图不变，车库页仍不能手动调。页面数字全部统一成加粗斜体：续航、百分比、温度、总里程、刷新时间、车型里的数字一个字体。待实机确认：四场景车都在停车线框内、轮子不压线、数字字体统一。"),
        ("v1.5.171", "2027-01-02", "车库回退上一版构图，车放进车位里。问题：1.5.170 越改越丑，四个场景车都没放在车位里面，玻璃展柜的透明盒也变了样、车头出了框。改法：回退 170 的逐场景朝向，车头统一左前四分之三；玻璃展柜改回之前完整玻璃盒的样子，盒体完整入画，车缩小完整停在盒内展台发光框里；其余三个场景车都缩小，分别停进红鸟黄色车位框、日式停车场中间白线车位、改装车间工位白线内，车头车尾不压线。车底整车淡淡黑影跟着缩小。固定构图不变，车库页仍不能手动调。待实机确认：四场景车都在车位/盒内、大小顺眼不贴边。"),
        ("v1.5.170", "2027-01-02", "车库每场景车模单独适配。问题：上一版四场景车模大小位置朝向几乎同一个样子，展柜车太大前轮压出台面前沿、车间车太满贴边、红鸟车头贴左边缘。改法：每个场景单独调——红鸟车略小车头留空；日式停车场车小一号右移进右侧白线车位、车头顺车位斜向；改装车间车缩小右移停工位线内；玻璃展柜车明显缩小上移，完整落在展台发光框内。阴影位置宽度跟着各场景轮线走。固定构图不变，车库页仍不能手动调，切背景自动切到该场景样子。待实机确认：四场景车都在各自车位/展台里、大小位置顺眼不贴边。"),
        ("v1.5.169", "2027-01-02", "车库背景按车模透视重构、每场景固定构图。问题：四张实景背景和车模透视光影对不齐，日式停车场和玻璃展柜尤其不适配，展柜车放小了空、放大了出柜，其他场景车放进去也奇怪。根源：背景照片各自的相机角度、地平线、地面透视和3D车模不是一套，硬贴永远像悬空贴图。改法：四张背景按车模相机同一套几何重做空场景——地平线统一、地面占下六成、车位和展台居中、顶光池落在车位中心；车大居中、整车底部淡淡黑影。每个场景车模大小、位置、车头朝向固定写死，切背景自动切到该场景构图；车库页取消手动旋转、捏合调大小和长按锁定，避免调乱后和背景脱节（3D页照常可转可缩放）。旧锁定视角不再生效。进包前已用车图合成四张预览自查：车都在车位/展台内、轮子落地。待实机确认：四场景融合不悬空、展柜车完整在框内、切背景构图自动对齐。"),
        ("v1.5.168", "2027-01-02", "车库照效果图重构图、车底整片淡淡黑影。问题：玻璃展柜里车太小、柜子被裁得框不住，轮子下面两团轮胎印太丑；大数字页车图裁剪已修好。根源：背景图是横图，场景区是竖的，铺满时左右被裁掉一半，柜体和台面发光框都露不全。改法：四张背景重构成竖版完整构图——玻璃柜完整框住、台面发光框完整，日式停车场缴费机和车位线、改装车间楼梯工具墙、红鸟眼都在画面里。车放大居中、左前四分之三停在场景中心，展柜停展台中心。轮胎印小阴影全删，车底改整车一层淡淡黑影倒影，整车轮廓柔和渐隐进地面。旧的锁定视角作废一次，按新构图显示，调好可重新长按锁定。待实机确认：四张背景车大居中融合、展柜柜体完整、车底一整片淡淡黑影不飘。"),
        ("v1.5.167", "2027-01-02", "大数字主页车图完整不裁剪。问题：胎压旁车图车尾还是被裁，1.5.164 缩小图框没生效。根源查清：显示是等比适配、本来不裁切，裁的是以前保存自定义车图时快照距离太近，车尾在存下的图里就没了，缩框救不回来。改法：旧的裁尾车图自动作废，主页先回默认完整白车图；保存快照再拉远并加校验，整车没完整入画就不存、提示重试，不再存裁尾图。想要迷彩等自定义车图，在车库页或3D页点一次保存车图重新存即可，整车完整。待实机确认：大数字页车图整车完整、重新保存后自定义车图不裁尾。"),
        ("v1.5.166", "2027-01-02", "车轮阴影贴轮。问题：玻璃展柜里轮子下面还是没有阴影，车像浮在台面上——整车阴影中心落在轮子下方，掉到展台暗色前脸里看不见，场景接触阴影又太散，轮下没有实影。改法：四张背景的整车透黑阴影整体上移到轮子底线并压实，亮台面也看得见；前后轮正下方各加一团接触阴影；3D 场景里四个轮子位置也各加一团实影，跟着车开出、转角度一起走，离开车库页自动撤掉不影响 3D 页。待实机确认：四张背景轮子下面都有明显阴影、车压在地面上不飘。"),
        ("v1.5.165", "2027-01-02", "车库背景车落地融合。问题：换了真实场景背景后，车像悬在空中——四张背景地面透视不一样，车却共用一个位置，车底阴影还固定在场景最下面，和轮子脱开，日式停车场、改装车间、玻璃展柜都飘。改法：每张背景单独对车位——日式停车场车下移进右边车位框、背景横移让车位线对准车；改装车间车居中停进车位线里；玻璃展柜车停在展台台面上；红鸟保持原位。透黑阴影改贴轮子底下，不再飘在场景底部；场景里的接触阴影也加实，跟着车走。光色按场景融：停车场和车间给车身加暖光、展柜加冷白光、红鸟带一点红，地面光晕漫到车底，车不再像贴图。待实机确认：四张背景车轮都贴地、阴影在轮下、光色不洗白车漆。"),
        ("v1.5.164", "2027-01-02", "车图完整、背景换真实场景、涂装卡抠透明、去掉倒影。问题：大数字页右下车图被右边缘裁掉显示不全；车库背景青龙白虎、锦鲤、水墨太丑；下面一排涂装卡车图连米色背景都没抠，选中黄底和对勾也显示不全；车模底部倒影看着怪。改法：大数字页车图框收窄到整列放得下，整车完整显示。背景保留红鸟，其余三张换成真实场景——日式停车场、改装车间、玻璃展柜，点涂装行右上按钮切换。涂装卡 S5/T5 十四张全部抠成透明底完整车身，选中时黄底衬车图、名字变白条黑字、对勾完整显示。车模底部镜像倒影整套去掉，只留一点点透黑接触阴影贴地。待实机确认：大数字页车图完整、三张新背景观感、涂装卡选中看得清、车底只有淡淡阴影不飘。"),
        ("v1.5.163", "2027-01-01", "涂装卡车图重做、车库背景换新。问题：下面一排涂装卡抠图把车身抠没了，选中时黄色底又把车图冲得看不清；背景除红色鸟那张外，蓝眼、绿龙、紫虎太丑。改法：S5六种和T5七种涂装卡全部重新裁出完整车身图，不再抠透明，车身完整显示；选中只加黄色边框和黄色名字，不再黄底。背景保留红鸟，其余三张换成青龙白虎（左青龙右白虎）、锦鲤海浪、水墨山水，点涂装行右上按钮切换。待实机确认：涂装卡车身完整、选中看得清、三张新背景观感。"),
        ("v1.5.162", "2027-01-01", "车模位置固定、按键音调小。问题：双指按住能把车模拖着跑，位置不固定不好用；按键音太大、吵，不够机械清脆。改法：取消双指拖动挪位置，车模位置固定在画面里，只留单指拖动转角度、双指捏合调大小，调好长按锁定大小和角度，下次打开、点复位都按锁定的显示，旧版锁过的位置作废。按键音音量压到约三分之一，换成更短更清脆的金属开关咔哒声，仍跟随手机静音。待实机确认：双指拖动不再挪车模、长按锁定大小角度生效、按键音不吵且有机械感。"),
        ("v1.5.161", "2027-01-01", "T5涂装卡换T5车模。问题：切到T5后车库页下面一排涂装卡还是S5车图，和上面的T5车模对不上。改法：用T5七种彩绘截图抠出T5车身图（原车漆、幻彩渐变、赛道条纹、丛林迷彩、星空、火焰、极光波纹），切T5显示T5卡、切S5显示S5卡。待实机确认：T5涂装卡车图对、边缘干净。"),
        ("v1.5.160", "2027-01-01", "音效换机械感。问题：上一版系统音效难听，像提示音不像按键。改法：不用系统声音，改成合成的机械咔哒声——按下一下、弹回一下，像实体拨杆开关；点击、切换、页面三种深浅不同，仍跟随手机静音。待实机确认手感和音量。"),
        ("v1.5.159", "2027-01-01", "车库车模可以自己调、长按锁定。问题：默认大小位置角度不合每个人喜好。改法：单指拖动转角度、双指捏合调大小、双指拖动挪位置，调好后长按车模锁定，震一下并提示已锁定；之后每次打开车库页、点复位都按锁定的样子显示，再长按一次可更新锁定。背景切换改只点涂装行右上背景按钮。另外删掉右侧3D按钮，和分类行外观内饰重复，进3D只走外观内饰。待实机确认：长按锁定后重开软件仍是锁定样子、双指挪位置不和缩放打架。"),
        ("v1.5.158", "2027-01-01", "加点击和切换效果音效。按钮点击、涂装和背景切换、页面切换都有轻音效，跟随手机静音，静音时不出声。待实机确认音量合适不吵。"),
        ("v1.5.157", "2027-01-01", "车库车模默认大小角度调整。问题：车模默认太大、角度太正。改法：照截图改小（车宽约屏宽55%）、居中偏右下，默认左前侧面角度，点复位也回这个大小角度。待实机确认。"),
        ("v1.5.156", "2027-01-01", "倒影加深。问题：车模倒影亮得像空车壳、边缘硬，看着怪。改法：倒影颜色压深、加柔边暗晕，阴影过渡柔和，照预览图自然倒影融进地面。待实机确认。"),
        ("v1.5.155", "2027-01-01", "3D按钮挪位置。问题：3D按钮在顶部刷新下面多占一排，标题行变高、页面被压缩，分类按键盖到车模。改法：3D按钮挪到右侧按钮列保存按钮下面，顶部只留风格和刷新两个按钮，页面恢复原比例不压缩。待实机确认。"),
        ("v1.5.154", "2027-01-01", "车库背景恢复同风格。问题：1.5.152的城市夜景等背景太丑、布局压缩也不要。改法：删掉豪华展厅、城市夜景、霓虹隧道，布局恢复原样，只保留3D字样按钮；背景只换图案，新增蓝眼、绿龙、紫虎三张同车库风格变体，点背景按钮或长按场景切换，其他不动。待实机确认。"),
        ("v1.5.153", "2027-01-01", "车库页右上进车模按钮调整。问题：立方体图标看不出是进3D车模。改法：按钮对齐在刷新按钮正下方，图标换成3D字样，一眼能认。待实机确认。"),
        ("v1.5.152", "2027-01-01", "车库页上移压缩加多背景。问题：涂装卡名字被底部导航挡住。改法：场景区缩高、间距压缩、底部留白，名字完整露出；背景新增豪华展厅、城市夜景、霓虹隧道三张，点涂装行右上背景按钮或长按场景切换，记住选择。待实机确认。"),
        ("v1.5.151", "2027-01-01", "3D车模页默认角度改左前。问题：进3D页车头朝右前，和车库页方向不一致。改法：进3D页默认左前45°、车头朝左前，复位（双击/复位按钮）也回这个角度。待实机确认。"),
        ("v1.5.150", "2027-01-01", "车模拖动俯仰角限位。问题：车库页上下拖车模能翻成俯视看车顶，角度乱。改法：车库页俯仰只在眼平附近小范围动，左右旋转照旧；3D页保留上下转但不翻过头。待实机确认。"),
        ("v1.5.149", "2027-01-01", "进3D页车模方向修正。问题：从车库进3D页车模方向不对、还会闪一下。改法：共用车模加归属锁，被盖住的车库页刷新不再抢相机；换页时先把相机和车位置摆正（车头朝右前默认方向）再显示，关掉残留动画，不闪不跳。返回车库自动恢复开出动画。待实机确认。"),
        ("v1.5.148", "2027-01-01", "车库页开出动画方向修正加实倒影。问题：车从左边跑出来（方向反了），车底没倒影像飘在空中。改法：开出起点改到右后方远处，车小小地慢慢开上来放大到默认位置停住；恢复实倒影，车身轮廓倒影压扁贴地、颜色跟车漆同步，座椅内饰不透出来，再加接触阴影，车扎实落地。待实机确认。"),
        ("v1.5.147", "2027-01-01", "车库页三处调整。车身涂装排最后一张改成自定义卡：点一下选相册图片，直接贴到车模上作车衣，和3D页相册图同一份、两边同步，选过的图卡片上能看到。涂装行右上彩绘入口删掉，不再重复。顶部刷新按钮下方加3D车模入口，点进3D页。待实机确认。"),
        ("v1.5.146", "2027-01-01", "车库页三处修正。开出动画照 Yard 的图改：车从右后方远处小车慢慢开上来，放大到默认大小位置停住，约两秒半；底部镜像倒影去掉（透座椅不好看），只留实接触阴影贴地；左上续航数字和电量百分比换硬朗斜体运动字，不再圆润。待实机确认。"),
        ("v1.5.145", "2027-01-01", "车库页快捷排删掉充电口。远程开/关充电口控制不了，留着只能弹说明，还和分类行充电入口重复。快捷排只剩车门、后备箱、寻车、空调四等分，竖线分隔；看充电只走分类行充电。待实机确认。"),
        ("v1.5.144", "2027-01-01", "修车库页快捷按钮三处。充电口点按不再跳充电页面：远程开/关充电口指令还没核实，改弹明确说明，不假装能控、不猜指令，弹窗里留充电页入口。后备箱弹窗改深色实底白字，毛玻璃浅底灰字看不清的问题没了。空调点按进空调设置页面，不再直接开空调。待实机确认。"),
        ("v1.5.143", "2027-01-01", "车库页开出动画重做，照参考视频：进页面车从远处小、车头朝前慢慢开近，逐渐转到左前45°停住，约两秒减速缓停，阴影同步放大，明显可见不再一闪而过，只进车库页播一次。白色车头光再压一点，不过曝。待实机确认。"),
        ("v1.5.142", "2027-01-01", "车库页照参考图风格：分类行四钮方角机械边框等宽等高；快捷排去掉更多，车门充电口后备箱寻车空调五等分竖线分隔无方框图标统一；右侧去掉进3D按钮只留车灯复位保存，进3D只走外观内饰；倒影降到极淡只留车身轮廓不映座椅。修3D页滑动旋转被扯回默认角度，转到哪停哪；车库光影对齐3D页正常色，去掉额外染色打光，车漆不再发粉过亮。待实机确认。"),
        ("v1.5.140", "2027-01-01", "车库页开出动画加串页修复。进车库页车模从场景深处开出、减速停到默认位置，约一点二秒，只播一次不影响拖动旋转；车身红色光晕去掉，车底接触阴影加实、轮胎贴地不飘；续航数字和电量百分比换斜体粗字；复位按钮恢复大小位置角度默认。修车库与3D页共用车模串页：进3D页重置相机和背景不再巨大白闪，返回车库恢复车库背景光影和相机默认不再变黑变小反向；保存车图修好，个人签名没有共享容器时存进软件目录也算成功，不再误报保存失败。待实机确认。"),
        ("v1.5.138", "2027-01-01", "车库页修正：选原车漆车模恢复白色（之前残留绿色车漆）；地面倒影恢复淡淡一层贴地，不再透视；快捷按钮一排照效果图每个加深色底细边框；彩绘卡编号已去掉。待实机确认。"),
        ("v1.5.137", "2027-01-01", "车库页彩绘卡去掉左上角编号。卡片只留车图和名字，画面更干净。待实机确认。"),
        ("v1.5.136", "2027-01-01", "车库页车模灯光降下来。问题：灯太亮、涂装颜色失真，黄黑火焰过曝发白。改法：轮廓光、顶部灯条、红色氛围光和环境反射全部降低，曝光下调，红光不再染车身，恢复车漆本色。3D 页光影不变。待实机确认颜色真实不过曝。"),
        ("v1.5.135", "2027-01-01", "照标注修车库页四处。底部倒影去掉，只留车底接触阴影，不再透视骨架。左侧数据面板缩小，照效果图比例。快捷按钮一排去掉边框卡底，图标加文字直接排。涂装卡去掉名字前小色块，只留名字完整显示。待实机确认。"),
        ("v1.5.134", "2027-01-01", "修车库页实机三处。地面倒影太强像透视骨架：透明度降到淡淡一层并压扁贴地，只留影子。彩绘卡名字被截断：卡片加宽、字号减小，赛道条纹/丛林迷彩/极光波纹完整显示。车顶轻微压数据面板底部：车模再下移一点完全避开。待实机确认倒影自然、卡名完整、车不压面板。"),
        ("v1.5.133", "2027-01-01", "修打包编译错误。上一版车库顶部灯条聚光用了一个系统没有的属性，打包直接失败没出包；这版去掉该属性，灯光边缘柔和过渡改由聚光内外角度差自然形成，效果口径不变，其余和上一版一样。待打包成功后实机确认车库页比例和光影。"),
        ("v1.5.132", "2027-01-01", "车库主页按定版预览图逐项量比例对齐。量图口径：场景区占屏高约五成二，左上数据面板宽约四成二屏宽、车型名和续航数字放大，锁徽标加黄色左杠，右侧圆钮直径约百分之九点五屏宽、右上双钮起头其下单列，车模宽约八成六屏宽、车顶落在数据面板下方不遮挡，分类行压扁贴场景底部，快捷行去掉卡片底图标放大，涂装卡改一排五张半、卡图用抠出的真车身图。底部导航仍是软件的车辆/更多（预览图是四栏，和软件结构不同，不硬套）。待实机确认逐项像不像预览图。"),
        ("v1.5.131", "2027-01-01", "车库主页按 Yard 纠正修比例和涂装卡，再调光影贴近定版预览。比例：车模缩小并右移下移，完全避开左上数据面板，车在面板下方右侧，不再和面板遮挡。涂装卡：不再自绘涂装，底部每张卡的车图换成从 3D 页彩绘截图里抠出的真车身图（幻彩渐变、赛道条纹、丛林迷彩、星空、火焰、极光波纹各一张，原车漆是白车图），静态显示，点选换彩绘照旧。光影只动车库页、不动 3D 页：加后上轮廓光勾车顶车尾线条、轻微红色氛围光融背景墙绘、顶部灯条聚光和环境灯带让车漆有展厅长条反光、地面加镜像倒影、曝光压一点白车不过曝、暗部留层次。待实机确认：车与面板不再遮挡、涂装卡车图对不对、光影像不像预览、进 3D 页光影恢复原样。"),
        ("v1.5.130", "2027-01-01", "修车机探针扫码同步「探针返回的数据看不懂」。问题：探针个别轨迹点带 NaN 等非法数值时整包数据解不开，838 个点一个坏点全军覆没，红字也不说卡在哪一步。改法：手机端逐点容错解析，坏点跳过、好点照常导入，旧探针输出的非法数值先清洗再解析；失败红字写明卡在确认探针还是拉轨迹点、收到多少字节、HTTP 错误码。探针 APK 同步升 0.1.1：输出前清洗非法数值为 null、大响应分块写防截断、状态页按钮按真实服务状态显示（未运行就显启动记点）。下载链接已换新版。待实机确认：连车机热点扫码同步成功、导入点数和行程对得上。"),
        ("v1.5.129", "2027-01-01", "车库主页对照定版预览修观感。左上数据面板改深色半透明实底加顶部白线，文字不再透出背景、看得清；彩绘卡选中是黄底黄框加底部白条打勾、没选中深灰底，卡里车图图案叠加变淡、保留车身细节不再是纯色剪影；车模脚下加接触阴影压住地面，不再像浮在背景上；分类行按钮改深色半透明底。车模默认角度和大小不变。待实机确认：面板可读、彩绘卡选中态和车图细节、阴影自然。"),
        ("v1.5.128", "2027-01-01", "修车库主页实机录屏的四个问题。从 3D 页返回车库后车模消失只剩背景：车库和 3D 页共用同一台车模视图，进 3D 页时被那边拿走、回来没挂回，现在每次回到车库页强制重新挂载，车模恢复显示。左上数据面板车型名被顶部裁掉一半、分类行被场景底部挡住只剩边：车模下移的留白把场景框撑高了、上下一起被裁，改成不占布局的偏移，面板下移完整显示、分类行完整露出可点。彩绘卡里车图上下双层重影：图案层改成与车图同尺寸同位置对齐着色，只剩一层。车模默认左前 45 度和大小不变。待实机确认：进出 3D 页车模都在、面板和分类行完整、彩绘卡无重影。"),
        ("v1.5.127", "2027-01-01", "车库主页对照参考图调比例：场景全幅铺满不再是带边框的卡片，车模区更高、车模放大占满宽度车头朝左前，数据面板半透明浮在左上，分类行贴在场景底部；下面彩绘卡放大到一排露三张半，卡里车图更大、底部白条带色块和名字，选中黄底黄框打勾。待实机确认：车模大小角度、轮子压地面标线、整页比例像不像参考图。"),
        ("v1.5.126", "2027-01-01", "修车库主页整页横向溢出。问题：背景图按高度缩放后宽度超出屏幕，把整页撑宽，左边数据面板和下面几排按钮都被裁掉。改法：背景图改成在固定区域内铺满裁剪，不再撑宽页面；分类行四等分、快捷行六等分严格在屏幕宽度内，彩绘卡只在自己那一排里横滑。车模默认改回左前 45 度（车头朝左前）并放大占满。待实机确认：整页不再被裁、数据面板完整、车模角度大小对。"),
        ("v1.5.125", "2027-01-01", "车库主页右侧竖排按钮改成 3D 相关，不再和下面分类、快捷行重复：车灯开关（开关 3D 车模车灯）、旋转复位（车模回到前 45 度）、保存车图（保存当前车模图为主页和小组件车图）、进 3D 页。下面寻车、空调、后备箱、定位入口不变。"),
        ("v1.5.124", "2027-01-01", "修车库主页和预览的差距：车库背景换成真场景图（墙面涂鸦、红色工具柜、反光地面），不再是空线条；车模放大到占满车模区、前 45 度平视居中偏下压地面，不再是俯视小车；底部彩绘卡缩小到一排露五张半，卡里放 S5 车图缩略叠彩绘图案，不再是纯色大块。其余布局、数据、按钮和 v1.5.123 一样。待实机确认车模大小角度、背景观感和彩绘卡。"),
        ("v1.5.123", "2027-01-01", "主页新增第三种样式「车库」。照 Yard 定版的车库风预览做：暗色车库场景、左上数据面板（续航大数字、电量黄色分段条、车内温度，车外温度云端有上报才显示、没上报改显总里程，不编数）、右上已上锁/未上锁徽标、右侧竖排寻车/空调/后备箱/定位按钮，车模居中是 3D 页同一台车、能拖动旋转，车底自然阴影没有紫色灯带。底部横排分类入口（外观内饰进 3D 页、充电、车窗座椅进空调页、定位）和快捷行（车门锁、充电口、后备箱、寻车、空调、更多）全接真指令等回执；车灯没有远程指令，不摆假按钮。车身涂装行：亮光/哑光切换膜面，彩绘卡横滑（原车漆、幻彩渐变、赛道条纹、丛林迷彩、星空、火焰、极光波纹）点选直接换车模彩绘，和 3D 页状态同步。样式切换钮轮换大数字→经典→车库，选择记住，旧两种样式保留。待实机确认：车库场景观感、车模大小与拖动旋转和页面滚动会不会打架、数据面板与按钮不重叠、彩绘点选换装、快捷行指令回执、浅色模式下文字可读。"),
        ("v1.5.122", "2026-12-31", "雷达降级，不再当卖点。实测官方账号退出后走远自动上锁稳定，但走回车旁自动解锁受车辆信号标识几分钟就轮换、广播帧稀疏影响，修了几版还是不稳。官方蓝牙钥匙本来就能靠近解锁、走远上锁，是主力；雷达改成走远提醒和补位实验功能。新装默认靠近自动解锁关、远离自动上锁关，远离提醒保留可开；已经设置过的开关不强改，功能代码保留，已开的还能继续用。"),
        ("v1.5.121", "2026-12-31", "再修雷达走回车旁不自动解锁。实测走远自动上锁已成功，走回车旁信号 -64、平滑 -70 明明已过 -71 靠近线，判定却还是未靠近，原因是车辆广播帧稀疏，原来要短时间内攒够 3 帧强信号才算靠近，帧不够就一直不触发。现在最近 6 秒内有 2 次信号过靠近线就算走到车边，单次信号特别强（强出靠近线 6dB 以上）也直接算靠近。防在家误解锁不变：打开软件后的第一次靠近只作基线不解锁、走远一次后回来才自动解锁，标识认回仍保守，解锁前仍查云端真锁状态、真锁着才发。"),
        ("v1.5.120", "2026-12-31", "修雷达标识轮换后靠近不解锁。实测离开自动上锁已成功，但车辆广播标识几分钟就轮换，旧标识变弱到 -90、新标识强信号出现却认不回，判定只看旧标识，走回车旁也不解锁。现在旧标识连续弱于离开线或消失超过 10 秒后，新出现的未命名仅广播候选只要峰值过靠近线、持续扫到 3 秒、是同类最强，就认回成同一台车并立刻用新信号重新判定靠近，满足条件就自动解锁；认回事件会记在技术细节「上次自动动作」里。防误认边界不变：普通打开软件时不认回、打开软件后第一次靠近只作基线，在家不会把别家设备认成车误解锁。"),
        ("v1.5.119", "2026-12-31", "再修雷达远离漏上锁。走远后弱信号还扫得到时，离开确认会被每一帧弱信号重新计时，永远等不到上锁；现在排队后不再重置。刚换选车辆时也会按新车信号峰值判断有没有近过车，走远上锁不被防误锁误挡；在家从未扫到强信号仍不会误锁。雷达页技术细节新增「上次自动动作」，自动解锁上锁成功、失败或被什么挡住都会写明，方便实测定位。"),
        ("v1.5.118", "2026-12-31", "修雷达远离漏上锁和靠近不解锁。走开信号消失时不再依赖判定有没有切过靠近，本次真近过车、走远信号消失且车还未锁就会自动上锁；在家没近过车不会误锁。靠近判定改按最近几秒强信号帧计数，广播稀疏、中间一帧信号弱也不再清零。判定靠近后先查云端真锁状态再发解锁，手动锁后状态没同步也不会漏；被动作间隔挡住的解锁上锁会排队重试，不再直接丢掉。"),
        ("v1.5.117", "2026-12-31", "雷达改成官方钥匙补位。官方钥匙正常就不用开自动解锁，官方经常走到车边没反应的再开，W 只在车还锁着时补发解锁，已解锁不发、不打架。标定找不到强仅广播时，先点一次解锁把车唤醒再看候选。已选车辆后不再显示候选行，免得混淆。"),
        ("v1.5.116", "2026-12-31", "雷达标定页扫描节流不再跳动。附近蓝牙设备多时列表每帧刷新会跳动重叠，车广播稀疏时强信号一闪而过也容易错过。现在列表最多每半秒刷新一次、顺序稳定，每台设备显示当前信号和最近一分钟峰值，标定区顶部还会顶出峰值最强的仅广播候选，点它就能选为车辆（会先确认，不自动选）。站车旁找车标定更容易了。"),
        ("v1.5.115", "2026-12-31", "雷达页「判定调校」默认折叠。这一段信号走势、靠近线、离开线、省电时段设置完大概率不再动，整段摊开太占页面。现在默认只显示标题、当前靠近状态和靠近线/离开线数值，点标题展开，展开后和原来完全一样；每次进雷达页默认折叠。页面更清爽，标定选车不用再往下滑一大截。另外纠正标定引导：实测带名字「可连接」的设备是钥匙连接端点，官方钥匙连上后就停广播，站车旁信号也弱、走到车门就未扫到，不适合测距；引导改回站车旁选信号最强「仅广播」那台，并明确提醒不要选带名字可连接的。"),
        ("v1.5.114", "2026-12-31", "雷达认回逻辑补强。已选车辆有真名字时，名字对上就认回，不再受信号门槛限制；没名字的仅广播设备仍按原来的保守规则认，在家误解锁的防护不变。但实测发现带名字「可连接」的设备是钥匙连接端点，连上就停广播，不适合测距，标定仍应选未命名仅广播那台，引导口径已在 1.5.115 纠正。待实机确认：站车旁置顶实时信号、靠近解锁、走远上锁、在家不误解锁。"),
        ("v1.5.113", "2026-12-31", "行程页新增车机探针同步。车机上装 W车机探针后，开车时探针在车机本地记 GPS 点；手机连上车机热点，打开行程页「车机探针同步」扫车机屏幕上的二维码，就能把点同步回来生成行程，重复的点会自动跳过。同步页下方有探针 APK 的下载链接和安装提示，先把探针装到车机、授权定位并开启服务，才能扫码同步。轨迹只存在手机本地，不同步云端；手机 GPS 记录照常能用。待实机确认：车机探针记点、扫码连接、同步生成行程、路线贴路不偏移。"),
        ("v1.5.112", "2026-12-30", "激活码到期前提醒。问题：激活码大多是 30 天的，快到期时软件里没提醒，车友容易拖到过期进不了软件才发现。改法：到期前 3 天内，每天第一次打开软件弹一次提醒，写清到期日和还剩几天，提醒联系作者续期、拿到新码后去「更多→外观与关于」更换；同一天再打开不重复弹，第二天再提醒一次，续期换新码后按新码重新算。作者码不提醒。新手引导或更新弹窗在场时先让路，关掉后同次打开补弹，不会漏。待实机确认：用快到期的码打开弹提醒、同日重开不弹、次日再弹。"),
        ("v1.5.111", "2026-12-30", "修在家几百米外打开软件误解锁。问题：车停在几百米外，人在家打开软件，突然提示车辆已解锁，预唤醒也是关的。根源：打开软件进前台会全扫描周围所有蓝牙设备，车辆广播是未命名仅广播、没特征，旧逻辑会把附近信号最强的同类设备认回成车（门槛 -78 太松），再叠加后台挂起留下的残留判定，就误判靠近把车解了。改法：打开软件或回前台后，第一次靠近只作基线、不自动解锁，必须先判定一次远离、之后真走近才解锁；回前台先清残留判定和范围保持；空特征认回门槛提到 -65（实测车门边 -61、车内 -54）、须比同类强 8 以上且持续扫到 3 秒，且普通打开软件时不认回，只在打开雷达页标定或后台走近时认；靠近判定须持续 1.2 秒，触发瞬间原始信号也须过线。代价：车辆标识刚轮换时，打开软件本身不会解锁，打开雷达页认回后走开再回来才自动解锁。待实机确认：在家打开软件不再误解锁、正常走近车仍自动解锁、雷达页置顶标签能认回。"),
        ("v1.5.110", "2026-12-30", "雷达加判定调校。借鉴车友版的详细程度，排版按 W控车自己的深浅卡片风格做，不照抄对方版式。靠近线/离开线可以自己调（默认沿用实测 -72/-82，旧灵敏度档位自动迁移），调乱了能恢复默认；卡片顶部是信号走势，看最近 2 分钟信号和两条判定线，站车旁调线心里有数；离开后再等可选 0/3/5/10 秒，信号抖一下不会误报离开；两次动作间隔可选 10/20/60/120 秒，防站车边反复触发；新增省电时段，可设停扫时段（默认 23:00 到 09:00，可跨午夜），时段内完全停扫最省电，期间走近不自动解锁，打开雷达页仍能看信号。新增「远离自动上锁」开关（默认关）：以前走远只发通知提醒、不会自己上锁，开启后判定走远直接云端上锁，不用点通知，上锁成功震一下重的；没成功会发通知点一下重试。待实机确认：调线立刻生效、走势跟信号动、离开等待和动作间隔按设定走、停扫时段内停扫出时段恢复、深浅色观感、走远自动上锁并震动。范围逻辑：只要人还在信号范围内，哪怕没拉车门、车自己超时重锁，也会补解锁保持未锁，不限次数、补的时候不震动不通知打扰；离开范围才停保持并自动上锁（需开远离自动上锁）；坐进车里手动上锁不受影响，雷达不会把手动锁的又解开，下车离开范围后下次走近照常解锁。待实机确认：站车边不拉门几分钟保持未锁、车内手动锁不被解开、走远自动上锁。"),
        ("v1.5.109", "2026-12-30", "经典主页改回原来的。问题：改版后的场景主页太丑。改法：恢复改版前的经典卡片主页——电量大卡加俯视车图、快捷控车四方钮、车况概览和胎压位置卡，数据指令不变；雷达震动提示等其他功能全部保留。待实机确认：经典主页恢复原样、切换风格正常。"),
        ("v1.5.108", "2026-12-30", "雷达靠近震动提示。靠近自动解锁成功手机震两下，远离上锁成功震一下重的，口袋里不用掏出来看就知道解开还是锁上。开关在靠近雷达页「震动提示」，默认开，不想要可以关。待实机确认：靠近解锁震两下、点通知上锁震一下、关开关后不震。"),
        ("v1.5.107", "2026-12-30", "雷达已选车辆标签不再消失。问题：下午标定选好的车，晚上回来信号还在、车也能识别，列表里「已选车辆」标签却没了，还得重新选。原因是车辆蓝牙标识会轮换，软件只记旧标识就认不回同一台车。改法：选车时同时记住广播特征（名字、仅广播、服务和厂商数据），标识变了但特征对得上就自动认回，标签和置顶常显；未命名仅广播这种没特征的，只认信号明显最强的那台，避免误认路人设备。另外已选车辆置顶标示「我的车辆」，点已选会先弹框问是否取消标定，点其他设备会先弹框问是否换选，防误触。待实机确认：隔几小时回来标签还在、置顶显示实时信号、不用重新选，点已选/其他设备都先弹确认。"),
        ("v1.5.106", "2026-12-30", "首次打开指引必须看完。问题：雷达页第一次用很多人搞不懂怎么设置，新手引导也能直接跳过，看完点确认这步缺了。改法：第一次进靠近雷达页，全屏弹出设置指引，三步说清怎么选车、开开关、走开回来测，还有权限和自动解锁风险；必须看够 5 秒，确认按钮才亮，点「我知道了，开始设置」后记住，以后不再弹；雷达页三步卡里能重看指引。软件首次登录的新手引导同样改成全屏、去掉跳过、看够 5 秒才能确认，看完记住不再弹，「更多→新手引导」重看不强制。待实机确认：雷达页首次全屏弹出、5 秒内确认按不动、确认后重进不弹、重看入口能打开。"),
        ("v1.5.105", "2026-12-30", "雷达页已选车辆置顶锁定。问题：标定页设备按信号强弱排，周围蓝牙多（实机 69 台）时已选车辆信号一弱就被挤到下面找不到，离远 30 秒没扫到还会从列表消失。改法：已选车辆单独置顶占第一行，扫得到显示实时信号，离远未扫到也占位显示「已选车辆·未扫到」加最后一次信号和最后扫到时间，靠近自动恢复实时；其余设备排在下面，已选不在下面重复。最后信号会记住，重启软件置顶行还在。点置顶行取消选择，点下面设备换选，判定逻辑不变。另外雷达页简化：顶部加三步引导（站车旁选仅广播最强那台、开自动解锁、走开回来测），做完一步打一个勾；信号数值、判定口径、设备服务和厂商数据这些技术细节默认折叠，点开才看，第一次用不用研究。待实机确认：三步引导打勾、折叠展开、离远置顶占位、靠近恢复实时、周围设备多时置顶不动。"),
        ("v1.5.104", "2026-12-30", "经典主页按官方结构重排，3D 车模挪到主页。问题：上一版场景渐变 AI 味太重、车模方向大小别扭。改法：去掉沙漠海边星空极光场景和渐变，改成官方同款干净结构——标题和续航电量在左上、车模大图居中、下面 4 个圆钮和数据卡；主页车模换成真 3D 车模（和 3D 页同一套，车衣自定义同步），每次打开固定前 45 度、约占屏宽 88%，手指拖动能旋转，双击回正；门窗后备箱开合在主页车模上同步。待实机确认：车模方向大小、拖动旋转与页面滚动会不会打架、深浅色观感。"),
        ("v1.5.103", "2026-12-30", "经典主页整个重做。问题：上一版车模会挡住标题和续航，场景空、不好看，状态胶囊和胎压数字还会换行挤在一起。改法：页面从头排了一遍——标题、续航和车模各占各的位置，车模固定在下半区、拖动能 360° 转，再也挡不到上面的字；沙漠/海边/星空/极光四个场景都重新画了，沙漠有落日沙丘仙人掌、海边有海面浪花椰子树、星空有银河弯月松林、极光有光带雪地，车底阴影和地面反光跟场景颜色走，看着像真停在地上；续航大数字独占一行，充电入口和已上锁/已驻车胶囊另起一行，全页文字都不换行；4 个圆钮长按自定义、胎压小车轮位灯、数据卡、空调行、近 7 天曲线都保留并重新排齐，深色浅色都适配。待实机确认：四个场景观感、车模大小和拖动旋转、长按换按钮、胎压灯联动。"),
        ("v1.5.102", "2026-12-30", "经典主页修丑。问题：实机车模太小、场景空，已上锁胶囊换行，胎压 292 换行。改法：车模放大占场景宽约七成，场景加远景山脊和地面透视线层次，状态胶囊不换行，胎压数字缩小单行。待实机确认：车模大小和场景层次、胶囊胎压不换行。"),
        ("v1.5.101", "2026-12-30", "经典模式主页大改版。顶部换成整片场景：沙漠/海边/星空/极光四选，点右上角图片按钮切换；3D 车模缩小停在场景里，打开软件时从右侧慢慢开到中间，可以拖动 360° 旋转，车底阴影和地面反光跟场景融在一起，车衣颜色彩绘沿用 3D 页自定义。中间 4 个圆形控车按钮长按可以自定义选哪四个。胎压卡中间小车带轮位灯：正常蓝绿、胎压低或过高亮红，开门、开后备箱小车对应位置亮橙。右边数据卡、空调行、近 7 天里程曲线都在。待实机确认：入场动画、拖动车模不跟页面滚动打架、场景切换、按钮自定义、胎压灯联动。"),
        ("v1.5.100", "2026-12-30", "充电上限菜单按不动修好。问题：演示中点充电上限，60%–100% 选项按着没反应、还变灰。原因：演示也走真指令等车辆回执，设置中状态长时间把整个菜单禁用。改法：演示中点选只改本地显示、立刻生效带震动，不发指令；真车点选才发 CMD16 等回执确认，失败回滚不变；菜单不再整体禁用变灰，设置中重复点选自动挡住。待实机确认：演示点选打勾立刻变、真车点选能下发。"),
        ("v1.5.99", "2026-12-30", "雷达车尾补解锁加灵敏度三档。问题：实机站车尾充电口信号只有 -81，判定一直是远，解锁后没拉车门车超时重锁，雷达没补解锁；左后门 -61、车内 -54 都正常。原因：补解锁要求判定已靠近，车尾信号天生弱永远满足不了。改法：补解锁不看靠近判定，解锁后 3 分钟内只要还新鲜扫得到车辆广播（-88 内）且云端确认重锁，就补解锁，最多 3 次，真走远扫不到广播不补；靠近灵敏度加三档，近 -65、中 -72（默认）、远 -78，标定页可选并记住，隔几台车误触发靠新鲜信号和过期作废防住；距离档位文案按实测改，不再写 8 米外误导（车尾就是 -81）。待实机确认：车尾站着重锁后能补解锁、默认中档隔几台车不误解锁、切档立刻生效。"),
        ("v1.5.98", "2026-12-30", "充电上限入口挪位置。问题：上限胶囊压在电量百分比上，挡住数字还显眼。改法（Yard 选 B 款再小一号）：胶囊挪到「电量·未充电」文字下面，比预览再小一号，只写图标+充电上限、不显示百分比，点开才选 60%–100%（当前值菜单里打勾），指令和回滚不变；充电时胶囊在停止充电旁。百分比完整露出。待实机确认：胶囊不挡百分比、点开能选能下发、深浅色看得清。"),
        ("v1.5.97", "2026-12-29", "修靠近雷达隔老远就误解锁。问题：实机隔 4 台车的距离车就自动解锁了；标定页当时实时信号 -98、判定未靠近，平滑信号却还停在 1 分钟前的 -56。原因：平滑信号过期不作废，残留的强信号混进判定，加上靠近门限 -72 太松。改法：靠近门限收紧到 -65，要连续 3 帧新鲜强信号才算靠近；两次扫到间隔超过 5 秒，旧信号清掉重新攒；超过 10 秒没扫到车辆广播，平滑值作废、判定远离；解锁只认刚发生的新鲜靠近事件，残留状态不触发。重锁补解锁也要求最近 15 秒内真扫到广播。待实机确认：隔几台车不解锁、走到车头才解锁、走远 10 秒左右判定变未靠近。"),
        ("v1.5.96", "2026-12-29", "界面动效补偿版。借鉴 Yard 发的 X 帖里 UI 动画库的原理（网页库不能直接装进 iOS，按原理用系统弹簧动画实现）：主页电量、续航、里程、车内温度大数字变化时滚动翻转，单位符号不动；旧版卡片主页电量续航同样滚动、电量进度条平滑伸缩；主页控车圆钮和卡片主页方钮按下轻缩、松手弹簧回弹，状态高亮平滑过渡；设置里的开关（自动刷新、提前唤醒、提速、3D看车、靠近雷达）切换时轻微弹跳；控车反馈行出现消失平滑滑入。只加动效，不改指令。另外删掉「更多→其他功能」里的后备箱入口（主页控车钮已有，后备箱功能本身保留），其他功能组空了整组删掉，更多页更短。待实机确认：刷新后数字变化滚动自然不重影、按钮回弹不别扭、开关弹跳克制、深浅色都正常。"),
        ("v1.5.95", "2026-12-29", "充电页入口挪位置。问题：附近充电站整行按钮在功率卡下面，被底部导航挡住一半。改法（Yard 定）：附近充电站挪进卡里，替换原来充电上限那一行，整行可点跳高德；充电上限改成百分比旁边的小胶囊，点胶囊选 60%–100%，设置指令和回滚口径不变；充电时页眉原来的「设置」菜单与胶囊重复，一并去掉，只留停止充电。卡片高度不压缩。待实机确认：附近充电站行完整露出不被导航挡、点行跳高德、胶囊选上限能下发且不压百分比和车图、深浅色都看得清。"),
        ("v1.5.94", "2026-12-29", "修靠近雷达解锁后车辆超时重锁不再解锁。问题：实机走到车头自动解锁成功，站着没拉车门约半分钟，车辆自己又锁上了，雷达没再解锁。原因：车辆解锁后没开门会自己超时重锁，这是车本身的逻辑；雷达判定一直是「已靠近」，没有新的靠近事件，加上原来 60 秒触发冷却，所以不会再动作。改法：自动解锁后盯 3 分钟，每 10 秒查一次云端真实锁状态，先确认看到已解锁、之后又看到上锁、且人还靠近，就再次解锁，最多补 3 次，补满还锁就发通知手动处理；人走远或关开关立刻停盯。触发冷却从 60 秒缩到 20 秒。点通知解锁后同样盯重锁（自动解锁开着时才补发）。待实机确认：解锁后站着不拉门，车重锁后能自己再解锁；走远后不会误解锁。"),
        ("v1.5.93", "2026-12-29", "修靠近雷达车旁扫不到。问题：1.5.92 实机站车旁标定页一直未扫到，雷达没触发。原因：原来扫描只认一个写死的车辆广播特征过滤，车辆真广播可能不带这个特征，被过滤挡在门外。改法：标定页改全扫描不过滤，列出附近全部蓝牙设备和信号强弱，信号强的排前面；站车旁看哪台最强、走远变弱或消失，点它选为车辆，之后靠近判定只看它，没选之前只认带目标特征的设备，不拿路人设备触发。原理说明：iOS 后台扫描系统强制带特征过滤才给唤醒，后台仍带过滤（目标特征加已选车辆的特征），所以先在标定页把车选对，后台才认得。另外整理「更多」页：删掉没有远程接口的尾翼入口和旧蓝牙扫描入口（找车广播改走靠近雷达标定页全扫描）；「检查更新」和「更新日志」合并成一页，页顶查新版、下面看日志；操作按钮绑定说明和提速开关合并成一页，绑定方法、机型要求和提速开关放一起。待实机确认：车旁列表能看到车辆广播、点选后实时信号有数值、走远回来能触发靠近；更多页合并入口能正常打开、提速开关状态不变。"),
        ("v1.5.92", "2026-12-29", "新增靠近雷达（试运行，默认关）。「更多→设置→靠近雷达」开启后，软件在后台扫描车辆蓝牙广播，用信号强弱粗估距离：判定靠近发通知，点通知里的「解锁」不用打开软件就能云端解锁；也可以单独开启「靠近自动解锁」，靠近直接发解锁指令，开启前有风险说明确认；还能开「远离提醒上锁」，走远发通知点一下上锁。标定页能看实时信号和距离档位。原理：信号中位数去野值加平滑，迟滞加连续帧去抖，防临界距离反复触发。说清限制：这不是官方蓝牙钥匙，不连车不读钥匙，解锁仍走云端、车休眠要等唤醒；iOS 后台扫描会被系统节流，判定可能延迟；信号受口袋遮挡影响可能误判，自动解锁有隔墙误判风险，先用通知模式跑几天再决定。需要蓝牙、定位始终和通知权限，不要上滑杀软件。待实机确认：车旁能扫到广播、靠近通知能触发、点通知能解锁。"),
        ("v1.5.91", "2026-12-29", "操作按钮锁车/解锁切换提速。以前每次按都要先查一次云端锁状态再发指令，慢一截。「更多→设置」加了「操作按钮切换提速」开关，默认关，开启时先弹说明确认。开启后读软件记住的最新锁状态直接发（软件里、小组件、快捷指令锁的都算数，谁操作成功谁更新），跳过查云端那步；关着还是老样子先查云端。记住的状态超过一天没更新、或者状态对不上时，会自动回退查云端确认再发，不乱猜。提醒：用官方软件或车钥匙锁的车，这边记的状态不知道，可能发反一次，确认后会自动纠正。单独的锁车、解锁按钮不变，防连按不变。待实机确认：操作按钮切换明显变快、方向正确。"),
        ("v1.5.90", "2026-12-29", "充电页加「附近充电站」。功率卡下面多了一个整行按钮，点一下跳到高德地图搜附近充电站，价格、空闲桩、导航都在高德里看。原理：走高德官方周边搜索深链，不带坐标默认按你当前位置搜。没装高德会弹提示，可以先用苹果地图搜（没有价格和空闲桩），或去 App Store 装高德。待实机确认：点了能跳高德并出充电站列表、没装高德的兜底提示正常、按钮不挡功率卡和底部导航。"),
        ("v1.5.89", "2026-12-28", "行程加曲线图和里程统计。点开一段行程，路线下面多了速度曲线和电量曲线，按住拖动能看某一时刻的速度和电量；电量是记录时云端电量，旧行程没记过会如实提示、不编造，新行程自动记录。行程页还加了里程统计：今日/本周/本月/总里程，和近 7 天/近 30 天按天柱状图，没开车的日子显示 0。待实机确认：曲线拖动、电量曲线新行程是否正常记录。"),
        ("v1.5.88", "2026-12-28", "更新流程改走安装页面重新签名。问题：很多车友是走心动签那套流程安装的，软件里点「马上更新」直接下载一个 IPA 文件，不知道怎么装。改法：更新弹窗说明改清楚，点「马上更新」打开心动签 W控车安装页面，用你原来的证书重新签名安装，覆盖安装保留数据、不要卸载旧版；「更多→检查更新」查到新版弹的是同一个弹窗，口径一致。版本检查逻辑不变。待实机确认：点马上更新打开安装页、重新签名后覆盖安装数据保留。"),
        ("v1.5.87", "2026-12-28", "新增首次登录新手引导。新车友第一次登录进来不知道有哪些功能、入口在哪。改法：全新安装第一次登录进主界面后弹四页引导，左右滑翻页、可跳过，看完不再弹；内容是主页看车况（点电量进充电页、点空调行进空调页）、远程控车、小组件和操作按钮怎么加、预约备车入口和注意事项（非官方、仅 S5/T5、休眠后首次控车慢别连点）。老用户升级不弹，「更多→新手引导」随时能重看。原理：全新安装首启记一个待引导标记，登录激活进主界面才弹；老用户免责声明早已同意，升级首启直接标记已看。待实机确认：新装首次登录弹出、老用户升级不弹、更多里能重看、深浅色看得清。"),
        ("v1.5.86", "2026-12-28", "空调座舱页左侧排版整理。问题：底部卡片和右侧车模位置都定版了，左侧温度、滚轮和状态信息居中对齐、每行长短不一样，看着歪歪扭扭，和下方卡片之间空白也大。改法：左侧整块往下挪靠近卡片（半度温度下移约 44pt、整数温度下移约 24pt，两种底边齐平不压卡片），全部改左对齐一条线；车内、车外、状态拆成三行，标签和数值分两列对齐，刷新状态单独一行；滚轮数字右对齐成一列、刻度线对齐，去掉「上下滚动滚轮调温」提示句。温度大数字倒影、滚轮调温手感、全部按钮功能、卡片和车模位置、经典版样式都不变。待实机确认：左侧对齐整齐、与卡片间距合适不重合、滚轮数字成列。"),
        ("v1.5.85", "2026-12-28", "空调座舱页卡片再下移。问题：1.5.84 实机看，车模前排座椅下沿还是被卡片切住。改法：车模大小位置不动，卡片上沿再往下挪约 28pt，座椅完整露出并留明显间距；卡内行距和上下内边距再收紧 8pt，卡底往下约 36pt，与底部导航不重合、还是一屏不用滑。温度、滚轮、全部按钮功能、经典版样式都不变。待实机确认：前排座椅完整露出、卡片不挡导航。"),
        ("v1.5.84", "2026-12-28", "空调座舱页卡片下移。问题：新样子实机看，卡片上沿切在车模前排座椅下半部，前排座椅露不全。改法：车模大小位置不动，卡片整体往下挪 24pt，卡内行距和上下内边距共收紧 8pt，卡底只往下约 16pt，不挡底部导航、还是一屏不用滑。温度、滚轮、全部按钮功能、经典版样式都不变。待实机确认：前排座椅完整露出、卡片不挡导航。"),
        ("v1.5.83", "2026-12-28", "空调座舱页换新样子。问题：空调页纯黑底、车模太小，看着不好看。改法：背景换深蓝青氛围色带柔光（浅色是浅蓝青），透明座舱车模放大占右半边、车头车尾压暗、座舱中间保持亮，卡片更透能透出车尾轮廓，卡片往下挪贴近底部导航；滚轮左移不被车模挡。温度大数字倒影、滚轮调温、全部按钮功能、经典版样式都不变。待实机确认：深浅两版车模大小位置、车尾透卡效果、按钮完整不被挡、卡片不挡导航。"),
        ("v1.5.82", "2026-12-27", "优化操作按钮锁车切换的休眠等待。问题：车休眠时长按操作按钮要等几秒才有动静，不知道按上没有；连按还会反向执行。改法：按下立刻震动加提示音；查锁状态失败自动重试一次，查不到仍不发指令；指令下发后短等没确认先提示已下发，后台继续等回执，车确认了补发成功通知，等不到明确说没确认请看车实际状态；上次还没确认时再按不重复执行，提示等一下。车休眠唤醒本身的几秒是车机的，软件消不掉。其他功能未动。待实机确认：休眠时长按有反馈、不连按出错、成功通知能收到。空调页右上角新增「预约备车」入口（座舱版/经典版都有）：选好温度和座椅/方向盘档位一键复制参数，页面一步步教去快捷指令建定时自动化；软件不能替你建自动化，定时靠快捷指令触发。"),
        ("v1.5.81", "2026-12-27", "修误报控车登录过期。问题：车明明能上锁解锁，软件却弹「锁车失败：控车登录过期」。原因：上一版查凭证失效时扫了云端回执全文，回执里带 TOKEN 字段名就被误判。改法：只看云端明确的拒绝文案和状态码，不再扫全文；回执查询真失败时如实说指令已下发、请看车实际状态，不直接断言失败。其他功能未动。待实机确认：锁车解锁不再误报过期。"),
        ("v1.5.80", "2026-12-27", "修登录页键盘收不了、登录按钮点不动。问题：验证码填好后数字键盘收不下去，点登录没反应。原因：登录和授权页没有收键盘的方法，键盘挡着按钮点按。改法：键盘上方加「完成」按钮，点页面空白处收键盘，下滑也能收；点登录、发送验证码、完成授权时先收键盘再执行；按钮整块都可点。其他功能未动。待实机确认：键盘能收、登录按钮能点、能正常登录。"),
        ("v1.5.79", "2026-12-27", "修登录没反应和控车假唤醒。问题：退出重登录点登录像没反应；锁车空调后备箱全控不了，一直显示唤醒车辆中 30 秒无回执，官方却秒锁。原因：登录错误只在顶部闪 5 秒就消失、按钮没转圈；控车回执查询被云端拒绝时软件不检查，伪装成唤醒中；控车登录凭证过期也没有明确提示。改法：登录和授权按钮加转圈和分步状态，错误常显在卡里不消失，手机号验证码自动去空格；回执查询连续被拒立即如实报错，下发被拒报明原因，凭证过期明确提示退出重新登录；预唤醒连续失败 3 次自动关闭并提示。其他功能未动。待实机确认：重新登录能进、控车恢复或报错说清原因。"),
        ("v1.5.78", "2026-12-27", "操作按钮切换锁车提速，修超时失灵。问题：长按操作按钮反应慢，车休眠时还会报 timeout 失灵。原因：快捷指令有系统超时上限，原来先全量查车况、再等车辆回执最长 30 秒，车唤醒慢就超上限被系统杀掉。改法：查锁状态只查最小键快速判断，下发后只短等 8 秒回执；拿到回执报成功，8 秒内车还没确认就如实提示「已下发，车辆确认中，请看小组件/车上实际状态」，不再报 timeout。单独的快捷指令锁车/解锁同样提速。其他功能未动。待实机确认：息屏长按切换反应、休眠时不失灵、提示如实。"),
        ("v1.5.77", "2026-12-27", "新增操作按钮切换锁车，锁图标用兼顾方案。新增：快捷指令多一个「锁车/解锁切换」动作，可绑 iPhone 操作按钮长按触发（绑定方法在「更多→设置→操作按钮切换锁车」）；长按后先查云端真实锁状态，已上锁就解锁、未上锁就上锁，等车辆回执确认才报结果，状态不明或云端拉不到就不执行、绝不猜方向。绑了操作按钮就不再是静音键，车休眠时慢几秒。锁图标按兼顾方案：上锁绿色加「已上锁」、未上锁橙色加「未上锁」，单独按钮写动作名「解锁/上锁」，胶囊单行。待实机确认：绑操作按钮后息屏长按能切换、回执提示如实、锁图标深浅都看得清。"),
        ("v1.5.75", "2026-12-26", "修锁按钮显示。问题：小组件单独解锁钮和单独上锁钮都写绿色「已上锁」，解锁钮图标是开锁却写已上锁自相矛盾，胶囊钮文字还换行挤成两行。改法：单独按钮是动作钮，文字改回动作名「解锁/上锁」，颜色表状态——已上锁时上锁钮绿色、解锁钮中性，未上锁时解锁钮橙色、上锁钮中性；二合一钮保持状态字「已上锁/未上锁」+绿/橙；胶囊钮文字单行自适应不换行。软件内预览同口径。原理：动作钮写动作、状态靠颜色，二合一写状态，不再矛盾。待实机确认：单独两钮文字颜色、胶囊不换行、深浅都看得清。"),
        ("v1.5.74", "2026-12-26", "锁图标兼顾方案。作者习惯上锁绿色代表已上锁，车友觉得只有锁是绿的看着像没锁。兼顾逻辑：绿色=安全/开启，白色=关闭，橙色=未上锁警告。上锁绿色+小字「已上锁」，未上锁橙色+小字「未上锁」；空调开/尾门开绿色、关白色（浅底黑）。小组件二合一/单独按钮/胶囊/状态字/反馈/状态卡、软件内主页与小组件预览全口径统一。探针保持撤掉，行程维持手机 GPS，其他功能未动。待实机确认：上锁绿+已上锁、未上锁橙+未上锁、深浅都看得清、登录刷新正常。"),
        ("v1.5.73", "2026-12-26", "锁图标颜色对调。问题：车友反馈小组件只有上锁是绿色，空调关、尾门关都是白色，看着总觉得车没锁。改法：上锁改中性色（深色背景白色、浅色背景黑色，与空调关/尾门关一致），解锁改绿色提醒；小组件快捷按钮（二合一/单独解锁/单独上锁）、状态字、软件内主页车锁钮与小组件预览统一同一口径。原理：绿色只标需要留意的状态。另撤掉行程接口探针入口与代码、网关 ATS 例外，行程维持手机 GPS 记录不变。其他功能未动。待实机确认：上锁白/解锁绿深浅都看得清、探针入口已消失、登录刷新正常。"),
        ("v1.5.72", "2026-12-26", "行程探针第6版（自测版，不推车友）。探针5：apptoken 7变体全没通，但发码时网关报 token not base64 encoded，说明网关要 base64 编码的令牌；且服务端读驼峰 grantType、Basic 头里的 secret 读不到。这版先零成本试 mainToken/tspToken base64 编码打 privacy/status，再试 grantType 驼峰+client_secret 蛇形等混合变体，msg 全文显示；任一通了接续发短信换令牌、打 privacy/vehicles/base、扫行程路径。证书放行仅网关一台主机、探针临时，正式版绝不默认放行。待实机确认：探针整屏截图。"),
        ("v1.5.71", "2026-12-26", "行程探针第5版（自测版，不推车友）。探针4 已排除带法问题：现有令牌补齐公共头仍被网关拒；apptoken 两组 secret 都没通（C3 参数无效、mg 凭证错误）。这版依次试 7 种 apptoken 参数变体（clientId 字符串/数字、有无 scopes、蛇形字段、表单编码、Basic 头），msg 全文显示；任一通了接续发短信换令牌、打 privacy/vehicles/base、扫行程路径；全不通也可无 app token 试 viam 发码登录。另加可选 mg 重登字段核对（多收一条验证码、只列字段名不保存新令牌，重登可能让当前登录失效，慎点）。证书放行仅网关一台主机、探针临时，正式版绝不默认放行。待实机确认：探针整屏截图。"),
        ("v1.5.70", "2026-12-26", "行程探针第4版（自测版，不推车友）。探针3 已证网关 TLS 通、privacy/status 路径存在、不强制客户端证书，但 mainToken 被网关拒（401）。这版验鉴权链：先补公共头+token_type 试现有令牌，再 apptoken 两组 secret 各试，通了发短信验证码换 ACCESS_TOKEN（会多收一条验证码，验证码只用于本次请求不落盘），然后打 privacy/vehicles/base 并扫行程路径候选。正式版若用官方 secret 有冒充官方客户端与被吊销风险，等拍板，探针自测先行。证书放行仅网关一台主机、探针临时，正式版绝不默认放行。只读+登录换令牌，不写官方数据。待实机确认：探针整屏截图。"),
        ("v1.5.69", "2026-12-26", "行程探针第3版（自测版，不推车友）。上版探到：vehicleId 键在值空，aid 有值，授权 FULL 未过期；网关证书不合规、探针放行后仍 TLS -1200。这版修：ATS 例外键名写错（少 Temporary 前缀）导致放宽没生效，已改对；ID 打码修好只显后3位；加 http 明文连通性一步（不带令牌，只测网关应答，探针临时）；每次认证挑战都记录，若网关要求客户端证书会明示。证书放行仍是探针临时手段，正式版绝不默认放行。只读不落盘不上传，其他功能未动。待实机确认：探针整屏截图。"),
        ("v1.5.68", "2026-12-26", "行程探针第2版（自测版，不推车友）。上版探到：凭据齐全，默认车辆字段里有 vehicleId 但旧查找跳过空值报没找到，华为网关 TLS 连不上（-1200）。这版修：逐个候选字段显示类型/空非空/长度/后3位，vehicleId 有值直接用、为空拿 aid 兜底，跳过车辆列表直接带 X-Vehicle-Id 打行程隐私开关与当日行程；探针专用连接仅对网关一台主机做证书诊断并在屏幕明示校验结果（探针临时放行，正式版绝不默认放行证书，去留等拍板），若网关要求客户端证书也如实显示。只读不落盘不上传，其他功能未动。待实机确认：探针整屏截图。"),
        ("v1.5.67", "2026-12-26", "行程接口探针（自测版，不推车友）。目的：验证被授权账号能不能读官方云端行程记录，通了以后行程换官方真数据、不用手机 GPS 估算。改法：「更多→设置」加「行程接口探针」，点运行依次只读探测凭据、默认车辆字段、华为网关车辆列表（拿数字 vehicleId）、行程隐私开关与当日行程，一屏大字显示结果，只显长度/后几位/字段名，不显完整令牌与位置，不落盘不上传。探针临时对 hbt-app-rsa.bjev.com.cn 一台主机放宽 TLS 校验（该网关配置老，12月16日曾连不上），正式版去留等验证结果再定。其他功能未动。待实机确认：探针整屏截图结果。"),
        ("v1.5.66", "2026-12-25", "登录页底部加一段提示：本软件为极狐车主自制工具、免费使用、非官方出品，使用中有问题或需要授权可联系作者 QQ，点按复制。其他功能未动。"),
        ("v1.5.65", "2026-12-25", "3D车模修回。问题：光影关着时侧面看车模，轮胎轮毂发白发透、A柱和下包围洗白、车底没阴影，之前俯视截图是黑实浓郁的。根源：3D代码自12月20日后没改过光照，坏在状态残留——光影关时旧代码只把环境反射强度压低、没清掉灯箱环境图，场景又缓存复用，开过光影（或预热时装过）再关，亮环境图一直残留，侧面掠射角把黑件洗成奶白；俯视时反射不明显所以之前看着正常。改法：光影关时清掉环境图本体只留中性主/补光，轮胎/轮毂/黑顶环境反射压低保黑，接触阴影加强并固定渲染顺序。原理：关状态与开关历史无关，每次都同一种基础照明。待实机确认：光影关着中午/夜里/自动时段侧面看轮毂轮胎黑实、车底有影，打开光影不回归。"),
        ("v1.5.64", "2026-12-24", "小组件点车图/空白处直接打开软件。问题：点快捷按钮以外的地方（尤其车图）有时打不开软件。根源：小组件没写明确的打开地址、靠系统默认；电量/位置/反馈等展示模块的大框（包括未充电时看不见的充电模块框、空按钮格）压在放大后的车图上方抢点按。改法：小组件统一挂 wcar://open 打开地址（桌面小/中/大和锁屏都覆盖），展示模块和装饰层全部不抢点按，只有快捷按钮格子本身执行指令，按钮热区收回到格子形状内。待实机确认：点车头/车身/车图框内空白、电量、空白处都进软件；点快捷按钮仍只执行不打开；锁屏小组件点按能打开。"),
        ("v1.5.63", "2026-12-23", "预唤醒不再堵手动控车。问题：开预唤醒后打开软件，预唤醒锁车指令延迟数秒，这时点解锁要等它发完才反应，很不灵敏。根源：预唤醒和手动共用串行下发门，预唤醒下发超时长达10秒、还轮询回执最长30秒抢连接，手动只能排队。改法：手动控车最高优先，排队中的预唤醒直接取消放弃、手动插队立即下发；预唤醒只下发不等回执（唤醒靠指令本身走短信通道），下发超时收紧到2.5秒放弃；手动操作后3分钟内预唤醒一律抑制，防刷新晚到把预唤醒锁车发到手动解锁之后反锁。原理：下发门按优先级放行，预唤醒已在下发时不强行取消（怕锁车指令在服务端迟到排到解锁后），但最多堵手动2.5秒。待实机确认：开预唤醒打开软件立刻点解锁/开空调马上反应、不再等预唤醒；解锁后不被反锁。"),
        ("v1.5.62", "2026-12-23", "小组件模块位置限制放开。问题：车图虚线框比实际车图大，框顶到小组件边缘就挪不动，想往右只能缩小尺寸、车又显得小。根源：所有模块都被画布边界钳制，滑杆一出界就被二分逼回，渲染前还会把出界配置收回。改法：去掉全部模块（车图/电量/续航/胎压/位置/快捷/充电功率等）的位置钳制，允许超出小组件边界、只露一部分、互相重叠；左右/上下滑杆 ±240→±420pt，尺寸范围放宽（车图 40%–300%）。原理：预览与桌面共用同一几何且都按小组件边界裁剪，超出部分两边一致切掉；调丢了用「恢复本尺寸默认」找回。顺带收紧过大的虚线框贴合内容：反馈「已驻车·未锁车」框 168/302→96pt、续航框→72pt，左缘不变默认位置不漂；点快捷按钮后反馈变长时文字自适应伸出框外完整显示、不截断；其余模块逐个核过（电量含电量条、位置地址可长、胎压四值、充电四行、按钮整行）本就贴合不收。待实机确认：车图不缩小能往右挪出边、反馈框贴字、保存后桌面与预览一致。"),
        ("v1.5.61", "2026-12-22", "滚轮流畅与倒影对齐。问题：滚动动画不够流畅、温度倒影与大字不对齐。根源：整页0.8秒动画在每跨1度时动画化滚轮布局，滚轮数字跨中心切字重切颜色跳变；倒影旧版是单文本宽度与大字不同、居中后横向错位。改法：去掉整页温度动画与数字过渡，拖动更新禁用动画事务跟手；滚轮固定字号字重、连续缩放与连续混橙，惯性落点钳制加高阻尼弹簧自然吸附；倒影改与大字同一排版结构同宽对齐、一条缝。待实机确认。"),
        ("v1.5.60", "2026-12-22", "空调滚轮丝滑修正。问题：滚轮周围圆圈轮廓难看、滚动不丝滑、没有哒哒感、数字间距太近。改法：去掉圆圈轮廓只留中心指示；全量程常驻渲染位置连续跟手、松手惯性弹簧吸附；每跨1度medium触感加selection双震哒哒感；数字间距30→42整体放长，五个数层次保留；功能卡下移贴近底部导航。待实机确认。"),
        ("v1.5.59", "2026-12-22", "空调页三等份滚轮调温。左温度大数字加倒影、中竖向圆盘滚轮、右座舱各占三分之一；滚轮五个数中心最深、上下渐淡若隐若现，间距拉开、高度与温度齐平；拖动连续滚动、松手惯性吸附整数度、跨度震动刻度，边缘圆柱淡出。温度数字加大。经典版不变。待实机确认。"),
        ("v1.5.58", "2026-12-22", "座椅/方向盘档位云端同步。问题：车机手动开座椅/方向盘加热，软件刷新仍显示关。探针五组对照找到真值码：S51 主驾加热、S49 副驾加热、S52 主驾通风、S50 副驾通风（1-3 档、4 关），S84 方向盘加热开关。改法：刷新时云端档位覆盖本机显示，座舱光晕与滑杆同步；云端缺失保留本机值；方向盘云端只报开关，开时至少显示 1 档、本机更高档保留。顺带修正 S49-S52 旧版误当门锁兜底，锁判断只看 S4/S3。待实机确认：车机手动开各档刷新跟随。"),
        ("v1.5.57", "2026-12-22", "授权加固。校验点分散到充电页/空调页/3D 入口，进入时复查激活状态，未激活/过期/被停用拦回激活页；冷启动与回前台定期复查停用名单（拉不到静默放行不误锁，作者码不受停用名单影响）；朋友码默认有效期缩短为 30 天（生成时可改）。原理：多处独立复查，改包要逐处删，停用能更快生效。待实机确认：正常激活用户各页进入无感。"),
        ("v1.5.56", "2026-12-22", "空调样式切换挪右上角+卡片不压导航。问题：样式切换放在「更多→设置」里不顺手，空调页底部卡与导航栏重合。改法：切换钮挪到空调页右上角刷新旁（座舱版显「经典」、经典版显「座舱」，点一下互切记住），更多设置移除该项；座舱版整体缩放压缩、卡片上移，卡底与导航留间隙一屏不滚动，经典版底部留白同样不压导航。待实机确认：右上角切换两版都好点、卡底不压导航。预唤醒行副标题改短，旁加感叹号点开看功能介绍。"),
        ("v1.5.55", "2026-12-22", "空调页双样式+预唤醒开关。空调页保留旧样式可切换（同主页双样式）：默认座舱图版，「更多→设置→空调页样式」可切经典版（v1.5.45 前旧样式原样恢复，温度/座椅/方向盘/除霜/降窗全功能保留），选择记住。预唤醒：问题是锁车休眠后解锁/开空调要等车辆唤醒最长约十秒；「更多→设置」加「打开软件提前唤醒」开关默认关，开启后冷启动/回前台确认云端已锁时静默重发一次锁车提前唤醒（已锁再锁无状态变化不会误锁；已解锁/状态不明/刷新失败/行驶中绝不发；同次前台只发一次，不弹提示不改显示）。代价：每次打开多一次指令、多耗一点电瓶。待实机确认：两样式切换记住、经典版功能全正常；开预唤醒后休眠打开软件等几秒再解锁变快、已解锁打开软件不被锁。"),
        ("v1.5.54", "2026-12-22", "预唤醒开关。问题：锁车休眠后解锁/开空调要等车辆唤醒，最长约十秒。改法：「更多→设置」加「打开软件提前唤醒」开关，默认关；开启后冷启动/回前台刷新确认云端已锁时，静默重发一次锁车把车提前唤醒，随后点解锁/开空调不用再等。原理：已锁再锁没有状态变化、不会误锁，指令本身走短信唤醒通道把 TBOX 叫醒；已解锁、状态不明、刷新失败、行驶中绝不发，同次前台只发一次，不弹提示不改显示。代价：每次打开多一次指令、多耗一点电瓶，所以默认关、自己决定开不开。待实机确认：休眠后打开软件等几秒再解锁明显变快、已解锁时打开软件不会被锁上。"),
        ("v1.5.53", "2026-12-22", "预约备车快捷指令。新增「预约备车」动作：温度+主副驾座椅加热/通风+方向盘档位一次设好（0=不调整），串行下发逐条等回执，失败明确报哪项；配合快捷指令个人自动化可每天定点自动备车，锁屏免确认。待实机确认。"),
        ("v1.5.52", "2026-12-22", "出风三模式分色。制冷蓝、制热橙、通风中性（浅灰蓝/深白），按设定温度与车内温度作差判定，状态文案与整页光晕同步；座舱图右移贴边；温度倒影改基线锚镜像贴字底一条缝。待实机确认。"),
        ("v1.5.51", "2026-12-22", "空调同步修正。车上手动开空调云端报开就显示开（旧版本机记忆会压掉云端真值）；设定温度接云端真值，27.5 这种半度也显示。温度倒影贴字一条缝；设置卡下移不盖车尾。待实机确认。"),
        ("v1.5.50", "2026-12-22", "空调页布局修正。底部设置区整体缩小，卡底与导航留间隙不重合；座舱图缩小完整显示含车尾不被卡盖；浅色换回浅色座舱图、出风改蓝色看得清，深色出风白色；温度倒影修复（旧版翻转锚点错位被裁掉，实机看不见），一条缝长约字高四分之三；座椅光晕浅色加深、深色保持刚好。待实机确认。"),
        ("v1.5.49", "2026-12-22", "空调页三改。座椅加热/通风去掉描边框、波浪线和圆点，改柔和光晕收小贴合座椅（加热暖橙呼吸、通风冰蓝凉意流动），方向盘环光收小；底部按键改主页同款圆形玻璃钮（关空调/一键降窗大圆钮、极速降温升温前后除霜四圆钮，激活发光描边）；底部卡改充电页同款透明毛玻璃，透出背景光晕与座舱尾部。待实机确认。"),
        ("v1.5.48", "2026-12-22", "空调页一屏修正。整页一屏不滚动、车图缩小、下卡上移压车尾不压后排，说明与导航不重合；部位光收紧贴合轮廓，座椅加热改轮廓暖光+表面热浪、通风改打孔气流点，不再糊成一团；气流改极淡轻柔风带（有风感不浓色）；温度倒影一条缝清晰露出，调温改齿轮刻度滚轮；浅色模式座舱图用深色版。待实机确认。"),
        ("v1.5.47", "2026-12-22", "空调气流改柔光雾气、温度倒影修正。气流旧虚线像面条，改雾气粒子从出风口向座椅漂移消散（制热橙/制冷冰蓝，只认空调真开）；温度倒影与数字拉开一条缝完整露出、加减钮缩小移到倒影下方不遮挡。待实机确认。"),
        ("v1.5.46", "2026-12-22", "空调页座舱重做+刷新修复。空调页改俯视座舱：左巨号温度、右座舱透视图（深浅两图，S5/T5 共用），座椅加热橙光/通风冰蓝光/方向盘橙红随档位亮，点座椅切主副驾，气流只认空调真开；下卡蓝灰毛玻璃，激活改发光描边不整块亮绿。修复：开车刷新不再清座椅方向盘档位（锁车下电一轮后才清）；本机开空调成功后记住，云端旧状态不翻回，原始状态页明示 S80。温度数字加倒影、上下拖动滚动调温（加减钮保留兜底）。小组件按钮加强震动与按压弹跳动画（系统对小组件按压动画有限制，替代效果见实机）。待实机确认。"),
        ("v1.5.45", "2026-12-21", "小组件新增单独解锁/单独上锁按钮（Yard 要求）。改法：按钮库新增「解锁」「上锁」两个独立按钮，与原二合一锁车钮并列保留，在小组件自定义按钮格子里自由添加/交换，默认布局不变。单独解锁只发解锁、单独上锁只发上锁，不按显示状态取反；执行时先拉云端最新锁状态，已是目标状态不重复下发并如实提示，拉不到最新状态不下发；回执口径与二合一相同，等车辆终态回执才算成功、被拒/超时回滚；已解锁时解锁钮高亮、已上锁时上锁钮高亮，点按动画只落被点钮，提示音解锁马林巴/上锁毛毡钢琴不变。原理：三个钮共用同一条明确方向指令通道，区别只在目标方向写死还是按状态取反。待实机确认：格子里能添加解锁/上锁、两钮高亮随状态切换、已解锁点解锁不重复下发、单独上锁/解锁真执行、二合一钮照常。"),
        ("v1.5.44", "2026-12-21", "百分比右移对齐、演示开关灵敏、行程地图恢复苹果图层（Yard 反馈）。一、百分比：倒影一条缝已确认没问题，但百分比整体太靠左、右边空一大截。改法：百分比整体右移30pt，百分号右缘停在车头左侧不重合；100% 不再缩小，改百分号位置固定、数字往左展开；上方续航里程和两行小字/进度线同步右移与百分比左边缘对齐，页眉不随位数跳。光柱扫光避让轮廓同步右移。二、演示开关：挪到右上角菜单后不灵敏、关演示要按很多下，根源菜单里 Toggle 点按不关菜单且与演示动画抢刷新；改普通按钮带对勾，点一下立即开关并关菜单，特效选择同改。三、行程地图：深色下高德瓦片反色成棕绿太丑，撤掉高德瓦片层恢复苹果地图，深浅色跟随系统，轨迹线起终点不变；苹果瓦片偶发灰网格老问题可能再现。待实机确认：百分比与页眉对齐、百分号不碰车、100% 不缩小不贴边、演示点一下开关、行程地图苹果样式路线贴路。"),
        ("v1.5.42", "2026-12-21", "百分比倒影照 v1.5.19 B 款间距、演示电池温度明示（Yard 反馈）。问题一：v1.5.41 预览倒影仍看着与数字重叠，Yard 指出 v1.5.19 B 款那版没重叠。根源查明：v1.5.19 预览先裁出字形真实边界再翻转贴到字底线下；后面几版预览脚本没裁边界，数字底画得低于地面线，误判重叠后把软件倒影一路下推，实机反而与数字隔空。改法：预览改回 v1.5.19 的裁边界镜像口径，数字底正好落在轮底地面线、倒影顶在字底下方约3pt只留一条缝；软件倒影 offset 由77改回58（按120pt字盒、基线0.79、等比0.70翻转反算），字体大小、横向对齐、钢蓝长渐隐、功率卡位置不变，倒影完整露出在功率卡上方。问题二：演示时电池温度是按演示电量公式算的假数据，标题却没写演示。改法：演示时标题改「电池温度（演示）」；非演示时取云端上报的电池最低温度字段（minBatteryTemp 等，兜底 S109），是车辆上报的真实数据、不是软件编的。待实机确认：倒影一条缝不重叠不隔空、完整露出不被功率卡挡，演示温度标题带演示二字。"),
        ("v1.5.41", "2026-12-21", "百分比倒影一条缝、字体稍小、修演示重影（Yard 实机反馈）。问题一：倒影与数字隔太开没有立体感，照旧版12%应是中间只有一条缝；字体偏大，倒影下半被功率模块挡住。改法：百分比等比0.78→0.70稍改小，字底仍贴地面线，倒影同缩小且顶落在字底下方约3pt、只留一条缝不重叠，倒影底完整露出在功率卡上方，钢蓝较实长渐隐与左右对齐不变。问题二：演示开关时功率卡新旧文字曲线重影错位。根源：功率卡整卡1.4秒段色动画在电量跳变跨段时把整卡内容一起动画化交叉淡入。改法：去掉整卡动画并关动画事务，数值加identity过渡直接换；五段背景自身平滑上色不变。待实机确认：倒影一条缝有立体感且完整露出不被功率卡挡、反复开关演示无重影、深浅色与两种特效都一样。"),
        ("v1.5.40", "2026-12-21", "百分比倒影保留旧版质感但明确下移不重叠（Yard 看 v1.5.39 预览反馈）。问题：照旧版12%把倒影顶贴住字底后，预览里倒影与数字仍看着重叠。改法：只动倒影位置——整体下移14pt，顶部明确落在数字底/地面线下方、中间留出看得见的空隙；旧版钢蓝较实、遮罩长渐隐到0.92、百分号倒影完整、边缘不裁切的质感全部保留，横向-8与大字左右对齐不偏。其他全部不变。待实机确认：倒影在数字下方不重叠、质感像旧版、左右对齐不偏、深浅色与两种特效都一样。"),
        ("v1.5.39", "2026-12-21", "百分比倒影照旧版12%效果（Yard 定，只改倒影其他不动）。问题：v1.5.35-38倒影反复调间距，拉开后与数字隔空、又淡又短，不如之前旧版贴字底的镜面倒影。改法：倒影顶回到贴住字底/地面线无间隙（镜像翻转贴合、不压进字身），遮罩顶部全实、渐隐拉长到0.92，钢蓝倒影较实、百分号倒影完整露出，边缘靠渐隐收尾不裁切。百分比字体大小位置、光柱扫光、重点色、五段静态、T5烘图、特效收进右上角、功率卡位置全部不变。待实机确认：倒影像旧版贴字底渐隐、左右对齐不偏、深浅色与两种特效都一样。"),
        ("v1.5.38", "2026-12-21", "百分比倒影边缘裁切修复（Yard 看 v1.5.37 预览反馈）。问题：倒影不重叠了，但倒影数字边缘被裁了一部分、看着切平。根源：倒影套了固定高 84pt 的 frame 并 clipped() 裁剪，模糊、辉光和字形边缘被帧边切掉。改法：去掉 clipped 裁剪、帧高 84→100pt，遮罩渐隐从 0.46 拉长到 0.62，倒影边缘完整露出、靠渐隐自然收尾；倒影位置、与数字间距和左右对齐全不变。待实机确认：倒影边缘完整不切平、不重叠、左右对齐、深浅色与两种特效都一样。"),
        ("v1.5.37", "2026-12-21", "百分比倒影明确下移不重叠（Yard 看 v1.5.36 预览反馈）。问题：v1.5.36 倒影只下移 6pt，顶部仍贴着数字底、看着还是重叠。改法：倒影再下移 13pt，顶部明确落在数字底下方、中间留出看得见的空隙；横向位置不变、与大字左右对齐不偏，特效/演示收进右上角与功率卡位置不变照旧。待实机确认：倒影在数字下方不重叠、左右对齐、深浅色与两种特效都一样。"),
        ("v1.5.36", "2026-12-21", "百分比倒影重叠修正（Yard 看 v1.5.35 预览反馈）。问题：倒影上移 10pt 贴近过头，倒影顶部压进数字底部、两者重叠。改法：倒影下移 6pt，顶部回到数字底下方只留小间隙、不再重叠，仍比 v1.5.34 近 4pt；横向位置不变、与大字左右对齐不偏，特效/演示收进右上角与功率卡位置不变照旧。待实机确认：倒影贴近但不重叠、左右对齐、深浅色与两种特效都一样。"),
        ("v1.5.35", "2026-12-21", "百分比倒影贴近、特效演示收进右上角（Yard 实机反馈）。问题：百分比倒影和数字之间间距还能再近；充电特效/演示一行正好挡住倒影。改法：倒影上移 10pt 贴近字底，横向位置不变、与大字左右对齐不偏；特效选择（竖线光帘/五段光影）和演示开关收进右上角星光图标菜单，与调色盘、刷新三个图标并排，原行位置留同高空位——功率卡位置保持不变，空位正好完整露出倒影。待实机确认：倒影贴近且对齐不偏、右上角三图标不挤、点星光能切特效和演示、功率卡没上移。"),
        ("v1.5.34", "2026-12-21", "修复打包编译错误（充电上限行参数）。无功能变化，含 v1.5.26–v1.5.33 全部改动。"),
        ("v1.5.33", "2026-12-21", "T5 光帘烘图整页背景接入（Yard 提供四图，老规矩）。问题：S5 光帘已是车模烘进背景图整页铺满，T5 还走旧台面背景加单独车图层，融合和对齐不如 S5。改法：T5 深/浅×充电/未充电四张烘图同 S5 口径处理——原图 672×1455 本地 AI 超分到 1344×2910 清晰化后嵌入（细节为模型推断、非原图），光帘整页铺烘图、顶部镜像延展整屏铺满、整体下移 24pt 轮底对百分比底线，不再叠旧车图层；真充电/演示/已插枪取充电图，未充电取未充电图，深浅色自动跟随。光柱扫光几何改两车型同口径，扫到 T5 车身按 T5 轮廓裁剪不压车、避开百分比不变；五段光影两车型不变。待实机确认：T5 光帘深浅×充电/未充电四态烘图铺满无露边、车清晰、百分比底与轮底平行、扫光对准光柱不压车。"),
        ("v1.5.32", "2026-12-21", "五段光影未充电保留静态中性背景（Yard 定）。问题：五段光影未充电时整页纯色，开始充电/演示突然跳成有色动画背景，落差大；浅色下段色背景（红/橙）也不好看。改法：未充电时五段背景样式保留（光带、光幕细纹、星点都在）但静止不动，颜色改中性灰阶——浅色浅灰白、深色黑灰，不带红橙等段色；开始充电/演示后同一背景平滑上段色并开始漂移呼吸，不再从纯色跳变。原理：背景层常驻、只切调色板与漂移动画开关，样式几何不变，颜色 1.4 秒平滑过渡。光帘与 3D 页五段不变。待实机确认：五段未充电浅色浅灰白/深色黑灰自然、样式保留，开演示背景平滑上色动起来不跳。"),
        ("v1.5.31", "2026-12-21", "页面重点色收窄到只管图标和曲线（Yard 定）。问题：调色盘选了重点色以后全页都跟着变——进度线、选中胶囊、卡片染色、百分比辉光、光柱扫光一起染色，太满。改法：重点色只用在功率曲线（线/面积/端点/当前功率文字）和图标（数据小格图标、充电上限图标、调色盘入口图标）上；进度线、特效选中胶囊、数据小格底色描边、分隔线、五段卡身染色、百分比与倒影辉光、光柱扫光全部恢复默认配色（光帘深电蓝浅石墨灰、五段跟段色、扫光默认电蓝），选什么重点色都不再染它们。百分比颜色单独设置不变，「跟重点色」仍可让百分比随重点色走。原理：默认配色与重点色拆成两个来源，曲线图标认重点色、其余认默认配色。待实机确认：选红色只有曲线和图标变红、页面其他地方不变色、深浅色都对。"),
        ("v1.5.30", "2026-12-21", "光柱扫光避开电量百分比（Yard 反馈）。问题：v1.5.29 光柱不压车了，但扫到左侧电量百分比时光线从数字上划过、像少了一道。改法：同不压车的轮廓裁剪——按百分比轮廓逐根算高度（数字区字顶、百分号半高字顶分开算），光柱只画到轮廓上方 3pt 为止，像光在数字后背景里扫、被数字挡住让过去；倒影在地面线以下、光柱本就到地面线为止，不受影响。百分比位置两车型相同，S5/T5 都裁。扫光速度、呼吸包络、颜色跟页面重点色、未充电静止都不变，五段光影不变。待实机确认：扫过百分比不划数字、扫过车身不压车、深浅色都对。"),
        ("v1.5.29", "2026-12-21", "光柱扫光不压车、放慢加呼吸（Yard 反馈）。问题：v1.5.28 光柱扫光方向对了，但扫到车子处光线直接压在车身上很难看，速度也太快。根源：S5 车模烘在背景图里，扫光画在图上层，旧版每根光柱整根画到地面线。改法：按烘图实测车身轮廓逐根算高度，光柱只画到轮廓上方为止，像光在车后背景里扫、被车身挡住，车外区域仍到地面线（T5 车图独立上层本就遮挡，不裁剪）；扫光周期 3.6 秒放慢到约 7.2 秒，光束放宽过渡更柔，整体亮度乘约 4.5 秒呼吸包络明暗起伏。颜色跟页面重点色走，未充电静止省电，五段光影不变。待实机确认：光柱不压车身、节奏慢而有呼吸感、深浅色都对。"),
        ("v1.5.28", "2026-12-21", "光帘充电动画改光柱扫光、对准背景光柱（Yard 反馈）。问题：v1.5.27 水波浪涟漪不是 Yard 要的效果。改法：去掉波纹，改成一束光从左往右依次扫过背景图的光柱、扫到哪根哪根亮起来；实测烘图光柱网格间距约 9.66pt、左短右高，按烘图实际铺满几何映射坐标，光线逐根压在图内光柱线条上，不另画错位竖线；约 3.6 秒扫一遍，高斯衰减让相邻光柱依次亮起熄灭，柱顶柱底纵向淡出。颜色跟页面重点色走，未充电静止省电，五段光影不变。待实机确认：扫光与背景光柱对齐不错位、节奏自然不抢字、深浅色都对。"),
        ("v1.5.27", "2026-12-21", "光帘充电动画改水波浪、预览绿线对齐修正（Yard 反馈）。问题一：横扫光带加纵向柔光的扫光效果不好。改法：去掉横扫和纵降，改成柔光波纹从车下地面一圈圈慢慢往外扩散、越扩越淡散去，像水波浪；椭圆压扁贴地面透视，4 圈错相、每圈约 7 秒先快后慢扩到整页，中心一团柔光像波源，整页只留极弱呼吸垫底。颜色跟页面重点色走，未充电静止省电。问题二：v1.5.26 预览图绿线没和车模底部对齐。根源：预览脚本忘了软件里烘图整体下移 24pt，车在预览里比软件高 24pt，绿线按软件位置画就错位——软件里百分比底与轮底本来同线，预览已按同几何重出。待实机确认：水波浪扩散散去自然不抢字、深浅色都对、百分比底与轮底平行。"),
        ("v1.5.26", "2026-12-21", "充电百分比字体自然比例、不再扯高（Yard 实机反馈）。问题：数字字体怪、像被扯高。根源：上一版横向压到0.55、纵向0.90，横竖比例失真，字形被拉窄扯高。改法：改用系统窄体字形本身（字体设计即窄）加横竖等比0.78缩放，完全不拉扯变形；百分号同窄体、半高、等宽数字位置固定，右缘仍停在车头左侧不挡车，倒影同等比贴字底。代价如实说：自然比例下字高比车身略矮、字顶低于车顶，字底仍贴地面线——等高、不挡车、自然比例三者不能同时满足，优先自然不怪。待实机确认：数字顺眼不扯高、百分号不压车、倒影对齐。"),
        ("v1.5.25", "2026-12-21", "充电百分比再左收，百分号不挡车。\n字顶齐车顶、字底贴地面线不变。\n倒影贴住字底，88/56/100% 都不压车头。"),
        ("v1.5.24", "2026-12-21", "充电百分比下移贴地、倒影贴住、百分号不再被挤上车（Yard 实机反馈）。问题：左侧百分比与右侧车模不同高、字底悬在地面线上方；百分比与倒影中间隔着一段空、没贴住；数值变大时宽数字把百分号往右挤、压到车图上。改法：一、百分比整体下移 14pt、纵向回至 0.90 接近车高，字底落到轮底/地面线、字顶对齐车顶，与车同一水平面。二、倒影随之下移，遮罩顶部透明段去掉，倒影从字底地面线直接展开、像立在地面上的镜面倒影，不再隔空。三、数字改等宽（monospacedDigit），每个数字占同样宽度，11% 和 88% 百分号都在同一位置、不随数值左右挪；整体横向再收 0.71→0.63 给等宽留位，百分号右缘停在左前轮前。100% 数字缩小百分号固定口径不变。原理：等宽数字宽度与数值无关，百分号位置只由位数决定；倒影间隙来自遮罩顶部透明段，去掉即贴合。待实机确认：百分比与车等高贴地、倒影贴住字底、任意电量百分号不压车、深浅色与两种特效都一样。"),
        ("v1.5.23", "2026-12-21", "充电页调色盘：页面重点色与百分比颜色分开选（Yard 定）。问题：浅色蓝色主题不好看，但与其一版版预设改颜色，不如让车友自己调。改法：右上角刷新旁新增调色盘入口，弹窗里两个选项分开命名——「页面重点色」管功率曲线、进度线、选中胶囊、图标强调和呼吸扫光，选红色全页重点色一起变红；「百分比颜色」只管左侧大电量数字和倒影，单独设置（深色百分比是白色、其他是重点色，两者不牵连），另有「跟重点色」可让百分比随重点色走。每项都有预设色块（电蓝/红/橙/金/薄荷绿/青/紫/粉/石墨灰/白/黑）和系统取色器自定义，在色盘里拖动选色，选完立即生效并记住，深浅色都按选的颜色显示，选「默认」恢复原配色（重点色深电蓝浅石墨灰、百分比深白浅石墨灰）。功率卡卡身仍是无色玻璃透底不变。待实机确认：调色入口好找、预设与自定义选色立即生效、百分比与重点色互不牵连、关掉重开颜色记住。"),
        ("v1.5.22", "2026-12-21", "充电百分比缩小、浅色去蓝、功率卡玻璃透底（Yard 实机反馈）。问题：百分比比右侧车模还大、有遮挡；浅色模式蓝色主题（百分比蓝字、功率卡浅蓝底）不好看。改法：一、百分比整体等比收至约 82%，锚基线左缘、底仍齐轮底，右缘左收不遮车，百分号半高与 100% 数字缩小口径不变，倒影同倍数收小对齐。二、浅色百分比改石墨灰（纯白在浅底看不清），进度线、选中胶囊、功率曲线强调色同步去蓝改灰；深色白字电蓝不变，五段光影段色不变。三、功率卡像一块玻璃反射底图：光帘卡片去掉蓝色染色走无色液态玻璃，整页烘图颜色透上来（底白透白、底蓝透蓝），数据小格同步中性透底。待实机确认：百分比大小顺眼不遮车、浅色灰字看得清、功率卡透出底图颜色、深色与五段不变。"),
        ("v1.5.21", "2026-12-21", "充电 100% 时数字缩小、百分号位置固定（Yard 看预览后定）。问题：电量到 100% 变三位数，若整体横向压扁，字形又会被压怪，百分号位置也会跟着变、可能再压到左前车轮。改法：100% 时只把数字本身等比缩小到 2/3，三位数字正好占原来两位数宽度，底仍齐轮底；百分号大小和位置与两位数时完全一致、不往右挪、不挡车。倒影数字同缩小、百分号倒影同固定，上下对齐不斜；两位数时与 v1.5.20 完全一样。原理：数字宽度与字号成正比，三位数缩到 2/3 宽度不变，百分号只需抵消布局里多出的一位数字宽即可原地不动。待实机确认：演示或充到 100% 时数字变小一圈、百分号原地不动不压前轮、倒影对齐。"),
        ("v1.5.20", "2026-12-21", "充电百分号不与左前车轮重合（Yard 看 B 款预览后定）。问题：B 自然粗体比拉伸版宽，百分号右下部分压到左前车轮上。改法：数字与百分号整体横向收至 0.86，高度、顶齐车顶、底齐轮底、百分号半高全不变，百分号右缘停在左前轮前并留间隙；100% 三位数同比例收至 0.53。倒影同倍数横向收窄、锚点与大字同为左缘，上下对齐不斜。原理：只收宽度不拉高度，字形不再被扯高，右缘按预览量测避开前轮。待实机确认：百分号与左前轮不重合、数字仍与车等高、倒影对齐、深浅色与两种特效都一样。"),
        ("v1.5.19", "2026-12-21", "充电百分比字体改 B 自然粗体、不再拉伸（Yard 四款对比后选定）。问题：数字纵向拉伸 1.37 倍像被扯高，Yard 始终觉得字体怪、不好看。改法：去掉纵向拉伸和横向收窄，字号 88→120pt 放大到自然字高与右侧车模等高，顶齐车顶、底齐轮底不变；百分号 44→60pt 仍为数字字高一半、基线同线。自然粗体比拉伸版宽，百分号会挨到车头/前轮（预览 B 款即如此，Yard 已选定）；100% 三位数时才横向收窄到右缘与两位数接近，防整块压车。倒影同字号不拉伸、锚点与大字同为左缘，上下对齐不斜。原理：字形保持字体本身比例，只靠字号定高度，不靠变形凑高度。待实机确认：数字自然顺眼不怪、与车等高、百分号半高、倒影对齐、100% 不整块压车、深浅色与两种特效都一样。"),
        ("v1.5.18", "2026-12-21", "光帘背景图整屏铺满、不留空白区域（Yard 定）。问题：烘图为对齐轮底与百分比底线整体下移 24pt，顶部露出一截纯色底色，看着像一条空白带，没有整屏铺满。改法：主图上方叠一份同图上下镜像延展，镜像份下缘正好接主图上缘、接缝无痕（竖线光柱上下翻转不变样），顶部也全是背景图；车模、百分比、倒影位置一分不动，底部主图本就超出屏底不露边。T5 旧台面背景同口径上下镜像延展，小屏也不露空白。原理：镜像延展补的是图本身的内容而不是纯色，任意屏高都盖满。待实机确认：深浅色光帘背景从屏顶到屏底全是图、无纯色空白带，车与百分比对齐不变。"),
        ("v1.5.17", "2026-12-21", "充电百分比百分号缩小一半（Yard 定）。问题：百分号与数字同大同高，画面有点满、百分号整块压在车头上。改法照老规矩：左侧数字高度不变、仍与右侧车模等高（顶齐车顶、底齐轮底），只把百分号字号 88→44pt 缩到数字字高一半，基线与数字同线、底仍齐轮底；倒影同一套字号同步缩小，横向锚点与大字同为左缘，上下严丝合缝对正不斜。原理：数字与倒影共用同一排版参数，改一处两处同变，对齐关系不靠目测。待实机确认：百分号半高顺眼不抢、数字仍与车等高、倒影与数字对齐、深浅色与两种特效都一样、100% 不压车头。"),
        ("v1.5.16", "2026-12-21", "S5 光帘改烘图整页背景、百分比倒影对正（Yard 定）。问题一：车图单独叠在台面背景上始终对不齐、融合差。改法照 Yard 方案：车模直接烘进背景图（深/浅×充电/未充电四张，AI 超分清晰化后嵌入），光帘模式整页铺烘图，软件只叠续航/百分比/卡片，不再单独叠车图层，车与台面光柱一次融合无接缝；百分号完整压在车头上（Yard 定不保半挡）。T5 还没有烘图，先走旧台面背景+车图层，等 T5 图好了再换；五段光影不变。问题二：百分比倒影与大字没对整、看着斜。根源：大字横向缩放锚点在左缘，倒影锚点却在中心，收窄后倒影整体右移十几 pt 与大字错位。改法：倒影锚点改与大字同为左缘，上下严丝合缝对正，位置高度不变。待实机确认：S5 光帘深浅×充电/未充电烘图铺满无露边、车清晰、百分比倒影对正不斜、呼吸扫光还在；T5 光帘仍旧样子。"),
        ("v1.5.15", "2026-12-21", "修光帘车没坐在台面上、远侧后轮被清影切掉（Yard 看预览反馈）。问题一：车模没有正好在车台上——上一版轮底量错，实机轮底约 338-343pt，背景台面前缘只到约 308pt，车飘在台面前方。改法：按背景图几何反算偏移（原图台面前缘 y≈545，偏移=342-545×缩放倍率再扣居中裁切），台面前缘精确落到轮底线，轮胎压在台面前缘内侧，车图与百分比位置不变。问题二：v1.5.14 清车底阴影过头，远侧后轮（右后轮）被切掉、近侧轮底削平。改法：从清影前素材按车轮椭圆保护区只恢复轮胎像素，S5 远侧轮透明度补实，车底阴影倒影仍保持透明、不再叠一层地面。待实机确认：深浅色车正坐在台面上、四个轮子完整、轮胎不悬空不陷台面。"),
        ("v1.5.14", "2026-12-21", "去掉光帘车图自带车底阴影和倒影（Yard 反馈）。问题：S5/T5 深浅色车图底部自带阴影与倒影，叠在光帘台面背景上等于两层地面，车和台面对不上。改法：S5/T5 深色/浅色×充电/未充电八张车图，车底半透明阴影、倒影和白色地面残留全部清成透明，只保留车身、轮胎、远侧轮和充电线；车图尺寸与位置不变。原理：阴影倒影是半透明层、车身轮胎是不透明层，按透明度和轮胎范围分界清理，不伤轮廓。待实机确认：深浅色车底干净透明、轮胎完整、车正坐在台面上。"),
        ("v1.5.13", "2026-12-21", "光帘模式整页背景换 Yard 提供的两张台面图。问题：光帘背景一直是代码逐列画的竖线光柱，没有台面地面，车像飘在光柱前面。改法：深色用深蓝台面图、浅色用白台面图，整页铺满（图内已有竖线光柱与发光台面），不再代码画光柱；原图等比使用、不重绘改形。车坐台面对齐：实机量轮底约 308pt、原图台面前缘约 320pt，背景整体上移 18pt 后台面前缘约 312pt，轮胎正压在台面顶部、离前缘一小截，车图与百分比位置高度完全不变，五段光影不受影响。充电/演示时图上保留整页呼吸明暗、横扫光带与纵向柔光，未充电静止不重绘。待实机确认：深浅色车都正坐在台面上、轮胎不悬空不陷台面、背景铺满无露边、文字卡片可读、充电呼吸扫光还在。"),
         ("v1.5.12", "2026-12-21", "充电百分比字体改 DIN Bold 风格（Yard 照参考图定）。问题：v1.5.11 粗体数字字体不好看——heavy 加 condensed 窄宽再纵向拉伸，字形又窄又挤。改法：照参考图分析（DIN Bold、约 84pt、700 字重、几何无衬线），用系统 SF Bold 标准宽度实现同一口径：字重 heavy 降到 bold（700）、去掉 condensed 窄宽、百分号同字号同粗细；大小位置完全不变——顶齐车顶、底齐轮底、百分号右下小圈半挡、倒影贴基线照旧，横向微收补偿标准宽度多出的字宽、右缘不动。原理：DIN 的好看来自几何字形加均匀粗笔画，不靠窄宽拉伸；不内嵌第三方字体文件，避免来源与授权风险。待实机确认：数字顺眼、百分号半挡不变、深浅色与两种特效都一样。"),
         ("v1.5.11", "2026-12-21", "充电百分比字体改回粗体、倒影贴基线（Yard 实机反馈）。问题：v1.5.4 改细体后像强行扯高、看着怪；倒影与字体重合、不像立在同一立面往下倒。改法：字体改回以前的粗样子并再加粗一档（heavy），百分号同字号同粗细；位置和高度完全不变——顶齐车顶、底齐轮底、百分号右下小圈半挡照旧，横向微收补偿粗体字宽。倒影根源：偏移还是旧 72pt 字号的数值，88pt 后倒影顶比大字基线高约 14pt、压进字身。改法：倒影下移贴住大字基线、从基线往下展开渐隐，镜面立面感恢复。待实机确认：粗体顺眼不怪、倒影刚好接在字体下方不重合、百分号半挡不变。"),
        ("v1.5.10", "2026-12-21",
         "修上电状态下小组件空调假亮（Yard 实机反馈）。问题：车上电时远程指令本应被车拒绝，空调明明没开启成功，小组件按钮却变亮、软件里也显示空调开启。根源：小组件以前只等服务器收下指令就记成功，不等车辆终态回执，上电被拒的 CR=259 根本看不到，还建 90 秒保护把假状态同步进 App，手动刷新也刷不掉。改法：小组件所有快捷按钮（锁车/空调/后备箱/车窗/寻车）统一等车辆终态回执，只有拿到成功回执才保留亮起状态；被拒、无回执、超时一律回滚到操作前状态并如实记录原因，保护同步清除。App 内按钮本来就等回执回滚，口径不变；手动刷新以云端真值为准从锁车扩到空调/车窗/后备箱，假状态手动一刷就纠正。原理：服务器收下不等于车执行了，终态回执才是成功证据。代价：小组件点按后要等回执才最终落地（乐观图标先变、显示执行中），休眠唤醒时等待更久。待实机确认：上电时点小组件空调按钮，按钮回滚不亮并提示被拒；下电正常开空调仍能成功亮起。"),
        ("v1.5.9", "2026-12-21",
         "充电百分比再往左一点点（Yard 看 v1.5.8 预览后定）。问题：v1.5.8 百分号右半边压进车头后面，右下那个小圈几乎全被车头挡住、只露一小条，看着像缺了一块。改法：百分比（连倒影）整体左移 10pt，100% 时同样左移 10pt，顶齐车顶、底齐轮底的对齐不变。原理：按预览图量，百分号右下小圈宽约 56px（约 19pt）、车头翼子板缘切在小圈左起约 16px 处，左移 10pt（约 29px）后小圈露出一半、被车头挡一半，前后立体感保留又看得清是百分号。待实机确认：百分号右下小圈半露半挡、数字完整、深浅色与两种特效都一样。"),
        ("v1.5.8", "2026-12-21",
         "充电百分比与车图对齐同一水平面（Yard 实机截图反馈）。问题：百分比顶部没有和车顶一样高、底部和轮底也不齐，百分号和车头没有重叠、缺立体感。实机截图量：百分比字高约70pt、车身（车顶到轮底）约86pt，百分比顶比车顶低38pt、底比轮底低23pt。改法：百分比纵向拉伸加大到与车身等高（以基线为锚、底不动），车图下移23pt使轮底落到百分比底、车顶与百分比顶齐平；百分比右移、车图左移，百分号右半边压进车头后面被车图盖住一截，数字本身不被挡，100% 时自动收窄防数字被挡。原理：百分比和车图共用同一顶线和同一地面线，层序上车图在百分比上方，重叠处自然形成前后关系。待实机确认：百分比顶齐车顶、底齐轮底，百分号被车头挡住一部分，深浅色与两种特效都对齐。"),
        ("v1.5.7", "2026-12-21",
         "修小组件胎压切换没反应、胎压位置调不动、反馈行拉不到右边（Yard 实机反馈）。根源一：旧版保存的模块配置字典里没有后来新增的胎压/充电功率键，切换排布和位置滑杆的写入被可选链静默吞掉，点了等于没点。改法：物化模块时缺哪个键补哪个键，已有配置原样保留，胎压横排/2×2 切换和位置/大小调节恢复。根源二：左右/上下滑杆范围只有 ±80pt，反馈行基础框在左半边，拉到最右也只到画面中间；且调节校验连带全部模块、渲染修复又把全部模块一起往默认收，位置被连带拉回。改法：滑杆范围放宽到 ±240pt（实际边界仍由画布钳制、不能调出小组件外），校验和修复只针对被调/出界的那一个模块，不再连带其他模块。待实机确认：胎压横排/2×2 能切换、胎压位置能调、反馈行能拉到最右边并保存后桌面生效。"),
        ("v1.5.6", "2026-12-21",
         "小组件按钮提示音分开关两种（Yard 定）。改法：开/解锁类动作用柔和马林巴音——解锁、开空调、开窗、开后备箱、寻车；关/锁类用毛毡钢琴音——锁车、关空调、关窗、关后备箱，听声音就知道点的方向对不对。震动和跟随响铃/静音模式口径不变：响铃模式震动加提示音、静音模式只有震动。原理：两样本内嵌、首次点按注册系统声音，按指令方向选音。限制如实说：小组件在扩展进程执行，系统可能抑制震动和声音，以实机为准。待实机确认：解锁听到马林巴、锁车听到毛毡钢琴、静音无声。"),
        ("v1.5.5", "2026-12-21",
         "小组件快捷按钮提示音换成马林巴音（Yard 试听 8 个候选后选定 4 号）。问题：v1.5.4 内嵌的 880Hz 短音是先占位的，Yard 听了觉得不好听。改法：换成柔和马林巴短音（659Hz 木琴感、小音量、约 0.3 秒），震动和跟随响铃/静音模式的口径不变——响铃模式震动加提示音、静音模式只有震动。原理：样本内嵌 base64、首次点按写临时文件注册系统声音，与上一版同一通道。限制如实说：小组件按钮在扩展进程执行，系统可能抑制震动和声音，以实机为准。待实机确认：响铃模式点小组件按钮听到马林巴音、静音模式无声只有震动。"),
        ("v1.5.4", "2026-12-21",
         "充电百分比改细长发光字、小组件快捷按钮加触控反馈（Yard 照参考图定）。一、百分比字体：以前 72pt 粗体纵向拉伸，Yard 觉得字体怪。改法：88pt 细体窄宽字形、横向收窄纵向微拉，百分号与数字同字号，右半边伸到车头下方被车图盖住一截（车图层在百分比上方），数字本身不被挡；深色加蓝辉光+白芯光照参考图，浅色字重略加保可读，倒影同字形同步。二、小组件按钮反馈：以前只有很轻的震动。改法：点按震动加强到中等强度，再加一声短提示音；提示音走系统声音服务，跟随手机响铃/静音模式——响铃时出声、静音时不出声，音量跟随铃声音量。限制如实说：小组件按钮在扩展进程里执行，系统可能抑制震动和声音，到底出不出以实机为准，被抑制时按钮动画反馈仍在、不影响控车。待实机确认：百分比细长发光顺眼、百分号被车头挡住一截、100% 数字不被挡；小组件点按钮有震动、响铃模式有提示音、静音模式无声。"),
        ("v1.5.3", "2026-12-21",
         "小组件充电功率模块可自定义整体大小、上下左右位置和字号（Yard 要求）。问题：充电功率模块此前只能跟其他模块一样调位置和整体尺寸，字号没有单独一项，想只把字调大调小做不到。改法：中号小组件调节页选「充电功率」后，左右、上下、尺寸大小、字体大小四项都能调（字体大小 60%–160%）；整体尺寸调模块框和行距，字体大小只调实时功率/需求功率/剩余时间文字，两项分开、互不影响。原理：复用电量/续航已有的字体大小配置字段，预览与桌面共用同一充电文字视图并同乘字号倍率，保存后桌面同步生效；模块仍只受画布边界限制、可与其他功能模块重叠，未充电隐藏口径不变。待实机确认：充电功率四项分别调、预览与桌面一致，调大不被裁切。"),
        ("v1.5.2", "2026-12-21",
         "「使用告示」改名「使用提示」，新增车型支持说明（Yard 反馈）。问题：告示这个叫法太生硬，提示图画面风格也不好看；另外没写清支持哪些车型，其他车型的车友装了可能用不了。改法：软件内「更多」入口和提示页标题改「使用提示」，提示页新增一条「仅支持 S5 / T5——目前仅支持极狐阿尔法 S5 和阿尔法 T5 使用，其他车型未测试，不保证能用」，免责声明「安装与小组件」一条同步加上车型说明；发车友的提示图重做一版（浅色卡片式排版，标题使用提示，五条内容）。原理：名字和画面都柔和一点，车型边界装之前说清，少误会。待实机确认：更多里入口和提示页标题是「使用提示」、车型那条看得见、深浅色看得清。"),
        ("v1.5.1", "2026-12-21",
         "中号小组件充电模块改纯文字（车友反馈纯文字就够、进度左侧电量百分比已能体现）。问题：v1.4.9 曲线款在小空位里信息挤、和左侧电量重复。改法：去掉曲线和图标，只留三行文字、背景透明无卡片底——实时功率大字、需求功率、剩余时间；未充电整模块隐藏不占位，调节页预览半透明占位明示「充电时显示」。原理：需求功率从云端单独字段解析（官方充电中心同款口径），与实时功率分开、不拿需求冒充实时；云端没上报需求功率就整行省略，没给剩余时间就显示充电上限，再没有只写「充电中」，不编数据。软件同步和小组件自拉云端都更新这三个数。待实机确认：充电时空位出现实时/需求/剩余三行、未充电消失、深浅色看得清。"),
        ("v1.5.0", "2026-12-21",
         "新增使用告示（Yard 准备分享给车友前定的口径）。问题：很多车友不会签名，装完发现小组件用不了容易误会是软件坏了，也有人来问安装方法。改法：「更多」新增「使用告示」页，免责声明同步加一条，写清四件事——软件免费提供、不收费不卖解锁；不提供安装方法、不教签名，安装与签名自行解决；桌面小组件需要企业证书自签才能使用，个人 ID 签名小组件用不了，装完没有小组件是签名方式的问题、不是软件坏了；非官方应用、风险自担。原理：提前把边界说清，装之前就知道小组件和签名的关系，少误会。待实机确认：更多里能打开使用告示页、深浅色看得清。"),
        ("v1.4.9", "2026-12-21",
         "小组件模块关互锁、中号充电曲线模块（Yard 要求+车友建议）。一、关互锁：以前功能模块之间不能重合，滑杆推到会盖住别的模块就停在边界，调位置很受限。改法：保持三层不变（背景最下、车图中间当底图、功能模块最上，车图永远不盖功能模块），功能模块之间可以互相重叠，滑杆只受画布边界限制（不能调出小组件外）；同层重叠不会谁盖谁，只是字和图案叠在一起看不清，自己调时留意。旧配置里已重叠的不再被自动收回。二、中号充电曲线：车友建议小组件显示充电剩余时间和实时功率，电量与车图中间正好有块空。改法：中号新增「充电曲线」模块放在那块空位，背景透明、无卡片底；真充电时显示实时功率、功率曲线（实线是本次充电真实采样、亮点是当前功率）和剩余时间，未充电整模块隐藏不占位。原理：功率/剩余时间/充电上限/曲线采样由软件同步进小组件快照，小组件自己拉云端时也同步更新、曲线点最多每 50 秒追加一个；云端没给的字段不编（没剩余时间就显示充电上限，再没有只写充电中）。调节页可调它的位置大小、显示数据里可关。三、胎压拆独立模块：以前胎压挤在反馈行右侧、票据款还只显示两轮。改法：中号经典/票据与大号经典胎压拆成独立模块，默认四轮全显横排，调节页可切 2×2 两行（模块框自动长高），位置大小可单独调，超 3.2 或低于 2.0 红字口径不变；小号贴纸和大号胎压款保持原样。待实机确认：模块可互相重叠调节保存后桌面生效；充电时中号空位出现曲线和功率剩余、未充电消失；胎压横排/2×2 切换与单独挪位生效、反馈行不再重复显示胎压；深浅色都看得清。"),
        ("v1.4.8", "2026-12-21",
         "充电页百分比拉长、光帘充电呼吸、S5 后轮去白影（Yard 反馈）。一、百分比纵向拉长：字号粗细不变（72pt），以基线为锚纵向拉伸 1.3 倍，字高约 51→66pt，顶部多占约 15pt 用掉上方空白，基线不动仍对齐轮底，66pt 不超过右侧车身高（S5 约 91pt/T5 约 100pt），宽度不变不压车图，倒影同倍数拉伸贴基线。二、竖线光帘充电呼吸：以前只有很弱的微呼吸、几乎看不出在充电。改法：真充电/演示时整页明暗呼吸（约 4.5 秒一周期）+一束光从左往右扫过光柱（扫到哪列哪列提亮）+一层柔光从上往下缓降，整个页面有明暗交替的呼吸感；未充电静止同亮度、不跳亮且暂停重绘省电。原理：Canvas 逐列光柱亮度乘高斯扫光带，30fps 上限，每帧约 52 列渐变加两层柔光，不卡。三、S5 后轮白影：左后轮下部被地面白色反光盖住轮廓。根源是地面倒影渐隐把轮胎下部透明度一并压低，浅色底透上来像白影盖轮。改法：S5 充电/未充电×深浅四图轮胎椭圆内下部透明度补实、轮内残留亮灰反光压暗、绿色卡钳保留，车轮压在地面阴影上方轮廓完整，阴影仍在轮下。待实机确认：百分比拉长不超车身高不压车图、倒影贴基线；充电/演示光帘呼吸扫光明显且不卡、未充电静止；S5 四态后轮完整无白影。"),
        ("v1.4.7", "2026-12-21",
         "锁车状态判断简化（Yard 反馈看不懂）。问题：每次进软件都显示「状态未确认」橙点，点锁/解锁还要弹框选方向，操控很混乱。根源：旧逻辑拿车辆上报时间判新旧，超过 3 分钟就标待确认——但车停着休眠本来就长时间不上报，刷新拿到的就是云端记着的最后一次状态，锁着就是锁着，不会自己变。改法：刷新成功就信任最后一次上报的锁状态，不再因上报时间旧标橙点/待确认；主页锁钮点一下直接按反方向执行（已锁点它解锁、未锁点它锁定），不再弹确认框；手动刷新成功也不再提示「车未上报新数据」。只有真异常才提示确认：最近一次刷新失败、没锁状态数据、或状态自相矛盾（显示已锁但车门/后备箱开着）——这时点锁才弹明确选择（锁定/解锁），非明确解锁意图绝不发解锁的安全兜底保留。小组件同口径：状态行不再因上报旧标待确认，点锁钮本来就是直接反向执行、执行时先拉云端最新状态，拉不到不下发并明示。原理：上报时间旧只说明车没新动作，不说明状态错了；异常判断改看刷新成败与状态一致性。待实机确认：进软件不再常显未确认橙点、点锁直接执行不弹框、断网刷新失败后点锁弹选择。"),
        ("v1.4.6", "2026-12-21",
         "充电页两种特效统一斜置车图、深色车头白反光清理、百分比放大（Yard 截图反馈）。一、车图统一：以前竖线光帘右侧是斜置车图、五段光影是横置左侧侧面图，横置图效果始终不好。改法：五段光影改用与光帘同一套斜置车图（S5/T5 各充电/未充电×深浅色，同一 244×125 舞台同一顶距），两种特效区别只剩背景与百分比颜色，切换特效车图纹丝不动。二、深色车头白反光：深色模式下 S5/T5 车头底部地面有一片白色反光带、很扎眼。改法：深色图（S5 新增深色版、T5 两张深色图）把车头下方地面亮带压暗成自然暗倒影、避开前轮不压轮子，浅色图原样不动；原理是只压缩地面区域的亮度上限、保留倒影层次，不抠图不留硬边。三、百分比放大：左侧电量百分比顶上还有空余，64→72pt、百分号 26→28pt，整块上移 6pt 用掉空余、基线基本不动；72pt 字高约 51pt，不超过右侧车身高（S5 约 91pt、T5 约 100pt），布局高度不变、不顶下方控件，倒影同步放大贴基线。待实机确认：五段光影车图与光帘一致、深色 S5/T5 车头底部无白色反光片、百分比变大且不超车身高不压车图。"),
        ("v1.4.5", "2026-12-21",
         "每次打开软件自动刷新车况、小组件同步再提速（Yard 要求）。问题一：以前只有冷启动自动刷一次，从后台切回软件只预热连接、不刷车况，停在更多页或子页切走再回来，看到的还是切走前的数据，要手动点刷新。改法：从后台切回前台自动静默刷新一次，与冷启动同一口径（不弹提示、真值覆盖、刷完立即同步小组件）；拉通知栏/控制中心那种短暂切走不算打开软件、不重复刷。主页停留每 5 秒实时轮询口径不变。问题二：小组件同步偏慢。改法：小组件自己拉云端的重排间隔由 2 分钟缩到 1 分钟；软件内普通数据变化（电量/续航等）同步小组件的合并延迟由 2 秒缩到 1 秒；锁车/空调/车窗/后备箱/充电等重要变化、手动刷新、冷启动和回前台刷新本来就是立即同步，不变。原理与限制如实说：WidgetKit 有系统预算，1 分钟只是向系统申请的最早重排时间，系统可能推迟、做不到秒级实时，间隔再短只会更快耗光预算被系统拉得更长；软件打开/切后台/重要变化时主动推送同步，不受这个间隔限制。待实机确认：切后台再回软件车况自动变新、不用手动刷；小组件数据跟随比以前快。"),
        ("v1.4.4", "2026-12-21",
         "充电页车图三修（Yard 截图反馈）。一、竖线光帘浅色后轮被阴影遮：S5 光帘两张图地面倒影压在左后轮下半截上，浅色下轮子下半截发虚像被遮住。改法：后轮下半部压暗并补实透明度、保留轮辐对比，轮子完整露出，倒影其余部分不变。二、五段光影车底白块：五段款充电/未充电图自带白色地面条和轮下白楔，翻转倒影又放大一遍，深色下车底一块白。改法：S5/T5 五段四张图车底亮色地面全部抠透明、只留淡暗影，倒影只剩自然车身翻转，深浅色都不露白。三、五段充电/未充电车身大小不一：充电图带充电桩占宽、车身被挤小，切换演示车身跳一下。改法：四张图统一 760×305 画布，按车头/车尾标志点等比缩放平移对齐——S5/T5 充电与未充电车身同长（600px）、轮底同线（y292），充电桩只占车尾右侧空位、不再挤压车身，只等比不变形。原理：车身几何在图片里先对齐，显示框同一 244×98，切换只换图不换几何。待实机确认：光帘浅色后轮完整、五段深浅色车底无白块、五段开关演示车身不跳。"),
        ("v1.4.3", "2026-12-21",
         "3D 车模面板不挡车、圣诞限定彩绘。问题一：3D 页底部功能面板打开后占掉下半屏，车模被面板挡住看不全（Yard 截图，彩绘页最明显）。改法按 Yard 选定方案：面板打开时车模自动上移并缩小、整车落在面板上方空区，面板本身压缩（间距/内边距收紧、彩绘缩略图改小、底部提示改一行），关面板车模动画回正；底部标签栏不动，右侧竖排方案不用。原理：只动相机注视点（下移让车在画面上移）和等效距离（拉远让车缩小），不改用户旋转/缩放状态，收起即恢复原值。问题二：圣诞限定彩蛋。改法：彩绘列表新增「圣诞限定」（深绿菱格酒红底，雪人/姜饼人/苹果/礼物/拐杖糖/雪花，自绘不抄第三方 IP，图案经 Yard 确认），走模型 UV 贴合车身；2026-12-31 当天仍可用，2027-01-01 起列表里自动消失，已选中的到期自动恢复原车漆。待实机确认：各页签打开面板车模完整不被挡、收起回正、旋转缩放手感不变；圣诞限定上车效果、到期消失口径。"),
        ("v1.4.2", "2026-12-21",
         "充电页四处（Yard 截图反馈）。一、未充电功率卡去色：浅色未充电时竖线光帘功率卡整卡浅蓝、五段光影整卡浅绿，不好看。改法：未充电时功率卡背景无色中性，只留功率曲线本身的颜色；只有真充电或开演示、充电动画激活时，卡底才跟随效果色。二、五段光影倒影同色：深色五段下左侧百分比是段色（橙），倒影却写死蓝灰、颜色不一致太扎眼。改法：倒影和辉光跟随百分比段色、只降透明度，光帘深色淡蓝倒影不变。三、五段车图对齐：五段款右侧车图偏高偏小、轮底没落在百分比基线上，与竖线款位置不一致。改法：五段车图舞台与竖线款统一 244×125、同一顶距、轮底同一基线，切换特效车不跳位。四、演示功率动画：演示时上方电量在跑，下方功率曲线和数值不动，看着怪。改法：演示时功率曲线随演示电量同步生长（低电量爬升峰值、高电量收尾、带小幅波动），充电功率/剩余时间/充电电流/电池温度数值同步变化，标题和说明明示演示数据、不冒充真实充电。真充电数据口径不变。待实机确认：未充电浅色两款功率卡无色、演示时卡底跟随变色且曲线数值动起来、五段深色倒影与百分比同色、五段车图与竖线款对齐。"),
        ("v1.4.1", "2026-12-21",
         "检查更新改双通道。问题：车友在 v1.1.61 点检查更新报「检查失败」，版本文件其实已同步到最新版，是手机连不上检查地址——软件只用一个 GitHub 原始地址（raw.githubusercontent.com），这个域名国内经常连不上或极慢，超时 8 秒只试一次、没备用通道。改法：版本文件改双通道，先试国内可通的 jsDelivr 镜像地址，失败再试原地址，每通道超时放宽到 10 秒、失败重试一次，任一通道成功即可；手动检查全失败时提示具体原因（哪条通道超时/连不上），不再只说「请稍后再试」。授权停用名单同样改双通道，两条都拉不到仍静默用上次缓存放行、不锁人，口径不变。原理：镜像有 CDN 缓存延迟、新版同步后可能晚几分钟刷新，所以原地址保留作备用而不是删掉。其他功能未动。注意：已装旧版的车友这次仍需直装镜像包覆盖，装上本版后以后检查更新走双通道。待实机确认：手动检查能查到新版/已是最新，断网时提示具体原因。"),
        ("v1.4.0", "2026-12-21",
         "T5 充电页竖线光帘换新车图、提示条自动消失。问题一：T5 竖线光帘一直用旧透明侧面图小舞台，与 S5 新图大小位置不一致。改法：换 Yard 提供的 T5 四张图（深色充电中/浅色充电中/深色未充电/浅色未充电），按深浅色和充电状态自动取图，已插枪/演示用充电图；去白底、保留车底阴影倒影、边缘羽化融进光帘，与 S5 同一显示框 244×125、车尾靠右、轮底对齐百分比基线。四张原图车身位置大小不一，加工时先等比缩放加平移对齐到同一坐标系、再同一裁切同一缩放出图（吸取 S5 纵向拉伸的教训，不拉伸），成品车顶四图同高、尾灯位置差几像素，切换充电和深浅色车身不跳。五段光影 T5、S5、小组件未动。问题二：「车灯没有远程开关接口」提示一直显示不消失。根源：这条和尾翼提示是直接写状态文字、没走自动消失的提示通道。改法：改走统一的短暂提示，显示 3 秒自动消失，与其他回执提示一致。待实机确认：T5 四态车图大小位置一致、无白边、阴影倒影自然；点车灯/尾翼提示 3 秒后消失。"),
        ("v1.3.9", "2026-12-21",
         "充电页车图一高一矮、数字重影真修复（Yard 视频反馈）。问题一：两张车图明明同尺寸，切换演示时车身一高一矮、车顶一高一低。实测原图：两张都是 1179×663，车身同尺寸，未充电图整车位置右移约 12px、下移约 15px（车顶 y196 对 181，玻璃、尾翼、尾灯标志点同量偏移）。根源在上一版加工：两图各自按内容框裁切再拉到同一 720×368 画布，未充电图亮地面被抠掉、内容框更矮，纵向被多拉伸约 8%（纵向比例 0.886 对充电图 0.817，横向同为约 0.82），外框车顶/轮底看着对齐，玻璃下沿、尾灯、尾翼却低了 8–10px。改法：两图改用同一裁切尺寸、同一等比缩放，未充电图裁切原点按标志点偏移平移对齐。实测新图标志点：车顶 y23 对 23、玻璃下沿 122 对 124、尾灯上沿 117 对 118、尾翼 85–98 对 85–98、轮底 291 对 291、车身宽 685 对 682，切换只换带枪/不带枪，车身大小位置不变。问题二：切换演示数字仍重影（272 与 38.2、71 与 10 叠在一起），v1.3.8 只在页眉加 transaction 没挡住——同一次更新里演示开关、车图淡入、功率卡配色动画都在注入动画事务，数字在动画里交叉淡入。改法：开关与特效切换改无动画事务写入，车图改瞬时换图，功率卡去掉充电状态动画，续航/百分比/倒影数字加 identity 内容过渡。原理：这次更新不带任何动画，数字只能直接换、没有可重影的过渡帧。五段光影、小组件、T5 未动。待实机确认：反复开关演示车身纹丝不动、只换充电枪，数字无重影。"),
        ("v1.3.8", "2026-12-21",
         "充电页切换状态不再跳（Yard 视频反馈）。问题：充电中和未充电两种状态的车图切换时依然会跳——开始充电/开演示后，左上侧充电数据显示样式和未充电不一样（未充电是续航+副行+电量行，充电/演示是续航小数+演示标签+进度线+设置按钮），整块高度变矮，把右侧车图和电量百分比一起往上顶，关掉又落回去；切换瞬间续航和百分比数字还新旧重影叠在一起。改法：一、左上数据区中段固定高度（取未充电两行的高度，未充电版式与以前完全一致），两种状态内容只在固定框内换，不再顶动下面。二、车图顶距锚死、两种状态同一个值，切换时只交叉淡入换图（带枪/不带枪），位置大小完全不动，百分比基线也固定。三、页眉去掉数字过渡动画，数字直接换、不渐变不位移，不再重影。原理：布局高度与状态无关，状态切换只换内容不换几何，车图和百分比就没有可跳的量。五段光影、小组件、T5 未动（T5 等新图再改）。待实机确认：开关演示/插拔枪切换时车图和百分比纹丝不动、只换带枪图，数字无重影，充电按钮和进度线位置正常。"),
        ("v1.3.7", "2026-12-21",
         "充电页删底图叠字、S5 车图换新图、竖线左暗右亮（Yard 定）。问题：底图叠字效果不好；竖线款右侧车图偏小、和左侧续航/百分比比例不协调看着怪；整页竖线一个亮度没层次。改法：一、删掉「底图叠字」特效，只保留竖线光帘和五段光影，以前选了底图叠字的自动切到竖线光帘。二、竖线款 S5 车图换 Yard 新发的两张（充电中带枪/未充电）：去白底、保留车底倒影并向下渐隐、边缘羽化融进光帘，无白框无黑长方形，深浅色共用；两张按车头/车尾/车顶/轮底对齐同一画布，显示大小位置完全一样，切换充电状态车身不跳不缩放；车图放大到 244×125、车尾靠右、轮底对齐百分比基线，和左侧大字比例协调。三、竖线背景明暗从左到右过渡：左侧数字区最暗、往右逐渐变亮、右侧车图区最亮，底色同步左暗右亮。原理：透明图压整页光帘背景，背景图案只有一套、不再有图内背景接缝；竖线亮度按横坐标包络渐变。五段光影、小组件、T5 车图未动（T5 等新图再改）。待实机确认：两张车图切换位置大小一致、车图大小比例顺眼、轮底对齐百分比基线、白底去净无白边、倒影自然、竖线左暗右亮过渡自然、深浅色都对。"),
        ("v1.3.6", "2026-12-20",
         "充电页底图叠字缩小右移。问题：v1.3.5 底图整幅铺满页宽，场景图里的车被放大到横贯整页，压住左侧续航和电量百分比文字（Yard 实机截图）。改法：底图改页宽 68% 等比缩小（393pt 屏约 267×150）、靠右对齐右缘探出 10pt、顶 y=148，车身落在右侧约 x168–368，左侧文字区不被压，100% 三位数也不压；车顶约在续航行下方、轮底与百分比基线同线，底边在特效控制行上方。四边羽化（左缘车头前、顶车顶前、底轮底下渐隐）融进整页光帘，不留矩形边/黑长方形，地面倒影保留。原理：场景图车身约占图宽 12%–87%，按这个占比反算底图宽度和位置，车自然落在右侧空区；fit 等比不裁切，车头车尾完整。T5 无场景图口径不变。其他功能未动。待实机确认：车不压续航/百分比、位置对齐、充电/未充电×深浅色四态都对、无矩形边。\n同版补两项（Yard 实机反馈）：一、百分比镜面反射。问题：底图叠字下电量百分比没有镜面反射效果。根源：倒影透明度低、遮罩到 0.68 就淡完，又压在车身地面上被吃掉。改法：倒影提亮（深色充电 0.68/未充电 0.52）、模糊收小保字形、遮罩拉长到 0.92 才淡完、加同光源蓝辉光，贴基线完整镜像、百分号倒影一并露出，不压下方控件。二、页面背景与车图背景融合。问题：图内宽距亮光柱与页面 7.5pt 细光柱两套图案在底图边上硬接缝。改法：图内光柱压暗降饱和向页面底色靠（充电/未充电同口径不跳亮）、四边羽化加宽、底图上叠页面底色径向渐晕（中心透明保车身、四周渐入底色）；竖线光帘款场景图同口径。原理：接缝处亮度色相一致+渐隐拉长，矩形边就溶进整页光帘。待实机确认：百分比倒影完整可见、底图四边无接缝、车身不发灰。\n同版再补小组件车图尺寸（Yard 实机反馈）：问题：车图已改最下层，拖动大小时仍受其他模块影响。根源：滑杆与渲染前修复都是整组模块一起校验，别处一重合/出界，车图就被连带停住或缩小。改法：车图单独校验、只受画布限制（可贴边盖满）；其他模块只看彼此重合/出界、不看车图；修复时谁不合法只收谁。原理：两套校验互不牵连，车图放大到盖满也不挤占别人。待实机确认：车图可放大盖满、其他模块仍完整显示在上方。"),
        ("v1.3.5", "2026-12-20",
         "充电页底图叠字试行（Gemini 方案一）。问题：纯代码画光柱/车/地面与效果图差距大，几版都达不到。改法：新增「底图叠字」特效并设默认——S5 用 4 张场景图（充电/未充电×深浅）整幅铺满页宽打底，光柱/车/地面倒影都在图里，续航/百分比/倒影是上层动态文字；底图底部渐隐进光帘底，整页仍全覆盖、无黑长方形。竖线光帘/五段光影保留可切回并记住。T5 无场景图不硬凑，仍透明 T5 车图压光帘底、不串 S5 图。原理：静态底图只画一次，电量数字切换只重绘上层文字，不卡顿；真充电/演示/深浅色自动切对应底图。待实机确认：底图与文字位置对齐、百分比不被车盖住、数字切换流畅、深浅色与充电/未充电四态都对。"),
        ("v1.3.4", "2026-12-20",
         "充电页 T5 同步。问题：充电页恢复 v1.2.6 时只核了 S5，T5 车友打开怕还是旧样子/串 S5 图。改法：T5 与 S5 同版式同特效——整页光帘全覆盖、百分比倒影、功率卡完全共用，只换 T5 自家车图（未插枪 T5 侧面图，充电/已插枪/演示 T5 带桩图，深浅色跟随页面）；T5 没有 S5 那套场景图，改透明车图直接压整页光帘，同舞台 218×122、贴胎底翻转倒影渐隐，无矩形底、无黑色阴影；任一 T5 图缺失只在 T5 两图间回退，绝不回退 S5 图。原理：背景/页眉/卡片本就是两车型共用代码，车型差异只在车图取图一处，收口后不会串图。其他功能未动。待实机确认：T5 充电/未充电/演示、深浅色、光帘/五段车图都是 T5 且倒影正常，充电整页光帘全覆盖、无黑阴影。"),
        ("v1.3.3", "2026-12-20",
         "三项一起改（含 v1.3.2 字体大小，旧包不用单独装）。\n一、小组件车图改底层。问题：车图和其他模块同一层级、互相挤占小组件里有限的位置，调大就盖住电量续航。改法照 Yard 定：车图放在所有模块最下方当底图，其他模块都能在车图上方显示，车图不能盖住其他模块；车图尺寸上限放宽到 240%，可以放大盖满小组件，只受画布边界限制。原理：渲染顺序车图先画、其余模块后画永远压在上方；重合校验把车图排除在外（只查不出界），其他模块之间仍不能重合。\n二、快捷按钮改小模块格子。问题：以前快捷按钮靠下方全局设置勾选排序，小/中/大共用一份、位置不好调。改法：有快捷按钮的小组件在「调节→快捷按钮」里多一个格子设置，有几个按钮就显示几个框（小号/胶囊 3 格，中号/大号/胎压 4 格，贴纸/票据 2 格），每个按钮是一个小模块——点一个格子，再点下方功能（锁车/空调/后备箱/寻车/车窗）就把功能放进格子，需要哪个添加哪个；功能已在别的格子里时两格自动交换位置；可清空留空格、位置保留。每个尺寸各自一份格子，旧全局顺序自动迁移不丢。原理：格子数组按尺寸存进模块配置，预览与桌面共用同一套解析，空格占位不画钮。\n三、充电页恢复 v1.2.6。问题：后面照参考图/Gemini 改的几版（光柱只右上、百分比细体放大与车重叠、深色实卡绿曲线、地面黑阴影）效果一言难尽。改法：整页恢复 v1.2.6 版式——续航 34pt、电量 64pt 粗体、车图 218×122 靠右、功率卡电蓝液态玻璃；只保留三处优化：充电时光柱铺满整个页面全覆盖（含底部导航栏区域，不再半截消失）、车模区域不叠黑色阴影（图内倒影保留、边缘羽化融进光柱）、左侧电量百分比倒影贴基线完整镜像钢蓝渐隐（百分号倒影一并露出）。原理：光柱全宽全高逐列绘制、底部保留亮度+辉光；倒影起点对齐数字基线、裁剪包含翻转后整段字形。其他功能未动。待实机确认：车图放大后电量/续航/按钮仍完整显示在车图上方；按钮格子添加/交换/清空保存后桌面生效；充电页整页光柱全覆盖、车图无黑阴影、百分比倒影完整。"),
        ("v1.3.2", "2026-12-20",
         "补上小组件电量/续航字体大小。问题：v1.3.0 模块化只做了字体粗细，漏了 Yard 明确说的字体大小——固定三项（左右/上下/尺寸大小）调的是模块框内整体，字体大小和粗细是电量、续航另加的两项。改法：电量百分比、续航里程调节里新增「字体大小」滑杆（60%–160%），与字体粗细分开；只放大缩小数字本身（含百分号），模块虚线框和位置不变，字太大时仍在框内完整显示、不盖别的模块。原理：字体大小倍率与模块尺寸倍率分开存、相乘算字号，预览与桌面共用同一套，保存后桌面同步生效。其他功能未动。待实机确认：电量/续航字体大小与粗细分别调、互不影响，保存后桌面生效，调大不溢出虚线框。"),
        ("v1.3.1", "2026-12-20",
         "修复 v1.3.0 编译错误（小组件模块化重做内容不变，含 v1.3.0 全部改动）。问题：胎压大号小组件旧代码里空调状态卡引用了未定义的缩放变量 k，整包编译不过。改法：去掉该处多余参数，状态卡用默认缩放 1，与同处已锁车状态卡口径一致。原理：模块化新代码的 k 只在模块渲染函数内定义，旧胎压大号布局不在该作用域内。其他功能未动。待实机确认同 v1.3.0：六个模块点选调节、推到边界停住不盖别人、电量续航粗细与按钮间距桌面生效、三尺寸各样式模块完整不重合。"),
        ("v1.3.0", "2026-12-20",
         "小组件模块化重做。问题：小组件调节里电量和续航绑在一个数据列里缩放偏移，车图、按钮各估各的位置，调着调着模块互相盖住（电量百分比被车图压住只剩一截），虚线框与元素实际位置也对不上。改法按 Yard 定规矩：一、小组件拆成六个模块——电量百分比、续航里程、车图、位置、快捷按钮、反馈，调节页第一排就是这六个模块（该样式没有的行不摆假模块，如小号没有位置行、斜切没有快捷按钮），点哪个调哪个。二、每个模块有一块自己的地，预览里每个模块都有虚线框，框内就是它能显示的全部地方，内容在框内完整显示（电量框含电量条、反馈框含胎压、位置框含总里程）。三、模块之间不能重合：滑杆推到会盖住别的模块或出界时只停在刚好不重合的边界，冲突只能靠调某一个模块的尺寸或位置解决；旧配置若已重合，进调节页和桌面渲染前都会自动收回互不重合。四、每个模块设置都一样：左右、上下、尺寸大小；电量和续航另加字体粗细（续航以前没有粗细、这次补上），快捷按钮另加按钮间距。原理：预览与桌面小组件共用同一套模块几何（设计坐标+实际尺寸等比映射），虚线框和桌面占位是同一块地，不再各估各的；调节时逐项校验两两不重合。其他功能未动。待实机确认：六个模块点选调节、推到边界停住不盖别人、电量续航粗细与按钮间距桌面生效、三尺寸各样式模块完整不重合。"),
        ("v1.2.9", "2026-12-20",
         "充电页百分比照参考图重做（实机版）。问题：预览图几版都达不到参考图——百分比字体不对、没有与车模重合、倒影不对，左右阴影柔光长短不一致，百分号下面被挡住又漏一点。查明：实机旧版是 74pt 粗黑体+百分号只有 28pt，参考图是细体大字、百分号与数字同高同基线，百分比顶与车顶齐平、脚与轮子踩同一条地面线，像立在镜面地面上。改法：一、百分比改 SF 细体 80pt regular、百分号同字号同基线，白芯+大半径低透明双层柔光（内晕 r10/外晕 r26，旧版 r6/r16 硬边发光）。二、倒影改长而透：高约字高八成、钢蓝染色、模糊加大、透明度降到充电 .45/未充 .32 向下渐隐进地面（旧版只露一截又亮又实）。三、车图放大到 302pt 并左移上移，左前轮正落在百分号下圆位置完整挡住、下面不再漏，车图在上层不透明遮挡。四、百分比脚下与车轮下两块地面阴影统一同高同模糊、中心同在基线一线，左右柔光长短一致。原理：预览用的是 Noto 字体且是修图，实机 SF 系统字体字形本就更接近参考图；同高同基线+接触阴影+长透倒影三件套做出立在地面上的立体感。其他功能未动。待实机确认：百分比细体与车同高、柔光不硬、倒影长透舒服、左前轮挡完百分号不漏、左右阴影同长、整页一屏不压导航栏。"),
        ("v1.2.8", "2026-12-20",
         "充电页照 Gemini HTML 参数移植（光帘款，五段光影保留）。问题：上一版光柱铺满全页、百分比 64pt 与车图分开、功率卡整卡发蓝，与 Gemini 参考图（光柱只右上、大百分比发光与车重叠、深色卡）对不上，预览图也达不到参考效果。改法逐项对参数：一、光柱只右上——左44%起宽56%、页顶约360pt 内纵向渐隐（1→.72@55%→透明@82%），条纹2pt+间隙13pt，核心色 rgba(64,178,255,.34)，横向遮罩透明→.55@18%→全@52%，呼吸照 rAF sin(t*2.1) 充电 alpha .55→1、未充电 .32 静止不跳亮，底色 #05080f；底部不再有光柱覆盖（推翻 v1.2.3 全页覆盖，照参考图）。二、百分比 74pt/900/字距-3.3，白芯+内光晕 rgba(168,224,255,.92)+外光晕 rgba(24,148,255,.62) 双层辉光，百分号 28pt；倒影完整镜像贴基线+2 间隙、模糊1.8、透明度充电.62/未充.46、遮罩 .92→.28@58%→透明@92%。三、车图放大到 282pt（100% 时238，Gemini 74%/max310 手机等比）、宽高比16:9.5，车头压住百分号右端重叠，四向羽化加宽（顶/左长羽化融光柱、右/底短羽化），地面倒影充电线保留。四、功率卡改深色实卡 #0e141f/圆角22/边框白8%/内边距16，数据小格抬升色 #141d2c 不再染色，曲线改 Gemini 绿 #22c58b/线宽2.8/面积.30渐隐。原理：CSS 变量逐项换算 SwiftUI 数值（shadow 半径取 CSS blur 约一半防糊字、舞台76%高换算页顶360pt），布局只改光帘款头部与卡片，五段款共用同一头部/车图舞台、背景与段色不变。浅色模式 Gemini 无对应参数，按同版式适配（浅底、光柱压淡、百分比蓝字、卡片白卡、曲线压深绿）。其他功能未动。待实机确认：光柱只右上且疏密对、百分比光晕与倒影完整、车头与百分号重叠自然无黑块、深色卡不抢字、整页一屏放下不压导航栏。"),
        ("v1.2.7", "2026-12-20",
         "对比三张图修充电页。\n一、电量百分比玻璃倒影。问题：倒影只剩大字下方两团模糊块、百分号倒影看不见，与预览图整段镜像倒影对不上。根源：64pt 字盒高约76、基线约在60处，翻转后基线落在盒内约16处，旧版把倒影盒放在62处又只裁顶部26，只露数字底部一小截且中间隔着空白。改法：倒影盒上移到翻转基线贴住大字基线，倒影从基线向下完整展开约30pt，遮罩在基线处最实、向下渐隐，模糊减小、透明度提高，百分号倒影一并露出。原理：镜像倒影的起点必须是数字基线，裁剪范围要包含翻转后的整段字形。\n二、车模黑色长方形阴影。问题：充电图车身下方一整块黑色长方形盖住页面光柱，左缘和地平线都很硬，未充图同样有一块浅色地面矩形。根源：场景图地面本身是不透明的纯黑/浅色平面，边缘羽化只能淡边、淡不掉整块地面。改法：4 张场景图地面区重新绘制——地面底色换成与页面同相位的光柱图案，只保留原图地面细节（车身倒影、充电线、轮胎边缘的高频细节叠回去），地平线上下渐变过渡；充电图压暗也减半，地面不再压成死黑。原理：地面与页面同底同光柱就不存在矩形，细节层保住倒影和充电线不丢。本地已模拟合成验证光柱贯通地面、倒影充电线保留，实机为准。\n三、顺带三处：演示未真充电时不再显示「停止充电」按钮（免得误以为在充，设置保留）；光帘款未充电时特效选中胶囊和功率曲线改回电蓝（旧版薄荷绿与蓝光柱打架）；卡片上方与卡内重复的「充电功率曲线」标题去掉一行，数据小格和卡片染色再减淡（充电时小格整片亮蓝抢字）。其他功能未动。待实机确认：倒影贴基线完整渐隐、车图地面无黑长方形且倒影充电线还在、演示无停止充电、未充电配色统一。"),
        ("v1.2.6", "2026-12-20",
         "三项。\n一、充电卡片改电蓝。问题：光帘款充电时下方功率卡片整卡变绿，与电蓝光柱底色不搭。根源：卡片强调色照 Gemini 代码取的绿色 #26c281，玻璃染色后整卡发绿。改法：强调色改与光柱同色电蓝（曲线/端点/图标/小格一起），玻璃染色减淡。\n二、充电不再突然变亮、车图方块去掉。问题：未充电页面暗、一切到充电突然亮一截，右侧车图背景切换时明显跳出一个方块。根源：充电光柱亮度是未充电的两倍左右，充电场景图本身也比未充图亮，边缘羽化不够宽。改法：充电光柱亮度降到未充电档、只留微呼吸，浅色底色充电/未充电统一；充电场景图压暗降饱和到未充档，顶/左/右羽化加宽，图内光柱渐隐进页面光柱，地面倒影保留。原理：两种状态同亮度同底色，切换只剩内容变化，不再跳亮跳方块。\n三、小组件虚线框对准实际元素。问题：调节预览里虚线框位置大小与元素实际位置不一致，电量框在上、数字在下，车图框比车大一圈，调的时候车图容易压住电量续航。根源：虚线框是估算坐标，没算贴纸签高度、行内居中和车图等比留白。改法：按预览真实排版逐项算框——贴纸签高、电量/续航实测字宽字高、数据列与车图同行居中、缩放锚点与偏移、车图等比后的实际范围，胎压面板/票据款同样口径。原理：框和元素同一套排版参数算出来，框住的就是元素实际占的像素。其他功能未动。待实机确认：充电卡片电蓝与底色搭、充电/未充电切换不跳亮无方块、虚线框贴合车图/电量/续航/按钮。"),
        ("v1.2.5", "2026-12-20",
         "行程路线地图灰网格修复。问题：行程地图老是整页灰色网格、只有轨迹线没有底图，看不出走的哪条路。查明：底图用的是苹果 MapKit 瓦片，瓦片取不到时系统就只画占位网格，软件侧没有重试也没有兜底——不是轨迹数据问题，线和起终点一直都在。改法：行程地图换成 MKMapView + 高德栅格瓦片层，瓦片层直接替换苹果底图；高德瓦片本身是 GCJ-02，与轨迹坐标同口径、路线不偏移，国内 CDN 直连，瓦片失败自动换子域名重试一次并带内存缓存；深色模式把浅色瓦片反色成深色底图，浅色原样；页面右上角标明地图数据出处。框选也顺带修：按顶部导航栏、底部信息卡+标签栏留边距框住全程，起点不再被压在屏幕顶边，短行程最小框 1.4km 不过度放大。原理：SwiftUI Map 没有自带瓦片层接口，换 MKMapView 才能挂自己的瓦片层，底图来源从苹果 CDN 换到高德 CDN，哪边取不到都不再整页灰。车辆位置页仍是苹果底图，未动。待实机确认：行程地图底图道路路名正常显示、深浅色都对、轨迹线贴路不偏移、拖动缩放流畅。"),
        ("v1.2.4", "2026-12-20",
         "小组件调节重做。问题：调节没有保存按钮、调完返回上一级又变回默认；滑杆一长串太复杂；电量/续航上下左右范围太小，明明还能再移却到顶封死。根源：配置混在车况快照里，快照每 5 秒刷新重写会把配置覆盖掉。改法：配置改独立存储（与快照分开，刷新碰不到）；调节改元素小按钮横排点选（车图/快捷按钮/电量/续航/电量字体），点哪块只调哪块的左右、上下、粗细（车图/按钮/续航第三项为大小）三项，预览里选中元素用虚线框标出像素范围；新增保存按钮，调节先实时预览、点保存才写桌面，未保存会红字提醒；范围放宽一倍（车图位置 ±60、按钮 ±40、电量/续航 ±50，大小车图 50%–160%、电量/续航 60%–180%），续航可相对电量单独移位缩放。原理：草稿与已保存配置分离，保存时整份写入独立存储并刷新桌面小组件。其他功能未动。待实机确认：调完保存、返回再进来数值还在；虚线框对准选中元素；桌面生效。"),
        ("v1.2.3", "2026-12-20",
         "充电动画背景延伸覆盖全页。问题：充电时特效只在上半截——竖线光帘光柱在页面 58% 高度处渐隐成透明、五段光影底色渐到纯黑，底部导航按钮那一块没有颜色覆盖，整页像只做了一半。改法：光帘光柱改铺满全页高（上段亮度不变、与车图融合照旧，向下渐淡但不归零，底部再加一层电蓝辉光）；五段底色不再渐到纯黑、底部保留段色，光带下移并新增一条底部光带覆盖卡片下沿到导航区，光幕细纹与火星/星点范围同步拉满全高，浅色底部同样保留淡段色。原理：背景层本来就忽略安全区铺满屏幕，缺的只是绘制范围——把渐隐终点从半页改到页底、底色终点从纯黑改段色，导航区自然被动画覆盖；3D 页五段背景共用同一层，一并延伸。其他功能未动。待实机确认：两种特效底部导航区都有颜色、光柱透过玻璃卡不抢字、车图接缝不回退。"),
        ("v1.2.2", "2026-12-20",
         "修编译错误。问题：v1.2.1 车图四向羽化用了 SwiftUI 不存在的 BlendMode.destinationIn，打包编译不过。改法：竖向、横向两个羽化遮罩改为先后叠加两层 mask，交集效果相同。原理：两层 mask 依次裁剪即取交集，不需要混合模式。其他功能与 v1.2.1 完全一致。待实机确认同 v1.2.1。"),
        ("v1.2.1", "2026-12-20",
         "四项。\n一、充电页两种特效同布局。问题：竖线光帘和五段光影切换时画面比例会变——光帘续航 34pt、电量 64pt，五段是旧排版 40pt 带图标，车图位置尺寸也不同。改法：两款共用同一页眉（续航 34pt+充电信息+进度线+电量 64pt+倒影）、同一车图舞台（218×122 同位置）、同一「充电功率曲线」小标题，切换只换背景和强调色（光帘电蓝、五段跟电量段色：电量大字/进度线/选中胶囊同步段色）。原理：布局只一份，特效只决定背景层与颜色，比例自然不跳。\n二、车图背景与页面融合。问题：场景车图自带光柱背景比页面光柱密、亮，矩形边和竖条断层明显。改法：页面光柱按车图实测参数重画（周期 16pt→7.5pt 与图内同密度、深色充电亮度加倍、左侧数字区略淡但车图左缘前已全亮、竖向衰减压平、呼吸幅度收窄）；4 张场景图内蓝色光柱背景预先向页面底色压缩（白车身/红尾灯不受影响）；车图遮罩由椭圆改四向羽化（顶/左大羽化、底羽化地面），图内光柱渐隐进页面光柱。原理：背景跟随车图绘制+边缘羽化，接缝处密度亮度一致就看不出边；抠透明底试过，车身渐变与背景连通会漏，故走背景跟随。\n三、小组件自定义重组+电量粗细。每个尺寸一页放齐全部设置：预览下紧跟「调节」模块（车图/按钮大小、车图/按钮/数据位置、电量大小与新增电量字体粗细细/常规/中等/半粗/粗/特粗六档），再样式、显示数据，快捷按钮种类顺序与外观也搬进各尺寸页（标注三种尺寸共用），不用跳回上一页找。原理：粗细存按尺寸配置，桌面各样式电量数字与百分号、软件内预览同步生效，默认半粗与原来一致。其他功能未动。四、未充电行挪到百分比上方并给电量倒影留出高度完整露出（以前未充电行在百分比下方正压住倒影）；场景车图底部羽化收窄到最后 10%，图内地面倒影保留。待实机确认：两特效切换不跳版、车图接缝不明显（四种状态）、倒影完整露出、卡片不压导航栏、小组件粗细桌面生效。"),
        ("v1.2.0", "2026-12-20",
         "空调页、充电页、更多页（含子页）按钮与卡片改液态玻璃。改法：空调温度/舒适两模块加玻璃卡，开/关空调、一键降窗、极速降温/升温、前后除霜、主驾/副驾切换、温度加减圆钮、加热/通风档位轨道全改系统液态玻璃（开着的按钮薄荷绿染色玻璃、关着的透明玻璃）；充电合并卡改玻璃（充电时按光帘电蓝/五段色染色）、数据小格、特效切换胶囊、停止充电/设置小钮改玻璃；更多页菜单图标底、退出登录、子页按钮与输入框改玻璃（更多页分组卡原本已是玻璃）。原理：iOS 26 用系统 glassEffect 渲染、按钮带 interactive 按压形变，玻璃透出整页气流/光帘背景；旧系统自动降级普通材质+描边。状态真假口径不变，开/关仍靠染色与文字区分。其他功能未动。待实机确认：三页玻璃质感、深浅色文字可读、按钮按压反馈。"),
        ("v1.1.99", "2026-12-20",
         "充电页照整页预览图对齐。改法：续航改 34pt 大字（充电时一位小数）+右侧「充电剩余X分钟/800V快速充电」两行小字+蓝色电量进度线+停止充电/设置小钮；电量改 64pt 大字（充电深色白字蓝辉光、浅色蓝字，未充电灰字）+下方镜像倒影（翻转+模糊+渐隐，照代码 soc-mirror）；光柱集中到右侧车后、左侧渐隐不压数字；场景车图放大、车尾探到右缘；特效切换改胶囊分段、选中充电时蓝底白字；卡片上方加「充电功率曲线」小标题，卡片圆角 24、底色照代码深 #101926/浅白。停止充电没有核实过的远程指令，按钮点按如实说明不假装停充；设置打开充电上限菜单（真指令）。数据两列小格与避导航栏保留（预览图底部数据被导航栏挡住那部分不照搬）。其他功能未动。待实机确认：四种状态与预览图一致、倒影不压控件、卡片不压导航栏。"),
        ("v1.1.98", "2026-12-20",
         "充电页用上 4 张场景车图（充电中/未充电 × 深色/浅色）。改法：光帘款（默认）S5 车图换这 4 张——真充电/演示/已插枪用充电图（插枪带线、光柱亮），未充电用未充图（无枪、光柱淡），深浅色自动跟随；照 Gemini 代码 car-box 用椭圆羽化遮罩把图边缘融进页面光帘底，不留矩形边，图内地面倒影保留不再叠加旧倒影。未充电时页面光帘照代码保留（opacity .45 静止不呼吸），与未充图同底。T5 没有这套图，仍用原侧面图；五段光影款也不变。原理：4 张原图等比例缩到 720 宽嵌入包内，按充电状态与深浅色四选一，切换淡入淡出。其他功能未动。待实机确认：四种组合图对、边缘融合无硬边、车图不压百分比与控件。"),
        ("v1.1.97", "2026-12-20",
         "竖线光帘照 Gemini 代码（s5-charge.html）参数重做。问题：上一版光帘是凭效果图估的（线距 9pt、每列随机亮度、带辉光和地面光带），与代码原参数对不上。改法：底色深 #070d16/浅 #f4f7fb；光柱 16pt 一组、2pt 亮线 rgba(34,158,255,.28)（浅 .26）+间隙微光 .06（浅白 .05）；竖向遮罩顶部 .95→75% 处 .35→底部透明，只铺页面上半舞台区；呼吸照代码 pillarBreath 3.2 秒（透明度 .55↔1、纵向拉伸 1↔1.04）；去掉自加的辉光/地面光带/随机亮度/随电量变亮；卡片曲线色照代码改绿 #26c281（浅 #12a16b）。原理：逐项对齐代码的 CSS 变量与关键帧，Canvas 按同样色值/间距/遮罩/周期绘制。其他功能未动。待实机确认：光帘疏密亮度与 Gemini 预览一致、呼吸节奏自然、深浅色都对。"),
        ("v1.1.96", "2026-12-20",
         "三项。\n一、充电卡片重设计避导航栏。问题：合并卡太高，底部压到导航栏上。改法：卡内五项数据由五整行改两列小格（功率/剩余时间/电池温度/充电电流 2×2，充电上限整行在下、菜单设置不变），曲线 112→96、大数字 42→40、间距收紧，页面底部再预留导航栏高度。原理：两列排布省下约一行半高度，整页一屏放下且卡片完整落在导航栏上方，不用滑动。\n二、空调整页动画配色优化。问题：28℃ 制热整页糊成棕色、气流带太粗太浓。改法：制热色由橙改暖杏、制冷蓝提亮，整页底色染色和光晕透明度减半，气流带六条粗带改五条细带、透明度近半。原理：深色底上高饱和橙叠加就发棕，降饱和+降透明后只剩淡淡暖意，数字和按钮不被抢。\n三、充电动画换竖线光帘并设默认。照 Gemini 效果图：深蓝底一排竖直细光线垂落、车后辉光、地面反光，浅色淡蓝底蓝线；光帘亮度随电量走（演示 10→100 同步变亮）。原点阵地面下线（45° 点阵图不再用，车图回侧面插枪图+倒影），五段光影保留可切换；以前选点阵的自动切到光帘，选五段的不受影响。原理：光帘是整页背景层逐列绘制、每列相位错开慢呼吸，卡片描边/曲线同色电蓝融合。其他功能未动。待实机确认：充电卡片不压导航栏、空调 28℃ 不再棕、光帘深浅色观感与演示变亮。"),
        ("v1.1.95", "2026-12-20",
         "问题：小组件样式列表左边的预览图贴在一起、尺寸不对；车图和数据位置调不了；大号胎压面板左边只有线框没有车图，右边四个快捷按钮挤成一排。改法：预览改整幅等比缩放（小号 84×82、中号 132×66、大号 132×132，比例与桌面一致、不再溢出贴连）；新增位置调节——车图左右/上下（±30pt）、快捷按钮上下（±20pt）、电量/续航大小（80%–130%）与左右/上下（±20pt），预览实时可见、桌面同步生效；大号胎压面板左边换胎压页同款俯视车图，跟车型（S5/T5）切换、深浅色自适应、居中自适应，右边快捷按钮改 2×2（按自定义顺序取前 4 个）。原理：预览按全尺寸排版后整体缩放，内容不再超过框高；位置/大小存进按尺寸的共享配置，小组件渲染时以偏移和缩放叠加在默认排版上，不改数据与按钮意图。其他功能未动。待实机确认：三尺寸预览不贴连、滑杆偏移桌面生效、大号俯视车图与 2×2 按钮正常。"),
        ("v1.1.94", "2026-12-20",
         "问题：主驾门打开等了 30 秒，3D 车模门还是没跟随，页面只有「未锁车/车窗开着」、没有「车门开着」。深查找到真断点：探针能探到 S42=1、解析和动画也都对，但日常车况请求的码表里根本没请求逐门/后备箱码（S39/S42/S43/S44/S46）和主驾窗 S74——只请求了 S75–S77，所以每次刷新拿回来的数据里就没有车门状态，车模无从跟随。改法：日常请求码表补上这六个码（探针已实车验证服务端认这些码）；兜底核心码表故意不加，万一完整码表被服务端拒绝仍能退回核心数据。3D 页轮询同时由 5 秒改 3 秒。原理：联动链是请求→解析→动画，上一版只修了刷新时机、漏了请求码表；补齐后上报一到、3 秒内轮询拉到，车模部件即跟随。跟随总延迟仍取决于车端多久上报一次，软件侧不再叠加等待。其他功能未动。待实机确认：停在 3D 页开主驾门，「车门开着」提示出现且车模主驾门打开；逐门/后备箱同理。"),
        ("v1.1.93", "2026-12-20",
         "两项。\n一、充电页合并一页：功率曲线卡和充电数据卡合并成一张卡（上曲线、下功率/剩余时间/电池温度/电流/充电上限），整页去掉上下滑动、一屏看完。改法：大数字 56→42、曲线高度和行高压缩、间距收紧，并按屏幕高度自适应再收一档；车图位置随压缩布局对齐百分比行。原理：内容总高压到一屏以内就不需要滚动容器，刷新靠右上角按钮和停留本页每 5 秒自动回读（下拉刷新随滚动一并去掉）。同色融合不变：充电时整卡跟随电量五段色、未充电实色卡不假装在充。\n二、空调整页动画：空调真开时整页背景变成气流动画——同色柔光晕缓慢漂移+六条气流带横贯全页流动，与温度数字后的小气流带同色同源，颜色随设定温度（22℃以下制冷蓝、适中薄荷、27℃以上制热橙），调温度整页平滑变色；关空调整页恢复纯白/纯黑底。原理：只认云端回读的空调开关，动画层在内容之下、低透明度不抢数字不挡点按，不冒充状态。其他功能未动。待实机确认：充电页一屏放下不用滑、曲线与五项数据都在、车图不压百分比；开空调整页气流、调温度变色、关空调恢复纯色底。"),
        ("v1.1.92", "2026-12-20",
         "问题：实车主驾门已经打开、原始状态码里 S42 也已经是 1，3D 车模主驾门却没跟随打开，页面上还停着旧的「车窗开着」提示。查明：逐门状态解析和车模动画都没问题，断点在刷新——主页的 5 秒轮询一进子页就停，3D 页自己又从来不刷新，停在 3D 页时车况永远停在进页那一刻。改法：3D 页加与空调/充电页同口径的实时刷新，停留本页时每 5 秒静默回读车况，离开页面或切后台立即停、回前台恢复。原理：新状态一到，车模部件按逐门/逐窗/后备箱状态码自动开合动画，提示标签也同步。注意：云端是车辆上报的缓存，实车开门后约 30 秒车辆才上报，车模跟随有这个固有延迟，不是秒级同步；等上报到了就会动。其他功能未动。待实机确认：停在 3D 页打开主驾门，等约 30 秒车模主驾门打开、「车门开着」提示出现；关门后车模自动关。"),
        ("v1.1.91", "2026-12-20",
         "问题：新增的五款小组件样式没有预览，只能选名字猜样子；小/中/大三种尺寸共用一个样式选择，选了中号胶囊小号就回经典，没法各尺寸各选；车图、按钮大小和显示哪些数据都不能调。改法：「桌面小组件」页改二级菜单——小号、中号、大号分别点进去自定义：每页顶部实时预览（用当前车况示意排版），样式列表每款带小预览图点选；车图大小（70%–125%）和按钮大小（80%–125%）滑杆调节；电量、续航、电量条、状态行、位置、胎压、总里程、车图、快捷按钮逐项开关（按该尺寸实际显示的数据给开关，不摆假开关）。原理：配置按尺寸存进共享快照，小组件渲染时按自己尺寸取对应配置，三个尺寸互不影响；旧版单选样式自动迁移到对应尺寸不丢选择；车图等比缩放整车完整不裁剪，回执提示不受状态行开关影响。其他功能未动。待实机确认：三尺寸预览与桌面实际一致、滑杆大小生效、关掉的数据不显示。"),
        ("v1.1.90", "2026-12-20",
         "问题：空调页「通风留缝」用不了。查明：它发的是车窗 CMD=6 C=3，这个编码只在官方 SDK 映射表里出现过、语义从未核实，当初按留缝猜的，实测接口不同、车不执行；官方包里车窗只有开/关两个入口，映射表里也没有其它留缝编码。改法：撤掉通风留缝按钮和 C=3 指令，不再下发未核实编码，也不猜新编码冒充；一键降窗/关窗（CMD=6 C=1/2，已核实）不受影响。原理：没有核实过的接口就不发，宁可没这个功能，不拿猜的编码碰车。其他功能未动。待实机确认：空调页只剩开/关空调与一键降窗/关窗两个按钮，降窗关窗正常。"),
        ("v1.1.89", "2026-12-20",
         "问题：3D 页点车尾只有「打开后备箱」，打开了没有关闭选项；点车门只有锁/解锁弹窗、车门本身没有动画。改法：一、后备箱弹窗补关闭选项，开/关两个按钮都在，标题按云端 S39 优先的后备箱状态显示开着/关着（无上报时用本机下发值），当前状态那侧禁用、另一侧可点，状态未知时两侧都能选、不猜方向。二、四门热区拆开，点哪扇门哪扇门立即演示开合动画，同时弹锁/解锁确认，标题标明是哪扇门在演示；实车该门真开着时不演示关门，以真实联动为准，关门后模型自动关。原理：后备箱开关走原 CMD=20 明确方向指令，状态判断与 v1.1.88 的 S39 联动同一口径；车门没有远程开门指令，点按动画是演示、不冒充实车开门，真实开门仍靠逐门状态码联动。T5 无独立门部件，点门仍只有锁车弹窗。其他功能未动。待实机确认：后备箱开着时弹窗能选关闭且尾门真关、关着时能选打开；逐扇点四门动画方向与点到的门一致、锁车弹窗仍正常。"),
        ("v1.1.88", "2026-12-20",
         "问题：3D 四门/四窗/后备箱动画上一版只有车窗总状态联动（四窗一起降）、后备箱靠本机下发值、四门只能手动演示，实车开哪扇门车模跟不上。改法：用探针向导实车逐个开关对照出状态码并接真联动——主驾门 S42、副驾门 S46、左后门 S43、右后门 S44，后备箱 S39，四窗 S74–S77 与四窗一一对应。原理与消歧：S74–S77 是门窗共用的「开口」码，开对应车门时该窗码也变 1，单看它分不清是门开还是窗开；软件以逐门码为准——门关着且窗码为 1 才判定窗开并降窗，门开着时该窗状态记未知不猜，关门后若窗还开着窗码仍为 1、届时自动降下来。后备箱显示改云端 S39 优先（手动开关也能跟上），无上报时退回本机下发值；主页后备箱仍明确选开/关不取反，T5 该码未验证也不会发反。顺带修车窗总状态旧口径漏主驾窗 S74、且会把开门误判成开窗。3D 页新增车门/后备箱开着提示。其他功能未动。待实机确认：逐个开门/降窗/开后备箱时车模对应部件跟随、关门后窗状态判定、主页后备箱显示与实车一致。"),
        ("v1.1.87", "2026-12-20",
         "问题：3D 确认弹窗位置对了，但弹出时没有动画、直接蹦出来，背景是普通毛玻璃不是液态玻璃，本体和箭头还是两块拼的。改法：本体与箭头合成一条轮廓的整体气泡形状，iOS 26 用系统液态玻璃整块渲染（旧系统降级毛玻璃+描边）；弹出改弹簧动画——以箭头尖为锚点从点到的部位缩放淡入，关闭时缩回箭头尖淡出，弹窗开着时再点别的部位，气泡和箭头平滑移过去。原理：过渡锚点定在箭头尖，缩放的原点就是点击部位，看着像气泡从部位长出来；玻璃形状与气泡轮廓一致，本体箭头无拼缝。弹窗位置算法未动。其他功能未动。待实机确认：点车门/车窗/车尾弹出动画与液态玻璃质感、箭头仍正指点击处、点空白和取消关闭动画。"),
        ("v1.1.86", "2026-12-20",
         "新增 S5 3D 四门/四窗/后备箱开合动画(底部面板新增「部件」页签)。改法:模型数据加面级部件标记,四门四窗后备箱从整车几何拆成独立部件挂铰链节点——四门绕前铰链竖轴开、四窗在门内下滑、后备箱绕尾门上沿抬起,车窗挂在对应车门下开门时跟门走。真实联动如实分档:车窗云端只有总状态(S75-S77 任一开),开时四窗一起降;后备箱按本机下发值;四门云端没有逐门字段,部件页开关为手动演示并已标注。要逐门联动需先探码:「更多→原始状态码」新增探针向导,上车一次只动一个部件逐步采集,自动和基准对比找出变化的状态码,复制结果发回即可接联动。T5 模型无独立门窗部件,动画仅 S5。其他功能未动。待实机确认:四门开合方向/铰链位置、四窗下滑、后备箱抬起、演示开关与车窗总状态联动。"),
        ("v1.1.85", "2026-12-20",
         "问题：3D 车窗弹窗箭头仍落在车门下方，没指在玻璃上（v1.1.81 全局坐标法、v1.1.84 去裁剪后仍偏）。查明：系统 popover 锚点走窗口坐标、弹窗层原点走 SwiftUI 全局坐标，两者与安全区原点差叠加，箭头被系统再偏移。改法：弃系统 popover，改自绘气泡——气泡层与车模场景同为全屏忽略安全区，直接用手指在场景内的本地坐标定位，两者原点同为屏幕左上角，不做任何窗口/全局/安全区换算；箭头横向跟随点击点、气泡靠边时自动收进屏内，点空白处关闭。原理：同坐标系直接定位，没有换算就没有原点差。其他功能未动。待实机确认：点车窗/竖滑玻璃/点车门/车尾，箭头尖正指点击部位。"),
        ("v1.1.84", "2026-12-20",
         "问题：3D 车模页不全屏，上下露出白边（五段光影面板溢出已修好，这是新问题）。查明：上一版为防背景把整页撑宽，给根布局加了裁剪；背景和车模场景本来靠忽略安全区延伸到屏幕上下边缘铺满，裁剪把延伸部分切掉，只剩安全区内一块，上下就露白。改法：去掉根布局裁剪，只保留限宽——面板宽度仍由安全区决定、不会再被撑出屏，背景和场景恢复延伸铺满全屏。原理：限宽管排版、忽略安全区管铺满，两者不冲突；裁剪是多余的。其他功能未动。待实机确认：3D 页上下无白边、背景铺满，五段光影开/关面板仍不溢出，车窗弹窗箭头仍正指点击处。"),
        ("v1.1.83", "2026-12-20",
         "三项。\n一、充电动画优化：电池图标填充色改跟随电量五段（与背景光影/点阵同色，不再永远薄荷绿），充电时一道高光在填充内扫过+闪电标记；车底点阵加每点相位错开的微闪（幅度小、不成波纹，仍接近静止）；续航与百分比数字变化改滚动过渡。未充电全部静止，不假装在充。\n二、空调启动动画：空调真开时设定温度旁风扇持续转动+「运行中」，温度数字后三条柔光气流带缓慢流动，颜色随设定温度（22℃以下制冷蓝、适中薄荷、27℃以上制热橙）；关空调即消失。原理：只认云端回读的空调开关，动画不冒充状态。\n三、T5 车友反馈后备箱开关没法用。查明：后备箱指令 CMD=20 编码无误（官方 SDK 映射+北京汽车 App 尾门调用双核实），问题在状态——云端车况没有后备箱字段，软件显示的已开/已关只是本机上次下发值，手动开关后就与实车不一致；以前主页点后备箱按显示取反，显示错时发的是反方向，车没动静看着像坏了。改法：主页点后备箱改弹明确选择（开后备箱/关后备箱/取消，锚定按钮、注明状态读不到），与锁车过期同口径，不再取反猜方向；小组件后备箱仍按显示切换，状态不对时先在软件里明确选一次纠正。回执仍如实显示（上电被拒 CR=259 等会明示）。待 T5 车友实机确认：明确选开/关后尾门动作与回执。"),
        ("v1.1.82", "2026-12-20",
         "新增五款小组件样式（Yard 参考图），在「更多→桌面小组件→外观→样式」里选：胶囊（中号，图标+文字胶囊钮+点阵电量条）、斜切渐变（小号，右下薄荷斜面+续航充足提示）、票据（中号，齿孔虚线分栏+已锁车印章+胎压）、胎压面板（大号，深绿俯视车形四轮胎压+右侧状态卡）、贴纸（小号，锁车胶囊签+贴纸感车图+胎压）。改法：样式选择存共享快照，尺寸匹配才启用对应布局、尺寸对不上自动回经典款；数据、快捷按钮意图、回执让位与经典款同一套，不另造状态。原理：同一份车况快照换排版，状态真假口径不变。待实机确认：五款各自尺寸下整车完整不裁、按钮可点、回执显示正常。"),
        ("v1.1.81", "2026-12-20",
         "问题：3D 车模页点车窗，确认弹窗箭头落在车门位置、没指在点到的玻璃上（开五段光影时出现）。查明：弹窗锚点旧换算拿点击的场景坐标加场景视图布局帧原点，五段背景把整页撑宽后布局帧原点偏出屏外、帧更新还有时序差，锚点被带偏。改法：手势当刻就把点击点换算成全局坐标传给弹窗层，弹窗层只减自身原点对齐，不再依赖布局帧；整页根布局同时锁死在屏幕尺寸内裁剪，背景再宽也撑不偏页面。原理：锚点坐标在点击那一刻定死，与之后布局怎么变无关，箭头尖正对实际点击处。其他功能未动。待实机确认：五段开/关时点车窗、车门、车尾，弹窗箭头都正指点击部位。"),
        ("v1.1.80", "2026-12-20",
         "问题：3D 光影页点开新增的五段充电光影后，底部面板横向溢出屏幕——页签和说明文字左右被裁、面板贴满屏宽。\n改法：五段背景光带层用 GeometryReader 锁死在屏幕尺寸内裁剪，不再把整页撑宽；底部面板和光影页内容加最大宽度约束，五段开关的长说明文字改为自动换行。\n原理：光带椭圆本身宽 520–620pt 比屏幕宽，之前只裁剪不约束尺寸，父布局按光带宽度排版，面板被居中撑出屏外；长说明文字单行不换行也会撑宽面板。约束后背景只在屏内显示、面板回到屏内留边。其他功能未动。待实机确认。"),
        ("v1.1.79", "2026-12-20",
         "问题：小组件点解锁连按几次触发的都是锁车，解不开；进一次软件再退回桌面点才解锁。查明两处叠加：一是旧安全逻辑把「车辆上报超过 3 分钟」判为状态过期，过期时解锁一律改发锁车——停着的车本来就长时间不上报，等于小组件永远解不开；二是小组件自拉云端车况时漏写车辆上报时间，过期判断永远不恢复，只有进 App 刷新才写进去。改法：小组件点锁钮先拉云端最新锁状态再决定——最新已是目标状态（想解锁而车已解锁/想锁车而车已锁定）就不重复下发、只纠正显示，不是目标才发对应指令；拉不到最新状态则一条都不发并在状态行明示，绝不按旧快照乱发锁车。刚下发过锁/解锁的保护期内以保护值为准，不被云端旧值带偏；任一方向执行中另一方向先忽略。自拉车况补写上报时间，状态行「待确认」只如实标注数据新旧、不再影响指令。原理：指令方向由点按当刻的最新状态决定，不由渲染时烘焙的旧快照决定。待实机确认：停久后小组件一次解锁、已解锁时点锁钮一次锁定、断网点锁钮不乱发且有提示。"),
        ("v1.1.78", "2026-12-20",
         "四项一起改。\n一、3D 光影：光影页加「光影环境」开关，并加入充电页同款五段光影（背景按当前电量红/橙/蓝/紫/绿五段变色动画）；两者互斥，开五段时光影环境自动关闭、主补光回中性白只留基础照明，开光影环境时五段自动关闭。另前后灯罩偏白灰一片改通透微反光：透明度大幅降低、去金属、清漆与反射只留一点，灯罩靠薄高光显轮廓，里面日行灯/尾灯透出来。\n二、小组件：底部回执占位行取消，回执改显在「已驻车·已锁车」状态行——有回执时让位先显执行中/成功/失败（成功绿、失败红），几秒消失后恢复状态信息；省下的高度给上方车图区、快捷按钮整体下挪贴近底部，默认车图与自定义车图同一显示框等比放大、整车完整不裁剪。\n三、经典布局开窗弹窗锚点：车友 v1.1.30 反馈点车窗弹窗没落在车窗钮上、箭头指错。查明确认弹窗挂在根视图，iPhone 上退化成 popover 时锚点不在被点按钮。改挂各按钮自身（经典车窗/车锁、大数字车锁/后备箱同口径），箭头朝下正指被点按钮、本体在按钮上方。\n原理：互斥开关同一状态互相清零不会叠加；小组件回执与状态共用一行、timeline 到期条目自动切回；popover 挂按钮自身锚点才准。待实机确认。"),
        ("v1.1.77", "2026-12-20",
         "问题：v1.1.70–v1.1.76 换 Metal 自写渲染后效果越改越差——白车变灰、变银，玻璃过透、轮子破碎，始终达不到原软件效果。Yard 拍板回退。改法：代码整体回退到 v1.1.69（原参数对齐版），Metal 渲染文件一并撤掉；只升版本号并加这条更新日志说明回退，其他功能与 v1.1.69 完全一致。原理：回退到已知的较好基线，不再在 Metal 线上叠改；v1.1.69 已知问题（白色略过曝、日行灯）也随之恢复原样，未做额外修改。待实机确认。"),
        ("v1.1.69", "2026-12-20",
         "问题：v1.1.67 黑漆基本正常、日行灯回来了，但红蓝白仍过曝洗白，车顶车窗反光偏白，前灯罩灰蒙蒙不透。Yard 拍板不再逐项猜参数，重新对照车模软件 APK 把全部代码参数对齐搬运。改法：解包原软件逐项提取并映射——渲染器 ACES 色调映射曝光 0.98、无辉光；灯光改回原半球光+主/补方向光+灯箱环境（删自创环境光/点光/轮廓光），三档光影主补光色强与环境强度照原表，灯箱平面解析烘焙成环境图；9 色车漆恢复原色值与金属/粗糙/清漆本值，6 档膜面照原覆写表（默认磨砂），纯色改 diffuse 本色不再乘色；玻璃/灯罩/黑顶/黑件/镀铬/卡钳/轮毂/轮胎照原材质表（S5 灯玻璃、T5 烟熏灯罩分开）；日行灯尾灯开关色值发光强度照原（关灯日行灯为深色+灰发光 1，不再常亮 2.6）；地面光池恢复原单平面双光斑与时段透明度公式，接触阴影恢复原尺寸。原理：之前洗白是自创参数叠加（非金属车漆乘色+渐变环境+四盏自创灯），与原软件金属漆+灯箱环境+ACES 曝光整套管线不一致；整套对齐后明暗层次由原参数决定。SceneKit 无虹彩、色调曲线与原 ACES 不完全相同，幽灵幻紫/彩虹变色仍为近似。其他功能未动。待实机确认。"),
        ("v1.1.68", "2026-12-20",
         "问题：v1.1.67 黑色漆面正常、日行灯亮了，但红变粉、蓝变青、白仍过曝，车顶车窗玻璃反光偏白。查明是材质白色镜面反射叠加：车漆清漆 1+粗糙 0.05 把环境白光整片叠在颜色上洗白饱和色，multiply 换色又除 0.94 增亮、浅色通道钳顶偏色；玻璃粗糙 0.05+清漆 1+双层透明反射，黑顶金属 0.2 低粗糙，顶面全反成白。改法：只改材质——车漆清漆减半、清漆粗糙抬高、环境/镜面反射压低，multiply 用原色不再增亮；玻璃改单层反射、粗糙抬高、清漆减半；黑顶去金属、粗糙抬高、反射压低；前灯罩灰蒙蒙不透同源（深灰+金属+清漆+双层反射盖住灯组），改浅烟晶、透明度 0.28→0.12、去金属、单层反射。原理：漫反射出本色，镜面反射只留一层薄高光，不再整片盖白。待实机确认。"),
        ("v1.1.67", "2026-12-20",
         "问题：v1.1.66 标准清漆所有颜色仍曝光过度——黑变灰蓝、红变粉、蓝变青，调灯光参数三版都没治好。逐行 diff 图一版（v1.1.32）后找到真根源：全套搬入时重新转换的 S5 模型数据法线 y/z 与位置反号（实测法线与面法线一致性均值 -0.17，图一版数据 +0.99），光照方向整体错乱、颜色被洗白，这不是灯光参数问题。改法：转换器修正 S5 法线符号并重新生成模型数据（修正后一致性 +0.99，与图一版同量级；T5 数据原样正确不动）；渲染管线照图一版原样搬回——环境图恢复图一版渐变调色板（摄影棚=雾面/日落=晚霞/赛博=深空，强度深色 0.85/浅色 0.65，灯色不染色），车漆恢复白底乘色换色，材质去掉 reflective 调制，相机 zFar/景深回图一版；新功能入口（9 色/膜面/光影三档/卡钳轮毂/彩绘相册/车灯开关/无倒影接触阴影/时段背景）全部保留。原理：法线对了光照才有明暗层次，门缝线条和颜色才回得来。待实机确认。"),
        ("v1.1.66", "2026-12-20",
         "问题：v1.1.64 仍过曝晃眼、门缝看不见、日行灯还是没有。深查根源：不是灯太亮——图一版（刚搬入第一版）四盏灯总量其实更高。真正源头是全套搬入时换了渲染管线：车漆改金属漆（金属度 0.85–0.94）叠灯箱亮带环境图，浅色车漆被镜面反射成整片纯白；日行灯被改成常亮材质又不写深度，被灯座灯罩压住。改法：只改光照材质、照图一版原样恢复，其他功能不动——车漆恢复非金属漫反射+清漆（各膜面档只改粗糙/清漆，电镀档保留金属感），环境图恢复柔和渐变不用亮带，灯光总量恢复图一版（环境 430+主 940+辅 260+轮廓 520、环境图 0.65、三档光影只换色温），相机恢复无曝光偏移+轻微辉光；日行灯恢复 PBR 自发光光导 2.6 常亮、开灯 3.2，灯罩/玻璃/黑件/镀铬等材质恢复图一版数值。原理：非金属车漆靠漫反射出明暗层次，门缝阴影不再被镜面白吃掉；自发光光导透过半透灯罩就是图一的日行灯。待实机确认。"),
        ("v1.1.65", "2026-12-20",
         "问题：控车反馈上下重复又遮挡——空调页顶部悬浮条和底部舒适卡各显一条同样的「执行中」，主页顶部反馈条盖住标题。改法：空调页去掉顶部、只留底部一行（开空调/降窗/除霜等非舒适指令的反馈也统一到底部这一行，不丢）；主页反馈从顶部挪到底部位置信息下面（大数字/经典双风格同口径）。原理：主页和空调页在场时计数藏顶部悬浮条、反馈改在页面底部内联显示，其余页面顶部条照常；文案还是同一份执行中/成功/失败，只换位置。待实机确认。"),
        ("v1.1.64", "2026-12-20",
         "问题：v1.1.63 液态液银标准清漆整车纯白过曝、门缝线条消失，日行灯仍灰。改法：只改光照材质——相机曝光 -0.85 并关辉光，环境光 430→110、主光 940→400、辅光 260→110、轮廓光 520→170、环境图 0.65→0.22，车漆反射同步下调，液银/珍珠白底色压暗非纯白，标准清漆粗糙度下限 0.24；灯罩透明度 0.28→0.12，日行灯改常亮材质、关灯自发光 0.9→2.8。原理：四盏灯叠加总量超 2000 把浅色车漆打到纯白、门缝阴影被吃掉；总量降到约三分之一后明暗层次回来。待实机确认。"),
        ("v1.1.63", "2026-12-20",
         "问题：全套功能搬入后车模光照变了——灯罩灰蒙蒙、日行灯不亮、车头过曝、机盖发灰，不如刚搬入第一版舒服。改法：只恢复第一版光照材质，其他功能不动——主光 2000→940、辅光改点光 260、环境光 430 并加回轮廓光 520、环境图强度 1.15→0.65，相机恢复 HDR+轻微辉光；灯罩恢复烟晶半透（透明度 0.34→0.28、单面渲染），玻璃透明度 0.67→0.45，日行灯恢复光导自发光 2.6、关灯时保留弱日行灯不再整片黑灰，尾灯自发光 0.4→1.9；车漆金属度下调、磨砂档粗糙度 0.78→0.48。原理：过曝和发灰来自光照总量翻倍加深色灯箱环境反射，灯罩灰是透明度太高又双面叠加；回到第一版参数后光线均匀、灯罩透、日行灯亮。待实机确认。"),
        ("v1.1.62", "2026-12-20",
         "问题：小组件车图位置还差一点——中号偏上、小号偏右。改法：中号车图左右不变、下移一点（y 偏移 4→8）；小号车图上下不变、左移一点（x 偏移 5→1）；尺寸和其他布局不动。原理：只改偏移量不改显示框，整车仍等比完整、不裁剪、不压左侧数据。待实机确认。"),
        ("v1.1.61", "2026-12-20",
         "问题：自选图改整图贴片后仍有问题——平面贴片与曲面车身贴合不好，看着像一块牌子挂在车侧。改法：自选图恢复原本的 UV 方式，图片直接作车漆材质贴图、按模型 UV 贴合车身曲面；整图贴片、轮廓裁剪和拖动调整位置/大小一并撤掉，点「相册图片」重新选图即可换图。原理：UV 是模型自带的表面坐标，图会随车身曲面走、贴合自然；代价是整张图会被模型 UV 切分平铺、看不出完整原图，这是原本方式的固有限制。另调小组件车图：小号视觉宽约 82 右移 5、中号实际车宽约 124 贴右右移 5，尺寸适中、整车完整不裁右、不压左侧数据（中号旧 184 宽框里实际车宽只有约 124、居中留白才显太靠左）。待实机确认。"),
        ("v1.1.60", "2026-12-20",
         "问题一：自选图整图贴片成悬空方块，图边伸到玻璃和车外，像一块牌子挂在车侧。改法：自选图改投影贴合车身侧面轮廓——贴图先按腰线以下下车身轮廓（含双轮拱）裁剪，轮廓外透明露出车漆，再贴到随车身曲面收分的弯曲网格上；拖动/捏合/滑杆改为移动和缩放轮廓内的图，贴合轮廓不动。原理：方块感来自平面贴片超出车身的部分，裁剪去掉超出部分、网格 z 随腰线裙边两端内收贴合曲面，图就像喷在车身上。\n问题二：小号小组件车图恢复默认后又太小。改法：小号恢复 v1.1.58 大尺寸（视觉 88×52）但整体右移、左侧数据区固定宽度不被压缩；中号 184×66 同样右移贴右。原理：上一版放大挤压数据是因为车图布局框占宽，改视觉放大+右移后数据区宽度不变、车图贴右，整车仍等比完整不裁剪。待实机确认。"),
        ("v1.1.59", "2026-12-20",
         "问题：v1.1.57 把小号/中号小组件车图放大后，小号车图挤压左侧电量/续航数字（显示省略号），中号车图又太靠左，整体不如以前。\n改法：小组件车图恢复以前默认尺寸位置——小号 88×52→66×42、中号 184×66→136×51，偏移不变，大号和主页不动。原理：左侧数据区与车图共用一行总宽，放大车图必然压缩数据区；恢复默认框后数据完整显示、车图位置回到原来；车图仍 scaledToFit 等比完整显示，整车不裁剪、两边不被挡。待实机确认。"),
        ("v1.1.58", "2026-12-20",
         "问题：自选图彩绘走模型 UV，整张图被切成碎片平铺在车身上，看不出原图。\n改法：自选图改整图贴片——完整一张图贴在车身左右侧面成整体，车漆保留在图外；彩绘页点「拖动调整位置」后在车身上拖动移动、双指捏合缩放，也可用大小滑杆和复位，位置大小自动记住。原理：贴片是独立平面贴合侧面，不再用 UV 采样，图不碎；平面与曲面车身有细微贴合差，属贴纸式贴法。预设图案仍走 UV。待实机确认。"),
        ("v1.1.57", "2026-12-20",
         "问题：主页车图没问题了，但小号和中号小组件里车图偏小，彩绘细节压缩在一起看着不舒服。\n改法：小号车图显示框 66×42→88×52、中号 136×51→184×66，占满电量数字右侧可用区。原理：车图本身是高清透明图，只是显示框太小被压缩；放大显示框、仍等比适配（scaledToFit）整车完整不裁切，细节自然展开。大号和主页不动。待实机确认。"),
        ("v1.1.56", "2026-12-20",
         "问题：保存的自定义车图在主页车头和车尾被裁掉一截，整车不完整。\n改法：保存快照时相机拉远（距离 9.2→12.6），整车完整入画；抠好的车身放进横向透明画布时占宽从 94% 收到 86%、上下也留边。原理：快照是竖屏画幅、横向视野窄，原距离下整车横向投影比快照还宽，车头车尾在快照里就已经出画，主页只是等比显示这张已裁的图；拉远后快照里整车完整，画布再留边距，显示不贴边。已保存的旧车图需在 3D 页重新保存一次才换新图。待实机确认。"),
        ("v1.1.55", "2026-12-20",
         "问题一：点车窗弹窗箭头还是落车门。上一版改手势起始点没解决——真根源是坐标系：点击坐标是全屏（含状态栏安全区）的，弹窗层在安全区内、原点下移一个安全区高度，箭头整整低一截。改法：锚点统一换算全局坐标（场景框原点+点击点−弹窗层原点），箭头尖正对点击的玻璃。\n问题二：保存车图主页是竖屏整张黑图。根源：快照只渲染场景，旧代码把黑白底设在视图背景色上不进快照，两张快照都是透明底，差分算出整幅不透明黑。改法：黑白底改设场景背景进快照，差分抠出透明车身再合成横向透明画布，只留车、与主页背景融合；抠图失效时保存直接失败提示，不再存黑图；旧版存下的竖黑图读取时自动作废、主页回默认图，重新保存一次即可。\n另改：涂鸦融合进底部「彩绘」页签，右上角涂鸦按钮去掉——彩绘页里点「涂鸦」开始画、画笔/贴纸/清除都在同一页，点「完成涂鸦」或切页签/收起面板自动退出涂鸦恢复旋转。另优化首次进 3D 卡顿：车模几何解码改后台线程预热（主页停留 0.3 秒启动），不卡主页，进 3D 直接复用缓存。待实机确认。"),
        ("v1.1.54", "2026-12-20",
         "问题：前车灯光束和前保险杠衔接突兀，前唇下方一道白光像贴上去的；后尾灯两团红光晕是前后竖向排列，和车身方向对不上。\n改法：光束平面起点后移藏进车头下方，贴图近端加渐隐遮罩，光从车头下慢慢漫出来再向前放散；尾灯两团光晕改沿车宽横向排列、贴合车尾，车长方向收短。原理：光束贴图近端原来透明度不低，边缘正好压在前唇下方形成硬边；近端归零渐升后没有可见起点。尾灯光晕排布轴此前沿车长方向，换到车宽方向即与尾灯横贯车尾的走向一致。\n另改保存车图：保存角度改与主页默认图一致的左前 45°（车头朝左、露左侧车身），黑白双底差分抠透明后合成与默认图同比例的横向透明画布，主页和小组件同图显示；当前彩绘/涂鸦/车漆随保存保留。待实机确认。"),
        ("v1.1.53", "2026-12-20",
         "问题：点车窗弹出的确认弹窗箭头指在车门上，没指回车窗。\n改法：弹窗锚点改实际点击点——玻璃滑动升降时用手势起始点（手指落在玻璃上的位置），不再用滑动后的位置；点按锚点也不再上移偏移，箭头尖正对点击处。原理：滑动触发时手指已滑到车门位置，旧代码拿滑动后的坐标当锚点，箭头自然指车门。待实机确认。"),
        ("v1.1.52", "2026-12-20",
         "问题：旋转缩放好了，但前大灯光束太强成一团白、尾灯红光太散；底部功能面板常开占地方。\n改法：前大灯光束透明度大幅弱化、拉长渐隐（近灯不爆白、远端慢慢散开），尾灯红光收窄弱化；底部面板默认收起只留「车漆/卡钳·轮毂/光影/彩绘」页签行，上滑或点页签展开，下滑或点当前页签/箭头收起。原理：光池是加色混合贴图，浅色背景上原透明度会叠成白团，降透明度+拉长平面让渐变摊开；面板展开状态只影响控件层显隐，不动场景。待实机确认。"),
        ("v1.1.51", "2026-12-20",
         "问题：能旋转了，但上下拖车身会侧翻到接近竖起来，跟手不对。\n改法：标准轨道——水平拖绕竖轴转、垂直拖只调俯仰且限幅（不钻地、不翻滚），相机 up 始终竖直。原理：俯仰上限原来 77° 接近俯视，车像竖起来；收紧到约 49° 并明确相机朝上方向，地面始终在下。另改前车灯：整片光池换左右两束放散型扇形光束，近灯亮远端渐隐。待实机确认。"),
        ("v1.1.50", "2026-12-20",
         "问题：v1.1.49 页面和功能都正常，但车模拖不动、转不了。\n改法：自定义手势（拖动旋转/双指缩放/点部位/双击回正）改为按名字标记判断是否已安装，缺了就装上；拖动与缩放可同时进行，松手惯性保留。原理：3D 视图初始化自带一套相机手势，旧代码用「手势列表为空才装自定义手势」判断，列表永远不空，自定义手势从没装上。待实机确认。"),
        ("v1.1.49", "2026-12-20",
         "问题：3D 页越修越偏，布局修复把车模拉伸撕裂，旧背景/倒影/顶点色皮肤也和车衣工坊原版观感对不上。\n改法：旧 3D 数据和旧背景整套删掉，照车衣工坊原软件全套搬进来——S5/T5 模型重新转换（保留真 UV，彩绘严丝合缝贴车身）；9 色高定纯色选色联动卡钳与轮毂；6 档膜面质感（默认磨砂，与原软件一致）；卡钳 6 色、轮毂 4 档；3 档光影环境（极简摄影棚/日落海岸/赛博霓虹夜，灯箱环境图出长条高光）；车灯开关在右上角，开关模型车灯发光并带车前车后地面光池；背景换原软件的时段渐变，自动按时间在夜里/上午/中午/下午/黄昏/夜晚间渐变，也可手动固定时段；车底没有倒影，只有一块接触软阴影，和原软件一致。彩绘仍是自有图案+相册选图走 UV 通道（原卡通彩绘是第三方 IP，不内置）。\n原理：原软件是横屏车机 fov35°，竖屏照搬车会被裁掉大半；这边竖直 fov 提到 50°、默认距离按车长占屏宽反算，车完整入画、留白给背景渐变。幽灵幻紫/彩虹变色系统无真虹彩，是高金属低粗糙近似，界面已明示。T5 原模型 UV 只有一小角，转换时已放大恢复全幅。观感与帧率待实机确认。\n"),
        ("v1.1.48", "2026-12-20",
         "问题：v1.1.45–v1.1.47 修布局和背景下拉时车模被横向拉伸撕裂，越改越烂。\n改法：停猜，代码逐字退回 v1.1.35 基线，只升版本号并加本条日志，先验证基线本身车模正常；布局修复、背景下拉、部件动画这一版都不含。\n原理：与基线逐字一致后若车模恢复，说明问题出在之后的改动；若仍异常，说明基线本身或安装环境有问题，排查范围先收窄再动手。"),
        ("v1.1.35", "2026-12-19",
         "问题：3D 页只有 5 种车漆、卡钳轮毂灯光都不能调，定制玩法比车衣工坊少一大截。\n改法：照工坊功能结构扩充（界面自写、卡通彩绘图不搬，用自有图案+相册选图）——底部定制面板分「车漆/卡钳·轮毂/灯光/彩绘」四页：车漆扩到 11 色（液态液银/幽灵幻紫/冰川极光绿/曜石黑/陶瓷珍珠白/钛空灰/赛道烈焰红/深海电光蓝/香槟玫瑰金+星云粉/幻视白，对应色沿用已校准色值，特殊色靠金属度/环境反射区分质感，幽灵幻紫是近似变色龙感非真虹彩）；卡钳 7 色可选；轮毂 5 种颜色（原厂双色/精工亮银/枪灰锻造/黑武士/香槟古铜，造型是模型固定款式只能换色、界面明示）；灯光环境三档（摄影棚/日落海岸/霓虹夜）与背景切换分开可自由组合；彩绘页含 6 款自有皮肤+相册选图+保存为我的车图。另加「深蓝展厅」背景：深蓝渐变+地面光束+镜面反光自写重做，加入右上角背景切换并记住，五段光影保留。全部选择自动记住，保存车图带车漆/卡钳/轮毂/彩绘全部效果。\n原理：卡钳是模型独立材质分区，换色只改该材质；轮毂面与镀铬件混在同一材质类，靠顶点色只染轮区顶点、镀铬车标不动；灯光环境只调四盏灯强度色温不动背景。特殊色观感与轮区染色边界待实机确认。"),
        ("v1.1.34", "2026-12-19",
         "问题：v1.1.33 实机 3D 页整车品红、选车漆和切皮肤都不生效、右上角按钮半截出屏、五段光影背景中间一道硬分界。\n改法：皮肤不再用 GPU 着色器，改 CPU 按车身坐标逐顶点算颜色（预设图案/相册图三平面采样同口径），原车漆走材质色直出；背景光影层限宽裁剪，顶部返回/背景/涂鸦按钮全部回屏内；地面改半透明与光影渐变融合。\n原理：品红是着色器在实机编译/绑定失败的典型色，且着色器盖住了车漆乘色所以切换全不生效；顶点色不依赖 GPU 绑定，算不出就退纯车漆，绝不品红。按钮出屏是光影层 620pt 宽光带把整页布局撑出屏幕。\n另修：主页右上角刷新钮按了像没按、状态点不变绿。旧原理：点按确实立即拉云端车况缓存，但静默无转圈无振动，5 秒轮询在途时点按还会被直接吞掉；状态点橙色是因为车辆上报时间超过 3 分钟，刷新只是取云端缓存、唤不醒车上报，所以不变绿。改法：点刷新立即拉取不等轮询，刷新中按钮转圈，成功振动一次、上报新鲜状态点立即变绿；拉取成功但上报仍旧时橙点保留并明示「已刷新，车辆数据更新于 X · 车未上报新数据」；失败振动区分+文案提示。"),
        ("v1.1.33", "2026-12-19",
         "问题：新版发布后要自己去「更多→检查更新」才知道；旧更新弹窗是系统大窗，点「稍后」就再也不提示，想更新时反而找不到。\n改法：冷启动自动检查更新，有新版弹紧凑小卡（版本号+更新说明，说明长可滚动），两个选项——「马上更新」跳下载地址，「本版本不再提示」点了这个版本以后打开不再弹、等更新的版本发布才再弹；也可以点空白处只关这一次，下次打开还会提示。「更多→检查更新」手动点不受「不再提示」影响，照样能更新。已是最新、断网查不到都不弹窗打扰；未激活时不弹、不挡激活流程。\n原理：启动时拉公开版本文件比对 build 号，「不再提示」把该 build 记在本机，冷启动只有新版 build 更大才弹；点空白关闭不记任何东西，所以下次还会弹。本版装上后暂时没有更新版，弹窗要等下一版发布时才能看到。\n另加：登录页加车型选择（阿尔法 S5/T5，默认上次选择、首次默认 S5）。问题：以前 T5 车友登录进来默认按 S5 显示，还要去「更多→外观与关于」改一次。改法：登录时直接选车型，进主页车图/车型名/充电页/小组件/3D 全部按所选车型；设置里的车型选择保留，两处写同一偏好、保持一致。原理：选择即写入与设置页相同的车型存储（App Group，小组件同步），登录成功后各页面读的都是这一份。\n另修：3D看车开关关着时主页/更多入口全隐藏，开关又藏在「外观与关于」里，找不到车模也找不到入口。改法：「更多→车辆详情」的3D看车入口常显，关着时标注「已关闭·点此开启」，点一下自动开启并进入，主页入口随之恢复；开关本身仍在「更多→外观与关于」。原理：入口常显作找回路径，开关只控制主页等处的入口显隐与预热，不再把功能藏到无处可寻。\n另改：3D 页背景不好看。改法：把充电页五段光影搬到 3D 页作新背景并设为默认——按当前电量五段变色（红/橙/蓝/紫/绿），光带缓慢漂移呼吸，与充电页同一套配色动画；晚霞/雾面/纯黑/浅色展厅保留，点右上角背景图标循环切换并记住选择。原理：3D 页底层复用充电页光影层，车模场景背景透明透出，地面倒影颜色随电量段融合，白车靠轮廓光和倒影与背景分开；电量跨段时背景平滑换色。\n另修：3D 页车漆停在旧存的「星钻黑」，整车黑的与实车白车黑顶对不上。改法：默认车漆极狐白，旧选择一次性重置为极狐白，之后手动选的颜色正常记住、不会每次重置。\n另修：3D 页车肚子下面有个小东西——那是左右后视镜。问题：镜子几何是整车坐标，节点只设了折叠枢轴没设位置，渲染时被整体偏移到车底。改法：节点位置同设到镜根，镜子回到前门上方，锁车折叠照常。原理：枢轴决定绕哪转，位置决定放哪，两个都设到镜根才原地折叠。\n另改：「旋转看车」和「交互控车」分成两个重复。改法：合并为「看车控车」一个模式，拖动旋转缩放照常，点车门/玻璃/车尾直接弹控车窗（贴点击位置、箭头指部位），顶部只剩「看车控车」和「涂鸦」。原理：移动距离小才算点按，拖动时点按自动取消，两手势不打架；双击回正不误弹。\n另改：车漆颜色与实车对不上，星钻黑偏蓝灰。改法：五色（冰灰/极狐白/星钻黑/星云粉/幻视白）按官方宣传图与实车图车身主色采样校准（官方未公开色号数值，是采样近似），色卡圆点同步；每色独立材质参数——星钻黑底色压到近黑中性、环境反射减半黑得正，低清漆粗糙度出细闪高光；幻视白微蓝紫珠光与极狐白纯白区分，星云粉浅暖粉陶带陶瓷闪烁感，冰灰冷灰金属。原理：旧版五色共用一套材质且环境反射过强，黑漆被背景染成蓝灰；分色调粗糙度/金属度/环境反射倍率后各色质感分开。\n另改：3D 页顶部一排页签占地方。改法：页签全部取消，进页面默认就是看车+控车（拖动旋转、点部位控车），涂鸦入口挪到右上角小按钮（画笔+涂鸦），点进涂鸦、点「完成」退出。\n另加：涂鸦升级第一期——预设皮肤+自制车图。问题：涂鸦只有画笔贴纸，玩法太少。改法：涂鸦面板加 6 款原创皮肤（幻彩渐变/赛道条纹/丛林迷彩/星空/火焰/极光波纹），选了即时上车、能和画笔涂鸦叠加、记住选择；点「保存为我的车图」，软件按主页车图角度把当前车模（皮肤+涂鸦+车漆）离屏渲染、抠透明底、自动裁剪优化，替换主页和小组件车图，每人打造自己的车模图；S5/T5 各存一张互不影响，「恢复默认车图」一键还原。原理：内嵌车模几何没有 UV 坐标贴不了贴图，皮肤改用着色器按车身坐标程序化生成图案，长在车身上旋转不游走；抠图用黑白双背景差分算透明度，边缘半透明也准，裁掉透明边距并压尺寸后存 App Group 共享区，小组件同步刷新。皮肤观感与车图角度待实机确认。\n另加：相册选图当皮肤。问题：预设皮肤就 6 款，想要大花袄那种自己的图案没有。改法：涂鸦面板皮肤行加「相册选图」，从相册选任意图片即时贴上车，图案大小可调（滑杆调平铺密度，花能放大缩小）；选的图压缩后只存本机不上传，退出重进记住，切回预设皮肤/原车漆后图还在、再点相册选图恢复上次图，「换一张」重新选；画笔涂鸦可叠加，保存为我的车图同样带相册皮肤。原理：车模几何没有 UV 贴不了常规贴图，改三平面投影采样——按表面朝向在侧面/顶面/前后三组坐标间加权混合贴图，接缝只在曲面过渡带且被抹平；图片平铺重复，密度决定花的大小。接缝与图案方向待实机确认。"),
        ("v1.1.32", "2026-12-19",
         "问题：旧 3D 车模前灯/拉手/尾灯一直不对、没验收过，车型选 T5 时 3D 页显示的还是 S5。\n改法：3D 车模整体换成智行车衣工坊的 S5/T5 真模，按车型自动切换，主页小车模同步换；S5 卡钳改绿与实车一致，锁车后视镜真折叠；T5 玻璃改半透明透见内饰、前后灯加自发光，卡钳保持绿（T5 模型无独立镜面部件，锁车不折镜、不假装）。换漆/背景/涂鸦/点车门玻璃车尾控车都保留。\n原理：SceneKit 不能直读 GLB，两个模型离线转换成本软件的内嵌分片格式（材质归 15 类、位置量化+法线压缩），S5 按真车长 4.82 米缩放、后视镜单独分片绑枢轴折叠；几何缓存按车型各一份，切换不串。旧高模分片已从包中移除，包体积不涨反降。实机灯组/玻璃/帧率待确认。\n另修：数据过期点车锁的锁定/解锁弹窗太丑太大、箭头没对准按钮——改紧凑小窗锚定车锁按钮，箭头指按钮、本体在上方不遮胎压底部，锁定/解锁并排，经典页同改。"),
        ("v1.1.31", "2026-12-19",
         "问题：停车下车后车实际没锁，软件还显示已锁车，刷新也不变；这时点锁钮会按显示取反发成解锁，要再点一次才锁上。\n改法：车辆数据超过3分钟没上报就标「状态可能不是最新/待确认」，锁钮点下去不再取反，而是明确选锁定或解锁；小组件状态过期时点锁钮只发锁车。锁车回执成功后多回读几次确认，上报没追上如实提示待更新。\n原理：云端车况是车辆上报的缓存，手动开门后没上报新状态时刷新拿到的还是旧值；以前软件不看上报时间、还按旧状态取反。现在用车辆上报时间判断新旧，不确定时只做无害的锁车，解锁必须明确选择。"),
        ("v1.1.30", "2026-12-19",
         "问题：准备分享给车友试用，但裸 IPA 发出去就能被转发重签，谁都能用。\n改法：加分享授权——登录后要激活才能进主界面，一人一车一码，码绑这台车的 VIN 并带到期日；授权编号和到期日在「更多→外观与关于」常显，截图能溯源；小组件/快捷指令控车前同查，没激活控不了车。\n原理：激活码是作者私钥签名的，App 里只有公钥只能验真伪、造不出码，改编号/到期日签名就失效；被停用的编号联网拉名单拦截，断网用缓存不锁正常用户。如实说：防普通转发和随手改码，防不住高手改包删校验。"),
        ("v1.1.29", "2026-12-19",
         "问题：车型选 T5 时，充电页未充电状态显示的还是 S5 侧面图。\n改法：换 Yard 新给的 T5 侧面图，白底抠透明、车底地面影和原图倒影去掉，倒影仍由页面翻转渐隐接上；S5 未充电图不变。\n原理：未插枪状态按车型分开取图，T5 车身更高，按与插枪图相同的 76 高对齐胎底、车身宽度不变，切换车型/充电状态不跳大小。插枪/演示的带桩图、点阵45°图都不动。"),
        ("v1.1.28", "2026-12-19",
         "问题：充电页车图一切换就变大变小——未插枪车大、插枪车缩一圈、点阵车又高还压控件；主页车图轮子下面有白块。\n改法：充电车图改固定舞台，插枪图放大补回充电桩占的宽度，点阵图收窄上移，三张图车身一样宽、胎底落在同一条线，切换只淡入淡出；主页 S5 车图前杠下唇/前后轮胎外/后门槛下的地面高光白楔压成阴影色。\n原理：以前按整图框等宽对齐，三张图里车身占比不同所以跳；现在按车身对齐。主页与小组件共用同一张图一并干净，S5/T5画布同尺寸、主页固定框显示一样大。"),
        ("v1.1.27", "2026-12-19",
         "问题：充电页未插枪的侧面车图还是旧图。\n改法：换 Yard 新给的 S5 侧面图，白底抠透明、车底地面影去掉，车底倒影仍由页面翻转渐隐接上。\n原理：S5/T5 未插枪共用这一张，插枪/演示的带桩图和点阵45°图都不动。"),
        ("v1.1.26", "2026-12-19",
         "问题：「剪影扫光」理解错了——要的是最开始那种按电量整页变色的五段光影，不是车压黑扫光；点阵车图抠坏了边、车底还留着阴影，演示跨电量段时点阵颜色和整页不同色。\n改法：「剪影扫光」换成「五段光影」，车恢复原侧面插枪图白色光泽+车底倒影，整页背景按电量五段变色；点阵车图重新抠图并把车底阴影整片去掉，点阵收窄只铺车模正下方、点更小更软。\n原理：点阵颜色改随电量连续平滑过渡，跨段时与整页背景同色不打架；演示10%→100%保留。"),
        ("v1.1.25", "2026-12-19",
         "问题：点阵款右侧还是侧面车图、车底阴影和点阵打架；整页扫光把车压黑没光泽。\n改法：点阵款换左前45°插枪+充电桩新图，抠透明并去掉车底阴影，点阵在车正下方替代阴影；剪影扫光回最开始那种——原侧面插枪图压暗成剪影、轮廓光扫过车身，背景恢复五段光影。\n原理：两款特效各用一张图、互不干扰；颜色仍跟电量五段，演示10%→100%保留。"),
        ("v1.1.24", "2026-12-19",
         "问题：点阵变成45°舞台+大黑面板，浅色车块发黑不融合；扫光车纯黑没光泽。\n改法：点阵回原布局只铺车正下方，浅色背景改段色淡染融合，扫光车恢复白色光泽、光带压淡。"),
        ("v1.1.23", "2026-12-19",
         "B点阵45°舞台、C剪影整页扫光、充电演示电量10%→100%爬升看五段色（演示文案明示演示中，不冒充真充电）。"),
        ("v1.1.22", "2026-12-19",
         "问题：后台记录开着精确GPS常驻，不开车也耗电、蓝点常亮。\n改法：平时只开系统显著位置变化哨兵，车速>3km/h才开GPS记录，车速归零+锁车+手机静止30秒收段关GPS。\n原理：iOS后台不能常驻轮询车速，靠哨兵唤醒查车速；起步头一小段可能晚几十秒开记，是省电的取舍。"),
        ("v1.1.21", "2026-12-19",
         "S5/T5主页与小组件车图保留原图底部阴影不再发飘；胎压俯视图分车型（S5/T5各用各的）；B点阵改车底辉光池+密网格，B/C深浅模式分别优化。"),
        ("v1.1.20", "2026-12-19",
         "S5主页/小组件换左前45°新图，T5主页/小组件左前45°、充电页左侧带充电桩图，胎压深浅新俯视图；充电特效B点阵地面/C剪影扫光可切换，新增充电演示开关，车图与百分比平行。"),
        ("v1.1.19", "2026-12-19",
         "问题：分享给T5车友没有对应车型，AI生成的T5车图不对。\n改法：外观与关于可选择阿尔法S5/T5，T5换24款真车图，主页/充电页/小组件同步；3D看车做成可开关选项。"),
        ("v1.1.18", "2026-12-19",
         "新增车型选择（S5/T5同步车图与车型名）与3D看车开关（默认开，关掉隐藏入口并停预热）。"),
        ("v1.1.17", "2026-12-19",
         "问题：没开车也记录行程。\n改法：手机速度+云端车辆速度双条件确认才开段，停车锁车自动收段，等红灯不切段。"),
        ("v1.1.16", "2026-12-19",
         "问题：满电100的百分号被车图盖住。\n改法：电量≥99.5%时车图收窄让开百分号，两位数保持原尺寸。"),
        ("v1.1.15", "2026-12-19",
         "充电上限可设置：60%–100%步进5%，走真指令下发，回执确认才算成功、失败回滚。"),
        ("v1.1.14", "2026-12-19",
         "充电页下方数据卡与背景/功率图同色融合，跨电量段平滑过渡。"),
        ("v1.1.13", "2026-12-19",
         "充电功率图与背景动画同色融合（A方案），颜色随电量五段实时变化。"),
        ("v1.1.12", "2026-12-19",
         "充电页电池图标按真实电量填充并往返动画，「充电中」加呼吸绿点；未充电静止显示真实电量。"),
        ("v1.1.11", "2026-12-19",
         "主页顶部精简：自动刷新开关移入更多→设置，锁车/驻车状态并入实时刷新行。"),
        ("v1.1.10", "2026-12-18",
         "主页停留时每5秒静默自动刷新（带自动/手动开关，默认自动并记住选择），切页/后台即停。"),
    ]
    var body: some View {
        DetailPage(title: "检查更新与日志") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前版本 \(updater.currentVersionText)")
                            .font(.headline).foregroundColor(Theme.ink)
                        Text(updater.available.map { "发现新版本 v\($0.version)" }
                             ?? "点右边查有没有新版")
                            .font(.caption).foregroundColor(Theme.ink3)
                    }
                    Spacer()
                    if updater.available != nil {
                        Button("马上更新") { updater.openDownload() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Theme.mint).cornerRadius(10)
                    } else {
                        Button(updater.checking ? "检查中…" : "检查更新") {
                            Task { await updater.checkManually() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Theme.mint).cornerRadius(10)
                        .disabled(updater.checking)
                        .opacity(updater.checking ? 0.6 : 1)
                    }
                }
                Text("更新走安装页面用原证书重新签名，覆盖安装保留数据、不要卸载旧版。下面是每个版本的更新日志。")
                    .font(.caption).foregroundColor(Theme.ink3)
            }.frame(maxWidth: .infinity, alignment: .leading).card()
            ForEach(entries, id: \.0) { e in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(e.0).font(.headline).foregroundColor(Theme.ink)
                        Spacer()
                        Text(e.1).font(.caption).foregroundColor(Theme.ink3)
                    }
                    Text(e.2).font(.subheadline).foregroundColor(Theme.ink2)
                        .lineSpacing(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
            Text("更早版本记录见软件内更新弹窗与发布说明。")
                .font(.footnote).foregroundColor(Theme.ink3)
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
                        carImage(CarTopImage.top(isT5: Prefs.isT5, dark: scheme == .dark),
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
        let warn = kpa.map { $0 < 200 || $0 > 320 } ?? false   // >3.2bar 才红，与主页一致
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
            VStack(spacing: 0) {
                Text("按尺寸自定义").font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 4)
                Text("小号、中号、大号各自一页：预览、调节、样式、显示数据、快捷按钮和外观都在同一页，点进去改。")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 6)
                MenuLink(icon: "square", title: "小号小组件",
                         note: CarSnapshot.widgetLayoutName(
                            CarSnapshot.load().widgetConfig(size: "small").layout ?? "classic")) {
                    WidgetSizePage(size: "small", title: "小号小组件")
                }
                menuDivider()
                MenuLink(icon: "rectangle", title: "中号小组件",
                         note: CarSnapshot.widgetLayoutName(
                            CarSnapshot.load().widgetConfig(size: "medium").layout ?? "classic")) {
                    WidgetSizePage(size: "medium", title: "中号小组件")
                }
                menuDivider()
                MenuLink(icon: "square.grid.2x2", title: "大号小组件",
                         note: CarSnapshot.widgetLayoutName(
                            CarSnapshot.load().widgetConfig(size: "large").layout ?? "classic")) {
                    WidgetSizePage(size: "large", title: "大号小组件")
                }
            }.card()
            VStack(alignment: .leading, spacing: 8) {
                Text("怎么添加").font(.headline)
                Text("1. 先在本页点「立即同步并刷新车况」\n2. 回桌面长按空白处 → 左上角「+」→ 搜「W控车」→ 添加（小/中/大三种尺寸）\n3. 按钮和外观在各尺寸页里改，不用长按编辑小组件\n4. 若小组件还显示 --%，长按删掉旧小组件，重新添加一次")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("小组件数据走 App 与小组件的共享区。AltStore/SideStore 重签会给共享区改名，App 已自动识别真实组名（见上方状态里的组名）；若状态显示不可用，覆盖安装新版后删掉小组件重新添加。")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }.card()
        }
        .onAppear { state.syncWidgetSnapshot(car: state.car) }
    }
}

/// 外观（三种尺寸共用一份配置）：放进每个尺寸的自定义页。
/// 快捷按钮已改成每个尺寸自己的小模块格子（见调节里「快捷按钮」），
/// 不再有全局种类/顺序设置。改动即存共享快照并刷新桌面。
struct WidgetGlobalSettingsView: View {
    @State private var style: String =
        CarSnapshot.load().widgetStyle ?? "smart"
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("外观（三种尺寸共用）").font(.headline)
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
    }
    private func save() {
        var snap = CarSnapshot.load()
        snap.widgetStyle = style
        snap.save()
        WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
    }
}

/// 单个尺寸小组件的自定义页（v1.3.0 模块化，v1.4.9 关互锁）：
/// 第一排就是模块（电量百分比/续航里程/车图/充电功率/位置/
/// 快捷按钮/反馈），点哪个调哪个。每个模块设置都一样：
/// 上下、左右、尺寸大小；电量/续航另加字体大小和字体粗细
/// （两项分开），充电功率另加字体大小，快捷按钮另加间距和
/// 小模块格子（逐格添加
/// 功能、格子间可交换）。保持三层：背景最下、车图中间当
/// 底图可放大、功能模块最上；功能模块之间可以互相重叠，
/// 滑杆只受画布边界限制。预览里每个模块都有虚线框。
/// 调节先在草稿里预览，点「保存」才写入独立配置存储。
struct WidgetSizePage: View {
    var size: String
    var title: String
    @State private var cfg: WidgetSizeConfig
    @State private var savedCfg: WidgetSizeConfig
    @State private var element: String = "soc"
    @State private var justSaved = false
    @State private var selectedSlot: Int = 0
    private let snap = CarSnapshot.load()

    init(size: String, title: String) {
        self.size = size
        self.title = title
        // 旧配置若已出界，进页先收回画布内再调（重叠保留）
        let raw = CarSnapshot.load().widgetConfig(size: size)
        let c = raw.sanitized(size: size, layout: raw.layout ?? "classic")
        _cfg = State(initialValue: c)
        _savedCfg = State(initialValue: c)
    }

    private var layout: String { cfg.layout ?? "classic" }
    private var dirty: Bool { cfg != savedCfg }

    private var elements: [(key: String, title: String)] {
        WidgetModules.present(size: size, layout: layout, cfg: cfg)
            .map { (key: $0, title: WidgetModules.name($0)) }
    }
    /// 选中模块若被关掉显示/换样式不存在了，回落到第一个模块
    private var activeElement: String {
        elements.contains { $0.key == element }
            ? element : (elements.first?.key ?? "soc")
    }

    private func ptText(_ v: Double) -> String {
        v == 0 ? "默认" : "\(v > 0 ? "+" : "")\(Int(v)) pt"
    }

    /// 每模块同一套设置：左右 / 上下 / 尺寸大小（框内整体）；
    /// 电量/续航另加字体大小、字体粗细，充电功率另加字体
    /// 大小，快捷按钮另加间距。
    @ViewBuilder private var adjustSliders: some View {
        let key = activeElement
        // 偏移范围按画布放宽（v1.5.7）：以前 ±80pt，反馈行
        // 基础框在左半边，滑杆拉到最右 +80 也只到画面中间，
        // 胎压在右半边想往左移同样不够。实际能移多远由
        // 画布边界二分钳制，滑杆范围只管够不够得着。
        adjSlider("左右", moduleBinding(key, \.dx), -420...420, 2, ptText)
        adjSlider("上下", moduleBinding(key, \.dy), -420...420, 2, ptText)
        adjSlider("尺寸大小", moduleBinding(key, \.scale, default: 1),
                  WidgetModules.scaleRange(key), 0.05,
                  { "\(Int(($0 * 100).rounded()))%" })
        if key == "soc" || key == "range" || key == "charge" {
            adjSlider("字体大小",
                      moduleBinding(key, \.fontScale, default: 1),
                      0.6...1.6, 0.05,
                      { "\(Int(($0 * 100).rounded()))%" })
        }
        if key == "soc" || key == "range" {
            adjSlider("字体粗细", Binding(
                get: { Double(cfg.module(key).weightValue) },
                set: { v in
                    cfg.materializeModules()
                    cfg.modules?[key]?.weight = Int(v)
                }), 0...5, 1,
                      { ["细", "常规", "中等", "半粗", "粗", "特粗"][Int($0)] })
        }
        if key == "tire" {
            VStack(alignment: .leading, spacing: 6) {
                Text("排布")
                HStack(spacing: 8) {
                    ForEach([(0, "横排四轮"), (1, "2×2 四轮")],
                            id: \.0) { style, title in
                        Button {
                            cfg.materializeModules()
                            cfg.modules?[key]?.tireStyle = style
                        } label: {
                            Text(title).font(.subheadline)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(cfg.module(key).tireStyleValue
                                            == style
                                            ? Theme.mint
                                            : Theme.ink.opacity(0.08))
                                .clipShape(Capsule())
                                .foregroundColor(
                                    cfg.module(key).tireStyleValue == style
                                        ? .white : Theme.ink)
                        }.buttonStyle(.plain)
                    }
                }
                Text("默认横排四轮全显；2×2 两行显示，模块框自动长高。")
                    .font(.footnote).foregroundColor(Theme.ink3)
            }
        }
        if key == "buttons" {
            adjSlider("按钮间距",
                      moduleBinding(key, \.spacing, default: 8),
                      0...24, 1, { "\(Int($0)) pt" })
            buttonSlotEditor
        }
    }

    /// 快捷按钮小模块格子编辑（v1.3.3 Yard 定）：有几个按钮
    /// 就显示几个框，每个按钮是一个小模块——先点一个格子，
    /// 再点下方功能就把该功能放进格子；功能已在别的格子里
    /// 时两格自动交换位置；点「清空」留空格（位置保留）。
    private var buttonSlotEditor: some View {
        let slots = WidgetModules.buttonSlots(
            size: size, layout: layout, cfg: cfg,
            fallback: snap.widgetButtons)
        let funcs: [(key: String?, title: String, icon: String)] = [
            ("lock", "锁车", "lock.fill"),
            ("unlock", "解锁", "lock.open.fill"),
            ("lockonly", "上锁", "lock.fill"),
            ("ac", "空调", "fan.fill"),
            ("trunk", "后备箱", ""),
            ("find", "寻车", "speaker.wave.2.fill"),
            ("window", "车窗", ""),
            (nil, "清空", "xmark"),
        ]
        func title(_ key: String?) -> String {
            ["lock": "锁车", "unlock": "解锁", "lockonly": "上锁",
             "ac": "空调", "trunk": "后备箱",
             "find": "寻车", "window": "车窗"][key ?? ""] ?? "空"
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("按钮格子（共 \(slots.count) 格）")
                .font(.subheadline.weight(.semibold))
            Text("每个按钮是一个小模块：点一个格子，再点下方功能放进去；功能已在别的格子时自动交换位置。")
                .font(.footnote).foregroundColor(Theme.ink3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(Array(slots.enumerated()), id: \.offset) { i, key in
                    Button {
                        selectedSlot = i
                    } label: {
                        VStack(spacing: 4) {
                            slotIcon(key)
                            Text(title(key)).font(.caption)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(selectedSlot == i
                                    ? Theme.mint.opacity(0.18)
                                    : Theme.ink.opacity(0.06))
                        .overlay(RoundedRectangle(cornerRadius: 12,
                                                  style: .continuous)
                            .stroke(selectedSlot == i
                                    ? Theme.mint : Theme.stroke,
                                    style: StrokeStyle(
                                        lineWidth: selectedSlot == i ? 1.6 : 1,
                                        dash: key == nil ? [5, 4] : [])))
                        .clipShape(RoundedRectangle(cornerRadius: 12,
                                                    style: .continuous))
                        .foregroundColor(Theme.ink)
                    }.buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                ForEach(Array(funcs.enumerated()), id: \.offset) { _, fn in
                    Button {
                        assignSlot(fn.key)
                    } label: {
                        Text(fn.title).font(.subheadline)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Theme.ink.opacity(0.08))
                            .clipShape(Capsule())
                            .foregroundColor(Theme.ink)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func slotIcon(_ key: String?) -> some View {
        switch key {
        case "trunk":
            TrunkIcon(open: false, color: Theme.mint)
                .scaleEffect(0.7).frame(width: 28, height: 24)
        case "window":
            WindowIcon(up: true, color: Theme.mint)
                .scaleEffect(0.82).frame(width: 28, height: 24)
        case "lock", "lockonly":
            Image(systemName: "lock.fill")
                .frame(height: 24).foregroundColor(Theme.mint)
        case "unlock":
            Image(systemName: "lock.open.fill")
                .frame(height: 24).foregroundColor(Theme.mint)
        case "ac":
            Image(systemName: "fan.fill")
                .frame(height: 24).foregroundColor(Theme.mint)
        case "find":
            Image(systemName: "speaker.wave.2.fill")
                .frame(height: 24).foregroundColor(Theme.mint)
        default:
            Image(systemName: "plus")
                .frame(height: 24).foregroundColor(Theme.ink3)
        }
    }

    /// 把功能放进选中格子：功能已在别的格子时两格交换，
    /// 至少保留一个按钮（全空时不执行，免得小组件没钮可点）。
    private func assignSlot(_ key: String?) {
        var slots = WidgetModules.buttonSlots(
            size: size, layout: layout, cfg: cfg,
            fallback: snap.widgetButtons)
        guard slots.indices.contains(selectedSlot) else { return }
        if let key, let other = slots.firstIndex(of: key),
           other != selectedSlot {
            slots.swapAt(other, selectedSlot)
        } else {
            slots[selectedSlot] = key
        }
        guard slots.contains(where: { $0 != nil }) else { return }
        cfg.buttonSlots = slots
    }

    /// 模块滑杆绑定（v1.5.62 去钳制）：所有模块可重叠、
    /// 可超出小组件边界只露一部分，不再二分逼回画布内。
    private func moduleBinding(
        _ key: String,
        _ kp: WritableKeyPath<WidgetModuleConfig, Double?>,
        default def: Double = 0) -> Binding<Double> {
        Binding(
            get: { cfg.module(key)[keyPath: kp] ?? def },
            set: { newValue in
                cfg.materializeModules()
                cfg.modules?[key]?[keyPath: kp] = newValue
            })
    }

    private func adjSlider(_ title: String, _ value: Binding<Double>,
                           _ range: ClosedRange<Double>, _ step: Double,
                           _ fmt: (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(fmt(value.wrappedValue))
                    .foregroundColor(Theme.ink2)
                    .font(.system(.body, design: .rounded))
            }
            Slider(value: value, in: range, step: step).tint(Theme.mint)
        }
    }

    private var dataOptions: [(key: String, title: String)] {
        var opts: [(String, String)] = [
            ("soc", "电量百分比"), ("range", "续航里程"),
        ]
        if ["classic", "capsule", "ticket"].contains(layout) {
            opts.append(("bar", "电量条"))
        }
        opts.append(("status", "反馈（状态/回执）"))
        if (size == "medium" && layout != "capsule")
            || (size == "large" && layout == "classic") {
            opts.append(("address", "位置"))
        }
        if (size == "medium" && layout != "capsule")
            || layout == "sticker" || layout == "tire"
            || (size == "large" && layout == "classic") {
            opts.append(("tire", "胎压"))
        }
        if size == "large" && layout == "classic" {
            opts.append(("odo", "总里程"))
        }
        if size == "medium" { opts.append(("charge", "充电功率（充电时）")) }
        opts.append(("car", layout == "tire" ? "俯视车图" : "车图"))
        if layout != "diagonal" { opts.append(("buttons", "快捷按钮")) }
        return opts
    }

    var body: some View {
        DetailPage(title: title) {
            VStack(alignment: .leading, spacing: 10) {
                Text("预览").font(.headline)
                WidgetPreview(size: size, cfg: cfg, snap: snap,
                              selected: activeElement)
                    .frame(maxWidth: .infinity)
                Text("虚线框是模块的框，框可以超出小组件、只露一部分，超出部分预览和桌面一样裁掉；所有模块都能互相重叠、左右上下随便挪，不用缩小尺寸才能移。保持三层：背景最下、车图中间、功能模块最上。调丢了点下方「恢复本尺寸默认」。充电功率只在中号真充电时显示。调节实时预览，点「保存」后桌面生效。")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }.card()
            VStack(alignment: .leading, spacing: 12) {
                Text("调节").font(.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(elements, id: \.key) { e in
                            Button {
                                element = e.key
                            } label: {
                                Text(e.title)
                                    .font(.subheadline.weight(
                                        activeElement == e.key ? .bold : .regular))
                                    .foregroundColor(activeElement == e.key
                                                     ? .white : Theme.ink)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(activeElement == e.key
                                                ? Theme.mint
                                                : Theme.ink.opacity(0.08))
                                    .clipShape(Capsule())
                            }.buttonStyle(.plain)
                        }
                    }
                }
                adjustSliders
                Button {
                    save()
                } label: {
                    Text(justSaved && !dirty ? "已保存 ✓"
                         : (dirty ? "保存" : "保存（无改动）"))
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(dirty ? Theme.mint
                                    : Theme.ink.opacity(0.25))
                        .clipShape(RoundedRectangle(cornerRadius: 14,
                                                    style: .continuous))
                }.buttonStyle(.plain)
                if dirty {
                    Text("有未保存的改动，返回上一级前记得点保存。")
                        .font(.footnote).foregroundColor(Theme.socLow)
                }
            }.card()
            VStack(alignment: .leading, spacing: 4) {
                Text("样式").font(.headline).padding(.bottom, 4)
                ForEach(CarSnapshot.widgetLayouts(forSize: size), id: \.self) { l in
                    Button {
                        cfg.layout = l
                        cfg = cfg.sanitized(size: size, layout: l)
                    } label: {
                        HStack(spacing: 12) {
                            WidgetPreview(size: size,
                                          cfg: previewCfg(layout: l),
                                          snap: snap, isMini: true)
                            Text(CarSnapshot.widgetLayoutName(l))
                                .foregroundColor(Theme.ink)
                            Spacer()
                            if layout == l {
                                Image(systemName: "checkmark")
                                    .foregroundColor(Theme.mint)
                                    .font(.system(size: 15, weight: .bold))
                            }
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if l != CarSnapshot.widgetLayouts(forSize: size).last {
                        Divider()
                    }
                }
            }.card()
            VStack(alignment: .leading, spacing: 4) {
                Text("显示数据").font(.headline).padding(.bottom, 4)
                ForEach(dataOptions, id: \.key) { opt in
                    HStack {
                        Text(opt.title)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { cfg.shows(opt.key) },
                            set: { on in
                                var show = cfg.show ?? [:]
                                show[opt.key] = on
                                cfg.show = show
                                cfg = cfg.sanitized(size: size,
                                                    layout: layout)
                            }))
                            .labelsHidden().tint(Theme.mint)
                    }
                    .padding(.vertical, 5)
                    if opt.key != dataOptions.last?.key { Divider() }
                }
                Text("样式与显示开关同样点上方「保存」后生效。快捷按钮在上方「调节→快捷按钮」的格子里逐格添加/交换（每个尺寸各自一份）。")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }.card()
            WidgetGlobalSettingsView()
            Button("恢复本尺寸默认") {
                cfg = WidgetSizeConfig()
            }
            .font(.subheadline).foregroundColor(Theme.mint)
            .frame(maxWidth: .infinity)
        }
    }

    private func previewCfg(layout l: String) -> WidgetSizeConfig {
        var c = cfg
        c.layout = l
        return c
    }

    private func save() {
        cfg = cfg.sanitized(size: size, layout: layout)
        var all = WidgetConfigStore.load()
        all[size] = cfg
        WidgetConfigStore.save(all)
        // 同步一份进快照兼容旧读取路径；独立存储为准
        var s = CarSnapshot.load()
        var snapAll = s.widgetSizeConfigs ?? [:]
        snapAll[size] = cfg
        s.widgetSizeConfigs = snapAll
        s.widgetLayout = cfg.layout
        s.save()
        savedCfg = cfg
        justSaved = true
        WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
    }
}

/// 小组件预览（软件内示意渲染）：与桌面小组件共用同一套模块
/// 几何（WidgetModules 设计坐标），三层不变（背景/车图/
/// 功能模块），功能模块可互相重叠，虚线框是模块的框。
struct WidgetPreview: View {
    var size: String
    var cfg: WidgetSizeConfig
    var snap: CarSnapshot
    var isMini: Bool = false
    var selected: String? = nil
    @Environment(\.colorScheme) private var scheme

    private var layout: String { cfg.layout ?? "classic" }
    /// 渲染前修复出界（旧配置/换样式后），与桌面同一口径
    private var mcfg: WidgetSizeConfig {
        cfg.sanitized(size: size, layout: layout)
    }
    private var dark: Bool { scheme == .dark }
    private var ink: Color { dark ? .white : .black }
    private var ink2: Color { ink.opacity(0.65) }
    private var canvas: CGSize { WidgetModules.canvas(size: size) }
    private var miniScale: CGFloat { size == "small" ? 0.5 : 0.4 }
    private var socText: String {
        snap.soc.map { "\(Int($0.rounded()))" } ?? "--"
    }
    private var rangeText: String {
        snap.rangeKm.map { "\(Int($0.rounded())) km" } ?? "-- km"
    }
    private var rects: [String: CGRect] {
        WidgetModules.rects(size: size, layout: layout, cfg: mcfg)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(dark ? Color.black : Color.white)
            decoration.allowsHitTesting(false)
            // 车图最下层，其他模块都在它上方（与桌面同一口径）
            ForEach(["car"] + WidgetModules.order.filter { $0 != "car" },
                    id: \.self) { key in
                if let r = rects[key] {
                    moduleView(key, rect: r)
                        .frame(width: r.width, height: r.height)
                        .position(x: r.midX, y: r.midY)
                        .zIndex(key == "car" ? 0 : 1)
                        // 与桌面同一口径：只有快捷按钮可点，
                        // 展示模块不抢点按（v1.5.64）
                        .allowsHitTesting(key == "buttons")
                }
            }
            if !isMini {
                ForEach(WidgetModules.order, id: \.self) { key in
                    if let r = rects[key] {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(key == selected
                                    ? Theme.mint : Theme.mint.opacity(0.35),
                                    style: StrokeStyle(
                                        lineWidth: key == selected ? 1.6 : 1,
                                        dash: [6, 4]))
                            .frame(width: r.width, height: r.height)
                            .position(x: r.midX, y: r.midY)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .frame(width: canvas.width, height: canvas.height)
        .clipped()
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .stroke(Theme.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(isMini ? 0 : 0.10), radius: 10, y: 4)
        .scaleEffect(isMini ? miniScale : 1)
        .frame(width: canvas.width * (isMini ? miniScale : 1),
               height: canvas.height * (isMini ? miniScale : 1))
    }

    /// 样式底纹（斜切斜面/胎压面板/票据齿孔），不占模块的地
    @ViewBuilder private var decoration: some View {
        if layout == "diagonal" {
            Path { p in
                p.move(to: CGPoint(x: canvas.width * 0.42, y: canvas.height))
                p.addLine(to: CGPoint(x: canvas.width, y: canvas.height * 0.08))
                p.addLine(to: CGPoint(x: canvas.width, y: canvas.height))
                p.closeSubpath()
            }
            .fill(LinearGradient(
                colors: [Theme.mint.opacity(0.45),
                         Color(red: 0.55, green: 0.92, blue: 0.78)],
                startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else if layout == "tire" {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(dark ? Color(red: 0.10, green: 0.23, blue: 0.20)
                           : Color(red: 0.90, green: 0.96, blue: 0.94))
                .frame(width: 140, height: 302)
                .position(x: 14 + 70, y: 14 + 151)
            VStack(spacing: 0) {
                HStack { tirePill(0); Spacer(); tirePill(1) }
                Spacer()
                HStack { tirePill(2); Spacer(); tirePill(3) }
                Text("胎压").font(.caption)
                    .foregroundColor(dark ? .white.opacity(0.85) : ink2)
            }
            .padding(12)
            .frame(width: 140, height: 302)
            .position(x: 14 + 70, y: 14 + 151)
        } else if layout == "ticket" {
            VStack(spacing: 5) {
                ForEach(0..<13, id: \.self) { _ in
                    Circle().fill(ink.opacity(0.22)).frame(width: 3, height: 3)
                }
            }
            .position(x: 208, y: canvas.height / 2)
        }
    }

    @ViewBuilder
    private func moduleView(_ key: String, rect: CGRect) -> some View {
        let m = mcfg.module(key)
        let k = m.scaleValue
        switch key {
        case "soc":
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(socText)
                        .font(.system(size: (size == "small" ? 30 : 32) * k * m.fontScaleValue,
                                      weight: m.fontWeight, design: .rounded))
                        .foregroundColor(ink)
                    Text("%")
                        .font(.system(size: 15 * k * m.fontScaleValue, weight: m.fontWeight,
                                      design: .rounded))
                        .foregroundColor(ink2)
                    if snap.charging == true {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 11 * k, weight: .semibold))
                            .foregroundColor(Theme.mint)
                    }
                }.lineLimit(1).minimumScaleFactor(0.5)
                if mcfg.shows("bar")
                    && ["classic", "capsule", "ticket"].contains(layout) {
                    Capsule().fill(ink.opacity(0.12))
                        .frame(width: rect.width, height: 5)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Theme.mint)
                                .frame(width: rect.width
                                       * CGFloat(min(max(snap.soc ?? 0, 0), 100)) / 100,
                                       height: 5)
                        }
                }
            }
            .frame(width: rect.width, height: rect.height, alignment: .leading)
        case "range":
            VStack(alignment: .leading, spacing: 1) {
                Text(rangeText)
                    .font(.system(size: 15 * k * m.fontScaleValue, weight: m.fontWeight,
                                  design: .rounded))
                    .foregroundColor(ink2).lineLimit(1)
                    .minimumScaleFactor(0.5)
                if layout == "diagonal" {
                    Text("可续航里程").font(.caption2).foregroundColor(ink2)
                        .lineLimit(1).minimumScaleFactor(0.5)
                } else if layout == "sticker" && mcfg.shows("tire") {
                    Text("胎压 \(tireText(0)) bar")
                        .font(.system(size: 11 * k, design: .rounded))
                        .foregroundColor(ink2).lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
            .frame(width: rect.width, height: rect.height, alignment: .leading)
        case "car":
            ZStack(alignment: .bottomTrailing) {
                carImage
                    .frame(width: rect.width, height: rect.height)
                if layout == "ticket" {
                    Text(snap.locked == true ? "已锁车" : "未锁车")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(snap.locked == true
                                         ? Theme.mint : Color.orange)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: 4)
                            .stroke(snap.locked == true
                                    ? Theme.mint : Color.orange, lineWidth: 1.2))
                        .rotationEffect(.degrees(-10))
                }
            }
        case "charge":
            // 预览与桌面同一视图、透明背景；未充电时半透明
            // 占位明示「充电时显示」，方便调位置，桌面隐藏。
            ChargeTextModuleView(
                powerKw: snap.charging == true ? snap.chargePowerKw : nil,
                demandKw: snap.chargeDemandKw,
                leftMin: snap.chargeLeftMin, limit: snap.chargeLimit,
                ink: ink, ink2: ink2, accent: Theme.mint, k: k,
                fontScale: m.fontScaleValue,
                placeholder: snap.charging != true)
                .frame(width: rect.width, height: rect.height,
                       alignment: .topLeading)
        case "location":
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 10 * k, weight: .semibold))
                        .foregroundColor(Theme.mint)
                    Text(snap.address?.isEmpty == false
                         ? snap.address! : "车辆位置")
                        .font(.system(size: 12 * k))
                        .foregroundColor(ink2).lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                if size == "large" && mcfg.shows("odo") {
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
                           ink: ink, ink2: ink2, red: Theme.socLow, k: k)
                .frame(width: rect.width, height: rect.height,
                       alignment: .leading)
        case "buttons":
            buttonRow(rect: rect)
        default: // feedback
            feedbackView(rect: rect, k: k)
        }
    }

    @ViewBuilder
    private func feedbackView(rect: CGRect, k: CGFloat) -> some View {
        if layout == "sticker" {
            HStack(spacing: 4) {
                Image(systemName: snap.locked == true
                      ? "lock.fill" : "lock.open.fill")
                    .font(.system(size: 11 * k, weight: .bold))
                Text(snap.locked == true ? "锁车" : "未锁")
                    .font(.system(size: 12 * k, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .foregroundColor(snap.locked == true ? Theme.mint : Color.orange)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background((snap.locked == true ? Theme.mint : Color.orange)
                .opacity(0.16))
            .clipShape(Capsule())
            .rotationEffect(.degrees(-3))
            .frame(width: rect.width, height: rect.height, alignment: .leading)
        } else if layout == "tire" {
            VStack(alignment: .leading, spacing: 8) {
                Text(snap.locked == true ? "已锁车" : "未锁车")
                    .font(.system(size: 14 * k, weight: .semibold))
                    .foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.5)
                Text(snap.acOn == true ? "空调开" : "空调关")
                    .font(.system(size: 14 * k, weight: .semibold))
                    .foregroundColor(ink2).lineLimit(1).minimumScaleFactor(0.5)
            }
            .frame(width: rect.width, height: rect.height,
                   alignment: .topLeading)
        } else {
            Text((snap.charging == true ? "充电中" : "已驻车")
                 + (snap.locked == true ? " · 已锁车" : " · 未锁车"))
                .font(.system(size: 12 * k))
                .foregroundColor(ink2).lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: rect.width, height: rect.height,
                       alignment: .leading)
        }
    }

    @ViewBuilder private var carImage: some View {
        if layout == "tire" {
            if let img = CarTopImage.top(isT5: Prefs.isT5, dark: dark) {
                Image(uiImage: img).resizable().scaledToFit()
            }
        } else if let img = CustomCarImage.load(isT5: Prefs.isT5)
            ?? (Prefs.isT5 ? CarT5Image.front45
                : (dark ? CarFront45Image.front45Dark
                        : CarFront45Image.front45)) {
            Image(uiImage: img).resizable().scaledToFit()
        }
    }

    private func tirePill(_ i: Int) -> some View {
        Text(tireText(i))
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundColor(.white)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Theme.mint.opacity(0.75))
            .clipShape(Capsule()).lineLimit(1)
    }
    private func tireText(_ i: Int) -> String {
        guard let t = snap.tiresKpa, i < t.count, let v = t[i] else { return "--" }
        return String(format: "%.2f", v / 100)
    }

    /// 快捷按钮小模块格子（空格保留占位，与桌面同一口径）
    private var buttonSlots: [String?] {
        WidgetModules.buttonSlots(size: size, layout: layout,
                                  cfg: mcfg, fallback: snap.widgetButtons)
    }

    @ViewBuilder
    private func buttonRow(rect: CGRect) -> some View {
        let spacing = mcfg.module("buttons").spacingValue
        if layout == "tire" {
            VStack(spacing: spacing) {
                HStack(spacing: spacing) {
                    ForEach(Array(buttonSlots.prefix(2).enumerated()),
                            id: \.offset) { _, key in
                        slotCell(key)
                    }
                }
                HStack(spacing: spacing) {
                    ForEach(Array(buttonSlots.dropFirst(2).enumerated()),
                            id: \.offset) { _, key in
                        slotCell(key)
                    }
                }
            }
            .frame(width: rect.width, height: rect.height)
        } else {
            HStack(spacing: spacing) {
                ForEach(Array(buttonSlots.enumerated()),
                        id: \.offset) { _, key in slotCell(key) }
                if layout == "ticket" {
                    Text("更新于 --:--").font(.caption2)
                        .foregroundColor(ink2).lineLimit(1)
                }
            }
            .frame(width: rect.width, height: rect.height)
        }
    }

    @ViewBuilder
    private func slotCell(_ key: String?) -> some View {
        if let key {
            buttonCell(key)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 预览锁钮颜色与桌面一致：单独按钮文字写动作、颜色表状态
    private func previewLockFg(_ key: String, active: Bool) -> Color {
        switch key {
        case "unlock": return snap.locked == true ? ink : Color.orange
        case "lockonly": return snap.locked == true ? Theme.mint : ink
        case "lock": return snap.locked == true ? Theme.mint : Color.orange
        default: return active ? Theme.mint : ink
        }
    }
    private func previewLockBg(_ key: String, active: Bool) -> Color {
        switch key {
        case "unlock": return snap.locked == true ? ink.opacity(0.08) : Color.orange.opacity(0.16)
        case "lockonly": return snap.locked == true ? Theme.mint.opacity(0.16) : ink.opacity(0.08)
        case "lock": return (snap.locked == true ? Theme.mint : Color.orange).opacity(0.16)
        default: return active ? Theme.mint.opacity(0.16) : ink.opacity(0.08)
        }
    }

    private func buttonCell(_ key: String) -> some View {
        let k = mcfg.module("buttons").scaleValue
        // 与桌面小组件同一口径：上锁绿色代表已上锁，解锁中性色；空调开/尾门开绿色
        let active = key == "lock" || key == "lockonly" ? snap.locked == true
            : key == "ac" ? snap.acOn == true
            : key == "trunk" ? snap.trunkOpen == true
            : key == "window" ? snap.windowOpen == true
            : false
        return HStack(spacing: 4) {
            if key == "trunk" {
                TrunkIcon(open: snap.trunkOpen == true,
                          color: active ? Theme.mint : ink)
                    .scaleEffect(0.72 * k)
                    .frame(width: 22 * k, height: 18 * k)
            } else if key == "window" {
                WindowIcon(up: snap.windowOpen != true, color: ink)
                    .scaleEffect(0.8 * k)
                    .frame(width: 20 * k, height: 18 * k)
            } else {
                Image(systemName: key == "lock"
                      ? (snap.locked == true ? "lock.fill" : "lock.open.fill")
                      : key == "unlock" ? "lock.open.fill"
                      : key == "lockonly" ? "lock.fill"
                      : key == "ac" ? "fan.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 15 * k, weight: .semibold))
            }
            if ["capsule", "ticket", "tire"].contains(layout) {
                Text(["lock": snap.locked == true ? "已上锁" : "未上锁",
                      "unlock": "解锁", "lockonly": "上锁",
                      "ac": "空调", "trunk": "后备箱",
                      "find": "寻车", "window": "车窗"][key] ?? key)
                    .font(.system(size: 13 * k, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(previewLockBg(key, active: active))
        .foregroundColor(previewLockFg(key, active: active))
        .clipShape(["classic", "sticker"].contains(layout)
                   ? AnyShape(RoundedRectangle(cornerRadius: 12,
                                               style: .continuous))
                   : AnyShape(Capsule()))
    }
}

struct SettingsPage: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var license: LicenseManager
    @State private var newCode = ""
    @State private var codeError = ""
    @State private var showReplaceCode = false
    @Environment(\.colorScheme) private var scheme
    @State private var plateText: String = Prefs.plate
    @State private var modelChoice: String = Prefs.isT5 ? "t5" : "s5"
    @State private var enable3D: Bool = Prefs.enable3D
    @FocusState private var plateFocused: Bool
    var body: some View {
        DetailPage(title: "外观与关于") {
            VStack(spacing: 0) {
                menuRow(icon: "circle.lefthalf.filled", title: "外观",
                        note: scheme == .dark ? "深色（跟随系统）" : "浅色（跟随系统）", chevron: false)
                menuDivider()
                HStack(spacing: 12) {
                    Image(systemName: "car.fill").font(.system(size: 16))
                        .foregroundColor(Theme.mint)
                        .frame(width: 36, height: 36)
                        .liquidGlass(cornerRadius: 10, tint: Theme.mint.opacity(0.16))
                    Text("车型").font(.body).foregroundColor(Theme.ink)
                    Spacer()
                    Picker("车型", selection: $modelChoice) {
                        Text("阿尔法S5").tag("s5")
                        Text("阿尔法T5").tag("t5")
                    }.pickerStyle(.menu).tint(Theme.mint)
                }.padding(.vertical, 10)
                .onChange(of: modelChoice) { v in
                    Prefs.carModelChoice = v
                    state.syncWidgetSnapshot(car: state.car, reloadNow: true)
                }
                menuDivider()
                HStack(spacing: 12) {
                    Image(systemName: "rotate.3d").font(.system(size: 16))
                        .foregroundColor(Theme.mint)
                        .frame(width: 36, height: 36)
                        .liquidGlass(cornerRadius: 10, tint: Theme.mint.opacity(0.16))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("3D看车").font(.body).foregroundColor(Theme.ink)
                        Text("关闭后隐藏3D入口").font(.caption).foregroundColor(Theme.ink3)
                    }
                    Spacer()
                    Toggle("", isOn: $enable3D).labelsHidden().tint(Theme.mint).toggleBounce(enable3D)
                }.padding(.vertical, 10)
                .onChange(of: enable3D) { v in Prefs.enable3D = v }
                menuDivider()
                HStack(spacing: 12) {
                    Image(systemName: "number").font(.system(size: 16))
                        .foregroundColor(Theme.mint)
                        .frame(width: 36, height: 36)
                        .liquidGlass(cornerRadius: 10, tint: Theme.mint.opacity(0.16))
                    Text("车牌").font(.body).foregroundColor(Theme.ink)
                    Spacer()
                    TextField("点此输入车牌", text: $plateText)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled(true)
                        .submitLabel(.done)
                        .focused($plateFocused)
                        .frame(maxWidth: 180)
                        .onSubmit { savePlate() }
                        .onChange(of: plateFocused) { focused in
                            if !focused { savePlate() }
                        }
                }.padding(.vertical, 10)
            }.card()
            VStack(alignment: .leading, spacing: 8) {
                Text("授权信息").font(.headline)
                if let p = license.payload {
                    // 编号常显作溯源水印：截图/转包能对到是哪一码
                    Text("授权编号：\(p.id)")
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundColor(Theme.ink2)
                    Text("到期：\(LicenseCore.dateText(p.expiryDate)) · \(p.isOwner ? "作者码" : "本车专用码")")
                        .font(.subheadline).foregroundColor(Theme.ink2)
                } else {
                    Text(license.failure.message)
                        .font(.subheadline).foregroundColor(Theme.socLow)
                }
                Button(showReplaceCode ? "收起" : "更换激活码（续期/换码）") {
                    showReplaceCode.toggle()
                }.font(.subheadline).foregroundColor(Theme.mint)
                if showReplaceCode {
                    TextEditor(text: $newCode)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 72).padding(8)
                        .liquidGlass(cornerRadius: 12, interactive: true)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                    if !codeError.isEmpty {
                        Text(codeError).font(.footnote)
                            .foregroundColor(Theme.socLow)
                    }
                    Button("验证并更换") {
                        if let e = license.activate(code: newCode) {
                            codeError = e
                        } else {
                            codeError = ""; newCode = ""; showReplaceCode = false
                        }
                    }.buttonStyle(PrimaryButton())
                        .disabled(newCode.trimmingCharacters(
                            in: .whitespacesAndNewlines).isEmpty)
                }
            }.card()
            VStack(alignment: .leading, spacing: 8) {
                Text("关于 W控车").font(.headline)
                Text("非官方应用，个人自用，与北汽/极狐官方无关。界面跟随系统深浅色；控车状态可能延迟，请以车辆实际状态为准。免费侧载签名 7 天过期需重签。使用前请阅读「更多 → 免责声明」。")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }.card()
        }
        .onAppear {
            plateText = Prefs.plate
            modelChoice = Prefs.isT5 ? "t5" : "s5"
            enable3D = Prefs.enable3D
        }
    }
    private func savePlate() {
        let v = plateText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        plateText = v
        Prefs.plate = v
    }
}

struct NoticePage: View {
    private let items: [(String, String)] = [
        ("免费提供", "软件免费分享给车友使用，不收费、不卖解锁。"),
        ("仅支持 S5 / T5", "目前仅支持极狐阿尔法 S5 和阿尔法 T5 使用，其他车型未测试，不保证能用。"),
        ("不提供安装方法", "不提供安装教程、不教签名，安装与签名请自行解决，不接受手把手教学。"),
        ("小组件要企业证书", "桌面小组件需要企业证书自签才能使用；个人 ID 签名小组件用不了，装完没有小组件是签名方式的问题，不是软件坏了。"),
        ("非官方 · 风险自担", "非官方应用，与北汽/极狐官方无关。接口可能变更失效，指令可能延迟或失败，请以车辆实际状态为准，使用后果自行承担。"),
    ]
    var body: some View {
        DetailPage(title: "使用提示") {
            VStack(alignment: .leading, spacing: 14) {
                Text("请先看完再装").font(.system(size: 22, weight: .bold))
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(idx + 1)")
                            .font(.headline).foregroundColor(Theme.bg)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.ink))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.0).font(.headline)
                            Text(item.1).font(.subheadline).foregroundColor(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Text("能接受以上再装，不能接受请勿安装。")
                    .font(.headline)
            }.card()
        }
    }
}

struct DisclaimerPage: View {
    var accepting: Bool
    var onAccept: () -> Void
    private let items: [(String, String)] = [
        ("非官方应用", "W控车是个人开发的非官方应用，与北京汽车、极狐品牌及官方 App 无关，未获官方授权或背书。应用中出现的车型名称仅用于说明适配车型。"),
        ("风险自担", "本应用通过车辆云端接口查询车况和下发指令。接口可能随时变更、限流或停用，功能可能失效；指令可能延迟、失败或与车辆实际状态不一致，请以车辆实际状态为准。使用本应用产生的后果由使用者自行承担。"),
        ("指令安全", "锁车/解锁、开后备箱、空调、座椅与方向盘加热等指令会真实作用于车辆。下发前请确认车辆周围安全（尤其后备箱、解锁），不要在驾驶中操作手机。加热类功能长时间开启可能耗电，请留意电量。"),
        ("账号安全", "登录使用你本人的极狐账号手机号与短信验证码，凭证只保存在本机钥匙串，不上传到开发者服务器（本应用没有自己的服务器）。请勿把验证码告诉任何人；如怀疑账号异常，请立即在官方 App 修改/退出并联系官方客服。频繁登录、异地登录可能触发官方风控，严重时账号可能被限制，由此产生的后果由使用者承担。"),
        ("免费与来源", "本应用免费提供，不收费、不卖解锁。请只从作者本人发布的渠道获取安装包，第三方转发的安装包可能被篡改、植入恶意代码，作者不对第三方版本负责。禁止将本应用用于商业售卖、刷量或侵害他人车辆与账号的行为。"),
        ("安装与小组件", "目前仅支持极狐阿尔法 S5 和阿尔法 T5 使用，其他车型未测试，不保证能用。本应用免费提供，但不提供安装方法、不教签名，安装与签名请自行解决。桌面小组件需要企业证书自签才能使用；个人 ID 签名小组件用不了，装完没有小组件是签名方式的问题，不是应用故障。能接受再安装，不能接受请勿安装。"),
        ("隐私", "车况、位置等数据只在你的手机与车辆云端之间传输，本应用不收集、不出售你的个人信息。截图分享时请自行遮挡车牌、位置和账号信息。"),
    ]
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                Text("免责声明").font(.system(size: 22, weight: .bold))
                Text("使用 W控车前请仔细阅读。点「我已知悉并同意」即表示你理解并接受以下内容；不同意请退出并删除本应用。")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.0).font(.headline)
                        Text(item.1).font(.subheadline).foregroundColor(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if accepting {
                    Button("我已知悉并同意") { onAccept() }
                        .buttonStyle(PrimaryButton())
                }
            }.padding(16)
        }
        .background(Theme.bg.ignoresSafeArea())
        .foregroundColor(Theme.ink)
    }
}

struct RawStatusPage: View {
    @EnvironmentObject var state: AppState
    @State private var copied = false
    @State private var probeStep = 0
    @State private var probeBaseline: [String: String] = [:]
    @State private var probeResults: [String] = []
    private let probeSteps = ["基准:四门四窗后备箱全关、已锁车",
        "只打开主驾门", "只打开副驾门", "只打开左后门", "只打开右后门",
        "只降主驾窗一半", "只开后备箱"]
    var body: some View {
        DetailPage(title: "原始状态码") {
            VStack(alignment: .leading, spacing: 8) {
                Text("空调码 S80 = \(state.car?.acS80 ?? "未上报")（1=云端报开；与车上实际不一致时截图发回核码）")
                    .font(.subheadline.weight(.semibold)).foregroundColor(Theme.ink)
                Text(state.car?.rawStatus.isEmpty == false
                     ? (state.car?.rawStatus ?? "") : "暂无数据，先刷新车况。")
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("上面是日常刷新请求到的已知码。座椅档位 S49–S52、方向盘加热开关 S84 已探针确认并同步到空调页。")
                    .font(.footnote).foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                Text("门窗后备箱探针向导").font(.headline)
                Text("S5 已探明并接进 3D 联动：主驾门 S42、副驾门 S46、左后门 S43、右后门 S44，四窗 S74–S77（开对应车门时该窗码也变 1，软件已做消歧），后备箱 S39。向导保留给 T5 等车型复核：上车一次只动一个部件，每步等约 30 秒再采集，全部做完复制结果发回对照。")
                    .font(.footnote).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                if probeStep < probeSteps.count {
                    Text("第 \(probeStep + 1)/\(probeSteps.count) 步：\(probeSteps[probeStep])")
                        .font(.subheadline.weight(.semibold))
                    Button {
                        Task {
                            await state.probeRawStatus()
                            captureProbe()
                        }
                    } label: {
                        Text(state.rawProbing ? "采集中…" : "已做好，采集这一步")
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(.plain).foregroundColor(.white)
                    .liquidGlass(cornerRadius: 12, tint: Theme.mint, interactive: true)
                    .disabled(state.rawProbing)
                } else {
                    Text("向导完成。").font(.subheadline.weight(.semibold))
                    Button("重新开始向导") {
                        probeStep = 0; probeBaseline = [:]; probeResults = []
                    }
                }
                ForEach(probeResults, id: \.self) { r in
                    Text(r).font(.system(.footnote, design: .monospaced))
                        .foregroundColor(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !probeResults.isEmpty {
                    Button {
                        UIPasteboard.general.string =
                            probeResults.joined(separator: "\n")
                        copied = true
                    } label: {
                        Text(copied ? "已复制探针结果" : "复制探针结果")
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(.plain).foregroundColor(Theme.mint)
                    .liquidGlass(cornerRadius: 12, interactive: true)
                }
                Divider()
                Button {
                    Task { await state.probeRawStatus() }
                } label: {
                    Text(state.rawProbing ? "探取中…" : "探取全部状态码（S1–S160）")
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .foregroundColor(.white)
                .liquidGlass(cornerRadius: 12, tint: Theme.mint, interactive: true)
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
                    .liquidGlass(cornerRadius: 12, interactive: true)
                }
            }.card()
        }
    }

    private func captureProbe() {
        var codes: [String: String] = [:]
        for token in state.rawProbeText.split(separator: " ") {
            let kv = token.split(separator: "=", maxSplits: 1)
            if kv.count == 2, kv[0].hasPrefix("S") {
                codes[String(kv[0])] = String(kv[1])
            }
        }
        guard !codes.isEmpty else {
            probeResults.append("\(probeSteps[probeStep]):没采到码,刷新车况后重试这一步")
            return
        }
        if probeStep == 0 {
            probeBaseline = codes
            probeResults.append("基准已采集(\(codes.count) 个码)")
        } else {
            let changed = codes.keys.sorted {
                (Int($0.dropFirst()) ?? 0) < (Int($1.dropFirst()) ?? 0)
            }.filter { probeBaseline[$0] != codes[$0] }
            probeResults.append(changed.isEmpty
                ? "\(probeSteps[probeStep]):无变化(车可能还没上报,等 30 秒重跑向导或只重做这步前先关回)"
                : "\(probeSteps[probeStep]):"
                    + changed.map { "\($0) \(probeBaseline[$0] ?? "-")→\(codes[$0] ?? "-")" }
                        .joined(separator: ", "))
        }
        probeStep += 1
    }
}

// MARK: - 表单小件

func field(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
    TextField(placeholder, text: text).keyboardType(keyboard).padding(13)
        .liquidGlass(cornerRadius: 12, interactive: true)
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.medium))
            .frame(maxWidth: .infinity).padding(.vertical, 13)
            .foregroundColor(.white)
            .liquidGlass(cornerRadius: 12, tint: Theme.mint, interactive: true)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.35)
            .animation(.spring(response: 0.30, dampingFraction: 0.60),
                       value: configuration.isPressed)
    }
}

extension View {
    /// 卡片（空调/充电/更多）：液态玻璃，translucent 保留兼容旧调用
    func solidCard(translucent: Bool = false) -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .liquidGlass(cornerRadius: 20)
    }
    func card() -> some View {
        // 卡片走系统 Liquid Glass（iOS 26+），低版本回退普通材质；
        // 内容文字保持 ink 高对比，不堆叠玻璃
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .liquidGlass(cornerRadius: 20)
    }
}


