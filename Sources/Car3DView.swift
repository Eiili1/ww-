import SwiftUI
import SceneKit

// MARK: - 真 3D 看车（SceneKit 程序化建模，按 24 款阿尔法 S5 尺寸 4820×1930×1480、轴距 2900）
// 手指上下左右拖动跟随旋转（带惯性），双指缩放；
// 交互控车融合在车模上：点车门锁/解锁、点/滑玻璃升降车窗、点车尾开后备箱、点车灯提示；
// 涂鸦直接画在车身表面（3D 笔触点贴在车身上，旋转跟随，持久化）；
// 换色改车漆材质颜色（清漆层），不糊、不 multiply。

struct CarPaint: Identifiable {
    let id: Int
    let name: String
    let ui: UIColor
    var color: Color { Color(uiColor: ui) }
}

// 2024 款阿尔法 S5 原厂车色
let carPaints: [CarPaint] = [
    CarPaint(id: 0, name: "冰灰", ui: UIColor(red: 0.58, green: 0.62, blue: 0.67, alpha: 1)),
    CarPaint(id: 1, name: "极狐白", ui: UIColor(red: 0.94, green: 0.95, blue: 0.96, alpha: 1)),
    CarPaint(id: 2, name: "星钻黑", ui: UIColor(red: 0.10, green: 0.11, blue: 0.13, alpha: 1)),
    CarPaint(id: 3, name: "星云粉", ui: UIColor(red: 0.92, green: 0.72, blue: 0.74, alpha: 1)),
    CarPaint(id: 4, name: "幻视白", ui: UIColor(red: 0.85, green: 0.88, blue: 0.91, alpha: 1)),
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

// 涂鸦 3D 笔触点（车身表面坐标，持久化）
struct GraffitiPoint3D: Codable {
    var x: Double; var y: Double; var z: Double
    var nx: Double; var ny: Double; var nz: Double
    var colorIndex: Int
    var radius: Double
    var sticker: String?
}

struct Car3DPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("car3d.paint") private var paintIndex = 1
    @State private var mode: Car3DMode = .rotate
    @State private var confirm: ConfirmKind?
    @State private var brushIndex = 0
    @State private var brushSize: Double = 8
    @State private var sticker: String?
    @State private var graffitiNote = ""
    @State private var clearToken = 0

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

    // 整页沉浸：车模全屏铺满（背景展台全屏），隐藏导航栏与底部标签栏，
    // 返回 / 模式 / 颜色 / 状态芯片全部液态玻璃悬浮在车模上。
    var body: some View {
        ZStack {
            CarSceneView(paint: paint.ui,
                         dark: scheme == .dark,
                         mode: mode,
                         brushIndex: brushIndex,
                         brushSize: brushSize,
                         sticker: sticker,
                         locked: car?.locked ?? true,
                         windowOpen: car?.windowOpen ?? false,
                         charging: car?.charging ?? false,
                         clearToken: clearToken,
                         onPartTap: { handlePartTap($0) },
                         onWindowSwipe: { open in confirm = .window(open) },
                         onGraffitiSaved: { graffitiNote = "涂鸦已保存" })
                .ignoresSafeArea()
            VStack(spacing: 10) {
                topBar
                modeBar
                Spacer().allowsHitTesting(false)
                statusChips.allowsHitTesting(false)
                bottomPanel
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden(true)
        .onAppear { state.immersive3D = true }
        .onDisappear { state.immersive3D = false }
        .confirmationDialog(confirmTitle, isPresented: Binding(
            get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            titleVisibility: .visible) {
            Button(confirmActionTitle) { runConfirm() }
            Button("取消", role: .cancel) { confirm = nil }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.ink)
                    .frame(width: 44, height: 44)
                    .liquidGlassCircle()
            }
            Text("3D看车")
                .font(.headline)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .liquidGlass(cornerRadius: 22)
            Spacer()
            Text(mode == .rotate ? "拖动旋转 · 双指缩放"
                 : mode == .control ? "点车门/玻璃/车尾控车"
                 : "在车身上涂鸦")
                .font(.caption)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .liquidGlass(cornerRadius: 18)
        }
    }

    private var modeBar: some View {
        GlassGroup {
            HStack(spacing: 6) {
                ForEach(Car3DMode.allCases) { m in
                    Button { mode = m } label: {
                        Text(m.title)
                            .font(.subheadline.weight(mode == m ? .semibold : .regular))
                            .foregroundColor(mode == m ? .white : Theme.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .liquidGlass(cornerRadius: 20,
                                         tint: mode == m ? Theme.mint : nil,
                                         interactive: true)
                    }
                }
            }
        }
    }

    private var statusChips: some View {
        HStack(spacing: 6) {
            chip(car?.locked == true ? "已锁车" : "未锁车",
                 icon: car?.locked == true ? "lock.fill" : "lock.open.fill")
            chip(car?.windowOpen == true ? "车窗开" : "车窗关", icon: "macwindow")
            if car?.charging == true { chip("充电中", icon: "bolt.fill") }
            Spacer()
        }
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            paintRow
            if mode == .draw {
                brushControls
            } else if mode == .control {
                Text("点车门锁/解锁 · 点玻璃或上下滑升降车窗 · 点车尾开后备箱 · 点车灯暂无远程接口")
                    .font(.caption).foregroundColor(Theme.ink2)
            } else {
                Text("状态跟随实车：锁车折叠后视镜、车窗开侧窗降下。切「交互控车」直接点车模控车。")
                    .font(.caption).foregroundColor(Theme.ink2)
            }
        }
        .padding(14)
        .liquidGlass(cornerRadius: 24)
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
    }

    private var brushControls: some View {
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
                    clearToken += 1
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
                    Text(graffitiNote).font(.caption2).foregroundColor(Theme.ok)
                }
            }
        }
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
        case .lockToggle: return (car?.locked ?? true) ? "确认解锁车辆？" : "确认锁车？"
        case .window(let open): return open ? "确认打开车窗？" : "确认关闭车窗？"
        case .trunk: return "确认操作后备箱？请确认车后无障碍物"
        case nil: return ""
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
        case nil: break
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
}

