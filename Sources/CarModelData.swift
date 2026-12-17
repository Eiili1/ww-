import CoreImage
import Foundation
import SceneKit
import UIKit

/// AI 图生3D 车模（腾讯混元3D 多视角 V3.6，24款阿尔法S5 白车黑顶）四视角定版：
/// 可见外壳保留原三角面/原UV/原贴图，UV感知聚类减面 560271顶点/684459面，
/// 深色玻璃/黑顶/白车身与四视角预览一致，无顶点色无玻璃壳。
/// 比例真车 4.82×1.48×1.93m，车头 +X、车底 y=0。单元素单贴图材质。
/// 编码：位置12bit+UV12bit+八面体法线+索引差分varint，zlib+base64 分片。
enum CarModelData {
    static let vertexCount = 560271
    static let faceCount = 684459
    static var parts: [String] {
        CarModelData2.parts + CarModelData3.parts + CarModelData4.parts
            + CarModelData5.parts + CarModelData6.parts
            + CarModelData7.parts + CarModelData8.parts
    }

    static func makeTexture() -> UIImage? {
        // 展厅贴图已离线重刷为干净底色（纯白漆/深玻璃），直出不滤镜，
        // 光泽靠 PBR 清漆+环境反射，不再曝光洗白
        guard let data = Data(base64Encoded: CarModelTexture.parts.joined())
        else { return nil }
        return UIImage(data: data)
    }

    /// 车身材质：PBR + 清漆层，漆面有环境反射光泽（展厅质感）
    static func bodyMaterial() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = makeTexture() ?? UIColor.white
        m.roughness.contents = 0.34
        m.metalness.contents = 0.0
        m.clearCoat.contents = 1.0
        m.clearCoatRoughness.contents = 0.08
        m.isDoubleSided = true
        return m
    }

    /// 玻璃house材质：深邃蓝黑、低粗糙高清漆，环境反射勾轮廓，一体不透内饰
    static func glassMaterial() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(red: 0.015, green: 0.025, blue: 0.040, alpha: 1)
        m.roughness.contents = 0.06
        m.metalness.contents = 0.0
        m.clearCoat.contents = 1.0
        m.clearCoatRoughness.contents = 0.04
        m.isDoubleSided = true
        return m
    }

    /// 玻璃面掩码（与编码面序一致）
    static func glassMask() -> [Bool]? {
        guard let packed = Data(base64Encoded: CarModelGlass.parts.joined()),
              packed.count > 6,
              let raw = try? (packed.subdata(in: 2..<(packed.count - 4)) as NSData)
                  .decompressed(using: .zlib) as Data,
              raw.count * 8 >= faceCount
        else { return nil }
        return (0..<faceCount).map { i in
            (raw[i / 8] >> UInt8(7 - i % 8)) & 1 == 1
        }
    }

    static func makeGeometry() -> SCNGeometry? {
        guard let packed = Data(base64Encoded: parts.joined()), packed.count > 6,
              let raw = try? (packed.subdata(in: 2..<(packed.count - 4)) as NSData)
                  .decompressed(using: .zlib) as Data
        else { return nil }
        let nv = vertexCount, nf = faceCount
        let posLoBytes = nv * 4, posHiBytes = nv, uvBytes = nv * 4, nrmBytes = nv * 2
        let idxOff = posLoBytes + posHiBytes + uvBytes + nrmBytes
        guard raw.count > idxOff else { return nil }
        var positions = [Float](repeating: 0, count: nv * 3)
        var normals = [Float](repeating: 0, count: nv * 3)
        var texcoords = [Float](repeating: 0, count: nv * 2)
        var indices = [UInt32](repeating: 0, count: nf * 3)
        raw.withUnsafeBytes { buf in
            let base = buf.baseAddress!
            let posLo = base.assumingMemoryBound(to: UInt32.self)
            let posHi = (base + posLoBytes).assumingMemoryBound(to: UInt8.self)
            let uvP = (base + posLoBytes + posHiBytes).assumingMemoryBound(to: UInt32.self)
            let nq = (base + posLoBytes + posHiBytes + uvBytes)
                .assumingMemoryBound(to: Int8.self)
            let lo: [Float] = [-2.41, 0, -0.965]
            let span: [Float] = [4.82, 1.48, 1.93]
            for i in 0..<nv {
                let w = posLo[i]
                let qx = Float(w & 0xFFF), qy = Float((w >> 12) & 0xFFF)
                let qz = Float(((w >> 24) & 0xFF) | (UInt32(posHi[i]) << 8))
                positions[i * 3] = lo[0] + qx / 4095 * span[0]
                positions[i * 3 + 1] = lo[1] + qy / 4095 * span[1]
                positions[i * 3 + 2] = lo[2] + qz / 4095 * span[2]
                let uw = uvP[i]
                texcoords[i * 2] = Float(uw & 0xFFF) / 4095
                texcoords[i * 2 + 1] = Float((uw >> 12) & 0xFFF) / 4095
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
        // 双元素：车身面（贴图）+ 玻璃面（深色材质），玻璃不靠贴图刷，
        // 内饰面与车漆共用贴图岛也不会透乱纹
        func element(_ idx: [UInt32]) -> SCNGeometryElement {
            idx.withUnsafeBufferPointer { buf in
                SCNGeometryElement(
                    data: Data(bytes: buf.baseAddress!, count: idx.count * 4),
                    primitiveType: .triangles,
                    primitiveCount: idx.count / 3, bytesPerIndex: 4)
            }
        }
        var elements = [element(indices)]
        if let mask = glassMask() {
            var bodyIdx: [UInt32] = []
            var glassIdx: [UInt32] = []
            bodyIdx.reserveCapacity(nf * 2)
            glassIdx.reserveCapacity(nf)
            for t in 0..<nf {
                if mask[t] {
                    glassIdx.append(contentsOf: indices[(t * 3)..<(t * 3 + 3)])
                } else {
                    bodyIdx.append(contentsOf: indices[(t * 3)..<(t * 3 + 3)])
                }
            }
            elements = [element(bodyIdx), element(glassIdx)]
        }
        return SCNGeometry(sources: [source(positions, .vertex, 3),
                                     source(normals, .normal, 3),
                                     source(texcoords, .texcoord, 2)],
                           elements: elements)
    }
}
