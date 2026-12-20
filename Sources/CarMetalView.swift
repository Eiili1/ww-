import SwiftUI
import MetalKit
import WidgetKit
import simd

// 3D 看车 Metal 自写渲染（2026-12-20，Yard 拍板换引擎）：
// 照原软件 Three.js 管线复刻——ACESFilmic 色调映射（曝光 .98）、
// 灯箱场景烘焙环境图按粗糙度 mip 采样（近似 PMREM sigma .035 模糊）、
// MeshPhysicalMaterial PBR（GGX+清漆层+虹彩薄膜近似+金属漆片法线扰动）、
// 半球光+主/补方向光。参数全部照原软件表，不自创。
// 与 SceneKit 版差异：色调曲线/环境采样/清漆反射由自写 shader 决定，
// 不再受 SceneKit 曝光偏移近似限制。页面/面板/手势/部位点击/彩绘/
// 涂鸦/存图逻辑与上一版一致，只换渲染层。

// MARK: - Shader

private let carShaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Frame {
    float4x4 viewProj;
    float4 camPos;      // xyz 相机位置
    float4 mainDir;     // xyz 指向光源方向（归一）
    float4 mainColor;   // rgb 线性色, w 强度
    float4 fillDir;
    float4 fillColor;
    float4 hemiSky;     // rgb 线性色, w 强度
    float4 hemiGround;  // rgb 线性色
    float4 misc;        // x 曝光, y 时间(未用)
};
struct Material {
    float4 baseColor;   // rgb 线性, a 透明度
    float4 emissive;    // rgb 线性, w 强度
    float4 params;      // metal, rough, clearcoat, ccRough
    float4 params2;     // envIntensity(已乘场景档), reflectivity, iridescence, iridIOR
    float4 flags;       // x 用贴图, y 漆片扰动, z 地面模式(0车身 1阴影 2前光池 3后光池), w 整体透明度
};

struct VIn {
    float3 pos [[attribute(0)]];
    float3 normal [[attribute(1)]];
    float2 uv [[attribute(2)]];
};
struct VOut {
    float4 clip [[position]];
    float3 worldPos;
    float3 normal;
    float2 uv;
};

vertex VOut carVertex(VIn in [[stage_in]],
                      constant Frame &frame [[buffer(1)]]) {
    VOut out;
    out.clip = frame.viewProj * float4(in.pos, 1.0);
    out.worldPos = in.pos;
    out.normal = in.normal;
    out.uv = in.uv;
    return out;
}

static float3 acesFitted(float3 color) {
    // Three.js ACESFilmicToneMapping 同式：color *= exposure/0.6 后
    // ACESInputMat -> RRT/ODT 拟合 -> ACESOutputMat
    const float3x3 ACESInputMat = float3x3(
        float3(0.59719, 0.07600, 0.02840),
        float3(0.35458, 0.90834, 0.13383),
        float3(0.04823, 0.01566, 0.83777));
    const float3x3 ACESOutputMat = float3x3(
        float3( 1.60475, -0.10208, -0.00327),
        float3(-0.53108,  1.10813, -0.07276),
        float3(-0.07367, -0.00605,  1.07602));
    color = ACESInputMat * color;
    float3 a = color * (color + 0.0245786) - 0.000090537;
    float3 b = color * (0.983729 * color + 0.4329510) + 0.238081;
    color = a / b;
    color = ACESOutputMat * color;
    return saturate(color);
}
static float3 toSRGB(float3 c) {
    return mix(c * 12.92, 1.055 * pow(c, float3(1.0 / 2.4)) - 0.055,
               step(0.0031308, c));
}
static float ggxD(float rough, float ndh) {
    float a = rough * rough;
    float a2 = a * a;
    float d = ndh * ndh * (a2 - 1.0) + 1.0;
    return a2 / max(3.14159265 * d * d, 1e-6);
}
static float ggxVisibility(float rough, float ndv, float ndl) {
    // Three.js BRDF_GGX 的相关 Smith 可见性项（返回 D*V*F 中的 V）
    float a = rough * rough;
    float a2 = a * a;
    float gv = ndl * sqrt(ndv * ndv * (1.0 - a2) + a2);
    float gl = ndv * sqrt(ndl * ndl * (1.0 - a2) + a2);
    return 0.5 / max(gv + gl, 1e-6);
}
static float2 envDFG(float rough, float ndv) {
    // Three.js DFG LUT 的解析近似（split-sum 环境 BRDF）
    const float4 c0 = float4(-1.0, 0.0275, -0.572, 0.022);
    const float4 c1 = float4(1.0, 0.0425, 1.04, -0.04);
    float4 r = rough * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28 * ndv)) * r.x + r.y;
    return float2(-1.04, 1.04) * a004 + r.zw;
}
static void multiscattering(float2 fab, float3 f0,
                            thread float3 &single,
                            thread float3 &multi) {
    float3 fssEss = f0 * fab.x + fab.y;
    float ess = fab.x + fab.y;
    float ems = 1.0 - ess;
    float3 favg = f0 + (1.0 - f0) * 0.047619;
    float3 fms = fssEss * favg / max(1.0 - ems * favg, float3(1e-4));
    single += fssEss;
    multi += fms * ems;
}
static float3 envSample(texture2d<float> env, sampler s,
                        float3 dir, float lod) {
    float u = atan2(dir.z, dir.x) / 6.2831853 + 0.5;
    float v = 0.5 - asin(clamp(dir.y, -1.0, 1.0)) / 3.14159265;
    return env.sample(s, float2(u, v), level(lod)).rgb;
}
static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

