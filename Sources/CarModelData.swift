import Foundation
import SceneKit
import UIKit

/// 3D 车模（智行车衣工坊 S5/T5 模型离线转换，替换旧高模）：
/// S5 137282 顶点/186570 面（按真车长 4.82m 缩放，左右后视镜独立分片可折叠），
/// T5 333735 顶点/459982 面（长 4.70m，无部件节点，后视镜不折叠、不假装）。
/// 材质按面类别合并为 15 类多元素渲染：车漆单独乘色换色，玻璃半透明透内饰，
/// 灯组自发光，卡钳统一绿色。车头 +X、车底 y=0。
/// 编码：位置12bit+八面体法线+面类别4bit+索引差分varint，zlib+base64 分片。
enum CarModelData {
    struct Spec {
        let vertexCount: Int
        let faceCount: Int
        let lo: [Float]
        let span: [Float]
        let parts: [String]
    }

    static func spec(isT5: Bool) -> Spec {
        if isT5 {
            return Spec(vertexCount: 333735, faceCount: 459982,
                        lo: [-2.35, 0, -1.11095], span: [4.70, 1.67224, 2.22191],
                        parts: CarModelT5Data.parts + CarModelT5Data2.parts
                            + CarModelT5Data3.parts)
        }
        // 主体（不含可动部件与后视镜，部件见 s5PartSpecs，合计面数同原整车）
        return Spec(vertexCount: 97435, faceCount: 142112,
                    lo: [-2.41, 0, -0.96254], span: [4.82, 1.50386, 1.92713],
                    parts: CarModelS5Data.parts + CarModelS5Data2.parts)
    }

    /// S5 左右后视镜独立几何（枢轴在镜根内侧，锁车折叠绕 Y 轴转）。
    /// 几何坐标已是整车坐标，节点 pivot 设到镜根即可原地折叠。
    static func mirrorSpecs() -> (left: Spec, right: Spec,
                                  leftPivot: SCNVector3, rightPivot: SCNVector3) {
        let left = Spec(vertexCount: 1930, faceCount: 2681,
                        lo: [0.52540, 0.95642, -1.07270],
                        span: [0.23152, 0.21701, 0.22495],
                        parts: CarModelS5Data2.mirrorLParts)
        let right = Spec(vertexCount: 1931, faceCount: 2682,
                         lo: [0.52540, 0.95642, 0.84775],
                         span: [0.23152, 0.21701, 0.22495],
                         parts: CarModelS5Data2.mirrorRParts)
        // 枢轴：镜体靠车身一侧根部（x 中部、y 中部、z 内侧边缘）
        return (left, right,
                SCNVector3(0.64, 1.06, -0.86),
                SCNVector3(0.64, 1.06, 0.86))
    }

    /// S5 可动部件独立几何（整车坐标）：四门/充电口盖/后备箱/尾翼。
    /// 源模型命名节点分区拆出；T5 单 mesh 无分区，返回空不冒充。
    static func s5PartSpecs() -> [(id: String, spec: Spec)] {
        [
            ("doorFL", Spec(vertexCount: 5725, faceCount: 6711,
                            lo: [-0.23247, 0.25083, -0.95501],
                            span: [1.18646, 1.16196, 0.30213],
                            parts: CarModelS5PartsData.doorFLParts)),
            ("doorFR", Spec(vertexCount: 5724, faceCount: 6753,
                            lo: [-0.23247, 0.25083, 0.6554],
                            span: [1.18646, 1.16086, 0.30166],
                            parts: CarModelS5PartsData.doorFRParts)),
            ("doorRL", Spec(vertexCount: 5206, faceCount: 5796,
                            lo: [-1.26709, 0.27286, -0.96066],
                            span: [1.08994, 1.14139, 0.31295],
                            parts: CarModelS5PartsData.doorRLParts)),
            ("doorRR", Spec(vertexCount: 5193, faceCount: 5749,
                            lo: [-1.26709, 0.27286, 0.65023],
                            span: [1.09112, 1.14066, 0.31248],
                            parts: CarModelS5PartsData.doorRRParts)),
            ("cap", Spec(vertexCount: 335, faceCount: 386,
                         lo: [-1.71084, 0.8711, -0.94607],
                         span: [0.22246, 0.14249, 0.0673],
                         parts: CarModelS5PartsData.capParts)),
            ("trunk", Spec(vertexCount: 9525, faceCount: 10097,
                           lo: [-2.40647, 0.56996, -0.59735],
                           span: [0.52967, 0.62982, 1.19487],
                           parts: CarModelS5PartsData.trunkParts)),
            ("spoiler", Spec(vertexCount: 7020, faceCount: 7374,
                             lo: [-2.41, 0.97393, -0.60206],
                             span: [0.36253, 0.16893, 1.20616],
                             parts: CarModelS5PartsData.spoilerParts)),
        ]
    }

