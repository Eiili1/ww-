import SwiftUI

// MARK: - 经典模式主页（v1.5.101 改版）
// 借鉴小黑盒式结构（顶部场景+车模、圆形按钮排、胎压卡、
// 数据卡、空调行、近7天曲线），素材与配色全自有：
// 场景四选沙漠/海边/星空/极光整片背景，3D 车模缩小嵌场景、
// 打开时从右侧开到中间、可拖动 360° 旋转，车底接触阴影+
// 地面反光与场景融合；车衣沿用 3D 页自定义（同一套存储）。
// 4 个圆形按钮可长按自定义；胎压卡小车轮位灯正常蓝绿、
// 低压/高压红，门/后备箱开时小车对应位置亮橙联动。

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
    var sky: [Color] {
        switch self {
        case .desert:
            return [Color(red: 0.98, green: 0.76, blue: 0.52),
                    Color(red: 0.96, green: 0.58, blue: 0.38),
                    Color(red: 0.85, green: 0.45, blue: 0.32)]
        case .beach:
            return [Color(red: 0.55, green: 0.80, blue: 0.95),
                    Color(red: 0.35, green: 0.65, blue: 0.90),
                    Color(red: 0.20, green: 0.50, blue: 0.82)]
        case .starry:
            return [Color(red: 0.03, green: 0.05, blue: 0.14),
                    Color(red: 0.06, green: 0.10, blue: 0.26),
                    Color(red: 0.10, green: 0.14, blue: 0.32)]
        case .aurora:
            return [Color(red: 0.02, green: 0.08, blue: 0.12),
                    Color(red: 0.03, green: 0.16, blue: 0.20),
                    Color(red: 0.05, green: 0.22, blue: 0.24)]
        }
    }
    var ground: Color {
        switch self {
        case .desert: return Color(red: 0.78, green: 0.48, blue: 0.30)
        case .beach: return Color(red: 0.92, green: 0.84, blue: 0.64)
        case .starry: return Color(red: 0.08, green: 0.10, blue: 0.20)
        case .aurora: return Color(red: 0.06, green: 0.14, blue: 0.16)
        }
    }
    var glow: Color {
        switch self {
        case .desert: return Color(red: 1.0, green: 0.72, blue: 0.42)
        case .beach: return Color(red: 0.55, green: 0.85, blue: 1.0)
        case .starry: return Color(red: 0.45, green: 0.60, blue: 1.0)
        case .aurora: return Color(red: 0.25, green: 0.95, blue: 0.70)
        }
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

    @State private var carOffsetX: CGFloat = 320
    @State private var carOpacity = 0.0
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

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if let car = state.car {
                    hero(car)
                    buttonRow(car)
                    HStack(alignment: .top, spacing: 12) {
                        tireCard(car)
                        dataColumn(car)
                    }
                    acRow(car)
                    weekCurveCard
                    locationCard(car)
                    feedbackLine
                } else {
                    hero(nil)
                    feedbackLine
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .refreshable {
            await state.refresh(silent: true, quietFail: true, manual: true)
        }
        .background((scheme == .dark ? Color.black
                     : Color(red: 0.949, green: 0.949, blue: 0.969))
            .ignoresSafeArea())
        .onAppear {
            // 入场：车从右侧慢慢开到中间停住
            carOffsetX = 320; carOpacity = 0
            withAnimation(.easeOut(duration: 1.15)) {
                carOffsetX = 0; carOpacity = 1
            }
        }
        .sheet(isPresented: $showButtonPicker) { buttonPicker }
    }

    // MARK: 顶部场景 + 车模

    private func hero(_ car: CarState?) -> some View {
        ZStack(alignment: .top) {
            sceneBackground
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    WMark()
                    VStack(alignment: .leading, spacing: 1) {
                        Text("车辆")
                            .font(.system(size: 22, weight: .bold))
                        Text(Prefs.isT5 ? "ARCFOX·阿尔法T5"
                                        : "ARCFOX·阿尔法S5")
                            .font(.caption).opacity(0.75)
                    }
                    Spacer()
                    sceneMenu
                    Button(action: onToggleStyle) {
                        Image(systemName: "rectangle.grid.2x2")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 40, height: 40)
                            .liquidGlassCircle()
                    }
                    .accessibilityLabel("切换主页风格")
                    Button {
                        Task { await state.refresh(silent: true,
                                                   quietFail: true,
                                                   manual: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 40, height: 40)
                            .liquidGlassCircle()
                    }
                    .accessibilityLabel("刷新")
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(intText(car?.rangeKm))")
                        .font(.system(size: 34, weight: .bold,
                                      design: .rounded))
                        .contentTransition(
                            .numericText(value: car?.rangeKm ?? 0))
                        .animation(.spring(response: 0.45,
                                           dampingFraction: 0.9),
                                   value: car?.rangeKm)
                    Text("km").font(.headline).opacity(0.8)
                    Text("· \(intText(car?.soc))%")
                        .font(.headline)
                        .foregroundColor(scene.isDark
                            ? Color(red: 0.35, green: 0.95, blue: 0.65)
                            : Color(red: 0.05, green: 0.45, blue: 0.30))
                    Spacer()
                    if let car {
                        statusChip(car.locked == true ? "已上锁" : "未上锁",
                                   warn: car.locked == false)
                        statusChip((car.speedKmh ?? 0) > 0 ? "行驶中"
                                                           : "已驻车",
                                   warn: false)
                    }
                }
                NavigationLink { ChargePage() } label: {
                    Text(car?.charging == true ? "充电中 · 查看充电"
                                               : "充电中心")
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.black.opacity(0.28),
                                    in: Capsule())
                        .foregroundColor(.white)
                }.buttonStyle(.plain)
                carStage(car)
            }
            .padding(16)
            .foregroundColor(scene.isDark ? .white
                             : Color(red: 0.10, green: 0.12, blue: 0.16))
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private func statusChip(_ text: String, warn: Bool) -> some View {
        HStack(spacing: 5) {
            Circle().fill(warn ? Color.orange
                               : Color(red: 0.30, green: 0.95, blue: 0.60))
                .frame(width: 7, height: 7)
            Text(text).font(.footnote).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Color.black.opacity(0.28), in: Capsule())
        .foregroundColor(.white)
    }

    private var sceneMenu: some View {
        Menu {
            ForEach(ClassicScene.allCases, id: \.rawValue) { s in
                Button {
                    withAnimation(.easeInOut(duration: 0.5)) {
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
                .frame(width: 40, height: 40)
                .liquidGlassCircle()
        }
        .accessibilityLabel("选择场景")
    }

    /// 场景整片背景：天空渐变 + 天体/星/极光 + 地面 + 地平线光晕
    private var sceneBackground: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                LinearGradient(colors: scene.sky,
                               startPoint: .top, endPoint: .bottom)
                switch scene {
                case .desert:
                    Circle().fill(Color(red: 1, green: 0.85, blue: 0.55))
                        .frame(width: 64, height: 64)
                        .blur(radius: 6)
                        .position(x: w * 0.80, y: h * 0.30)
                    dune(width: w, height: h, y: 0.72,
                         color: scene.ground.opacity(0.55))
                case .beach:
                    Circle().fill(Color.white.opacity(0.9))
                        .frame(width: 46, height: 46)
                        .blur(radius: 4)
                        .position(x: w * 0.82, y: h * 0.26)
                    // 海面波光
                    ForEach(0..<5, id: \.self) { i in
                        Capsule()
                            .fill(Color.white.opacity(0.35))
                            .frame(width: w * (0.16 + 0.05 * Double(i % 3)),
                                   height: 3)
                            .position(x: w * (0.18 + 0.16 * Double(i)),
                                      y: h * (0.60 + 0.035 * Double(i)))
                    }
                case .starry:
                    ForEach(0..<70, id: \.self) { i in
                        Circle()
                            .fill(Color.white.opacity(
                                0.35 + 0.6 * pseudo(i, 7)))
                            .frame(width: 1 + 2 * pseudo(i, 3),
                                   height: 1 + 2 * pseudo(i, 3))
                            .position(x: w * pseudo(i, 11),
                                      y: h * 0.62 * pseudo(i, 17))
                    }
                    Circle().fill(Color(red: 0.92, green: 0.94, blue: 1))
                        .frame(width: 34, height: 34).blur(radius: 2)
                        .position(x: w * 0.84, y: h * 0.24)
                case .aurora:
                    ForEach(0..<3, id: \.self) { i in
                        auroraBand(width: w, height: h, index: i)
                    }
                    ForEach(0..<40, id: \.self) { i in
                        Circle().fill(Color.white.opacity(0.6))
                            .frame(width: 1.6, height: 1.6)
                            .position(x: w * pseudo(i, 13),
                                      y: h * 0.5 * pseudo(i, 19))
                    }
                }
                // 远景层次：双层山脊/沙丘剪影 + 地面透视线，场景不空
                ridge(width: w, height: h, y: 0.66, amp: 0.10,
                      color: scene.ground.opacity(0.35))
                ridge(width: w, height: h, y: 0.74, amp: 0.07,
                      color: scene.ground.opacity(0.55))
                ForEach(0..<6, id: \.self) { i in
                    Path { q in
                        q.move(to: CGPoint(x: w * (0.5 + (Double(i) - 2.5) * 0.06),
                                           y: h * 0.80))
                        q.addLine(to: CGPoint(
                            x: w * (0.5 + (Double(i) - 2.5) * 0.34),
                            y: h * 1.02))
                    }
                    .stroke(scene.glow.opacity(0.16), lineWidth: 1.5)
                }
                // 地面：下部整片 + 地平线光晕过渡，车底融进去
                VStack(spacing: 0) {
                    Spacer()
                    LinearGradient(
                        colors: [scene.ground.opacity(0),
                                 scene.ground.opacity(0.85),
                                 scene.ground],
                        startPoint: .top, endPoint: .bottom)
                        .frame(height: h * 0.34)
                }
                Ellipse().fill(scene.glow.opacity(0.35))
                    .frame(width: w * 0.9, height: 46)
                    .blur(radius: 22)
                    .position(x: w / 2, y: h * 0.86)
            }
        }
    }

    private func pseudo(_ i: Int, _ seed: Int) -> Double {
        let v = sin(Double(i * seed + seed * 31)) * 43758.5453
        return v - floor(v)
    }

    private func dune(width: CGFloat, height: CGFloat, y: CGFloat,
                      color: Color) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: height * y))
            p.addQuadCurve(to: CGPoint(x: width, y: height * (y - 0.05)),
                           control: CGPoint(x: width * 0.45,
                                            y: height * (y - 0.16)))
            p.addLine(to: CGPoint(x: width, y: height))
            p.addLine(to: CGPoint(x: 0, y: height))
            p.closeSubpath()
        }.fill(color)
    }

    private func ridge(width: CGFloat, height: CGFloat, y: CGFloat,
                       amp: CGFloat, color: Color) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: height * y))
            p.addQuadCurve(to: CGPoint(x: width * 0.30,
                                       y: height * (y - amp)),
                           control: CGPoint(x: width * 0.14,
                                            y: height * (y - amp * 1.5)))
            p.addQuadCurve(to: CGPoint(x: width * 0.62,
                                       y: height * (y - amp * 0.4)),
                           control: CGPoint(x: width * 0.46,
                                            y: height * (y - amp * 1.3)))
            p.addQuadCurve(to: CGPoint(x: width,
                                       y: height * (y - amp * 0.8)),
                           control: CGPoint(x: width * 0.82,
                                            y: height * (y - amp * 1.4)))
            p.addLine(to: CGPoint(x: width, y: height))
            p.addLine(to: CGPoint(x: 0, y: height))
            p.closeSubpath()
        }.fill(color)
    }

    private func auroraBand(width: CGFloat, height: CGFloat,
                            index: Int) -> some View {
        let baseY = height * (0.16 + 0.09 * Double(index))
        return Path { p in
            p.move(to: CGPoint(x: -20, y: baseY + 30))
            p.addQuadCurve(
                to: CGPoint(x: width + 20, y: baseY - 10),
                control: CGPoint(x: width * 0.5, y: baseY - 70))
            p.addQuadCurve(
                to: CGPoint(x: -20, y: baseY + 74),
                control: CGPoint(x: width * 0.5, y: baseY + 6))
            p.closeSubpath()
        }
        .fill(LinearGradient(
            colors: [Color(red: 0.2, green: 0.95, blue: 0.65)
                        .opacity(0.34 - 0.08 * Double(index)),
                     Color(red: 0.45, green: 0.35, blue: 0.95)
                        .opacity(0.10)],
            startPoint: .top, endPoint: .bottom))
        .blur(radius: 14)
    }

    /// 车模舞台：缩小嵌场景，接触阴影+地面反光融合，可拖 360°
    private func carStage(_ car: CarState?) -> some View {
        ZStack(alignment: .bottom) {
            // 地面反光与接触阴影（双层：大柔影 + 车底暗核）
            Ellipse().fill(Color.black.opacity(0.38))
                .frame(width: 300, height: 34).blur(radius: 14)
                .offset(y: 6)
            Ellipse().fill(scene.glow.opacity(0.30))
                .frame(width: 260, height: 22).blur(radius: 12)
                .offset(y: 10)
            Ellipse().fill(Color.black.opacity(0.55))
                .frame(width: 220, height: 18).blur(radius: 6)
                .offset(y: 2)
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
                             height: 190)
                }
            }
            .scaleEffect(2.35, anchor: .bottom)
            .frame(height: 235)
            .offset(x: carOffsetX)
            .opacity(carOpacity)
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .bottomTrailing) {
            if Prefs.enable3D {
                NavigationLink { Car3DPage() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                        Text("3D看车")
                    }
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .liquidGlass(cornerRadius: 16, interactive: true)
                    .foregroundColor(scene.isDark ? .white : Theme.ink)
                }.buttonStyle(.plain)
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

    // MARK: 4 个圆形按钮（长按自定义）

    private struct BtnSpec: Identifiable {
        var id: String; var title: String; var icon: String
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
        return Array((picked.isEmpty
                      ? catalog.filter { ["lock", "ac", "window", "trunk"]
                            .contains($0.id) }
                      : picked).prefix(4))
    }

    private func buttonRow(_ car: CarState) -> some View {
        HStack(spacing: 8) {
            ForEach(chosenButtons) { spec in
                circleButton(spec, car)
            }
        }
        .padding(.vertical, 4)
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
                    .frame(width: 62, height: 62)
                    .background(on ? Theme.mint
                                : warn ? Color.orange : cardBg,
                                in: Circle())
                    .overlay(Circle().stroke(
                        on || warn ? Color.clear : Theme.stroke,
                        lineWidth: 1))
                    .shadow(color: .black.opacity(
                        scheme == .dark ? 0 : 0.06),
                            radius: 6, y: 3)
                Text(title).font(.footnote).foregroundColor(Theme.ink2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .animation(.spring(response: 0.4, dampingFraction: 0.85),
                       value: on)
        }
        .buttonStyle(SpringPressStyle())
        .disabled(state.busy)
        .onLongPressGesture { showButtonPicker = true }
    }

    private func runButton(_ id: String, _ car: CarState) {
        switch id {
        case "lock":
            if state.lockStateStale { lockChoice = true }
            else {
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

    // MARK: 胎压卡（小车轮位灯 + 门/后备箱联动）

    private func tireColor(_ kpa: Double?) -> Color {
        guard let kpa else { return Theme.ink3 }
        if kpa < 220 || kpa > 320 { return .red }
        return Color(red: 0.20, green: 0.85, blue: 0.75)
    }

    private func tireCard(_ car: CarState) -> some View {
        NavigationLink { TireDetailPage() } label: {
            HStack(spacing: 6) {
                tireColumn(car, top: 0, bottom: 2)
                miniCar(car)
                tireColumn(car, top: 1, bottom: 3)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(cardBg, in: RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func tireColumn(_ car: CarState, top: Int,
                            bottom: Int) -> some View {
        VStack(spacing: 26) {
            tireValue(car.tiresKpa[top])
            tireValue(car.tiresKpa[bottom])
        }
        .frame(maxWidth: .infinity)
    }

    private func tireValue(_ kpa: Double?) -> some View {
        VStack(spacing: 1) {
            Text(kpa.map { "\(Int($0.rounded()))" } ?? "--")
                .font(.system(size: 20, weight: .semibold,
                              design: .rounded))
                .foregroundColor(tireColor(kpa) == .red
                                 ? .red : Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.8).fixedSize()
            Text("kPa").font(.caption2).foregroundColor(Theme.ink3)
        }
    }

    /// 中间小车：四轮位灯（正常蓝绿/异常红），
    /// 门开对应侧亮橙、后备箱开尾部亮橙
    private func miniCar(_ car: CarState) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(scheme == .dark
                      ? Color(red: 0.16, green: 0.17, blue: 0.20)
                      : Color(red: 0.88, green: 0.90, blue: 0.93))
                .frame(width: 44, height: 104)
            RoundedRectangle(cornerRadius: 10)
                .fill(scheme == .dark
                      ? Color(red: 0.08, green: 0.10, blue: 0.14)
                      : Color(red: 0.55, green: 0.65, blue: 0.75))
                .frame(width: 32, height: 52)
                .offset(y: -4)
            // 车头灯带
            Capsule().fill(Color.white.opacity(0.85))
                .frame(width: 30, height: 3).offset(y: -48)
            // 后备箱联动：尾部橙光
            Capsule()
                .fill(state.trunkOpen == true
                      ? Color.orange : Color.red.opacity(0.55))
                .frame(width: 30, height: state.trunkOpen == true ? 6 : 3)
                .offset(y: 48)
                .animation(.easeInOut(duration: 0.3),
                           value: state.trunkOpen)
            // 门联动：左右两侧门位橙光（主驾/左后、副驾/右后）
            ForEach(0..<4, id: \.self) { i in
                if car.doorOpen[i] == true {
                    Capsule().fill(Color.orange)
                        .frame(width: 4, height: 22)
                        .offset(x: (i == 0 || i == 2) ? -23 : 23,
                                y: i < 2 ? -16 : 18)
                }
            }
            // 轮位灯 LF RF LB RB
            ForEach(0..<4, id: \.self) { i in
                Circle().fill(tireColor(car.tiresKpa[i]))
                    .frame(width: 8, height: 8)
                    .shadow(color: tireColor(car.tiresKpa[i])
                                .opacity(0.8), radius: 4)
                    .offset(x: (i == 0 || i == 2) ? -24 : 24,
                            y: i < 2 ? -34 : 34)
            }
        }
        .frame(width: 56, height: 112)
        .animation(.easeInOut(duration: 0.3), value: car.doorOpen)
    }

    // MARK: 数据列 / 空调行 / 近7天 / 位置

    private func dataColumn(_ car: CarState) -> some View {
        VStack(spacing: 12) {
            dataTile("总里程", "\(intText(car.odoKm)) km")
            NavigationLink { ChargePage() } label: {
                dataTile("充电状态",
                         car.charging == true ? "充电中"
                             : (car.plugged == true ? "已插枪" : "未充电"))
            }.buttonStyle(.plain)
            dataTile("门锁 · 车窗",
                     "\(car.locked == true ? "车锁已锁" : "车锁未锁") · "
                     + "\(car.windowOpen == true ? "车窗已开" : "车窗已关")")
        }
        .frame(maxWidth: .infinity)
    }

    private func dataTile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundColor(Theme.ink3)
            Text(value)
                .font(.system(size: 19, weight: .semibold,
                              design: .rounded))
                .foregroundColor(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBg, in: RoundedRectangle(cornerRadius: 20))
    }

    private func acRow(_ car: CarState) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "snowflake")
                .foregroundColor(Theme.mint)
            NavigationLink { AcPage() } label: {
                Text("设定 \(state.acTemp)℃ · 车内 \(tempText(car.insideTemp))")
                    .font(.subheadline).foregroundColor(Theme.ink)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            Spacer()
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
        .padding(16)
        .background(cardBg, in: RoundedRectangle(cornerRadius: 20))
    }

    private var weekData: [(day: String, km: Double)] {
        let cal = Calendar.current
        let trips = GPSTripStore.load()
        return (0..<7).reversed().map { back in
            let day = cal.date(byAdding: .day, value: -back,
                               to: cal.startOfDay(for: Date()))!
            let km = trips.filter {
                cal.isDate($0.start, inSameDayAs: day)
            }.reduce(0) { $0 + $1.distanceKm }
            let f = DateFormatter(); f.dateFormat = "M/d"
            return (back == 0 ? "今天" : f.string(from: day), km)
        }
    }

    private var weekCurveCard: some View {
        let data = weekData
        let total = data.reduce(0) { $0 + $1.km }
        let maxKm = max(data.map(\.km).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("近 7 天行驶里程")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Theme.ink)
            Text("\(Int(total.rounded())) km")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundColor(Theme.mint)
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                let pts = data.enumerated().map { i, d in
                    CGPoint(x: w * CGFloat(i) / 6,
                            y: h - 6 - (h - 22) * CGFloat(d.km / maxKm))
                }
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: h))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts[6].x, y: h))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(
                        colors: [Theme.mint.opacity(0.35),
                                 Theme.mint.opacity(0.02)],
                        startPoint: .top, endPoint: .bottom))
                    Path { p in
                        p.move(to: pts[0])
                        for i in 1..<7 {
                            let mid = CGPoint(
                                x: (pts[i - 1].x + pts[i].x) / 2,
                                y: (pts[i - 1].y + pts[i].y) / 2)
                            p.addQuadCurve(to: mid, control: pts[i - 1])
                            p.addQuadCurve(to: pts[i], control: mid)
                        }
                    }
                    .stroke(Theme.mint,
                            style: StrokeStyle(lineWidth: 2.5,
                                               lineCap: .round))
                    ForEach(0..<7, id: \.self) { i in
                        if data[i].km > 0 {
                            Text("\(Int(data[i].km.rounded()))")
                                .font(.caption2)
                                .foregroundColor(Theme.ink2)
                                .position(x: pts[i].x,
                                          y: max(pts[i].y - 11, 7))
                        }
                    }
                }
            }
            .frame(height: 84)
            HStack {
                ForEach(data, id: \.day) { d in
                    Text(d.day).font(.caption2)
                        .foregroundColor(Theme.ink3)
                        .frame(maxWidth: .infinity)
                }
            }
            if total == 0 {
                Text("近 7 天还没有行程记录，开车记录后这里会画出曲线。")
                    .font(.caption).foregroundColor(Theme.ink3)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBg, in: RoundedRectangle(cornerRadius: 20))
    }

    private func locationCard(_ car: CarState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "location.fill")
                    .foregroundColor(Theme.mint)
                Text(address.isEmpty ? "车辆位置" : address)
                    .font(.footnote).foregroundColor(Theme.ink2)
                    .lineLimit(2)
                Spacer()
            }
            if let t = car.updatedText,
               let r = t.range(of: "[0-9]{1,2}:[0-9]{2}",
                               options: .regularExpression) {
                Text("车辆数据 \(t[r])")
                    .font(.caption).foregroundColor(Theme.ink3)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBg, in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private var feedbackLine: some View {
        if !state.errorText.isEmpty {
            Text(state.errorText)
                .font(.footnote).foregroundColor(.red)
        } else if !state.statusText.isEmpty {
            Text(state.statusText)
                .font(.footnote).foregroundColor(Theme.ink2)
        }
    }
}
