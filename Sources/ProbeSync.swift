import Foundation
import SwiftUI
import AVFoundation
import UIKit

/// 车机探针扫码同步（原型）：车机端 W车机探针常驻记 GPS 点，
/// 手机连车机热点、扫车机屏幕二维码后，通过局域网 HTTP 把点
/// 拉回手机，导入现有行程库（GPSTripStore，与手机 GPS 行程
/// 同一存储、同一列表）。轨迹只存手机本地、不同步云端；
/// 手机后台 GPS 记录不受影响，可继续用。
///
/// 协议（与车机探针 Android 端约定）：
/// - 二维码 JSON：{"v":1,"type":"wcar-probe",
///   "url":"http://<局域网IP>:8899","token":"...","name":"W车机探针"}
/// - GET {url}/api/v1/health?token=TOKEN
///   → {"ok":true,"version":"0.1.1","points":N,
///      "oldest":ms或null,"latest":ms或null}
/// - GET {url}/api/v1/points?token=TOKEN&since=ms&until=ms
///   → {"ok":true,"points":[{"ts":ms,"lat":..,"lon":..,"acc":..,
///      "speed":m/s或null,"bearing":..或null,"soc":null,
///      "carSpeedKmh":null}]}
/// - token 错误返回 401。
///
/// 坐标系：探针点是原始 GPS（WGS-84），原样存进 GPSTrip 并
/// 标 source="probe"；行程路线页对 probe 行程做一次
/// WGS-84→GCJ-02 转换再喂苹果中国区地图（手机 GPS 点本身
/// 已是 GCJ-02、不转换）。只转一次，不二次偏移。

/// W车机探针 APK 下载链接（集中一处，方便换链接）。
/// TODO: 主代理上传 APK 后把占位字符串替换成真实下载链接；
/// 占位期间下载/复制按钮禁用并提示，不打开无效地址。
let probeAPKDownloadURL = "https://cdn.jsdelivr.net/gh/Eiili1/-@main/WProbe-0.1.1.apk"

// MARK: - 协议模型

struct ProbeQRCode: Codable {
    var v: Int
    var type: String
    var url: String
    var token: String
    var name: String?
}

struct ProbePoint: Codable {
    var ts: Int64
    var lat: Double
    var lon: Double
    var acc: Double?
    /// GPS 速度 m/s，无为 null
    var speed: Double?
    var bearing: Double?
    /// 电量 %，探针读不到为 null，不编造
    var soc: Double?
    /// 车机车速 km/h，探针读不到为 null
    var carSpeedKmh: Double?
}

private struct ProbeHealth: Codable {
    var ok: Bool
    var version: String?
    var points: Int?
    var oldest: Int64?
    var latest: Int64?
}

private struct ProbePointsResponse: Codable {
    var ok: Bool
    var points: [ProbePoint]
}

struct ProbeSyncResult {
    var fetched = 0        // 探针返回的点数
    var added = 0          // 实际导入行程库的点数
    var duplicates = 0     // 同 ts 同坐标跳过的重复点
    var skipped = 0        // 无效坐标/孤点跳过
    var segments = 0       // 生成的行程段数
    var probeVersion: String?
}

enum ProbeSyncError: LocalizedError {
    case badQR
    case unauthorized
    case timeout
    case unreachable
    case http(String, Int)
    case badResponse(String, Int)   // 哪一步, 收到字节数

    var errorDescription: String? {
        switch self {
        case .badQR:
            return "这个二维码不是 W车机探针的。请扫车机探针页面上显示的二维码。"
        case .unauthorized:
            return "探针拒绝了这次同步（token 失效）。请在车机探针页面重新显示二维码，再扫一次。"
        case .timeout:
            return "连接探针超时。多半是手机还没连上车机热点，或探针服务没开；连好热点、确认探针在运行后再试。"
        case .unreachable:
            return "连不上车机探针。请确认手机已连上车机热点、探针服务已开启；如果系统问过本地网络权限被拒绝，去系统设置里给 W控车 打开「本地网络」。"
        case .http(let stage, let code):
            return "探针在\(stage)这一步返回了错误（HTTP \(code)），这次没有同步。确认探针在运行、已更新到最新版后再试。"
        case .badResponse(let stage, let bytes):
            return "探针返回的数据看不懂（卡在\(stage)这一步，收到 \(bytes) 字节），这次没有同步。请把车机探针更新到最新版、确认服务在运行后再扫一次。"
        }
    }
}

