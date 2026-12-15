import SwiftUI
import SceneKit

// MARK: - 自绘 3D 车模
// SceneKit 程序化建模：车身/座舱用截面放样（loft）生成流线型轿车，
// 轮毂、车灯、后视镜、门把手等均为代码搭建的几何体。
// 不使用懂车帝/官方任何模型与素材，仅参考轿跑轮廓比例自绘。
// 拖动旋转、双指缩放（SCNView 相机控制）；车漆可选；
// 锁车/车窗/充电状态在模型上有视觉变化（后视镜折叠、转向灯、
// 车窗升降、充电口呼吸灯）。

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
    CarPaint(id: 2, name: "星钻黑", ui: UIColor(red: 0.06, green: 0.07, blue: 0.08, alpha: 1)),
    CarPaint(id: 3, name: "星云粉", ui: UIColor(red: 0.92, green: 0.72, blue: 0.74, alpha: 1)),
    CarPaint(id: 4, name: "幻视白", ui: UIColor(red: 0.86, green: 0.88, blue: 0.90, alpha: 1)),
]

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

struct Car3DPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @AppStorage("car3d.paint") private var paintIndex = 0
    @State private var followCar = true
    @State private var previewUnlocked = false
    @State private var previewWindowOpen = false
    @State private var resetToken = 0
    @State private var mode: Car3DMode = .rotate
    @State private var lightsPreview = false
    @State private var confirm: ConfirmKind?
    @State private var brushIndex = 0
    @State private var brushSize: Double = 14
    @State private var sticker: String?
    @State private var clearGraffitiToken = 0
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
    private var locked: Bool {
        followCar ? (car?.locked ?? true) : !previewUnlocked
    }
    private var windowOpen: Bool {
        followCar ? (car?.windowOpen ?? false) : previewWindowOpen
    }
    private var paint: CarPaint {
        carPaints[min(max(paintIndex, 0), carPaints.count - 1)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("模式", selection: $mode) {
                ForEach(Car3DMode.allCases) { m in
                    Text(m.title).tag(m)
                }
            }
            .pickerStyle(.segmented)
            sceneCard
            paintRow
            if mode == .draw {
                brushCard
            } else if mode == .control {
                controlHintCard
            } else {
                statusCard
            }
            Text("自绘 3D 车模，非官方模型。预览开关只改变模型显示，不会控车。")
                .font(.footnote).foregroundColor(Theme.ink3)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("3D看车")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .navigationBarBackButtonHidden(false)
        .confirmationDialog(confirmTitle, isPresented: Binding(
            get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            titleVisibility: .visible) {
            Button(confirmActionTitle) { runConfirm() }
            Button("取消", role: .cancel) { confirm = nil }
        }
    }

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
        followCar = true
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
        case "door":
            confirm = .lockToggle
        case "window":
            confirm = .window(!(car?.windowOpen ?? false))
        case "trunk":
            confirm = .trunk
        case "headlight":
            lightsPreview.toggle()
            state.statusText = "车灯暂无远程接口（官方指令表未核实到车灯指令），仅模型预览"
        case "spoiler":
            state.statusText = "尾翼暂无远程接口（只有蓝牙控制）"
        default:
            break
        }
    }

    private var controlHintCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("点车门：锁车 / 解锁")
            Text("滑动玻璃：升降车窗（下滑开窗、上滑关窗）")
            Text("点车尾：开后备箱")
            Text("点车灯 / 尾翼：暂无远程接口，仅预览或提示")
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
                    clearGraffitiToken += 1
                    graffitiNote = "涂鸦已清除"
                } label: {
                    Label("清除", systemImage: "trash").font(.caption)
                }
            }
            HStack(spacing: 10) {
                Text("画笔").font(.caption).foregroundColor(Theme.ink3)
                Slider(value: $brushSize, in: 4...40)
                    .tint(Theme.mint)
                Text("\(Int(brushSize))").font(.caption)
                    .frame(width: 26)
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
            Text(sticker == nil ? "在车身上拖动涂鸦，自动保存" : "点车身贴上贴纸，自动保存")
                .font(.caption2).foregroundColor(Theme.ink3)
        }
        .card()
    }

    private var sceneCard: some View {
        ZStack(alignment: .topTrailing) {
            Car3DSceneView(paint: paint.ui, locked: locked,
                           windowOpen: windowOpen,
                           charging: car?.charging == true,
                           dark: scheme == .dark,
                           resetToken: resetToken,
                           mode: mode,
                           lightsOn: lightsPreview,
                           brushColor: brushColors[brushIndex].ui,
                           brushSize: CGFloat(brushSize),
                           sticker: sticker,
                           clearGraffitiToken: clearGraffitiToken,
                           onPartTap: handlePartTap,
                           onWindowSlide: { open in confirm = .window(open) },
                           onGraffitiSaved: { graffitiNote = "涂鸦已保存" })
                .clipShape(RoundedRectangle(cornerRadius: 22))
            Button { resetToken += 1 } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .liquidGlassCircle()
            }
            .padding(12)
            VStack {
                Spacer()
                HStack(spacing: 6) {
                    chip(locked ? "已锁车" : "未锁车",
                         icon: locked ? "lock.fill" : "lock.open.fill")
                    chip(windowOpen ? "车窗开" : "车窗关", icon: "macwindow")
                    if car?.charging == true {
                        chip("充电中", icon: "bolt.fill")
                    }
                    Spacer()
                    Text(mode == .rotate ? "拖动旋转 · 双指缩放"
                         : mode == .control ? "点按车身部件控车"
                         : "在车身上涂鸦")
                        .font(.caption2).foregroundColor(Theme.ink3)
                }
                .padding(12)
            }
        }
        .frame(minHeight: 330, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 22)
            .stroke(Theme.stroke, lineWidth: 1))
    }

    private func chip(_ text: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.caption2)
            Text(text).font(.caption)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .liquidGlass(cornerRadius: 20)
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
        VStack(spacing: 0) {
            Toggle(isOn: Binding(
                get: { !locked },
                set: { followCar = false; previewUnlocked = $0 })) {
                Label("预览解锁（后视镜展开）", systemImage: "lock.open")
                    .font(.subheadline)
            }
            .padding(.vertical, 8)
            Divider()
            Toggle(isOn: Binding(
                get: { windowOpen },
                set: { followCar = false; previewWindowOpen = $0 })) {
                Label("预览开窗（车窗降下）", systemImage: "macwindow")
                    .font(.subheadline)
            }
            .padding(.vertical, 8)
            Divider()
            HStack {
                Text(followCar ? "模型跟随实车状态" : "模型为预览状态")
                    .font(.caption).foregroundColor(Theme.ink3)
                Spacer()
                Button("跟随实车") { followCar = true }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(followCar ? Theme.ink3 : Theme.mint)
                    .disabled(followCar)
            }
            .padding(.vertical, 8)
        }
        .tint(Theme.mint)
        .card()
    }
}

