import SwiftUI
import SceneKit

// MARK: - 主页 3D 车模跑动（Yard 2026-12-16 选定，替代静态车图+2D车道线）
// 车模单几何合并（智行工坊 S5/T5 按车型切换）：程序轮毂（胎体+双五辐+绿卡钳）
// 覆盖在模型轮位上真旋转；地面两条透视车道虚线在 3D 地面沿车身轴向
// 向车尾流动，方向与车轮滚动一致。固定左前45°视角如车机视频，
// 白色车漆。30fps 省电，页面不可见暂停渲染，点按仍进 3D 页（外层链接）。

struct HomeCar3DView: UIViewRepresentable {
    let dark: Bool
    var playing: Bool = true

    func makeCoordinator() -> HomeCar3DCoordinator { HomeCar3DCoordinator() }

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.backgroundColor = .clear
        v.isOpaque = false
        v.antialiasingMode = .multisampling2X
        v.preferredFramesPerSecond = 30
        v.allowsCameraControl = false
        v.isUserInteractionEnabled = false   // 点按交给外层 NavigationLink
        context.coordinator.setup(view: v, dark: dark)
        return v
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.syncModel()
        context.coordinator.setDark(dark)
        if playing { context.coordinator.start() }
        else { context.coordinator.stop() }
    }

    static func dismantleUIView(_ uiView: SCNView,
                                coordinator: HomeCar3DCoordinator) {
        coordinator.stop()
        uiView.isPlaying = false
    }
}

final class HomeCar3DCoordinator: NSObject {
    private weak var view: SCNView?
    private let scene = SCNScene()
    private var groundMaterial = SCNMaterial()
    private var dashMaterial = SCNMaterial()
    private var appliedDark: Bool?
    private var running = false

    // 模型几何按车型各缓存一份（与 3D 页各自缓存，互不影响材质）
    private static var cachedGeometry: [Bool: SCNGeometry] = [:]
    private var builtIsT5: Bool?
    private let carRoot = SCNNode()

    // 跑动速度：地面虚线 4.5m/s 向车尾，轮角速度 = v/r 与之匹配
    private static let speed: Float = 4.5
    private var wheelRadius: Float { builtIsT5 == true ? 0.36 : 0.345 }