// MARK: - 纯逻辑（解析/拼 URL/去重/分段，可独立验证）

enum ProbeSyncLogic {
    /// 解析并校验二维码内容；不是探针码返回 nil
    static func parseQR(_ text: String) -> ProbeQRCode? {
        guard let data = text.data(using: .utf8),
              let qr = try? JSONDecoder().decode(ProbeQRCode.self,
                                                 from: data),
              qr.type == "wcar-probe", qr.v >= 1,
              !qr.token.isEmpty,
              let base = URL(string: qr.url),
              let scheme = base.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              base.host != nil
        else { return nil }
        return qr
    }

    /// 拼接口 URL：base 去尾斜杠 + 路径 + 查询参数（token 等
    /// 经 URLComponents 编码，特殊字符不会拼坏）
    static func endpoint(base: String, path: String,
                         query: [(String, String)]) -> URL? {
        var b = base
        while b.hasSuffix("/") { b.removeLast() }
        guard var comps = URLComponents(string: b + path) else {
            return nil
        }
        comps.queryItems = query.map {
            URLQueryItem(name: $0.0, value: $0.1)
        }
        return comps.url
    }

    /// 去重键：同 ts（毫秒）同坐标视为同一点
    static func dedupKey(tsMs: Int64, lat: Double, lon: Double)
        -> String {
        "\(tsMs)|\(lat)|\(lon)"
    }

