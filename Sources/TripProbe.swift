import SwiftUI
import Foundation
import Security

// MARK: - 行程接口探针 v3（v1.5.69 临时版，只交付作者自测）
// v1.5.67 实测：getDefaultVehicle 字段清单里有 vehicleId，但旧查找逻辑
// （deepFind 跳过 null/空字符串）报「没找到」——键在、值大概率为空。
// 本版逐个候选字段显示类型/空非空/长度/后3位，vehicleId 非空就直接用，
// 为空则拿 aid 兜底试；跳过 /vcam 车辆列表，直接打 VDAS。
// TLS：探针专用 session + delegate，仅 hbt-app-rsa.bjev.com.cn 一台主机
// 自定义信任处理并把诊断显示在屏幕上；其他域名系统默认校验。
// 这是探针临时手段，正式版绝不默认放行证书，去留等作者拍板。
// 只读 GET，不写官方数据，不落盘，不上传；完整 token/VIN/vehicleId/地点永不显示。

struct TripProbePage: View {
    @State private var lines: [String] = []
    @State private var running = false
    @State private var step = ""

    var body: some View {
        DetailPage(title: "行程接口探针") {
            VStack(alignment: .leading, spacing: 14) {
                Text("探针第3版。点一次跑完，整屏截图发回即可。只显示长度、后几位和字段名，不显示完整令牌和位置。")
                    .font(.system(size: 17)).foregroundColor(Theme.ink2)
                Button {
                    Task { await run() }
                } label: {
                    Text(running ? "探针运行中… \(step)" : "运行探针")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                }
                .disabled(running)
                .liquidGlass(cornerRadius: 16, tint: Theme.mint.opacity(0.35), interactive: true)
                if !lines.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 19, weight: .medium, design: .monospaced))
                                .foregroundColor(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .liquidGlass(cornerRadius: 16)
                }
            }
        }
    }

    @MainActor
    private func add(_ s: String) { lines.append(s) }

    private func run() async {
        await MainActor.run { lines = []; running = true }
        defer { Task { @MainActor in running = false; step = "" } }

        let mainToken = Keychain.get("mainToken")
        let tspToken = Keychain.get("tspToken")
        let vin = Prefs.vin
        await add("① 凭据")
        await add("mainToken：\(mainToken.isEmpty ? "无" : "有，长度 \(mainToken.count)")")
        await add("tspToken：\(tspToken.isEmpty ? "无" : "有，长度 \(tspToken.count)")")
        await add("VIN 后4位：\(vin.isEmpty ? "无" : String(vin.suffix(4)))")
        guard !mainToken.isEmpty else {
            await add("没登录主账号，探针停在这里。")
            return
        }

        // ② getDefaultVehicle：逐个候选字段看类型/空非空
        await MainActor.run { step = "查默认车辆字段…" }
        await add("② getDefaultVehicle 候选字段")
        var vehicleId = ""
        var vehicleIdSource = ""
        do {
            let r = try await ArcApi.defaultVehicle()
            await add("HTTP \(r.httpCode)，业务 code \(codeText(r))")
            let candidates = ["vehicleId", "aid", "grantedType", "rightType",
                              "controlRights", "authExpired", "authenticationType",
                              "defaultVehicle", "status"]
            var found: [String: String] = [:]
            for key in candidates {
                let hits = findAll(r.json, key: key)
                if hits.isEmpty {
                    await add("\(key)：无此键")
                } else {
                    for (path, v) in hits {
                        await add("\(key) @\(path)：\(describe(v))")
                        let s = anyText(v)
                        if found[key] == nil, !s.isEmpty { found[key] = s }
                    }
                }
            }
            if let vid = found["vehicleId"], !vid.isEmpty {
                vehicleId = vid; vehicleIdSource = "vehicleId"
            } else if let aid = found["aid"], !aid.isEmpty {
                vehicleId = aid; vehicleIdSource = "aid（vehicleId 为空，兜底试）"
            }
            if vehicleId.isEmpty {
                await add("vehicleId 与 aid 都为空/无值，后面跳过。")
                await add("探针结束，整屏截图发回。")
                return
            }
            await add("用 \(vehicleIdSource) 作 X-Vehicle-Id，后3位 \(String(vehicleId.suffix(3)))，长度 \(vehicleId.count)")
        } catch {
            await add("失败：\(errText(error))")
            await add("探针结束，整屏截图发回。")
            return
        }

        // ③ VDAS 隐私开关：裸 token 与 Bearer 各一次
        await add("③ /vdas/v1/report/privacy/status")
        var authUsed = ""
        for (label, auth) in [("裸token", mainToken), ("Bearer", "Bearer " + mainToken)] {
            await MainActor.run { step = "试隐私开关（\(label)）…" }
            let res = await gatewayGet(path: "/vdas/v1/report/privacy/status",
                                       auth: auth, vehicleId: vehicleId)
            await add("[\(label)] \(res.summary)")
            for d in res.diag { await add("  \(d)") }
            if let keys = res.fieldKeys, !keys.isEmpty {
                await add("[\(label)] 字段名：\(keys.joined(separator: ", "))")
            }
            if authUsed.isEmpty, res.httpCode > 0 { authUsed = auth }
        }

        // ④ 当日行程（路径为转发文本猜测形态，未核实；404 只代表路径不对）
        await MainActor.run { step = "试当日行程…" }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        let today = fmt.string(from: Date())
        await add("④ 当日行程（路径未定，试探形态）")
        let trip = await gatewayGet(
            path: "/vdas/v1/report/trips?dayDate=\(today)",
            auth: authUsed.isEmpty ? mainToken : authUsed, vehicleId: vehicleId)
        await add(trip.summary)
        for d in trip.diag { await add("  \(d)") }
        if let n = trip.itemCount { await add("行程条数：\(n)") }
        if let keys = trip.fieldKeys, !keys.isEmpty {
            await add("首条字段名：\(keys.joined(separator: ", "))")
        }
        // ⑤ http 明文连通性（探针临时，不带任何令牌/车辆ID，只看网关是否应答）
        await MainActor.run { step = "试 http 明文连通性…" }
        await add("⑤ http 明文连通性（不带令牌，只测应答）")
        if let url = URL(string: "http://hbt-app-rsa.bjev.com.cn/vdas/v1/report/privacy/status") {
            var req = URLRequest(url: url); req.timeoutInterval = 10
            do {
                let (data, resp) = try await ProbeSession.shared.data(for: req)
                await add("http 应答 HTTP \((resp as? HTTPURLResponse)?.statusCode ?? -1)，\(data.count) 字节")
            } catch let e as URLError {
                await add("http 也失败，错误码 \(e.code.rawValue)")
            } catch { await add("http 失败：\(errText(error))") }
        }
        await add("探针结束，整屏截图发回。")
    }

    // MARK: 字段查找（保留空值，与旧 deepFind 不同）

    /// 递归找某键的全部出现位置（含 null/空字符串），返回 (路径, 值)
    private func findAll(_ obj: Any?, key: String, path: String = "$") -> [(String, Any)] {
        var out: [(String, Any)] = []
        if let dict = obj as? [String: Any] {
            for (k, v) in dict {
                if k == key { out.append((path + "." + k, v)) }
                out += findAll(v, key: key, path: path + "." + k)
            }
        } else if let arr = obj as? [Any] {
            for (i, v) in arr.enumerated() {
                out += findAll(v, key: key, path: "\(path)[\(i)]")
            }
        }
        return out
    }

    /// 值描述：类型 + 空/非空 + 长度 + 后3位（短枚举值原样显示）
    private func describe(_ v: Any) -> String {
        if v is NSNull { return "null（空）" }
        if let s = v as? String {
            if s.isEmpty { return "字符串，空" }
            if s.allSatisfy({ $0.isNumber }) { return "数字字符串，长度 \(s.count)，后3位 \(String(s.suffix(3)))" }
            if s.count <= 12 { return "字符串「\(s)」" }
            return "字符串，长度 \(s.count)，后3位 \(String(s.suffix(3)))"
        }
        if let n = v as? NSNumber {
            // JSON true/false 也桥接成 NSNumber，用 objCType 区分
            if String(cString: n.objCType) == "c" { return "布尔 \(n.boolValue)" }
            let s = n.stringValue
            if s.count <= 3 { return "数字 \(s)" }
            return "数字，长度 \(s.count)，后3位 \(String(s.suffix(3)))"
        }
        if let d = v as? [String: Any] { return "对象，键：\(d.keys.sorted().joined(separator: ", "))" }
        if let a = v as? [Any] { return "数组，\(a.count) 项" }
        return "其他类型 \(type(of: v))"
    }

    // MARK: 华为网关只读 GET（探针专用 session）

    private struct GwResult {
        var summary: String
        var httpCode: Int = -1
        var itemCount: Int?
        var fieldKeys: [String]?
        var diag: [String] = []
    }

    private func gatewayGet(path: String, auth: String, vehicleId: String) async -> GwResult {
        let urlStr = "https://hbt-app-rsa.bjev.com.cn" + path
        guard let url = URL(string: urlStr) else { return GwResult(summary: "地址非法") }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(vehicleId, forHTTPHeaderField: "X-Vehicle-Id")
        ProbeTLSDelegate.shared.resetDiag()
        do {
            let (data, resp) = try await ProbeSession.shared.data(for: req)
            let http = (resp as? HTTPURLResponse)?.statusCode ?? -1
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            var s = "HTTP \(http)"
            if let j = json {
                if let c = j["code"] { s += "，code \(c)" }
                for k in ["msg", "message"] {
                    if let m = j[k] as? String, !m.isEmpty {
                        s += "，msg「\(String(m.prefix(30)))」"; break
                    }
                }
            } else {
                s += "，返回非 JSON（\(data.count) 字节）"
            }
            var count: Int?
            var keys: [String]?
            if let list = findArray(json) {
                count = list.count
                s += "，条数 \(list.count)"
                if let first = list.first as? [String: Any] { keys = first.keys.sorted() }
            } else if let d = json?["data"] as? [String: Any] {
                keys = d.keys.sorted()
                if let st = d["status"] { s += "，data.status \(st)" }
                if let en = d["enabled"] { s += "，data.enabled \(en)" }
            }
            return GwResult(summary: s, httpCode: http, itemCount: count,
                            fieldKeys: keys, diag: ProbeTLSDelegate.shared.diagLines())
        } catch let e as URLError {
            let tls = [-1200, -1201, -1202, -1203, -1204, -1205, -1206].contains(e.code.rawValue)
            return GwResult(summary: tls
                ? "TLS 连不上（错误码 \(e.code.rawValue)）"
                : "网络失败（错误码 \(e.code.rawValue)）",
                diag: ProbeTLSDelegate.shared.diagLines())
        } catch {
            return GwResult(summary: "失败：\(errText(error))",
                            diag: ProbeTLSDelegate.shared.diagLines())
        }
    }

    private func findArray(_ json: [String: Any]?) -> [Any]? {
        guard let j = json else { return nil }
        if let d = j["data"] as? [Any] { return d }
        if let d = j["data"] as? [String: Any] {
            for k in ["list", "vehicles", "records", "trips", "items"] {
                if let a = d[k] as? [Any] { return a }
            }
        }
        return nil
    }

    private func codeText(_ r: ApiResult) -> String {
        if let c = r.json?["code"] { return "\(c)" }
        return "无"
    }

    private func errText(_ e: Error) -> String {
        if let u = e as? URLError { return "网络错误码 \(u.code.rawValue)" }
        return String(e.localizedDescription.prefix(60))
    }
}

