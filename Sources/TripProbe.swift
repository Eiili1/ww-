import SwiftUI
import Foundation
import Security

// MARK: - 行程接口探针 v6（v1.5.72 临时版，只交付作者自测）
// 探针3 已证：TLS 通（ATS 键名改对+探针证书放行）、privacy/status 路径存在、
// 不强制客户端证书、mainToken 裸/Bearer 均 401 code100011、vehicleId null、
// aid 有值、grantedType=FULL。本版验证鉴权链：
// 0 零成本变体（补公共头+token_type）→ 1 apptoken（client_credentials）
// → 2 手机号+短信验证码换 ACCESS_TOKEN → 3 新 token 打 privacy/vehicles/base
// → 4 扫行程路径候选。
// TLS：探针专用 session，仅 hbt-app-rsa.bjev.com.cn 一台主机证书放行并明示，
// 正式版绝不默认放行，去留等作者拍板。验证码只用于本次请求、不落盘不回显；
// token/ID 只显长度+后3位；不写官方数据、不上传。

struct TripProbePage: View {
    @State private var lines: [String] = []
    @State private var running = false
    @State private var step = ""
    @State private var phone = Prefs.phone
    @State private var smsCode = ""
    @State private var appToken = ""
    @State private var needSms = false
    @State private var exchanging = false
    @State private var mgCode = ""
    @State private var showMg = false