    static func haversineKm(_ a: ProbePoint, _ b: ProbePoint)
        -> Double {
        let r = 6371.0
        let dLat = (b.lat - a.lat) * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let s = sin(dLat / 2) * sin(dLat / 2)
            + cos(a.lat * .pi / 180) * cos(b.lat * .pi / 180)
            * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(s)))
    }

    /// 按时间排序后，间隔 >10 分钟切段（与手机 GPS 记录
    /// 长间隔断段同口径）
    static func segment(_ pts: [ProbePoint]) -> [[ProbePoint]] {
        let sorted = pts.sorted { $0.ts < $1.ts }
        var out: [[ProbePoint]] = []
        var cur: [ProbePoint] = []
        for p in sorted {
            if let last = cur.last, p.ts - last.ts > 600_000 {
                out.append(cur); cur = []
            }
            cur.append(p)
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// 一段探针点 → 现有 GPSTrip。速度优先车机车速，其次 GPS
    /// 速度，都没有时用相邻点位移推算（与手机 GPS 记录同
    /// 兜底口径）；SOC 有才用、没有留空。
    static func makeTrip(_ seg: [ProbePoint]) -> GPSTrip? {
        guard seg.count >= 2, let first = seg.first,
              let last = seg.last else { return nil }
        var dist = 0.0
        var points: [GPSPoint] = []
        for i in seg.indices {
            let p = seg[i]
            if i > 0 { dist += haversineKm(seg[i - 1], p) }
            var kmh = p.carSpeedKmh ?? p.speed.map { $0 * 3.6 }
            if kmh == nil {
                // 位移兜底：与相邻点距离/时间差
                let other = i + 1 < seg.count ? seg[i + 1]
                    : seg[i - 1]
                let dt = abs(Double(p.ts - other.ts)) / 1000
                if dt >= 1 {
                    kmh = haversineKm(p, other) / dt * 3600
                }
            }
            let speed = min(max(kmh ?? 0, 0), 200)
            let soc = p.soc.flatMap {
                ($0 >= 0 && $0 <= 100) ? $0 : nil
            }
            points.append(GPSPoint(
                t: Date(timeIntervalSince1970: Double(p.ts) / 1000),
                lat: p.lat, lon: p.lon, speedKmh: speed, soc: soc))
        }
        return GPSTrip(
            start: Date(timeIntervalSince1970: Double(first.ts) / 1000),
            end: Date(timeIntervalSince1970: Double(last.ts) / 1000),
            distanceKm: dist,
            maxSpeedKmh: points.map(\.speedKmh).max() ?? 0,
            points: points, source: "probe")
    }
}


// MARK: - 容错解析（旧探针可能输出 NaN/Infinity 等非法 JSON，
// 或个别点字段异常；逐点解析，坏点跳过不整包失败）

enum ProbeTolerantParse {
    static func jsonObject(_ data: Data) -> [String: Any]? {
        var text = String(decoding: data, as: UTF8.self)
        for bad in [":NaN", ":Infinity", ":-Infinity",
                    ": NaN", ": Infinity", ": -Infinity"] {
            text = text.replacingOccurrences(of: bad, with: ":null")
        }
        guard let cleaned = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(
                with: cleaned),
              let dict = obj as? [String: Any] else { return nil }
        return dict
    }

    static func num(_ v: Any?) -> Double? {
        if let n = v as? NSNumber {
            let d = n.doubleValue
            return d.isFinite ? d : nil
        }
        if let str = v as? String, let d = Double(str), d.isFinite {
            return d
        }
        return nil
    }

    /// 返回 (好点, 坏点数)；顶层结构不对返回 nil
    static func points(_ data: Data) -> ([ProbePoint], Int)? {
        guard let dict = jsonObject(data),
              (dict["ok"] as? Bool) == true,
              let arr = dict["points"] as? [Any] else { return nil }
        var out: [ProbePoint] = []
        var bad = 0
        for item in arr {
            guard let d = item as? [String: Any],
                  let ts = num(d["ts"]),
                  let lat = num(d["lat"]),
                  let lon = num(d["lon"]) else {
                bad += 1
                continue
            }
            out.append(ProbePoint(
                ts: Int64(ts), lat: lat, lon: lon,
                acc: num(d["acc"]), speed: num(d["speed"]),
                bearing: num(d["bearing"]), soc: num(d["soc"]),
                carSpeedKmh: num(d["carSpeedKmh"])))
        }
        return (out, bad)
    }
}

// MARK: - 同步客户端

enum ProbeSyncClient {
    private static let cursorKey = "lastProbeSyncTs"

    /// 上次同步拉到的最新点时间（ms）；没同步过为 nil
    static var lastSyncTs: Int64? {
        (UserDefaults.standard.object(forKey: cursorKey)
            as? NSNumber)?.int64Value
    }

    private static func get(_ url: URL, stage: String) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 { throw ProbeSyncError.unauthorized }
            guard code == 200 else { throw ProbeSyncError.http(stage, code) }
            return data
        } catch let e as ProbeSyncError {
            throw e
        } catch let e as URLError {
            if e.code == .timedOut { throw ProbeSyncError.timeout }
            throw ProbeSyncError.unreachable
        } catch {
            throw ProbeSyncError.unreachable
        }
    }

    /// 扫码后同步：先 health 确认探针活着，再拉 points 导入。
    /// since 用上次同步游标，首次默认 30 天前；只有全部成功
    /// 才推进游标（推进到本次拉到的最新点时间，探针时钟偏差
    /// 也不会漏点；没拉到点则游标不动，下次仍按原范围拉）。
    @MainActor
    static func sync(qr: ProbeQRCode) async throws -> ProbeSyncResult {
        guard let healthURL = ProbeSyncLogic.endpoint(
            base: qr.url, path: "/api/v1/health",
            query: [("token", qr.token)]) else {
            throw ProbeSyncError.badQR
        }
        let healthData = try await get(healthURL, stage: "确认探针")
        guard let healthDict = ProbeTolerantParse.jsonObject(
                healthData),
              (healthDict["ok"] as? Bool) == true else {
            throw ProbeSyncError.badResponse("确认探针", healthData.count)
        }
        let healthVersion = healthDict["version"] as? String

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let since = lastSyncTs ?? (nowMs - 30 * 24 * 3600 * 1000)
        guard let pointsURL = ProbeSyncLogic.endpoint(
            base: qr.url, path: "/api/v1/points",
            query: [("token", qr.token),
                    ("since", String(since)),
                    ("until", String(nowMs))]) else {
            throw ProbeSyncError.badQR
        }
        let pointsData = try await get(pointsURL, stage: "拉轨迹点")
        guard let (parsedPoints, badPoints) =
                ProbeTolerantParse.points(pointsData) else {
            throw ProbeSyncError.badResponse("拉轨迹点", pointsData.count)
        }

        var result = ProbeSyncResult()
        result.fetched = parsedPoints.count + badPoints
        result.skipped += badPoints
        result.probeVersion = healthVersion

        // 与现有行程库全部点去重（同 ts 同坐标），批内也去重
        var seen = Set<String>()
        for trip in GPSTripStore.load() {
            for p in trip.points {
                seen.insert(ProbeSyncLogic.dedupKey(
                    tsMs: Int64((p.t.timeIntervalSince1970 * 1000)
                        .rounded()),
                    lat: p.lat, lon: p.lon))
            }
        }
        var fresh: [ProbePoint] = []
        for p in parsedPoints.sorted(by: { $0.ts < $1.ts }) {
            guard abs(p.lat) <= 90, abs(p.lon) <= 180,
                  !(p.lat == 0 && p.lon == 0), p.ts > 0 else {
                result.skipped += 1
                continue
            }
            let key = ProbeSyncLogic.dedupKey(
                tsMs: p.ts, lat: p.lat, lon: p.lon)
            if seen.contains(key) {
                result.duplicates += 1
                continue
            }
            seen.insert(key)
            fresh.append(p)
        }

        var trips: [GPSTrip] = []
        for seg in ProbeSyncLogic.segment(fresh) {
            if let trip = ProbeSyncLogic.makeTrip(seg) {
                trips.append(trip)
                result.added += seg.count
            } else {
                result.skipped += seg.count   // 孤点不成段
            }
        }
        result.segments = trips.count
        GPSTripStore.appendMany(trips)

        // 成功才推进游标
        if let latest = parsedPoints.map(\.ts).max() {
            UserDefaults.standard.set(
                NSNumber(value: max(since, latest)),
                forKey: cursorKey)
        }
        return result
    }
}

