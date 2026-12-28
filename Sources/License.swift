import Foundation
import CryptoKit
import SwiftUI

/// 双通道拉取公开仓库小文件（版本文件/停用名单共用）。
/// 问题：raw.githubusercontent.com 在国内经常连不上或极慢，
/// 只走它时车友检查更新直接失败。改法：先试 jsDelivr 镜像
/// （国内可通），失败再试 raw 原地址；每通道超时 10 秒、
/// 失败重试一次，任一通道拿到且通过校验即成功。
/// @latest 有 CDN 缓存延迟，新版同步后可能晚几分钟刷新，
/// 所以 raw 仍保留作备用、不是删掉。
enum DualChannelFetch {
    /// 依次试每个地址。validate 返回 false 视为该通道数据不对、继续试下一个。
    /// 成功返回 (data, [])；全失败返回 (nil, 每通道一句具体原因)。
    static func data(urlStrings: [String],
                     validate: (Data) -> Bool) async -> (Data?, [String]) {
        var reasons: [String] = []
        for (index, string) in urlStrings.enumerated() {
            let channel = index == 0 ? "镜像通道" : "备用通道"
            guard let url = URL(string: string) else {
                reasons.append("\(channel)地址无效")
                continue
            }
            var lastReason = "\(channel)连不上"
            for _ in 0..<2 {   // 每通道试两次（失败重试一次）
                var request = URLRequest(url: url)
                request.timeoutInterval = 10
                request.cachePolicy = .reloadIgnoringLocalCacheData
                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if code != 200 {
                        lastReason = "\(channel)服务器返回 \(code)"
                    } else if validate(data) {
                        return (data, [])
                    } else {
                        lastReason = "\(channel)数据格式不对"
                    }
                } catch let error as URLError {
                    switch error.code {
                    case .timedOut: lastReason = "\(channel)超时"
                    case .notConnectedToInternet: lastReason = "手机没有网络"
                    case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                        lastReason = "\(channel)连不上服务器"
                    case .secureConnectionFailed, .serverCertificateUntrusted:
                        lastReason = "\(channel)安全连接失败"
                    default: lastReason = "\(channel)\(error.localizedDescription)"
                    }
                } catch {
                    lastReason = "\(channel)\(error.localizedDescription)"
                }
            }
            reasons.append(lastReason)
        }
        return (nil, reasons)
    }

    /// 两通道都拉（并行），返回全部成功数据。版本文件专用：
    /// jsDelivr @latest 有 CDN 缓存，成功返回的可能是旧版，
    /// 只取首成功会把新版挡住（1.5.86 测试包手动检查误报已是最新）。
    /// 调用方从全部结果里取 build 最大者。URL 加时间戳防缓存。
    /// 停用名单仍走 data() 首成功口径，不受影响。
    static func allData(urlStrings: [String],
                        validate: @escaping @Sendable (Data) -> Bool) async -> ([Data], [String]) {
        let stamp = Int(Date().timeIntervalSince1970)
        return await withTaskGroup(of: (Int, Data?, String?).self) { group in
            for (index, string) in urlStrings.enumerated() {
                group.addTask {
                    let channel = index == 0 ? "镜像通道" : "备用通道"
                    let sep = string.contains("?") ? "&" : "?"
                    guard let url = URL(string: "\(string)\(sep)t=\(stamp)") else {
                        return (index, nil, "\(channel)地址无效")
                    }
                    var lastReason = "\(channel)连不上"
                    for _ in 0..<2 {
                        var request = URLRequest(url: url)
                        request.timeoutInterval = 10
                        request.cachePolicy = .reloadIgnoringLocalCacheData
                        do {
                            let (data, response) = try await URLSession.shared.data(for: request)
                            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                            if code != 200 {
                                lastReason = "\(channel)服务器返回 \(code)"
                            } else if validate(data) {
                                return (index, data, nil)
                            } else {
                                lastReason = "\(channel)数据格式不对"
                            }
                        } catch let error as URLError {
                            switch error.code {
                            case .timedOut: lastReason = "\(channel)超时"
                            case .notConnectedToInternet: lastReason = "手机没有网络"
                            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                                lastReason = "\(channel)连不上服务器"
                            case .secureConnectionFailed, .serverCertificateUntrusted:
                                lastReason = "\(channel)安全连接失败"
                            default: lastReason = "\(channel)\(error.localizedDescription)"
                            }
                        } catch {
                            lastReason = "\(channel)\(error.localizedDescription)"
                        }
                    }
                    return (index, nil, lastReason)
                }
            }
            var datas: [Data] = []
            var reasons: [String] = []
            for await (_, data, reason) in group {
                if let data { datas.append(data) }
                if let reason { reasons.append(reason) }
            }
            return (datas, reasons)
        }
    }
}

