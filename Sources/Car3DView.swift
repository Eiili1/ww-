import SwiftUI

// MARK: - 看车页（AI 生成四角度车图，替代 SceneKit 车模）
// 按 24 款阿尔法 S5 造型参考 AI 生成：侧面/前45/后45/俯视，透明底、去车标。
// 左右滑动切换角度模拟旋转；交互控车点车门/玻璃/车尾热区；
// 涂鸦图层叠加保存；换色用 multiply 混合（白车身变色、黑顶/轮毂保持）。

struct CarPaint: Identifiable {
    let id: Int
    let name: String
    let ui: UIColor
    var color: Color { Color(uiColor: ui) }
}

// 2024 款阿尔法 S5 原厂车色（冰灰/极狐白/星钻黑/星云粉/幻视白）
let carPaints: [CarPaint] = [
    CarPaint(id: 0, name: "冰灰", ui: UIColor(red: 0.58, green: 0.62, blue: 0.67, alpha: 1)),
    CarPaint(id: 1, name: "极狐白", ui: UIColor(red: 0.93, green: 0.94, blue: 0.95, alpha: 1)),
    CarPaint(id: 2, name: "星钻黑", ui: UIColor(red: 0.16, green: 0.17, blue: 0.19, alpha: 1)),
    CarPaint(id: 3, name: "星云粉", ui: UIColor(red: 0.92, green: 0.72, blue: 0.74, alpha: 1)),
    CarPaint(id: 4, name: "幻视白", ui: UIColor(red: 0.86, green: 0.88, blue: 0.90, alpha: 1)),
]

enum CarAngle: Int, CaseIterable, Identifiable {
    case rear45, side, front45, top
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .rear45: return "后45°"
        case .side: return "侧面"
        case .front45: return "前45°"
        case .top: return "俯视"
        }
    }
    var image: UIImage? {
        switch self {
        case .rear45: return CarImages.rear45
        case .side: return CarImages.side
        case .front45: return CarImages.front45
        case .top: return CarImages.top
        }
    }
    // 热区（相对图片显示区域的归一化矩形）：车门/玻璃/车尾/车灯
    var zones: [(part: String, rect: CGRect)] {
        switch self {
        case .side:
            return [("window", CGRect(x: 0.28, y: 0.08, width: 0.42, height: 0.34)),
                    ("door", CGRect(x: 0.30, y: 0.42, width: 0.38, height: 0.48)),
                    ("trunk", CGRect(x: 0.86, y: 0.30, width: 0.14, height: 0.45)),
                    ("headlight", CGRect(x: 0.0, y: 0.38, width: 0.10, height: 0.30))]
        case .front45:
            return [("window", CGRect(x: 0.42, y: 0.10, width: 0.34, height: 0.32)),
                    ("door", CGRect(x: 0.22, y: 0.40, width: 0.30, height: 0.48)),
                    ("headlight", CGRect(x: 0.76, y: 0.42, width: 0.22, height: 0.30)),
                    ("trunk", CGRect(x: 0.0, y: 0.35, width: 0.10, height: 0.40))]
        case .rear45:
            return [("trunk", CGRect(x: 0.0, y: 0.32, width: 0.24, height: 0.48)),
                    ("window", CGRect(x: 0.44, y: 0.08, width: 0.32, height: 0.34)),
                    ("door", CGRect(x: 0.52, y: 0.42, width: 0.30, height: 0.48)),
                    ("headlight", CGRect(x: 0.92, y: 0.40, width: 0.08, height: 0.30))]
        case .top:
            return [("window", CGRect(x: 0.28, y: 0.30, width: 0.44, height: 0.42)),
                    ("door", CGRect(x: 0.02, y: 0.36, width: 0.24, height: 0.34)),
                    ("door", CGRect(x: 0.74, y: 0.36, width: 0.24, height: 0.34)),
                    ("trunk", CGRect(x: 0.24, y: 0.84, width: 0.52, height: 0.16)),
                    ("headlight", CGRect(x: 0.20, y: 0.0, width: 0.60, height: 0.12))]
        }
    }
}

enum Car3DMode: String, CaseIterable, Identifiable {
    case rotate, control, draw
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rotate: return "旋转看车"
        case .control: return "交互控车"
        case .draw: return "涂鸦"
        }
    }
}

struct BrushColor {
    let name: String
    let ui: UIColor
    var color: Color { Color(uiColor: ui) }
}

