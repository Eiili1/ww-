import SwiftUI

// MARK: - 首次登录新手引导（v1.5.87）
// 四页图文：图标 + 大白话文字卡片，不用假截图。
// 触发口径在 ContentView：全新安装首次登录进主界面后弹一次，
// 老用户升级不弹；「更多→新手引导」随时可重看。

struct OnboardingGuideView: View {
    var onFinish: () -> Void
    /// 首次打开强制看够 5 秒才能确认（Yard 2026-12-30）；
    /// 「更多」里重看不强制、可跳过。
    var enforceReadTime: Bool = false
    @State private var page = 0
    @State private var remaining = 5

    private struct Item {
        let icon: String
        let title: String
        let text: String
    }
    private struct Page {
        let icon: String
        let title: String
        let subtitle: String
        let items: [Item]
    }

    private let pages: [Page] = [
        Page(icon: "car.fill", title: "主页看车况",
             subtitle: "打开软件就是车辆主页，电量、续航、锁车状态一眼看清。",
             items: [
                Item(icon: "battery.75percent", title: "点电量进充电页",
                     text: "点主页的电量百分比，进充电页看充电功率、剩余时间，还能设充电上限。"),
                Item(icon: "thermometer.medium", title: "点空调行进空调页",
                     text: "点主页的空调温度那一行，进空调页开空调、调温度。"),
                Item(icon: "arrow.clockwise", title: "车况自动刷新",
                     text: "停在主页每 5 秒自动刷新一次，不用手动点。"),
             ]),
        Page(icon: "lock.fill", title: "远程控车",
             subtitle: "主页和空调页里就能控车，指令等车辆确认了才报结果，不假报成功。",
             items: [
                Item(icon: "lock.open.fill", title: "锁车 / 解锁",
                     text: "主页点锁图标切换，图标颜色和文字就是当前真实状态。"),
                Item(icon: "snowflake", title: "空调和座椅",
                     text: "空调页开空调、调温度，还有座椅和方向盘加热、通风，档位和车上同步。"),
                Item(icon: "car.rear.fill", title: "后备箱",
                     text: "主页和「更多」里都能开后备箱，开之前会让你确认车后没障碍物。"),
             ]),
        Page(icon: "square.grid.2x2.fill", title: "小组件和操作按钮",
             subtitle: "不用打开软件，也能看车况、锁车解锁。",
             items: [
                Item(icon: "rectangle.on.rectangle", title: "桌面小组件",
                     text: "长按桌面空白处，点左上角「+」，搜 W控车添加。提醒：个人 ID 签名用不了小组件，要证书签名才有。"),
                Item(icon: "button.programmable", title: "iPhone 操作按钮",
                     text: "需 iPhone 15 Pro、15 Pro Max 及以后带操作按钮的机型，系统 iOS 17 以上；旧机型用小组件或快捷指令。打开 iPhone「设置→操作按钮→快捷指令」，选 W控车的「锁车/解锁切换」，之后长按操作按钮就能锁车解锁。绑了就不再是静音键。"),
             ]),
        Page(icon: "calendar.badge.clock", title: "预约备车和提醒",
             subtitle: "提前把车准备好，出门直接开。",
             items: [
                Item(icon: "clock.badge.checkmark", title: "预约备车",
                     text: "入口在空调页右上角，照着引导在快捷指令里设好时间，到点自动开空调、座椅和方向盘加热。"),
                Item(icon: "moon.zzz.fill", title: "休眠后慢几秒",
                     text: "车锁久了会休眠，首次控车要等车辆唤醒，慢几秒正常，别连点。"),
                Item(icon: "exclamationmark.circle", title: "先说清",
                     text: "这是非官方软件，目前只在极狐阿尔法 S5 / T5 上测试过，其他车型不保证能用。"),
             ]),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("新手引导")
                    .font(.subheadline).foregroundColor(Theme.ink3)
                Spacer()
                if page < pages.count - 1 && !enforceReadTime {
                    Button("跳过") { onFinish() }
                        .font(.subheadline).foregroundColor(Theme.ink3)
                }
            }
            .padding(.horizontal, 20).padding(.top, 18)

            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { i in
                    pageView(pages[i]).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 7) {
                ForEach(pages.indices, id: \.self) { i in
                    Capsule()
                        .fill(i == page ? Theme.mint : Theme.track)
                        .frame(width: i == page ? 20 : 7, height: 7)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: page)
            .padding(.bottom, 16)

            Button(buttonTitle) {
                if page == pages.count - 1 {
                    if !enforceReadTime || remaining == 0 { onFinish() }
                } else {
                    withAnimation { page += 1 }
                }
            }
            .buttonStyle(PrimaryButton())
            .disabled(page == pages.count - 1 && enforceReadTime && remaining > 0)
            .opacity(page == pages.count - 1 && enforceReadTime && remaining > 0 ? 0.45 : 1)
            .padding(.horizontal, 20).padding(.bottom, 24)
        }
        .background(Theme.bg.ignoresSafeArea())
        .task {
            guard enforceReadTime else { remaining = 0; return }
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                remaining -= 1
            }
        }
    }

    private var buttonTitle: String {
        if page < pages.count - 1 { return "下一页" }
        if enforceReadTime && remaining > 0 {
            return "请先看完（\(remaining) 秒）"
        }
        return enforceReadTime ? "我知道了，开始使用" : "开始使用"
    }

    private func pageView(_ p: Page) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: p.icon)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundColor(Theme.mint)
                    .frame(width: 72, height: 72)
                    .liquidGlass(cornerRadius: 20, tint: Theme.mint.opacity(0.16))
                Text(p.title).font(.system(size: 28, weight: .bold))
                    .foregroundColor(Theme.ink)
                Text(p.subtitle).font(.body).foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(p.items.indices, id: \.self) { i in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: p.items[i].icon)
                                .font(.system(size: 16))
                                .foregroundColor(Theme.mint)
                                .frame(width: 36, height: 36)
                                .liquidGlass(cornerRadius: 10,
                                             tint: Theme.mint.opacity(0.16))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(p.items[i].title).font(.body)
                                    .foregroundColor(Theme.ink)
                                Text(p.items[i].text).font(.subheadline)
                                    .foregroundColor(Theme.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 12)
                        if i < p.items.count - 1 {
                            Divider().background(Theme.stroke)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .liquidGlass(cornerRadius: 16)
            }
            .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 12)
        }
    }
}