// MARK: - SceneKit 视图

struct Car3DSceneView: UIViewRepresentable {
    var paint: UIColor
    var locked: Bool
    var windowOpen: Bool
    var charging: Bool
    var dark: Bool
    var resetToken: Int
    var mode: Car3DMode
    var lightsOn: Bool
    var brushColor: UIColor
    var brushSize: CGFloat
    var sticker: String?
    var clearGraffitiToken: Int
    var onPartTap: (String) -> Void
    var onWindowSlide: (Bool) -> Void
    var onGraffitiSaved: () -> Void

    func makeCoordinator() -> Car3DCoordinator { Car3DCoordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.buildScene()
        view.pointOfView = context.coordinator.cameraNode
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.backgroundColor = .clear
        let coord = context.coordinator
        coord.onPartTap = onPartTap
        coord.onWindowSlide = onWindowSlide
        coord.onGraffitiSaved = onGraffitiSaved
        coord.attachGestures(to: view)
        coord.sync(mode: mode, brushColor: brushColor, brushSize: brushSize,
                   sticker: sticker, view: view)
        coord.apply(paint: paint, locked: locked,
                    windowOpen: windowOpen, charging: charging,
                    dark: dark, lightsOn: lightsOn, animated: false)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let coord = context.coordinator
        coord.onPartTap = onPartTap
        coord.onWindowSlide = onWindowSlide
        coord.onGraffitiSaved = onGraffitiSaved
        coord.sync(mode: mode, brushColor: brushColor, brushSize: brushSize,
                   sticker: sticker, view: view)
        coord.apply(paint: paint, locked: locked,
                    windowOpen: windowOpen, charging: charging,
                    dark: dark, lightsOn: lightsOn, animated: true)
        if coord.lastResetToken != resetToken {
            coord.lastResetToken = resetToken
            coord.resetCamera(in: view)
        }
        if coord.lastClearToken != clearGraffitiToken {
            coord.lastClearToken = clearGraffitiToken
            coord.clearGraffiti()
        }
    }
}

