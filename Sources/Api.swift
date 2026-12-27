import Foundation
import CryptoKit

struct ApiError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

struct ApiResult {
    let httpCode: Int
    let text: String
    let json: [String: Any]?

    var ok: Bool {
        guard (200..<300).contains(httpCode), let j = json else { return false }
        if let raw = j["code"] {
            let s = "\(raw)"
            if s != "0" && s != "200" && s != "success" { return false }
        }
        if let success = j["success"] as? Bool, !success { return false }
        return true
    }

    var errorMessage: String {
        if let j = json {
            for k in ["msg", "message", "errorMsg", "error"] {
                if let s = j[k] as? String, !s.isEmpty {
                    // 服务端技术话术翻成人话，不把 HTTP 码/数据库异常甩给用户
                    if s.contains("数据库") { return "服务器暂时查不到数据，稍后再试" }
                    if s.contains("token") || s.contains("Token") || s.contains("未授权")
                        || s.contains("登录失效") || s.contains("过期") {
                        return "登录过期了，退出重新登录一次"
                    }
                    return s
                }
            }
        }
        if httpCode == 401 || httpCode == 403 { return "登录过期了，退出重新登录一次" }
        if httpCode >= 500 { return "服务器忙，稍后再试" }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "没连上服务器，检查一下网络" : String(t.prefix(200))
    }

    /// data 字段（字典形态）
    var dataDict: [String: Any]? { json?["data"] as? [String: Any] }

    /// 控车凭证失效形态：HTTP 401/403，或顶层 msg/message/errorMsg/error
    /// 文案含 token/未授权/登录失效/过期。绝不扫响应全文——回执响应里
    /// 带 TOKEN/remoteToken 等字段名，扫全文会把指令已执行成功误判成
    /// 登录过期（1.5.80 实测：车能上锁解锁，软件却弹登录过期）。
    var isAuthReject: Bool {
        if httpCode == 401 || httpCode == 403 { return true }
        guard let j = json else { return false }
        for k in ["msg", "message", "errorMsg", "error"] {
            if let m = j[k] as? String, !m.isEmpty {
                let t = m.lowercased()
                if t.contains("token") || m.contains("未授权")
                    || m.contains("登录失效") || m.contains("过期") {
                    return true
                }
            }
        }
        return false
    }

    /// 内层拒绝：顶层 code 成功、但 data/result 层嵌了非成功
    /// code/statusCode/resultCode/retCode 或 success=false。只判
    /// data/result 这一层，不深扫 body——回执 body 里的 CR 等字段
    /// 是车辆回执语义（CR=1 执行中、256/285 成功），深扫会把
    /// 正常回执误判成服务端拒绝。内层 code=1 同样按执行中放行。
    /// 返回内层 msg（无 msg 给 code），没有内层拒绝返回 nil。
    var innerRejectMessage: String? {
        guard let j = json else { return nil }
        for key in ["data", "result"] {
            guard let dict = j[key] as? [String: Any] else { continue }
            if let success = dict["success"] as? Bool, !success {
                for k in ["msg", "message", "errorMsg", "error"] {
                    if let m = dict[k] as? String, !m.isEmpty { return m }
                }
                return "服务端拒绝（success=false）"
            }
            for k in ["code", "statusCode", "resultCode", "retCode"] {
                if let raw = dict[k] {
                    let c = "\(raw)".trimmingCharacters(in: .whitespaces)
                    if !c.isEmpty && c != "0" && c != "1" && c != "200" && c != "success" {
                        for mk in ["msg", "message", "errorMsg", "error"] {
                            if let m = dict[mk] as? String, !m.isEmpty {
                                return "\(m)（code=\(c)）"
                            }
                        }
                        return "服务端拒绝（code=\(c)）"
                    }
                }
            }
        }
        return nil
    }
}

/// 在嵌套 JSON 里按 key 名递归找第一个非空值
func deepFind(_ obj: Any?, keys: [String]) -> Any? {
    if let dict = obj as? [String: Any] {
        for k in keys {
            if let v = dict[k], !(v is NSNull) {
                if let s = v as? String, s.isEmpty { continue }
                return v
            }
        }
        for v in dict.values {
            if let found = deepFind(v, keys: keys) { return found }
        }
    } else if let arr = obj as? [Any] {
        for v in arr {
            if let found = deepFind(v, keys: keys) { return found }
        }
    }
    return nil
}

