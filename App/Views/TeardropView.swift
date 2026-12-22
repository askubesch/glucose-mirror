import SwiftUI

/// The Dexcom G6 teardrop: a thick tinted ring with a gray tail, a hollow
/// white triangle in the tail pointing to the trend, a thin white line, a
/// large inner disc, and the number in the system font.
struct TeardropView: View {
    let value: Int
    let trend: TrendDirection
    let ringColor: Color
    let numberColor: Color
    let stale: Bool
    let dark: Bool

    private let size: CGFloat = 188

    private var tint: Color { stale ? Color(white: dark ? 0.35 : 0.72) : ringColor }

    var body: some View {
        ZStack {
            // Thick gray dial + tail, rotated so the tail points to the trend.
            TeardropShape()
                .fill(tint)
                .frame(width: size, height: size)
                .rotationEffect(.degrees(trend.pointerAngle))

            // Hollow white triangle inside the tail, rotated with it.
            ArrowChevron()
                .stroke(Color.white, style: StrokeStyle(lineWidth: 4.5, lineJoin: .round))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(trend.pointerAngle))

            // Thin negative-space line (white in light, black in dark).
            Circle()
                .fill(Theme.background(dark))
                .frame(width: size * 0.66, height: size * 0.66)

            // Large inner disc.
            Circle()
                .fill(Theme.innerDisc(dark))
                .frame(width: size * 0.63, height: size * 0.63)

            VStack(spacing: -1) {
                Text("\(value)")
                    .font(.system(size: 50, weight: .semibold))
                    .foregroundColor(stale ? Theme.secondaryText(dark) : numberColor)
                Text("mg/dL")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Theme.secondaryText(dark))
            }
            .monospacedDigit()
        }
        .frame(width: size, height: size)
    }
}

/// Big centered dial plus a compact round-tipped gray tail.
struct TeardropShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let s = min(rect.width, rect.height)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = s / 2 * 0.80

        p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))

        let tip = CGPoint(x: c.x + s / 2 * 0.98, y: c.y)
        let baseX = c.x + r * 0.50
        let baseHalf = r * 0.52
        let topBase = CGPoint(x: baseX, y: c.y - baseHalf)
        let botBase = CGPoint(x: baseX, y: c.y + baseHalf)
        let topNear = CGPoint(x: topBase.x + (tip.x - topBase.x) * 0.82, y: topBase.y + (tip.y - topBase.y) * 0.82)
        let botNear = CGPoint(x: botBase.x + (tip.x - botBase.x) * 0.82, y: botBase.y + (tip.y - botBase.y) * 0.82)
        var tri = Path()
        tri.move(to: topBase)
        tri.addLine(to: topNear)
        tri.addQuadCurve(to: botNear, control: tip)
        tri.addLine(to: botBase)
        tri.closeSubpath()
        p.addPath(tri)
        return p
    }
}

/// Hollow right-pointing triangle that sits inside the tail.
struct ArrowChevron: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = s / 2 * 0.80
        let backX = c.x + r * 0.70
        let tipX = c.x + s / 2 * 0.90
        let half = r * 0.26
        var p = Path()
        p.move(to: CGPoint(x: backX, y: c.y - half))
        p.addLine(to: CGPoint(x: tipX, y: c.y))
        p.addLine(to: CGPoint(x: backX, y: c.y + half))
        p.addLine(to: CGPoint(x: backX, y: c.y - half))
        p.closeSubpath()
        return p
    }
}