// MARK: - SceneKit 视图

struct CarSceneView: UIViewRepresentable {
    var paint: UIColor
    var dark: Bool
    var mode: Car3DMode
    var brushIndex: Int
    var brushSize: Double
    var sticker: String?
    var locked: Bool
    var windowOpen: Bool
    var charging: Bool
    var clearToken: Int
    var onPartTap: (String) -> Void
    var onWindowSwipe: (Bool) -> Void
    var onGraffitiSaved: () -> Void

    func makeCoordinator() -> CarSceneCoordinator { CarSceneCoordinator() }

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.antialiasingMode = .multisampling4X
        v.preferredFramesPerSecond = 60
        v.allowsCameraControl = false
        context.coordinator.setup(view: v)
        context.coordinator.apply(self)
        return v
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.apply(self)
    }
}

final class CarSceneCoordinator: NSObject, UIGestureRecognizerDelegate {
    private weak var view: SCNView?
    private let scene = SCNScene()
    private let cameraNode = SCNNode()
    private let carNode = SCNNode()
    private var bodyMaterial = SCNMaterial()
    private var mirrorL: SCNNode?
    private var mirrorR: SCNNode?
    private var sideGlassL: SCNNode?
    private var sideGlassR: SCNNode?
    private var chargeLight: SCNNode?
    private var graffitiNode = SCNNode()

    private var yaw: Float = 0.65          // 水平角
    private var pitch: Float = 0.32        // 俯仰（相机高度角）
    private var distance: Float = 9.8
    private var velYaw: Float = 0
    private var velPitch: Float = 0
    private var displayLink: CADisplayLink?
    private var lastPanPoint: CGPoint = .zero
    private var panStartPart: String?
    private var panStartPoint: CGPoint = .zero
    private var drawing = false
    private var lastDrawPoint: SCNVector3?

    private var props: CarSceneView?
    private var lastClearToken = 0
    private var graffiti: [GraffitiPoint3D] = []

    // MARK: 建场景

    func setup(view: SCNView) {
        self.view = view
        view.scene = scene
        view.backgroundColor = .clear
        scene.background.contents = gradientImage(dark: true)
        scene.lightingEnvironment.contents = gradientImage(dark: true)
        scene.lightingEnvironment.intensity = 1.1

        let cam = SCNCamera()
        cam.fieldOfView = 55
        cam.projectionDirection = .vertical
        cam.zNear = 0.1
        cam.zFar = 60
        cameraNode.camera = cam
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 420
        scene.rootNode.addChildNode(ambient)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1150
        sun.light?.castsShadow = true
        sun.light?.shadowRadius = 6
        sun.light?.shadowSampleCount = 16
        sun.position = SCNVector3(5, 8, 4)
        sun.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(sun)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.intensity = 260
        fill.position = SCNVector3(-6, 3, -5)
        scene.rootNode.addChildNode(fill)

        buildGround()
        buildCar()
        carNode.addChildNode(graffitiNode)
        scene.rootNode.addChildNode(carNode)
        loadGraffiti()
        updateCamera()

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        view.addGestureRecognizer(pinch)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        view.addGestureRecognizer(tap)
        let doubleTap = UITapGestureRecognizer(target: self,
                                               action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        view.addGestureRecognizer(doubleTap)
    }

    func apply(_ p: CarSceneView) {
        let first = props == nil
        props = p
        bodyMaterial.diffuse.contents = p.paint
        scene.background.contents = gradientImage(dark: p.dark)
        scene.lightingEnvironment.contents = gradientImage(dark: p.dark)
        // 锁车折叠后视镜 / 解锁展开
        let fold: Float = p.locked ? 0.9 : 0.0
        mirrorL?.eulerAngles.y = fold
        mirrorR?.eulerAngles.y = -fold
        // 车窗开：侧窗玻璃降下
        let drop: Float = p.windowOpen ? -0.20 : 0
        sideGlassL?.position.y = 1.12 + drop
        sideGlassR?.position.y = 1.12 + drop
        chargeLight?.isHidden = !p.charging
        if !first && p.clearToken != lastClearToken {
            graffiti = []
            graffitiNode.childNodes.forEach { $0.removeFromParentNode() }
            saveGraffiti()
        }
        lastClearToken = p.clearToken
    }

    private func gradientImage(dark: Bool) -> UIImage {
        let size = CGSize(width: 512, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let top = dark ? UIColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 1)
                           : UIColor(red: 0.82, green: 0.87, blue: 0.92, alpha: 1)
            let mid = dark ? UIColor(red: 0.10, green: 0.14, blue: 0.22, alpha: 1)
                           : UIColor(red: 0.93, green: 0.95, blue: 0.96, alpha: 1)
            let bot = dark ? UIColor(red: 0.03, green: 0.04, blue: 0.07, alpha: 1)
                           : UIColor(red: 0.78, green: 0.81, blue: 0.84, alpha: 1)
            let colors = [top.cgColor, mid.cgColor, bot.cgColor] as CFArray
            let space = CGColorSpaceCreateDeviceRGB()
            if let grad = CGGradient(colorsSpace: space, colors: colors,
                                     locations: [0, 0.55, 1]) {
                ctx.cgContext.drawLinearGradient(
                    grad, start: .zero,
                    end: CGPoint(x: 0, y: size.height), options: [])
            }
            // 环境高光带（车漆反射用）
            ctx.cgContext.setFillColor(UIColor.white.withAlphaComponent(dark ? 0.55 : 0.8).cgColor)
            ctx.cgContext.fill(CGRect(x: 40, y: 52, width: 180, height: 16))
            ctx.cgContext.fill(CGRect(x: 300, y: 70, width: 130, height: 10))
        }
    }