/// W控车分享授权：离线签名激活码。
///
/// 原理：激活码 = WC1.<payload>.<Ed25519签名>。payload 里只有
/// 授权编号、到期时间、类型，以及 VIN 的 SHA-256 哈希（不放明文 VIN）。
/// App 内只嵌公钥，只能验真伪、不能自己造码；私钥只在作者本地，
/// 不进 App、不进仓库。每次启动/控车前都重新验签、查到期、查 VIN，
/// 改本地存储里的到期日或编号会让签名失效。
///
/// 诚实边界：这能防普通转发（一人一车一码）和随手改码，防不住
/// 有能力改包的人把校验整段删掉——离线校验的共同上限，不冒充不可破解。
enum LicenseCore {
    /// Ed25519 公钥（raw 32 字节 base64）。只有公钥，无私钥。
    private static let publicKeyBase64 = "zu6q2tlx7NxOLM6Uu/Oph49INFqDo0vgLZtLQGLqDCQ="
    /// 停用名单双通道：jsDelivr 镜像优先，raw 备用（同版本文件口径）。
    static let denylistURLStrings = [
        "https://cdn.jsdelivr.net/gh/Eiili1/-@latest/wcar-licenses.json",
        "https://raw.githubusercontent.com/Eiili1/-/main/wcar-licenses.json",
    ]

    struct Payload: Codable, Equatable {
        var v: Int
        var id: String
        var exp: Int          // 到期 Unix 秒
        var vin: String       // VIN 哈希 hex；空 = 不绑车（仅作者码）
        var kind: String      // owner / friend
        var expiryDate: Date { Date(timeIntervalSince1970: TimeInterval(exp)) }
        var isOwner: Bool { kind == "owner" }
    }

    enum Failure: Error, Equatable {
        case none            // 还没激活
        case invalid         // 格式不对/签名不对/被改过
        case expired(Date)
        case wrongVehicle
        case revoked
        case vehicleUnknown  // 还没登录拿到 VIN

        var message: String {
            switch self {
            case .none: return "还没激活。把下面这台车的 VIN 发给作者，拿到激活码后粘贴进来。"
            case .invalid: return "激活码无效：可能复制少了字符，或这个码被改过。请整段重新复制。"
            case .expired(let d):
                return "激活码已于 \(LicenseCore.dateText(d)) 到期，请联系作者续期。"
            case .wrongVehicle:
                return "这个激活码绑的是另一台车，不能用在这台车上。一人一车一码，请联系作者按这台车的 VIN 重新发码。"
            case .revoked: return "这个激活码已被作者停用，请联系作者。"
            case .vehicleUnknown: return "还没拿到这台车的 VIN，请先完成登录。"
            }
        }
    }

    static func dateText(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日"
        return f.string(from: d)
    }

