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
                        + CarModelS5Data3.parts)
    }

    /// 材质类别：0车漆 1玻璃 2灯罩 3前灯 4尾灯 5卡钳 6轮毂 7轮胎
    /// 8黑件 9黑顶/亚克力 10镀铬 11座椅 12内饰 13灰金属 14刹车盘 15牌板
    /// 元素顺序：灯罩(2)/玻璃(1)放最后，半透明盖在内饰与灯组之上。
    static let elementOrder = [0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 2, 1]

    static func pbr(_ hex: UInt32, rough: CGFloat, metal: CGFloat = 0,
                    alpha: CGFloat = 1, clearCoat: CGFloat = 0,
                    clearCoatRough: CGFloat = 0.05,
                    envIntensity: CGFloat = 1) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        m.roughness.contents = rough
        m.metalness.contents = metal
        if clearCoat > 0 {
            m.clearCoat.contents = clearCoat
            m.clearCoatRoughness.contents = clearCoatRough
        }
        // 图一版 pbr 不设 reflective.intensity，保持默认。
        _ = envIntensity
        m.isDoubleSided = true
        return m
    }

    /// 车漆材质实例（原软件 MeshPhysicalMaterial 等价参数，§4）：
    /// 底色/金属/粗糙/清漆由车漆 preset×膜面质感在页面层套用；
    /// 金属漆片法线用程序化噪声图 repeat 28（原 flake_normal.webp 等价自生成）。
    static func paintMaterial() -> SCNMaterial {
        // 图一版（v1.1.32）车漆：非金属漫反射白底 rough0.27 + 清漆，
        // 靠 multiply/底色换色。金属漆+灯箱亮带环境图会把浅色车漆
        // 打成镜面纯白、门缝消失（v1.1.63/64 实测），故不用金属、
        // 不用漆片法线、不调 reflective。
        let m = pbr(0xF5F7FA, rough: 0.27, metal: 0,
                    clearCoat: 0.55, clearCoatRough: 0.12)
        // v1.1.68：清漆1+rough.05 的白色镜面反射叠在漫反射上，
        // 把红洗成粉、蓝洗成青、白打到纯白。清漆减半、反射压低。
        m.reflective.intensity = 0.38
        m.specular.intensity = 0.35
        m.diffuse.contents = UIColor(red: 0.90, green: 0.91, blue: 0.92,
                                     alpha: 1)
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
            // 法线贴图底色 (128,128,255) 上叠细微随机倾斜 = 金属漆片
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

    /// 16 类材质全套（原软件 §8/§9 重映射表）。paint/caliper/wheel/
    /// lightWhite/lightRed 为页面层持有并改参数的实例，其余固定。
    struct StudioMaterials {
        let paint: SCNMaterial
        let caliper: SCNMaterial
        let wheel: SCNMaterial
        let lightWhite: SCNMaterial
        let lightRed: SCNMaterial
        let all: [SCNMaterial] // 与 elementOrder 对应
    }

    static func studioMaterials() -> StudioMaterials {
        let paint = paintMaterial()
        // 卡钳 §7：metal.65 rough.24 clearcoat.85，只换色
        let caliper = pbr(0x4DB82E, rough: 0.30, metal: 0.2)
        // 轮毂 §7：默认枪灰锻造
        let wheel = pbr(0x292E36, rough: 0.30, metal: 0.75)
        // 前灯 §8：rough.12 metal.1 clearcoat1，开关改色/自发光
        // 日行灯图一版：PBR 自发光光导（旧 10 类），不是 constant
        // 常亮、且写深度；constant+不写深度时被灯座/灯罩压住不亮。
        let lightWhite = pbr(0xEBF5FF, rough: 0.15, metal: 0.1)
        lightWhite.emission.contents = UIColor(red: 0.88, green: 0.93,
                                               blue: 1, alpha: 1)
        lightWhite.emission.intensity = 2.6
        // 尾灯 §8：rough.15
        let lightRed = pbr(0x8C0808, rough: 0.20, metal: 0.1)
        lightRed.emission.contents = UIColor(red: 0.90, green: 0.05,
                                             blue: 0.04, alpha: 1)
        lightRed.emission.intensity = 1.9
        // 玻璃 §9：隐私玻璃 level60，色 #161a24↔#04050a 插值≈#0B0E14，
        // opacity .3+.62×.6=.67，envInt 2.2，depthWrite 关
        // v1.1.68：玻璃 rough.05+清漆1+dualLayer 双层反射把车顶/
        // 车窗反成一片白。粗糙抬高、清漆减半、改单层、环境反射压低。
        let glass = pbr(0x0A0F14, rough: 0.14, alpha: 0.55,
                        clearCoat: 0.35, clearCoatRough: 0.12)
        glass.isDoubleSided = false
        glass.writesToDepthBuffer = false
        glass.transparencyMode = .singleLayer
        glass.reflective.intensity = 0.22
        glass.specular.intensity = 0.35
        // 灯罩 §9：lamp_glass_smoke #353b44 透明.42 / 灯玻璃 #dde8f5 透明.24
        // 两类并入一类取中间值
        // v1.1.68 追加：前灯罩灰蒙蒙不透——深灰 diffuse+金属+
        // 清漆1+dualLayer 双层把灯组盖住。改浅烟晶、alpha 0.12、
        // 去金属、清漆减到 0.3、单层、反射压低，日行灯透出来。
        let lampGlass = pbr(0x8FA3B5, rough: 0.10, metal: 0, alpha: 0.12,
                            clearCoat: 0.3, clearCoatRough: 0.10)
        lampGlass.isDoubleSided = false
        lampGlass.writesToDepthBuffer = false
        lampGlass.transparencyMode = .singleLayer
        lampGlass.reflective.intensity = 0.20
        lampGlass.specular.intensity = 0.35
        let blackRoof = pbr(0x08090B, rough: 0.34, metal: 0)
        blackRoof.reflective.intensity = 0.25
        blackRoof.specular.intensity = 0.35
        let byClass: [Int: SCNMaterial] = [
            0: paint,
            1: glass,
            2: lampGlass,
            3: lightWhite,
            4: lightRed,
            5: caliper,
            6: wheel,
            7: pbr(0x090A0B, rough: 0.62),                // 黑饰件/轮胎（图一 2 类）
            8: pbr(0x090A0B, rough: 0.62),                // 黑件/底盘/灯座（图一 2 类）
            9: blackRoof,    // 黑顶/亚克力黑（v1.1.68 压环境反射防偏白）
            10: pbr(0xC7D1DB, rough: 0.18, metal: 0.9),   // 镀铬/车标（图一 3 类）
            11: pbr(0x6B6963, rough: 0.60),               // 内饰座椅（图一 7 类）
            12: pbr(0x242426, rough: 0.65),               // 内饰深色（图一 8 类）
            13: pbr(0x9EA8B3, rough: 0.30, metal: 0.7),   // 内饰金属/窗框银饰（图一 9/13 类）
            14: pbr(0x8C949E, rough: 0.32, metal: 0.7),   // 刹车盘（图一 13 类）
            15: pbr(0xBFC4CC, rough: 0.35, metal: 0.4),   // 充电口盖/牌板（图一 12 类）
        ]
        return StudioMaterials(paint: paint, caliper: caliper, wheel: wheel,
                               lightWhite: lightWhite, lightRed: lightRed,
                               all: elementOrder.map { byClass[$0] ?? paint })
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
        let uvBytes = nv * 4
        let clsBytes = (nf + 1) / 2
        let idxOff = posLoBytes + posHiBytes + nrmBytes + uvBytes + clsBytes
        guard raw.count > idxOff else { return nil }
        var positions = [Float](repeating: 0, count: nv * 3)
        var normals = [Float](repeating: 0, count: nv * 3)
        var uvs = [Float](repeating: 0, count: nv * 2)
        var indices = [UInt32](repeating: 0, count: nf * 3)
        var faceClass = [UInt8](repeating: 0, count: nf)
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
                                     source(normals, .normal, 3),
                                     source(uvs, .texcoord, 2)],
                           elements: elements)
    }
}