    var body: some View {
        DetailPage(title: "行程接口探针") {
            VStack(alignment: .leading, spacing: 14) {
                Text("探针第6版。先点「运行探针」试 base64 令牌与 apptoken 蛇形变体；走到发验证码一步会多收一条短信，在下方输入验证码点「换令牌」。整屏截图发回即可。只显示长度、后几位和字段名，不显示完整令牌、手机号和位置。证书放行仅对网关一台主机、探针临时。")
                    .font(.system(size: 17)).foregroundColor(Theme.ink2)
                Button {
                    Task { await run() }
                } label: {
                    Text(running ? "探针运行中… \(step)" : "运行探针")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                }
                .disabled(running || exchanging)
                .liquidGlass(cornerRadius: 16, tint: Theme.mint.opacity(0.35), interactive: true)
                if needSms {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("手机号（预填登录账号，可改）").font(.system(size: 15)).foregroundColor(Theme.ink2)
                        TextField("手机号", text: $phone)
                            .keyboardType(.phonePad)
                            .font(.system(size: 19, design: .monospaced))
                            .padding(12).liquidGlass(cornerRadius: 12)
                        HStack(spacing: 10) {
                            Button { Task { await sendSms() } } label: {
                                Text("发验证码").font(.system(size: 18, weight: .semibold))
                                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                            }
                            .disabled(exchanging)
                            .liquidGlass(cornerRadius: 12, tint: Theme.mint.opacity(0.35), interactive: true)
                        }
                        TextField("短信验证码", text: $smsCode)
                            .keyboardType(.numberPad)
                            .font(.system(size: 19, design: .monospaced))
                            .padding(12).liquidGlass(cornerRadius: 12)
                        Button { Task { await exchange() } } label: {
                            Text(exchanging ? "换令牌中…" : "换令牌")
                                .font(.system(size: 18, weight: .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 13)
                        }
                        .disabled(exchanging || smsCode.count < 4)
                        .liquidGlass(cornerRadius: 12, tint: Theme.mint.opacity(0.35), interactive: true)
                    }
                }

                Button { showMg.toggle() } label: {
                    Text(showMg ? "收起 mg 重登字段核对" : "可选：mg 重登字段核对（多收一条验证码）")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .liquidGlass(cornerRadius: 12)
                if showMg {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("只列 mg 登录返回的字段名和令牌类字段长度，不保存新令牌。注意：重登可能让当前登录令牌失效，失效后需在软件里重新登录。不想冒这个险就别点。")
                            .font(.system(size: 15)).foregroundColor(Theme.ink2)
                        Button { Task { await mgSendCode() } } label: {
                            Text("发 mg 验证码").font(.system(size: 17, weight: .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                        }
                        .disabled(exchanging)
                        .liquidGlass(cornerRadius: 12, tint: Theme.mint.opacity(0.35), interactive: true)
                        TextField("mg 短信验证码", text: $mgCode)
                            .keyboardType(.numberPad)
                            .font(.system(size: 19, design: .monospaced))
                            .padding(12).liquidGlass(cornerRadius: 12)
                        Button { Task { await mgRelogin() } } label: {
                            Text("mg 重登只看字段").font(.system(size: 17, weight: .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                        }
                        .disabled(exchanging || mgCode.count < 4)
                        .liquidGlass(cornerRadius: 12, tint: Theme.mint.opacity(0.35), interactive: true)
                    }
                }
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

    // MARK: 主流程 0→1（2 在按钮里，3/4 在 finish 里）

    private func run() async {
        await MainActor.run { lines = []; running = true; needSms = false }
        defer { Task { @MainActor in running = false; step = "" } }

        let mainToken = Keychain.get("mainToken")
        let tspToken = Keychain.get("tspToken")
        await add("凭据 mainToken \(mainToken.isEmpty ? "无" : "长度 \(mainToken.count)")，tspToken \(tspToken.isEmpty ? "无" : "长度 \(tspToken.count)")，VIN 后4位 \(Prefs.vin.isEmpty ? "无" : String(Prefs.vin.suffix(4)))")
        guard !mainToken.isEmpty else { await add("没登录主账号，探针停在这里。"); return }

        // 默认车辆：取 aid 作 X-Vehicle-Id，顺带看授权字段
        await MainActor.run { step = "查默认车辆…" }
        var vehicleId = ""
        do {
            let r = try await ArcApi.defaultVehicle()
            let aid = anyText(findFirst(r.json, key: "aid"))
            let vid = anyText(findFirst(r.json, key: "vehicleId"))
            vehicleId = vid.isEmpty ? aid : vid
            await add("默认车辆 HTTP \(r.httpCode)，vehicleId \(vid.isEmpty ? "空" : "后3位 \(String(vid.suffix(3)))")，aid \(aid.isEmpty ? "空" : "长度 \(aid.count) 后3位 \(String(aid.suffix(3)))")，grantedType \(anyText(findFirst(r.json, key: "grantedType")))")
        } catch { await add("默认车辆失败：\(errText(error))") }
        guard !vehicleId.isEmpty else { await add("拿不到车辆 ID，后面跳过。探针结束，整屏截图发回。"); return }
        await MainActor.run { probeVehicleId = vehicleId }

        // mg 登录返回字段核对：已存字段里没有原始返回，只能提示（不重登）
        await add("mg 登录字段核对：原始登录返回未保存，无法回看有无独立 accessToken 被丢弃；如需核对要退出重登时记录，本版不重登。")

        // 0 base64 零成本变体（探针5 发码第三形态报 token not base64 encoded）
        await add("⓪ base64 令牌打 privacy/status（探针5 线索：网关要 base64 编码 token）")
        func b64(_ t: String) -> String { Data(t.utf8).base64EncodedString() }
        let variants: [(String, String, AuthStyle)] = [
            ("mainToken base64裸+token_type", b64(mainToken), .bareType),
            ("mainToken base64 Bearer+token_type", b64(mainToken), .bearerType),
            ("tspToken base64裸+token_type", b64(tspToken), .bareType),
            ("tspToken base64 Bearer+token_type", b64(tspToken), .bearerType),
        ]
        for (label, tok, style) in variants where !tok.isEmpty {
            await MainActor.run { step = "试 \(label)…" }
            let res = await gateway(method: "GET", path: "/vdas/v1/report/privacy/status",
                                    token: tok, style: style, vehicleId: vehicleId, body: nil)
            await add("[\(label)] \(res.summary)")
            if res.httpCode == 200 {
                await add("✔ 免交换通了：\(label) 可用，跳过 apptoken/短信，直接验车辆与行程。")
                await finish(token: tok, style: style, vehicleId: vehicleId)
                return
            }
        }

        // 1 apptoken 参数变体（探针4：clientId 数字+scopes，C3 invalid param、mg credential error）
        await add("① apptoken 蛇形/混合变体依次试（msg 全文显示）")
        let cid = ApiConfig.appKey
        let c3 = ApiConfig.ivcsSecretC3
        let scopes = "\"viam_va_nologin_management\",\"vcbs_push_send\",\"viam_auth_token\",\"viam_va_base_query\",\"viam_auth_social\""
        // (标签, body, contentType, basicAuth)
        // 探针5 证据：D 全蛇形 grant/secret 都读不到(len:0)；F 驼峰 grantType 读到(len:18)、
        // Basic 头里的 secret 读不到(len:0)。故服务端从 JSON 读驼峰 grantType，
        // secret 字段名/位置未定，试驼峰 grantType + 蛇形/其他 secret 字段名组合。
        let appVariants: [(String, String, String, Bool)] = [
            ("H grantType驼峰+client_secret蛇形+C3",
             "{\"grantType\":\"client_credentials\",\"clientId\":\"\(cid)\",\"client_secret\":\"\(c3)\"}",
             "application/json; charset=utf-8", false),
            ("I grantType驼峰+client_id/client_secret蛇形+C3",
             "{\"grantType\":\"client_credentials\",\"client_id\":\"\(cid)\",\"client_secret\":\"\(c3)\"}",
             "application/json; charset=utf-8", false),
            ("J grantType驼峰+secret字段+C3",
             "{\"grantType\":\"client_credentials\",\"clientId\":\"\(cid)\",\"secret\":\"\(c3)\"}",
             "application/json; charset=utf-8", false),
            ("K grantType驼峰+appSecret字段+C3",
             "{\"grantType\":\"client_credentials\",\"clientId\":\"\(cid)\",\"appSecret\":\"\(c3)\"}",
             "application/json; charset=utf-8", false),
            ("L grantType驼峰+client_secret蛇形+mg",
             "{\"grantType\":\"client_credentials\",\"clientId\":\"\(cid)\",\"client_secret\":\"\(ApiConfig.appSecret)\"}",
             "application/json; charset=utf-8", false),
            ("M grantType驼峰+clientId数字+client_secret蛇形+C3+scopes",
             "{\"grantType\":\"client_credentials\",\"clientId\":\(cid),\"client_secret\":\"\(c3)\",\"scopes\":[\(scopes)]}",
             "application/json; charset=utf-8", false),
        ]
        for (tag, body, ctype, basic) in appVariants {
            await MainActor.run { step = "试 apptoken \(tag)…" }
            let res = await gateway(method: "POST", path: "/viam/v1/auth/apptoken",
                                    token: "", style: .none, vehicleId: "", body: body,
                                    contentType: ctype, basicAuth: basic ? "\(cid):\(c3)" : nil)
            let tok = anyText(findFirst(res.json, keys: ["accessToken", "access_token", "token"]))
            await add("[\(tag)] \(res.summary)\(tok.isEmpty ? "" : "，app token 长度 \(tok.count)")")
            if res.httpCode == 200, !tok.isEmpty {
                await MainActor.run { appToken = tok }
                await add("✔ apptoken 通了（\(tag)）。下一步：下方确认手机号，点「发验证码」，收到短信输入后点「换令牌」。")
                await MainActor.run { needSms = true }
                return
            }
        }
        await add("apptoken 变体全没通。旧代码发码/登录设计为可无 app token 先行，下方仍可试发验证码走 viam 登录（无 token 形态）。")
        await MainActor.run { needSms = true }
    }

    // MARK: 2 发码 / 换令牌

    private func sendSms() async {
        await MainActor.run { exchanging = true }
        defer { Task { @MainActor in exchanging = false } }
        let p = await MainActor.run { phone.trimmingCharacters(in: .whitespaces) }
        guard p.count >= 11 else { await add("手机号不完整，先填手机号。"); return }
        let body = "{\"phone\":\"\(p)\",\"countryCode\":\"+86\",\"operType\":3}"
        let tries: [(String, String, AuthStyle)] = [
            ("/viam/v1/auth/session/verifycode", "", .none),
            ("/viam/v1/auth/verifycode", "", .none),
            ("/viam/v1/auth/verifycode", appToken, .bearer),
        ]
        for (path, tok, style) in tries {
            let res = await gateway(method: "POST", path: path, token: tok, style: style,
                                    vehicleId: "", body: body)
            await add("发码 \(path) [\(tok.isEmpty ? "无token" : "带app token")] \(res.summary)")
            if res.httpCode == 200 || res.httpCode == 204 {
                await add("✔ 验证码已发，去收短信，输入后点「换令牌」。")
                return
            }
        }
        await add("发码三种形态都没成功，整屏截图发回。")
    }

    private func exchange() async {
        await MainActor.run { exchanging = true }
        defer { Task { @MainActor in exchanging = false } }
        let (p, code) = await MainActor.run {
            (phone.trimmingCharacters(in: .whitespaces),
             smsCode.trimmingCharacters(in: .whitespaces))
        }
        guard p.count >= 11, code.count >= 4 else { await add("手机号或验证码不完整。"); return }
        let deviceId = Prefs.deviceId
        let body = "{\"method\":\"verifycode\",\"device\":{\"id\":\"\(deviceId)\",\"model\":\"iPhone\",\"type\":1},\"verifyCodeCredential\":{\"phone\":\"\(p)\",\"code\":\"\(code)\"}}"
        await MainActor.run { smsCode = "" } // 验证码不回显、不留存
        var res = await gateway(method: "POST", path: "/viam/v1/auth/login",
                                token: "", style: .none, vehicleId: "", body: body)
        await add("② 登录换令牌[无token] \(res.summary)")
        if res.httpCode != 200, !appToken.isEmpty {
            res = await gateway(method: "POST", path: "/viam/v1/auth/login",
                                token: appToken, style: .bearer, vehicleId: "", body: body)
            await add("② 登录换令牌[app token] \(res.summary)")
        }
        if let j = res.json {
            await add("登录返回字段名：\(allKeys(j).joined(separator: ", "))")
        }
        let tok = anyText(findFirst(res.json, keys: ["accessToken", "ACCESS_TOKEN", "access_token", "token"]))
        let refresh = anyText(findFirst(res.json, keys: ["refreshToken", "refresh_token"]))
        let expires = anyText(findFirst(res.json, keys: ["expiresIn", "expires_in", "expireTime", "expiresAt"]))
        guard res.httpCode == 200, !tok.isEmpty else {
            await add("没换到 ACCESS_TOKEN，整屏截图发回。")
            return
        }
        await add("✔ ACCESS_TOKEN 长度 \(tok.count)，refreshToken \(refresh.isEmpty ? "无" : "长度 \(refresh.count)")，有效期字段 \(expires.isEmpty ? "无" : expires)")
        await MainActor.run { needSms = false }
        let vid = await MainActor.run { probeVehicleId }
        // ③ 先试 Bearer+token_type，不通再裸
        await finish(token: tok, style: .bearerType, vehicleId: vid, fallbackStyle: .bare)
    }

    @State private var probeVehicleId = ""


    // MARK: mg 重登字段核对（可选，只列字段名，不保存新令牌）

    private func mgSendCode() async {
        await MainActor.run { exchanging = true }
        defer { Task { @MainActor in exchanging = false } }
        let p = await MainActor.run { phone.trimmingCharacters(in: .whitespaces) }
        guard p.count >= 11 else { await add("手机号不完整（在上方短信区填）。"); return }
        do {
            let r = try await ArcApi.sendCode(phone: p, captchaTicket: "")
            await add("mg 发码 HTTP \(r.httpCode)，code \(r.json?["code"].map { "\($0)" } ?? "无")，msg「\(String((r.json?["msg"] as? String ?? r.json?["message"] as? String ?? "").prefix(80)))」")
        } catch { await add("mg 发码失败：\(errText(error))") }
    }

    private func mgRelogin() async {
        await MainActor.run { exchanging = true }
        defer { Task { @MainActor in exchanging = false } }
        let (p, code) = await MainActor.run {
            (phone.trimmingCharacters(in: .whitespaces),
             mgCode.trimmingCharacters(in: .whitespaces))
        }
        guard p.count >= 11, code.count >= 4 else { await add("手机号或 mg 验证码不完整。"); return }
        await MainActor.run { mgCode = "" }
        do {
            let r = try await ArcApi.login(phone: p, code: code)
            await add("mg 重登 HTTP \(r.httpCode)，code \(r.json?["code"].map { "\($0)" } ?? "无")")
            if let j = r.json {
                await add("mg 登录返回字段名：\(allKeys(j).joined(separator: ", "))")
                for k in ["token", "mainToken", "accessToken", "access_token", "refreshToken"] {
                    let v = anyText(findFirst(j, key: k))
                    if !v.isEmpty { await add("  字段 \(k) 长度 \(v.count)") }
                }
            }
            await add("新令牌未保存。若当前登录失效，退出软件重新登录即可。整屏截图发回。")
        } catch { await add("mg 重登失败：\(errText(error))") }
    }

    // MARK: 3/4 鉴权后验车辆与行程路径

    private func finish(token: String, style: AuthStyle, vehicleId: String,
                        fallbackStyle: AuthStyle? = nil) async {
        await add("③ 新 token 打 privacy / vehicles / base")
        var usedStyle = style
        var priv = await gateway(method: "GET", path: "/vdas/v1/report/privacy/status",
                                 token: token, style: style, vehicleId: vehicleId, body: nil)
        await add("[privacy \(style.label)] \(priv.summary)\(fieldSuffix(priv))")
        if priv.httpCode != 200, let fb = fallbackStyle {
            priv = await gateway(method: "GET", path: "/vdas/v1/report/privacy/status",
                                 token: token, style: fb, vehicleId: vehicleId, body: nil)
            await add("[privacy \(fb.label)] \(priv.summary)\(fieldSuffix(priv))")
            if priv.httpCode == 200 { usedStyle = fb }
        }
        var realVid = vehicleId
        let veh = await gateway(method: "GET", path: "/vcam/v1/accounts/vehicles",
                                token: token, style: usedStyle, vehicleId: vehicleId, body: nil)
        await add("[vehicles] \(veh.summary)")
        if let list = findArray(veh.json) {
            await add("车辆条数 \(list.count)")
            for item in list.prefix(3) {
                let role = anyText(findFirst(item, key: "accountRole"))
                let vid = anyText(findFirst(item, keys: ["vehicleId", "id"]))
                await add("  accountRole \(role.isEmpty ? "无" : role)，vehicleId \(vid.isEmpty ? "无" : "后3位 \(String(vid.suffix(3)))")")
                if !vid.isEmpty { realVid = vid }
            }
        } else if let keys = veh.fieldKeys, !keys.isEmpty {
            await add("[vehicles] 字段名：\(keys.joined(separator: ", "))")
        }
        let base = await gateway(method: "GET", path: "/vcam/v1/accounts/base",
                                 token: token, style: usedStyle, vehicleId: realVid, body: nil)
        await add("[base] \(base.summary)\(fieldSuffix(base))")

        guard priv.httpCode == 200 || veh.httpCode == 200 || base.httpCode == 200 else {
            await add("③ 三个接口都没通，行程路径先不扫。探针结束，整屏截图发回。")
            return
        }
        // ④ 扫行程路径候选（只读 GET，两种日期格式）
        await add("④ 扫行程路径候选（X-Vehicle-Id 后3位 \(String(realVid.suffix(3)))）")
        let f1 = DateFormatter(); f1.dateFormat = "yyyy-MM-dd"
        let f2 = DateFormatter(); f2.dateFormat = "yyyyMMdd"
        let d1 = f1.string(from: Date()), d2 = f2.string(from: Date())
        let paths = [
            "/vdas/v1/report/day?dayDate=\(d1)",
            "/vdas/v1/report/daily?dayDate=\(d1)",
            "/vdas/v1/report/trips/day?dayDate=\(d1)",
            "/vdas/v1/report/list?dayDate=\(d1)",
            "/vdas/v1/report/travel/list?dayDate=\(d1)",
            "/vdas/v1/report/summary/day?dayDate=\(d1)",
            "/vdas/v1/report/day?dayDate=\(d2)",
            "/vdas/v1/report/trips?dayDate=\(d2)",
        ]
        var hit = false
        for path in paths {
            let res = await gateway(method: "GET", path: path, token: token,
                                    style: usedStyle, vehicleId: realVid, body: nil)
            await add("\(path) → \(res.summary)")
            if res.httpCode == 200 {
                hit = true
                if let n = res.itemCount { await add("  行程条数 \(n)") }
                if let keys = res.fieldKeys, !keys.isEmpty {
                    await add("  首条/数据字段名：\(keys.joined(separator: ", "))")
                }
            }
        }
        await add(hit ? "✔ 有行程路径命中，整屏截图发回。" : "行程候选路径都没命中（404 只代表路径不对），整屏截图发回。")
        await add("探针结束，整屏截图发回。")
    }

    private func fieldSuffix(_ r: GwResult) -> String {
        guard let keys = r.fieldKeys, !keys.isEmpty else { return "" }
        return "，字段名：\(keys.joined(separator: ", "))"
    }

    private func appTokenBody(secret: String) -> String {
        let scopes = "\"viam_va_nologin_management\",\"vcbs_push_send\",\"viam_auth_token\",\"viam_va_base_query\",\"viam_auth_social\""
        return "{\"grantType\":\"client_credentials\",\"clientId\":\(ApiConfig.appKey),\"clientSecret\":\"\(secret)\",\"scopes\":[\(scopes)]}"
    }

    // MARK: 网关请求

    enum AuthStyle {
        case none, bare, bearer, bareType, bearerType
        var label: String {
            switch self {
            case .none: return "无token"
            case .bare: return "裸"
            case .bearer: return "Bearer"
            case .bareType: return "裸+token_type"
            case .bearerType: return "Bearer+token_type"
            }
        }
    }

    private struct GwResult {
        var summary: String
        var httpCode: Int = -1
        var json: [String: Any]?
        var itemCount: Int?
        var fieldKeys: [String]?
    }

    private func gateway(method: String, path: String, token: String, style: AuthStyle,
                         vehicleId: String, body: String?,
                         contentType: String = "application/json; charset=utf-8",
                         basicAuth: String? = nil) async -> GwResult {
        guard let url = URL(string: "https://hbt-app-rsa.bjev.com.cn" + path) else {
            return GwResult(summary: "地址非法")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 15
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        if let ba = basicAuth { req.setValue("Basic " + Data(ba.utf8).base64EncodedString(), forHTTPHeaderField: "Authorization") }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(UUID().uuidString, forHTTPHeaderField: "X-Nonce")
        req.setValue("3.4.36", forHTTPHeaderField: "X-Client-Version")
        req.setValue(ApiConfig.ua, forHTTPHeaderField: "User-Agent")
        switch style {
        case .none: break
        case .bare: req.setValue(token, forHTTPHeaderField: "Authorization")
        case .bearer: req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        case .bareType:
            req.setValue(token, forHTTPHeaderField: "Authorization")
            req.setValue("user_token", forHTTPHeaderField: "token_type")
        case .bearerType:
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            req.setValue("user_token", forHTTPHeaderField: "token_type")
        }
        if !vehicleId.isEmpty { req.setValue(vehicleId, forHTTPHeaderField: "X-Vehicle-Id") }
        if let b = body { req.httpBody = Data(b.utf8) }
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
                        s += "，msg「\(String(m.prefix(120)))」"; break
                    }
                }
            } else {
                s += "，返回非 JSON（\(data.count) 字节）"
            }
            var count: Int?
            var keys: [String]?
            if let list = findArray(json) {
                count = list.count
                if let first = list.first as? [String: Any] { keys = first.keys.sorted() }
            } else if let d = json?["data"] as? [String: Any] {
                keys = d.keys.sorted()
            }
            return GwResult(summary: s, httpCode: http, json: json,
                            itemCount: count, fieldKeys: keys)
        } catch let e as URLError {
            let tls = [-1200, -1201, -1202, -1203, -1204, -1205, -1206].contains(e.code.rawValue)
            let diag = ProbeTLSDelegate.shared.diagLines().last ?? ""
            return GwResult(summary: (tls ? "TLS 连不上（错误码 \(e.code.rawValue)）"
                                          : "网络失败（错误码 \(e.code.rawValue)）")
                            + (diag.isEmpty ? "" : "；\(String(diag.prefix(80)))"))
        } catch {
            return GwResult(summary: "失败：\(errText(error))")
        }
    }

    // MARK: JSON 工具（只取字段名/长度/后3位）

    private func findFirst(_ obj: Any?, key: String) -> Any? { findFirst(obj, keys: [key]) }

    private func findFirst(_ obj: Any?, keys: [String]) -> Any? {
        guard let obj else { return nil }
        if let dict = obj as? [String: Any] {
            for k in keys {
                if let v = dict[k], !(v is NSNull) { return v }
            }
            for v in dict.values {
                if let r = findFirst(v, keys: keys) { return r }
            }
        } else if let arr = obj as? [Any] {
            for v in arr {
                if let r = findFirst(v, keys: keys) { return r }
            }
        }
        return nil
    }

    private func allKeys(_ obj: Any?, depth: Int = 0) -> [String] {
        guard depth < 3 else { return [] }
        var out = Set<String>()
        if let dict = obj as? [String: Any] {
            for (k, v) in dict {
                out.insert(k)
                out.formUnion(allKeys(v, depth: depth + 1))
            }
        } else if let arr = obj as? [Any], let first = arr.first {
            out.formUnion(allKeys(first, depth: depth + 1))
        }
        return out.sorted()
    }

    private func findArray(_ json: [String: Any]?) -> [Any]? {
        guard let j = json else { return nil }
        if let d = j["data"] as? [Any] { return d }
        if let d = j["data"] as? [String: Any] {
            for k in ["list", "vehicles", "records", "trips", "items"] {
                if let a = d[k] as? [Any] { return a }
            }
        }
        for k in ["list", "vehicles", "records", "trips", "items"] {
            if let a = j[k] as? [Any] { return a }
        }
        return nil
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
