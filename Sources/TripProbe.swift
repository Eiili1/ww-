import SwiftUI
import Foundation

// MARK: - 行程接口探针（v1.5.67 临时版，只交付作者自测）
// 目的：验证被授权账号的 mainToken 能不能过华为网关拿到数字 vehicleId、
// 能不能读 VDAS 行程。只读 GET，不写官方数据，不落盘，不上传。
// 屏幕上只显示有无/长度/后几位/字段名，完整 token/VIN/vehicleId/地点永不显示，截图可直接发。

struct TripProbePage: View {
    @State private var lines: [String] = []
    @State private var running = false
    @State private var step = ""

    var body: some View {
        DetailPage(title: "行程接口探针") {
            VStack(alignment: .leading, spacing: 14) {
                Text("点一次跑完，整屏截图发回即可。只显示长度、后几位和字段名，不显示完整令牌和位置。")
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

        // ② getDefaultVehicle 字段名
        await MainActor.run { step = "查默认车辆字段…" }
        await add("② getDefaultVehicle 字段")
        do {
            let r = try await ArcApi.defaultVehicle()
            await add("HTTP \(r.httpCode)，业务 code \(codeText(r))")
            let keys = allKeys(r.json)
            await add("字段名（\(keys.count)）：\(keys.joined(separator: ", "))")
            if let vid = deepFind(r.json, keys: ["vehicleId", "vehicle_id", "carId", "id"]) {
                let s = anyText(vid)
                await add("疑似 vehicleId 字段：后3位 \(String(s.suffix(3)))，长度 \(s.count)")
            } else {
                await add("没找到 vehicleId 类字段")
            }
        } catch {
            await add("失败：\(errText(error))")
        }

        // ③ vcam 车辆列表，裸 token 与 Bearer 各一次
        await add("③ /vcam/v1/accounts/vehicles")
        var vehicleId = ""
        var authUsed = ""
        for (label, auth) in [("裸token", mainToken), ("Bearer", "Bearer " + mainToken)] {
            await MainActor.run { step = "试车辆列表（\(label)）…" }
            let res = await gatewayGet(path: "/vcam/v1/accounts/vehicles", auth: auth, vehicleId: nil)
            await add("[\(label)] \(res.summary)")
            if vehicleId.isEmpty, let vid = res.vehicleId, !vid.isEmpty {
                vehicleId = vid; authUsed = auth
                await add("[\(label)] 拿到 vehicleId，后3位 \(String(vid.suffix(3)))")
            }
        }
        guard !vehicleId.isEmpty else {
            await add("没拿到 vehicleId，后面两步跳过。结论看③的 HTTP 码和 code。")
            await add("探针结束，整屏截图发回。")
            return
        }

        // ④ VDAS 隐私开关 + 当日行程（路径为转发文本形态，未核实）
        await MainActor.run { step = "试行程隐私开关…" }
        await add("④ /vdas/v1/report/privacy/status")
        let priv = await gatewayGet(path: "/vdas/v1/report/privacy/status", auth: authUsed, vehicleId: vehicleId)
        await add(priv.summary)
        if let keys = priv.fieldKeys, !keys.isEmpty {
            await add("字段名：\(keys.joined(separator: ", "))")
        }

        await MainActor.run { step = "试当日行程…" }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        let today = fmt.string(from: Date())
        await add("⑤ 当日行程（路径未定，试探形态）")
        let trip = await gatewayGet(
            path: "/vdas/v1/report/trips?dayDate=\(today)",
            auth: authUsed, vehicleId: vehicleId)
        await add(trip.summary)
        if let n = trip.itemCount { await add("行程条数：\(n)") }
        if let keys = trip.fieldKeys, !keys.isEmpty {
            await add("首条字段名：\(keys.joined(separator: ", "))")
        }
        await add("探针结束，整屏截图发回。")
    }

    // MARK: 工具

    private struct GwResult {
        var summary: String
        var vehicleId: String?
        var itemCount: Int?
        var fieldKeys: [String]?
    }

    /// 华为网关只读 GET。TLS 失败单独报错误码，区分连不上与被拒。
    private func gatewayGet(path: String, auth: String, vehicleId: String?) async -> GwResult {
        let urlStr = "https://hbt-app-rsa.bjev.com.cn" + path
        guard let url = URL(string: urlStr) else { return GwResult(summary: "地址非法") }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let vid = vehicleId { req.setValue(vid, forHTTPHeaderField: "X-Vehicle-Id") }
        do {
            let (data, resp) = try await ArcApi.session.data(for: req)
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
            // 车辆列表解析：data 数组或 data.list/vehicles
            var vid: String?
            var count: Int?
            var keys: [String]?
            let list = findArray(json)
            if let list {
                count = list.count
                s += "，条数 \(list.count)"
                if let first = list.first as? [String: Any] {
                    keys = first.keys.sorted()
                    if let role = first["accountRole"] { s += "，accountRole \(role)" }
                    for k in ["vehicleId", "vehicle_id", "carId", "id"] {
                        if let v = first[k] { vid = anyText(v); break }
                    }
                }
            } else if let d = json?["data"] as? [String: Any] {
                keys = d.keys.sorted()
            }
            return GwResult(summary: s, vehicleId: vid, itemCount: count, fieldKeys: keys)
        } catch let e as URLError {
            let tls = [-1200, -1201, -1202, -1203, -1204, -1205, -1206].contains(e.code.rawValue)
            return GwResult(summary: tls
                ? "TLS 连不上（错误码 \(e.code.rawValue)），网关证书/协议问题，不是被拒"
                : "网络失败（错误码 \(e.code.rawValue)）")
        } catch {
            return GwResult(summary: "失败：\(errText(error))")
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

    private func allKeys(_ obj: Any?) -> [String] {
        var out = Set<String>()
        func walk(_ o: Any?) {
            if let d = o as? [String: Any] {
                for (k, v) in d { out.insert(k); walk(v) }
            } else if let a = o as? [Any] {
                for v in a { walk(v) }
            }
        }
        walk(obj)
        return out.sorted()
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