    /// S5 四门玻璃独立几何（v1.1.38 升降动画）：源模型本就是
    /// WINDOW_FL/FR/RL/RR 独立节点，离线从门几何按玻璃类面
    /// （class 1，前门 384 面/后门 412 面）拆出，lo/span 与所在
    /// 门相同（整车坐标）；挂在对应门节点下随门开合，自身下滑
    /// 入门内。T5 无分区不做、不冒充。
    static func s5WindowSpecs() -> [(id: String, parent: String, spec: Spec)] {
        [
            ("winFL", "doorFL", Spec(vertexCount: 272, faceCount: 384,
                            lo: [-0.23247, 0.25083, -0.95501],
                            span: [1.18646, 1.16196, 0.30213],
                            parts: CarModelS5PartsData.doorFLWinParts)),
            ("winFR", "doorFR", Spec(vertexCount: 272, faceCount: 384,
                            lo: [-0.23247, 0.25083, 0.6554],
                            span: [1.18646, 1.16086, 0.30166],
                            parts: CarModelS5PartsData.doorFRWinParts)),
            ("winRL", "doorRL", Spec(vertexCount: 292, faceCount: 412,
                            lo: [-1.26709, 0.27286, -0.96066],
                            span: [1.08994, 1.14139, 0.31295],
                            parts: CarModelS5PartsData.doorRLWinParts)),
            ("winRR", "doorRR", Spec(vertexCount: 292, faceCount: 412,
                            lo: [-1.26709, 0.27286, 0.65023],
                            span: [1.09112, 1.14066, 0.31248],
                            parts: CarModelS5PartsData.doorRRWinParts)),
        ]
    }

    /// 元素顺序：灯罩(11)/玻璃(1)放最后，保证半透明混合盖在内饰与灯组之上
    static let elementOrder = [0, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 13, 14, 11, 1]

