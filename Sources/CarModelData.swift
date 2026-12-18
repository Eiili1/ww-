import Foundation
import SceneKit
import UIKit

/// 高模车模（Blender 高模逐件减面：445203顶点/847771面，灯组保面+去前后灯罩面露原光导，24款阿尔法S5
/// 白车黑顶绿卡钳、真内饰透玻璃）。材质按面类别合并为 15 类多元素渲染：
/// 车漆单独乘色换色，玻璃半透明，内饰/轮毂/灯组各归其类，无贴图。
/// 比例真车 4.80×1.53×2.10m（含后视镜），车头 +X、车底 y=0。
/// 编码：位置12bit+八面体法线+面类别4bit+索引差分varint，zlib+base64 分片。
enum CarModelData {
    static let vertexCount = 445203
    static let faceCount = 847771
    /// 元素顺序：玻璃(1)放最后，保证半透明混合盖在内饰之上
    static let elementOrder = [0, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 13, 14, 11, 1]
    static var parts: [String] {
        CarModelData2.parts + CarModelData3.parts + CarModelData4.parts
            + CarModelData5.parts + CarModelData6.parts
            + CarModelData7.parts + CarModelData8.parts
    }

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

    /// 灯罩烟晶：前后灯罩面已在几何中剔除、原光导直接露出；剩余灯罩面高透，不遮原灯
    static func lampLensMaterial() -> SCNMaterial {
        let m = pbr(0.05, 0.06, 0.08, rough: 0.08, metal: 0.2, alpha: 0.18)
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

    /// 玻璃材质：深邃蓝黑半透明，透见真内饰
    static func glassMaterial() -> SCNMaterial {
        let m = pbr(0.03, 0.05, 0.07, rough: 0.06, alpha: 0.58)
        m.clearCoat.contents = 1.0
        m.clearCoatRoughness.contents = 0.04
        m.isDoubleSided = false
        m.transparencyMode = .dualLayer
        m.writesToDepthBuffer = false
        return m
    }

    /// 15 类材质，顺序与 elementOrder 对应；body 为可换色的车漆材质实例
    static func materials(body: SCNMaterial) -> [SCNMaterial] {
        let byClass: [Int: SCNMaterial] = [
            0: body,
            1: glassMaterial(),
            2: pbr(0.035, 0.037, 0.042, rough: 0.62),          // 黑饰件/轮胎
            3: pbr(0.78, 0.82, 0.86, rough: 0.18, metal: 0.9), // 镀铬/明银
            4: pbr(0.16, 0.18, 0.21, rough: 0.30, metal: 0.75), // 枪灰/轮毂
            5: pbr(0.45, 0.02, 0.03, rough: 0.22, metal: 0.1,
                   emission: UIColor(red: 0.80, green: 0.03, blue: 0.04, alpha: 1),
                   emissionIntensity: 1.9), // 尾灯原光导深超红
            6: pbr(0.45, 0.78, 0.08, rough: 0.30, metal: 0.1), // 绿卡钳
            7: pbr(0.78, 0.75, 0.70, rough: 0.55),             // 内饰浅色
            8: pbr(0.05, 0.055, 0.065, rough: 0.50),           // 内饰深色
            9: pbr(0.62, 0.66, 0.70, rough: 0.30, metal: 0.7), // 内饰金属
            10: pbr(0.88, 0.94, 1.0, rough: 0.15, metal: 0.1,
                    emission: UIColor(red: 0.82, green: 0.90, blue: 1.0, alpha: 1),
                    emissionIntensity: 2.6), // 日行灯/原光导亮
            11: lampLensMaterial(), // 灯罩烟晶半透
            12: pbr(0.82, 0.84, 0.86, rough: 0.35, metal: 0.2), // 牌板
            13: pbr(0.42, 0.45, 0.49, rough: 0.32, metal: 0.5), // 冰银饰条
            14: pbr(0.02, 0.022, 0.03, rough: 0.16, metal: 0.1), // 曜石黑/黑顶
        ]
        return elementOrder.map { byClass[$0] ?? body }
    }

    static func makeGeometry() -> SCNGeometry? {
        guard let packed = Data(base64Encoded: parts.joined()), packed.count > 6,
              let raw = try? (packed.subdata(in: 2..<(packed.count - 4)) as NSData)
                  .decompressed(using: .zlib) as Data
        else { return nil }
        let nv = vertexCount, nf = faceCount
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
            let lo: [Float] = [-2.41, 0, -1.05]
            let span: [Float] = [4.82, 1.54, 2.10]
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
