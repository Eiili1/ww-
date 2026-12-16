import SwiftUI

/// 后备箱 / 车窗状态图标（软件内与小组件共用）：
/// - 后备箱关（灰）：实心车尾剪影，侧窗/尾灯镂空，尾盖与车身齐平
/// - 后备箱开（薄荷绿）：同剪影，尾盖绕铰链上掀 + 上升箭头
/// - 车窗上升（薄荷绿）：车门窗框 + 内玻璃线 + 上箭头（= 车窗关闭）
/// - 车窗下降（灰）：同窗框 + 下箭头（= 车窗打开）
/// 颜色由调用方按状态传入：开后备箱 / 车窗上升用薄荷绿，其余用灰。

struct TrunkIcon: View {
    var open: Bool
    var color: Color
    /// 整体缩放（小组件默认 1，视觉约 24×17 与 18pt 的 SF 图标钮一致）
    var scale: CGFloat = 1
    var body: some View {
        Canvas { ctx, size in
            let cx = size.width / 2
            let cy = size.height / 2
            let dy: CGFloat = open ? 1.5 : -1
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: cx + x, y: cy + y + dy)
            }

            // 实心车尾剪影（按 Yard 参考图）：溜背 + 后轮 + 轮拱留空，
            // 侧窗/尾灯用 destinationOut 镂空，透出按钮底色
            ctx.drawLayer { layer in
                var body = Path()
                body.move(to: pt(-12, 8))
                body.addLine(to: pt(-12, -5.5))
                if open {
                    // 车顶只到铰链，再沿开口底线滑向尾部
                    body.addQuadCurve(to: pt(0, -5), control: pt(-6, -7))
                    body.addQuadCurve(to: pt(10, -0.8), control: pt(6, -2.2))
                } else {
                    body.addQuadCurve(to: pt(10, -1), control: pt(-2, -7.5))
                }
                body.addQuadCurve(to: pt(11.5, 4), control: pt(11.8, 1))
                body.addQuadCurve(to: pt(7, 8), control: pt(11, 7.5))
                body.addLine(to: pt(6.5, 8))
                // 轮拱：半圆上凹
                body.addArc(center: pt(1, 8), radius: 5.5,
                            startAngle: .degrees(0), endAngle: .degrees(180),
                            clockwise: false)
                body.closeSubpath()
                layer.fill(body, with: .color(color))

                // 后轮实心圆（与轮拱之间留一圈空隙）
                layer.fill(Path(ellipseIn: CGRect(x: cx - 2.9,
                                                  y: cy + 4.1 + dy,
                                                  width: 7.8, height: 7.8)),
                           with: .color(color))

                if open {
                    // 尾盖上掀：铰链斜上 + 尾端小唇
                    var lid = Path()
                    lid.move(to: pt(0, -5))
                    lid.addLine(to: pt(8, -11))
                    lid.addLine(to: pt(12, -10.2))
                    layer.stroke(lid, with: .color(color),
                                 style: StrokeStyle(lineWidth: 2.4,
                                                    lineCap: .round,
                                                    lineJoin: .round))
                    // 上升箭头
                    var arrow = Path()
                    arrow.move(to: pt(12.5, -2))
                    arrow.addQuadCurve(to: pt(11.5, -7),
                                       control: pt(13, -5))
                    arrow.move(to: pt(9.3, -5.6))
                    arrow.addLine(to: pt(11.5, -7.4))
                    arrow.addLine(to: pt(13.2, -5.2))
                    layer.stroke(arrow, with: .color(color),
                                 style: StrokeStyle(lineWidth: 1.8,
                                                    lineCap: .round,
                                                    lineJoin: .round))
                }

                // 镂空：侧窗（小三角 + 主窗，B 柱分隔）+ 尾灯楔形
                layer.blendMode = .destinationOut
                var glass = Path()
                glass.move(to: pt(-11.5, -4))
                glass.addLine(to: pt(-9.6, -4.1))
                glass.addLine(to: pt(-10.1, 0))
                glass.addLine(to: pt(-11.5, 0))
                glass.closeSubpath()
                glass.move(to: pt(-8.2, -4.2))
                glass.addQuadCurve(to: pt(4.5, -1.2), control: pt(-1, -4.8))
                glass.addLine(to: pt(-8.2, 0))
                glass.closeSubpath()
                layer.fill(glass, with: .color(.black))
                var lamp = Path()
                lamp.move(to: pt(6.5, 1.2))
                lamp.addLine(to: pt(10.8, 1.4))
                lamp.addLine(to: pt(10.5, 3.4))
                lamp.addLine(to: pt(7.5, 3.2))
                lamp.closeSubpath()
                layer.fill(lamp, with: .color(.black))
            }
        }
        .frame(width: 40, height: 32)
        .scaleEffect(scale)
        .frame(width: 40 * scale, height: 32 * scale)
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