// MARK: - 靠近雷达首次打开设置指引（v1.5.106）
// 第一次进雷达页全屏弹出，必须看够 5 秒才能点确认，
// 确认后记住不再弹；雷达页三步卡里可重看（重看不强制计时）。

struct RadarFirstGuideView: View {
    var onFinish: () -> Void
    var enforceReadTime: Bool = true
    @State private var remaining = 5

    private let steps: [(String, String, String)] = [
        ("1", "站到车旁选车",
         "站车旁点信号最强、写着「仅广播」的那台。不要选带名字「可连接」的，那是钥匙连接用的。找不到强仅广播时，先点一次解锁把车唤醒再看候选。车友第一次装也要自己选一次，每台车广播不一样。"),
        ("2", "打开开关",
         "先开「靠近雷达」。官方钥匙正常就不用开自动解锁；官方经常走到车边没反应的再开「靠近自动解锁」，W 只在车还锁着时补发解锁，已解锁不发、不打架。不开自动解锁时靠近只发通知，点一下才解锁，更稳妥。"),
        ("3", "走开再回来测",
         "锁车走开十来米，再走回车旁，看会不会自动解锁；走远看会不会提醒上锁。灵敏度默认「中」，隔墙误解锁就调「近」，车尾解不开就调「远」。"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("靠近雷达设置指引")
                .font(.system(size: 26, weight: .bold)).foregroundColor(Theme.ink)
            Text("第一次用照这三步设置，不用研究。先说清：这不是官方蓝牙钥匙，不连车、不读钥匙，解锁仍走云端，车休眠时要等唤醒，慢几秒正常。")
                .font(.subheadline).foregroundColor(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(steps.indices, id: \.self) { i in
                        HStack(alignment: .top, spacing: 12) {
                            Text(steps[i].0)
                                .font(.footnote.bold()).foregroundColor(.white)
                                .frame(width: 24, height: 24)
                                .background(Theme.mint).cornerRadius(12)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(steps[i].1).font(.body.bold())
                                    .foregroundColor(Theme.ink)
                                Text(steps[i].2).font(.subheadline)
                                    .foregroundColor(Theme.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .liquidGlass(cornerRadius: 16)
                    }
                    Text("权限：蓝牙要开，定位要选「始终」，通知要允许。不要上滑杀掉软件，杀了后台判定就停了。自动解锁有隔墙误判风险，先用通知解锁跑几天，准了再开自动。")
                        .font(.footnote).foregroundColor(Theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(enforceReadTime && remaining > 0
                   ? "请先看完（\(remaining) 秒）" : "我知道了，开始设置") {
                if !enforceReadTime || remaining == 0 { onFinish() }
            }
            .buttonStyle(PrimaryButton())
            .disabled(enforceReadTime && remaining > 0)
            .opacity(enforceReadTime && remaining > 0 ? 0.45 : 1)
        }
        .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 24)
        .background(Theme.bg.ignoresSafeArea())
        .task {
            guard enforceReadTime else { remaining = 0; return }
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                remaining -= 1
            }
        }
    }
}