func anyText(_ v: Any?) -> String {
    guard let v = v, !(v is NSNull) else { return "" }
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return "\(v)"
}

func anyDouble(_ v: Any?) -> Double? {
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s) }
    return nil
}

enum ArcApi {
    /// 专用连接池：keep-alive 复用 TLS 连接（默认 shared 每次冷启动要重新握手，
    /// 开关锁第一下明显慢）。不等待网络恢复（waitsForConnectivity=false，
    /// 没网立刻报错而不是挂着），超时收紧到 10 秒。
    static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 30
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    private static var lastPrewarm = Date.distantPast
    private static let prewarmLock = NSLock()

    /// 预热连接：App 启动/回前台时先跟两个服务器建好 TLS 连接，
    /// 用户点开关锁时指令直接走已建好的连接，省掉 DNS+TCP+TLS 握手（约 0.3~1 秒）。
    /// 60 秒内只预热一次，不刷接口（HEAD 请求，不带 token、不触发业务）。
    static func prewarm() {
        prewarmLock.lock()
        let now = Date()
        guard now.timeIntervalSince(lastPrewarm) > 60 else { prewarmLock.unlock(); return }
        lastPrewarm = now
        prewarmLock.unlock()
        for host in [ApiConfig.mgHost, ApiConfig.sdkHost] {
            guard let url = URL(string: host) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "HEAD"
            req.timeoutInterval = 5
            session.dataTask(with: req) { _, _, _ in }.resume()
        }
    }