    private static func pbr(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat,
                            rough: CGFloat, metal: CGFloat = 0,
                            alpha: CGFloat = 1,
                            emission: UIColor? = nil,
                            emissionIntensity: CGFloat = 2.2) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(red: r, green: g, blue: b, alpha: alpha)
        m.roughness.contents = rough
        m.metalness.contents = metal
        m.isDoubleSided = true
        if let emission { m.emission.contents = emission; m.emission.intensity = emissionIntensity }
        return m
    }

    /// 灯罩烟晶半透（S5 灯罩 alpha 0.22 / T5 烟晶罩），不遮自发光光导
    static func lampLensMaterial() -> SCNMaterial {
        let m = pbr(0.30, 0.34, 0.40, rough: 0.06, metal: 0.15, alpha: 0.28)
        m.clearCoat.contents = 1.0
        m.clearCoatRoughness.contents = 0.04
        m.isDoubleSided = false
        m.transparencyMode = .dualLayer
        m.writesToDepthBuffer = false
        return m
    }

    /// 车身材质：PBR + 清漆层，白色底乘车漆色换色
    static func bodyMaterial() -> SCNMaterial {
        let m = pbr(0.96, 0.97, 0.98, rough: 0.27)
        m.clearCoat.contents = 1.0
        m.clearCoatRoughness.contents = 0.05
        return m
    }

    /// 玻璃材质：深邃蓝黑半透明（源模型 alpha 约 0.35–0.42），透见真内饰
    static func glassMaterial() -> SCNMaterial {
        let m = pbr(0.04, 0.06, 0.08, rough: 0.05, alpha: 0.45)
        m.clearCoat.contents = 1.0
        m.clearCoatRoughness.contents = 0.04
        m.isDoubleSided = false
        m.transparencyMode = .dualLayer
        m.writesToDepthBuffer = false
        return m
    }

    /// 15 类材质，顺序与 elementOrder 对应；body 为可换色的车漆材质实例。
    /// 两车型共用一套：S5 原红卡钳与 T5 绿卡钳同归 6 类统一绿色；
    /// T5 原灯组无自发光，5/10 类自发光即修复；T5 玻璃靠 1 类半透明修复。
    /// caliper 为可换色卡钳材质实例（6 类）；vertexColored 时 3/4 类
    /// diffuse 置白、原色与轮毂色由顶点色承载（3D 页），主页小车模
    /// 无顶点色走默认原色。
    static func materials(body: SCNMaterial,
                          caliper: SCNMaterial? = nil,
                          vertexColored: Bool = false) -> [SCNMaterial] {
        let byClass: [Int: SCNMaterial] = [
            0: body,
            1: glassMaterial(),
            2: pbr(0.035, 0.037, 0.042, rough: 0.62),          // 黑饰件/轮胎/底盘/灯座
            3: vertexColored
                ? pbr(1, 1, 1, rough: 0.18, metal: 0.9)
                : pbr(0.78, 0.82, 0.86, rough: 0.18, metal: 0.9), // 镀铬/明银轮毂/车标
            4: vertexColored
                ? pbr(1, 1, 1, rough: 0.30, metal: 0.75)
                : pbr(0.16, 0.18, 0.21, rough: 0.30, metal: 0.75), // 枪灰/深色轮毂
            5: pbr(0.55, 0.03, 0.03, rough: 0.20, metal: 0.1,
                   emission: UIColor(red: 0.90, green: 0.05, blue: 0.04, alpha: 1),
                   emissionIntensity: 1.9), // 尾灯红光导自发光
            6: caliper ?? pbr(0.30, 0.72, 0.18, rough: 0.30, metal: 0.2), // 卡钳（可换色，默认原厂绿）
            7: pbr(0.42, 0.41, 0.39, rough: 0.60),             // 内饰座椅
            8: pbr(0.14, 0.14, 0.15, rough: 0.65),             // 内饰深色
            9: pbr(0.62, 0.66, 0.70, rough: 0.30, metal: 0.7), // 内饰金属
            10: pbr(0.92, 0.96, 1.0, rough: 0.15, metal: 0.1,
                    emission: UIColor(red: 0.88, green: 0.93, blue: 1.0, alpha: 1),
                    emissionIntensity: 2.6), // 日行灯/前灯光导自发光
            11: lampLensMaterial(), // 灯罩烟晶半透
            12: pbr(0.75, 0.77, 0.80, rough: 0.35, metal: 0.4), // 充电口盖/牌板
            13: pbr(0.55, 0.58, 0.62, rough: 0.32, metal: 0.7), // 刹车盘/窗框银饰
            14: pbr(0.03, 0.035, 0.045, rough: 0.16, metal: 0.2), // 黑顶/亚克力黑
        ]
        return elementOrder.map { byClass[$0] ?? body }
    }

    static func makeGeometry(isT5: Bool) -> SCNGeometry? {
        makeGeometry(spec: spec(isT5: isT5))
    }

    static func makeGeometry(spec: Spec) -> SCNGeometry? {
        guard let packed = Data(base64Encoded: spec.parts.joined()),
              packed.count > 6,
              let raw = try? (packed.subdata(in: 2..<(packed.count - 4)) as NSData)
                  .decompressed(using: .zlib) as Data
        else { return nil }
        let nv = spec.vertexCount, nf = spec.faceCount
        let posLoBytes = nv * 4, posHiBytes = nv, nrmBytes = nv * 2
        let clsBytes = (nf + 1) / 2
        let idxOff = posLoBytes + posHiBytes + nrmBytes + clsBytes
        guard raw.count > idxOff else { return nil }
        var positions = [Float](repeating: 0, count: nv * 3)
        var normals = [Float](repeating: 0, count: nv * 3)
        var indices = [UInt32](repeating: 0, count: nf * 3)
        var faceClass = [UInt8](repeating: 0, count: nf)
        raw.withUnsafeBytes { buf in
            let base = buf.baseAddress!
            let posLo = base.assumingMemoryBound(to: UInt32.self)
            let posHi = (base + posLoBytes).assumingMemoryBound(to: UInt8.self)
            let nq = (base + posLoBytes + posHiBytes)
                .assumingMemoryBound(to: Int8.self)
            let clsP = (base + posLoBytes + posHiBytes + nrmBytes)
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
            }
            for t in 0..<nf {
                let b = clsP[t / 2]
                faceClass[t] = t % 2 == 0 ? (b & 0x0F) : (b >> 4)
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
        var buckets: [Int: [UInt32]] = [:]
        for t in 0..<nf {
            buckets[Int(faceClass[t]), default: []]
                .append(contentsOf: indices[(t * 3)..<(t * 3 + 3)])
        }
        let elements = elementOrder.map { element(buckets[$0] ?? []) }
        return SCNGeometry(sources: [source(positions, .vertex, 3),
                                     source(normals, .normal, 3)],
                           elements: elements)
    }
}