let brushColors: [BrushColor] = [
    BrushColor(name: "薄荷", ui: UIColor(red: 0.12, green: 0.66, blue: 0.48, alpha: 1)),
    BrushColor(name: "红", ui: UIColor(red: 0.90, green: 0.22, blue: 0.20, alpha: 1)),
    BrushColor(name: "黄", ui: UIColor(red: 0.98, green: 0.78, blue: 0.12, alpha: 1)),
    BrushColor(name: "蓝", ui: UIColor(red: 0.16, green: 0.42, blue: 0.95, alpha: 1)),
    BrushColor(name: "白", ui: UIColor.white),
    BrushColor(name: "黑", ui: UIColor.black),
]

let stickerOptions = ["★", "♥", "W", "✦"]

// 涂鸦笔画（归一化坐标，按角度分别保存）
struct GraffitiStroke: Codable {
    var points: [CGPoint]
    var colorIndex: Int
    var width: Double
    var sticker: String?
}

struct Car3DPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @AppStorage("car3d.paint") private var paintIndex = 1
    @State private var angle: CarAngle = .front45
    @State private var mode: Car3DMode = .rotate
    @State private var confirm: ConfirmKind?
    @State private var brushIndex = 0
    @State private var brushSize: Double = 8
    @State private var sticker: String?
    @State private var strokes: [String: [GraffitiStroke]] = [:]
    @State private var currentStroke: GraffitiStroke?
    @State private var dragOffset: CGFloat = 0
    @State private var graffitiNote = ""

    enum ConfirmKind: Identifiable {
        case lockToggle, window(Bool), trunk
        var id: String {
            switch self {
            case .lockToggle: return "lock"
            case .window(let o): return o ? "winOpen" : "winClose"
            case .trunk: return "trunk"
            }
        }
    }

    private var car: CarState? { state.car }
    private var paint: CarPaint {
        carPaints[min(max(paintIndex, 0), carPaints.count - 1)]
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                Picker("模式", selection: $mode) {
                    ForEach(Car3DMode.allCases) { m in Text(m.title).tag(m) }
                }
                .pickerStyle(.segmented)
                carCard
                angleRow
                paintRow
                if mode == .draw {
                    brushCard
                } else if mode == .control {
                    controlHintCard
                } else {
                    statusCard
                }
                Text("车图为 AI 按实车造型生成，非官方素材。左右滑动切换角度。")
                    .font(.footnote).foregroundColor(Theme.ink3)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("3D看车")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .navigationBarBackButtonHidden(false)
        .onAppear { loadStrokes() }
        .confirmationDialog(confirmTitle, isPresented: Binding(
            get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            titleVisibility: .visible) {
            Button(confirmActionTitle) { runConfirm() }
            Button("取消", role: .cancel) { confirm = nil }
        }
    }

    // MARK: 车图卡片

    private var carCard: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { geo in
                ZStack {
                    carImageView(size: geo.size)
                    graffitiCanvas(size: geo.size)
                    if mode == .control { zoneOverlay(size: geo.size) }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .offset(x: mode == .rotate ? dragOffset * 0.25 : 0)
                .gesture(cardGesture(size: geo.size))
            }
            HStack(spacing: 6) {
                chip(car?.locked == true ? "已锁车" : "未锁车",
                     icon: car?.locked == true ? "lock.fill" : "lock.open.fill")
                chip(car?.windowOpen == true ? "车窗开" : "车窗关", icon: "macwindow")
                if car?.charging == true { chip("充电中", icon: "bolt.fill") }
                Spacer()
                Text(mode == .rotate ? "左右滑动换角度"
                     : mode == .control ? "点车门/玻璃/车尾控车"
                     : "在车身上涂鸦")
                    .font(.caption2).foregroundColor(Theme.ink3)
            }
            .padding(12)
        }
        .frame(height: 340)
        .background(scheme == .dark
                    ? Color(red: 0.07, green: 0.10, blue: 0.16)
                    : Color(red: 0.93, green: 0.95, blue: 0.96))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22)
            .stroke(Theme.stroke, lineWidth: 1))
    }

    @ViewBuilder
    private func carImageView(size: CGSize) -> some View {
        if let img = angle.image {
            let rect = fittedRect(image: img, in: size)
            ZStack {
                Image(uiImage: img).resizable().scaledToFit()
                if paint.id != 1 {
                    // 换色：multiply 混合，白车身变目标色，黑顶/玻璃/轮毂基本不变
                    paint.color.blendMode(.multiply)
                        .mask(Image(uiImage: img).resizable().scaledToFit())
                }
            }
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
            .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
        } else {
            Image(systemName: "car.fill").font(.system(size: 60))
                .foregroundColor(Theme.ink3)
                .frame(width: size.width, height: size.height)
        }
    }

    private func fittedRect(image: UIImage, in size: CGSize) -> CGRect {
        let pad: CGFloat = 18
        let avail = CGSize(width: size.width - pad * 2,
                           height: size.height - pad * 2 - 30)
        let scale = min(avail.width / image.size.width,
                        avail.height / image.size.height)
        let w = image.size.width * scale, h = image.size.height * scale
        return CGRect(x: (size.width - w) / 2, y: (size.height - 30 - h) / 2,
                      width: w, height: h)
    }

    private func graffitiCanvas(size: CGSize) -> some View {
        Canvas { ctx, _ in
            let list = (strokes[angle.title] ?? []) +
                (currentStroke.map { [$0] } ?? [])
            for s in list {
                let color = brushColors[min(max(s.colorIndex, 0),
                                             brushColors.count - 1)].color
                if let st = s.sticker, let p = s.points.first {
                    ctx.draw(Text(st).font(.system(size: 34, weight: .bold))
                        .foregroundColor(color),
                             at: CGPoint(x: p.x * size.width, y: p.y * size.height))
                } else if s.points.count > 1 {
                    var path = Path()
                    path.move(to: CGPoint(x: s.points[0].x * size.width,
                                          y: s.points[0].y * size.height))
                    for p in s.points.dropFirst() {
                        path.addLine(to: CGPoint(x: p.x * size.width,
                                                 y: p.y * size.height))
                    }
                    ctx.stroke(path, with: .color(color),
                               style: StrokeStyle(lineWidth: s.width,
                                                  lineCap: .round,
                                                  lineJoin: .round))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func zoneOverlay(size: CGSize) -> some View {
        ZStack {
            if let img = angle.image {
                let rect = fittedRect(image: img, in: size)
                ForEach(Array(angle.zones.enumerated()), id: \.offset) { _, z in
                    Button { handlePartTap(z.part) } label: {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Theme.mint.opacity(0.55), lineWidth: 1.5)
                            .background(Theme.mint.opacity(0.08))
                            .cornerRadius(10)
                    }
                    .frame(width: z.rect.width * rect.width,
                           height: z.rect.height * rect.height)
                    .position(x: rect.minX + z.rect.midX * rect.width,
                              y: rect.minY + z.rect.midY * rect.height)
                }
            }
        }
    }

    private func cardGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: mode == .draw ? 0 : 24)
            .onChanged { v in
                if mode == .rotate {
                    dragOffset = v.translation.width
                } else if mode == .draw {
                    let p = CGPoint(x: v.location.x / size.width,
                                    y: v.location.y / size.height)
                    if sticker != nil {
                        if currentStroke == nil {
                            currentStroke = GraffitiStroke(
                                points: [p], colorIndex: brushIndex,
                                width: brushSize, sticker: sticker)
                        }
                    } else if currentStroke == nil {
                        currentStroke = GraffitiStroke(
                            points: [p], colorIndex: brushIndex,
                            width: brushSize, sticker: nil)
                    } else {
                        currentStroke?.points.append(p)
                    }
                }
            }
            .onEnded { v in
                if mode == .rotate {
                    if v.translation.width < -50 { stepAngle(1) }
                    else if v.translation.width > 50 { stepAngle(-1) }
                    dragOffset = 0
                } else if mode == .draw, let s = currentStroke {
                    strokes[angle.title, default: []].append(s)
                    currentStroke = nil
                    saveStrokes()
                    graffitiNote = "涂鸦已保存"
                }
            }
    }

    private func stepAngle(_ delta: Int) {
        let all = CarAngle.allCases
        let idx = (angle.rawValue + delta + all.count) % all.count
        withAnimation(.easeInOut(duration: 0.25)) { angle = all[idx] }
    }

    private var angleRow: some View {
        HStack(spacing: 8) {
            ForEach(CarAngle.allCases) { a in
                Button { withAnimation { angle = a } } label: {
                    Text(a.title).font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .foregroundColor(angle == a ? .white : Theme.ink2)
                        .background(angle == a ? Theme.mint : Theme.tile)
                        .cornerRadius(10)
                }
            }
        }
    }

    private var paintRow: some View {
        HStack(spacing: 14) {
            ForEach(carPaints) { p in
                Button { paintIndex = p.id } label: {
                    VStack(spacing: 5) {
                        Circle().fill(p.color)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().stroke(
                                paintIndex == p.id ? Theme.mint : Theme.stroke,
                                lineWidth: paintIndex == p.id ? 2.5 : 1))
                        Text(p.name).font(.caption2)
                            .foregroundColor(paintIndex == p.id ? Theme.ink : Theme.ink3)
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("状态跟随实车：\(car?.locked == true ? "已锁车" : "未锁车") · 车窗\(car?.windowOpen == true ? "开" : "关")\(car?.charging == true ? " · 充电中" : "")")
                .font(.subheadline)
            Text("切到「交互控车」点车门锁/解锁、点玻璃升降车窗、点车尾开后备箱。")
                .font(.caption).foregroundColor(Theme.ink3)
        }
        .card()
    }

    private var controlHintCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("点车门：锁车 / 解锁")
            Text("点玻璃：升降车窗")
            Text("点车尾：开后备箱")
            Text("点车灯：暂无远程接口，仅提示")
                .foregroundColor(Theme.ink3)
        }
        .font(.subheadline)
        .card()
    }

    private var brushCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ForEach(Array(brushColors.enumerated()), id: \.offset) { i, c in
                    Button { brushIndex = i } label: {
                        Circle().fill(c.color)
                            .frame(width: 30, height: 30)
                            .overlay(Circle().stroke(
                                brushIndex == i ? Theme.mint : Theme.stroke,
                                lineWidth: brushIndex == i ? 2.5 : 1))
                    }
                }
                Spacer()
                Button(role: .destructive) {
                    strokes[angle.title] = []
                    saveStrokes()
                    graffitiNote = "涂鸦已清除"
                } label: {
                    Label("清除", systemImage: "trash").font(.caption)
                }
            }
            HStack(spacing: 10) {
                Text("画笔").font(.caption).foregroundColor(Theme.ink3)
                Slider(value: $brushSize, in: 3...24).tint(Theme.mint)
                Text("\(Int(brushSize))").font(.caption).frame(width: 26)
            }
            HStack(spacing: 10) {
                Text("贴纸").font(.caption).foregroundColor(Theme.ink3)
                ForEach(stickerOptions, id: \.self) { st in
                    Button { sticker = (sticker == st ? nil : st) } label: {
                        Text(st).font(.system(size: 20, weight: .bold))
                            .frame(width: 38, height: 34)
                            .foregroundColor(sticker == st ? .white : Theme.ink)
                            .background(sticker == st ? Theme.mint : Theme.tile)
                            .cornerRadius(10)
                    }
                }
                Spacer()
                if !graffitiNote.isEmpty {
                    Text(graffitiNote).font(.caption2)
                        .foregroundColor(Theme.ok)
                }
            }
            Text(sticker == nil ? "在车身上拖动涂鸦，自动保存（按角度分别保存）"
                                : "点车身贴上贴纸，自动保存")
                .font(.caption2).foregroundColor(Theme.ink3)
        }
        .card()
    }

    private func chip(_ text: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.caption2)
            Text(text).font(.caption)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .liquidGlass(cornerRadius: 20)
    }

    // MARK: 控车确认

    private var confirmTitle: String {
        switch confirm {
        case .lockToggle:
            return (car?.locked ?? true) ? "确认解锁车辆？" : "确认锁车？"
        case .window(let open):
            return open ? "确认打开车窗？" : "确认关闭车窗？"
        case .trunk:
            return "确认操作后备箱？请确认车后无障碍物"
        case nil:
            return ""
        }
    }
    private var confirmActionTitle: String {
        switch confirm {
        case .lockToggle: return (car?.locked ?? true) ? "解锁" : "锁车"
        case .window(let open): return open ? "开窗" : "关窗"
        case .trunk: return "开后备箱"
        case nil: return "确定"
        }
    }
    private func runConfirm() {
        let kind = confirm
        confirm = nil
        switch kind {
        case .lockToggle:
            let target = !(car?.locked ?? true)
            Task { await state.operate(.lock(target)) }
        case .window(let open):
            Task { await state.operate(.window(open: open)) }
        case .trunk:
            Task { await state.operate(.trunk(open: true)) }
        case nil:
            break
        }
    }

    private func handlePartTap(_ part: String) {
        switch part {
        case "door": confirm = .lockToggle
        case "window": confirm = .window(!(car?.windowOpen ?? false))
        case "trunk": confirm = .trunk
        case "headlight":
            state.statusText = "车灯暂无远程接口（官方指令表未核实到车灯指令）"
        default: break
        }
    }

    // MARK: 涂鸦存取

    private var strokesURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("car-graffiti.json")
    }
    private func loadStrokes() {
        if let data = try? Data(contentsOf: strokesURL),
           let decoded = try? JSONDecoder().decode(
               [String: [GraffitiStroke]].self, from: data) {
            strokes = decoded
        }
    }
    private func saveStrokes() {
        if let data = try? JSONEncoder().encode(strokes) {
            try? data.write(to: strokesURL, options: .atomic)
        }
    }
}
