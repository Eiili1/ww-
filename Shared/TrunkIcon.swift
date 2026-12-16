import SwiftUI
import UIKit

/// 后备箱 / 车窗状态图标（软件内与小组件共用）：
/// - 后备箱：直接用 Yard 提供的原图裁切（关=尾盖齐平，
///   开=尾盖上掀+箭头），只去深色背景、等比缩小，不重绘不改形；
///   两图共同画布对齐，切换不跳位。生成脚本 trunk_icon_crop.py。
///   颜色走模板染色：形状/镂空不变，关闭跟随调用方颜色
///   （小组件浅色黑、深色白，与锁/空调/寻车钮一致），开启固定薄荷绿。
/// - 车窗上升（薄荷绿）：车门窗框 + 内玻璃线 + 上箭头（= 车窗关闭）
/// - 车窗下降（灰）：同窗框 + 下箭头（= 车窗打开）

struct TrunkIcon: View {
    var open: Bool
    /// 关闭状态颜色（小组件传 ink：浅色黑/深色白；执行中传薄荷绿）。
    /// 开启状态不看此参数，固定薄荷绿。
    var color: Color
    /// 整体缩放（小组件默认 1：原图等比 28×23.3，与 18pt 的锁/空调/寻车钮视觉一致）
    var scale: CGFloat = 1

    /// 开启绿，与 Theme.mint / 小组件 mint 一致（深色略亮）
    private static let mint = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.169, green: 0.749, blue: 0.561, alpha: 1)
            : UIColor(red: 0.122, green: 0.659, blue: 0.482, alpha: 1)
    })

    var body: some View {
        Group {
            if let img = open ? Self.openImage : Self.closedImage {
                Image(uiImage: img)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(open ? Self.mint : color)
            }
        }
        .frame(width: 28 * scale, height: 23.3 * scale)
    }

    private static let closedImage: UIImage? = decode([
        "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",
        "rkJggg=="
    ])
    private static let openImage: UIImage? = decode([
        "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",
        "7cCwfU8MAAAAAElFTkSuQmCC"
    ])
    private static func decode(_ chunks: [String]) -> UIImage? {
        guard let data = Data(base64Encoded: chunks.joined()) else { return nil }
        return UIImage(data: data)
    }
}

struct WindowIcon: View {
    /// true = 车窗上升（关闭），false = 车窗下降（打开）
    var up: Bool
    var color: Color
    var body: some View {
        Canvas { ctx, size in
            let cx = size.width / 2
            let cy = size.height / 2
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: cx + x, y: cy + y)
            }
            let style = StrokeStyle(lineWidth: 2.2, lineCap: .round,
                                    lineJoin: .round)

            // 车门窗框外轮廓（左上斜切、圆角）
            var frame = Path()
            frame.move(to: pt(-13, 7))
            frame.addQuadCurve(to: pt(-13, 10.5), control: pt(-13, 10.5))
            frame.addLine(to: pt(10, 10.5))
            frame.addQuadCurve(to: pt(13, 7.5), control: pt(13, 10.5))
            frame.addLine(to: pt(13, -7.5))
            frame.addQuadCurve(to: pt(10, -10.5), control: pt(13, -10.5))
            frame.addLine(to: pt(-4, -10.5))
            frame.addQuadCurve(to: pt(-7.5, -9), control: pt(-6, -10.5))
            frame.addLine(to: pt(-12, -1))
            frame.addQuadCurve(to: pt(-13, 2), control: pt(-13, 0.5))
            frame.closeSubpath()
            ctx.stroke(frame, with: .color(color), style: style)

            // 内玻璃线：斜上沿 + 右边 + 下沿（中间给箭头留口）
            var glass = Path()
            glass.move(to: pt(-8.5, 1.5))
            glass.addLine(to: pt(-2.5, -6))
            glass.addQuadCurve(to: pt(0.5, -7), control: pt(-1, -7))
            glass.addLine(to: pt(7.5, -7))
            glass.addQuadCurve(to: pt(9, -5.5), control: pt(9, -7))
            glass.addLine(to: pt(9, 1.5))
            glass.addLine(to: pt(2.8, 1.5))
            glass.move(to: pt(-8.5, 1.5))
            glass.addLine(to: pt(-2.8, 1.5))
            ctx.stroke(glass, with: .color(color), style: style)

            // 升 / 降箭头
            var arrow = Path()
            if up {
                arrow.move(to: pt(0, 7.5))
                arrow.addLine(to: pt(0, -2.5))
                arrow.move(to: pt(-3.4, 1.2))
                arrow.addLine(to: pt(0, -2.8))
                arrow.addLine(to: pt(3.4, 1.2))
            } else {
                arrow.move(to: pt(0, -4.5))
                arrow.addLine(to: pt(0, 6.5))
                arrow.move(to: pt(-3.4, 2.8))
                arrow.addLine(to: pt(0, 6.8))
                arrow.addLine(to: pt(3.4, 2.8))
            }
            ctx.stroke(arrow, with: .color(color), style: style)
        }
        .frame(width: 34, height: 28)
    }
}
