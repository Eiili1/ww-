import SwiftUI

/// 后备箱 / 车窗状态图标（按 Yard 给的四张线条图重绘，软件内与小组件共用）：
/// - 后备箱关（灰）：溜背双线 + 侧窗 + 尾灯楔形 + 后轮，尾盖与车身齐平
/// - 后备箱开（薄荷绿）：同车尾，尾盖绕铰链上掀 + 上升箭头
/// - 车窗上升（薄荷绿）：车门窗框 + 内玻璃线 + 上箭头（= 车窗关闭）
/// - 车窗下降（灰）：同窗框 + 下箭头（= 车窗打开）
/// 颜色由调用方按状态传入：开后备箱 / 车窗上升用薄荷绿，其余用灰。

struct TrunkIcon: View {
    var open: Bool
    var color: Color
    /// 整体缩放（小组件里调小与 18pt 的 SF 图标钮匹配，软件内默认原尺寸）
    var scale: CGFloat = 1
    var body: some View {
        Canvas { ctx, size in
            let cx = size.width / 2
            let cy = size.height / 2
            let dy: CGFloat = open ? -1 : -2.5
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: cx + x, y: cy + y + dy)
            }
            let style = StrokeStyle(lineWidth: 2.2, lineCap: .round,
                                    lineJoin: .round)

            // 溜背外线：车顶滑向尾部（开时只到铰链）
            var roof = Path()
            roof.move(to: pt(-17, -9.5))
            if open {
                roof.addQuadCurve(to: pt(1, -6.2), control: pt(-7, -10))
            } else {
                roof.addQuadCurve(to: pt(13.5, -3), control: pt(-4, -10.5))
            }
            ctx.stroke(roof, with: .color(color), style: style)

            // 侧窗：上沿 + 尖尾 + 下沿 + 前柱
            var glass = Path()
            glass.move(to: pt(-16.5, -6.8))
            glass.addQuadCurve(to: pt(4.5, -2.6), control: pt(-6, -7.6))
            glass.addLine(to: pt(-16.5, -2.2))
            glass.move(to: pt(-12.5, -6.9))
            glass.addLine(to: pt(-14, -2.2))
            ctx.stroke(glass, with: .color(color), style: style)

            if open {
                // 尾盖上掀：铰链 → 斜上 → 尾端小唇
                var lid = Path()
                lid.move(to: pt(1, -6.2))
                lid.addLine(to: pt(10.5, -13))
                lid.addLine(to: pt(15.5, -12.2))
                ctx.stroke(lid, with: .color(color), style: style)
                // 开口底线：铰链 → 尾部
                var mouth = Path()
                mouth.move(to: pt(1, -6.2))
                mouth.addQuadCurve(to: pt(13.5, -3), control: pt(8, -4.6))
                ctx.stroke(mouth, with: .color(color), style: style)
                // 上升箭头（尾盖右侧）
                var arrow = Path()
                arrow.move(to: pt(16.5, -1.5))
                arrow.addQuadCurve(to: pt(15.8, -8), control: pt(17.6, -5))
                arrow.move(to: pt(13.2, -6.2))
                arrow.addLine(to: pt(15.8, -8.6))
                arrow.addLine(to: pt(17.8, -6))
                ctx.stroke(arrow, with: .color(color), style: style)
            }

            // 尾灯楔形
            var lamp = Path()
            lamp.move(to: pt(8, -0.6))
            lamp.addLine(to: pt(13.2, -0.9))
            lamp.addLine(to: pt(12.8, 1.9))
            lamp.addLine(to: pt(9.2, 1.7))
            lamp.closeSubpath()
            ctx.stroke(lamp, with: .color(color), style: style)

            // 后保险杠：尾部下行 → 底部（轮后留空）
            var bumper = Path()
            bumper.move(to: pt(13.5, -3))
            bumper.addQuadCurve(to: pt(14.8, 3.5), control: pt(15, 0.5))
            bumper.addQuadCurve(to: pt(10.5, 9.5), control: pt(14, 8.5))
            ctx.stroke(bumper, with: .color(color), style: style)

            // 后轮
            ctx.stroke(Path(ellipseIn: CGRect(x: cx - 3.5, y: cy + 2.5 + dy,
                                              width: 13, height: 13)),
                       with: .color(color), style: style)

            // 门槛线
            var sill = Path()
            sill.move(to: pt(-17, 9.5))
            sill.addLine(to: pt(-6.5, 9.5))
            ctx.stroke(sill, with: .color(color), style: style)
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
