import Foundation
import UIKit
import WidgetKit

@MainActor
final class AppState: ObservableObject {
    enum Phase {
        case loggedOut          // 未登录
        case needAuthSms        // 主登录完成，待车况授权短信
        case ready              // 可查车况/控车
    }

    @Published var phase: Phase = .loggedOut
    @Published var busy = false
    @Published var statusText = ""       // 当前步骤，界面常显
    @Published var errorText = ""        // 错误原文，界面常显，不吞
    @Published var car: CarState?
    @Published var phone = Prefs.phone
    @Published var acTemp = Prefs.acTemp {
        didSet { Prefs.acTemp = acTemp }
    }

    private var pendingUserIds: [String] = []
    private var chargeSamplingTask: Task<Void, Never>?
    /// 充电功率曲线采样点（充电页画图）
    @Published var chargeSamples: [ChargeSample] = ChargeCurveStore.load()
    /// 小组件同步诊断（更多→小组件状态页常显，不吞）
    @Published var widgetSyncText = "尚未同步"
    /// 最近一次成功刷新车况的本地时间（与车辆数据时间区分显示）
    @Published var lastRefreshAt: Date?
    @Published var immersive3D = false   // 3D看车整页沉浸时藏顶部状态行
    private var autoRefreshTimer: Timer?
    private var lastAutoRefreshAt: Date?
    private var refreshing = false

    init() {
        // 把 token/VIN 同步进 App Group 共享区，小组件才能直接控车
        _ = Keychain.get("mainToken"); _ = Keychain.get("tspToken")
        _ = Keychain.get("refreshToken"); _ = Prefs.vin; _ = Prefs.deviceId
        if !Keychain.get("mainToken").isEmpty && !Prefs.vin.isEmpty {
            phase = Keychain.get("tspToken").isEmpty ? .needAuthSms : .ready
        }
        // 本地缓存车况先显示（打开即有数据，不等网络），刷新回来再覆盖
        if phase == .ready,
           let d = UserDefaults.standard.data(forKey: "carStateCache"),
           let cached = try? JSONDecoder().decode(CarState.self, from: d) {
            car = cached
        }
        // 预热连接：点开关锁时省掉握手
        ArcApi.prewarm()
        syncWidgetSnapshot(car: nil)
        startAutoRefresh()
    }

    /// 常规自动刷新：App 前台时每 60 秒拉一次最新车况。
    /// 用主运行循环 Timer（common 模式，滚动页面时也不停），
    /// 不再用 Task.sleep 循环——此前实测只有重开 App 才刷一次，
    /// 后续定时没生效。回前台/切标签页另有补刷入口（见下）。
    func startAutoRefresh() {
        guard autoRefreshTimer == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.autoRefreshTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoRefreshTimer = timer
    }

    /// 定时 tick：只在前台、已登录时刷；距上次自动刷新尝试不足 50 秒跳过，
    /// 避免和回前台/切页补刷叠在一起连发。不看 busy——busy 可能被手动
    /// 刷新占着，真正的防重入是 performRefresh 里的 refreshing 标记。
    private func autoRefreshTick() {
        guard phase == .ready,
              UIApplication.shared.applicationState == .active else { return }
        if let last = lastAutoRefreshAt, Date().timeIntervalSince(last) < 50 { return }
        lastAutoRefreshAt = Date()
        Task { await refresh(silent: true) }
    }

    /// 回前台：确保定时器还在（被系统回收就重建），数据旧于 30 秒立即补刷。
    func refreshOnForeground() {
        startAutoRefresh()
        guard phase == .ready else { return }
        if let at = lastRefreshAt, Date().timeIntervalSince(at) < 30 { return }
        lastAutoRefreshAt = Date()
        Task { await refresh(silent: true) }
    }

    /// 切标签页：数据旧于 15 秒就静默补刷（快速来回切不连发）。
    func refreshOnTabChange() {
        guard phase == .ready else { return }
        if let at = lastRefreshAt, Date().timeIntervalSince(at) < 15 { return }
        if let last = lastAutoRefreshAt, Date().timeIntervalSince(last) < 15 { return }
        lastAutoRefreshAt = Date()
        Task { await refresh(silent: true) }
    }

