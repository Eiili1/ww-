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

/// hbt-app-rsa 专用 TLS 代理（仅座椅探取用，不进日常车况/车控）：
/// 2026-12-16 真机探取 dynamic-infos 三种 token 头全部
/// 「A TLS error caused the secure connection to fail」——连接在 TLS 层
/// 就断了，跟 token 头无关。第三方安卓版对这台主机用的是信任所有
/// 服务器证书 + 不校验主机名（J/K 类），说明其证书大概率自签/过期/
/// 域名不符，iOS 默认校验直接拒绝。这里照安卓版只对这一个主机放行
/// 服务器证书，其它主机/其它挑战一律走系统默认。若放行后仍是 TLS
/// 错误，说明服务端还要客户端证书（双向 TLS，旧代码里就是这么接的，
/// 但那张证书来路不明、不复用），这条通道就判定走不通。
final class HbtProbeDelegate: NSObject, URLSessionDelegate {
    private let lock = NSLock()
    private var events: [String] = []
    func resetEvents() { lock.lock(); events = []; lock.unlock() }
    func eventsSnapshot() -> [String] {
        lock.lock(); defer { lock.unlock() }; return events
    }
    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let ps = challenge.protectionSpace
        let method = ps.authenticationMethod
        let kind = method == NSURLAuthenticationMethodServerTrust
            ? "ServerTrust(服务器证书)"
            : (method == NSURLAuthenticationMethodClientCertificate
               ? "ClientCertificate(服务端要求客户端证书)" : method)
        lock.lock()
        events.append("TLS挑战 host=\(ps.host):\(ps.port) method=\(kind)")
        lock.unlock()
        if challenge.protectionSpace.host == "hbt-app-rsa.bjev.com.cn",
           challenge.protectionSpace.authenticationMethod
               == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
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

