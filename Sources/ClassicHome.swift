import SwiftUI
import UIKit

// MARK: - 经典模式主页（v1.5.103 整页重做）
// 结构借鉴参考视频（顶部场景车模、圆钮排、胎压卡、数据卡、
// 空调行、近 7 天曲线），素材配色排版全自有，不照抄。
// 设计系统（ui-ux-pro-max automotive dashboard dark minimal）：
// Hero 主导首屏、深板岩底、克制点缀色、微交互、对比度优先。
// 本版根治三件事：
// 1) 车模挡标题——标题区与车模舞台上下分区、各自固定高度，
//    舞台裁切溢出，车模物理上进不了标题区；
// 2) 场景空丑——四场景各做天空/天体/远景/近景/地面五层，
//    车底接触阴影+场景色反光，车像停在地面上；
// 3) 文字换行重叠——全页文字单行+最小缩放，胶囊固定尺寸，
//    数值区与状态区分行排，不再互相挤。

enum ClassicScene: Int, CaseIterable {
    case desert = 0, beach, starry, aurora
    var name: String {
        switch self {
        case .desert: return "沙漠"
        case .beach: return "海边"
        case .starry: return "星空"
        case .aurora: return "极光"
        }
    }
    var isDark: Bool { self == .starry || self == .aurora }
    /// 天空三段（上→下）
    var sky: [Color] {
        switch self {
        case .desert:
            return [Color(red: 0.45, green: 0.55, blue: 0.85),
                    Color(red: 0.98, green: 0.68, blue: 0.42),
                    Color(red: 1.00, green: 0.82, blue: 0.55)]
        case .beach:
            return [Color(red: 0.30, green: 0.62, blue: 0.92),
                    Color(red: 0.52, green: 0.80, blue: 0.97),
                    Color(red: 0.82, green: 0.93, blue: 1.00)]
        case .starry:
            return [Color(red: 0.02, green: 0.03, blue: 0.10),
                    Color(red: 0.05, green: 0.08, blue: 0.22),
                    Color(red: 0.12, green: 0.16, blue: 0.36)]
        case .aurora:
            return [Color(red: 0.01, green: 0.05, blue: 0.10),
                    Color(red: 0.02, green: 0.12, blue: 0.18),
                    Color(red: 0.04, green: 0.20, blue: 0.22)]
        }
    }
    var far: Color {   // 远景剪影
        switch self {
        case .desert: return Color(red: 0.82, green: 0.52, blue: 0.34)
        case .beach: return Color(red: 0.16, green: 0.52, blue: 0.78)
        case .starry: return Color(red: 0.10, green: 0.14, blue: 0.30)
        case .aurora: return Color(red: 0.05, green: 0.16, blue: 0.20)
        }
    }
    var ground: Color {
        switch self {
        case .desert: return Color(red: 0.88, green: 0.58, blue: 0.34)
        case .beach: return Color(red: 0.95, green: 0.86, blue: 0.64)
        case .starry: return Color(red: 0.07, green: 0.09, blue: 0.19)
        case .aurora: return Color(red: 0.10, green: 0.20, blue: 0.22)
        }
    }
    var glow: Color {  // 地面反光 / 地平线光晕
        switch self {
        case .desert: return Color(red: 1.0, green: 0.72, blue: 0.42)
        case .beach: return Color(red: 0.55, green: 0.85, blue: 1.0)
        case .starry: return Color(red: 0.45, green: 0.60, blue: 1.0)
        case .aurora: return Color(red: 0.25, green: 0.95, blue: 0.70)
        }
    }
    /// 标题区文字色：暗场景白字，亮场景深板岩（保证对比度）
    var ink: Color {
        isDark ? .white : Color(red: 0.06, green: 0.09, blue: 0.16)
    }
}