    // MARK: 地面展台

    private func buildGround() {
        let disc = SCNCylinder(radius: 2.95, height: 0.06)
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(red: 0.13, green: 0.16, blue: 0.21, alpha: 1)
        m.roughness.contents = 0.35
        m.metalness.contents = 0.1
        disc.materials = [m]
        let node = SCNNode(geometry: disc)
        node.position.y = -0.03
        node.name = "ground"
        scene.rootNode.addChildNode(node)

        let ring = SCNTorus(ringRadius: 2.95, pipeRadius: 0.012)
        let rm = SCNMaterial()
        rm.lightingModel = .constant
        rm.diffuse.contents = UIColor(red: 0.28, green: 0.34, blue: 0.42, alpha: 1)
        ring.materials = [rm]
        let ringNode = SCNNode(geometry: ring)
        ringNode.position.y = 0.005
        ringNode.name = "ground"
        scene.rootNode.addChildNode(ringNode)
    }

    // MARK: 车身放样建模

    private struct Section {
        var x: Float; var halfW: Float; var yBot: Float; var yTop: Float
        var topNarrow: Float   // 顶部收窄系数
    }

    /// 截面放样：ring 点 theta 从底部起（v=0 底、0.25 左侧、0.5 顶、0.75 右侧）
    private func loftGeometry(sections: [Section], ringCount: Int = 36) -> SCNGeometry {
        var verts: [SCNVector3] = []
        var uvs: [CGPoint] = []
        let xMin = sections.map(\.x).min() ?? -1
        let xMax = sections.map(\.x).max() ?? 1
        for s in sections {
            let cy = (s.yTop + s.yBot) / 2
            let hh = (s.yTop - s.yBot) / 2
            for i in 0..<ringCount {
                let t = Float(i) / Float(ringCount)
                let theta = -Float.pi / 2 + t * 2 * Float.pi
                let c = cos(theta), sn = sin(theta)
                // 超椭圆截面：侧面饱满、顶面平坦
                let zSign: Float = c >= 0 ? 1 : -1
                let ySign: Float = sn >= 0 ? 1 : -1
                var z = s.halfW * zSign * pow(abs(c), 0.62)
                let y = cy + hh * ySign * pow(abs(sn), 0.78)
                if sn > 0 { z *= (1 - s.topNarrow * sn * sn) }
                verts.append(SCNVector3(s.x, y, z))
                uvs.append(CGPoint(x: CGFloat((s.x - xMin) / max(xMax - xMin, 0.001)),
                                   y: CGFloat(t)))
            }
        }
        var indices: [Int32] = []
        let n = ringCount
        for s in 0..<(sections.count - 1) {
            for i in 0..<n {
                let a = Int32(s * n + i)
                let b = Int32(s * n + (i + 1) % n)
                let c2 = Int32((s + 1) * n + i)
                let d = Int32((s + 1) * n + (i + 1) % n)
                indices += [a, c2, b, b, c2, d]
            }
        }
        // 前后封盖（扇形）
        func cap(sectionIdx: Int, flip: Bool) {
            let s = sections[sectionIdx]
            let centerIdx = Int32(verts.count)
            verts.append(SCNVector3(s.x, (s.yTop + s.yBot) / 2, 0))
            uvs.append(CGPoint(x: flip ? 1 : 0, y: 0.5))
            for i in 0..<n {
                let a = Int32(sectionIdx * n + i)
                let b = Int32(sectionIdx * n + (i + 1) % n)
                if flip { indices += [centerIdx, b, a] }
                else { indices += [centerIdx, a, b] }
            }
        }
        cap(sectionIdx: 0, flip: true)
        cap(sectionIdx: sections.count - 1, flip: false)

        // 平滑法线
        var normals = [SCNVector3](repeating: SCNVector3(0, 0, 0), count: verts.count)
        for tri in stride(from: 0, to: indices.count, by: 3) {
            let ia = Int(indices[tri]), ib = Int(indices[tri + 1]), ic = Int(indices[tri + 2])
            let a = verts[ia], b = verts[ib], c = verts[ic]
            let u = SCNVector3(b.x - a.x, b.y - a.y, b.z - a.z)
            let v = SCNVector3(c.x - a.x, c.y - a.y, c.z - a.z)
            let nrm = SCNVector3(u.y * v.z - u.z * v.y,
                                 u.z * v.x - u.x * v.z,
                                 u.x * v.y - u.y * v.x)
            for idx in [ia, ib, ic] {
                normals[idx].x += nrm.x
                normals[idx].y += nrm.y
                normals[idx].z += nrm.z
            }
        }
        normals = normals.map { v in
            let len = sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
            return len > 0.0001 ? SCNVector3(v.x / len, v.y / len, v.z / len)
                                : SCNVector3(0, 1, 0)
        }
        let geo = SCNGeometry(
            sources: [SCNGeometrySource(vertices: verts),
                      SCNGeometrySource(normals: normals),
                      SCNGeometrySource(textureCoordinates: uvs)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        return geo
    }

    private func pbr(_ color: UIColor, roughness: CGFloat = 0.4,
                     metalness: CGFloat = 0.0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = roughness
        m.metalness.contents = metalness
        return m
    }

    private func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat,
                     _ mat: SCNMaterial, name: String,
                     pos: SCNVector3, euler: SCNVector3 = SCNVector3(0, 0, 0),
                     chamfer: CGFloat = 0.01) -> SCNNode {
        let g = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
        g.materials = [mat]
        let node = SCNNode(geometry: g)
        node.name = name
        node.position = pos
        node.eulerAngles = euler
        return node
    }

    private func buildCar() {
        // 车漆（清漆层，换色只改 diffuse 颜色，永远清晰）
        bodyMaterial = pbr(UIColor.white, roughness: 0.32, metalness: 0.05)
        bodyMaterial.clearCoat.contents = 1.0
        bodyMaterial.clearCoatRoughness.contents = 0.08

        // 车身：长 4.82、宽 1.93、低趴车头、短尾大溜背下半部
        let bodySections: [Section] = [
            Section(x: 2.41, halfW: 0.66, yBot: 0.34, yTop: 0.58, topNarrow: 0.34),
            Section(x: 2.34, halfW: 0.84, yBot: 0.24, yTop: 0.68, topNarrow: 0.28),
            Section(x: 2.05, halfW: 0.93, yBot: 0.18, yTop: 0.78, topNarrow: 0.20),
            Section(x: 1.60, halfW: 0.965, yBot: 0.16, yTop: 0.86, topNarrow: 0.15),
            Section(x: 1.00, halfW: 0.95, yBot: 0.15, yTop: 0.90, topNarrow: 0.13),
            Section(x: 0.30, halfW: 0.94, yBot: 0.15, yTop: 0.92, topNarrow: 0.12),
            Section(x: -0.50, halfW: 0.95, yBot: 0.15, yTop: 0.93, topNarrow: 0.12),
            Section(x: -1.20, halfW: 0.97, yBot: 0.16, yTop: 0.94, topNarrow: 0.13),
            Section(x: -1.80, halfW: 0.96, yBot: 0.18, yTop: 0.93, topNarrow: 0.15),
            Section(x: -2.25, halfW: 0.89, yBot: 0.24, yTop: 0.90, topNarrow: 0.18),
            Section(x: -2.41, halfW: 0.74, yBot: 0.36, yTop: 0.84, topNarrow: 0.24),
        ]
        let bodyGeo = loftGeometry(sections: bodySections)
        bodyGeo.materials = [bodyMaterial]
        let body = SCNNode(geometry: bodyGeo)
        body.name = "body"
        body.castsShadow = true
        carNode.addChildNode(body)

        // 座舱玻璃house：大斜度前风挡 + 全玻璃溜背，黑顶
        let glassMat = pbr(UIColor(red: 0.05, green: 0.08, blue: 0.11, alpha: 1),
                           roughness: 0.08, metalness: 0.4)
        let cabinSections: [Section] = [
            Section(x: 1.18, halfW: 0.50, yBot: 0.86, yTop: 0.92, topNarrow: 0.10),
            Section(x: 0.88, halfW: 0.72, yBot: 0.84, yTop: 1.16, topNarrow: 0.22),
            Section(x: 0.38, halfW: 0.78, yBot: 0.84, yTop: 1.40, topNarrow: 0.26),
            Section(x: -0.15, halfW: 0.79, yBot: 0.84, yTop: 1.46, topNarrow: 0.27),
            Section(x: -0.72, halfW: 0.77, yBot: 0.84, yTop: 1.41, topNarrow: 0.27),
            Section(x: -1.28, halfW: 0.70, yBot: 0.85, yTop: 1.22, topNarrow: 0.24),
            Section(x: -1.78, halfW: 0.57, yBot: 0.87, yTop: 1.01, topNarrow: 0.18),
            Section(x: -2.02, halfW: 0.42, yBot: 0.89, yTop: 0.93, topNarrow: 0.10),
        ]
        let cabinGeo = loftGeometry(sections: cabinSections)
        cabinGeo.materials = [glassMat]
        let cabin = SCNNode(geometry: cabinGeo)
        cabin.name = "window"
        cabin.castsShadow = true
        carNode.addChildNode(cabin)

        // 黑色悬浮车顶（与座舱贴合的薄放样盖，不再用球体鼓包）
        let roofMat = pbr(UIColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1),
                          roughness: 0.18, metalness: 0.2)
        let roofGeo = loftGeometry(sections: [
            Section(x: 0.42, halfW: 0.52, yBot: 1.34, yTop: 1.44, topNarrow: 0.30),
            Section(x: -0.15, halfW: 0.58, yBot: 1.36, yTop: 1.48, topNarrow: 0.30),
            Section(x: -0.85, halfW: 0.52, yBot: 1.32, yTop: 1.43, topNarrow: 0.30),
        ])
        roofGeo.materials = [roofMat]
        let roofNode = SCNNode(geometry: roofGeo)
        roofNode.name = "window"
        carNode.addChildNode(roofNode)

        // 侧窗玻璃（开窗时降下）
        let sideGlassMat = pbr(UIColor(red: 0.10, green: 0.16, blue: 0.22, alpha: 1),
                               roughness: 0.06, metalness: 0.5)
        for side: Float in [1, -1] {
            let g = box(1.60, 0.30, 0.02, sideGlassMat, name: "window",
                        pos: SCNVector3(-0.15, 1.12, side * 0.72),
                        euler: SCNVector3(side * 0.16, 0, 0), chamfer: 0.05)
            carNode.addChildNode(g)
            if side > 0 { sideGlassL = g } else { sideGlassR = g }
        }

        let blackMat = pbr(UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1),
                           roughness: 0.55)
        let chromeMat = pbr(UIColor(red: 0.75, green: 0.78, blue: 0.82, alpha: 1),
                            roughness: 0.22, metalness: 0.9)