final class Car3DCoordinator: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
    var lastResetToken = 0
    var lastClearToken = 0
    var onPartTap: ((String) -> Void)?
    var onWindowSlide: ((Bool) -> Void)?
    var onGraffitiSaved: (() -> Void)?
    private var mode: Car3DMode = .rotate
    private var brushColor: UIColor = .systemGreen
    private var brushSize: CGFloat = 14
    private var sticker: String?
    private weak var scnView: SCNView?
    private var tapRecognizer: UITapGestureRecognizer?
    private var panRecognizer: UIPanGestureRecognizer?
    private var panStartPart: String?
    private var panStartY: CGFloat = 0
    private var windowSlideFired = false
    private var lastDrawUV: CGPoint?
    private var graffitiImage: UIImage?
    private var lastPaint: UIColor?
    private var bodyPaintMat: SCNMaterial!
    private var tailMat: SCNMaterial!
    private var paintMat: SCNMaterial!
    private var groundMat: SCNMaterial!
    private var indicatorMat: SCNMaterial!
    private var drlMat: SCNMaterial!
    private var chargePortNode: SCNNode!
    private var mirrors: [(node: SCNNode, side: Float)] = []
    private var windows: [(node: SCNNode, baseY: Float)] = []
    private var handles: [(node: SCNNode, side: Float)] = []
    private var scene: SCNScene!
    var cameraNode: SCNNode!
    private var cameraHome = SCNMatrix4Identity
    private var lastLocked: Bool?
    private var lastWindowOpen: Bool?
    private var lastCharging: Bool?

    // MARK: 材质

    private func phys(_ color: UIColor, metal: CGFloat = 0.1,
                      rough: CGFloat = 0.5, emission: UIColor? = nil,
                      emissionIntensity: CGFloat = 1) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.metalness.contents = metal
        m.roughness.contents = rough
        m.clearCoat.contents = 0.65
        m.clearCoatRoughness.contents = 0.12
        m.isDoubleSided = true
        if let emission {
            m.emission.contents = emission
            m.emission.intensity = emissionIntensity
        }
        return m
    }

    // MARK: 放样几何（截面沿车长扫掠）

    private struct Section {
        var x: Float, halfWidth: Float, bottom: Float, top: Float
    }

    /// 截面轮廓（z 系数, y 系数），y 0=底 1=顶，环绕一周
    // 截面：顶部平缓、肩部外扩、腰部微收、下部内收（宽体低趴姿态）
    private let profile: [(Float, Float)] = [
        (0, 1), (0.34, 0.998), (0.62, 0.982), (0.84, 0.935), (0.965, 0.845),
        (1, 0.72), (0.995, 0.55), (0.975, 0.38), (0.93, 0.22), (0.84, 0.10),
        (0.66, 0.035), (0.40, 0.005), (0, 0),
        (-0.40, 0.005), (-0.66, 0.035), (-0.84, 0.10), (-0.93, 0.22),
        (-0.975, 0.38), (-0.995, 0.55), (-1, 0.72), (-0.965, 0.845),
        (-0.84, 0.935), (-0.62, 0.982), (-0.34, 0.998),
    ]

    private let cabinProfile: [(Float, Float)] = [
        (0, 1), (0.42, 0.995), (0.72, 0.965), (0.90, 0.88), (0.985, 0.72),
        (1, 0.5), (0.99, 0.28), (0.94, 0.10), (0.80, 0.02), (0, 0),
        (-0.80, 0.02), (-0.94, 0.10), (-0.99, 0.28), (-1, 0.5),
        (-0.985, 0.72), (-0.90, 0.88), (-0.72, 0.965), (-0.42, 0.995),
    ]

    private func loft(_ sections: [Section], topRatio: Float,
                      cabin: Bool = false) -> SCNGeometry {
        let profile = cabin ? cabinProfile : self.profile
        let ring = profile.count
        var verts: [SCNVector3] = []
        var uvs: [CGPoint] = []
        for s in sections {
            // 环绕点 + 接缝复制点（UV v 0→1，供涂鸦纹理）
            for j in 0...ring {
                let (zf, yf) = profile[j % ring]
                // 顶部收窄：y 越高 z 越向 topRatio 收
                let blend = max(0, min(1, (yf - 0.62) / 0.38))
                let zScale = 1 - blend * blend * (1 - topRatio)
                verts.append(SCNVector3(s.x,
                                        s.bottom + yf * (s.top - s.bottom),
                                        zf * zScale * s.halfWidth))
                uvs.append(CGPoint(x: CGFloat(min(max((s.x + 2.41) / 4.82, 0), 1)),
                                   y: CGFloat(j) / CGFloat(ring)))
            }
        }
        let stridePts = ring + 1
        var indices: [Int32] = []
        for i in 0..<(sections.count - 1) {
            for j in 0..<ring {
                let a = Int32(i * stridePts + j)
                let b = Int32(i * stridePts + j + 1)
                let c = Int32((i + 1) * stridePts + j)
                let d = Int32((i + 1) * stridePts + j + 1)
                indices += [a, c, b, b, c, d]
            }
        }
        // 两端封盖（扇形）
        func cap(section: Section, base: Int, flip: Bool) {
            let center = Int32(verts.count)
            verts.append(SCNVector3(section.x,
                                    (section.bottom + section.top) / 2, 0))
            uvs.append(CGPoint(x: CGFloat(min(max((section.x + 2.41) / 4.82, 0), 1)),
                               y: 0.5))
            for j in 0..<ring {
                let a = Int32(base + j)
                let b = Int32(base + j + 1)
                indices += flip ? [center, b, a] : [center, a, b]
            }
        }
        cap(section: sections[0], base: 0, flip: true)
        cap(section: sections[sections.count - 1],
            base: (sections.count - 1) * stridePts, flip: false)

        // 顶点法线（面法线平均，平滑曲面）
        var normals = [SCNVector3](repeating: SCNVector3(0, 0, 0), count: verts.count)
        for t in stride(from: 0, to: indices.count, by: 3) {
            let i0 = Int(indices[t]), i1 = Int(indices[t + 1]), i2 = Int(indices[t + 2])
            let u = verts[i1] - verts[i0], v = verts[i2] - verts[i0]
            let n = SCNVector3(u.y * v.z - u.z * v.y,
                               u.z * v.x - u.x * v.z,
                               u.x * v.y - u.y * v.x)
            for i in [i0, i1, i2] { normals[i] = normals[i] + n }
        }
        normals = normals.map { n in
            let len = sqrt(n.x * n.x + n.y * n.y + n.z * n.z)
            return len > 0 ? SCNVector3(n.x / len, n.y / len, n.z / len)
                           : SCNVector3(0, 1, 0)
        }
        let geo = SCNGeometry(
            sources: [SCNGeometrySource(vertices: verts),
                      SCNGeometrySource(normals: normals),
                      SCNGeometrySource(textureCoordinates: uvs)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        return geo
    }

    // MARK: 零件

    private func box(_ size: SCNVector3, _ pos: SCNVector3, _ mat: SCNMaterial,
                     chamfer: CGFloat = 0.01,
                     euler: SCNVector3 = SCNVector3(0, 0, 0)) -> SCNNode {
        let g = SCNBox(width: CGFloat(size.x), height: CGFloat(size.y),
                       length: CGFloat(size.z), chamferRadius: chamfer)
        g.materials = [mat]
        let n = SCNNode(geometry: g)
        n.position = pos
        n.eulerAngles = euler
        return n
    }

    private func wheel(side: Float, tireMat: SCNMaterial,
                       rimMat: SCNMaterial, darkMat: SCNMaterial) -> SCNNode {
        let group = SCNNode()
        let tire = SCNCylinder(radius: 0.355, height: 0.245)
        tire.materials = [tireMat]
        let tireNode = SCNNode(geometry: tire)
        tireNode.eulerAngles.x = .pi / 2
        group.addChildNode(tireNode)
        // 轮毂圈 + 五辐 + 轮心
        let ring = SCNTorus(ringRadius: 0.225, pipeRadius: 0.026)
        ring.materials = [rimMat]
        let ringNode = SCNNode(geometry: ring)
        ringNode.eulerAngles.x = .pi / 2
        ringNode.position.z = side * 0.105
        group.addChildNode(ringNode)
        // 刹车盘 + 荧光绿四活塞卡钳（2024 款标志性细节）
        let disc = SCNCylinder(radius: 0.17, height: 0.03)
        disc.materials = [phys(UIColor(red: 0.55, green: 0.56, blue: 0.58, alpha: 1),
                               metal: 0.9, rough: 0.35)]
        let discNode = SCNNode(geometry: disc)
        discNode.eulerAngles.x = .pi / 2
        discNode.position.z = side * 0.07
        group.addChildNode(discNode)
        let caliper = box(SCNVector3(0.09, 0.20, 0.05),
                          SCNVector3(-0.13, 0.02, side * 0.095),
                          phys(UIColor(red: 0.45, green: 0.85, blue: 0.25, alpha: 1),
                               metal: 0.2, rough: 0.4),
                          chamfer: 0.02)
        group.addChildNode(caliper)
        for i in 0..<5 {
            for off: Float in [-0.09, 0.09] {
                let spoke = box(SCNVector3(0.038, 0.44, 0.035),
                                SCNVector3(0, 0, side * 0.11), rimMat, chamfer: 0.01)
                spoke.eulerAngles.z = Float(i) * .pi / 5 + off
                group.addChildNode(spoke)
            }
        }
        let hub = SCNCylinder(radius: 0.055, height: 0.05)
        hub.materials = [darkMat]
        let hubNode = SCNNode(geometry: hub)
        hubNode.eulerAngles.x = .pi / 2
        hubNode.position.z = side * 0.11
        group.addChildNode(hubNode)
        return group
    }

    // MARK: 场景搭建

    func buildScene() -> SCNScene {
        scene = SCNScene()
        scene.lightingEnvironment.contents = UIColor(red: 0.75, green: 0.82, blue: 0.90, alpha: 1)
        let root = scene.rootNode

        paintMat = phys(carPaints[0].ui, metal: 0.35, rough: 0.24)
        // 车身单独材质：diffuse = 车漆色 + 涂鸦层合成纹理
        bodyPaintMat = phys(carPaints[0].ui, metal: 0.35, rough: 0.24)
        loadGraffiti()
        let glassMat = phys(UIColor(red: 0.05, green: 0.08, blue: 0.11, alpha: 1),
                            metal: 0.4, rough: 0.12)
        let windowMat = phys(UIColor(red: 0.45, green: 0.62, blue: 0.72, alpha: 0.85),
                             metal: 0.3, rough: 0.08)
        windowMat.transparency = 0.82
        let darkMat = phys(UIColor(red: 0.08, green: 0.09, blue: 0.10, alpha: 1),
                           metal: 0.2, rough: 0.6)
        let tireMat = phys(UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1),
                           metal: 0, rough: 0.95)
        let rimMat = phys(UIColor(red: 0.72, green: 0.74, blue: 0.76, alpha: 1),
                          metal: 0.9, rough: 0.28)
        let chromeMat = phys(UIColor(red: 0.85, green: 0.87, blue: 0.88, alpha: 1),
                             metal: 1, rough: 0.15)
        drlMat = phys(UIColor.white, metal: 0.1, rough: 0.3,
                      emission: UIColor(red: 0.85, green: 0.93, blue: 1, alpha: 1),
                      emissionIntensity: 0.7)
        tailMat = phys(UIColor(red: 0.45, green: 0.04, blue: 0.05, alpha: 1),
                           metal: 0.1, rough: 0.3,
                           emission: UIColor(red: 1, green: 0.12, blue: 0.14, alpha: 1),
                           emissionIntensity: 0.9)
        indicatorMat = phys(UIColor(red: 0.5, green: 0.3, blue: 0.05, alpha: 1),
                            metal: 0.1, rough: 0.4,
                            emission: UIColor(red: 1, green: 0.62, blue: 0.1, alpha: 1),
                            emissionIntensity: 0.05)

        let car = SCNNode()
        root.addChildNode(car)

        // 下车身（车头 +x）
        // 2024 款阿尔法 S5 真车比例：长 4.82 / 宽 1.93 / 高 1.48 / 轴距 2.90
        let bodySections: [Section] = [
            .init(x: -2.41, halfWidth: 0.62, bottom: 0.42, top: 0.88),
            .init(x: -2.36, halfWidth: 0.84, bottom: 0.32, top: 0.97),
            .init(x: -2.20, halfWidth: 0.93, bottom: 0.26, top: 1.03),
            .init(x: -1.95, halfWidth: 0.960, bottom: 0.22, top: 1.06),
            .init(x: -1.60, halfWidth: 0.965, bottom: 0.20, top: 1.05),
            .init(x: -1.20, halfWidth: 0.945, bottom: 0.19, top: 1.03),
            .init(x: -0.60, halfWidth: 0.935, bottom: 0.185, top: 1.02),
            .init(x: 0.00, halfWidth: 0.930, bottom: 0.185, top: 1.015),
            .init(x: 0.60, halfWidth: 0.930, bottom: 0.185, top: 1.005),
            .init(x: 1.10, halfWidth: 0.935, bottom: 0.19, top: 0.985),
            .init(x: 1.47, halfWidth: 0.950, bottom: 0.20, top: 0.955),
            .init(x: 1.85, halfWidth: 0.935, bottom: 0.22, top: 0.905),
            .init(x: 2.15, halfWidth: 0.885, bottom: 0.27, top: 0.835),
            .init(x: 2.35, halfWidth: 0.780, bottom: 0.34, top: 0.755),
            .init(x: 2.41, halfWidth: 0.600, bottom: 0.44, top: 0.700),
        ]
        let bodyGeo = loft(bodySections, topRatio: 0.88)
        bodyGeo.materials = [bodyPaintMat]
        let bodyNode = SCNNode(geometry: bodyGeo)
        bodyNode.name = "body"
        car.addChildNode(bodyNode)

        // 座舱（玻璃）+ 车顶（车漆）
        let cabinSections: [Section] = [
            .init(x: -2.18, halfWidth: 0.52, bottom: 0.98, top: 1.045),
            .init(x: -1.95, halfWidth: 0.63, bottom: 0.98, top: 1.13),
            .init(x: -1.60, halfWidth: 0.705, bottom: 0.98, top: 1.25),
            .init(x: -1.20, halfWidth: 0.755, bottom: 0.98, top: 1.36),
            .init(x: -0.80, halfWidth: 0.785, bottom: 0.98, top: 1.435),
            .init(x: -0.35, halfWidth: 0.795, bottom: 0.98, top: 1.475),
            .init(x: 0.10, halfWidth: 0.79, bottom: 0.98, top: 1.465),
            .init(x: 0.50, halfWidth: 0.77, bottom: 0.97, top: 1.40),
            .init(x: 0.85, halfWidth: 0.725, bottom: 0.96, top: 1.27),
            .init(x: 1.12, halfWidth: 0.64, bottom: 0.95, top: 1.12),
            .init(x: 1.30, halfWidth: 0.48, bottom: 0.94, top: 1.015),
        ]
        let cabinGeo = loft(cabinSections, topRatio: 0.72, cabin: true)
        cabinGeo.materials = [glassMat]
        car.addChildNode(SCNNode(geometry: cabinGeo))

        let roofSections: [Section] = [
            .init(x: -1.55, halfWidth: 0.46, bottom: 1.26, top: 1.315),
            .init(x: -1.05, halfWidth: 0.53, bottom: 1.385, top: 1.435),
            .init(x: -0.45, halfWidth: 0.555, bottom: 1.44, top: 1.485),
            .init(x: 0.08, halfWidth: 0.545, bottom: 1.435, top: 1.48),
            .init(x: 0.48, halfWidth: 0.50, bottom: 1.375, top: 1.42),
        ]
        let roofGeo = loft(roofSections, topRatio: 0.80, cabin: true)
        roofGeo.materials = [glassMat]
        car.addChildNode(SCNNode(geometry: roofGeo))

        // 车轮 + 轮拱
        for wx: Float in [1.47, -1.43] {
            for side: Float in [1, -1] {
                let w = wheel(side: side, tireMat: tireMat,
                              rimMat: rimMat, darkMat: darkMat)
                w.position = SCNVector3(wx, 0.355, side * 0.815)
                car.addChildNode(w)
                let archBack = SCNCylinder(radius: 0.425, height: 0.02)
                archBack.materials = [darkMat]
                let archBackNode = SCNNode(geometry: archBack)
                archBackNode.eulerAngles.x = .pi / 2
                archBackNode.position = SCNVector3(wx, 0.37, side * 0.918)
                car.addChildNode(archBackNode)
                let arch = SCNTorus(ringRadius: 0.42, pipeRadius: 0.028)
                arch.materials = [darkMat]
                let archNode = SCNNode(geometry: arch)
                archNode.eulerAngles.x = .pi / 2
                archNode.position = SCNVector3(wx, 0.37, side * 0.945)
                car.addChildNode(archNode)
            }
        }

        // 前脸（2024 款）：封闭格栅、风刃大灯、回旋镖日行灯、
        // 熏黑"笑脸"下包围连两侧导流槽、槽端竖状灯带
        for side: Float in [1, -1] {
            // 大灯熏黑底座（细长三角，贴合车头曲面）
            let housing = box(SCNVector3(0.34, 0.105, 0.46),
                              SCNVector3(2.22, 0.74, side * 0.55), darkMat,
                              chamfer: 0.04,
                              euler: SCNVector3(0, side * -0.42, side * 0.05))
            housing.name = "headlight"
            car.addChildNode(housing)
            // 回旋镖日行灯：上沿长条 + 外侧下折
            let drlTop = box(SCNVector3(0.05, 0.028, 0.44),
                             SCNVector3(2.34, 0.785, side * 0.52), drlMat,
                             chamfer: 0.012,
                             euler: SCNVector3(0, side * -0.42, 0))
            drlTop.name = "headlight"
            car.addChildNode(drlTop)
            let drlDrop = box(SCNVector3(0.05, 0.13, 0.03),
                              SCNVector3(2.26, 0.72, side * 0.755), drlMat,
                              chamfer: 0.012,
                              euler: SCNVector3(0, side * -0.42, side * -0.25))
            drlDrop.name = "headlight"
            car.addChildNode(drlDrop)
            // 风刃灯珠阵列（三颗透镜点）
            for k in 0..<3 {
                let lens = box(SCNVector3(0.04, 0.045, 0.07),
                               SCNVector3(2.33 - Float(k) * 0.055, 0.72,
                                          side * (0.42 + Float(k) * 0.13)), drlMat,
                               chamfer: 0.015,
                               euler: SCNVector3(0, side * -0.42, 0))
                lens.name = "headlight"
                car.addChildNode(lens)
            }
            // 导流槽竖状灯带
            car.addChildNode(box(SCNVector3(0.05, 0.20, 0.035),
                                 SCNVector3(2.30, 0.47, side * 0.72), drlMat,
                                 chamfer: 0.015,
                                 euler: SCNVector3(0, side * -0.35, 0)))
            car.addChildNode(box(SCNVector3(0.06, 0.05, 0.16),
                                 SCNVector3(2.28, 0.60, side * 0.68), indicatorMat,
                                 chamfer: 0.02,
                                 euler: SCNVector3(0, side * -0.38, 0)))
            car.addChildNode(box(SCNVector3(0.06, 0.05, 0.18),
                                 SCNVector3(-2.36, 0.80, side * 0.70), indicatorMat,
                                 chamfer: 0.02))
        }
        // 笑脸下包围 + 主动进气口
        car.addChildNode(box(SCNVector3(0.16, 0.26, 1.30),
                             SCNVector3(2.30, 0.44, 0), darkMat, chamfer: 0.07))
        car.addChildNode(box(SCNVector3(0.05, 0.07, 0.95),
                             SCNVector3(2.38, 0.40, 0),
                             phys(UIColor(red: 0.16, green: 0.17, blue: 0.18, alpha: 1),
                                  metal: 0.3, rough: 0.5), chamfer: 0.03))
        // 尾部：分段阵列贯穿尾灯 + 中央发光标识点 + 扩散器
        for k in -4...4 {
            let seg = box(SCNVector3(0.05, 0.055, 0.145),
                          SCNVector3(-2.40 + abs(Float(k)) * 0.012, 0.90,
                                     Float(k) * 0.165), tailMat, chamfer: 0.02)
            seg.name = "headlight"
            car.addChildNode(seg)
        }
        let logoDot = SCNSphere(radius: 0.035)
        logoDot.materials = [drlMat]
        let logoNode = SCNNode(geometry: logoDot)
        logoNode.scale = SCNVector3(0.5, 1, 1.4)
        logoNode.position = SCNVector3(-2.41, 0.90, 0)
        car.addChildNode(logoNode)
        car.addChildNode(box(SCNVector3(0.12, 0.20, 1.35),
                             SCNVector3(-2.34, 0.44, 0), darkMat, chamfer: 0.05))
        for k in -2...2 {
            car.addChildNode(box(SCNVector3(0.10, 0.14, 0.025),
                                 SCNVector3(-2.38, 0.40, Float(k) * 0.22), darkMat,
                                 chamfer: 0.008,
                                 euler: SCNVector3(0, 0, -0.18)))
        }

        // 侧面：裙边、门缝、门把手、侧窗、后视镜
        for side: Float in [1, -1] {
            car.addChildNode(box(SCNVector3(2.05, 0.13, 0.05),
                                 SCNVector3(0, 0.24, side * 0.925), darkMat,
                                 chamfer: 0.02))
            // 银色窗框饰条（悬浮车顶）+ 抛物线腰线
            car.addChildNode(box(SCNVector3(2.30, 0.022, 0.02),
                                 SCNVector3(-0.28, 1.005, side * 0.825), chromeMat,
                                 chamfer: 0.008,
                                 euler: SCNVector3(0, 0, 0.018)))
            car.addChildNode(box(SCNVector3(2.90, 0.016, 0.014),
                                 SCNVector3(-0.15, 0.80, side * 0.952), chromeMat,
                                 chamfer: 0.006,
                                 euler: SCNVector3(0, 0, 0.035)))
            // 车门点按热区（近乎透明，只为命中检测）
            let doorHit = box(SCNVector3(2.0, 0.62, 0.02),
                              SCNVector3(-0.45, 0.63, side * 0.955),
                              phys(UIColor.white, metal: 0, rough: 1),
                              chamfer: 0.01)
            doorHit.opacity = 0.01
            doorHit.name = "door"
            car.addChildNode(doorHit)
            for seamX: Float in [0.72, -0.38, -1.42] {
                car.addChildNode(box(SCNVector3(0.018, 0.60, 0.012),
                                     SCNVector3(seamX, 0.63, side * 0.95), darkMat,
                                     chamfer: 0.004))
            }
            for handleX: Float in [-0.20, -1.22] {
                let h = box(SCNVector3(0.22, 0.026, 0.025),
                            SCNVector3(handleX, 0.92, side * 0.945), chromeMat,
                            chamfer: 0.012)
                car.addChildNode(h)
                handles.append((h, side))
            }
            // 侧窗（可升降）：前窗 + 后窗，略向内倾
            for (winX, winW) in [(Float(0.28), Float(0.80)), (Float(-0.82), Float(0.86))] {
                let win = box(SCNVector3(winW, 0.33, 0.018),
                              SCNVector3(winX, 1.22, side * 0.79), windowMat,
                              chamfer: 0.03,
                              euler: SCNVector3(side * -0.16, 0, 0))
                win.name = "window"
                car.addChildNode(win)
                windows.append((win, 1.22))
            }
            // 后视镜（枢轴在底座，锁车折叠）
            let mirror = SCNNode()
            mirror.position = SCNVector3(0.86, 1.07, side * 0.85)
            mirror.addChildNode(box(SCNVector3(0.05, 0.04, 0.16),
                                    SCNVector3(0, 0, side * 0.07), darkMat,
                                    chamfer: 0.015))
            let housing = box(SCNVector3(0.20, 0.115, 0.09),
                              SCNVector3(-0.02, 0.045, side * 0.17), paintMat,
                              chamfer: 0.035)
            mirror.addChildNode(housing)
            mirror.addChildNode(box(SCNVector3(0.015, 0.09, 0.07),
                                    SCNVector3(-0.125, 0.045, side * 0.17), glassMat,
                                    chamfer: 0.01))
            car.addChildNode(mirror)
            mirrors.append((mirror, side))
        }

        // 尾翼（鸭尾小翼）+ 后备箱点按热区
        let spoiler = box(SCNVector3(0.34, 0.03, 1.22),
                          SCNVector3(-2.24, 1.02, 0), darkMat, chamfer: 0.015,
                          euler: SCNVector3(0, 0, 0.10))
        spoiler.name = "spoiler"
        car.addChildNode(spoiler)
        for side: Float in [1, -1] {
            let post = box(SCNVector3(0.06, 0.10, 0.05),
                           SCNVector3(-2.18, 0.98, side * 0.45), darkMat,
                           chamfer: 0.01)
            post.name = "spoiler"
            car.addChildNode(post)
        }
        let trunkHit = box(SCNVector3(0.05, 0.55, 1.25),
                           SCNVector3(-2.42, 0.68, 0),
                           phys(UIColor.white, metal: 0, rough: 1),
                           chamfer: 0.01)
        trunkHit.opacity = 0.01
        trunkHit.name = "trunk"
        car.addChildNode(trunkHit)

        // 充电口（左后翼子板，充电时薄荷呼吸灯）
        let portMat = phys(UIColor(red: 0.1, green: 0.12, blue: 0.13, alpha: 1),
                           metal: 0.3, rough: 0.4,
                           emission: UIColor(red: 0.16, green: 0.75, blue: 0.56, alpha: 1),
                           emissionIntensity: 0)
        let port = SCNCylinder(radius: 0.055, height: 0.025)
        port.materials = [portMat]
        chargePortNode = SCNNode(geometry: port)
        chargePortNode.eulerAngles.x = .pi / 2
        chargePortNode.position = SCNVector3(-1.92, 0.86, 0.95)
        car.addChildNode(chargePortNode)

        // 地面展台 + 薄荷光圈
        groundMat = phys(UIColor(red: 0.90, green: 0.91, blue: 0.92, alpha: 1),
                         metal: 0, rough: 0.95)
        let ground = SCNCylinder(radius: 3.7, height: 0.04)
        ground.materials = [groundMat]
        let groundNode = SCNNode(geometry: ground)
        groundNode.position.y = -0.02
        root.addChildNode(groundNode)
        let ringMat = phys(UIColor(red: 0.12, green: 0.66, blue: 0.48, alpha: 1),
                           metal: 0.1, rough: 0.4,
                           emission: UIColor(red: 0.12, green: 0.66, blue: 0.48, alpha: 1),
                           emissionIntensity: 0.35)
        let ring = SCNTorus(ringRadius: 3.25, pipeRadius: 0.014)
        ring.materials = [ringMat]
        let ringNode = SCNNode(geometry: ring)
        ringNode.position.y = 0.012
        root.addChildNode(ringNode)

        // 灯光
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 430
        root.addChildNode(ambient)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1150
        sun.light?.castsShadow = true
        sun.light?.shadowRadius = 7
        sun.light?.shadowMapSize = CGSize(width: 1024, height: 1024)
        sun.light?.orthographicScale = 4.2
        sun.light?.zNear = 1
        sun.light?.zFar = 20
        sun.position = SCNVector3(4.5, 6.5, 3.5)
        sun.look(at: SCNVector3(0, 0.5, 0))
        root.addChildNode(sun)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .directional
        fill.light?.intensity = 380
        fill.position = SCNVector3(-5, 3, -4)
        fill.look(at: SCNVector3(0, 0.6, 0))
        root.addChildNode(fill)

        // 相机
        cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 37
        cameraNode.camera?.zNear = 0.1
        cameraNode.camera?.zFar = 60
        cameraNode.position = SCNVector3(5.3, 1.95, 5.1)
        cameraNode.look(at: SCNVector3(0, 0.62, 0))
        root.addChildNode(cameraNode)
        cameraHome = cameraNode.transform

        return scene
    }

    func resetCamera(in view: SCNView) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.45
        cameraNode.transform = cameraHome
        view.pointOfView = cameraNode
        SCNTransaction.commit()
    }

    // MARK: 状态应用

    func apply(paint: UIColor, locked: Bool, windowOpen: Bool,
               charging: Bool, dark: Bool, lightsOn: Bool, animated: Bool) {
        paintMat.diffuse.contents = paint
        if lastPaint != paint {
            lastPaint = paint
            refreshBodyTexture()
        }
        scene.lightingEnvironment.intensity = dark ? 0.55 : 0.9
        scene.background.contents = dark
            ? UIColor(red: 0.07, green: 0.10, blue: 0.14, alpha: 1)
            : UIColor(red: 0.93, green: 0.95, blue: 0.96, alpha: 1)
        groundMat.diffuse.contents = dark
            ? UIColor(red: 0.13, green: 0.15, blue: 0.17, alpha: 1)
            : UIColor(red: 0.90, green: 0.91, blue: 0.92, alpha: 1)

        let stateChanged = lastLocked != locked || lastWindowOpen != windowOpen
        SCNTransaction.begin()
        SCNTransaction.animationDuration = (animated && stateChanged) ? 0.5 : 0
        // 锁车：后视镜折叠、把手收回、转向灯灭、日行灯变暗；解锁反之
        for (node, side) in mirrors {
            node.eulerAngles.y = locked ? side * 1.15 : 0
        }
        for (node, side) in handles {
            node.position.z = side * (locked ? 0.945 : 0.968)
        }
        indicatorMat.emission.intensity = locked ? 0.05 : 1.6
        drlMat.emission.intensity = lightsOn ? 2.6 : (locked ? 0.45 : 1.5)
        tailMat.emission.intensity = lightsOn ? 2.2 : 0.9
        // 车窗升降
        for (node, baseY) in windows {
            node.position.y = windowOpen ? baseY - 0.27 : baseY
        }
        SCNTransaction.commit()
        lastLocked = locked
        lastWindowOpen = windowOpen

        // 充电口呼吸灯
        if lastCharging != charging {
            lastCharging = charging
            chargePortNode.removeAllActions()
            if let mat = chargePortNode.geometry?.materials.first {
                if charging {
                    mat.emission.intensity = 1.4
                    let pulse = SCNAction.sequence([
                        .fadeOpacity(to: 0.45, duration: 0.8),
                        .fadeOpacity(to: 1.0, duration: 0.8),
                    ])
                    chargePortNode.runAction(.repeatForever(pulse))
                } else {
                    mat.emission.intensity = 0
                    chargePortNode.opacity = 1
                }
            }
        }
    }
    // MARK: 交互手势（控车点按 / 滑动玻璃 / 涂鸦）

    func sync(mode: Car3DMode, brushColor: UIColor, brushSize: CGFloat,
              sticker: String?, view: SCNView) {
        self.mode = mode
        self.brushColor = brushColor
        self.brushSize = brushSize
        self.sticker = sticker
        view.allowsCameraControl = (mode == .rotate)
        tapRecognizer?.isEnabled = (mode != .rotate)
        panRecognizer?.isEnabled = (mode != .rotate)
    }

    func attachGestures(to view: SCNView) {
        scnView = view
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        view.addGestureRecognizer(tap)
        tapRecognizer = tap
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delegate = self
        view.addGestureRecognizer(pan)
        panRecognizer = pan
    }

    private func hitPart(at point: CGPoint) -> (part: String, uv: CGPoint)? {
        guard let view = scnView else { return nil }
        let hits = view.hitTest(point, options: [
            SCNHitTestOption.searchMode:
                NSNumber(value: SCNHitTestSearchMode.all.rawValue),
            SCNHitTestOption.ignoreHiddenNodes: true,
        ])
        var candidates: [(part: String, uv: CGPoint)] = []
        for hit in hits {
            var node: SCNNode? = hit.node
            while let n = node {
                if let name = n.name,
                   ["headlight", "door", "window", "trunk", "spoiler", "body"]
                    .contains(name) {
                    candidates.append((name, hit.textureCoordinates(withMappingChannel: 0)))
                    break
                }
                node = n.parent
            }
        }
        // 涂鸦模式优先车身（车门热区在侧面会挡住车身），控车模式优先部件
        if mode == .draw {
            return candidates.first { $0.part == "body" } ?? candidates.first
        }
        return candidates.first { $0.part != "body" } ?? candidates.first
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let view = scnView else { return }
        let point = gesture.location(in: view)
        switch mode {
        case .rotate:
            break
        case .control:
            if let hit = hitPart(at: point), hit.part != "body" {
                onPartTap?(hit.part)
            }
        case .draw:
            if let hit = hitPart(at: point), hit.part == "body" {
                if let sticker {
                    stampSticker(sticker, at: hit.uv)
                } else {
                    drawSegment(from: hit.uv, to: hit.uv)
                    saveGraffiti()
                }
            }
        }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let view = scnView, mode != .rotate else { return }
        let point = gesture.location(in: view)
        switch gesture.state {
        case .began:
            panStartY = point.y
            windowSlideFired = false
            lastDrawUV = nil
            panStartPart = hitPart(at: point)?.part
            if mode == .draw, sticker == nil,
               let hit = hitPart(at: point), hit.part == "body" {
                lastDrawUV = hit.uv
                drawSegment(from: hit.uv, to: hit.uv)
            }
        case .changed:
            if mode == .control, panStartPart == "window", !windowSlideFired {
                let dy = point.y - panStartY
                if dy > 42 {
                    windowSlideFired = true
                    onWindowSlide?(true)    // 下滑开窗
                } else if dy < -42 {
                    windowSlideFired = true
                    onWindowSlide?(false)   // 上滑关窗
                }
            } else if mode == .draw, sticker == nil,
                      let hit = hitPart(at: point), hit.part == "body" {
                if let last = lastDrawUV {
                    drawSegment(from: last, to: hit.uv)
                }
                lastDrawUV = hit.uv
            }
        case .ended, .cancelled:
            if mode == .draw, sticker == nil, lastDrawUV != nil {
                saveGraffiti()
            }
            panStartPart = nil
            lastDrawUV = nil
        default:
            break
        }
    }

    // MARK: 涂鸦纹理（车漆底色 + 透明涂鸦层，本地保存）

    private var rendererFormat: UIGraphicsImageRendererFormat {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = false
        return f
    }

    private var graffitiURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("car3d-graffiti.png")
    }

    private func loadGraffiti() {
        if let data = try? Data(contentsOf: graffitiURL) {
            graffitiImage = UIImage(data: data)
        }
    }

    private func refreshBodyTexture() {
        let size = CGSize(width: 1024, height: 512)
        let img = UIGraphicsImageRenderer(size: size, format: rendererFormat).image { ctx in
            (lastPaint ?? carPaints[0].ui).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            graffitiImage?.draw(in: CGRect(origin: .zero, size: size))
        }
        bodyPaintMat.diffuse.contents = img
    }

    private func texPoint(_ uv: CGPoint) -> CGPoint {
        CGPoint(x: uv.x * 1024, y: (1 - uv.y) * 512)
    }

    private func drawSegment(from a: CGPoint, to b: CGPoint) {
        // 跨接缝的大跳变不连线，避免横贯车身
        if abs(a.x - b.x) > 0.5 || abs(a.y - b.y) > 0.5 { return }
        let size = CGSize(width: 1024, height: 512)
        graffitiImage = UIGraphicsImageRenderer(size: size, format: rendererFormat).image { ctx in
            graffitiImage?.draw(in: CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext
            cg.setStrokeColor(brushColor.cgColor)
            cg.setLineWidth(brushSize)
            cg.setLineCap(.round)
            cg.move(to: texPoint(a))
            cg.addLine(to: texPoint(b))
            cg.strokePath()
        }
        refreshBodyTexture()
    }

    private func stampSticker(_ text: String, at uv: CGPoint) {
        let size = CGSize(width: 1024, height: 512)
        graffitiImage = UIGraphicsImageRenderer(size: size, format: rendererFormat).image { _ in
            graffitiImage?.draw(in: CGRect(origin: .zero, size: size))
            let font = UIFont.systemFont(ofSize: 72, weight: .heavy)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: brushColor,
            ]
            let str = text as NSString
            let ts = str.size(withAttributes: attrs)
            let p = texPoint(uv)
            str.draw(at: CGPoint(x: p.x - ts.width / 2, y: p.y - ts.height / 2),
                     withAttributes: attrs)
        }
        refreshBodyTexture()
        saveGraffiti()
    }

    private func saveGraffiti() {
        if let data = graffitiImage?.pngData() {
            try? data.write(to: graffitiURL, options: .atomic)
        }
        onGraffitiSaved?()
    }

    func clearGraffiti() {
        graffitiImage = nil
        try? FileManager.default.removeItem(at: graffitiURL)
        refreshBodyTexture()
    }

}

private extension SCNVector3 {
    static func + (a: SCNVector3, b: SCNVector3) -> SCNVector3 {
        SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z)
    }
    static func - (a: SCNVector3, b: SCNVector3) -> SCNVector3 {
        SCNVector3(a.x - b.x, a.y - b.y, a.z - b.z)
    }
}