fragment float4 carFragment(VOut in [[stage_in]],
                            constant Frame &frame [[buffer(1)]],
                            constant Material &mat [[buffer(2)]],
                            texture2d<float> env [[texture(0)]],
                            texture2d<float> map [[texture(1)]],
                            sampler envSampler [[sampler(0)]],
                            sampler mapSampler [[sampler(1)]],
                            bool frontFacing [[front_facing]]) {
    // 地面：接触阴影/光池，程序化径向渐变（照原 canvas 色标近似）
    if (mat.flags.z > 0.5) {
        float2 uv = in.uv;
        float3 col = float3(0.0);
        float alpha = 0.0;
        if (mat.flags.z < 1.5) {           // 阴影
            float2 c = (uv - 0.5) * 2.0;
            float d = length(c);
            alpha = 0.85 * smoothstep(1.0, 0.0, d)
                  + 0.42 * smoothstep(0.9, 0.0, d);
            alpha = min(alpha, 0.92) * mat.flags.w;
            col = float3(0.0);
        } else if (mat.flags.z < 2.5) {    // 前光池双光斑
            for (int i = 0; i < 2; i++) {
                float fy = i == 0 ? 0.33 : 0.67;
                float2 c = float2((uv.x - 0.52) / 1.3, uv.y - fy);
                float d = length(c) / 0.28;
                float fall = pow(saturate(1.0 - d), 1.8);
                col += float3(0.92, 0.95, 1.0) * fall;
                alpha = max(alpha, fall);
            }
            alpha *= mat.flags.w;
        } else {                            // 后光池双光斑
            for (int i = 0; i < 2; i++) {
                float fy = i == 0 ? 0.26 : 0.74;
                float2 c = float2((uv.x - 0.55) / 0.85, uv.y - fy);
                float d = length(c) / 0.32;
                float fall = pow(saturate(1.0 - d), 1.8);
                col += float3(1.0, 0.10, 0.08) * fall;
                alpha = max(alpha, fall);
            }
            alpha *= mat.flags.w;
        }
        float3 outc = toSRGB(acesFitted(col * frame.misc.x / 0.6));
        return float4(outc, saturate(alpha));
    }

    float3 N = normalize(in.normal);
    if (!frontFacing) N = -N;
    float3 V = normalize(frame.camPos.xyz - in.worldPos);
    float ndv = saturate(dot(N, V));

    float3 albedo = mat.baseColor.rgb;
    if (mat.flags.x > 0.5) {
        albedo *= map.sample(mapSampler, in.uv).rgb;
    }
    if (mat.flags.w > 1.5 && abs(in.worldPos.z) > 0.90) {
        // 原软件轮胎 onBeforeCompile 胎侧环纹（S5 世界坐标轮心）
        float cx = in.worldPos.x > 0.0 ? 1.51 : -1.437;
        float rr = length(in.worldPos.xy - float2(cx, 0.352));
        float ang = atan2(in.worldPos.y - 0.352, in.worldPos.x - cx);
        float k1 = smoothstep(0.003, 0.0, abs(rr - 0.261));
        float k2 = smoothstep(0.002, 0.0, abs(rr - 0.246));
        float k3 = smoothstep(0.002, 0.0, abs(rr - 0.228));
        float ticks = step(0.965, sin(ang * 90.0))
                    * step(0.229, rr) * step(rr, 0.245);
        float k = clamp(k1 * 0.30 + k2 * 0.22 + k3 * 0.15
                        + ticks * 0.10, 0.0, 1.0);
        albedo = mix(albedo, float3(0.255, 0.265, 0.285), k);
    }
    float metal = mat.params.x;
    float geoRough = saturate(max(length(dfdx(N)), length(dfdy(N))));
    float rough = saturate(max(mat.params.y, 0.045) + geoRough);
    float clearcoat = mat.params.z;
    float ccRough = saturate(max(mat.params.w, 0.045) + geoRough);
    float envInt = mat.params2.x;

    // 金属漆片法线扰动（flake normalMap repeat28 scale .035 近似）：
    // 原贴图经 mip 过滤后只是细微闪烁，逐像素随机倾斜会成雪花噪点，
    // 故频率与强度都压到细微量级，且只扰动车漆本体、不扰动清漆层
    float3 Ncc = N;
    if (mat.flags.y > 0.5) {
        float2 cell = floor(in.uv * 28.0 * 12.0);
        float2 jitter = float2(hash21(cell), hash21(cell + 17.0)) - 0.5;
        float3 up = abs(N.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0);
        float3 T = normalize(cross(up, N));
        float3 B = cross(N, T);
        N = normalize(N + (T * jitter.x + B * jitter.y) * 0.012);
        ndv = saturate(dot(N, V));
    }

    float refl = mat.params2.y > 0.0 ? mat.params2.y : 0.5;
    float3 F0Dielectric = float3(0.16 * refl * refl);
    float3 F0Metallic = albedo;
    // 虹彩薄膜近似（iridescence/IOR，厚度 140–480nm 随角度）
    float irid = mat.params2.z;
    if (irid > 0.001) {
        float ior = max(mat.params2.w, 1.01);
        float cosT = sqrt(max(0.0, 1.0 - (1.0 - ndv * ndv) / (ior * ior)));
        float thickness = mix(480.0, 140.0, ndv);
        float3 phase = 6.2831853 * 2.0 * ior * thickness * cosT
                     / float3(650.0, 550.0, 450.0);
        float3 film = 0.5 + 0.5 * cos(phase);
        F0Dielectric = mix(F0Dielectric, film * 0.9 + 0.1,
                           irid * 0.65);
        F0Metallic = mix(F0Metallic, film * 0.9 + 0.1, irid * 0.65);
    }
    float3 F0 = mix(F0Dielectric, F0Metallic, metal);
    float2 fab = envDFG(rough, ndv);
    float ess = max(fab.x + fab.y, 0.01);
    float3 multiComp = 1.0 + F0 * (1.0 / ess - 1.0);

    float3 color = mat.emissive.rgb * mat.emissive.w;

    // 直接光照 Three 物理口径：diffuseContribution 只乘一次
    // (1-metal)，漫反射再乘 (1-F_dielectric)，不再平方衰减
    float3 diffuse = albedo * (1.0 - metal);
    float3 hemi = mix(frame.hemiGround.rgb, frame.hemiSky.rgb,
                      0.5 + 0.5 * N.y) * frame.hemiSky.w;
    for (int i = 0; i < 2; i++) {
        float3 L = i == 0 ? frame.mainDir.xyz : frame.fillDir.xyz;
        float3 lc = i == 0 ? frame.mainColor.rgb * frame.mainColor.w
                           : frame.fillColor.rgb * frame.fillColor.w;
        float ndl = saturate(dot(N, L));
        if (ndl <= 0.0) continue;
        float3 H = normalize(L + V);
        float ndh = saturate(dot(N, H));
        float vdh = saturate(dot(V, H));
        float fres = pow(1.0 - vdh, 5.0);
        float3 F = F0 + (1.0 - F0) * fres;
        float3 Fd = F0Dielectric + (1.0 - F0Dielectric) * fres;
        float3 spec = ggxD(rough, ndh)
                    * ggxVisibility(rough, ndv, ndl) * F * multiComp;
        color += ((1.0 - Fd) * diffuse / 3.14159265 + spec)
               * lc * ndl;
        if (clearcoat > 0.001) {
            float ndhC = saturate(dot(Ncc, H));
            float ndvC = saturate(dot(Ncc, V));
            float Fc = 0.04 + 0.96 * fres;
            color += clearcoat * ggxD(ccRough, ndhC)
                   * ggxVisibility(ccRough, ndvC, ndl) * Fc
                   * lc * ndl;
        }
    }

    // 环境 IBL 照 Three PMREM 口径：lod = maxLod*r*(2-r)，
    // 反射向量按 pow4(r) 向法线混合，环境 BRDF 用 DFG 而非
    // 粗 Schlick，避免灯箱边缘成条纹、玻璃/轮毂整片发蓝
    float maxLod = 8.0;
    float3 irradiance = envSample(env, envSampler, N, maxLod)
                      * envInt;
    float3 singleD = float3(0.0), multiD = float3(0.0);
    float3 singleM = float3(0.0), multiM = float3(0.0);
    multiscattering(fab, F0Dielectric, singleD, multiD);
    multiscattering(fab, F0Metallic, singleM, multiM);
    float3 single = mix(singleD, singleM, metal);
    float3 multi = mix(multiD, multiM, metal);
    float3 totalDielectric = singleD + multiD;
    color += diffuse * (1.0 - totalDielectric)
           * (hemi / 3.14159265 + irradiance);
    float3 R = mix(reflect(-V, N), N, pow(rough, 4.0));
    float3 radiance = envSample(env, envSampler, R,
                                maxLod * rough * (2.0 - rough))
                    * envInt;
    color += radiance * single + multi * irradiance;
    if (clearcoat > 0.001) {
        float ndvC = saturate(dot(Ncc, V));
        float3 ccR = mix(reflect(-V, Ncc), Ncc, pow(ccRough, 4.0));
        float3 ccRad = envSample(env, envSampler, ccR,
                                 maxLod * ccRough * (2.0 - ccRough))
                     * envInt;
        float2 ccFab = envDFG(ccRough, ndvC);
        color += clearcoat * ccRad * (0.04 * ccFab.x + ccFab.y);
    }

    float3 outc = toSRGB(acesFitted(color * frame.misc.x / 0.6));
    return float4(outc, mat.baseColor.a);
}

