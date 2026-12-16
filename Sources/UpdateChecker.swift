import Foundation
import SwiftUI
import UIKit

// MARK: - 云端更新检查
// 启动时拉取版本文件 JSON，有新版弹窗提示，点「立即更新」跳下载链接
// 覆盖安装（侧载签名限制，无法静默自动更新）。查不到/解析失败静默，
// 不打扰使用；手动检查（更多 → 检查更新）才给结果提示。
//
// 版本文件格式（UTF-8 JSON，放在网盘直链/任意静态托管均可）：
// {
//   "version": "1.1",          // 新版本号，与 App 内 CFBundleShortVersionString 比较
//   "build": 2,                // 新构建号，与 CFBundleVersion 比较（发新版记得递增）
//   "notes": "修复了……",       // 更新说明，弹窗里展示
//   "url": "https://…/WCar.ipa" // 下载链接，点更新跳转
// }
// 判定有新版：build 大于当前，或 build 相同但 version 大于当前。
@MainActor
final class UpdateChecker: ObservableObject {
    /// 版本文件地址（占位常量，后续替换为 Yard 网盘/托管直链）
    static let versionFileURLString = "https://example.com/wcar/version.json"

    struct UpdateInfo: Decodable, Identifiable {
        var version: String
        var build: Int
        var notes: String
        var url: String
        var id: String { "\(version)-\(build)" }
    }

    /// 有新版时非 nil，根视图据此弹窗
    @Published var available: UpdateInfo?
    /// 手动检查的结果提示（已是最新/失败），nil 不弹窗
    @Published var manualMessage: String?
    @Published var checking = false

    private var autoChecked = false
    private let dismissedKey = "updateDismissedBuild"

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
    var currentBuild: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1") ?? 1
    }
    var currentVersionText: String { "v\(currentVersion) (\(currentBuild))" }

    /// 启动自动检查：只查一次；同一新版点过「稍后」不再重复弹
    func checkOnLaunch() async {
        guard !autoChecked else { return }
        autoChecked = true
        guard let info = await fetch(), isNewer(info) else { return }
        if UserDefaults.standard.integer(forKey: dismissedKey) == info.build { return }
        available = info
    }

    /// 手动检查：有新版弹窗；没有/失败给一句结果提示
    func checkManually() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        guard let info = await fetch() else {
            manualMessage = Self.versionFileURLString.contains("example.com")
                ? "更新服务暂未配置"
                : "检查失败，请稍后再试"
            return
        }
        if isNewer(info) {
            available = info
        } else {
            manualMessage = "已是最新版本 \(currentVersionText)"
        }
    }

    func dismissLater() {
        if let info = available {
            UserDefaults.standard.set(info.build, forKey: dismissedKey)
        }
        available = nil
    }

    func openDownload() {
        guard let info = available, let url = URL(string: info.url) else { return }
        available = nil
        UIApplication.shared.open(url)
    }

    private func fetch() async -> UpdateInfo? {
        guard !Self.versionFileURLString.contains("example.com"),
              let url = URL(string: Self.versionFileURLString) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let info = try? JSONDecoder().decode(UpdateInfo.self, from: data),
              URL(string: info.url) != nil else { return nil }
        return info
    }

    private func isNewer(_ info: UpdateInfo) -> Bool {
        if info.build != currentBuild { return info.build > currentBuild }
        return Self.compareVersion(info.version, currentVersion) == .orderedDescending
    }

    static func compareVersion(_ a: String, _ b: String) -> ComparisonResult {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y ? .orderedDescending : .orderedAscending }
        }
        return .orderedSame
    }
}
