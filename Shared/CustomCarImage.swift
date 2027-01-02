import UIKit

/// 用户自制车图（3D 页涂鸦/皮肤保存）：按车型各存一张透明 PNG，
/// 放 App Group 容器，主页与小组件优先显示，没有则用默认车图。
/// 侧载重签组名可能被改：写进全部有 entitlement 的候选组容器，
/// 读时逐个找；组不可用时退回 App 自己的 Documents（小组件读不到，
/// 主页照常显示，不假装同步成功）。
enum CustomCarImage {
    // v2：旧版保存快照距离太近，车尾在存下的图里就被裁掉，
    // 显示端等比适配救不回来（1.5.164 缩框没生效就是这个原因）。
    // 换新文件名让旧裁图自动作废、主页回默认完整车图，
    // 重新保存一次即得完整车图；旧文件保存/删除时顺手清掉。
    private static func fileName(isT5: Bool) -> String {
        isT5 ? "custom-car-t5-v2.png" : "custom-car-s5-v2.png"
    }
    private static func legacyFileName(isT5: Bool) -> String {
        isT5 ? "custom-car-t5.png" : "custom-car-s5.png"
    }
    private static func removeLegacy(isT5: Bool) {
        for dir in groupDirs + [documentsDir].compactMap({ $0 }) {
            try? FileManager.default.removeItem(
                at: dir.appendingPathComponent(legacyFileName(isT5: isT5)))
        }
    }

    private static var groupDirs: [URL] {
        SharedStore.entitledGroups.compactMap {
            FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: $0)
        }
    }

    private static var documentsDir: URL? {
        FileManager.default.urls(for: .documentDirectory,
                                 in: .userDomainMask).first
    }

    static func load(isT5: Bool) -> UIImage? {
        let name = fileName(isT5: isT5)
        for dir in groupDirs + [documentsDir].compactMap({ $0 }) {
            let url = dir.appendingPathComponent(name)
            if let data = try? Data(contentsOf: url),
               let img = UIImage(data: data),
               // 合法车图恒为横向透明画布；旧版抠图失效存下的
               // 竖屏整幅黑图直接作废，主页回默认图等重新保存
               img.size.width > img.size.height {
                return img
            }
        }
        return nil
    }

    static func exists(isT5: Bool) -> Bool { load(isT5: isT5) != nil }

    /// 保存并返回是否写进了 App Group（小组件能读到）。
    @discardableResult
    static func save(_ image: UIImage, isT5: Bool) -> Bool {
        guard let data = image.pngData() else { return false }
        let name = fileName(isT5: isT5)
        var inGroup = false
        var inDocs = false
        for dir in groupDirs {
            if (try? data.write(to: dir.appendingPathComponent(name),
                                 options: .atomic)) != nil {
                inGroup = true
            }
        }
        if let docs = documentsDir {
            inDocs = (try? data.write(to: docs.appendingPathComponent(name),
                            options: .atomic)) != nil
        }
        removeLegacy(isT5: isT5)
        bumpRevision()
        // 个人签名无共享容器时存进软件目录也算成功，主页能读
        return inGroup || inDocs
    }

    static func delete(isT5: Bool) {
        removeLegacy(isT5: isT5)
        let name = fileName(isT5: isT5)
        for dir in groupDirs + [documentsDir].compactMap({ $0 }) {
            try? FileManager.default.removeItem(
                at: dir.appendingPathComponent(name))
        }
        bumpRevision()
    }

    /// 版本戳：主页靠它感知车图变了并重绘（AppStorage 观察 standard）
    static func bumpRevision() {
        let rev = Int(Date().timeIntervalSince1970)
        UserDefaults.standard.set(rev, forKey: "customCarImageRev")
        SharedStore.allSuites.forEach {
            $0.set(rev, forKey: "customCarImageRev")
            $0.synchronize()
        }
    }
}