    /// 把登录态/车况写进 App Group 共享区供小组件读取，并生成诊断文案。
    /// car 为 nil 时只更新 ready 标记、保留已有车况快照。
    func syncWidgetSnapshot(car state: CarState?) {
        var snap = CarSnapshot.load()
        if let state {
            snap.soc = state.soc; snap.rangeKm = state.rangeKm
            snap.odoKm = state.odoKm; snap.locked = state.locked
            snap.acOn = state.acOn; snap.windowOpen = state.windowOpen
            snap.charging = state.charging; snap.speedKmh = state.speedKmh
            snap.updatedAt = Date()
        }
        snap.modelName = Prefs.modelName.isEmpty ? snap.modelName : Prefs.modelName
        snap.ready = !Keychain.get("mainToken").isEmpty && !Prefs.vin.isEmpty
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()
        let groupOK = CarSnapshot.groupWritable
        let readBack = CarSnapshot.load()
        if !groupOK {
            widgetSyncText = "App Group 共享区不可用（当前组名 \(SharedStore.suiteName)）：签名没给共享权限，小组件读不到数据。覆盖安装新版、删掉小组件重新添加再试。"
        } else if snap.ready != true {
            widgetSyncText = "共享区可写，但还没登录/没拿到 VIN，小组件暂不能控车。登录并刷新一次车况后自动同步。"
        } else if readBack.ready == true, readBack.soc != nil {
            let t = readBack.updatedAt.map {
                DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short)
            } ?? "-"
            widgetSyncText = "已同步：共享区 \(SharedStore.suiteName) 可写，电量 \(Int((readBack.soc ?? 0).rounded()))%、续航 \(Int((readBack.rangeKm ?? 0).rounded())) km（\(t) 更新）。小组件若还显示 --%，长按删掉小组件重新添加。"
        } else {
            widgetSyncText = "共享区可写、已登录，但车况快照还没写进去。点右上角刷新一次车况。"
        }
    }

    /// 逆地理编码地址写进小组件快照（小组件位置行显示）
    func updateWidgetAddress(_ address: String) {
        guard !address.isEmpty else { return }
        var snap = CarSnapshot.load()
        guard snap.address != address else { return }
        snap.address = address
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// 是否任务取消（下拉刷新松手/切页/回后台都会取消请求，不是真错误）
    static func isCancellation(_ e: Error) -> Bool {
        if e is CancellationError { return true }
        if let u = e as? URLError, u.code == .cancelled { return true }
        let ns = e as NSError
        return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled
    }

    private func fail(_ e: Error) {
        busy = false
        if Self.isCancellation(e) {
            // 取消不算错误：不红字、不清已有状态，只给中文提示
            errorText = ""
            if statusText.isEmpty || statusText.contains("正在") {
                statusText = "已取消，可下拉或点刷新重试"
            }
            return
        }
        errorText = (e as? ApiError)?.message ?? e.localizedDescription
        statusText = ""
    }

    // MARK: 第一段：滑块票据 -> 短信 -> 主登录
    func sendLoginCode(captchaTicket: String) async {
        busy = true; errorText = ""
        statusText = "正在发送登录验证码…"
        do {
            let r = try await ArcApi.sendCode(phone: phone, captchaTicket: captchaTicket)
            guard r.ok else { throw ApiError("验证码发送失败：\(r.errorMessage)") }
            Prefs.phone = phone
            statusText = "验证码已发送，查收短信后填入"
            busy = false
        } catch { fail(error) }
    }

    func login(code: String) async {
        busy = true; errorText = ""
        statusText = "正在登录…"
        do {
            let r = try await ArcApi.login(phone: phone, code: code)
            guard r.ok else { throw ApiError("登录失败：\(r.errorMessage)") }
            let token = anyText(deepFind(r.json, keys: ["token", "mainToken", "accessToken"]))
            guard !token.isEmpty else { throw ApiError("登录返回里没有 token：\(String(r.text.prefix(200)))") }
            Keychain.set(token, for: "mainToken")
            pendingUserIds = ["tspUid", "sdsTspId", "userId", "uid"]
                .map { anyText(deepFind(r.json, keys: [$0])) }
                .filter { !$0.isEmpty }

            statusText = "登录成功，正在取车辆信息…"
            let v = try await ArcApi.defaultVehicle()
            guard v.ok else { throw ApiError("取车辆失败：\(v.errorMessage)") }
            let vin = anyText(deepFind(v.json, keys: ["vin", "VIN"]))
            guard !vin.isEmpty else { throw ApiError("车辆信息里没有 VIN：\(String(v.text.prefix(200)))") }
            Prefs.vin = vin
            Prefs.modelName = anyText(deepFind(v.json, keys: ["modelName", "vehicleModelName", "carModel"]))
            Prefs.plate = anyText(deepFind(v.json, keys: ["plateNumber", "licensePlate", "plate"]))

            if let info = try? await ArcApi.tspAccountInfo(), info.ok {
                for k in ["tspUid", "sdsTspId", "userId"] {
                    let id = anyText(deepFind(info.json, keys: [k]))
                    if !id.isEmpty && !pendingUserIds.contains(id) { pendingUserIds.append(id) }
                }
            }
            phase = .needAuthSms
            statusText = "主登录完成。下一步发车况授权短信（第二条）"
            busy = false
        } catch { fail(error) }
    }

    // MARK: 第二段：车况授权短信 -> tspToken
    func sendAuthCode() async {
        busy = true; errorText = ""
        statusText = "正在发送车况授权短信…"
        var lastError = ""
        for uid in candidateUserIds() {
            do {
                let r = try await ArcApi.signinSms(vin: Prefs.vin, userId: uid)
                if r.ok {
                    Prefs.userId = uid
                    statusText = "授权短信已发送，填入验证码完成授权"
                    busy = false
                    return
                }
                lastError = r.errorMessage
            } catch { lastError = (error as? ApiError)?.message ?? error.localizedDescription }
        }
        fail(ApiError("授权短信发送失败（试了 \(candidateUserIds().count) 个 userId）：\(lastError)"))
    }

    func authLogin(code: String) async {
        busy = true; errorText = ""
        statusText = "正在完成车况授权…"
        var lastError = ""
        for uid in candidateUserIds() {
            do {
                let r = try await ArcApi.signin(vin: Prefs.vin, userId: uid, code: code)
                guard r.ok else { lastError = r.errorMessage; continue }
                let tsp = anyText(deepFind(r.json, keys: ["tspToken", "token", "accessToken"]))
                guard !tsp.isEmpty else { lastError = "授权返回里没有 tspToken"; continue }
                Keychain.set(tsp, for: "tspToken")
                Keychain.set(anyText(deepFind(r.json, keys: ["refreshToken"])), for: "refreshToken")
                Prefs.userId = uid
                phase = .ready
                startAutoRefresh()
                statusText = "授权完成，正在刷新车况…"
                busy = false
                await refresh()
                return
            } catch { lastError = (error as? ApiError)?.message ?? error.localizedDescription }
        }
        fail(ApiError("车况授权失败：\(lastError)"))
    }

    private func candidateUserIds() -> [String] {
        var ids = pendingUserIds
        if !Prefs.userId.isEmpty && !ids.contains(Prefs.userId) { ids.insert(Prefs.userId, at: 0) }
        return ids
    }

    // MARK: 车况刷新（含 tspToken 续期）
    func refresh(silent: Bool = false) async {
        // 用非结构化 Task 跑：下拉刷新松手/切标签/页面消失取消调用方时，
        // 不连带取消网络请求（此前会报 cancelled 且数据时间不更新）
        await Task { @MainActor [weak self] in
            await self?.performRefresh(silent: silent)
        }.value
    }

    private func performRefresh(silent: Bool = false) async {
        guard phase == .ready else { return }
        if refreshing {
            if !silent { statusText = "正在刷新车况…" }
            return
        }
        refreshing = true
        defer { refreshing = false }
        // 静默刷新不锁按钮（busy 会禁用全部控车钮，自动刷新时点锁没反应很恼火）
        if !silent { busy = true }
        errorText = ""
        if !silent { statusText = "正在刷新车况…" }
        do {
            var r = try await ArcApi.carState(vin: Prefs.vin, token: Keychain.get("tspToken"))
            if !r.ok {
                // 先试续期再重试一次
                let rt = Keychain.get("refreshToken")
                if !rt.isEmpty {
                    statusText = "车况 token 可能过期，正在续期…"
                    let rr = try await ArcApi.refreshTsp(vin: Prefs.vin, refreshToken: rt)
                    if rr.ok {
                        let tsp = anyText(deepFind(rr.json, keys: ["tspToken", "token", "accessToken"]))
                        if !tsp.isEmpty { Keychain.set(tsp, for: "tspToken") }
                        let nrt = anyText(deepFind(rr.json, keys: ["refreshToken"]))
                        if !nrt.isEmpty { Keychain.set(nrt, for: "refreshToken") }
                        r = try await ArcApi.carState(vin: Prefs.vin, token: Keychain.get("tspToken"))
                    }
                }
            }
            guard r.ok else {
                throw ApiError("车况查询失败：\(r.errorMessage)。若持续失败，退出后重新登录授权")
            }
            let state = CarState.parse(r.json)
            car = state
            if let d = try? JSONEncoder().encode(state) {
                UserDefaults.standard.set(d, forKey: "carStateCache")
            }
            // 充电中采样功率画曲线；并启动每分钟自动刷新采样（App 前台时）
            if state.charging == true, let kw = state.effectivePowerKw {
                ChargeCurveStore.record(kw: kw, soc: state.soc,
                                        estimated: state.powerEstimated)
                chargeSamples = ChargeCurveStore.load()
                startChargeSampling()
            }
            syncWidgetSnapshot(car: state)
            lastRefreshAt = Date()
            // 静默自动刷新成功也要让时间动起来（状态行+主页「已刷新」），
            // 否则用户看不出在自动刷；但不覆盖控车回执等重要提示。
            if silent && (statusText.isEmpty || statusText.contains("已取消")
                          || statusText.contains("正在刷新")
                          || statusText.contains("车况已更新")) {
                let fmt = DateFormatter()
                fmt.dateFormat = "HH:mm"
                var msg = "车况已更新（\(fmt.string(from: Date())) 刷新）"
                if let t = state.updatedText, t.count >= 16 {
                    msg += "，车辆数据 \(String(t.dropFirst(11).prefix(5)))"
                }
                statusText = msg
            }
            if !silent {
                let fmt = DateFormatter()
                fmt.dateFormat = "HH:mm"
                var msg = "车况已更新（\(fmt.string(from: Date())) 刷新）"
                // 车辆数据时间明显旧于刷新时间时说清：是车没上报新数据，不是没刷新
                if let t = state.updatedText, t.count >= 16 {
                    msg += "，车辆数据 \(String(t.dropFirst(11).prefix(5)))"
                }
                statusText = msg
            }
            busy = false
        } catch { fail(error) }
    }

    /// 充电时每 60 秒自动刷新一次车况采样功率；不充电了自动停。
    /// iOS 后台会挂起，曲线只记录 App 打开期间的采样，界面已注明。
    private func startChargeSampling() {
        guard chargeSamplingTask == nil else { return }
        chargeSamplingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard let self, self.car?.charging == true else { break }
                await self.refresh(silent: true)
            }
            self?.chargeSamplingTask = nil
        }
    }

    // MARK: 控车
    private var lastOperateAt: [String: Date] = [:]
    private var inFlight: Set<String> = []

    func operate(_ control: ArcApi.Control) async {
        // 防抖：同一指令 700ms 内重复点只发一次；同一指令在途时再点直接忽略，
        // 避免连点把 SEQ 顶撞、或锁/解锁指令互相打架。不同指令可并行。
        let now = Date()
        if inFlight.contains(control.key) { return }
        if let last = lastOperateAt[control.key], now.timeIntervalSince(last) < 0.7 { return }
        lastOperateAt[control.key] = now
        inFlight.insert(control.key)
        defer { inFlight.remove(control.key) }

        // 无感反馈：点了立刻震一下+乐观更新界面，不等网络、不锁按钮
        // （以前 busy=true 会把全部控车钮禁用到回执回来，连锁带解锁要等好几秒）
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        errorText = ""
        statusText = "\(control.name)：已发送，执行中…"
        if var c = car {
            switch control {
            case .ac(let on, _): c.acOn = on
            case .lock(let l): c.locked = l
            case .window(let o): c.windowOpen = o
            case .find, .seatHeat, .seatVent, .wheelHeat, .trunk: break
            }
            car = c
            syncWidgetSnapshot(car: c)
        }
        do {
            let msg = try await ArcApi.operate(control, vin: Prefs.vin) { [weak self] s in
                Task { @MainActor in self?.statusText = s }
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            statusText = msg
            // 后台静默刷新纠正状态，不阻塞界面、不锁按钮
            Task { [weak self] in
                await self?.refresh(silent: true)
                if self?.errorText.isEmpty == true { self?.statusText = msg }
            }
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            fail(error)
            // 失败后后台刷新，把乐观更新纠正回真实状态
            Task { [weak self] in await self?.refresh(silent: true) }
        }
    }

    func logout() {
        Keychain.clearAll()
        var snap = CarSnapshot.load()
        snap.ready = false; snap.lastAction = nil; snap.lastActionAt = nil
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()
        Prefs.clearVehicle()
        car = nil
        phase = .loggedOut
        statusText = "已退出登录"
        errorText = ""
    }
}