// 涂鸦贴片（billboard 圆点/贴纸）
struct GIn {
    float3 center [[attribute(0)]];
    float3 normal [[attribute(1)]];
    float2 corner [[attribute(2)]];
    float4 color [[attribute(3)]];
    float radius [[attribute(4)]];
};
struct GOut {
    float4 clip [[position]];
    float2 corner;
    float4 color;
};
vertex GOut graffitiVertex(GIn in [[stage_in]],
                           constant Frame &frame [[buffer(1)]]) {
    float3 N = normalize(in.normal);
    float3 up = abs(N.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0);
    float3 T = normalize(cross(up, N));
    float3 B = cross(N, T);
    float3 world = in.center
        + (T * in.corner.x + B * in.corner.y) * in.radius;
    GOut out;
    out.clip = frame.viewProj * float4(world, 1.0);
    out.corner = in.corner;
    out.color = in.color;
    return out;
}
fragment float4 graffitiFragment(GOut in [[stage_in]],
                                 texture2d<float> map [[texture(1)]],
                                 sampler mapSampler [[sampler(1)]],
                                 constant Material &mat [[buffer(2)]]) {
    float4 c;
    if (mat.flags.x > 0.5) {
        c = map.sample(mapSampler, in.corner * 0.5 + 0.5);
    } else {
        float d = length(in.corner);
        if (d > 1.0) discard_fragment();
        c = float4(in.color.rgb, smoothstep(1.0, 0.85, d));
    }
    return float4(c.rgb, c.a); // 涂鸦色已是 sRGB 值，不再编码
}
"""

// MARK: - Uniform 结构（与 shader 对齐）

private struct FrameUniforms {
    var viewProj: simd_float4x4
    var camPos: SIMD4<Float>
    var mainDir: SIMD4<Float>
    var mainColor: SIMD4<Float>
    var fillDir: SIMD4<Float>
    var fillColor: SIMD4<Float>
    var hemiSky: SIMD4<Float>
    var hemiGround: SIMD4<Float>
    var misc: SIMD4<Float>
}

private struct MaterialUniforms {
    var baseColor: SIMD4<Float>
    var emissive: SIMD4<Float>
    var params: SIMD4<Float>
    var params2: SIMD4<Float>
    var flags: SIMD4<Float>
}

private func linearColor(_ hex: UInt32, alpha: Float = 1) -> SIMD4<Float> {
    func f(_ v: UInt32) -> Float {
        let c = Float(v) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return SIMD4(f((hex >> 16) & 0xFF), f((hex >> 8) & 0xFF),
                 f(hex & 0xFF), alpha)
}

private func material(_ hex: UInt32, rough: Float, metal: Float = 0,
                      alpha: Float = 1, clearCoat: Float = 0,
                      clearCoatRough: Float = 0, envInt: Float = 1,
                      reflectivity: Float = 0,
                      emissiveHex: UInt32 = 0, emissiveIntensity: Float = 0,
                      iridescence: Float = 0, iridIOR: Float = 1.3,
                      useMap: Bool = false, flake: Bool = false,
                      tireRings: Bool = false)
    -> MaterialUniforms {
    MaterialUniforms(
        baseColor: linearColor(hex, alpha: alpha),
        emissive: SIMD4(linearColor(emissiveHex).x,
                        linearColor(emissiveHex).y,
                        linearColor(emissiveHex).z, emissiveIntensity),
        params: SIMD4(metal, rough, clearCoat, clearCoatRough),
        params2: SIMD4(envInt, reflectivity, iridescence, iridIOR),
        flags: SIMD4(useMap ? 1 : 0, flake ? 1 : 0, 0,
                     tireRings ? 2 : 1))
}

// MARK: - 灯箱环境烘焙（原 PMREM 灯箱场景解析求交，浮点 equirect+mipmap）

private enum LightboxBake {
    static var cache: [Int: MTLTexture] = [:]

    static func texture(env: StudioLightEnv, device: MTLDevice) -> MTLTexture? {
        if let cached = cache[env.rawValue] { return cached }
        typealias Box = (w: Double, h: Double, c: (Double, Double, Double),
                         r: (Double, Double, Double), hex: UInt32, mul: Double)
        let pi = Double.pi
        let boxes: [Box]
        let bg: UInt32
        switch env {
        case .studio:
            bg = 0x0B0E16
            boxes = [
                (14, 1.8, (0, 8.2, 0), (pi / 2, 0, 0), 0xFFFFFF, 2.5),
                (12, 0.9, (0, 7.6, -4.8), (pi / 2.3, 0, 0), 0xE8F0FF, 2.0),
                (12, 0.9, (0, 7.6, 4.8), (pi / 1.75, 0, 0), 0xFFF3E2, 1.8),
                (14, 1.2, (-9, 3.2, 0), (0, pi / 2, 0), 0xD8E6FF, 1.9),
                (14, 1.2, (9, 3.2, 0), (0, -pi / 2, 0), 0xFFE9D6, 1.8),
                (10, 0.9, (0, 2.2, -9.8), (0, 0, 0), 0xFFFFFF, 1.6),
                (10, 0.9, (0, 2.2, 9.8), (0, pi, 0), 0xDBE4FF, 1.4),
            ]
        case .cyber:
            bg = 0x050611
            boxes = [
                (14, 1.1, (0, 8.2, 0), (pi / 2, 0, 0), 0xDCEAFF, 2.0),
                (14, 1.4, (-8.5, 2.8, 0), (0, pi / 2, 0), 0x00F1FF, 2.9),
                (14, 1.4, (8.5, 2.8, 0), (0, -pi / 2, 0), 0xFF2EA6, 2.7),
                (10, 1, (0, 2.5, -9.5), (0, 0, 0), 0x3B82FF, 2.4),
                (10, 1, (0, 2.5, 9.5), (0, pi, 0), 0xFF4D6D, 2.2),
            ]
        case .sunset:
            bg = 0x1A101B
            boxes = [
                (18, 4.5, (0, 8.5, 0), (pi / 2, 0, 0), 0x7288FF, 1.6),
                (18, 2.4, (-9, 2.6, -4), (0, pi / 3, 0), 0xFF9A3D, 3.2),
                (14, 1.8, (0, 2, -9.8), (0, 0, 0), 0xFFB46B, 2.8),
                (16, 1.8, (9, 2.8, 3), (0, -pi / 2.2, 0), 0x9B6BFF, 1.9),
            ]
        }
        func linear(_ hex: UInt32) -> (Double, Double, Double) {
            func f(_ v: UInt32) -> Double {
                let c = Double(v) / 255
                return c <= 0.04045 ? c / 12.92
                    : pow((c + 0.055) / 1.055, 2.4)
            }
            return (f((hex >> 16) & 0xFF), f((hex >> 8) & 0xFF),
                    f(hex & 0xFF))
        }
        func basis(_ r: (Double, Double, Double))
            -> ((Double, Double, Double), (Double, Double, Double),
                (Double, Double, Double)) {
            let (cx, sx) = (cos(r.0), sin(r.0))
            let (cy, sy) = (cos(r.1), sin(r.1))
            func rot(_ v: (Double, Double, Double))
                -> (Double, Double, Double) {
                let y1 = (v.0 * cy + v.2 * sy, v.1, -v.0 * sy + v.2 * cy)
                return (y1.0, y1.1 * cx - y1.2 * sx,
                        y1.1 * sx + y1.2 * cx)
            }
            return (rot((1, 0, 0)), rot((0, 1, 0)), rot((0, 0, 1)))
        }
        let prepared = boxes.map {
            (box: $0, basis: basis($0.r), color: linear($0.hex))
        }
        let bgLinear = linear(bg)
        let width = 512, height = 256
        var px = [Float16](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let lat = (0.5 - (Double(y) + 0.5) / Double(height)) * pi
            for x in 0..<width {
                let lon = ((Double(x) + 0.5) / Double(width) - 0.5)
                    * 2 * pi
                // 本坐标方向 → 原坐标方向 (x_orig=z, z_orig=-x)
                let dOurs = (cos(lat) * cos(lon), sin(lat),
                             cos(lat) * sin(lon))
                let d = (dOurs.2, dOurs.1, -dOurs.0)
                var bestT = Double.greatestFiniteMagnitude
                var color = bgLinear
                for item in prepared {
                    let (u, v, n) = item.basis
                    let denom = d.0 * n.0 + d.1 * n.1 + d.2 * n.2
                    if abs(denom) < 1e-9 { continue }
                    let c = item.box.c
                    let t = (c.0 * n.0 + c.1 * n.1 + c.2 * n.2) / denom
                    if t <= 0 || t >= bestT { continue }
                    let hit = (d.0 * t - c.0, d.1 * t - c.1,
                               d.2 * t - c.2)
                    let a = hit.0 * u.0 + hit.1 * u.1 + hit.2 * u.2
                    let b = hit.0 * v.0 + hit.1 * v.1 + hit.2 * v.2
                    if abs(a) <= item.box.w / 2
                        && abs(b) <= item.box.h / 2 {
                        bestT = t
                        color = (item.color.0 * item.box.mul,
                                 item.color.1 * item.box.mul,
                                 item.color.2 * item.box.mul)
                    }
                }
                let i = (y * width + x) * 4
                px[i] = Float16(color.0)
                px[i + 1] = Float16(color.1)
                px[i + 2] = Float16(color.2)
                px[i + 3] = 1
            }
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: width, height: height,
            mipmapped: true)
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else {
            return nil
        }
        px.withUnsafeBytes { buf in
            tex.replace(region: MTLRegionMake2D(0, 0, width, height),
                        mipmapLevel: 0, withBytes: buf.baseAddress!,
                        bytesPerRow: width * 8)
        }
        if let queue = device.makeCommandQueue(),
           let cmd = queue.makeCommandBuffer(),
           let blit = cmd.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: tex)
            blit.endEncoding()
            cmd.commit()
            cmd.waitUntilCompleted()
        }
        cache[env.rawValue] = tex
        return tex
    }
}

// MARK: - 材质表（16 类，照原软件材质重映射）

private struct ClassDraw {
    var material: MaterialUniforms
    var transparent: Bool
    var doubleSided: Bool
}

private let paintIridescence: [Float] =
    [0.12, 1.0, 0.45, 0, 0.08, 0.06, 0.06, 0.25, 0.18]
private let paintIridIOR: [Float] =
    [1.35, 1.62, 1.44, 1.30, 1.35, 1.30, 1.32, 1.50, 1.40]

private func classMaterials(cfg: CarSceneConfig, isT5: Bool,
                            sceneEnvInt: Float) -> [Int: ClassDraw] {
    let paint = studioPaints[min(max(cfg.paintIndex, 0), 8)]
    var metal = Float(paint.metal)
    var rough = Float(paint.rough)
    var clearCoat = Float(paint.clearCoat)
    var ccRough = Float(paint.clearCoatRough)
    var envInt: Float = 1.25
    var irid = paintIridescence[min(max(cfg.paintIndex, 0), 8)]
    var ior = paintIridIOR[min(max(cfg.paintIndex, 0), 8)]
    switch cfg.finishIndex {
    case 1:
        metal = max(metal, 0.55); rough = 0.09
        clearCoat = 1; ccRough = 0.03; envInt = 1.45
        irid = 0.12; ior = 1.38
    case 2:
        metal = 0.55; rough = 0.36
        clearCoat = 0.22; ccRough = 0.30; envInt = 0.75
        irid = 0.08; ior = 1.35
    case 3:
        metal = 0.96; rough = 0.07
        clearCoat = 1; ccRough = 0.02; envInt = 1.75
        irid = 0.22; ior = 1.42
    case 4:
        metal = 0.82; rough = 0.10
        clearCoat = 1; ccRough = 0.04; envInt = 1.30
        irid = 1.0; ior = 1.62
    case 5:
        metal = min(metal, 0.12); rough = 0.78
        clearCoat = 0; ccRough = 0.60; envInt = 0.28
        irid = 0
    default:
        break
    }
    let useWrap = cfg.wrapIndex != 0
    let paintMat = material(useWrap ? 0xFFFFFF : paint.hex,
                            rough: rough, metal: metal,
                            clearCoat: clearCoat,
                            clearCoatRough: ccRough,
                            envInt: envInt * sceneEnvInt,
                            iridescence: irid, iridIOR: ior,
                            useMap: useWrap, flake: true)
    let caliper = studioCalipers[min(max(cfg.caliperIndex, 0), 5)]
    let wheel = studioWheels[min(max(cfg.wheelIndex, 0), 3)]
    // 日行灯常亮开灯参数（与 v1.1.70 一致：原实机车灯关时仍亮，
    // 开关只切尾灯与光池）；尾灯照原 setLights
    let lightWhite = material(0xF5F9FF, rough: 0.12, metal: 0.1,
                              alpha: 0.75, clearCoat: 1,
                              clearCoatRough: 0.05,
                              envInt: sceneEnvInt,
                              emissiveHex: 0xEAF6FF,
                              emissiveIntensity: 3.8)
    let lightRed = cfg.lightsOn
        ? material(0xFF1408, rough: 0.15, envInt: sceneEnvInt,
                   emissiveHex: 0xFF0402, emissiveIntensity: 0.4)
        : material(0x4A0B0B, rough: 0.15, envInt: sceneEnvInt,
                   emissiveHex: 0xFF0402, emissiveIntensity: 0.05)
    let glass = material(0x0A0E14, rough: 0.035, metal: 0.02,
                         alpha: 0.672, clearCoat: 1,
                         clearCoatRough: 0.02,
                         envInt: 2.2 * sceneEnvInt, reflectivity: 0.9)
    let lampGlass = isT5
        ? material(0x353B44, rough: 0.05, metal: 0.15, alpha: 0.42,
                   clearCoat: 1, clearCoatRough: 0.03,
                   envInt: sceneEnvInt, reflectivity: 0.9)
        : material(0xDDE8F5, rough: 0.04, metal: 0.08, alpha: 0.24,
                   clearCoat: 1, clearCoatRough: 0.03,
                   envInt: sceneEnvInt, reflectivity: 0.95)
    let blackTrim = material(0x101216, rough: 0.58, metal: 0.18,
                             clearCoat: 0.25, clearCoatRough: 0.35,
                             envInt: 0.45 * sceneEnvInt)
    func opaque(_ m: MaterialUniforms, double: Bool = false) -> ClassDraw {
        ClassDraw(material: m, transparent: false, doubleSided: double)
    }
    func trans(_ m: MaterialUniforms) -> ClassDraw {
        ClassDraw(material: m, transparent: true, doubleSided: false)
    }
    return [
        0: opaque(paintMat, double: true),
        1: trans(glass),
        2: trans(lampGlass),
        3: trans(lightWhite),
        4: opaque(lightRed),
        // S5 卡钳解码数据绕序与法线不一致，双面防缺面（法线在
        // loadGeometry 单独恢复，见该处注释）
        5: opaque(material(caliper.hex, rough: 0.24, metal: 0.65,
                           clearCoat: 0.85, envInt: sceneEnvInt),
                  double: true),
        6: opaque(material(wheel.hex, rough: Float(wheel.rough),
                           metal: Float(wheel.metal),
                           envInt: sceneEnvInt)),
        7: opaque(isT5
            ? material(0x1B1D20, rough: 0.9, metal: 0.02,
                       envInt: sceneEnvInt)
            : material(0x121316, rough: 0.84, metal: 0.04,
                       envInt: sceneEnvInt, tireRings: true)),
        8: opaque(isT5
            ? material(0x45454A, rough: 0.6, metal: 0.2,
                       envInt: sceneEnvInt)
            : blackTrim),
        9: opaque(material(0x0B0D12, rough: 0.12, metal: 0.35,
                           clearCoat: 1, clearCoatRough: 0.04,
                           envInt: sceneEnvInt)),
        10: opaque(material(0xE6ECF5, rough: 0.1, metal: 0.98,
                            envInt: sceneEnvInt)),
        11: opaque(material(0x8B8B8B, rough: 0.547, metal: 0.077,
                            envInt: sceneEnvInt)),
        12: opaque(blackTrim),
        13: opaque(isT5
            ? material(0x4D535B, rough: 0.8, metal: 0.05,
                       clearCoatRough: 0.6,
                       envInt: 0.55 * sceneEnvInt)
            : blackTrim),
        14: opaque(material(0xD7DADC, rough: 0.32, metal: 0.95,
                            envInt: sceneEnvInt)),
        15: opaque(material(0xE1E1E5, rough: 0.696, metal: 0.601,
                            envInt: sceneEnvInt,
                            emissiveHex: 0x626262,
                            emissiveIntensity: 1)),
    ]
}

// MARK: - Metal 渲染器

fileprivate final class CarMetalRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private var opaquePipeline: MTLRenderPipelineState?
    private var transparentPipeline: MTLRenderPipelineState?
    private var groundPipeline: MTLRenderPipelineState?
    private var groundAddPipeline: MTLRenderPipelineState?
    private var graffitiPipeline: MTLRenderPipelineState?
    private var depthWriteState: MTLDepthStencilState?
    private var depthReadState: MTLDepthStencilState?
    private var envSampler: MTLSamplerState?
    private var mapSampler: MTLSamplerState?
    private var whiteTexture: MTLTexture?

    var vertexBuffer: MTLBuffer?
    var indexBuffers: [Int: (buffer: MTLBuffer, count: Int)] = [:]
    var groundBuffer: MTLBuffer?
    var graffitiBuffer: MTLBuffer?
    var graffitiCount = 0
    var stickerBuffers: [(buffer: MTLBuffer, count: Int,
                          texture: MTLTexture)] = []
    var envTexture: MTLTexture?
    var wrapTexture: MTLTexture?
    fileprivate var frame = FrameUniforms(
        viewProj: matrix_identity_float4x4, camPos: .zero,
        mainDir: .zero, mainColor: .zero, fillDir: .zero,
        fillColor: .zero, hemiSky: .zero, hemiGround: .zero,
        misc: SIMD4(0.98, 0, 0, 0))
    fileprivate var materials: [Int: ClassDraw] = [:]
    var shadowOpacity: Float = 0.82
    var poolFrontOpacity: Float = 0
    var poolRearOpacity: Float = 0
    var poolsVisible = true
    var groundVisible = true
    var chargeDot: SIMD3<Float>?
    var clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    var onResize: (() -> Void)?
    private var lastDrawableSize = CGSize.zero

    init?(device: MTLDevice) {
        self.device = device
        guard let queue = device.makeCommandQueue() else { return nil }
        self.queue = queue
        super.init()
        buildPipelines()
    }

    private func buildPipelines() {
        guard let library = try? device.makeLibrary(
            source: carShaderSource, options: nil) else { return }
        let vertexDesc = MTLVertexDescriptor()
        vertexDesc.attributes[0].format = .float3
        vertexDesc.attributes[0].offset = 0
        vertexDesc.attributes[0].bufferIndex = 0
        vertexDesc.attributes[1].format = .float3
        vertexDesc.attributes[1].offset = 12
        vertexDesc.attributes[1].bufferIndex = 0
        vertexDesc.attributes[2].format = .float2
        vertexDesc.attributes[2].offset = 24
        vertexDesc.attributes[2].bufferIndex = 0
        vertexDesc.layouts[0].stride = 32

        func pipeline(fragment: String, vertex: String = "carVertex",
                      vertexDescriptor: MTLVertexDescriptor? = nil,
                      blend: Bool, additive: Bool = false)
            -> MTLRenderPipelineState? {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: vertex)
            desc.fragmentFunction = library.makeFunction(name: fragment)
            desc.vertexDescriptor = vertexDescriptor ?? vertexDesc
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            desc.depthAttachmentPixelFormat = .depth32Float
            desc.rasterSampleCount = 4
            if blend {
                let att = desc.colorAttachments[0]!
                att.isBlendingEnabled = true
                att.rgbBlendOperation = .add
                att.alphaBlendOperation = .add
                att.sourceRGBBlendFactor = .sourceAlpha
                att.sourceAlphaBlendFactor = .one
                att.destinationRGBBlendFactor = additive
                    ? .one : .oneMinusSourceAlpha
                att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: desc)
        }
        opaquePipeline = pipeline(fragment: "carFragment", blend: false)
        transparentPipeline = pipeline(fragment: "carFragment",
                                       blend: true)
        groundPipeline = pipeline(fragment: "carFragment", blend: true)
        groundAddPipeline = pipeline(fragment: "carFragment",
                                     blend: true, additive: true)
        let gDesc = MTLVertexDescriptor()
        let formats: [MTLVertexFormat] =
            [.float3, .float3, .float2, .float4, .float]
        let offsets = [0, 12, 24, 32, 48]
        for i in 0..<5 {
            gDesc.attributes[i].format = formats[i]
            gDesc.attributes[i].offset = offsets[i]
            gDesc.attributes[i].bufferIndex = 0
        }
        gDesc.layouts[0].stride = 52
        graffitiPipeline = pipeline(fragment: "graffitiFragment",
                                    vertex: "graffitiVertex",
                                    vertexDescriptor: gDesc, blend: true)

        let writeDesc = MTLDepthStencilDescriptor()
        writeDesc.depthCompareFunction = .less
        writeDesc.isDepthWriteEnabled = true
        depthWriteState = device.makeDepthStencilState(
            descriptor: writeDesc)
        let readDesc = MTLDepthStencilDescriptor()
        readDesc.depthCompareFunction = .lessEqual
        readDesc.isDepthWriteEnabled = false
        depthReadState = device.makeDepthStencilState(
            descriptor: readDesc)

        let envDesc = MTLSamplerDescriptor()
        envDesc.minFilter = .linear
        envDesc.magFilter = .linear
        envDesc.mipFilter = .linear
        envDesc.sAddressMode = .repeat
        envDesc.tAddressMode = .clampToEdge
        envSampler = device.makeSamplerState(descriptor: envDesc)
        let mapDesc = MTLSamplerDescriptor()
        mapDesc.minFilter = .linear
        mapDesc.magFilter = .linear
        mapDesc.mipFilter = .linear
        mapDesc.sAddressMode = .repeat
        mapDesc.tAddressMode = .repeat
        mapSampler = device.makeSamplerState(descriptor: mapDesc)

        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1,
            mipmapped: false)
        texDesc.usage = [.shaderRead]
        whiteTexture = device.makeTexture(descriptor: texDesc)
        var white: [UInt8] = [255, 255, 255, 255]
        whiteTexture?.replace(
            region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0,
            withBytes: &white, bytesPerRow: 4)
        buildGroundBuffer()
    }

    private func buildGroundBuffer() {
        // 三块地面：阴影 6.6×3.9、光池前 9.6×6@x5.55、后 2.9×4.4@x-2.95
        // 顶点格式同车身（pos/normal/uv），每块 6 顶点
        var verts: [Float] = []
        func quad(cx: Float, y: Float, w: Float, d: Float) {
            let corners: [(Float, Float, Float, Float)] = [
                (cx - w / 2, -d / 2, 0, 0), (cx + w / 2, -d / 2, 1, 0),
                (cx + w / 2, d / 2, 1, 1), (cx - w / 2, -d / 2, 0, 0),
                (cx + w / 2, d / 2, 1, 1), (cx - w / 2, d / 2, 0, 1),
            ]
            for c in corners {
                verts += [c.0, y, c.1, 0, 1, 0, c.2, c.3]
            }
        }
        quad(cx: 0, y: 0.004, w: 6.6, d: 3.9)
        quad(cx: 5.55, y: 0.012, w: 9.6, d: 6)
        quad(cx: -2.95, y: 0.012, w: 2.9, d: 4.4)
        groundBuffer = verts.withUnsafeBytes {
            device.makeBuffer(bytes: $0.baseAddress!,
                              length: $0.count,
                              options: .storageModeShared)
        }
    }

    func loadGeometry(_ decoded: CarModelData.Decoded, isT5: Bool) {
        var normals = decoded.normals
        if !isT5 {
            // S5 全局法线 y/z 翻转误伤卡钳：其原始法线与绕序一致
            // （均值 +0.99），翻后 -0.21。只恢复卡钳专属顶点的
            // 法线（本坐标系等价于翻 x/y），共享顶点不动。
            var caliperVerts = Set<UInt32>()
            var otherVerts = Set<UInt32>()
            for (cls, indices) in decoded.indicesByClass {
                if cls == 5 {
                    caliperVerts.formUnion(indices)
                } else {
                    otherVerts.formUnion(indices)
                }
            }
            for v in caliperVerts.subtracting(otherVerts) {
                normals[Int(v) * 3] *= -1
                normals[Int(v) * 3 + 1] *= -1
            }
        }
        var verts = [Float](repeating: 0,
                            count: decoded.vertexCount * 8)
        for i in 0..<decoded.vertexCount {
            verts[i * 8] = decoded.positions[i * 3]
            verts[i * 8 + 1] = decoded.positions[i * 3 + 1]
            verts[i * 8 + 2] = decoded.positions[i * 3 + 2]
            verts[i * 8 + 3] = normals[i * 3]
            verts[i * 8 + 4] = normals[i * 3 + 1]
            verts[i * 8 + 5] = normals[i * 3 + 2]
            verts[i * 8 + 6] = decoded.uvs[i * 2]
            verts[i * 8 + 7] = decoded.uvs[i * 2 + 1]
        }
        vertexBuffer = verts.withUnsafeBytes {
            device.makeBuffer(bytes: $0.baseAddress!,
                              length: $0.count,
                              options: .storageModeShared)
        }
        indexBuffers = [:]
        for (cls, indices) in decoded.indicesByClass
        where !indices.isEmpty {
            if let buf = indices.withUnsafeBytes({
                device.makeBuffer(bytes: $0.baseAddress!,
                                  length: $0.count,
                                  options: .storageModeShared)
            }) {
                indexBuffers[cls] = (buf, indices.count)
            }
        }
    }

    func setWrapImage(_ image: UIImage?) {
        guard let image, let cg = image.cgImage else {
            wrapTexture = nil
            return
        }
        let loader = MTKTextureLoader(device: device)
        wrapTexture = try? loader.newTexture(
            cgImage: cg,
            options: [.SRGB: true, .generateMipmaps: true,
                      .textureUsage: NSNumber(
                        value: MTLTextureUsage.shaderRead.rawValue)])
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        if view.drawableSize != lastDrawableSize {
            lastDrawableSize = view.drawableSize
            onResize?()
        }
        guard let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor else { return }
        pass.colorAttachments[0].clearColor = clearColor
        pass.colorAttachments[0].loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.loadAction = .clear
        guard let cmd = queue.makeCommandBuffer(),
              let encoder = cmd.makeRenderCommandEncoder(
                descriptor: pass) else { return }
        encode(encoder)
        encoder.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    /// 离屏渲染一帧（存图黑白双底），返回 UIImage
    func renderOffscreen(width: Int, height: Int,
                         clear: MTLClearColor) -> UIImage? {
        let colorDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height,
            mipmapped: false)
        colorDesc.textureType = .type2DMultisample
        colorDesc.sampleCount = 4
        colorDesc.usage = [.renderTarget]
        colorDesc.storageMode = .private
        let resolveDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height,
            mipmapped: false)
        resolveDesc.usage = [.renderTarget, .shaderRead]
        resolveDesc.storageMode = .shared
        let depthDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .depth32Float, width: width, height: height,
            mipmapped: false)
        depthDesc.textureType = .type2DMultisample
        depthDesc.sampleCount = 4
        depthDesc.usage = [.renderTarget]
        depthDesc.storageMode = .private
        guard let colorTex = device.makeTexture(descriptor: colorDesc),
              let resolveTex = device.makeTexture(
                descriptor: resolveDesc),
              let depthTex = device.makeTexture(descriptor: depthDesc)
        else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = colorTex
        pass.colorAttachments[0].resolveTexture = resolveTex
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = clear
        pass.depthAttachment.texture = depthTex
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        guard let cmd = queue.makeCommandBuffer(),
              let encoder = cmd.makeRenderCommandEncoder(
                descriptor: pass) else { return nil }
        encode(encoder)
        encoder.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        resolveTex.getBytes(&bytes, bytesPerRow: width * 4,
                            from: MTLRegionMake2D(0, 0, width, height),
                            mipmapLevel: 0)
        // BGRA -> RGBA
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes.swapAt(i, i + 2)
        }
        guard let ctx = CGContext(
            data: &bytes, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = ctx.makeImage() else { return nil }
        return UIImage(cgImage: cg)
    }

    private func encode(_ encoder: MTLRenderCommandEncoder) {
        guard let vertexBuffer, let opaquePipeline,
              let transparentPipeline, let groundPipeline,
              let groundAddPipeline else { return }
        var frameCopy = frame
        encoder.setVertexBytes(&frameCopy,
                               length: MemoryLayout<FrameUniforms>.stride,
                               index: 1)
        encoder.setFragmentBytes(&frameCopy,
                                 length: MemoryLayout<FrameUniforms>.stride,
                                 index: 1)
        encoder.setFragmentTexture(envTexture ?? whiteTexture, index: 0)
        encoder.setFragmentTexture(wrapTexture ?? whiteTexture, index: 1)
        encoder.setFragmentSamplerState(envSampler, index: 0)
        encoder.setFragmentSamplerState(mapSampler, index: 1)
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        // Metal 帧缓冲 y 向下：模型逆时针绕序（NDC y 向上）在帧缓冲
        // 里是顺时针。默认 counterClockwise 会把正面当背面剔掉，
        // 轮辐/玻璃/黑件只剩内表面，显破碎稀疏。
        encoder.setFrontFacingWinding(.clockwise)

        func drawClass(_ cls: Int, pipeline: MTLRenderPipelineState) {
            guard let draw = materials[cls],
                  let idx = indexBuffers[cls] else { return }
            var mat = draw.material
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(
                &mat, length: MemoryLayout<MaterialUniforms>.stride,
                index: 2)
            encoder.setCullMode(draw.doubleSided ? .none : .back)
            encoder.drawIndexedPrimitives(
                type: .triangle, indexCount: idx.count,
                indexType: .uint32, indexBuffer: idx.buffer,
                indexBufferOffset: 0)
        }

        // 不透明类
        encoder.setDepthStencilState(depthWriteState)
        for cls in CarModelData.elementOrder
        where materials[cls]?.transparent == false {
            drawClass(cls, pipeline: opaquePipeline)
        }
        // 地面阴影+光池
        if groundVisible, let groundBuffer {
            encoder.setVertexBuffer(groundBuffer, offset: 0, index: 0)
            encoder.setDepthStencilState(depthReadState)
            encoder.setCullMode(.none)
            func groundQuad(_ index: Int, mode: Float, opacity: Float,
                            pipeline: MTLRenderPipelineState) {
                var mat = MaterialUniforms(
                    baseColor: .zero, emissive: .zero, params: .zero,
                    params2: .zero,
                    flags: SIMD4(0, 0, mode, opacity))
                encoder.setRenderPipelineState(pipeline)
                encoder.setFragmentBytes(
                    &mat,
                    length: MemoryLayout<MaterialUniforms>.stride,
                    index: 2)
                encoder.drawPrimitives(type: .triangle,
                                       vertexStart: index * 6,
                                       vertexCount: 6)
            }
            groundQuad(0, mode: 1, opacity: shadowOpacity,
                       pipeline: groundPipeline)
            if poolsVisible {
                groundQuad(1, mode: 2, opacity: poolFrontOpacity,
                           pipeline: groundAddPipeline)
                groundQuad(2, mode: 3, opacity: poolRearOpacity,
                           pipeline: groundAddPipeline)
            }
            encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        }
        // 半透明类（光导/灯罩/玻璃，elementOrder 已排在最后）
        encoder.setDepthStencilState(depthReadState)
        for cls in CarModelData.elementOrder
        where materials[cls]?.transparent == true {
            drawClass(cls, pipeline: transparentPipeline)
        }
        // 涂鸦
        if let graffitiPipeline {
            encoder.setRenderPipelineState(graffitiPipeline)
            encoder.setCullMode(.none)
            if let graffitiBuffer, graffitiCount > 0 {
                var mat = MaterialUniforms(
                    baseColor: .zero, emissive: .zero, params: .zero,
                    params2: .zero, flags: .zero)
                encoder.setFragmentBytes(
                    &mat,
                    length: MemoryLayout<MaterialUniforms>.stride,
                    index: 2)
                encoder.setVertexBuffer(graffitiBuffer, offset: 0,
                                        index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0,
                                       vertexCount: graffitiCount)
            }
            for sticker in stickerBuffers {
                var mat = MaterialUniforms(
                    baseColor: .zero, emissive: .zero, params: .zero,
                    params2: .zero, flags: SIMD4(1, 0, 0, 1))
                encoder.setFragmentBytes(
                    &mat,
                    length: MemoryLayout<MaterialUniforms>.stride,
                    index: 2)
                encoder.setFragmentTexture(sticker.texture, index: 1)
                encoder.setVertexBuffer(sticker.buffer, offset: 0,
                                        index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0,
                                       vertexCount: sticker.count)
            }
        }
        // 充电口小灯（billboard 圆点，复用涂鸦管线）
        if let chargeDot, let graffitiPipeline {
            var verts: [Float] = []
            for corner in [(-1, -1), (1, -1), (1, 1),
                           (-1, -1), (1, 1), (-1, 1)] {
                verts += [chargeDot.x, chargeDot.y, chargeDot.z,
                          0, 0, 1, Float(corner.0), Float(corner.1),
                          0.18, 0.75, 0.56, 1, 0.035]
            }
            if let buf = verts.withUnsafeBytes({
                device.makeBuffer(bytes: $0.baseAddress!,
                                  length: $0.count,
                                  options: .storageModeShared)
            }) {
                var mat = MaterialUniforms(
                    baseColor: .zero, emissive: .zero, params: .zero,
                    params2: .zero, flags: .zero)
                encoder.setRenderPipelineState(graffitiPipeline)
                encoder.setFragmentBytes(
                    &mat,
                    length: MemoryLayout<MaterialUniforms>.stride,
                    index: 2)
                encoder.setVertexBuffer(buf, offset: 0, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0,
                                       vertexCount: 6)
            }
        }
    }
}

// MARK: - 视图与协调器（接口与 SceneKit 版一致，页面层不动）

struct CarSceneView: UIViewRepresentable {
    var config: CarSceneConfig
    var onPartTap: (String, CGPoint) -> Void
    var onWindowSwipe: (Bool, CGPoint) -> Void
    var onGraffitiSaved: () -> Void
    var onCustomImageSaved: (Bool) -> Void = { _ in }

    func makeCoordinator() -> CarSceneCoordinator {
        CarSceneCache.obtain().coordinator
    }

    func makeUIView(context: Context) -> MTKView {
        let cached = CarSceneCache.obtain()
        cached.coordinator.attach(view: cached.view,
                                  clearToken: config.clearToken,
                                  saveToken: config.saveToken)
        cached.coordinator.apply(config, callbacks: callbacks)
        return cached.view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.apply(config, callbacks: callbacks)
    }

    static func dismantleUIView(_ uiView: MTKView,
                                coordinator: CarSceneCoordinator) {
        coordinator.detach(view: uiView)
    }

    private var callbacks: CarSceneCoordinator.Callbacks {
        CarSceneCoordinator.Callbacks(
            onPartTap: onPartTap, onWindowSwipe: onWindowSwipe,
            onGraffitiSaved: onGraffitiSaved,
            onCustomImageSaved: onCustomImageSaved)
    }
}

enum CarSceneCache {
    private static var cachedView: MTKView?
    private static var cachedCoordinator: CarSceneCoordinator?

    static func obtain() -> (view: MTKView,
                             coordinator: CarSceneCoordinator) {
        if let v = cachedView, let c = cachedCoordinator {
            v.removeFromSuperview()
            return (v, c)
        }
        let device = MTLCreateSystemDefaultDevice()
        let v = MTKView(frame: .zero, device: device)
        v.colorPixelFormat = .bgra8Unorm
        v.depthStencilPixelFormat = .depth32Float
        v.sampleCount = 4
        v.preferredFramesPerSecond = 60
        v.isOpaque = false
        v.layer.isOpaque = false
        v.backgroundColor = .clear
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0,
                                     alpha: 0)
        let c = CarSceneCoordinator(device: device)
        if let renderer = c.renderer {
            v.delegate = renderer
        }
        cachedView = v
        cachedCoordinator = c
        return (v, c)
    }

    static func prewarm() {
        guard cachedView == nil else { return }
        let d = UserDefaults.standard
        let cached = obtain()
        cached.view.frame = UIScreen.main.bounds
        cached.coordinator.attach(view: cached.view,
                                  clearToken: 0, saveToken: 0)
        let config = CarSceneConfig(
            paintIndex: d.object(forKey: "car3d.paint.v4") as? Int ?? 4,
            finishIndex: d.object(forKey: "car3d.finish.v1") as? Int ?? 5,
            caliperIndex: d.object(forKey: "car3d.caliper.v2") as? Int ?? 0,
            wheelIndex: d.object(forKey: "car3d.wheel.v2") as? Int ?? 1,
            lightEnvIndex: d.object(forKey: "car3d.lightEnv.v2") as? Int ?? 0,
            lightsOn: d.object(forKey: "car3d.lights.v1") as? Bool ?? true,
            bgMode: d.object(forKey: "car3d.bgMode.v1") as? Int ?? 0,
            wrapIndex: d.object(forKey: "car3d.wrap.v1") as? Int ?? 0,
            photoVersion: 0, mode: .viewControl, brushIndex: 0,
            brushSize: 8, sticker: nil, locked: true, charging: false,
            clearToken: 0, saveToken: 0)
        // 几何解码放后台，不卡主页；解码完回主线程组装+预渲染一帧
        cached.coordinator.preloadGeometry(isT5: Prefs.isT5) {
            cached.coordinator.apply(config, callbacks: .none)
            _ = cached.coordinator.renderer?.renderOffscreen(
                width: 64, height: 64,
                clear: MTLClearColor(red: 0, green: 0, blue: 0,
                                     alpha: 0))
            cached.coordinator.detach(view: cached.view)
        }
    }
}

final class CarSceneCoordinator: NSObject, UIGestureRecognizerDelegate {
    struct Callbacks {
        var onPartTap: (String, CGPoint) -> Void
        var onWindowSwipe: (Bool, CGPoint) -> Void
        var onGraffitiSaved: () -> Void
        var onCustomImageSaved: (Bool) -> Void
        static let none = Callbacks(onPartTap: { _, _ in },
                                    onWindowSwipe: { _, _ in },
                                    onGraffitiSaved: {},
                                    onCustomImageSaved: { _ in })
    }

    private weak var view: MTKView?
    fileprivate let renderer: CarMetalRenderer?
    private var decodedCache: [Bool: CarModelData.Decoded] = [:]
    private var currentIsT5: Bool?
    private var config: CarSceneConfig?
    private var callbacks = Callbacks.none
    private var lastClearToken = 0
    private var lastSaveToken = 0
    private var lastPhotoVersion = -1
    private var lastWrapIndex = -1
    private var lastLightEnv = -1
    private var graffiti: [GraffitiPoint3D] = []
    private var lastGraffitiPos: SIMD3<Float>?
    private var rayGrid: [Int: [Int32]] = [:]
    private var allIndices: [UInt32] = []

    private var yaw: Float = 0.52
    private var pitch: Float = 0.24
    private var distance: Float = 11.0
    private var yawVel: Float = 0
    private var displayLink: CADisplayLink?
    private var panStartYaw: Float = 0
    private var panStartPitch: Float = 0
    private var panStartPoint: CGPoint = .zero
    private var windowSwipeFired = false
    private var pinchStartDistance: Float = 11

    init(device: MTLDevice?) {
        renderer = device.flatMap { CarMetalRenderer(device: $0) }
        super.init()
        loadGraffiti()
    }

    func attach(view: MTKView, clearToken: Int, saveToken: Int) {
        self.view = view
        lastClearToken = clearToken
        lastSaveToken = saveToken
        view.isUserInteractionEnabled = true
        view.isPaused = false
        if !(view.gestureRecognizers ?? [])
            .contains(where: { $0.name == "wcar.pan" }) {
            let pan = UIPanGestureRecognizer(
                target: self, action: #selector(handlePan))
            pan.name = "wcar.pan"
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            view.addGestureRecognizer(pan)
            let pinch = UIPinchGestureRecognizer(
                target: self, action: #selector(handlePinch))
            pinch.name = "wcar.pinch"
            pinch.delegate = self
            view.addGestureRecognizer(pinch)
            let tap = UITapGestureRecognizer(
                target: self, action: #selector(handleTap))
            tap.name = "wcar.tap"
            let doubleTap = UITapGestureRecognizer(
                target: self, action: #selector(handleDoubleTap))
            doubleTap.name = "wcar.doubleTap"
            doubleTap.numberOfTapsRequired = 2
            tap.require(toFail: doubleTap)
            view.addGestureRecognizer(tap)
            view.addGestureRecognizer(doubleTap)
        }
        renderer?.onResize = { [weak self] in self?.updateCamera() }
        startInertia()
        updateCamera()
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer)
        -> Bool {
        let names: Set<String?> = ["wcar.pan", "wcar.pinch"]
        return names.contains(gestureRecognizer.name)
            && names.contains(other.name)
    }

    func detach(view: MTKView) {
        yawVel = 0
        displayLink?.invalidate()
        displayLink = nil
        view.isPaused = true
    }

    // MARK: 配置套用

    func apply(_ cfg: CarSceneConfig, callbacks: Callbacks) {
        config = cfg
        self.callbacks = callbacks
        guard let renderer else { return }
        let isT5 = Prefs.isT5
        if currentIsT5 != isT5 {
            buildCar(isT5: isT5)
        }
        let env = StudioLightEnv(rawValue: cfg.lightEnvIndex) ?? .studio
        let sceneEnvInt: Float
        let mainHex: UInt32, mainI: Float, fillHex: UInt32, fillI: Float
        switch env {
        case .studio:
            mainHex = 0xFFFFFF; mainI = 2.0
            fillHex = 0x98CEFF; fillI = 1.2; sceneEnvInt = 1.15
        case .sunset:
            mainHex = 0xFFB46B; mainI = 2.3
            fillHex = 0x88A8FF; fillI = 1.1; sceneEnvInt = 1.15
        case .cyber:
            mainHex = 0xB8E6FF; mainI = 1.7
            fillHex = 0xFF33AA; fillI = 1.6; sceneEnvInt = 1.25
        }
        renderer.materials = classMaterials(cfg: cfg, isT5: isT5,
                                            sceneEnvInt: sceneEnvInt)
        // 主光原 (-5.5,8.5,-5) → 本坐标 (5,8.5,-5.5)；
        // 补光原 (6,4.5,6) → (-6,4.5,6)；半球 #dce8ff/#161a24×.85
        renderer.frame.mainDir = SIMD4(
            simd_normalize(SIMD3<Float>(5, 8.5, -5.5)), 0)
        renderer.frame.mainColor = SIMD4(
            linearColor(mainHex).x, linearColor(mainHex).y,
            linearColor(mainHex).z, mainI)
        renderer.frame.fillDir = SIMD4(
            simd_normalize(SIMD3<Float>(-6, 4.5, 6)), 0)
        renderer.frame.fillColor = SIMD4(
            linearColor(fillHex).x, linearColor(fillHex).y,
            linearColor(fillHex).z, fillI)
        renderer.frame.hemiSky = SIMD4(
            linearColor(0xDCE8FF).x, linearColor(0xDCE8FF).y,
            linearColor(0xDCE8FF).z, 0.85)
        renderer.frame.hemiGround = linearColor(0x161A24)
        if cfg.lightEnvIndex != lastLightEnv {
            lastLightEnv = cfg.lightEnvIndex
            renderer.envTexture = LightboxBake.texture(
                env: env, device: renderer.device)
        }
        if cfg.wrapIndex != lastWrapIndex
            || cfg.photoVersion != lastPhotoVersion {
            lastWrapIndex = cfg.wrapIndex
            lastPhotoVersion = cfg.photoVersion
            switch cfg.wrapIndex {
            case 1...6:
                renderer.setWrapImage(WrapPattern.image(id: cfg.wrapIndex))
            case WrapPattern.photoId:
                renderer.setWrapImage(PhotoWrapStore.load())
            default:
                renderer.setWrapImage(nil)
            }
        }
        let factor = Float(poolFactor(hour: bgHour(mode: cfg.bgMode)))
        renderer.poolsVisible = cfg.lightsOn
        renderer.poolFrontOpacity = min(1, 0.34 + 0.85 * factor)
        renderer.poolRearOpacity = 0.1 + 0.34 * factor
        renderer.chargeDot = cfg.charging
            ? SIMD3<Float>(-1.55, 0.95, 0.93) : nil
        if cfg.clearToken != lastClearToken {
            lastClearToken = cfg.clearToken
            graffiti = []
            rebuildGraffitiBuffers()
            saveGraffiti()
        }
        if cfg.saveToken != lastSaveToken {
            lastSaveToken = cfg.saveToken
            saveCustomCarImage()
        }
        updateCamera()
    }

    func preloadGeometry(isT5: Bool, completion: @escaping () -> Void) {
        if decodedCache[isT5] != nil { completion(); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let decoded = CarModelData.decode(isT5: isT5)
            DispatchQueue.main.async { [weak self] in
                if let decoded, self?.decodedCache[isT5] == nil {
                    self?.decodedCache[isT5] = decoded
                }
                completion()
            }
        }
    }

    private func buildCar(isT5: Bool) {
        currentIsT5 = isT5
        lastWrapIndex = -1
        lastPhotoVersion = -1
        let decoded: CarModelData.Decoded?
        if let cached = decodedCache[isT5] {
            decoded = cached
        } else {
            decoded = CarModelData.decode(isT5: isT5)
            if let decoded { decodedCache[isT5] = decoded }
        }
        guard let decoded else { return }
        renderer?.loadGeometry(decoded, isT5: isT5)
        buildRayGrid(decoded)
        rebuildGraffitiBuffers()
    }

    // MARK: 相机与手势

    private func cameraPosition() -> SIMD3<Float> {
        let target = SIMD3<Float>(0, 0.62, 0)
        let cp = cos(pitch)
        return SIMD3(target.x + distance * cp * sin(yaw),
                     target.y + distance * sin(pitch),
                     target.z + distance * cp * cos(yaw))
    }

    private func updateCamera() {
        guard let renderer else { return }
        let target = SIMD3<Float>(0, 0.62, 0)
        let eye = cameraPosition()
        let aspect: Float
        if let view, view.bounds.height > 0 {
            aspect = Float(view.bounds.width / view.bounds.height)
        } else {
            aspect = 0.5
        }
        let viewM = lookAt(eye: eye, target: target,
                           up: SIMD3<Float>(0, 1, 0))
        let proj = perspective(fovY: 50 * .pi / 180, aspect: aspect,
                               near: 0.1, far: 120)
        renderer.frame.viewProj = proj * viewM
        renderer.frame.camPos = SIMD4(eye, 1)
    }

    private func lookAt(eye: SIMD3<Float>, target: SIMD3<Float>,
                        up: SIMD3<Float>) -> simd_float4x4 {
        let f = simd_normalize(target - eye)
        let s = simd_normalize(simd_cross(f, up))
        let u = simd_cross(s, f)
        return simd_float4x4(columns: (
            SIMD4(s.x, u.x, -f.x, 0),
            SIMD4(s.y, u.y, -f.y, 0),
            SIMD4(s.z, u.z, -f.z, 0),
            SIMD4(-simd_dot(s, eye), -simd_dot(u, eye),
                  simd_dot(f, eye), 1)))
    }

    private func perspective(fovY: Float, aspect: Float,
                             near: Float, far: Float) -> simd_float4x4 {
        let ys = 1 / tan(fovY * 0.5)
        let xs = ys / aspect
        let zs = far / (near - far)
        return simd_float4x4(columns: (
            SIMD4(xs, 0, 0, 0),
            SIMD4(0, ys, 0, 0),
            SIMD4(0, 0, zs, -1),
            SIMD4(0, 0, zs * near, 0)))
    }

    private func startInertia() {
        displayLink?.invalidate()
        let link = CADisplayLink(target: self,
                                 selector: #selector(inertiaTick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func inertiaTick() {
        guard abs(yawVel) > 0.0004 else { return }
        yaw += yawVel
        yawVel *= 0.94
        updateCamera()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let view, let config else { return }
        let point = gesture.location(in: view)
        switch gesture.state {
        case .began:
            panStartYaw = yaw
            panStartPitch = pitch
            panStartPoint = point
            windowSwipeFired = false
            yawVel = 0
            lastGraffitiPos = nil
            if config.mode == .draw { drawGraffiti(at: point) }
        case .changed:
            let dx = Float(point.x - panStartPoint.x)
            let dy = Float(point.y - panStartPoint.y)
            if config.mode == .draw {
                drawGraffiti(at: point)
                return
            }
            if !windowSwipeFired, abs(dy) > 46,
               abs(dy) > abs(dx) * 1.6,
               partAt(panStartPoint) == "window" {
                windowSwipeFired = true
                callbacks.onWindowSwipe(dy > 0, panStartPoint)
                return
            }
            yaw = panStartYaw - dx * 0.008
            pitch = min(0.85, max(0.05, panStartPitch + dy * 0.005))
            let vel = gesture.velocity(in: view)
            yawVel = Float(-vel.x) * 0.008 / 60
            updateCamera()
        case .ended, .cancelled:
            if config.mode == .draw {
                saveGraffiti()
                callbacks.onGraffitiSaved()
            }
        default:
            break
        }
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            pinchStartDistance = distance
        case .changed:
            distance = min(16, max(2.6,
                                   pinchStartDistance
                                       / Float(gesture.scale)))
            updateCamera()
        default:
            break
        }
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let view, config?.mode == .viewControl else { return }
        let point = gesture.location(in: view)
        if let part = partAt(point) {
            callbacks.onPartTap(part, point)
        }
    }

    @objc private func handleDoubleTap() {
        yaw = 0.52
        pitch = 0.24
        distance = 11.0
        yawVel = 0
        updateCamera()
    }

    // MARK: 射线命中（部位盒 + 车身网格加速）

    private func ray(at point: CGPoint)
        -> (origin: SIMD3<Float>, dir: SIMD3<Float>)? {
        guard let view, view.bounds.width > 0 else { return nil }
        let ndcX = Float(point.x / view.bounds.width) * 2 - 1
        let ndcY = 1 - Float(point.y / view.bounds.height) * 2
        let aspect = Float(view.bounds.width / view.bounds.height)
        let tanHalf = tan(Float(25) * .pi / 180)
        let eye = cameraPosition()
        let target = SIMD3<Float>(0, 0.62, 0)
        let f = simd_normalize(target - eye)
        let s = simd_normalize(simd_cross(f, SIMD3<Float>(0, 1, 0)))
        let u = simd_cross(s, f)
        let dir = simd_normalize(f + s * (ndcX * aspect * tanHalf)
                                 + u * (ndcY * tanHalf))
        return (eye, dir)
    }

    private func buildRayGrid(_ decoded: CarModelData.Decoded) {
        allIndices = CarModelData.elementOrder.flatMap {
            decoded.indicesByClass[$0] ?? []
        }
        rayGrid = [:]
        let cell: Float = 0.3
        func key(_ x: Int, _ y: Int, _ z: Int) -> Int {
            (x + 32) + (y + 32) * 64 + (z + 32) * 4096
        }
        let triCount = allIndices.count / 3
        for t in 0..<triCount {
            var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
            for k in 0..<3 {
                let vi = Int(allIndices[t * 3 + k]) * 3
                let p = SIMD3<Float>(decoded.positions[vi],
                                     decoded.positions[vi + 1],
                                     decoded.positions[vi + 2])
                lo = simd_min(lo, p)
                hi = simd_max(hi, p)
            }
            let x0 = Int(floor(lo.x / cell)), x1 = Int(floor(hi.x / cell))
            let y0 = Int(floor(lo.y / cell)), y1 = Int(floor(hi.y / cell))
            let z0 = Int(floor(lo.z / cell)), z1 = Int(floor(hi.z / cell))
            for x in x0...x1 {
                for y in y0...y1 {
                    for z in z0...z1 {
                        rayGrid[key(x, y, z), default: []]
                            .append(Int32(t))
                    }
                }
            }
        }
    }

    private func bodyHit(origin: SIMD3<Float>, dir: SIMD3<Float>)
        -> (dist: Float, pos: SIMD3<Float>,
            normal: SIMD3<Float>)? {
        guard let isT5 = currentIsT5,
              let decoded = decodedCache[isT5] else { return nil }
        let cell: Float = 0.3
        func key(_ x: Int, _ y: Int, _ z: Int) -> Int {
            (x + 32) + (y + 32) * 64 + (z + 32) * 4096
        }
        var seen = Set<Int32>()
        var best: (Float, SIMD3<Float>, SIMD3<Float>)?
        var t: Float = 0
        while t < 30 {
            let p = origin + dir * t
            let cx = Int(floor(p.x / cell))
            let cy = Int(floor(p.y / cell))
            let cz = Int(floor(p.z / cell))
            if let tris = rayGrid[key(cx, cy, cz)] {
                for tri in tris where !seen.contains(tri) {
                    seen.insert(tri)
                    let base = Int(tri) * 3
                    func vertex(_ k: Int) -> SIMD3<Float> {
                        let vi = Int(allIndices[base + k]) * 3
                        return SIMD3(decoded.positions[vi],
                                     decoded.positions[vi + 1],
                                     decoded.positions[vi + 2])
                    }
                    let a = vertex(0), b = vertex(1), c = vertex(2)
                    let e1 = b - a, e2 = c - a
                    let pv = simd_cross(dir, e2)
                    let det = simd_dot(e1, pv)
                    if abs(det) < 1e-9 { continue }
                    let inv = 1 / det
                    let tv = origin - a
                    let u = simd_dot(tv, pv) * inv
                    if u < 0 || u > 1 { continue }
                    let qv = simd_cross(tv, e1)
                    let v = simd_dot(dir, qv) * inv
                    if v < 0 || u + v > 1 { continue }
                    let dist = simd_dot(e2, qv) * inv
                    if dist > 0.01,
                       best == nil || dist < best!.0 {
                        var n = simd_normalize(simd_cross(e1, e2))
                        if simd_dot(n, dir) > 0 { n = -n }
                        best = (dist, origin + dir * dist, n)
                    }
                }
            }
            if let best, t > best.0 + cell { break }
            t += cell / 3
        }
        return best
    }

    private func partAt(_ point: CGPoint) -> String? {
        guard let (origin, dir) = ray(at: point) else { return nil }
        // 部位盒（与 SceneKit 版热区同尺寸同位置）
        var boxes: [(String, SIMD3<Float>, SIMD3<Float>)] = []
        for side: Float in [1, -1] {
            boxes.append(("door",
                          SIMD3(0.05, 0.62, side * 0.94),
                          SIMD3(1.9, 0.75, 0.12)))
            boxes.append(("window",
                          SIMD3(-0.05, 1.18, side * 0.88),
                          SIMD3(1.7, 0.5, 0.12)))
        }
        boxes.append(("trunk", SIMD3(-2.35, 0.85, 0),
                      SIMD3(0.3, 0.8, 1.5)))
        boxes.append(("headlight", SIMD3(2.35, 0.72, 0),
                      SIMD3(0.3, 0.5, 1.6)))
        var bestPart: (String, Float)?
        for (name, center, size) in boxes {
            let lo = center - size / 2
            let hi = center + size / 2
            var tMin: Float = 0
            var tMax: Float = .greatestFiniteMagnitude
            var ok = true
            for axis in 0..<3 {
                let o = origin[axis], d = dir[axis]
                if abs(d) < 1e-9 {
                    if o < lo[axis] || o > hi[axis] { ok = false }
                } else {
                    var t1 = (lo[axis] - o) / d
                    var t2 = (hi[axis] - o) / d
                    if t1 > t2 { swap(&t1, &t2) }
                    tMin = max(tMin, t1)
                    tMax = min(tMax, t2)
                    if tMin > tMax { ok = false }
                }
            }
            if ok, tMax > 0 {
                let dist = max(tMin, 0)
                if bestPart == nil || dist < bestPart!.1 {
                    bestPart = (name, dist)
                }
            }
        }
        guard let bestPart else { return nil }
        // 车身比热区更近时不触发（与旧 hitTest closest 口径一致，
        // 热区盒贴车身表面，容差 0.15m）
        if let hit = bodyHit(origin: origin, dir: dir),
           hit.dist < bestPart.1 - 0.15 {
            return nil
        }
        return bestPart.0
    }

    // MARK: 涂鸦

    private var graffitiURL: URL? {
        FileManager.default.urls(for: .documentDirectory,
                                 in: .userDomainMask).first?
            .appendingPathComponent("car-graffiti3d.json")
    }

    private func loadGraffiti() {
        guard let graffitiURL,
              let data = try? Data(contentsOf: graffitiURL),
              let points = try? JSONDecoder().decode(
                  [GraffitiPoint3D].self, from: data)
        else { return }
        graffiti = points
    }

    private func saveGraffiti() {
        guard let graffitiURL,
              let data = try? JSONEncoder().encode(graffiti)
        else { return }
        try? data.write(to: graffitiURL)
    }

    private func drawGraffiti(at point: CGPoint) {
        guard let config, graffiti.count < 4000,
              let (origin, dir) = ray(at: point),
              let hit = bodyHit(origin: origin, dir: dir)
        else { return }
        if let last = lastGraffitiPos,
           simd_distance(hit.pos, last) < 0.045 { return }
        lastGraffitiPos = hit.pos
        graffiti.append(GraffitiPoint3D(
            x: hit.pos.x, y: hit.pos.y, z: hit.pos.z,
            nx: hit.normal.x, ny: hit.normal.y, nz: hit.normal.z,
            color: config.brushIndex,
            radius: Float(config.brushSize) * 0.006,
            sticker: config.sticker))
        rebuildGraffitiBuffers()
    }

    private func rebuildGraffitiBuffers() {
        guard let renderer else { return }
        let device = renderer.device
        func buffer(for points: [GraffitiPoint3D],
                    radiusScale: Float) -> (MTLBuffer?, Int) {
            guard !points.isEmpty else { return (nil, 0) }
            var verts: [Float] = []
            verts.reserveCapacity(points.count * 6 * 13)
            for p in points {
                let idx = min(max(p.color, 0), brushColors.count - 1)
                let c = linearColor(brushColors[idx].hex)
                // 涂鸦色不走 ACES（shader 直接 sRGB 输出），存 sRGB 值
                let srgb = SIMD4<Float>(
                    Float((brushColors[idx].hex >> 16) & 0xFF) / 255,
                    Float((brushColors[idx].hex >> 8) & 0xFF) / 255,
                    Float(brushColors[idx].hex & 0xFF) / 255, 1)
                _ = c
                let center = SIMD3<Float>(p.x + p.nx * 0.012,
                                          p.y + p.ny * 0.012,
                                          p.z + p.nz * 0.012)
                for corner in [(-1, -1), (1, -1), (1, 1),
                               (-1, -1), (1, 1), (-1, 1)] {
                    verts += [center.x, center.y, center.z,
                              p.nx, p.ny, p.nz,
                              Float(corner.0), Float(corner.1),
                              srgb.x, srgb.y, srgb.z, 1,
                              p.radius * radiusScale]
                }
            }
            let buf = verts.withUnsafeBytes {
                device.makeBuffer(bytes: $0.baseAddress!,
                                  length: $0.count,
                                  options: .storageModeShared)
            }
            return (buf, points.count * 6)
        }
        let plain = graffiti.filter { $0.sticker == nil }
        let (buf, count) = buffer(for: plain, radiusScale: 1)
        renderer.graffitiBuffer = buf
        renderer.graffitiCount = count
        renderer.stickerBuffers = []
        let loader = MTKTextureLoader(device: device)
        for sticker in stickerOptions {
            let points = graffiti.filter { $0.sticker == sticker }
            guard !points.isEmpty else { continue }
            let (sbuf, scount) = buffer(for: points, radiusScale: 2.2)
            guard let sbuf,
                  let cg = stickerImage(sticker).cgImage,
                  let tex = try? loader.newTexture(
                    cgImage: cg,
                    options: [.SRGB: false,
                              .textureUsage: NSNumber(
                                value: MTLTextureUsage
                                    .shaderRead.rawValue)])
            else { continue }
            renderer.stickerBuffers.append((sbuf, scount, tex))
        }
    }

    private func stickerImage(_ text: String) -> UIImage {
        let size = CGSize(width: 128, height: 128)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 96),
                .foregroundColor: UIColor.white,
            ]
            let s = text as NSString
            let rect = s.boundingRect(
                with: size, options: .usesLineFragmentOrigin,
                attributes: attrs, context: nil)
            s.draw(at: CGPoint(x: (size.width - rect.width) / 2,
                               y: (size.height - rect.height) / 2),
                   withAttributes: attrs)
        }
    }

    // MARK: 保存为我的车图（黑白双底差分抠透明，离屏渲染）

    private func saveCustomCarImage() {
        guard let renderer, let view else { return }
        let savedYaw = yaw, savedPitch = pitch
        let savedDistance = distance
        yaw = .pi - 0.72; pitch = 0.30; distance = 12.6
        updateCamera()
        renderer.groundVisible = false
        renderer.chargeDot = nil
        let scale = min(view.contentScaleFactor, 3)
        let w = max(64, Int(view.bounds.width * scale))
        let h = max(64, Int(view.bounds.height * scale))
        let onBlack = renderer.renderOffscreen(
            width: w, height: h,
            clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1))
        let onWhite = renderer.renderOffscreen(
            width: w, height: h,
            clear: MTLClearColor(red: 1, green: 1, blue: 1, alpha: 1))
        renderer.groundVisible = true
        yaw = savedYaw; pitch = savedPitch; distance = savedDistance
        updateCamera()
        if let cfg = config { apply(cfg, callbacks: callbacks) }
        let isT5 = Prefs.isT5
        DispatchQueue.global(qos: .userInitiated).async {
            [weak self] in
            guard let self else { return }
            let cut: UIImage?
            if let onBlack, let onWhite {
                cut = self.alphaCutout(onBlack: onBlack,
                                       onWhite: onWhite)
            } else {
                cut = nil
            }
            let framed = cut.map { self.landscapeCanvas($0) }
            let ok = framed.map {
                CustomCarImage.save($0, isT5: isT5)
            } ?? false
            DispatchQueue.main.async {
                if ok {
                    WidgetCenter.shared.reloadTimelines(
                        ofKind: "WCarWidget")
                }
                self.callbacks.onCustomImageSaved(ok)
            }
        }
    }

    private func landscapeCanvas(_ car: UIImage) -> UIImage {
        let canvas = CGSize(width: 1320, height: 700)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format)
            .image { _ in
                let maxW = canvas.width * 0.86
                let maxH = canvas.height * 0.84
                let scale = min(maxW / car.size.width,
                                maxH / car.size.height)
                let w = car.size.width * scale
                let h = car.size.height * scale
                car.draw(in: CGRect(x: (canvas.width - w) / 2,
                                    y: (canvas.height - h) / 2,
                                    width: w, height: h))
            }
    }

    private func alphaCutout(onBlack: UIImage,
                             onWhite: UIImage) -> UIImage? {
        guard let blackCG = onBlack.cgImage,
              let whiteCG = onWhite.cgImage else { return nil }
        let w = blackCG.width, h = blackCG.height
        guard w == whiteCG.width, h == whiteCG.height, w > 0
        else { return nil }
        func pixels(_ cg: CGImage) -> [UInt8]? {
            var buf = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(
                data: &buf, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo
                    .premultipliedLast.rawValue)
            else { return nil }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return buf
        }
        guard let bp = pixels(blackCG), let wp = pixels(whiteCG)
        else { return nil }
        var out = [UInt8](repeating: 0, count: w * h * 4)
        var minX = w, minY = h, maxX = 0, maxY = 0, opaqueCount = 0
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let d = max(Int(wp[i]) - Int(bp[i]),
                            Int(wp[i + 1]) - Int(bp[i + 1]),
                            Int(wp[i + 2]) - Int(bp[i + 2]))
                let alpha = max(0, min(255, 255 - d))
                if alpha > 8 {
                    opaqueCount += 1
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
                if alpha > 0 {
                    out[i] = UInt8(min(255, Int(bp[i]) * 255 / alpha))
                    out[i + 1] = UInt8(
                        min(255, Int(bp[i + 1]) * 255 / alpha))
                    out[i + 2] = UInt8(
                        min(255, Int(bp[i + 2]) * 255 / alpha))
                    out[i + 3] = UInt8(alpha)
                }
            }
        }
        guard opaqueCount < w * h * 85 / 100,
              maxX > minX, maxY > minY,
              let ctx = CGContext(
                data: &out, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo
                    .premultipliedLast.rawValue),
              let cg = ctx.makeImage()
        else { return nil }
        let margin = 12
        let crop = CGRect(
            x: max(0, minX - margin), y: max(0, minY - margin),
            width: min(w, maxX + margin) - max(0, minX - margin),
            height: min(h, maxY + margin) - max(0, minY - margin))
        guard let cropped = cg.cropping(to: crop) else { return nil }
        return UIImage(cgImage: cropped)
    }
}