        // 下包围 / 侧裙（笑脸下包围的黑色部分）
        carNode.addChildNode(box(0.24, 0.30, 1.42, blackMat, name: "body",
                                 pos: SCNVector3(2.30, 0.33, 0),
                                 euler: SCNVector3(0, 0, -0.18), chamfer: 0.06))
        carNode.addChildNode(box(0.22, 0.32, 1.50, blackMat, name: "trunk",
                                 pos: SCNVector3(-2.34, 0.35, 0),
                                 euler: SCNVector3(0, 0, 0.10), chamfer: 0.06))
        for side: Float in [1, -1] {
            carNode.addChildNode(box(2.5, 0.16, 0.06, blackMat, name: "door",
                                     pos: SCNVector3(-0.05, 0.20, side * 0.90),
                                     chamfer: 0.03))
            // 腰线 + 车门分缝 + 隐藏把手（全部贴合车身侧面）
            let lineMat = pbr(UIColor(red: 0.45, green: 0.48, blue: 0.52, alpha: 1),
                              roughness: 0.5)
            carNode.addChildNode(box(3.0, 0.018, 0.012, lineMat, name: "door",
                                     pos: SCNVector3(-0.10, 0.80, side * 0.945)))
            carNode.addChildNode(box(0.015, 0.52, 0.012, lineMat, name: "door",
                                     pos: SCNVector3(0.58, 0.58, side * 0.95)))
            carNode.addChildNode(box(0.015, 0.52, 0.012, lineMat, name: "door",
                                     pos: SCNVector3(-0.78, 0.58, side * 0.95)))
            carNode.addChildNode(box(0.20, 0.025, 0.03, chromeMat, name: "door",
                                     pos: SCNVector3(0.42, 0.84, side * 0.92)))
            carNode.addChildNode(box(0.20, 0.025, 0.03, chromeMat, name: "door",
                                     pos: SCNVector3(-0.62, 0.84, side * 0.92)))
            // 车门热区（透明，点车门锁/解锁）
            let doorHit = box(1.9, 0.62, 0.10, blackMat, name: "door",
                              pos: SCNVector3(-0.05, 0.58, side * 0.90))
            doorHit.geometry?.materials = [transparentMat()]
            carNode.addChildNode(doorHit)
        }

