import SwiftUI

/// The Dexcom G6 teardrop: a gray dial with a thin white line, a large inner
/// disc with the number, and a clean gray tail holding a crisp white triangle
/// pointing to the trend.
struct TeardropView: View {
    let value: Int
    let trend: TrendDirection
    let ringColor: Color
    let numberColor: Color
    let stale: Bool
    let dark: Bool

    private let size: CGFloat = 172

    private var tint: Color { stale ? Color(white: dark ? 0.35 : 0.72) : ringColor }

    var body: some View {
        ZStack {
            // Gray dial + gray tail, rotated so the tail points to the trend.
            TeardropShape()
                .fill(tint)
                .frame(width: size, height: size)
                .rotationEffect(.degrees(trend.pointerAngle))

            // Crisp white triangle in the tail, rotated with it.
            ArrowTriangle()
                .stroke(Color.white, style: StrokeStyle(lineWidth: 4.5, lineJoin: .round))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(trend.pointerAngle))

            // Thin standalone white line, then the large inner disc.
            Circle()
                .fill(Theme.background(dark))
                .frame(width: size * 0.675, height: size * 0.675)
            Circle()
                .fill(Theme.innerDisc(dark))
                .frame(width: size * 0.645, height: size * 0.645)

            VStack(spacing: -2) {
                Text("\(value)")
                    .font(.system(size: 47, weight: .semibold))
                    .foregroundColor(stale ? Theme.secondaryText(dark) : numberColor)
                Text("mg/dL")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(Color(white: dark ? 0.72 : 0.40))
            }
        }
        .frame(width: size, height: size)
    }
}

/// Dial plus a clean round-tipped gray tail.
struct TeardropShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let s = min(rect.width, rect.height)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = s / 2 * 0.76

        p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))

        let tip = CGPoint(x: c.x + s / 2 * 0.99, y: c.y)
        let baseHalf = r * 0.54
        let baseX = c.x + r * 0.45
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

/// A closed right-pointing triangle that sits in the tail, outside the disc.
struct ArrowTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = s / 2 * 0.76
        let backX = c.x + r * 0.95
        let tipX = c.x + s / 2 * 0.92
        let half = r * 0.26
        var p = Path()
        p.move(to: CGPoint(x: backX, y: c.y - half))
        p.addLine(to: CGPoint(x: tipX, y: c.y))
        p.addLine(to: CGPoint(x: backX, y: c.y + half))
        p.closeSubpath()
        return p
    }
}
