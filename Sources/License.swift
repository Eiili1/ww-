import Foundation
import CryptoKit
import SwiftUI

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
    static let denylistURLString =
        "https://raw.githubusercontent.com/Eiili1/-/main/wcar-licenses.json"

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
        if revokedIds.contains(payload.id) { return .failure(.revoked) }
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
        guard let url = URL(string: denylistURLString) else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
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
