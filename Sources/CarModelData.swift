import Foundation
import SceneKit
import UIKit

/// AI 图生3D 车模（腾讯混元3D 多视角 V3.6，24款阿尔法S5 白车黑顶）：
/// 153017顶点/180000面（原1988970面二次误差减面），比例修正真车 4.82×1.48×1.93m，车头 +X、车底 y=0。
/// 玻璃面(22216面，前挡/后挡/侧窗/全景天幕)单独第2元素走透明材质透见程序内饰白座椅。
/// 贴图2048区域重绘(车身纯白/黑顶/灯组轮毂保留)去图集裂纹。编码：位置12bit+UV12bit+八面体法线(邻域平滑)+索引差分varint(玻璃段重置)，
/// zlib+base64 分片 CarModelData2-8（勿用 + 拼接字符串，编译会挂）。
enum CarModelData {
    static let vertexCount = 153017
    static let faceCount = 180000
    static let opaqueFaceCount = 157784
    static let glassFaceCount = 22216
    static var parts: [String] {
        CarModelData2.parts + CarModelData3.parts + CarModelData4.parts
            + CarModelData5.parts + CarModelData6.parts
            + CarModelData7.parts + CarModelData8.parts
    }

    static func makeTexture() -> UIImage? {
        guard let data = Data(base64Encoded: CarModelTexture.parts.joined())
        else { return nil }
        return UIImage(data: data)
    }

    static func makeGeometry() -> SCNGeometry? {
        // Python zlib 是封装格式，苹果 .zlib 只认裸 DEFLATE，剥2字节头+4字节尾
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
                if t == opaqueFaceCount { a = 0 }  // 玻璃段差分重置(与编码端一致)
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
        // 双元素: [0]=不透明车身(UV贴图) [1]=玻璃(透明材质, 透见内饰)
        let opaqueElement = indices.withUnsafeBufferPointer { buf in
            SCNGeometryElement(
                data: Data(bytes: buf.baseAddress!,
                           count: opaqueFaceCount * 3 * 4),
                primitiveType: .triangles,
                primitiveCount: opaqueFaceCount, bytesPerIndex: 4)
        }
        let glassElement = indices.withUnsafeBufferPointer { buf in
            SCNGeometryElement(
                data: Data(bytes: buf.baseAddress! + opaqueFaceCount * 3,
                           count: glassFaceCount * 3 * 4),
                primitiveType: .triangles,
                primitiveCount: glassFaceCount, bytesPerIndex: 4)
        }
        return SCNGeometry(sources: [source(positions, .vertex, 3),
                                     source(normals, .normal, 3),
                                     source(texcoords, .texcoord, 2)],
                           elements: [opaqueElement, glassElement])
    }
}