// MARK: - 探针专用 TLS 处理（仅 hbt-app-rsa.bjev.com.cn）
// 正式版绝不默认放行证书；本 delegate 只服务探针页，其他域名系统默认校验。

final class ProbeTLSDelegate: NSObject, URLSessionDelegate {
    static let shared = ProbeTLSDelegate()
    private let lock = NSLock()
    private var diag: [String] = []

    func resetDiag() {
        lock.lock(); diag = []; lock.unlock()
    }

    func diagLines() -> [String] {
        lock.lock(); defer { lock.unlock() }
        return diag
    }

    private func log(_ s: String) {
        lock.lock(); diag.append(s); lock.unlock()
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        log("TLS诊断：收到认证挑战 \(space.authenticationMethod) @\(space.host)")
        guard space.host == "hbt-app-rsa.bjev.com.cn" else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        switch space.authenticationMethod {
        case NSURLAuthenticationMethodServerTrust:
            guard let trust = space.serverTrust else {
                log("TLS诊断：serverTrust 为空")
                completionHandler(.performDefaultHandling, nil)
                return
            }
            var error: CFError?
            let ok = SecTrustEvaluateWithError(trust, &error)
            let certCount = SecTrustGetCertificateCount(trust)
            var leaf = ""
            if let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
               let first = chain.first,
               let summary = SecCertificateCopySubjectSummary(first) as String? {
                leaf = summary
            }
            if ok {
                log("TLS诊断：证书校验通过，证书链 \(certCount) 张，叶证书「\(leaf)」")
            } else {
                let reason = error.map { String(describing: $0) } ?? "未知"
                log("TLS诊断：证书校验未通过、探针放行，链 \(certCount) 张，叶证书「\(leaf)」，原因 \(String(reason.prefix(120)))")
            }
            completionHandler(.useCredential, URLCredential(trust: trust))
        case NSURLAuthenticationMethodClientCertificate:
            // 网关要求客户端证书（mTLS）：探针没有官方内置证书，如实记录不冒充
            log("TLS诊断：网关要求客户端证书（mTLS），探针无官方内置证书，无法继续")
            completionHandler(.performDefaultHandling, nil)
        default:
            log("TLS诊断：其他认证方式 \(space.authenticationMethod)")
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

enum ProbeSession {
    static let shared: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 30
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.tlsMinimumSupportedProtocolVersion = .TLSv10
        return URLSession(configuration: cfg, delegate: ProbeTLSDelegate.shared, delegateQueue: nil)
    }()
}