// MARK: - 扫码

/// AVFoundation 二维码扫描页：全屏预览 + 关闭按钮，扫到即回调
struct ProbeScannerView: UIViewControllerRepresentable {
    var onScan: (String) -> Void
    var onClose: () -> Void
    var onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan, onClose: onClose,
                    onError: onError)
    }

    func makeUIViewController(context: Context)
        -> ProbeScannerController {
        let vc = ProbeScannerController()
        vc.coordinator = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: ProbeScannerController,
                                context: Context) {}

    final class Coordinator: NSObject,
                             AVCaptureMetadataOutputObjectsDelegate {
        let onScan: (String) -> Void
        let onClose: () -> Void
        let onError: (String) -> Void
        private var delivered = false

        init(onScan: @escaping (String) -> Void,
             onClose: @escaping () -> Void,
             onError: @escaping (String) -> Void) {
            self.onScan = onScan
            self.onClose = onClose
            self.onError = onError
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput,
                            didOutput objects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard !delivered,
                  let obj = objects.first
                    as? AVMetadataMachineReadableCodeObject,
                  obj.type == .qr,
                  let value = obj.stringValue else { return }
            delivered = true
            onScan(value)
        }
    }
}

final class ProbeScannerController: UIViewController {
    weak var coordinator: ProbeScannerView.Coordinator?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        guard let device = AVCaptureDevice.default(
                for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            coordinator?.onError(
                "打不开相机，没法扫码。请确认相机权限已打开，或换真机再试。")
            return
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            coordinator?.onError("相机不支持扫码，这次没法同步。")
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(coordinator, queue: .main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        preview = layer

        let hint = UILabel()
        hint.text = "对准车机屏幕上的探针二维码"
        hint.textColor = .white
        hint.font = .systemFont(ofSize: 16, weight: .medium)
        hint.textAlignment = .center
        hint.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hint)

        let close = UIButton(type: .system)
        close.setTitle("关闭", for: .normal)
        close.setTitleColor(.white, for: .normal)
        close.titleLabel?.font = .systemFont(ofSize: 17,
                                             weight: .semibold)
        close.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        close.layer.cornerRadius = 18
        close.contentEdgeInsets = UIEdgeInsets(
            top: 8, left: 18, bottom: 8, right: 18)
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addTarget(self, action: #selector(closeTapped),
                        for: .touchUpInside)
        view.addSubview(close)

        NSLayoutConstraint.activate([
            hint.centerXAnchor.constraint(
                equalTo: view.centerXAnchor),
            hint.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                constant: -48),
            close.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor,
                constant: 16),
            close.leadingAnchor.constraint(
                equalTo: view.leadingAnchor, constant: 16),
        ])

        DispatchQueue.global(qos: .userInitiated).async {
            [session] in session.startRunning()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let s = session
        DispatchQueue.global(qos: .userInitiated).async {
            if s.isRunning { s.stopRunning() }
        }
    }

    @objc private func closeTapped() {
        coordinator?.onClose()
    }
}