        // 风刃大灯（熏黑底座 + 日行灯带）
        let drlMat = SCNMaterial()
        drlMat.lightingModel = .constant
        drlMat.diffuse.contents = UIColor(red: 0.85, green: 0.95, blue: 1.0, alpha: 1)
        for side: Float in [1, -1] {
            carNode.addChildNode(box(0.36, 0.08, 0.32, blackMat, name: "headlight",
                                     pos: SCNVector3(2.28, 0.63, side * 0.56),
                                     euler: SCNVector3(0, side * -0.42, -0.10),
                                     chamfer: 0.03))
            carNode.addChildNode(box(0.34, 0.03, 0.28, drlMat, name: "headlight",
                                     pos: SCNVector3(2.32, 0.65, side * 0.56),
                                     euler: SCNVector3(0, side * -0.42, -0.10),
                                     chamfer: 0.015))
            // 竖状导流槽灯带
            carNode.addChildNode(box(0.05, 0.30, 0.035, drlMat, name: "headlight",
                                     pos: SCNVector3(2.36, 0.40, side * 0.70),
                                     euler: SCNVector3(0, side * -0.25, 0.12)))
        }

        // 分段贯穿尾灯
        let tailMat = SCNMaterial()
        tailMat.lightingModel = .constant
        tailMat.diffuse.contents = UIColor(red: 0.85, green: 0.10, blue: 0.12, alpha: 1)
        carNode.addChildNode(box(0.05, 0.07, 1.42, blackMat, name: "trunk",
                                 pos: SCNVector3(-2.40, 0.79, 0), chamfer: 0.02))
        for i in 0..<9 {
            let z = Float(i - 4) * 0.155
            carNode.addChildNode(box(0.03, 0.035, 0.11, tailMat, name: "trunk",
                                     pos: SCNVector3(-2.43, 0.79, z), chamfer: 0.01))
        }
        // 鸭尾尾翼 + 后备箱热区
        carNode.addChildNode(box(0.32, 0.035, 1.28, bodyMaterial, name: "trunk",
                                 pos: SCNVector3(-2.30, 0.92, 0),
                                 euler: SCNVector3(0, 0, 0.16), chamfer: 0.015))
        let trunkHit = box(0.30, 0.70, 1.50, blackMat, name: "trunk",
                           pos: SCNVector3(-2.36, 0.62, 0))
        trunkHit.geometry?.materials = [transparentMat()]
        carNode.addChildNode(trunkHit)

