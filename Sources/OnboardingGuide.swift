import SwiftUI

// MARK: - 首次登录新手引导（v1.5.87）
// 四页图文：图标 + 大白话文字卡片，不用假截图。
// 触发口径在 ContentView：全新安装首次登录进主界面后弹一次，
// 老用户升级不弹；「更多→新手引导」随时可重看。

struct OnboardingGuideView: View {
    var onFinish: () -> Void
    @State private var page = 0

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
                if page < pages.count - 1 {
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

            Button(page == pages.count - 1 ? "开始使用" : "下一页") {
                if page == pages.count - 1 {
                    onFinish()
                } else {
                    withAnimation { page += 1 }
                }
            }
            .buttonStyle(PrimaryButton())
            .padding(.horizontal, 20).padding(.bottom, 24)
        }
        .background(Theme.bg.ignoresSafeArea())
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