    // MARK: 签名（与旧代码/安卓版一致）
    static func md5(_ s: String) -> String {
        Insecure.MD5.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func encodeStrict(_ s: String) -> String {
        var out = ""
        for b in Array(s.utf8) {
            let safe = (b >= 0x61 && b <= 0x7A) || (b >= 0x41 && b <= 0x5A)
                || (b >= 0x30 && b <= 0x39) || b == 0x2D || b == 0x2E || b == 0x5F
            if safe, let sc = UnicodeScalar(UInt32(b)) {
                out.append(Character(sc))
            } else {
                out.append(String(format: "%%%02X", b))
            }
        }
        return out
    }

    static func queryString(_ path: String, token: String?, extra: [String: String]? = nil) -> String {
        var m: [String: String] = [
            "appkey": ApiConfig.appKey,
            "nonce": UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            "signt": String(Int(Date().timeIntervalSince1970 * 1000)),
        ]
        if let t = token, !t.isEmpty { m["token"] = t }
        if let e = extra { for (k, v) in e where !v.isEmpty { m[k] = v } }
        var raw = path + "_"
        for k in m.keys.sorted() { raw += k + "=" + (m[k] ?? "") + "_" }
        raw += ApiConfig.appSecret
        m["sign"] = md5(encodeStrict(raw))
        return m.keys.sorted().map { k in
            k + "=" + ((m[k] ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        }.joined(separator: "&")
    }

    /// 全套伪装官方安卓 App（旧代码 platform 写 iOS，与 UA 不一致，已改齐）
    static func baseHeaders() -> [String: String] {
        [
            "appcode": "750",
            "appversion": "3.4.32",
            "platform": "Android",
            "deviceid": Prefs.deviceId,
            "devicemodel": "Android",
            "User-Agent": ApiConfig.ua,
            "Accept": "application/json",
            "Content-Type": "application/json;charset=utf-8",
        ]
    }

    static func request(_ urlStr: String, method: String, body: String?,
                        headers: [String: String], timeout: TimeInterval = 10) async throws -> ApiResult {
        guard let url = URL(string: urlStr) else { throw ApiError("接口地址非法") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let b = body { req.httpBody = Data(b.utf8) }
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
        let text = String(data: data, encoding: .utf8) ?? ""
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return ApiResult(httpCode: code, text: text, json: json)
    }

    static func mainGet(_ path: String, token: String?,
                        extra: [String: String]? = nil, timeout: TimeInterval = 10) async throws -> ApiResult {
        try await request(ApiConfig.mgHost + path + "?" + queryString(path, token: token, extra: extra),
                          method: "GET", body: nil, headers: baseHeaders(), timeout: timeout)
    }

    static func mainPost(_ path: String, body: [String: Any], token: String?,
                         timeout: TimeInterval = 10) async throws -> ApiResult {
        let data = try JSONSerialization.data(withJSONObject: body)
        return try await request(ApiConfig.mgHost + path + "?" + queryString(path, token: token),
                                 method: "POST", body: String(data: data, encoding: .utf8),
                                 headers: baseHeaders(), timeout: timeout)
    }

    static func sdkPost(_ path: String, body: [String: Any]) async throws -> ApiResult {
        let data = try JSONSerialization.data(withJSONObject: body)
        return try await request(ApiConfig.sdkHost + "api/" + path,
                                 method: "POST", body: String(data: data, encoding: .utf8),
                                 headers: ["Content-Type": "application/json;charset=utf-8",
                                           "User-Agent": ApiConfig.ua,
                                           "Accept": "application/json"])
    }

    // MARK: 登录
    /// 发登录验证码。ticket 为阿里云滑块票据（captchaVerifyParam JSON 字符串）。
    /// 字段形态按安卓版首选组合；若服务端拒绝，错误会原样显示，需实车/真机验证。
    static func sendCode(phone: String, captchaTicket: String) async throws -> ApiResult {
        var body: [String: Any] = ["verifyCodeUseFlag": "LOGIN", "ruleFlag": "darkRule", "mobile": phone]
        if !captchaTicket.isEmpty {
            body["captchaVerifyParam"] = captchaTicket
            body["captchaId"] = ApiConfig.captchaId
            if let d = captchaTicket.data(using: .utf8),
               let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                for k in ["lot_number", "captcha_output", "pass_token", "gen_time"] {
                    if let v = obj[k] { body[k] = v }
                }
            }
        }
        return try await mainPost("user/public/verifyCode/getVerifyCodeNew", body: body, token: nil)
    }

    static func login(phone: String, code: String) async throws -> ApiResult {
        try await mainPost("user/public/login/loginByMobile", body: [
            "cityCode": "110000", "cityName": "北京市",
            "deviceId": Prefs.deviceId, "deviceModel": "Android", "deviceBrand": "Android",
            "mobile": phone, "verifyCode": code, "ruleFlag": "darkRule",
            "provinceCode": "110000", "provinceName": "北京市",
        ], token: nil)
    }

    static func defaultVehicle() async throws -> ApiResult {
        try await mainGet("vehicle-customer/public/vehicle/getDefaultVehicle",
                          token: Keychain.get("mainToken"))
    }

    static func tspAccountInfo() async throws -> ApiResult {
        try await mainGet("tdata-sync/public/account/getTspAccountInfo",
                          token: Keychain.get("mainToken"))
    }

    // MARK: 车况授权（第二段短信）
    static func signinSms(vin: String, userId: String) async throws -> ApiResult {
        try await sdkPost("auth/signinsms", body: ["vin": vin, "userId": userId])
    }

    static func signin(vin: String, userId: String, code: String) async throws -> ApiResult {
        try await sdkPost("auth/signin", body: ["vin": vin, "userId": userId, "smsCode": code])
    }

    /// tspToken 续期（旧代码缺这步）
    static func refreshTsp(vin: String, refreshToken: String) async throws -> ApiResult {
        try await sdkPost("auth/refreshtoken", body: ["vin": vin, "refreshToken": refreshToken])
    }

    // MARK: 车况
    // queryKeys 只放服务端认的键。2026-12-16 实测：混入臆测的舒适键名
    // （acSetTemp/seatHeatDriver/wheelHeat 等）和裸 "status" 整树，
    // 服务端直接回「数据库异常」、整包车况查不到。舒适档位服务端不按
    // 这些名字上报，靠 AppState 本地持久化，不要再往这里加没验证过的键。
    // 逐门/逐窗/后备箱码 S39/S42/S43/S44/S46/S74-S77 必须在日常
    // 请求里（2026-12-20 深查：探针分段请求能探到、解析和动画也
    // 都对，但日常码表漏了这几个，刷新永远拿不到，车模门不开；
    // 兜底核心键故意不加，完整键被服务端拒绝时仍能退回核心键）。
    static let stateKeys = "gps,kmTotal,limitedDriving,current,chargingleft,soc,insideTemperature,outsideTemperature,chrgDchaPwrDisp,chrgDmPwr,chargingPower,batteryVoltage,packVoltage,totalVoltage,hvVoltage,battVolt,chrgVoltage,voltage,minBatteryTemp,battTemp,vehSpd,status.S3,status.S4,status.S39,status.S42,status.S43,status.S44,status.S46,status.S47,status.S48,status.S49,status.S50,status.S51,status.S52,status.S67,status.S74,status.S75,status.S76,status.S77,status.S80,status.S84,status.S89,status.S105,status.S109,status.S112,status.S116,status.S128,status.statusDataSendTime"

    /// 兜底核心键：旧代码/安卓版同款、长期验证可用。完整键被服务端
    /// 拒绝时退到这套，至少电量/续航/锁车/位置能刷出来。
    static let coreStateKeys = "gps,kmTotal,limitedDriving,current,chargingleft,soc,insideTemperature,outsideTemperature,chrgDchaPwrDisp,chrgDmPwr,vehSpd,status.S3,status.S4,status.S47,status.S48,status.S49,status.S50,status.S51,status.S52,status.S67,status.S80,status.S84,status.S89,status.S105,status.S109,status.S112,status.S116,status.S128,status.statusDataSendTime"

    /// keys 非空时只请求指定键（操作按钮切换锁车只查 status.S3,S4，
    /// 轻量快查、不走全量键与核心键兜底，控制快捷指令总时长防系统
    /// 超时杀掉）；keys 为空保持日常全量行为不变。
    static func carState(vin: String, token: String, keys: String? = nil,
                         timeout: TimeInterval = 10) async throws -> ApiResult {
        var tk = token
        if tk.lowercased().hasPrefix("bearer ") { tk = String(tk.dropFirst(7)) }
        func fetch(_ keys: String) async throws -> ApiResult {
            let t = Int(Date().timeIntervalSince1970 * 1000)
            let path = "rc/bctp/carState/query/\(vin.uppercased())?queryKeys=\(keys)&_t=\(t)"
            return try await request(ApiConfig.sdkHost + "api/" + path,
                                     method: "GET", body: nil,
                                     headers: ["User-Agent": ApiConfig.ua,
                                               "Accept": "application/json",
                                               "Authorization": "Bearer " + tk],
                                     timeout: timeout)
        }
        if let keys { return try await fetch(keys) }
        let r = try await fetch(stateKeys)
        if r.ok { return r }
        // 完整键被服务端拒绝（数据库异常）时用核心键再试一次，别整包失败；
        // token 过期类错误不重试，交给上层续期
        guard r.text.contains("数据库") else { return r }
        let core = try await fetch(coreStateKeys)
        return core.ok ? core : r
    }

    /// 原始状态码全量探取（校准座椅/方向盘等未核实语义用，按需手动触发，
    /// 不进日常刷新）：日常 stateKeys 只请求已知码，座椅档位不在里面，
    /// 车机手动开的加热同步不过来就是因为没请求到对应码。
    /// 这里分段请求 status.S1…S160，每段 20 个：某段混了服务端不认的
    /// 码会整段回「数据库异常」，只丢那一段、不影响车况和其它段。
    /// 返回拼好的 "S1=.. S2=.." 文本 + 成功段数，供原始码页复制发回校准。
    static func probeStatusCodes(vin: String, token: String) async
        -> (text: String, okChunks: Int, totalChunks: Int) {
        var tk = token
        if tk.lowercased().hasPrefix("bearer ") { tk = String(tk.dropFirst(7)) }
        var codes: [Int: String] = [:]
        var okChunks = 0
        let ranges = stride(from: 1, through: 160, by: 20).map {
            $0...min($0 + 19, 160)
        }
        for range in ranges {
            let keys = range.map { "status.S\($0)" }.joined(separator: ",")
            let t = Int(Date().timeIntervalSince1970 * 1000)
            let path = "rc/bctp/carState/query/\(vin.uppercased())?queryKeys=\(keys)&_t=\(t)"
            guard let r = try? await request(
                ApiConfig.sdkHost + "api/" + path,
                method: "GET", body: nil,
                headers: ["User-Agent": ApiConfig.ua,
                          "Accept": "application/json",
                          "Authorization": "Bearer " + tk]),
                  r.ok, let json = r.json else { continue }
            okChunks += 1
            func collect(_ obj: Any?) {
                if let dict = obj as? [String: Any] {
                    for (k, v) in dict {
                        if k.hasPrefix("S"), let n = Int(k.dropFirst()),
                           codes[n] == nil {
                            if let d = v as? [String: Any],
                               let data = try? JSONSerialization.data(
                                   withJSONObject: d),
                               let text = String(data: data, encoding: .utf8) {
                                codes[n] = text
                            } else {
                                let text = anyText(v)
                                    .trimmingCharacters(in: .whitespaces)
                                if !text.isEmpty { codes[n] = text }
                            }
                        }
                        collect(v)
                    }
                } else if let arr = obj as? [Any] {
                    for v in arr { collect(v) }
                }
            }
            collect(json)
        }
        let text = codes.keys.sorted()
            .map { "S\($0)=\(codes[$0] ?? "-")" }
            .joined(separator: " ")
        return (text, okChunks, ranges.count)
    }


    // MARK: 车控 remoteOperate
    // 指令编码已逐项核对安卓版 4.4.0 smali（非猜测）：
    //   空调 CMD=2：开 C=1 P1=温度 / 关 C=2
    //   锁车 CMD=4：锁 C=2 / 解锁 C=1，P1=1
    //   寻车 CMD=5：C=1，P1=3（鸣笛+闪灯）
    //   车窗 CMD=6：开 C=1 / 关 C=2，P1=1
    //   （SDK 映射表另有 1006010301→C=3，曾按通风留缝接入，
    //     Yard 2026-12-20 实测接口不同、用不了，语义未核实，
    //     已撤下不下发；不猜新编码冒充留缝）
    // 以下 2026-12-15 拆官方极狐 3.4.37 未加固 SDK 映射表 +
    // 同系北京汽车 App 调用处交叉核实（非猜测）：
    //   座椅加热 CMD=7 / 通风 CMD=8：开 C=1 / 关 C=2，
    //     P2=座位选择（1主驾 2副驾 4左后 8右后），
    //     档位字段主驾P3/副驾P8/左后P9(加热)P10(通风)/右后P10，
    //     档位 1/2/3，关=4
    //   方向盘加热 CMD=17：开 C=1 P1=20 P2=档位1/2/3 / 关 C=2
    //   后备箱 CMD=20：开 C=1 / 关 C=2
    //   尾翼：只找到蓝牙码 0B01/0B02，远程 CMD 未找到，不接
    // 以下 2026-12-17 重下北京汽车 App 4.14.0 dex 核实（非猜测）：
    //   前除霜 CMD=3：开 C=1 / 关 C=2（tvDefrost 点击发
    //     commandStr 100301/100302，SDK 映射 a.a CMD=3 C=1/2；
    //     另一套 bqsdk 界面 0x04200001/00、日志名 frontdefrosting 交叉确认）
    //   后除霜 CMD=22：开 C=1 / 关 C=2（tvBackDefrost 点击发
    //     10220101/10220102，SDK 映射 CMD=22 C=1/2；bqsdk 0x04400001/00）
    //   后视镜加热：无独立按钮、未确认与后除霜联动，不冒充后除霜
    // 仍需真机实车验证服务端对 iOS 侧请求一视同仁。
    enum Control {
        case lock(Bool)          // true=锁车 false=解锁
        case ac(on: Bool, temp: Int)
        case window(open: Bool)
        case find
        case seatHeat(level: Int, seat: Int)   // seat 1=主驾 2=副驾，level 0=关 1/2/3 档
        case seatVent(level: Int, seat: Int)
        case wheelHeat(level: Int)  // 0=关 1/2/3 档
        case trunk(open: Bool)
        case frontDefrost(on: Bool)
        case rearDefrost(on: Bool)
        case chargeLimit(percent: Int)  // 充电上限 CMD=16，P1=60...100 步进5

        var cmd: String {
            switch self {
            case .ac: return "2"
            case .lock: return "4"
            case .find: return "5"
            case .window: return "6"
            case .seatHeat: return "7"
            case .seatVent: return "8"
            case .wheelHeat: return "17"
            case .trunk: return "20"
            case .frontDefrost: return "3"
            case .rearDefrost: return "22"
            case .chargeLimit: return "16"
            }
        }
        var body: [String: String] {
            switch self {
            case .ac(let on, let temp):
                return on ? ["C": "1", "P1": String(temp)] : ["C": "2"]
            case .lock(let lock):
                return ["C": lock ? "2" : "1", "P1": "1"]
            case .find:
                return ["C": "1", "P1": "3"]
            case .window(let open):
                return ["C": open ? "1" : "2", "P1": "1"]
            case .seatHeat(let level, let seat), .seatVent(let level, let seat):
                // 档位字段：主驾 P3，副驾 P8（官方 SDK 映射表）
                let levelKey = seat == 2 ? "P8" : "P3"
                return level > 0
                    ? ["C": "1", "P2": String(seat), levelKey: String(level)]
                    : ["C": "2", "P2": String(seat), levelKey: "4"]
            case .wheelHeat(let level):
                return level > 0
                    ? ["C": "1", "P1": "20", "P2": String(level)]
                    : ["C": "2"]
            case .trunk(let open):
                return ["C": open ? "1" : "2"]
            case .frontDefrost(let on), .rearDefrost(let on):
                return ["C": on ? "1" : "2"]
            case .chargeLimit(let percent):
                return ["C": "1", "P1": String(min(max(percent, 60), 100))]
            }
        }
        /// 防抖/在途去重键：同一指令短时间内重复点只发一次
        var key: String { cmd + ":" + body.sorted { $0.key < $1.key }.map { $0.key + $0.value }.joined() }

        var name: String {
            switch self {
            case .lock(let l): return l ? "锁车" : "解锁"
            case .ac(let on, _): return on ? "开空调" : "关空调"
            case .window(let o): return o ? "开窗" : "关窗"
            case .find: return "寻车"
            case .seatHeat(let l, let seat):
                return "\(seat == 2 ? "副驾" : "主驾")座椅加热" + (l > 0 ? "\(l)档" : "关")
            case .seatVent(let l, let seat):
                return "\(seat == 2 ? "副驾" : "主驾")座椅通风" + (l > 0 ? "\(l)档" : "关")
            case .wheelHeat(let l): return l > 0 ? "方向盘加热\(l)档" : "关方向盘加热"
            case .trunk(let o): return o ? "开后备箱" : "关后备箱"
            case .frontDefrost(let o): return o ? "开前除霜" : "关前除霜"
            case .rearDefrost(let o): return o ? "开后除霜" : "关后除霜"
            case .chargeLimit(let percent): return "充电上限设为\(percent)%"
            }
        }
    }

    static func nextSeq() -> String {
        Prefs.seq += 1
        return String(Prefs.seq)
    }

    static func remoteToken() -> String {
        "\(Int(Date().timeIntervalSince1970 * 1000))\(Int.random(in: 1000...9999))"
    }

    /// 指令下发串行化+优先级（v1.5.63）：SEQ 递增+下发必须原子完成，
    /// 否则连点两个指令可能 SEQ 撞车被服务端按重复丢弃（CR=257）。
    /// 只串行「下发」这一步，回执轮询并行跑。
    /// 手动控车最高优先：排队中的预唤醒直接取消放弃，手动插到最前；
    /// 预唤醒已在下发时不强行取消（取消可能让锁车指令在服务端
    /// 迟到、排到解锁后面反锁），但预唤醒下发超时收紧到 2.5 秒，
    /// 手动最多等这一下。手动操作后 3 分钟内预唤醒一律抑制，
    /// 防刷新晚到把预唤醒锁车发到手动解锁之后。
    actor DispatchGate {
        private var busy = false
        private struct Waiter {
            let id: UUID
            let priority: Int   // 1=手动，0=预唤醒
            let cont: CheckedContinuation<Void, Error>
        }
        private var waiters: [Waiter] = []
        private var cancelledIds: Set<UUID> = []
        private var suppressLowUntil = Date.distantPast

        func noteManual() {
            suppressLowUntil = Date().addingTimeInterval(180)
            // 排队中的预唤醒全部放弃，不让手动等它
            let lows = waiters.filter { $0.priority == 0 }
            waiters.removeAll { $0.priority == 0 }
            for w in lows { w.cont.resume(throwing: CancellationError()) }
        }

        func acquire(priority: Int) async throws {
            if priority == 1 { noteManual() }
            if priority == 0, Date() < suppressLowUntil {
                throw CancellationError()
            }
            if !busy, waiters.isEmpty {
                busy = true
                return
            }
            let id = UUID()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation {
                    (cont: CheckedContinuation<Void, Error>) in
                    if cancelledIds.contains(id) {
                        cancelledIds.remove(id)
                        cont.resume(throwing: CancellationError())
                        return
                    }
                    if priority == 0, Date() < suppressLowUntil {
                        cont.resume(throwing: CancellationError())
                        return
                    }
                    if !busy, waiters.isEmpty {
                        busy = true
                        cont.resume()
                        return
                    }
                    let w = Waiter(id: id, priority: priority, cont: cont)
                    if priority == 1,
                       let idx = waiters.firstIndex(where: { $0.priority == 0 }) {
                        waiters.insert(w, at: idx)
                    } else {
                        waiters.append(w)
                    }
                }
            } onCancel: {
                Task { await self.cancelWaiter(id) }
            }
        }

        private func cancelWaiter(_ id: UUID) {
            if let idx = waiters.firstIndex(where: { $0.id == id }) {
                waiters.remove(at: idx).cont.resume(throwing: CancellationError())
            } else {
                cancelledIds.insert(id)
            }
        }

        func release() {
            // 放行队首（手动在前）；预唤醒若已被手动抑制则跳过放弃
            while let first = waiters.first {
                waiters.removeFirst()
                if first.priority == 0, Date() < suppressLowUntil {
                    first.cont.resume(throwing: CancellationError())
                    continue
                }
                first.cont.resume()
                return   // busy 保持 true，占用转交队首
            }
            busy = false
        }
    }
    static let dispatchGate = DispatchGate()

    /// 下发指令并轮询回执。onStatus 把每一步报给 UI，不吞错误。
    /// 返回最终状态文案；抛错时 message 可直接显示。
    /// waitReceipt=false 时下发成功即返回（小组件用）：交互式小组件的
    /// 视图刷新要等 Intent perform 返回才落地，等车辆回执（唤醒常需数秒）
    /// 会表现为点了没反应、图标不切换。服务器已接受指令即视为下发成功，
    /// 终态由 App 下次刷新车况纠正，文案如实写「已下发」不冒充成功。
    struct OperateResult {
        let message: String
        /// true=拿到终态成功回执 CR=256/285；false=只下发/无终态，
        /// 不能当成功（界面须回滚乐观状态并如实提示未确认）
        let confirmed: Bool
    }
    /// isPreWake=true 为预唤醒低优先下发：排队可被手动取消、
    /// 手动操作后 3 分钟内抑制、下发超时 2.5 秒放弃；
    /// 手动控车默认最高优先，立即插队下发不等预唤醒。
    static func operate(_ control: Control, vin: String, maxPollSeconds: Int = 30,
                        waitReceipt: Bool = true,
                        isPreWake: Bool = false,
                        onStatus: @escaping (String) -> Void) async throws -> OperateResult {
        let token = Keychain.get("mainToken")
        guard !token.isEmpty else { throw ApiError("\(control.name)：还没登录（主 token 为空）") }
        guard !vin.isEmpty else { throw ApiError("\(control.name)：还没拿到 VIN，先刷新车况") }

        let rt = remoteToken()
        // 下发串行化+优先级（SEQ 在 gate 内取，保证递增顺序与下发顺序一致）；
        // 手动插队取消排队中的预唤醒，预唤醒超时 2.5 秒放弃不堵手动
        try await dispatchGate.acquire(priority: isPreWake ? 0 : 1)
        do {
            let header: [String: String] = [
                "CMD": control.cmd, "DOWN": "1", "GROUP": "10",
                "SEQ": nextSeq(),
                "ST": String(Int(Date().timeIntervalSince1970)),
                "TOKEN": rt, "VER": "1",
            ]
            let cmdObj: [String: Any] = ["header": header, "body": control.body]
            let cmdData = try JSONSerialization.data(withJSONObject: cmdObj)
            let cmdStr = String(data: cmdData, encoding: .utf8) ?? "{}"
            let outer: [String: Any] = ["cmd": cmdStr, "type": "2101", "vin": vin]
            onStatus("\(control.name)：已发送，执行中…")
            let res = try await mainPost("tdata-sync/public/tsp/remoteOperate",
                                         body: outer, token: token,
                                         timeout: isPreWake ? 2.5 : 10)
            if res.isAuthReject {
                throw ApiError("\(control.name)失败：控车登录过期了，请退出重新登录")
            }
            guard res.ok else { throw ApiError("\(control.name)下发失败：\(res.errorMessage)") }
            if let inner = res.innerRejectMessage {
                if inner.lowercased().contains("token") || inner.contains("未授权")
                    || inner.contains("过期") {
                    throw ApiError("\(control.name)失败：控车登录过期了，请退出重新登录")
                }
                throw ApiError("\(control.name)下发失败：\(inner)")
            }
        } catch {
            await dispatchGate.release()
            throw error
        }
        await dispatchGate.release()
        // 存下本次下发的 remoteToken：快捷指令短等未确认后后台续等
        // 回执时要用同一个值查询（rt 是 operate 局部变量，跨函数传参）
        UserDefaults.standard.set(rt, forKey: "lastRemoteToken")
        if !waitReceipt { return OperateResult(message: "\(control.name)已下发", confirmed: false) }
        return try await pollReceipt(control, token: token, remoteToken: rt,
                                     maxPollSeconds: maxPollSeconds,
                                     onStatus: onStatus)
    }

    /// 只轮询回执不重新下发：快捷指令短等未确认后后台续等用，
    /// 避免为了等终态把指令再发一遍。CR 口径与 operate 完全一致。
    /// remoteToken 不传时取 operate 下发时存的 lastRemoteToken。
    static func pollReceipt(_ control: Control, token: String,
                            remoteToken: String? = nil,
                            maxPollSeconds: Int,
                            onStatus: @escaping (String) -> Void) async throws -> OperateResult {
        let rt = remoteToken
            ?? UserDefaults.standard.string(forKey: "lastRemoteToken")
            ?? Self.remoteToken()

        // 回执快速轮询：先密后疏（0.25/0.35/0.5/0.7 秒，之后每 1 秒），
        // 车一回执立刻检出，不再固定等满 1 秒粒度。状态文案每秒才更新一次防 UI 抖动。
        var lastCR = ""
        var consecutiveReceiptFailures = 0
        let start = Date()
        var intervals: [Double] = [0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.8, 0.8]
        var lastStatusSecond = -1
        while true {
            let elapsed = Date().timeIntervalSince(start)
            if elapsed >= Double(maxPollSeconds) { break }
            // 单次轮询请求超时不超过剩余预算，防短等（如快捷指令 8 秒）
            // 被一次慢请求拖过系统超时上限
            let remain = Double(maxPollSeconds) - elapsed
            let r = try await mainGet("tdata-sync/public/tsp/getRemoteOperateResult",
                                      token: token, extra: ["remoteToken": rt],
                                      timeout: max(1, min(4, remain)))
            // 回执查询本身被云端拒绝时不能再伪装成「唤醒车辆中」：
            // 凭证失效立即明说；其他拒绝连续 2 次就停并如实报错。
            if r.isAuthReject {
                throw ApiError("\(control.name)已下发，但回执查询失败（控车登录可能过期），请看车上实际状态；控不了车再退出重新登录")
            }
            if !r.ok || r.innerRejectMessage != nil {
                consecutiveReceiptFailures += 1
                if consecutiveReceiptFailures >= 2 {
                    let reason = r.ok ? (r.innerRejectMessage ?? "未知原因")
                                      : r.errorMessage
                    throw ApiError("\(control.name)已下发，但回执查询失败：\(reason)，请看车上实际状态")
                }
                let wait = intervals.isEmpty ? 0.8 : intervals.removeFirst()
                try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                continue
            }
            consecutiveReceiptFailures = 0
            let body = deepFind(r.json, keys: ["body"]) as? [String: Any]
            let cr = anyText(body?["CR"]).trimmingCharacters(in: .whitespaces)
            lastCR = cr
            let sec = Int(elapsed)
            if sec != lastStatusSecond {
                lastStatusSecond = sec
                // 超过3秒多半是车辆休眠唤醒（云端已收指令、等车上线回执），
                // 如实区分，别让用户以为软件卡死或没发出去而重复点。
                if sec >= 3 {
                    onStatus("\(control.name)：唤醒车辆中（\(sec)秒，休眠后首次控车较慢）…")
                } else {
                    onStatus("\(control.name)：已发送，执行中（\(sec)秒）…")
                }
            }
            if cr == "256" || cr == "285" { return OperateResult(message: "\(control.name)成功（回执 CR=\(cr)）", confirmed: true) }
            if cr == "257" { throw ApiError("\(control.name)被服务端按重复丢弃（CR=257），再点一次") }
            // CR=259 实测（2026-12-16）：下电远程开空调/加热成功，
            // 上电后远程关方向盘/座椅加热均回 CR=259 且车上未执行。
            // 按实测语境人话提示，不冒充官方定义；所有指令统一走这里。
            if cr == "259" { throw ApiError("\(control.name)失败：车辆上电中，远程指令被车拒绝（CR=259），请在车机上操作，或下电后再用软件控制") }
            if !cr.isEmpty && cr != "1" {
                throw ApiError("\(control.name)回执异常（CR=\(cr)）")
            }
            let wait = intervals.isEmpty ? 0.8 : intervals.removeFirst()
            try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
        return OperateResult(message: "\(control.name)已下发，\(maxPollSeconds) 秒内无终态回执（最后 CR=\(lastCR.isEmpty ? "空" : lastCR)），未确认生效，请看车上实际状态", confirmed: false)
    }
}