    /// dynamic-infos 探取专用会话：带 HbtProbeDelegate，只放行
    /// hbt-app-rsa 一台主机的服务器证书（照安卓版做法）。日常车况/
    /// 车控走上面的 session，不受影响。
    private static let hbtDelegate = HbtProbeDelegate()
    static let hbtSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 30
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg, delegate: hbtDelegate,
                          delegateQueue: nil)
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
        for host in ["https://mg.arcfox.cn/", "https://sdkserver-n5.bjev.com.cn/"] {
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
                        headers: [String: String],
                        useSession: URLSession? = nil) async throws -> ApiResult {
        guard let url = URL(string: urlStr) else { throw ApiError("接口地址非法") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 10
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let b = body { req.httpBody = Data(b.utf8) }
        let (data, resp) = try await (useSession ?? session).data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
        let text = String(data: data, encoding: .utf8) ?? ""
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return ApiResult(httpCode: code, text: text, json: json)
    }

    static func mainGet(_ path: String, token: String?,
                        extra: [String: String]? = nil) async throws -> ApiResult {
        try await request("https://mg.arcfox.cn/" + path + "?" + queryString(path, token: token, extra: extra),
                          method: "GET", body: nil, headers: baseHeaders())
    }

    static func mainPost(_ path: String, body: [String: Any], token: String?) async throws -> ApiResult {
        let data = try JSONSerialization.data(withJSONObject: body)
        return try await request("https://mg.arcfox.cn/" + path + "?" + queryString(path, token: token),
                                 method: "POST", body: String(data: data, encoding: .utf8),
                                 headers: baseHeaders())
    }

    static func sdkPost(_ path: String, body: [String: Any]) async throws -> ApiResult {
        let data = try JSONSerialization.data(withJSONObject: body)
        return try await request("https://sdkserver-n5.bjev.com.cn/api/" + path,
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
    static let stateKeys = "gps,kmTotal,limitedDriving,current,chargingleft,soc,insideTemperature,outsideTemperature,chrgDchaPwrDisp,chrgDmPwr,chargingPower,batteryVoltage,packVoltage,totalVoltage,hvVoltage,battVolt,chrgVoltage,voltage,minBatteryTemp,battTemp,vehSpd,status.S3,status.S4,status.S47,status.S49,status.S50,status.S51,status.S52,status.S67,status.S75,status.S76,status.S77,status.S80,status.S89,status.S105,status.S109,status.S112,status.S116,status.S128,status.statusDataSendTime"

    /// 兜底核心键：旧代码/安卓版同款、长期验证可用。完整键被服务端
    /// 拒绝时退到这套，至少电量/续航/锁车/位置能刷出来。
    static let coreStateKeys = "gps,kmTotal,limitedDriving,current,chargingleft,soc,insideTemperature,outsideTemperature,chrgDchaPwrDisp,chrgDmPwr,vehSpd,status.S3,status.S4,status.S47,status.S49,status.S50,status.S51,status.S52,status.S67,status.S80,status.S89,status.S105,status.S109,status.S112,status.S116,status.S128,status.statusDataSendTime"

    static func carState(vin: String, token: String) async throws -> ApiResult {
        var tk = token
        if tk.lowercased().hasPrefix("bearer ") { tk = String(tk.dropFirst(7)) }
        func fetch(_ keys: String) async throws -> ApiResult {
            let t = Int(Date().timeIntervalSince1970 * 1000)
            let path = "rc/bctp/carState/query/\(vin.uppercased())?queryKeys=\(keys)&_t=\(t)"
            return try await request("https://sdkserver-n5.bjev.com.cn/api/" + path,
                                     method: "GET", body: nil,
                                     headers: ["User-Agent": ApiConfig.ua,
                                               "Accept": "application/json",
                                               "Authorization": "Bearer " + tk])
        }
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
                "https://sdkserver-n5.bjev.com.cn/api/" + path,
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


    /// 座椅状态探取（2026-12-16 对照结论：S1–S160 里副驾加热 3 档开/关
    /// 无任何码变化，S102 关后仍为 1 不是座椅码，座椅状态不在这批码里）。
    /// 这里逐个隔离试其它可能来源，任一失败只记一行、不影响车况：
    /// 1) carState 命名键（seat/hvac 等逐个请求，混进日常刷新会整包
    ///    「数据库异常」，隔离探取才安全）；
    /// 2) status.S161–S240（S 码可能不止 160）；
    /// 3) mg 的 getVehicleCondition（第三方安卓版在用的另一车况接口）；
    /// 4) hbt-app-rsa 的 dynamic-infos（请求体带 seat 开关的备用车况源，
    ///    token 头形态未核实，逐个试 tsp/main 两种）。
    /// 输出只保留座椅/加热/通风/方向盘相关字段并脱敏（token/VIN/车牌
    /// 不进文本），供复制发回对照开/关两份定映射。
    static func probeSeatStatus(vin: String, securityCode: String) async -> String {
        hbtDelegate.resetEvents()
        let mainToken = Keychain.get("mainToken")
        var tsp = Keychain.get("tspToken")
        if tsp.lowercased().hasPrefix("bearer ") { tsp = String(tsp.dropFirst(7)) }
        func redact(_ s: String) -> String {
            var out = s
            for secret in [vin, vin.uppercased(), mainToken, tsp, securityCode]
            where secret.count >= 6 {
                out = out.replacingOccurrences(of: secret, with: "***")
            }
            return out
        }
        func flatten(_ obj: Any?, _ path: String, _ out: inout [String]) {
            if let dict = obj as? [String: Any] {
                for k in dict.keys.sorted() {
                    let lk = k.lowercased()
                    if lk.contains("token") || lk.contains("vin")
                        || lk.contains("phone") || lk.contains("mobile")
                        || lk.contains("plate") { continue }
                    flatten(dict[k], path.isEmpty ? k : path + "." + k, &out)
                }
            } else if let arr = obj as? [Any] {
                for (i, v) in arr.enumerated() {
                    flatten(v, path + "[\(i)]", &out)
                }
            } else if let obj = obj, !(obj is NSNull) {
                let v = anyText(obj).trimmingCharacters(in: .whitespaces)
                if !v.isEmpty { out.append(path + "=" + String(v.prefix(120))) }
            }
        }
        func summarize(_ r: ApiResult) -> String {
            guard let json = r.json else {
                return "HTTP \(r.httpCode) " + redact(String(r.text.prefix(200)))
            }
            var lines: [String] = []
            flatten(json, "", &lines)
            let keys = ["seat", "heat", "vent", "wind", "wheel",
                        "hvac", "comfort", "steer"]
            let hit = lines.filter { line in
                let l = line.lowercased()
                return keys.contains { l.contains($0) }
            }
            if !hit.isEmpty {
                return redact(String(hit.joined(separator: " ").prefix(1800)))
            }
            let top = (r.dataDict ?? json).keys.sorted().joined(separator: ",")
            let msg = r.ok ? "成功但无座椅相关字段" : r.errorMessage
            return "\(msg)；顶层键: \(String(top.prefix(400)))"
        }
        func carStateQuery(_ keys: String) async -> ApiResult? {
            let t = Int(Date().timeIntervalSince1970 * 1000)
            let path = "rc/bctp/carState/query/\(vin.uppercased())?queryKeys=\(keys)&_t=\(t)"
            return try? await request(
                "https://sdkserver-n5.bjev.com.cn/api/" + path,
                method: "GET", body: nil,
                headers: ["User-Agent": ApiConfig.ua,
                          "Accept": "application/json",
                          "Authorization": "Bearer " + tsp])
        }

        var sections: [String] = []

        // 1) 命名键逐个隔离请求
        var named: [String] = []
        for key in ["seat", "seatHeat", "seatHeating", "seatVentilation",
                    "driverSeatHeat", "passengerSeatHeat", "wheelHeat",
                    "steeringWheelHeat", "hvac", "comfort"] {
            if let r = await carStateQuery(key) {
                named.append(key + ": " + summarize(r))
            } else {
                named.append(key + ": 请求失败")
            }
        }
        sections.append("【命名键】\n" + named.joined(separator: "\n"))

        // 2) S161–S240 分段
        var codes: [Int: String] = [:]
        var okChunks = 0
        for start in stride(from: 161, through: 240, by: 20) {
            let range = start...min(start + 19, 240)
            let keys = range.map { "status.S\($0)" }.joined(separator: ",")
            guard let r = await carStateQuery(keys), r.ok,
                  let json = r.json else { continue }
            okChunks += 1
            func collect(_ obj: Any?) {
                if let dict = obj as? [String: Any] {
                    for (k, v) in dict {
                        if k.hasPrefix("S"), let n = Int(k.dropFirst()),
                           n > 160, codes[n] == nil {
                            let text = anyText(v)
                                .trimmingCharacters(in: .whitespaces)
                            if !text.isEmpty { codes[n] = String(text.prefix(80)) }
                        }
                        collect(v)
                    }
                } else if let arr = obj as? [Any] {
                    for v in arr { collect(v) }
                }
            }
            collect(json)
        }
        let codeText = codes.keys.sorted()
            .map { "S\($0)=\(codes[$0] ?? "-")" }.joined(separator: " ")
        sections.append("【S161–S240】(\(okChunks)/4 段成功) "
            + (codeText.isEmpty ? "无数据" : redact(codeText)))

        // 3) getVehicleCondition（先取车型码）
        do {
            var modelCode = ""
            if let v = try? await defaultVehicle(), v.ok {
                modelCode = anyText(deepFind(v.json, keys: [
                    "vehicleModelCode", "modelCode", "vehicleSeriesCode",
                    "seriesCode", "subVehicleModelCode"]))
            }
            var extra = ["vin": vin.uppercased()]
            if !modelCode.isEmpty { extra["vehicleModelCode"] = modelCode }
            let r = try await mainGet("tdata-sync/public/tsp/getVehicleCondition",
                                      token: mainToken, extra: extra)
            sections.append("【getVehicleCondition 车型码"
                + (modelCode.isEmpty ? "未取到" : modelCode) + "】"
                + summarize(r))
        } catch {
            sections.append("【getVehicleCondition】请求失败："
                + ((error as? ApiError)?.message ?? error.localizedDescription))
        }

        // 4) dynamic-infos：有 6 位车控安全码时用它换 rcToken；
        //    没输码时用 mainToken 试一次只测连接（见下方分支）
        // （POST /vctrl/v2/security-code/check，安卓版 n.smali 实证：
        // body {"safeCode":...}，头走 X() 形态 Authorization+token_type
        // +X-Vehicle-Id）。安全码只在本机内存用一次：不落盘、不进
        // 日志/快照/探取输出；一次点按只发一次校验请求，失败不重试
        // （防锁码）。换到的 rcToken 同样只放内存，探取结束即清。
        let dynBody: [String: Any] = [
            "vehicleStatus": "1", "charge": "1", "tire": "1", "hvac": "1",
            "door": "1", "window": "1", "lamp": "1", "location": "1",
            "seat": "1", "fuel": "1", "welcome": "1",
            "airConditionPlan": "1", "departurePlan": "1",
            "sentryPlan": "1", "warmCoolingBox": "1",
        ]
        let dynData = (try? JSONSerialization.data(withJSONObject: dynBody))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        func hbtHeaders(extra: [String: String]) -> [String: String] {
            var h = ["Content-Type": "application/json;charset=utf-8",
                     "Accept": "application/json",
                     "User-Agent": ApiConfig.ua,
                     "X-Nonce": UUID().uuidString,
                     "X-Client-Version": "3.4.35",
                     "X-Vehicle-Id": vin.uppercased(),
                     "vin": vin.uppercased()]
            for (k, v) in extra { h[k] = v }
            return h
        }
        func summarizeDynamic(_ r: ApiResult) -> String {
            let top = (r.json.map { $0.keys.sorted().joined(separator: ",") }
                       ?? "无JSON")
            var lines: [String] = []
            flatten(r.json, "", &lines)
            let keys = ["seat", "heat", "vent", "wind", "wheel",
                        "hvac", "comfort", "steer", "aircondition"]
            let hit = lines.filter { line in
                let l = line.lowercased()
                return keys.contains { l.contains($0) }
            }
            var out = "HTTP \(r.httpCode)；顶层键: \(String(top.prefix(400)))"
            if !r.ok { out += "；业务错误: \(r.errorMessage)" }
            out += hit.isEmpty
                ? "；无座椅/方向盘/空调相关字段"
                : "；相关字段: " + String(hit.joined(separator: " ").prefix(3000))
            return redact(out)
        }
        var dyn: [String] = []
        if securityCode.count != 6 {
            // Yard 2026-12-16：极狐现行账号没有安全码（都是短信验证码），
            // 安全码多半是旧北汽系 App 的东西。不输码也试一次
            // dynamic-infos，只为验证 ATS 例外后 TLS 通不通、服务端回
            // 什么：头形态照已实证的 X()（Authorization=mainToken +
            // token_type=user_token），不填 rcToken 头，只发这一次、
            // 失败不自动重试、不连发多种头猜测。
            dyn.append("未输安全码：用 mainToken 试一次 dynamic-infos"
                       + "（Authorization=mainToken，不填 rcToken 头），"
                       + "只测连接与服务端回什么")
            do {
                let r = try await request(
                    "https://hbt-app-rsa.bjev.com.cn/vctrl/v2/controls/dynamic-infos",
                    method: "POST", body: dynData,
                    headers: hbtHeaders(extra: [
                        "Authorization": mainToken,
                        "token_type": "user_token"]),
                    useSession: hbtSession)
                dyn.append("dynamic-infos(mainToken): "
                           + summarizeDynamic(r))
            } catch {
                let ns = error as NSError
                dyn.append("dynamic-infos(mainToken): 请求失败"
                           + "（\(ns.domain) \(ns.code)）："
                           + ((error as? ApiError)?.message
                              ?? error.localizedDescription)
                           + "；不自动重试")
            }
        } else {
            var rcToken = ""
            do {
                let checkBody = "{\"safeCode\":\"\(securityCode)\"}"
                let r = try await request(
                    "https://hbt-app-rsa.bjev.com.cn/vctrl/v2/security-code/check",
                    method: "POST", body: checkBody,
                    headers: hbtHeaders(extra: [
                        "Authorization": mainToken,
                        "token_type": "user_token"]),
                    useSession: hbtSession)
                rcToken = ["rcToken", "rc_token", "accessToken", "token"]
                    .map { anyText(deepFind(r.json, keys: [$0]))
                        .trimmingCharacters(in: .whitespaces) }
                    .first { $0.count > 8 && !$0.contains(" ") } ?? ""
                if r.ok, !rcToken.isEmpty {
                    dyn.append("安全码校验: HTTP \(r.httpCode) 成功，"
                               + "已换到 rcToken（\(rcToken.count) 字符，"
                               + "只放内存不落盘）")
                } else {
                    dyn.append("安全码校验: HTTP \(r.httpCode) "
                               + (r.ok ? "成功但响应里没找到 rcToken"
                                       : "失败（\(r.errorMessage)）")
                               + "；不自动重试，确认安全码无误再手动探一次，"
                               + "别连点防锁码")
                }
            } catch {
                let ns = error as NSError
                dyn.append("安全码校验: 请求失败（\(ns.domain) \(ns.code)）："
                           + ((error as? ApiError)?.message
                              ?? error.localizedDescription)
                           + "；不自动重试")
            }
            if !rcToken.isEmpty {
                do {
                    let r = try await request(
                        "https://hbt-app-rsa.bjev.com.cn/vctrl/v2/controls/dynamic-infos",
                        method: "POST", body: dynData,
                        headers: hbtHeaders(extra: ["rcToken": rcToken]),
                        useSession: hbtSession)
                    dyn.append("dynamic-infos(rcToken): "
                               + summarizeDynamic(r))
                } catch {
                    let ns = error as NSError
                    dyn.append("dynamic-infos(rcToken): 请求失败"
                               + "（\(ns.domain) \(ns.code)）："
                               + ((error as? ApiError)?.message
                                  ?? error.localizedDescription))
                }
                rcToken = ""
            }
        }
        let tlsEvents = hbtDelegate.eventsSnapshot()
        dyn.append("TLS诊断: " + (tlsEvents.isEmpty
            ? "无挑战记录（握手在挑战前就断了，多半是 TLS 版本/套件"
              + "不满足 iOS 要求；若已加 ATS 前向保密例外仍如此，"
              + "iOS 27 URLSession 无解）"
            : tlsEvents.joined(separator: "；")))
        sections.append("【dynamic-infos】\n" + dyn.joined(separator: "\n"))

        return sections.joined(separator: "\n\n")
    }

    // MARK: 车控 remoteOperate
    // 指令编码已逐项核对安卓版 4.4.0 smali（非猜测）：
    //   空调 CMD=2：开 C=1 P1=温度 / 关 C=2
    //   锁车 CMD=4：锁 C=2 / 解锁 C=1，P1=1
    //   寻车 CMD=5：C=1，P1=3（鸣笛+闪灯）
    //   车窗 CMD=6：开 C=1 / 关 C=2，P1=1
    // 以下 2026-12-15 拆官方极狐 3.4.37 未加固 SDK 映射表 +
    // 同系北京汽车 App 调用处交叉核实（非猜测）：
    //   座椅加热 CMD=7 / 通风 CMD=8：开 C=1 / 关 C=2，
    //     P2=座位选择（1主驾 2副驾 4左后 8右后），
    //     档位字段主驾P3/副驾P8/左后P9(加热)P10(通风)/右后P10，
    //     档位 1/2/3，关=4
    //   方向盘加热 CMD=17：开 C=1 P1=20 P2=档位1/2/3 / 关 C=2
    //   后备箱 CMD=20：开 C=1 / 关 C=2
    //   尾翼：只找到蓝牙码 0B01/0B02，远程 CMD 未找到，不接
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

    /// 指令下发串行化：SEQ 递增+下发必须原子完成，否则连点两个指令
    /// 可能 SEQ 撞车被服务端按重复丢弃（CR=257）。只串行「下发」这一步，
    /// 回执轮询并行跑，不互相等。
    actor DispatchGate {
        private var tail: Task<Void, Never>?
        func run<T>(_ work: @escaping () async throws -> T) async throws -> T {
            let prev = tail
            let task = Task { () throws -> T in
                await prev?.value
                return try await work()
            }
            tail = Task { _ = try? await task.value }
            return try await task.value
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
    static func operate(_ control: Control, vin: String, maxPollSeconds: Int = 30,
                        waitReceipt: Bool = true,
                        onStatus: @escaping (String) -> Void) async throws -> OperateResult {
        let token = Keychain.get("mainToken")
        guard !token.isEmpty else { throw ApiError("\(control.name)：还没登录（主 token 为空）") }
        guard !vin.isEmpty else { throw ApiError("\(control.name)：还没拿到 VIN，先刷新车况") }

        let rt = remoteToken()
        // 下发串行化（SEQ 在 gate 内取，保证递增顺序与下发顺序一致）
        try await dispatchGate.run {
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
            let res = try await mainPost("tdata-sync/public/tsp/remoteOperate", body: outer, token: token)
            guard res.ok else { throw ApiError("\(control.name)下发失败：\(res.errorMessage)") }
        }
        if !waitReceipt { return OperateResult(message: "\(control.name)已下发", confirmed: false) }

        // 回执快速轮询：先密后疏（0.25/0.35/0.5/0.7 秒，之后每 1 秒），
        // 车一回执立刻检出，不再固定等满 1 秒粒度。状态文案每秒才更新一次防 UI 抖动。
        var lastCR = ""
        let start = Date()
        var intervals: [Double] = [0.25, 0.35, 0.5, 0.7]
        var lastStatusSecond = -1
        while true {
            let elapsed = Date().timeIntervalSince(start)
            if elapsed >= Double(maxPollSeconds) { break }
            let r = try await mainGet("tdata-sync/public/tsp/getRemoteOperateResult",
                                      token: token, extra: ["remoteToken": rt])
            let body = deepFind(r.json, keys: ["body"]) as? [String: Any]
            let cr = anyText(body?["CR"]).trimmingCharacters(in: .whitespaces)
            lastCR = cr
            let sec = Int(elapsed)
            if sec != lastStatusSecond {
                lastStatusSecond = sec
                onStatus("\(control.name)：已发送，执行中（\(sec)秒）…")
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
            let wait = intervals.isEmpty ? 1.0 : intervals.removeFirst()
            try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
        return OperateResult(message: "\(control.name)已下发，\(maxPollSeconds) 秒内无终态回执（最后 CR=\(lastCR.isEmpty ? "空" : lastCR)），未确认生效，请看车上实际状态", confirmed: false)
    }
}