    func setup(view: SCNView, dark: Bool) {
        self.view = view
        view.scene = scene
        scene.background.contents = UIColor.clear

        // 相机：左前45°微俯（与 3D 页 home 视角同向，距离按小窗收紧）
        let camNode = SCNNode()
        let cam = SCNCamera()
        cam.fieldOfView = 30
        cam.projectionDirection = .vertical
        cam.zNear = 0.1
        cam.zFar = 60
        camNode.camera = cam
        let yaw: Float = 0.80, pitch: Float = 0.22, dist: Float = 9.6
        let target = SCNVector3(0, 0.42, 0)
        camNode.position = SCNVector3(
            target.x + dist * cos(pitch) * sin(yaw),
            target.y + dist * sin(pitch),
            target.z + dist * cos(pitch) * cos(yaw))
        camNode.look(at: target, up: SCNVector3(0, 1, 0),
                     localFront: SCNVector3(0, 0, -1))
        scene.rootNode.addChildNode(camNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 560
        scene.rootNode.addChildNode(ambient)
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1100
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
        scene.rootNode.addChildNode(carRoot)
        buildCar()
        setDark(dark)
        start()
    }

    // MARK: 地面 + 车道虚线

    private func buildGround() {
        groundMaterial.lightingModel = .constant
        let ground = SCNPlane(width: 30, height: 14)
        ground.materials = [groundMaterial]
        let gNode = SCNNode(geometry: ground)
        gNode.eulerAngles.x = -.pi / 2
        gNode.position = SCNVector3(0, -0.005, 0)
        scene.rootNode.addChildNode(gNode)

        // 车下柔和阴影（无实时阴影省电）
        let shadowMat = SCNMaterial()
        shadowMat.lightingModel = .constant
        shadowMat.diffuse.contents = UIColor.black.withAlphaComponent(0.35)
        shadowMat.isDoubleSided = true
        let shadow = SCNPlane(width: 5.2, height: 2.3)
        shadow.materials = [shadowMat]
        let sNode = SCNNode(geometry: shadow)
        sNode.eulerAngles.x = -.pi / 2
        sNode.position = SCNVector3(0, 0.002, 0)
        scene.rootNode.addChildNode(sNode)

        // 两条车道线：车身两侧 z=±1.08，细长虚线沿 -X（车头→车尾）流动
        dashMaterial.lightingModel = .constant
        let dashGeo = SCNBox(width: 1.25, height: 0.012, length: 0.075,
                             chamferRadius: 0.005)
        dashGeo.materials = [dashMaterial]
        let period: Float = 2.3   // 虚线1.25 + 间隔1.05
        for side: Float in [1, -1] {
            for i in 0..<7 {
                let dash = SCNNode(geometry: dashGeo)
                dash.position = SCNVector3(-period * 3 + Float(i) * period,
                                           0.006, side * 1.08)
                scene.rootNode.addChildNode(dash)
                // 无缝循环：走一个周期后瞬时跳回，视觉连续
                let move = SCNAction.moveBy(
                    x: CGFloat(-period), y: 0, z: 0,
                    duration: TimeInterval(period / Self.speed))
                move.timingMode = .linear
                let back = SCNAction.moveBy(x: CGFloat(period), y: 0, z: 0,
                                            duration: 0)
                dash.runAction(.repeatForever(.sequence([move, back])),
                               forKey: "lane")
            }
        }
    }

    // MARK: 车身 + 程序轮

    /// 车型切换后主页小车模同步换模（缓存按车型，不串）
    func syncModel() {
        if builtIsT5 != Prefs.isT5 { buildCar() }
    }

    private func buildCar() {
        let isT5 = Prefs.isT5
        builtIsT5 = isT5
        carRoot.childNodes.forEach { $0.removeFromParentNode() }
        if Self.cachedGeometry[isT5] == nil {
            Self.cachedGeometry[isT5] = CarModelData.makeGeometry(isT5: isT5)
        }
        if let geo = Self.cachedGeometry[isT5]?.copy() as? SCNGeometry {
            geo.materials = CarModelData.materials(
                body: CarModelData.bodyMaterial())
            carRoot.addChildNode(SCNNode(geometry: geo))
            // 真内饰透玻璃，不叠座舱暗芯
        }
        if !isT5 {
            // S5 主体已拆出可动部件（3D 页动画用），主页静态补齐整车
            for part in CarModelData.s5PartSpecs() {
                if let geo = CarModelData.makeGeometry(spec: part.spec) {
                    geo.materials = CarModelData.materials(
                        body: CarModelData.bodyMaterial())
                    carRoot.addChildNode(SCNNode(geometry: geo))
                }
            }
            // 四门玻璃已从门几何拆出（3D 页升降动画），主页静态补齐
            for win in CarModelData.s5WindowSpecs() {
                if let geo = CarModelData.makeGeometry(spec: win.spec) {
                    geo.materials = CarModelData.materials(
                        body: CarModelData.bodyMaterial())
                    carRoot.addChildNode(SCNNode(geometry: geo))
                }
            }
        }
        // 四轮轮心按模型低点簇量取：S5 ±1.47（轴距2.94），T5 前1.43/后-1.50
        let frontX: Float = isT5 ? 1.43 : 1.47
        let rearX: Float = isT5 ? -1.50 : -1.47
        for x: Float in [frontX, rearX] {
            for side: Float in [1, -1] {
                carRoot.addChildNode(makeWheel(x: x, side: side))
            }
        }
    }

    /// 程序轮：胎体+胎肩+刹车盘+绿卡钳（卡钳不转）+双五辐轮毂（转）。
    /// 覆盖模型原轮，轮毂绕车轴真旋转，方向与地面流动一致（向前滚）。
    private func makeWheel(x: Float, side: Float) -> SCNNode {
        func mat(_ c: UIColor, _ rough: CGFloat = 0.6,
                 _ metal: CGFloat = 0) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = c
            m.roughness.contents = rough
            m.metalness.contents = metal
            return m
        }
        let wheel = SCNNode()
        wheel.position = SCNVector3(x, wheelRadius, side * (builtIsT5 == true ? 0.88 : 0.82))
        let tire = SCNCylinder(radius: CGFloat(wheelRadius), height: 0.25)
        tire.materials = [mat(UIColor(red: 0.03, green: 0.03, blue: 0.035,
                                      alpha: 1), 0.92)]
        let tireNode = SCNNode(geometry: tire)
        tireNode.eulerAngles.x = .pi / 2
        wheel.addChildNode(tireNode)
        let shoulder = SCNTorus(ringRadius: 0.285, pipeRadius: 0.062)
        shoulder.materials = [mat(UIColor(red: 0.04, green: 0.04, blue: 0.045,
                                          alpha: 1), 0.9)]
        let shNode = SCNNode(geometry: shoulder)
        shNode.eulerAngles.x = .pi / 2
        shNode.position.z = side * 0.075
        wheel.addChildNode(shNode)
        let disc = SCNCylinder(radius: 0.17, height: 0.03)
        disc.materials = [mat(UIColor(red: 0.55, green: 0.57, blue: 0.60,
                                      alpha: 1), 0.35, 0.85)]
        let discNode = SCNNode(geometry: disc)
        discNode.eulerAngles.x = .pi / 2
        discNode.position.z = side * 0.105
        wheel.addChildNode(discNode)
        // 绿色卡钳固定不转（真车卡钳不随轮转）
        let caliperGeo = SCNBox(width: 0.09, height: 0.16, length: 0.05,
                                chamferRadius: 0.015)
        caliperGeo.materials = [mat(UIColor(red: 0.45, green: 0.85,
                                            blue: 0.15, alpha: 1), 0.4)]
        let caliper = SCNNode(geometry: caliperGeo)
        caliper.position = SCNVector3(-0.13, 0.02, side * 0.12)
        wheel.addChildNode(caliper)

        // 转动组：轮毂圈+双五辐+轮毂盖，绕 Z 轴（车轴）旋转
        let spinner = SCNNode()
        let rimMat = mat(UIColor(red: 0.30, green: 0.32, blue: 0.35, alpha: 1),
                         0.28, 0.85)
        let rimRing = SCNTorus(ringRadius: 0.21, pipeRadius: 0.026)
        rimRing.materials = [rimMat]
        let rimNode = SCNNode(geometry: rimRing)
        rimNode.eulerAngles.x = .pi / 2
        rimNode.position.z = side * 0.125
        spinner.addChildNode(rimNode)
        for i in 0..<5 {
            let a = Float(i) * 2 * Float.pi / 5
            for off: Float in [-0.16, 0.16] {
                let spokeGeo = SCNBox(width: 0.04, height: 0.20, length: 0.04,
                                      chamferRadius: 0.008)
                spokeGeo.materials = [rimMat]
                let spoke = SCNNode(geometry: spokeGeo)
                spoke.position = SCNVector3(cos(a + off) * 0.10,
                                            sin(a + off) * 0.10,
                                            side * 0.125)
                spoke.eulerAngles.z = a + off - .pi / 2
                spinner.addChildNode(spoke)
            }
        }
        let hub = SCNCylinder(radius: 0.05, height: 0.05)
        hub.materials = [rimMat]
        let hubNode = SCNNode(geometry: hub)
        hubNode.eulerAngles.x = .pi / 2
        hubNode.position.z = side * 0.125
        spinner.addChildNode(hubNode)
        wheel.addChildNode(spinner)
        // 向前滚：车头 +X，轮顶向 +X，绕 Z 轴负向转；角速度与地面速度匹配
        let omega = Self.speed / wheelRadius
        let spin = SCNAction.rotateBy(x: 0, y: 0, z: -2 * .pi,
                                      duration: TimeInterval(2 * Float.pi / omega))
        spin.timingMode = .linear
        spinner.runAction(.repeatForever(spin), forKey: "spin")
        return wheel
    }

    // MARK: 深浅色 / 启停

    func setDark(_ dark: Bool) {
        guard appliedDark != dark else { return }
        appliedDark = dark
        // 地面融进主页背景（深色纯黑/浅色纯白），虚线深白浅灰
        groundMaterial.diffuse.contents = dark ? UIColor.black : UIColor.white
        dashMaterial.diffuse.contents = dark
            ? UIColor.white.withAlphaComponent(0.92)
            : UIColor(red: 0.35, green: 0.35, blue: 0.38, alpha: 0.9)
        scene.fogColor = dark ? UIColor.black : UIColor.white
        scene.fogStartDistance = 11
        scene.fogEndDistance = 20
    }

    func start() {
        guard !running else { return }
        running = true
        view?.isPlaying = true
    }

    func stop() {
        running = false
        view?.isPlaying = false
    }
}
