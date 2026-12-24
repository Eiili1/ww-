import Foundation
import SceneKit
import UIKit

/// 3D 车模数据（智行车衣工坊 s5.glb/t5.glb 全量转换，2026-12-20 重做）：
/// 旧数据（无 UV、15 类粗材质、后视镜分片）已删。新数据保留原模型
/// TEXCOORD_0 UV（彩绘/相册图走 UV 通道），材质按原材质名重映射为
/// 16 类（见 wrapstudio-full-extract.md §8/§9），alpha≤0.01 的面
/// （光晕/雾灯占位）按原软件规则整件隐藏。S5 140927 顶点/191767 面，
/// T5 321276 顶点/458261 面（T5 原 UV 只有 0–0.0625，转换时×16 恢复
/// 全幅，原软件贴彩绘在 T5 上只会采到贴图一角，属原软件 bug）。
/// 坐标：车头 +X、车底 y=0、车长 S5 4.82m / T5 4.70m。
/// 编码：位置12bit+八面体法线+UV16bit+面类别4bit+索引差分varint，
/// zlib+base64 分片。
enum CarModelData {
    struct Spec {
        let vertexCount: Int
        let faceCount: Int
        let lo: [Float]
        let span: [Float]
        let parts: [String]
        var hasParts = false  // S5 面级部件标记:1-4门 5-8窗 9后备箱
    }

    static func spec(isT5: Bool) -> Spec {
        if isT5 {
            return Spec(vertexCount: 321276, faceCount: 458261,
                        lo: [-2.35000, 0, -1.11095], span: [4.70000, 1.67224, 2.22191],
                        parts: CarModelT5Data.parts + CarModelT5Data2.parts
                            + CarModelT5Data3.parts + CarModelT5Data4.parts
                            + CarModelT5Data5.parts + CarModelT5Data6.parts)
        }
        return Spec(vertexCount: 140927, faceCount: 191767,
                    lo: [-2.41000, 0, -1.07270], span: [4.82000, 1.50386, 2.14541],
                    parts: CarModelS5Data.parts + CarModelS5Data2.parts
                        + CarModelS5Data3.parts, hasParts: true)
    }

    /// 材质类别：0车漆 1玻璃 2灯罩 3前灯 4尾灯 5卡钳 6轮毂 7轮胎
    /// 8黑件 9黑顶/亚克力 10镀铬 11座椅 12内饰 13灰金属 14刹车盘 15牌板
    /// 元素顺序：灯罩(2)/玻璃(1)放最后，半透明盖在内饰与灯组之上。
    static let elementOrder = [0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 2, 1]