        // 后视镜（锁车折叠）
        for side: Float in [1, -1] {
            let pivot = SCNNode()
            pivot.position = SCNVector3(0.88, 1.02, side * 0.80)
            let stalk = box(0.05, 0.04, 0.16, blackMat, name: "door",
                            pos: SCNVector3(0, -0.03, side * 0.07))
            let shell = box(0.20, 0.11, 0.09, bodyMaterial, name: "door",
                            pos: SCNVector3(-0.02, 0.03, side * 0.14), chamfer: 0.035)
            pivot.addChildNode(stalk)
            pivot.addChildNode(shell)
            carNode.addChildNode(pivot)
            if side > 0 { mirrorL = pivot } else { mirrorR = pivot }
        }

        // 充电口呼吸灯
        let clMat = SCNMaterial()
        clMat.lightingModel = .constant
        clMat.diffuse.contents = UIColor(red: 0.12, green: 0.85, blue: 0.55, alpha: 1)
        let cl = SCNSphere(radius: 0.035)
        cl.materials = [clMat]
        let clNode = SCNNode(geometry: cl)
        clNode.position = SCNVector3(-1.72, 0.84, 0.92)
        clNode.isHidden = true
        carNode.addChildNode(clNode)
        chargeLight = clNode

        // 车轮（轴距 2.90：前轴 +1.47 / 后轴 -1.43）
        for (x, side) in [(Float(1.47), Float(1)), (1.47, -1), (-1.43, 1), (-1.43, -1)] {
            carNode.addChildNode(makeWheel(x: x, side: side))
        }
    }

    private func transparentMat() -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = UIColor.clear
        m.transparency = 0.0
        m.writesToDepthBuffer = false
        return m
    }

    private func makeWheel(x: Float, side: Float) -> SCNNode {
        let wheel = SCNNode()
        wheel.position = SCNVector3(x, 0.345, side * 0.88)
        wheel.name = "body"
        // 轮拱饰条（环形，不再用实心圆盘盖住车身）
        let arch = SCNTorus(ringRadius: 0.385, pipeRadius: 0.028)
        arch.materials = [pbr(UIColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1),
                              roughness: 0.8)]
        let archNode = SCNNode(geometry: arch)
        archNode.eulerAngles.x = .pi / 2
        archNode.position.z = side * 0.07
        wheel.addChildNode(archNode)
        // 轮胎
        let tire = SCNTorus(ringRadius: 0.25, pipeRadius: 0.095)
        tire.materials = [pbr(UIColor(red: 0.03, green: 0.03, blue: 0.035, alpha: 1),
                              roughness: 0.92)]
        let tireNode = SCNNode(geometry: tire)
        tireNode.eulerAngles.x = .pi / 2
        tireNode.castsShadow = true
        wheel.addChildNode(tireNode)
        // 刹车盘 + 绿色卡钳
        let disc = SCNCylinder(radius: 0.17, height: 0.03)
        disc.materials = [pbr(UIColor(red: 0.55, green: 0.57, blue: 0.60, alpha: 1),
                              roughness: 0.35, metalness: 0.85)]
        let discNode = SCNNode(geometry: disc)
        discNode.eulerAngles.x = .pi / 2
        wheel.addChildNode(discNode)
        let caliper = box(0.09, 0.16, 0.05,
                          pbr(UIColor(red: 0.45, green: 0.85, blue: 0.15, alpha: 1),
                              roughness: 0.4),
                          name: "body",
                          pos: SCNVector3(-0.13, 0.02, side * 0.105), chamfer: 0.015)
        wheel.addChildNode(caliper)
        // 双五辐轮毂
        let rimMat = pbr(UIColor(red: 0.16, green: 0.17, blue: 0.19, alpha: 1),
                         roughness: 0.28, metalness: 0.85)
        let rimRing = SCNTorus(ringRadius: 0.205, pipeRadius: 0.022)
        rimRing.materials = [rimMat]
        let rimNode = SCNNode(geometry: rimRing)
        rimNode.eulerAngles.x = .pi / 2
        rimNode.position.z = side * 0.10
        wheel.addChildNode(rimNode)
        for i in 0..<5 {
            let a = Float(i) * 2 * Float.pi / 5
            for off: Float in [-0.16, 0.16] {
                let spoke = box(0.035, 0.20, 0.035, rimMat, name: "body",
                                pos: SCNVector3(cos(a + off) * 0.10,
                                                sin(a + off) * 0.10,
                                                side * 0.10),
                                euler: SCNVector3(0, 0, a + off - .pi / 2),
                                chamfer: 0.008)
                wheel.addChildNode(spoke)
            }
        }
        let hub = SCNCylinder(radius: 0.045, height: 0.05)
        hub.materials = [rimMat]
        let hubNode = SCNNode(geometry: hub)
        hubNode.eulerAngles.x = .pi / 2
        hubNode.position.z = side * 0.10
        wheel.addChildNode(hubNode)
        return wheel
    }

    // MARK: 相机轨道（上下左右跟随 + 惯性）

    private func updateCamera() {
        let target = SCNVector3(0, 0.58, 0)
        let cx = target.x + distance * cos(pitch) * sin(yaw)
        let cy = target.y + distance * sin(pitch)
        let cz = target.z + distance * cos(pitch) * cos(yaw)
        cameraNode.position = SCNVector3(cx, cy, cz)
        cameraNode.look(at: target)
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        guard let v = view, let p = props else { return }
        let loc = g.location(in: v)
        switch g.state {
        case .began:
            stopInertia()
            lastPanPoint = loc
            panStartPoint = loc
            panStartPart = partAt(loc)
            drawing = false
            lastDrawPoint = nil
            if p.mode == .draw, let hit = bodyHit(loc) {
                drawing = true
                addGraffiti(hit: hit, props: p)
            }
        case .changed:
            let dx = Float(loc.x - lastPanPoint.x)
            let dy = Float(loc.y - lastPanPoint.y)
            lastPanPoint = loc
            if drawing {
                if let hit = bodyHit(loc) { addGraffiti(hit: hit, props: p) }
            } else if p.mode == .control && panStartPart == "window"
                        && abs(loc.y - panStartPoint.y) > 46
                        && abs(loc.y - panStartPoint.y) > abs(loc.x - panStartPoint.x) {
                // 玻璃上下滑：下滑开窗 / 上滑关窗（只触发一次）
                panStartPart = nil
                p.onWindowSwipe(loc.y > panStartPoint.y)
            } else {
                yaw -= dx * 0.009
                pitch -= dy * 0.007
                pitch = min(max(pitch, 0.04), 1.35)
                velYaw = -dx * 0.009
                velPitch = -dy * 0.007
                updateCamera()
            }
        case .ended, .cancelled:
            if drawing {
                drawing = false
                saveGraffiti()
                p.onGraffitiSaved()
            } else {
                startInertia()
            }
        default: break
        }
    }

    @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
        if g.state == .changed {
            distance = min(max(distance / Float(g.scale), 6.0), 14)
            g.scale = 1
            updateCamera()
        }
    }

    @objc private func handleDoubleTap() {
        stopInertia()
        yaw = 0.65
        pitch = 0.32
        distance = 9.8
        updateCamera()
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        guard let v = view, let p = props else { return }
        let loc = g.location(in: v)
        if p.mode == .draw {
            if let hit = bodyHit(loc) {
                addGraffiti(hit: hit, props: p, force: true)
                saveGraffiti()
                p.onGraffitiSaved()
            }
            return
        }
        if p.mode == .control, let part = partAt(loc) {
            p.onPartTap(part)
        }
    }

    private func startInertia() {
        stopInertia()
        let link = CADisplayLink(target: self, selector: #selector(inertiaStep))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }
    private func stopInertia() {
        displayLink?.invalidate()
        displayLink = nil
    }
    @objc private func inertiaStep() {
        velYaw *= 0.94
        velPitch *= 0.94
        if abs(velYaw) < 0.0004 && abs(velPitch) < 0.0004 {
            stopInertia()
            return
        }
        yaw += velYaw
        pitch = min(max(pitch + velPitch, 0.04), 1.35)
        updateCamera()
    }

    // MARK: 命中检测

    private func hitResults(_ loc: CGPoint) -> [SCNHitTestResult] {
        guard let v = view else { return [] }
        return v.hitTest(loc, options: [
            SCNHitTestOption.searchMode: SCNHitTestSearchMode.closest.rawValue,
            SCNHitTestOption.ignoreHiddenNodes: true,
        ])
    }

    private func partAt(_ loc: CGPoint) -> String? {
        for hit in hitResults(loc) {
            var node: SCNNode? = hit.node
            while let n = node {
                if let name = n.name,
                   ["door", "window", "trunk", "headlight"].contains(name) {
                    return name
                }
                if n.name == "body" || n.name == "ground" { return nil }
                node = n.parent
            }
        }
        return nil
    }

    private func bodyHit(_ loc: CGPoint) -> SCNHitTestResult? {
        for hit in hitResults(loc) {
            var node: SCNNode? = hit.node
            while let n = node {
                if n.name == "body" || n.name == "door" || n.name == "trunk"
                    || n.name == "window" {
                    return hit
                }
                if n.name == "ground" { return nil }
                node = n.parent
            }
        }
        return nil
    }

    // MARK: 涂鸦（3D 笔触贴车身）

    private func addGraffiti(hit: SCNHitTestResult, props p: CarSceneView,
                             force: Bool = false) {
        let wp = hit.worldCoordinates
        let n = hit.worldNormal
        if !force, let last = lastDrawPoint {
            let d = sqrt(pow(wp.x - last.x, 2) + pow(wp.y - last.y, 2)
                         + pow(wp.z - last.z, 2))
            if d < 0.045 { return }
        }
        lastDrawPoint = wp
        let radius = 0.012 + p.brushSize * 0.004
        let point = GraffitiPoint3D(
            x: Double(wp.x), y: Double(wp.y), z: Double(wp.z),
            nx: Double(n.x), ny: Double(n.y), nz: Double(n.z),
            colorIndex: p.brushIndex, radius: radius, sticker: p.sticker)
        graffiti.append(point)
        if graffiti.count > 4000 { graffiti.removeFirst(graffiti.count - 4000) }
        graffitiNode.addChildNode(makeGraffitiNode(point))
    }

    private func makeGraffitiNode(_ pt: GraffitiPoint3D) -> SCNNode {
        let color = brushColors[min(max(pt.colorIndex, 0),
                                     brushColors.count - 1)].ui
        let pos = SCNVector3(Float(pt.x + pt.nx * 0.012),
                             Float(pt.y + pt.ny * 0.012),
                             Float(pt.z + pt.nz * 0.012))
        if let sticker = pt.sticker {
            let plane = SCNPlane(width: 0.30, height: 0.30)
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = stickerImage(sticker, color: color)
            m.isDoubleSided = true
            plane.materials = [m]
            let node = SCNNode(geometry: plane)
            node.position = pos
            node.look(at: SCNVector3(Float(pt.x + pt.nx),
                                     Float(pt.y + pt.ny),
                                     Float(pt.z + pt.nz)))
            return node
        }
        let sphere = SCNSphere(radius: CGFloat(pt.radius))
        sphere.segmentCount = 10
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        sphere.materials = [m]
        let node = SCNNode(geometry: sphere)
        node.position = pos
        node.scale = SCNVector3(1, 1, 0.45)
        return node
    }

    private func stickerImage(_ text: String, color: UIColor) -> UIImage {
        let size = CGSize(width: 128, height: 128)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 92, weight: .bold),
                .foregroundColor: color,
            ]
            let s = text as NSString
            let ts = s.size(withAttributes: attrs)
            s.draw(at: CGPoint(x: (size.width - ts.width) / 2,
                               y: (size.height - ts.height) / 2),
                   withAttributes: attrs)
        }
    }

    private var graffitiURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("car-graffiti3d.json")
    }
    private func loadGraffiti() {
        if let data = try? Data(contentsOf: graffitiURL),
           let decoded = try? JSONDecoder().decode([GraffitiPoint3D].self, from: data) {
            graffiti = decoded
            for pt in graffiti { graffitiNode.addChildNode(makeGraffitiNode(pt)) }
        }
    }
    private func saveGraffiti() {
        if let data = try? JSONEncoder().encode(graffiti) {
            try? data.write(to: graffitiURL, options: .atomic)
        }
    }
}