struct ClassicSceneHome: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    var address: String
    var onToggleStyle: () -> Void

    @AppStorage("classicScene") private var sceneRaw = 2
    @AppStorage("classicButtons") private var buttonsRaw = "lock,ac,window,trunk"
    // 车衣自定义与 3D 页同一套存储，首页直接沿用
    @AppStorage("car3d.paint.v4") private var paintIndex = 4
    @AppStorage("car3d.finish.v1") private var finishIndex = 5
    @AppStorage("car3d.caliper.v2") private var caliperIndex = 0
    @AppStorage("car3d.wheel.v2") private var wheelIndex = 1
    @AppStorage("car3d.wrap.v1") private var wrapIndex = 0

    @State private var showButtonPicker = false
    @State private var lockChoice = false
    @State private var trunkChoice = false
    @State private var windowChoice = false

    private var scene: ClassicScene {
        ClassicScene(rawValue: sceneRaw) ?? .starry
    }
    private var cardBg: Color {
        scheme == .dark ? Color(red: 0.110, green: 0.110, blue: 0.118)
                        : Color.white
    }
    private var pageBg: Color {
        scheme == .dark ? Color.black
                        : Color(red: 0.945, green: 0.949, blue: 0.965)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                hero(state.car)
                if let car = state.car {
                    buttonRow(car)
                    HStack(alignment: .top, spacing: 12) {
                        tireCard(car)
                        dataColumn(car)
                    }
                    .frame(height: 198)
                    acRow(car)
                    weekCurveCard
                    locationCard(car)
                }
                feedbackLine
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 16)
        }
        .refreshable {
            await state.refresh(silent: true, quietFail: true, manual: true)
        }
        .background(pageBg.ignoresSafeArea())
        .sheet(isPresented: $showButtonPicker) { buttonPicker }
    }

    // MARK: - 顶部场景（标题区 / 车模舞台分区，互不重叠）

    private func hero(_ car: CarState?) -> some View {
        VStack(spacing: 0) {
            heroHeader(car)
            carStage(car)
        }
        .background { sceneBackground }
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28)
            .stroke(Color.white.opacity(scheme == .dark ? 0.10 : 0.25),
                    lineWidth: 1))
        .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.10),
                radius: 14, y: 6)
    }

    private func heroHeader(_ car: CarState?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                WMark()
                VStack(alignment: .leading, spacing: 1) {
                    Text("车辆")
                        .font(.system(size: 22, weight: .bold))
                        .lineLimit(1)
                    Text(Prefs.isT5 ? "ARCFOX · 阿尔法 T5"
                                    : "ARCFOX · 阿尔法 S5")
                        .font(.caption)
                        .opacity(0.75)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                sceneMenu
                heroIconButton("rectangle.grid.2x2",
                               label: "切换主页风格",
                               action: onToggleStyle)
                heroIconButton("arrow.clockwise", label: "刷新") {
                    Task { await state.refresh(silent: true,
                                               quietFail: true,
                                               manual: true) }
                }
            }
            // 续航大数字独占一行，状态胶囊另起一行，永不挤压换行
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(intText(car?.rangeKm))
                    .font(.system(size: 40, weight: .bold,
                                  design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(
                        .numericText(value: car?.rangeKm ?? 0))
                    .animation(.spring(response: 0.45,
                                       dampingFraction: 0.9),
                               value: car?.rangeKm)
                Text("km")
                    .font(.headline)
                    .opacity(0.75)
                    .lineLimit(1)
                Text("电量 \(intText(car?.soc))%")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(scene.isDark
                        ? Color(red: 0.40, green: 0.95, blue: 0.68)
                        : Color(red: 0.04, green: 0.42, blue: 0.28))
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                NavigationLink { ChargePage() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.caption2)
                        Text(car?.charging == true ? "充电中 · 查看充电"
                                                   : "充电中心")
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.30),
                                in: Capsule())
                    .foregroundColor(.white)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
                if let car {
                    statusChip(car.locked == true ? "已上锁" : "未上锁",
                               warn: car.locked == false)
                    statusChip((car.speedKmh ?? 0) > 0 ? "行驶中" : "已驻车",
                               warn: false)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .foregroundColor(scene.ink)
    }

    private func heroIconButton(_ icon: String, label: String,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 38, height: 38)
                .liquidGlassCircle()
        }
        .accessibilityLabel(label)
    }

    private func statusChip(_ text: String, warn: Bool) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(warn ? Color.orange
                           : Color(red: 0.32, green: 0.95, blue: 0.62))
                .frame(width: 7, height: 7)
            Text(text)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.30), in: Capsule())
        .foregroundColor(.white)
    }

    private var sceneMenu: some View {
        Menu {
            ForEach(ClassicScene.allCases, id: \.rawValue) { s in
                Button {
                    withAnimation(.easeInOut(duration: 0.55)) {
                        sceneRaw = s.rawValue
                    }
                } label: {
                    if s == scene {
                        Label(s.name, systemImage: "checkmark")
                    } else {
                        Text(s.name)
                    }
                }
            }
            Divider()
            NavigationLink { Car3DPage() } label: {
                Label("自定义车衣", systemImage: "paintpalette")
            }
        } label: {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 38, height: 38)
                .liquidGlassCircle()
        }
        .accessibilityLabel("选择场景")
    }

    // MARK: 场景背景（五层：天空/天体/远景/近景/地面）

    private var sceneBackground: some View {
        GeometryReader { g in
            let w = g.size.width
            let h = g.size.height
            ZStack {
                LinearGradient(colors: scene.sky,
                               startPoint: .top, endPoint: .bottom)
                celestial(w: w, h: h)
                farScenery(w: w, h: h)
                nearScenery(w: w, h: h)
                // 地面：下部整片渐变，地平线处与远景衔接
                VStack(spacing: 0) {
                    Spacer()
                    LinearGradient(
                        colors: [scene.ground.opacity(0),
                                 scene.ground.opacity(0.88),
                                 scene.ground],
                        startPoint: .top, endPoint: .bottom)
                        .frame(height: h * 0.30)
                }
                // 地平线光晕 + 地面透视反光线，车底融进地面
                Ellipse()
                    .fill(scene.glow.opacity(0.32))
                    .frame(width: w * 0.92, height: 52)
                    .blur(radius: 24)
                    .position(x: w / 2, y: h * 0.90)
                ForEach(0..<7, id: \.self) { i in
                    Path { q in
                        q.move(to: CGPoint(
                            x: w * (0.5 + (Double(i) - 3) * 0.055),
                            y: h * 0.845))
                        q.addLine(to: CGPoint(
                            x: w * (0.5 + (Double(i) - 3) * 0.30),
                            y: h * 1.01))
                    }
                    .stroke(scene.glow.opacity(0.14), lineWidth: 1.5)
                }
                // 顶部轻压暗，标题在任何场景上都读得清
                LinearGradient(
                    colors: [Color.black.opacity(scene.isDark ? 0.10 : 0.06),
                             Color.clear],
                    startPoint: .top, endPoint: .center)
            }
        }
    }

    @ViewBuilder
    private func celestial(w: CGFloat, h: CGFloat) -> some View {
        switch scene {
        case .desert:
            // 低悬落日 + 光晕
            Circle().fill(Color(red: 1, green: 0.72, blue: 0.38)
                .opacity(0.55))
                .frame(width: 120, height: 120).blur(radius: 26)
                .position(x: w * 0.80, y: h * 0.42)
            Circle().fill(Color(red: 1, green: 0.86, blue: 0.56))
                .frame(width: 58, height: 58).blur(radius: 3)
                .position(x: w * 0.80, y: h * 0.42)
        case .beach:
            Circle().fill(Color.white.opacity(0.65))
                .frame(width: 96, height: 96).blur(radius: 22)
                .position(x: w * 0.83, y: h * 0.30)
            Circle().fill(Color.white.opacity(0.95))
                .frame(width: 44, height: 44).blur(radius: 2)
                .position(x: w * 0.83, y: h * 0.30)
            // 云朵
            cloud(x: w * 0.22, y: h * 0.20, scale: 1.0)
            cloud(x: w * 0.58, y: h * 0.13, scale: 0.7)
        case .starry:
            // 银河带
            Capsule()
                .fill(LinearGradient(
                    colors: [Color.white.opacity(0),
                             Color(red: 0.75, green: 0.82, blue: 1)
                                .opacity(0.20),
                             Color.white.opacity(0)],
                    startPoint: .leading, endPoint: .trailing))
                .frame(width: w * 1.15, height: 64)
                .blur(radius: 16)
                .rotationEffect(.degrees(-24))
                .position(x: w * 0.42, y: h * 0.30)
            stars(count: 90, w: w, h: h, seed: 7)
            // 月亮（亮面 + 同色遮罩成弯月）
            ZStack {
                Circle().fill(Color(red: 0.93, green: 0.95, blue: 1))
                    .frame(width: 36, height: 36)
                Circle().fill(scene.sky[0])
                    .frame(width: 32, height: 32)
                    .offset(x: 11, y: -5)
            }
            .blur(radius: 0.6)
            .position(x: w * 0.85, y: h * 0.24)
        case .aurora:
            stars(count: 55, w: w, h: h, seed: 13)
            ForEach(0..<3, id: \.self) { i in
                auroraBand(w: w, h: h, index: i)
            }
        }
    }

    @ViewBuilder
    private func farScenery(w: CGFloat, h: CGFloat) -> some View {
        switch scene {
        case .desert:
            dune(w: w, h: h, y: 0.70, lift: 0.13,
                 color: scene.far.opacity(0.55))
        case .beach:
            // 海面：地平线到沙滩之间整片海 + 波光
            VStack(spacing: 0) {
                Spacer()
                LinearGradient(
                    colors: [Color(red: 0.14, green: 0.55, blue: 0.82),
                             Color(red: 0.30, green: 0.72, blue: 0.92)],
                    startPoint: .top, endPoint: .bottom)
                    .frame(height: h * 0.20)
                    .padding(.bottom, h * 0.13)
            }
            ForEach(0..<6, id: \.self) { i in
                Capsule()
                    .fill(Color.white.opacity(0.40))
                    .frame(width: w * (0.10 + 0.045 * Double(i % 3)),
                           height: 2.5)
                    .position(x: w * (0.14 + 0.15 * Double(i)),
                              y: h * (0.705 + 0.028 * Double(i)))
            }
        case .starry, .aurora:
            ridge(w: w, h: h, y: 0.72, amp: 0.12,
                  color: scene.far.opacity(0.65))
        }
    }

    @ViewBuilder
    private func nearScenery(w: CGFloat, h: CGFloat) -> some View {
        switch scene {
        case .desert:
            dune(w: w, h: h, y: 0.80, lift: 0.08,
                 color: scene.ground.opacity(0.75))
            cactus(x: w * 0.09, baseY: h * 0.90, s: 1.0)
            cactus(x: w * 0.93, baseY: h * 0.88, s: 0.7)
        case .beach:
            // 浪花线
            Path { p in
                p.move(to: CGPoint(x: 0, y: h * 0.865))
                p.addQuadCurve(to: CGPoint(x: w, y: h * 0.845),
                               control: CGPoint(x: w * 0.5, y: h * 0.885))
            }
            .stroke(Color.white.opacity(0.75), lineWidth: 3)
            palm(x: w * 0.06, baseY: h * 0.97, s: 1.0, flip: false)
            palm(x: w * 0.96, baseY: h * 0.95, s: 0.75, flip: true)
        case .starry:
            ridge(w: w, h: h, y: 0.82, amp: 0.07,
                  color: scene.ground.opacity(0.85))
            pine(x: w * 0.07, baseY: h * 0.94, s: 1.0)
            pine(x: w * 0.14, baseY: h * 0.96, s: 0.7)
            pine(x: w * 0.93, baseY: h * 0.94, s: 0.9)
        case .aurora:
            ridge(w: w, h: h, y: 0.82, amp: 0.06,
                  color: scene.ground.opacity(0.9))
            pine(x: w * 0.08, baseY: h * 0.95, s: 1.0)
            pine(x: w * 0.92, baseY: h * 0.94, s: 0.85)
            pine(x: w * 0.85, baseY: h * 0.96, s: 0.6)
        }
    }

    // MARK: 场景小件（纯形绘制，无素材）

    private func pseudo(_ i: Int, _ seed: Int) -> Double {
        let v = sin(Double(i * seed + seed * 31)) * 43758.5453
        return v - floor(v)
    }

    private func stars(count: Int, w: CGFloat, h: CGFloat,
                       seed: Int) -> some View {
        ForEach(0..<count, id: \.self) { i in
            Circle()
                .fill(Color.white.opacity(0.30 + 0.65 * pseudo(i, seed)))
                .frame(width: 1 + 2 * pseudo(i, seed + 2),
                       height: 1 + 2 * pseudo(i, seed + 2))
                .position(x: w * pseudo(i, seed + 4),
                          y: h * 0.66 * pseudo(i, seed + 10))
        }
    }

    private func cloud(x: CGFloat, y: CGFloat, scale: CGFloat) -> some View {
        ZStack {
            Capsule().fill(Color.white.opacity(0.85))
                .frame(width: 74, height: 20)
            Circle().fill(Color.white.opacity(0.85))
                .frame(width: 30, height: 30).offset(x: -16, y: -8)
            Circle().fill(Color.white.opacity(0.85))
                .frame(width: 24, height: 24).offset(x: 14, y: -6)
        }
        .scaleEffect(scale)
        .blur(radius: 1.5)
        .position(x: x, y: y)
    }

    private func dune(w: CGFloat, h: CGFloat, y: CGFloat,
                      lift: CGFloat, color: Color) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: h * y))
            p.addQuadCurve(to: CGPoint(x: w, y: h * (y - lift * 0.4)),
                           control: CGPoint(x: w * 0.42,
                                            y: h * (y - lift)))
            p.addLine(to: CGPoint(x: w, y: h))
            p.addLine(to: CGPoint(x: 0, y: h))
            p.closeSubpath()
        }
        .fill(color)
    }

    private func ridge(w: CGFloat, h: CGFloat, y: CGFloat,
                       amp: CGFloat, color: Color) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: h * y))
            p.addLine(to: CGPoint(x: w * 0.16, y: h * (y - amp)))
            p.addLine(to: CGPoint(x: w * 0.34, y: h * (y - amp * 0.35)))
            p.addLine(to: CGPoint(x: w * 0.55, y: h * (y - amp * 1.1)))
            p.addLine(to: CGPoint(x: w * 0.74, y: h * (y - amp * 0.45)))
            p.addLine(to: CGPoint(x: w * 0.90, y: h * (y - amp * 0.85)))
            p.addLine(to: CGPoint(x: w, y: h * (y - amp * 0.3)))
            p.addLine(to: CGPoint(x: w, y: h))
            p.addLine(to: CGPoint(x: 0, y: h))
            p.closeSubpath()
        }
        .fill(color)
    }

    private func auroraBand(w: CGFloat, h: CGFloat,
                            index: Int) -> some View {
        let baseY = h * (0.15 + 0.085 * Double(index))
        return Path { p in
            p.move(to: CGPoint(x: -20, y: baseY + 34))
            p.addQuadCurve(to: CGPoint(x: w + 20, y: baseY - 14),
                           control: CGPoint(x: w * 0.5, y: baseY - 78))
            p.addQuadCurve(to: CGPoint(x: -20, y: baseY + 84),
                           control: CGPoint(x: w * 0.5, y: baseY + 8))
            p.closeSubpath()
        }
        .fill(LinearGradient(
            colors: [Color(red: 0.20, green: 0.95, blue: 0.65)
                        .opacity(0.36 - 0.09 * Double(index)),
                     Color(red: 0.45, green: 0.35, blue: 0.95)
                        .opacity(0.10)],
            startPoint: .top, endPoint: .bottom))
        .blur(radius: 15)
    }

    private func pine(x: CGFloat, baseY: CGFloat,
                      s: CGFloat) -> some View {
        let c = Color.black.opacity(0.45)
        return ZStack {
            Rectangle().fill(c).frame(width: 4, height: 14)
                .offset(y: 24)
            ForEach(0..<3, id: \.self) { i in
                Path { p in
                    let half = 17 - CGFloat(i) * 4
                    let top = -34 + CGFloat(i) * 16
                    p.move(to: CGPoint(x: 0, y: top))
                    p.addLine(to: CGPoint(x: half, y: top + 24))
                    p.addLine(to: CGPoint(x: -half, y: top + 24))
                    p.closeSubpath()
                }
                .fill(c)
            }
        }
        .scaleEffect(s)
        .position(x: x, y: baseY - 30 * s)
    }

    private func cactus(x: CGFloat, baseY: CGFloat,
                        s: CGFloat) -> some View {
        let c = Color(red: 0.16, green: 0.38, blue: 0.26).opacity(0.8)
        return ZStack {
            Capsule().fill(c).frame(width: 11, height: 52)
            Capsule().fill(c).frame(width: 8, height: 26)
                .offset(x: -13, y: -6)
            Capsule().fill(c).frame(width: 14, height: 8)
                .offset(x: -8, y: 5)
            Capsule().fill(c).frame(width: 8, height: 20)
                .offset(x: 13, y: -12)
            Capsule().fill(c).frame(width: 14, height: 8)
                .offset(x: 8, y: -3)
        }
        .scaleEffect(s)
        .position(x: x, y: baseY - 26 * s)
    }

    private func palm(x: CGFloat, baseY: CGFloat, s: CGFloat,
                      flip: Bool) -> some View {
        let trunk = Color(red: 0.42, green: 0.30, blue: 0.18).opacity(0.85)
        let leaf = Color(red: 0.14, green: 0.48, blue: 0.30).opacity(0.9)
        return ZStack {
            Path { p in
                p.move(to: CGPoint(x: 0, y: 44))
                p.addQuadCurve(to: CGPoint(x: 12, y: -26),
                               control: CGPoint(x: 2, y: 6))
            }
            .stroke(trunk, style: StrokeStyle(lineWidth: 6,
                                              lineCap: .round))
            ForEach(0..<5, id: \.self) { i in
                Path { p in
                    let a = Double(i) / 4 * 2.4 - 1.2
                    p.move(to: CGPoint(x: 12, y: -26))
                    p.addQuadCurve(
                        to: CGPoint(x: 12 + 40 * sin(a),
                                    y: -26 - 16 * cos(a) + 18),
                        control: CGPoint(x: 12 + 26 * sin(a),
                                         y: -26 - 22 * cos(a)))
                }
                .stroke(leaf, style: StrokeStyle(lineWidth: 4.5,
                                                 lineCap: .round))
            }
        }
        .scaleEffect(x: (flip ? -1 : 1) * s, y: s)
        .position(x: x, y: baseY - 44 * s)
    }

    // MARK: 车模舞台（固定高度、裁切、可拖 360°）

    private func carStage(_ car: CarState?) -> some View {
        ZStack(alignment: .bottom) {
            // 车底反光 + 接触阴影：大柔影、场景色反光、暗核三层
            Ellipse().fill(Color.black.opacity(0.34))
                .frame(width: 272, height: 34).blur(radius: 15)
                .offset(y: 4)
            Ellipse().fill(scene.glow.opacity(0.30))
                .frame(width: 232, height: 22).blur(radius: 12)
                .offset(y: 8)
            Ellipse().fill(Color.black.opacity(0.50))
                .frame(width: 196, height: 17).blur(radius: 6)
                .offset(y: 0)
            Group {
                if Prefs.enable3D {
                    CarSceneView(
                        config: CarSceneConfig(
                            paintIndex: paintIndex,
                            finishIndex: finishIndex,
                            caliperIndex: caliperIndex,
                            wheelIndex: wheelIndex,
                            lightEnvIndex: 0, lightEnvOn: true,
                            lightsOn: true, bgMode: 0,
                            wrapIndex: WrapPattern.effectiveId(wrapIndex),
                            photoVersion: 0, mode: .viewControl,
                            brushIndex: 0, brushSize: 8, sticker: nil,
                            locked: car?.locked ?? true,
                            charging: car?.charging ?? false,
                            clearToken: 0, saveToken: 0,
                            partsOpen: partsOpen(car)),
                        onPartTap: { _, _ in },
                        onWindowSwipe: { _, _ in },
                        onGraffitiSaved: {})
                } else {
                    carImage(CarTopImage.top(isT5: Prefs.isT5,
                                             dark: scene.isDark),
                             height: 200)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(height: 252)
            .frame(maxWidth: .infinity)
            .clipped()
        }
        .frame(height: 252)
        .overlay(alignment: .bottomLeading) {
            if Prefs.enable3D {
                HStack(spacing: 4) {
                    Image(systemName: "hand.draw")
                    Text("拖动旋转").lineLimit(1).fixedSize()
                }
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.black.opacity(0.28), in: Capsule())
                .foregroundColor(.white.opacity(0.92))
                .padding(12)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if Prefs.enable3D {
                NavigationLink { Car3DPage() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                        Text("3D看车").lineLimit(1).fixedSize()
                    }
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .liquidGlass(cornerRadius: 16, interactive: true)
                    .foregroundColor(scene.isDark ? .white : Theme.ink)
                }
                .buttonStyle(.plain)
                .padding(12)
            }
        }
    }

    private func partsOpen(_ car: CarState?) -> [Bool] {
        var v = [Bool](repeating: false, count: 9)
        if let car {
            for i in 0..<4 where car.doorOpen[i] == true { v[i] = true }
            for i in 0..<4 where car.windowOpenEach[i] == true {
                v[4 + i] = true
            }
        }
        if state.trunkOpen == true { v[8] = true }
        return v
    }

    // MARK: - 4 个圆形按钮（长按自定义）

    private struct BtnSpec: Identifiable {
        var id: String
        var title: String
        var icon: String
    }
    private var catalog: [BtnSpec] {
        [BtnSpec(id: "lock", title: "锁车", icon: "lock.fill"),
         BtnSpec(id: "unlock", title: "解锁", icon: "lock.open.fill"),
         BtnSpec(id: "ac", title: "空调", icon: "fan.fill"),
         BtnSpec(id: "window", title: "车窗", icon: "arrow.up.to.line"),
         BtnSpec(id: "trunk", title: "后备箱", icon: "car.side.rear.open"),
         BtnSpec(id: "find", title: "寻车", icon: "speaker.wave.2.fill"),
         BtnSpec(id: "prep", title: "一键备车", icon: "wand.and.stars")]
    }
    private var chosenButtons: [BtnSpec] {
        let ids = buttonsRaw.split(separator: ",").map(String.init)
        let picked = ids.compactMap { id in catalog.first { $0.id == id } }
        let fallback = catalog.filter {
            ["lock", "ac", "window", "trunk"].contains($0.id)
        }
        return Array((picked.isEmpty ? fallback : picked).prefix(4))
    }

    private func buttonRow(_ car: CarState) -> some View {
        HStack(spacing: 8) {
            ForEach(chosenButtons) { spec in
                circleButton(spec, car)
            }
        }
        .padding(.vertical, 2)
        .confirmationDialog("锁车状态异常，请确认",
                            isPresented: $lockChoice,
                            titleVisibility: .visible) {
            Button("锁定") { Task { await state.operate(.lock(true)) } }
            Button("解锁") {
                Task { await state.operate(.lock(false),
                                           explicitUnlock: true) }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("后备箱", isPresented: $trunkChoice,
                            titleVisibility: .visible) {
            Button("打开后备箱") {
                Task { await state.operate(.trunk(open: true)) }
            }
            Button("关闭后备箱") {
                Task { await state.operate(.trunk(open: false)) }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("车窗", isPresented: $windowChoice,
                            titleVisibility: .visible) {
            Button(car.windowOpen == true ? "关闭车窗" : "打开车窗") {
                Task { await state.operate(
                    .window(open: !(car.windowOpen ?? false))) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func circleButton(_ spec: BtnSpec,
                              _ car: CarState) -> some View {
        let on: Bool = {
            switch spec.id {
            case "lock": return car.locked == true && !state.lockStateStale
            case "ac", "prep": return car.acOn == true
            case "window": return car.windowOpen == true
            case "trunk": return state.trunkOpen == true
            default: return false
            }
        }()
        let warn = spec.id == "lock" && car.locked == false
            && !state.lockStateStale
        let title: String = {
            if spec.id == "lock" {
                return state.lockStateStale ? "锁车"
                    : (car.locked == true ? "已上锁" : "未上锁")
            }
            return spec.title
        }()
        return Button {
            runButton(spec.id, car)
        } label: {
            VStack(spacing: 7) {
                Image(systemName: spec.id == "lock" && car.locked == false
                      ? "lock.open.fill" : spec.icon)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundColor(on || warn ? .white : Theme.ink)
                    .frame(width: 64, height: 64)
                    .background(on ? Theme.mint
                                : warn ? Color.orange : cardBg,
                                in: Circle())
                    .overlay(Circle().stroke(
                        on || warn ? Color.clear : Theme.stroke,
                        lineWidth: 1))
                    .shadow(color: .black.opacity(
                        scheme == .dark ? 0 : 0.07),
                            radius: 7, y: 3)
                Text(title)
                    .font(.footnote)
                    .foregroundColor(Theme.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .animation(.spring(response: 0.4, dampingFraction: 0.85),
                       value: on)
        }
        .buttonStyle(SpringPressStyle())
        .disabled(state.busy)
        .onLongPressGesture {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showButtonPicker = true
        }
        .accessibilityLabel(title)
        .accessibilityHint("长按自定义按钮")
    }

    private func runButton(_ id: String, _ car: CarState) {
        switch id {
        case "lock":
            if state.lockStateStale {
                lockChoice = true
            } else {
                Task { await state.operate(.lock(!(car.locked ?? false))) }
            }
        case "unlock":
            Task { await state.operate(.lock(false), explicitUnlock: true) }
        case "ac":
            Task { await state.operate(
                .ac(on: !(car.acOn ?? false), temp: state.acTemp)) }
        case "prep":
            // 一键备车：空调开到设定温度（座椅/方向盘在空调页调）
            Task { await state.operate(.ac(on: true, temp: state.acTemp)) }
        case "window": windowChoice = true
        case "trunk": trunkChoice = true
        case "find": Task { await state.operate(.find) }
        default: break
        }
    }

    private var buttonPicker: some View {
        NavigationStack {
            List {
                Section("选择显示的 4 个按钮（已选 \(chosenButtons.count)/4）") {
                    ForEach(catalog) { spec in
                        let ids = buttonsRaw.split(separator: ",")
                            .map(String.init)
                        let picked = ids.contains(spec.id)
                        Button {
                            var next = ids
                            if picked {
                                if next.count > 1 {
                                    next.removeAll { $0 == spec.id }
                                }
                            } else if next.count < 4 {
                                next.append(spec.id)
                            }
                            buttonsRaw = next.joined(separator: ",")
                        } label: {
                            HStack {
                                Image(systemName: spec.icon)
                                    .foregroundColor(Theme.mint)
                                Text(spec.title).foregroundColor(Theme.ink)
                                Spacer()
                                if picked {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(Theme.mint)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("自定义按钮")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showButtonPicker = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - 胎压卡（小车轮位灯 + 门/后备箱联动）

    private func tireColor(_ kpa: Double?) -> Color {
        guard let kpa else { return Theme.ink3 }
        if kpa < 220 || kpa > 320 { return .red }
        return Color(red: 0.16, green: 0.82, blue: 0.72)
    }

    private func card<Content: View>(
        @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .background(cardBg, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22)
                .stroke(Theme.stroke.opacity(scheme == .dark ? 0.5 : 0.7),
                        lineWidth: 1))
            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.05),
                    radius: 8, y: 3)
    }

    private func tireCard(_ car: CarState) -> some View {
        NavigationLink { TireDetailPage() } label: {
            card {
                VStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "gauge.with.dots.needle.33percent")
                            .font(.caption)
                            .foregroundColor(Theme.mint)
                        Text("胎压")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(Theme.ink)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(Theme.ink3)
                    }
                    HStack(spacing: 4) {
                        tireColumn(car, top: 0, bottom: 2)
                        miniCar(car)
                        tireColumn(car, top: 1, bottom: 3)
                    }
                    .frame(maxHeight: .infinity)
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
    }

    private func tireColumn(_ car: CarState, top: Int,
                            bottom: Int) -> some View {
        VStack(spacing: 0) {
            tireValue(car.tiresKpa[top])
            Spacer(minLength: 8)
            tireValue(car.tiresKpa[bottom])
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 6)
    }

    private func tireValue(_ kpa: Double?) -> some View {
        VStack(spacing: 0) {
            Text(kpa.map { "\(Int($0.rounded()))" } ?? "--")
                .font(.system(size: 21, weight: .semibold,
                              design: .rounded))
                .foregroundColor(tireColor(kpa) == .red
                                 ? .red : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .fixedSize()
            Text("kPa")
                .font(.caption2)
                .foregroundColor(Theme.ink3)
                .lineLimit(1)
        }
    }

    /// 中间小车：四轮位灯（正常蓝绿/异常红），
    /// 门开对应侧亮橙、后备箱开尾部亮橙
    private func miniCar(_ car: CarState) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 15)
                .fill(scheme == .dark
                      ? Color(red: 0.16, green: 0.17, blue: 0.20)
                      : Color(red: 0.87, green: 0.89, blue: 0.92))
                .frame(width: 42, height: 100)
            RoundedRectangle(cornerRadius: 9)
                .fill(scheme == .dark
                      ? Color(red: 0.07, green: 0.09, blue: 0.14)
                      : Color(red: 0.52, green: 0.63, blue: 0.74))
                .frame(width: 30, height: 50)
                .offset(y: -4)
            Capsule().fill(Color.white.opacity(0.9))
                .frame(width: 28, height: 3).offset(y: -46)
            Capsule()
                .fill(state.trunkOpen == true
                      ? Color.orange : Color.red.opacity(0.55))
                .frame(width: 28,
                       height: state.trunkOpen == true ? 6 : 3)
                .offset(y: 46)
                .animation(.easeInOut(duration: 0.3),
                           value: state.trunkOpen)
            ForEach(0..<4, id: \.self) { i in
                if car.doorOpen[i] == true {
                    Capsule().fill(Color.orange)
                        .frame(width: 4, height: 21)
                        .offset(x: (i == 0 || i == 2) ? -22 : 22,
                                y: i < 2 ? -15 : 17)
                }
            }
            ForEach(0..<4, id: \.self) { i in
                Circle().fill(tireColor(car.tiresKpa[i]))
                    .frame(width: 8, height: 8)
                    .shadow(color: tireColor(car.tiresKpa[i])
                                .opacity(0.8), radius: 4)
                    .offset(x: (i == 0 || i == 2) ? -23 : 23,
                            y: i < 2 ? -33 : 33)
            }
        }
        .frame(width: 54, height: 108)
        .animation(.easeInOut(duration: 0.3), value: car.doorOpen)
    }

    // MARK: - 数据列 / 空调行 / 近 7 天 / 位置

    private func dataColumn(_ car: CarState) -> some View {
        VStack(spacing: 10) {
            dataTile(icon: "road.lanes", label: "总里程",
                     value: "\(intText(car.odoKm)) km")
            NavigationLink { ChargePage() } label: {
                dataTile(icon: "bolt.fill", label: "充电状态",
                         value: car.charging == true ? "充电中"
                             : (car.plugged == true ? "已插枪" : "未充电"))
            }
            .buttonStyle(.plain)
            dataTile(icon: "lock.fill", label: "门锁 · 车窗",
                     value: "\(car.locked == true ? "已锁" : "未锁") · "
                         + "\(car.windowOpen == true ? "窗已开" : "窗已关")")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func dataTile(icon: String, label: String,
                          value: String) -> some View {
        card {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.mint)
                    .frame(width: 30, height: 30)
                    .background(Theme.mint.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.caption)
                        .foregroundColor(Theme.ink3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(value)
                        .font(.system(size: 17, weight: .semibold,
                                      design: .rounded))
                        .foregroundColor(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .leading)
            .contentShape(Rectangle())
        }
    }

    private func acRow(_ car: CarState) -> some View {
        card {
            HStack(spacing: 12) {
                Image(systemName: "snowflake")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(car.acOn == true ? .white : Theme.mint)
                    .frame(width: 40, height: 40)
                    .background(car.acOn == true
                                ? Theme.mint : Theme.mint.opacity(0.12),
                                in: Circle())
                    .animation(.easeInOut(duration: 0.25),
                               value: car.acOn)
                NavigationLink { AcPage() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("空调 \(car.acOn == true ? "已开" : "已关")")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(Theme.ink)
                            .lineLimit(1)
                        Text("设定 \(state.acTemp)℃ · 车内 \(tempText(car.insideTemp))")
                            .font(.footnote)
                            .foregroundColor(Theme.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
                Toggle("", isOn: Binding(
                    get: { car.acOn == true },
                    set: { on in
                        Task { await state.operate(
                            .ac(on: on, temp: state.acTemp)) }
                    }))
                    .labelsHidden()
                    .tint(Theme.mint)
                    .disabled(state.busy)
            }
            .padding(14)
        }
    }

    private var weekData: [(day: String, km: Double)] {
        let cal = Calendar.current
        let trips = GPSTripStore.load()
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return (0..<7).reversed().map { back in
            let day = cal.date(byAdding: .day, value: -back,
                               to: cal.startOfDay(for: Date()))!
            let km = trips.filter {
                cal.isDate($0.start, inSameDayAs: day)
            }.reduce(0) { $0 + $1.distanceKm }
            return (back == 0 ? "今天" : f.string(from: day), km)
        }
    }

    private var weekCurveCard: some View {
        let data = weekData
        let total = data.reduce(0) { $0 + $1.km }
        let maxKm = max(data.map(\.km).max() ?? 1, 1)
        return card {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("近 7 天行驶里程")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(Int(total.rounded()))")
                        .font(.system(size: 24, weight: .bold,
                                      design: .rounded))
                        .foregroundColor(Theme.mint)
                        .lineLimit(1)
                    Text("km")
                        .font(.footnote.weight(.medium))
                        .foregroundColor(Theme.ink3)
                        .lineLimit(1)
                }
                GeometryReader { g in
                    let w = g.size.width
                    let h = g.size.height
                    let pts = data.enumerated().map { i, d in
                        CGPoint(x: 8 + (w - 16) * CGFloat(i) / 6,
                                y: h - 8 - (h - 26) * CGFloat(d.km / maxKm))
                    }
                    ZStack {
                        ForEach(0..<3, id: \.self) { i in
                            Path { p in
                                let y = 10 + (h - 18) * CGFloat(i) / 2
                                p.move(to: CGPoint(x: 0, y: y))
                                p.addLine(to: CGPoint(x: w, y: y))
                            }
                            .stroke(Theme.stroke.opacity(0.55),
                                    style: StrokeStyle(lineWidth: 1,
                                                       dash: [3, 4]))
                        }
                        Path { p in
                            p.move(to: CGPoint(x: pts[0].x, y: h))
                            pts.forEach { p.addLine(to: $0) }
                            p.addLine(to: CGPoint(x: pts[6].x, y: h))
                            p.closeSubpath()
                        }
                        .fill(LinearGradient(
                            colors: [Theme.mint.opacity(0.32),
                                     Theme.mint.opacity(0.02)],
                            startPoint: .top, endPoint: .bottom))
                        Path { p in
                            p.move(to: pts[0])
                            for i in 1..<7 {
                                let mid = CGPoint(
                                    x: (pts[i - 1].x + pts[i].x) / 2,
                                    y: (pts[i - 1].y + pts[i].y) / 2)
                                p.addQuadCurve(to: mid,
                                               control: pts[i - 1])
                                p.addQuadCurve(to: pts[i], control: mid)
                            }
                        }
                        .stroke(Theme.mint,
                                style: StrokeStyle(lineWidth: 2.5,
                                                   lineCap: .round,
                                                   lineJoin: .round))
                        ForEach(0..<7, id: \.self) { i in
                            Circle()
                                .fill(i == 6 ? Theme.mint : cardBg)
                                .overlay(Circle()
                                    .stroke(Theme.mint, lineWidth: 2))
                                .frame(width: 7, height: 7)
                                .position(pts[i])
                            if data[i].km > 0 {
                                Text("\(Int(data[i].km.rounded()))")
                                    .font(.caption2.weight(.medium))
                                    .foregroundColor(Theme.ink2)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .position(x: pts[i].x,
                                              y: max(pts[i].y - 12, 7))
                            }
                        }
                    }
                }
                .frame(height: 92)
                HStack(spacing: 0) {
                    ForEach(Array(data.enumerated()), id: \.offset) { i, d in
                        Text(d.day)
                            .font(.caption2)
                            .fontWeight(i == 6 ? .semibold : .regular)
                            .foregroundColor(i == 6 ? Theme.mint
                                                    : Theme.ink3)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                }
                if total == 0 {
                    Text("近 7 天还没有行程记录，开车记录后这里会画出曲线。")
                        .font(.caption)
                        .foregroundColor(Theme.ink3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func locationCard(_ car: CarState) -> some View {
        card {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "location.fill")
                        .foregroundColor(Theme.mint)
                    Text(address.isEmpty ? "车辆位置" : address)
                        .font(.footnote)
                        .foregroundColor(Theme.ink2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                if let t = car.updatedText,
                   let r = t.range(of: "[0-9]{1,2}:[0-9]{2}",
                                   options: .regularExpression) {
                    Text("车辆数据 \(t[r])")
                        .font(.caption)
                        .foregroundColor(Theme.ink3)
                        .lineLimit(1)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var feedbackLine: some View {
        if !state.errorText.isEmpty {
            Text(state.errorText)
                .font(.footnote)
                .foregroundColor(.red)
                .lineLimit(2)
        } else if !state.statusText.isEmpty {
            Text(state.statusText)
                .font(.footnote)
                .foregroundColor(Theme.ink2)
                .lineLimit(2)
        }
    }
}
