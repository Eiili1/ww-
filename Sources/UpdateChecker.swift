import Foundation
import SwiftUI
import UIKit

// MARK: - 云端更新检查
// 冷启动拉取版本文件 JSON，有新版弹紧凑更新卡（根视图 overlay，非系统
// alert）：「马上更新」打开心动签安装页面，用原证书重新签名覆盖安装
// （车友走心动签安装，直接下 IPA 不知道怎么装；侧载无法静默自动更新）；「本版本不再提示」记住该 build，以后冷启动不再弹，直到有更
// 新的 build 发布才再弹；点卡外空白只关本次，下次冷启动还会弹。
// 手动检查（更多 → 检查更新）不受「不再提示」影响，照样能看到新版更新。
// 已是最新/查不到/解析失败/断网一律静默，不弹窗不报错打扰。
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
    /// 版本文件双通道：jsDelivr 镜像优先（国内可通），raw 原地址备用。
    /// 发新版同步改该文件 version/build/notes/url。
    static let versionFileURLStrings = [
        "https://cdn.jsdelivr.net/gh/Eiili1/-@latest/wcar-version.json",
        "https://raw.githubusercontent.com/Eiili1/-/main/wcar-version.json",
    ]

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
    /// 已点「本版本不再提示」的 build（旧版「稍后」也写这个键，语义一致）。
    /// 冷启动只有新版 build 大于它才弹窗；等于/小于都不弹。
    private let ignoredBuildKey = "updateDismissedBuild"

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
    var currentBuild: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1") ?? 1
    }
    var currentVersionText: String { "v\(currentVersion)" }

    /// 冷启动自动检查：整个进程只查一次（回前台不重查）。
    /// 有新版且 build 大于已忽略的 build 才弹窗；已是最新/失败静默。
    func checkOnLaunch() async {
        guard !autoChecked else { return }
        autoChecked = true
        guard let info = await fetch().0, isNewer(info) else { return }
        if info.build <= UserDefaults.standard.integer(forKey: ignoredBuildKey) { return }
        available = info
    }

    /// 手动检查：有新版就弹窗（无视「本版本不再提示」）；没有/失败给一句结果提示
    func checkManually() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        let (info, reasons) = await fetch()
        guard let info else {
            manualMessage = "检查失败：\(reasons.joined(separator: "，"))。检查网络后重试，或联系作者直发安装包。"
            return
        }
        if isNewer(info) {
            available = info
        } else {
            manualMessage = "已是最新版本 \(currentVersionText)"
        }
    }

    /// 「本版本不再提示」：记住这个 build，以后冷启动不再弹，
    /// 等更新的 build 发布才再弹。手动检查不受影响。
    func ignoreThisVersion() {
        if let info = available {
            UserDefaults.standard.set(info.build, forKey: ignoredBuildKey)
        }
        available = nil
    }

    /// 点卡外空白关闭：只关本次，不记忽略，下次冷启动还会弹。
    func closeThisTime() {
        available = nil
    }

    /// 心动签 W控车安装页：更新走这里用原证书重新签名，不再下载 IPA。
    static let installPageURLString = "https://sign.iosyuan.cn/apps/app-8a7df7"

    func openDownload() {
        guard available != nil, let url = URL(string: Self.installPageURLString) else { return }
        available = nil
        UIApplication.shared.open(url)
    }

    /// 双通道都拉版本文件取 build 最大者：jsDelivr @latest 有 CDN 缓存，
    /// 成功返回的可能是旧版，只取首成功会误报已是最新（Yard 实测）。
    /// URL 由 allData 加时间戳防缓存。全失败返回每通道原因。
    private func fetch() async -> (UpdateInfo?, [String]) {
        let (datas, reasons) = await DualChannelFetch.allData(
            urlStrings: Self.versionFileURLStrings) { data in
            guard let info = try? JSONDecoder().decode(UpdateInfo.self, from: data)
            else { return false }
            return URL(string: info.url) != nil
        }
        let infos = datas.compactMap {
            try? JSONDecoder().decode(UpdateInfo.self, from: $0)
        }
        guard let best = infos.max(by: {
            if $0.build != $1.build { return $0.build < $1.build }
            return Self.compareVersion($0.version, $1.version) == .orderedAscending
        }) else { return (nil, reasons) }
        return (best, [])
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

// MARK: - 冷启动更新弹窗（紧凑卡片，不用系统大 alert）
// 根视图 overlay 展示：半透明遮罩点空白只关本次；卡内「马上更新」打开
// 心动签安装页重新签名，「本版本不再提示」记住该 build。更新说明过长时卡内滚动，
// 按钮区固定不被顶走。深浅色走 Theme 动态色。
struct UpdatePromptView: View {
    let info: UpdateChecker.UpdateInfo
    let currentVersionText: String
    let onUpdate: () -> Void
    let onIgnore: () -> Void
    let onClose: () -> Void
    /// 说明文字实测高度：ScrollView 会撑满 maxHeight，短说明留大块空白
    /// （Yard 实机截图），按实测高度给 ScrollView 定高、封顶 220 滚动。
    @State private var notesHeight: CGFloat = 44

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onClose() }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 30))
                        .foregroundColor(Theme.mint)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("发现新版本 v\(info.version)")
                            .font(.headline).foregroundColor(Theme.ink)
                        Text("当前 \(currentVersionText)，点马上更新会打开安装页面，用你原来的证书重新签名安装，覆盖安装保留数据，不要卸载旧版")
                            .font(.caption).foregroundColor(Theme.ink3)
                    }
                    Spacer(minLength: 0)
                }
                if !info.notes.isEmpty {
                    ScrollView {
                        Text(info.notes)
                            .font(.subheadline).foregroundColor(Theme.ink2)
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(GeometryReader { geo in
                                Color.clear.preference(
                                    key: NotesHeightKey.self,
                                    value: geo.size.height)
                            })
                    }
                    .frame(height: min(max(notesHeight, 1), 220))
                    .onPreferenceChange(NotesHeightKey.self) { notesHeight = $0 }
                }
                HStack(spacing: 10) {
                    Button(action: onIgnore) {
                        Text("本版本不再提示")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(Theme.ink2)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.tile)
                            .cornerRadius(12)
                    }
                    Button(action: onUpdate) {
                        Text("马上更新")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.mint)
                            .cornerRadius(12)
                    }
                }
                Text("点空白处关闭，下次打开还会提示")
                    .font(.caption2).foregroundColor(Theme.ink3)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding(18)
            .frame(maxWidth: 340)
            .fixedSize(horizontal: false, vertical: true)
            .background(Theme.surface)
            .cornerRadius(20)
            .overlay(RoundedRectangle(cornerRadius: 20)
                .stroke(Theme.stroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
            .padding(.horizontal, 28)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}

private struct NotesHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 44
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