    static func normalizeVIN(_ vin: String) -> String {
        vin.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    static func vinHash(_ vin: String) -> String {
        let digest = SHA256.hash(data: Data("WCarVIN:\(normalizeVIN(vin))".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func base64URLDecode(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }

    /// 只验格式与签名，不查到期/VIN/停用。成功返回 payload。
    static func verifiedPayload(code raw: String) -> Payload? {
        let code = raw.filter { !$0.isWhitespace }
        let parts = code.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "WC1",
              let payloadData = base64URLDecode(String(parts[1])),
              let signature = base64URLDecode(String(parts[2])),
              signature.count == 64,
              let keyData = Data(base64Encoded: publicKeyBase64),
              let publicKey = try? Curve25519.Signing.PublicKey(
                rawRepresentation: keyData),
              publicKey.isValidSignature(signature, for: payloadData),
              let payload = try? JSONDecoder().decode(Payload.self, from: payloadData),
              payload.v == 1, !payload.id.isEmpty, payload.exp > 0,
              payload.kind == "owner" || payload.kind == "friend"
        else { return nil }
        return payload
    }

    // MARK: 存储（Keychain + 共享区镜像，小组件/快捷指令控车前同查）

    private static let codeKey = "licenseCode"
    private static let revokedKey = "licenseRevokedIds"
    private static let lastSeenKey = "licenseLastSeenAt"

    static var storedCode: String { Keychain.get(codeKey) }

    static func store(code: String) {
        Keychain.set(code.filter { !$0.isWhitespace }, for: codeKey)
    }

    static var revokedIds: Set<String> {
        let raw = SharedStore.string(revokedKey)
        guard let data = raw.data(using: .utf8),
              let ids = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return Set(ids)
    }

    static func storeRevokedIds(_ ids: [String]) {
        if let data = try? JSONEncoder().encode(ids),
           let raw = String(data: data, encoding: .utf8) {
            SharedStore.setString(raw, for: revokedKey)
        }
    }

    /// 防把手机时间往回调绕过到期：记住见过的最大时间，
    /// 当前时间明显早于它时按记住的时间算。只能抬高门槛，不能根治改包。
    private static func effectiveNow() -> Date {
        let now = Date()
        let last = TimeInterval(SharedStore.int(lastSeenKey))
        if last > now.timeIntervalSince1970 + 86_400 {
            return Date(timeIntervalSince1970: last)
        }
        if now.timeIntervalSince1970 > last {
            SharedStore.setInt(Int(now.timeIntervalSince1970), for: lastSeenKey)
        }
        return now
    }

    /// 全量判定：验签 + 到期 + VIN 绑定 + 本地缓存的停用名单。
    /// 成功返回 payload，失败返回原因。控车入口（App/小组件/快捷指令）共用。
    static func evaluate(code raw: String? = nil,
                         vin: String = Prefs.vin) -> Result<Payload, Failure> {
        let code = raw ?? storedCode
        if code.isEmpty { return .failure(.none) }
        guard let payload = verifiedPayload(code: code) else {
            return .failure(.invalid)
        }
        // 作者码不受停用名单影响
        if !payload.isOwner, revokedIds.contains(payload.id) { return .failure(.revoked) }
        if effectiveNow() > payload.expiryDate {
            return .failure(.expired(payload.expiryDate))
        }
        if !payload.vin.isEmpty {
            if normalizeVIN(vin).isEmpty { return .failure(.vehicleUnknown) }
            if payload.vin.lowercased() != vinHash(vin) {
                return .failure(.wrongVehicle)
            }
        }
        return .success(payload)
    }

    static var isAuthorized: Bool {
        if case .success = evaluate() { return true }
        return false
    }

    static var unauthorizedMessage: String {
        switch evaluate() {
        case .success: return ""
        case .failure(let f): return f.message
        }
    }

    // MARK: 停用名单（公开仓库只放被停用的编号，不放 VIN/姓名）

    private struct Denylist: Decodable { var revoked: [String] }

    /// 联网拉停用名单并缓存。拉不到（没网/文件还没建/解析失败）就用
    /// 上次缓存继续放行，不因断网把正常用户锁在门外；代价是被停用
    /// 的人若一直断网/屏蔽该地址，停用不会立刻生效——如实标注。
    static func refreshDenylist() async {
        // 双通道都拉不到就静默用上次缓存继续放行（口径不变，不锁人）。
        let (data, _) = await DualChannelFetch.data(urlStrings: denylistURLStrings) {
            (try? JSONDecoder().decode(Denylist.self, from: $0)) != nil
        }
        guard let data,
              let list = try? JSONDecoder().decode(Denylist.self, from: data)
        else { return }
        storeRevokedIds(list.revoked)
    }
}

/// App 侧授权状态：根视图据此决定进主界面还是激活页。
@MainActor
final class LicenseManager: ObservableObject {
    @Published private(set) var payload: LicenseCore.Payload?
    @Published private(set) var failure: LicenseCore.Failure = .none
    @Published var checkingDenylist = false
    private var lastDenylistCheck: Date?

    var isAuthorized: Bool { payload != nil }

    init() { refresh() }

    func refresh() {
        switch LicenseCore.evaluate() {
        case .success(let p): payload = p
        case .failure(let f): payload = nil; failure = f
        }
    }

    /// 粘贴激活：先全量验（签名/到期/VIN/停用缓存）通过才存，
    /// 失败给出具体原因，不把坏码存进去顶掉旧码。
    func activate(code: String) -> String? {
        switch LicenseCore.evaluate(code: code) {
        case .success:
            LicenseCore.store(code: code)
            refresh()
            Task { await checkDenylist(force: true) }
            return nil
        case .failure(let f):
            return f.message
        }
    }

    /// 启动/回前台查停用名单，最多每 6 小时一次；查完重新判定。
    func checkDenylist(force: Bool = false) async {
        if !force, let last = lastDenylistCheck,
           Date().timeIntervalSince(last) < 6 * 3600 { return }
        checkingDenylist = true
        await LicenseCore.refreshDenylist()
        lastDenylistCheck = Date()
        checkingDenylist = false
        refresh()
    }
}