    /// Three.js MeshPhysical/StandardMaterial → SceneKit PBR 映射：
    /// color→diffuse、metalness/roughness/clearcoat(+Roughness) 同名、
    /// envMapIntensity→reflective.intensity、reflectivity→specular.intensity、
    /// opacity→diffuse alpha、side DoubleSide→isDoubleSided（FrontSide=false）、
    /// depthWrite→writesToDepthBuffer。数值全部照原软件，不自创。
    static func pbr(_ hex: UInt32, rough: CGFloat, metal: CGFloat = 0,
                    alpha: CGFloat = 1, clearCoat: CGFloat = 0,
                    clearCoatRough: CGFloat = 0,
                    envIntensity: CGFloat = 1,
                    reflectivity: CGFloat? = nil,
                    doubleSided: Bool = false,
                    depthWrite: Bool = true) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        m.roughness.contents = rough
        m.metalness.contents = metal
        m.clearCoat.contents = clearCoat
        m.clearCoatRoughness.contents = clearCoatRough
        m.reflective.intensity = envIntensity
        if let reflectivity { m.specular.intensity = reflectivity }
        m.isDoubleSided = doubleSided
        m.writesToDepthBuffer = depthWrite
        if alpha < 1 {
            m.transparencyMode = doubleSided ? .dualLayer : .singleLayer
        }
        return m
    }

    /// 车漆材质本体（原 MeshPhysicalMaterial）：color 白、metalness .6、
    /// roughness .16、clearcoat 1、clearcoatRoughness .06、
    /// iridescence .2/IOR1.45（SceneKit 无虹彩，省略并明示）、
    /// normalMap flake repeat28 normalScale .035、envMapIntensity 1.25、
    /// side DoubleSide。底色/preset/膜面由页面层套用（applyPaint）。
    static func paintMaterial() -> SCNMaterial {
        let m = pbr(0xFFFFFF, rough: 0.16, metal: 0.6,
                    clearCoat: 1, clearCoatRough: 0.06,
                    envIntensity: 1.25, doubleSided: true)
        m.normal.contents = flakeNormalImage()
        m.normal.intensity = 0.035
        m.normal.wrapS = .repeat; m.normal.wrapT = .repeat
        m.normal.contentsTransform = SCNMatrix4MakeScale(28, 28, 1)
        m.diffuse.wrapS = .repeat; m.diffuse.wrapT = .repeat
        return m
    }

    private static var flakeCache: UIImage?
    static func flakeNormalImage() -> UIImage {
        if let flakeCache { return flakeCache }
        let size = 256
        var px = [UInt8](repeating: 0, count: size * size * 4)
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> Double {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return Double(seed % 10000) / 10000
        }
        for i in 0..<(size * size) {
            px[i * 4] = UInt8(118 + rnd() * 20)
            px[i * 4 + 1] = UInt8(118 + rnd() * 20)
            px[i * 4 + 2] = 255
            px[i * 4 + 3] = 255
        }
        let ctx = CGContext(data: &px, width: size, height: size,
                            bitsPerComponent: 8, bytesPerRow: size * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        let img = ctx.flatMap { $0.makeImage() }.map { UIImage(cgImage: $0) }
            ?? UIImage()
        flakeCache = img
        return img
    }

    /// 16 类材质全套（原软件材质重映射逐项对齐）。
    /// 合并类按车型取原材质：类2 S5=灯玻璃/T5=烟熏灯罩；
    /// 类7 S5=轮胎黑件占多数/T5=胎面；类8 S5=黑件表/T5=GLB 黑饰件；
    /// 类13 S5=深灰金属（黑件表）/T5=灯座。未匹配 GLB 原材质
    /// （座椅/刹车盘/充电口盖）照 GLB baseColorFactor（线性→sRGB 换算）。
    struct StudioMaterials {
        let paint: SCNMaterial
        let caliper: SCNMaterial
        let wheel: SCNMaterial
        let lightWhite: SCNMaterial
        let lightRed: SCNMaterial
        let all: [SCNMaterial]
    }

    static func studioMaterials(isT5: Bool) -> StudioMaterials {
        let paint = paintMaterial()
        // 卡钳：metal .65 rough .24 clearcoat .85，只换色
        let caliper = pbr(0xFF4F17, rough: 0.24, metal: 0.65,
                          clearCoat: 0.85)
        // 轮毂默认枪灰锻造 #454c59 metal .9 rough .22（MeshStandard）
        // envIntensity 压到 .65：高金属在侧面掠射角会整面反射亮
        // 环境图发白发透（2026-12-25 截图），压低后保持金属感
        // 但不洗白；光影关时环境图已清掉、此值只影响开光影时。
        let wheel = pbr(0x454C59, rough: 0.22, metal: 0.9,
                        envIntensity: 0.65)
        // 前灯/日行灯：#f5f9ff emissive #eaf6ff×3.8 rough .12 metal .1
        // 透明 .75 depthWrite 关 clearcoat 1 ccRough .05
        let lightWhite = pbr(0xF5F9FF, rough: 0.12, metal: 0.1,
                             alpha: 0.75, clearCoat: 1,
                             clearCoatRough: 0.05, depthWrite: false)
        lightWhite.emission.contents = UIColor(
            red: 0xEA / 255.0, green: 0xF6 / 255.0, blue: 1, alpha: 1)
        lightWhite.emission.intensity = 3.8
        // 尾灯：#ff1408 emissive #ff0402×.4 rough .15（MeshStandard）
        let lightRed = pbr(0xFF1408, rough: 0.15)
        lightRed.emission.contents = UIColor(
            red: 1, green: 0x04 / 255.0, blue: 0x02 / 255.0, alpha: 1)
        lightRed.emission.intensity = 0.4
        // 隐私玻璃 level60：色 #161d27→#04060a 按 min(1,.6×1.08)=.648
        // 插值，metal .02 rough .035 clearcoat 1 ccRough .02
        // reflectivity .9 envMapIntensity 2.2 opacity .3+.62×.6=.672
        // depthWrite 关 side FrontSide（单面）
        let glass = pbr(0x0A0E14, rough: 0.035, metal: 0.02,
                        alpha: 0.672, clearCoat: 1,
                        clearCoatRough: 0.02, envIntensity: 2.2,
                        reflectivity: 0.9, depthWrite: false)
        // 灯罩（前后灯共用类2）：Yard 2026-12-20 反馈原参数
        // （S5 #dde8f5 透明 .24 / T5 烟熏 .42、reflectivity .95）
        // 在 SceneKit 里显白灰一片、盖住灯组。改通透微反光：
        // 透明度大幅降低、去金属、清漆与镜面/环境反射只留一点，
        // 灯罩轮廓靠一层薄高光可见，里面日行灯/尾灯透出来。
        let lampGlass = isT5
            ? pbr(0x9AA7B4, rough: 0.06, metal: 0, alpha: 0.16,
                  clearCoat: 0.35, clearCoatRough: 0.08,
                  envIntensity: 0.35,
                  reflectivity: 0.35, depthWrite: false)
            : pbr(0xEAF2FA, rough: 0.06, metal: 0, alpha: 0.10,
                  clearCoat: 0.35, clearCoatRough: 0.08,
                  envIntensity: 0.35,
                  reflectivity: 0.35, depthWrite: false)
        // 黑件表：#101216 metal .18 rough .58 clearcoat .25
        // ccRough .35 envMapIntensity .45
        let blackTrim = pbr(0x101216, rough: 0.58, metal: 0.18,
                            clearCoat: 0.25, clearCoatRough: 0.35,
                            envIntensity: 0.45)
        let byClass: [Int: SCNMaterial] = [
            0: paint,
            1: glass,
            2: lampGlass,
            3: lightWhite,
            4: lightRed,
            5: caliper,
            6: wheel,
            // 类7：S5 luntai #121316 metal .04 rough .84；
            // T5 胎面 #1b1d20 metal .02 rough .9
            // envIntensity .3：轮胎是哑光黑，环境反射默认 1 在
            // 侧面会把胎壁洗成奶白（2026-12-25 截图），压低保黑。
            7: isT5 ? pbr(0x1B1D20, rough: 0.9, metal: 0.02,
                          envIntensity: 0.3)
                    : pbr(0x121316, rough: 0.84, metal: 0.04,
                          envIntensity: 0.3),
            // 类8：S5 黑件表；T5 car_black_trim 未匹配保留 GLB：
            // base (.06,.06,.07) 线性 metal .2 rough .6
            8: isT5 ? pbr(0x45454A, rough: 0.6, metal: 0.2) : blackTrim,
            // 黑顶/亚克力：#0b0d12 metal .35 rough .12 clearcoat 1
            // ccRough .04；envIntensity .7 防 A柱/车顶边侧面洗白
            9: pbr(0x0B0D12, rough: 0.12, metal: 0.35,
                   clearCoat: 1, clearCoatRough: 0.04,
                   envIntensity: 0.7),
            // 镀铬/车标：#e6ecf5 metal .98 rough .1
            10: pbr(0xE6ECF5, rough: 0.1, metal: 0.98),
            // 座椅未匹配保留 GLB：base .2588 线性→sRGB≈.545
            // metal .077 rough .547
            11: pbr(0x8B8B8B, rough: 0.547, metal: 0.077),
            // 内饰黑在黑件表内
            12: blackTrim,
            // 类13：S5 深灰金属在黑件表；T5 灯座 #4d535b
            // metal .05 rough .8 clearcoat 0 ccRough .6 envInt .55
            13: isT5 ? pbr(0x4D535B, rough: 0.8, metal: 0.05,
                           clearCoatRough: 0.6, envIntensity: 0.55)
                     : blackTrim,
            // 刹车盘未匹配保留 GLB：base (.68,.70,.72) 线性
            // metal .95 rough .32
            14: pbr(0xD7DADC, rough: 0.32, metal: 0.95),
            // 充电口盖未匹配保留 GLB：base (.75,.75,.78) 线性
            // metal .601 rough .696 emissive .1216 线性
            15: {
                let m = pbr(0xE1E1E5, rough: 0.696, metal: 0.601)
                m.emission.contents = UIColor(red: 0.383, green: 0.383,
                                              blue: 0.383, alpha: 1)
                m.emission.intensity = 1
                return m
            }(),
        ]
        return StudioMaterials(paint: paint, caliper: caliper, wheel: wheel,
                               lightWhite: lightWhite, lightRed: lightRed,
                               all: elementOrder.map { byClass[$0] ?? paint })
    }

    /// 按部件拆几何:(部件号, 几何, 元素对应的材质类别)。T5 无部件
    /// 标记,只有车身一件;S5 车身+四门+四窗+后备箱共 10 件,
    /// 共用同一套顶点源,只是面按部件分桶。
    static func makeGeometries(isT5: Bool)
        -> [(part: Int, geometry: SCNGeometry, classes: [Int])]? {
        makeGeometries(spec: spec(isT5: isT5))
    }

    static func makeGeometries(spec: Spec)
        -> [(part: Int, geometry: SCNGeometry, classes: [Int])]? {
        guard let packed = Data(base64Encoded: spec.parts.joined()),
              packed.count > 6,
              let raw = try? (packed.subdata(in: 2..<(packed.count - 4)) as NSData)
                  .decompressed(using: .zlib) as Data
        else { return nil }
        let nv = spec.vertexCount, nf = spec.faceCount
        let posLoBytes = nv * 4, posHiBytes = nv, nrmBytes = nv * 2
        let uvBytes = nv * 4
        let clsBytes = (nf + 1) / 2
        let partBytes = spec.hasParts ? clsBytes : 0
        let idxOff = posLoBytes + posHiBytes + nrmBytes + uvBytes + clsBytes + partBytes
        guard raw.count > idxOff else { return nil }
        var positions = [Float](repeating: 0, count: nv * 3)
        var normals = [Float](repeating: 0, count: nv * 3)
        var uvs = [Float](repeating: 0, count: nv * 2)
        var indices = [UInt32](repeating: 0, count: nf * 3)
        var faceClass = [UInt8](repeating: 0, count: nf)
        var facePart = [UInt8](repeating: 0, count: nf)
        raw.withUnsafeBytes { buf in
            let base = buf.baseAddress!
            let posLo = base.assumingMemoryBound(to: UInt32.self)
            let posHi = (base + posLoBytes).assumingMemoryBound(to: UInt8.self)
            let nq = (base + posLoBytes + posHiBytes)
                .assumingMemoryBound(to: Int8.self)
            let uvq = (base + posLoBytes + posHiBytes + nrmBytes)
                .assumingMemoryBound(to: UInt16.self)
            let clsP = (base + posLoBytes + posHiBytes + nrmBytes + uvBytes)
                .assumingMemoryBound(to: UInt8.self)
            let lo = spec.lo
            let span = spec.span
            for i in 0..<nv {
                let w = posLo[i]
                let qx = Float(w & 0xFFF), qy = Float((w >> 12) & 0xFFF)
                let qz = Float(((w >> 24) & 0xFF) | (UInt32(posHi[i]) << 8))
                positions[i * 3] = lo[0] + qx / 4095 * span[0]
                positions[i * 3 + 1] = lo[1] + qy / 4095 * span[1]
                positions[i * 3 + 2] = lo[2] + qz / 4095 * span[2]
                var ox = Float(nq[i * 2]) / 127, oy = Float(nq[i * 2 + 1]) / 127
                var oz = 1 - abs(ox) - abs(oy)
                if oz < 0 {
                    let tx = (1 - abs(oy)) * (ox >= 0 ? 1 : -1)
                    oy = (1 - abs(ox)) * (oy >= 0 ? 1 : -1)
                    ox = tx
                }
                let il = 1 / max(0.0001, (ox * ox + oy * oy + oz * oz).squareRoot())
                normals[i * 3] = ox * il
                normals[i * 3 + 1] = oy * il
                normals[i * 3 + 2] = oz * il
                uvs[i * 2] = Float(uvq[i * 2]) / 65535
                uvs[i * 2 + 1] = Float(uvq[i * 2 + 1]) / 65535
            }
            let partP = clsP + clsBytes
            for t in 0..<nf {
                let b = clsP[t / 2]
                faceClass[t] = t % 2 == 0 ? (b & 0x0F) : (b >> 4)
                if spec.hasParts {
                    let pb = partP[t / 2]
                    facePart[t] = t % 2 == 0 ? (pb & 0x0F) : (pb >> 4)
                }
            }
            var ptr = base + idxOff
            let end = base + raw.count
            func readVarint() -> UInt32 {
                var result: UInt32 = 0, shift: UInt32 = 0
                while ptr < end {
                    let b = ptr.load(as: UInt8.self); ptr += 1
                    result |= UInt32(b & 0x7F) << shift
                    if b & 0x80 == 0 { break }
                    shift += 7
                }
                return result
            }
            func unzigzag(_ v: UInt32) -> Int32 {
                Int32(bitPattern: (v >> 1)) ^ -Int32(v & 1)
            }
            var a: UInt32 = 0
            for t in 0..<nf {
                a += readVarint()
                indices[t * 3] = a
                indices[t * 3 + 1] = UInt32(bitPattern: Int32(bitPattern: a) + unzigzag(readVarint()))
                indices[t * 3 + 2] = UInt32(bitPattern: Int32(bitPattern: a) + unzigzag(readVarint()))
            }
        }
        func source(_ values: [Float], _ semantic: SCNGeometrySource.Semantic,
                    _ components: Int) -> SCNGeometrySource {
            values.withUnsafeBufferPointer {
                SCNGeometrySource(data: Data(buffer: $0), semantic: semantic,
                                  vectorCount: nv, usesFloatComponents: true,
                                  componentsPerVector: components,
                                  bytesPerComponent: 4,
                                  dataOffset: 0, dataStride: components * 4)
            }
        }
        func element(_ idx: [UInt32]) -> SCNGeometryElement {
            idx.withUnsafeBufferPointer { buf in
                SCNGeometryElement(
                    data: Data(bytes: buf.baseAddress!, count: idx.count * 4),
                    primitiveType: .triangles,
                    primitiveCount: idx.count / 3, bytesPerIndex: 4)
            }
        }
        let sources = [source(positions, .vertex, 3),
                       source(normals, .normal, 3),
                       source(uvs, .texcoord, 2)]
        var buckets: [Int: [Int: [UInt32]]] = [:]  // part -> class -> idx
        for t in 0..<nf {
            buckets[Int(facePart[t]), default: [:]][Int(faceClass[t]),
                default: []].append(contentsOf: indices[(t * 3)..<(t * 3 + 3)])
        }
        return buckets.keys.sorted().map { part in
            let byClass = buckets[part] ?? [:]
            let classes = elementOrder.filter { !(byClass[$0]?.isEmpty ?? true) }
            let geo = SCNGeometry(sources: sources,
                                  elements: classes.map { element(byClass[$0] ?? []) })
            return (part: part, geometry: geo, classes: classes)
        }
    }
}