// MARK: - 同步说明页

struct ProbeSyncPage: View {
    @State private var showScanner = false
    @State private var syncing = false
    @State private var result: ProbeSyncResult?
    @State private var errorText: String?
    @State private var cameraDenied = false
    @State private var lastSyncText: String?
    @State private var linkCopied = false

    /// 下载链接是否已填真实地址（占位期间按钮禁用）
    private var probeAPKURL: URL? {
        guard probeAPKDownloadURL != "PROBE_APK_URL_PLACEHOLDER"
        else { return nil }
        return URL(string: probeAPKDownloadURL)
    }

    var body: some View {
        DetailPage(title: "车机探针同步") {
            VStack(alignment: .leading, spacing: 12) {
                stepRow(1, "车机上装好 W车机探针并开启服务，探针会在车机里记录行程轨迹点。")
                stepRow(2, "手机连上车机热点（同步走局域网，不走云端）。")
                stepRow(3, "点下面的按钮，扫车机探针页面上显示的二维码，轨迹点就会拉回手机、并入行程记录。")
            }.card()

            Text("轨迹只存手机本地、不同步云端。手机后台 GPS 记录可以继续用，探针同步是补充：手机没带、没开定位时段的行程，也能靠车机记的点补回来。首次同步拉最近 30 天，之后只拉上次同步之后的新点，重复的点会自动跳过。")
                .font(.footnote).foregroundColor(Theme.ink3)

            if let lastSyncText {
                Text(lastSyncText)
                    .font(.subheadline).foregroundColor(Theme.ink2)
            }

            Button {
                startScan()
            } label: {
                HStack(spacing: 8) {
                    if syncing {
                        ProgressView()
                    } else {
                        Image(systemName: "qrcode.viewfinder")
                    }
                    Text(syncing ? "正在连接探针同步…" : "扫码同步")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.mint)
            .disabled(syncing)

            if cameraDenied {
                VStack(alignment: .leading, spacing: 8) {
                    Text("相机权限没打开，扫不了码。请去系统设置里给 W控车 打开「相机」，回来再扫。")
                        .font(.subheadline)
                        .foregroundColor(Theme.ink)
                    Button("去系统设置") {
                        if let u = URL(string:
                            UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(u)
                        }
                    }.font(.subheadline).foregroundColor(Theme.mint)
                }.card()
            }

            if let errorText {
                Text(errorText)
                    .font(.subheadline)
                    .foregroundColor(Theme.socLow).card()
            }

            if let result {
                VStack(alignment: .leading, spacing: 6) {
                    Text("同步完成").font(.headline)
                        .foregroundColor(Theme.ink)
                    Text("探针返回 \(result.fetched) 个点，新增导入 \(result.added) 个，跳过重复 \(result.duplicates) 个"
                         + (result.skipped > 0
                            ? "、无效/孤点 \(result.skipped) 个" : "")
                         + "，生成 \(result.segments) 段行程。回行程记录页就能看到，标「车机探针记录」。")
                        .font(.subheadline)
                        .foregroundColor(Theme.ink2)
                }.card()
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("第一步：先把探针装到车机")
                    .font(.headline).foregroundColor(Theme.ink)
                Text("车机上没装 W车机探针 APK，就没有二维码可扫，上面的同步也用不了。先按下面几步装好，再回来扫码：")
                    .font(.subheadline).foregroundColor(Theme.ink2)
                stepRow(1, "点下面的下载链接（或复制链接到电脑/手机浏览器）下载 W车机探针 APK。")
                stepRow(2, "把 APK 传到车机上安装（用车机文件管理打开安装，或按你车机平时装软件的方式装）。")
                stepRow(3, "在车机上打开 W车机探针，授权定位并开启服务，让它开始记轨迹点。")
                stepRow(4, "回到这里，手机连上车机热点，点「扫码同步」扫车机探针页面上的二维码。")

                Button {
                    if let url = probeAPKURL {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle")
                        Text("下载 W车机探针 APK")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.mint)
                .disabled(probeAPKURL == nil)

                Button {
                    UIPasteboard.general.string =
                        probeAPKDownloadURL
                    linkCopied = true
                    Task { @MainActor in
                        try? await Task.sleep(
                            nanoseconds: 2_000_000_000)
                        linkCopied = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: linkCopied
                              ? "checkmark.circle"
                              : "doc.on.doc")
                        Text(linkCopied ? "已复制下载链接"
                                        : "复制下载链接")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(Theme.mint)
                .disabled(probeAPKURL == nil)

                if probeAPKURL == nil {
                    Text("下载链接准备中，稍后再来下载。")
                        .font(.footnote).foregroundColor(Theme.ink3)
                }
            }.card()
        }
        .onAppear { refreshLastSyncText() }
        .sheet(isPresented: $showScanner) {
            ProbeScannerView(
                onScan: { text in
                    showScanner = false
                    handleScanned(text)
                },
                onClose: { showScanner = false },
                onError: { msg in
                    showScanner = false
                    errorText = msg
                })
                .ignoresSafeArea()
        }
    }

    private func stepRow(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.subheadline.weight(.bold))
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(Theme.mint, in: Circle())
            Text(text).font(.subheadline)
                .foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func refreshLastSyncText() {
        if let ts = ProbeSyncClient.lastSyncTs {
            let f = DateFormatter()
            f.dateFormat = "M月d日 HH:mm"
            lastSyncText = "上次同步到 "
                + f.string(from: Date(
                    timeIntervalSince1970: Double(ts) / 1000))
                + " 的轨迹点，下次只拉之后的新点。"
        } else {
            lastSyncText = "还没同步过，首次同步拉最近 30 天的轨迹点。"
        }
    }

    private func startScan() {
        errorText = nil
        result = nil
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraDenied = false
            showScanner = true
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        cameraDenied = false
                        showScanner = true
                    } else {
                        cameraDenied = true
                    }
                }
            }
        default:
            cameraDenied = true
        }
    }

    private func handleScanned(_ text: String) {
        guard let qr = ProbeSyncLogic.parseQR(text) else {
            errorText = ProbeSyncError.badQR.errorDescription
            return
        }
        syncing = true
        Task { @MainActor in
            do {
                let r = try await ProbeSyncClient.sync(qr: qr)
                result = r
                errorText = nil
            } catch let e as ProbeSyncError {
                errorText = e.errorDescription
            } catch {
                errorText = ProbeSyncError.unreachable
                    .errorDescription
            }
            syncing = false
            refreshLastSyncText()
        }
    }
}
