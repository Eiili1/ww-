import AppIntents
import Foundation

/// 快捷指令 / Siri：App 侧 AppIntent（小组件那套在扩展里，
/// 快捷指令 App 只能发现主 App 的意图）。无参数、不用打开 App，
/// 走同一条 ArcApi.operate 真指令；未登录明确报错不假成功。
enum ShortcutControl {
    static func run(_ control: ArcApi.Control) async throws -> String {
        // 分享授权同查：未激活/过期/错车/被停用，快捷指令也控不了车
        guard LicenseCore.isAuthorized else {
            throw ApiError("还没激活：\(LicenseCore.unauthorizedMessage)")
        }
        let vin = Prefs.vin
        guard !Keychain.get("mainToken").isEmpty, !vin.isEmpty else {
            throw ApiError("还没登录：先打开 W控车登录并刷新一次车况")
        }
        let msg = try await ArcApi.operate(control, vin: vin,
                                           waitReceipt: true) { _ in }
        return msg.message
    }
}

struct ShortcutLockIntent: AppIntent {
    static var title: LocalizedStringResource = "锁车"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(.lock(true))))
    }
}

struct ShortcutUnlockIntent: AppIntent {
    static var title: LocalizedStringResource = "解锁"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(.lock(false))))
    }
}

struct ShortcutAcOnIntent: AppIntent {
    static var title: LocalizedStringResource = "开空调"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(
                .ac(on: true, temp: min(max(Prefs.acTemp, 16), 32)))))
    }
}

struct ShortcutAcOffIntent: AppIntent {
    static var title: LocalizedStringResource = "关空调"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(.ac(on: false, temp: Prefs.acTemp))))
    }
}

struct ShortcutFindIntent: AppIntent {
    static var title: LocalizedStringResource = "寻车"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(.find)))
    }
}

struct ShortcutTrunkIntent: AppIntent {
    static var title: LocalizedStringResource = "开后备箱"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(.trunk(open: true))))
    }
}

struct ShortcutWindowCloseIntent: AppIntent {
    static var title: LocalizedStringResource = "关车窗"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral:
            try await ShortcutControl.run(.window(open: false))))
    }
}

struct ShortcutSocIntent: AppIntent {
    static var title: LocalizedStringResource = "查电量"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let snap = CarSnapshot.load()
        guard let soc = snap.soc else {
            return .result(dialog: "还没同步到电量，先打开 W控车刷新一次")
        }
        var s = "电量 \(Int(soc.rounded()))%"
        if let r = snap.rangeKm { s += "，续航约 \(Int(r.rounded())) 公里" }
        s += snap.locked == true ? "，已锁车" : "，未锁车"
        if snap.charging == true { s += "，充电中" }
        if let t = snap.updatedAt {
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            s += "（\(f.string(from: t)) 的数据）"
        }
        return .result(dialog: IntentDialog(stringLiteral: s))
    }
}

struct WCarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShortcutLockIntent(),
                    phrases: ["用 \(.applicationName) 锁车"],
                    shortTitle: "锁车", systemImageName: "lock.fill")
        AppShortcut(intent: ShortcutUnlockIntent(),
                    phrases: ["用 \(.applicationName) 解锁"],
                    shortTitle: "解锁", systemImageName: "lock.open.fill")
        AppShortcut(intent: ShortcutAcOnIntent(),
                    phrases: ["用 \(.applicationName) 开空调"],
                    shortTitle: "开空调", systemImageName: "fan.fill")
        AppShortcut(intent: ShortcutFindIntent(),
                    phrases: ["用 \(.applicationName) 寻车"],
                    shortTitle: "寻车", systemImageName: "speaker.wave.2.fill")
        AppShortcut(intent: ShortcutSocIntent(),
                    phrases: ["用 \(.applicationName) 查电量"],
                    shortTitle: "查电量", systemImageName: "bolt.fill")
    }
}
