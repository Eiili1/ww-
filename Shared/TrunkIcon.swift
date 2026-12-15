import SwiftUI

/// 后备箱图标（自绘轿车侧面线条风，参考尾门线条图标改轿车溜背短尾）：
/// 只画车尾一段——溜背线 + 后轮 + 短尾；关=尾盖与车身齐平（带盖缝线），
/// 开=尾盖绕铰链上掀、露出开口。一眼能分开/关。
/// 小组件与软件内（更多页 / 小组件按钮自定义）共用同一图标。
struct TrunkIcon: View {
    var open: Bool
    var color: Color
    var body: some View {
        Canvas { ctx, size in
            let cx = size.width / 2
            let cy = size.height / 2
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: cx + x, y: cy + y)
            }
            let style = StrokeStyle(lineWidth: 2.3, lineCap: .round,
                                    lineJoin: .round)
            let thin = StrokeStyle(lineWidth: 1.5, lineCap: .round,
                                   lineJoin: .round)

            // 后轮
            ctx.stroke(Path(ellipseIn: CGRect(x: cx - 8.6, y: cy + 1.4,
                                              width: 9.2, height: 9.2)),
                       with: .color(color), style: style)
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 4.7, y: cy + 5.3,
                                            width: 1.4, height: 1.4)),
                     with: .color(color))

            // 下车身：门槛 → 轮拱 → 后保险杠 → 尾部上沿
            var lower = Path()
            lower.move(to: pt(-15, 6))
            lower.addLine(to: pt(-10.5, 6))
            lower.addQuadCurve(to: pt(-4, -0.5), control: pt(-10.5, -0.5))
            lower.addQuadCurve(to: pt(2.5, 6), control: pt(2.5, -0.5))
            lower.addLine(to: pt(10.5, 6))
            lower.addLine(to: pt(13, 4))
            lower.addLine(to: pt(14, 0.5))
            lower.addLine(to: pt(13.5, -3.2))
            ctx.stroke(lower, with: .color(color), style: style)

            // 溜背线（车顶滑向尾盖铰链）
            var roof = Path()
            roof.move(to: pt(-14, -8))
            roof.addQuadCurve(to: pt(0, -4.6), control: pt(-6, -7.5))
            ctx.stroke(roof, with: .color(color), style: style)

            if open {
                // 后备箱开口底线（细线，与上掀的盖形成张开的口）
                var mouth = Path()
                mouth.move(to: pt(0, -4.6))
                mouth.addLine(to: pt(7, -4.1))
                mouth.addLine(to: pt(13.5, -3.2))
                ctx.stroke(mouth, with: .color(color), style: thin)
                // 上掀的尾盖 + 尾端小唇
                var lid = Path()
                lid.move(to: pt(0, -4.6))
                lid.addLine(to: pt(6, -9.5))
                lid.addLine(to: pt(11.5, -12))
                lid.addLine(to: pt(13, -9.2))
                ctx.stroke(lid, with: .color(color), style: style)
            } else {
                // 尾盖闭合：与溜背连成一条短尾线
                var deck = Path()
                deck.move(to: pt(0, -4.6))
                deck.addLine(to: pt(7, -4.1))
                deck.addLine(to: pt(13.5, -3.2))
                ctx.stroke(deck, with: .color(color), style: style)
                // 盖缝线
                var seam = Path()
                seam.move(to: pt(2.5, -2.1))
                seam.addLine(to: pt(8, -1.8))
                seam.addLine(to: pt(12.6, -1.2))
                ctx.stroke(seam, with: .color(color), style: thin)
            }

            // 尾灯小横线
            var lamp = Path()
            lamp.move(to: pt(11.2, 0.8))
            lamp.addLine(to: pt(13.8, 0.6))
            ctx.stroke(lamp, with: .color(color), style: thin)
        }
        .frame(width: 36, height: 26)
    }
}
