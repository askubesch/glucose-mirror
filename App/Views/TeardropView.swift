import SwiftUI

/// The Dexcom-style teardrop: a tinted disc with a pointer that rotates to
/// the trend, a lighter inner disc, and the upright number inside.
struct TeardropView: View {
    let value: Int
    let trend: TrendDirection
    let ringColor: Color
    let numberColor: Color
    let stale: Bool
    let dark: Bool

    private let size: CGFloat = 230

    var body: some View {
        ZStack {
            // Outer tinted teardrop, rotated to the trend.
            TeardropShape()
                .fill(stale ? Color(white: dark ? 0.35 : 0.72) : ringColor)
                .frame(width: size, height: size)
                .rotationEffect(.degrees(trend.pointerAngle))

            // Inner disc stays upright.
            Circle()
                .fill(Theme.innerDisc(dark))
                .frame(width: size * 0.74, height: size * 0.74)

            VStack(spacing: -2) {
                Text("\(value)")
                    .font(.system(size: 72, weight: .semibold, design: .rounded))
                    .foregroundColor(stale ? Theme.secondaryText(dark) : numberColor)
                Text("mg/dL")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundColor(Theme.secondaryText(dark))
            }
            .monospacedDigit()
        }
        .frame(width: size, height: size)
    }
}

/// A circle with a triangular pointer on its right edge.
struct TeardropShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2 * 0.80
        p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))

        // Pointer: a triangle whose base sits on the circle and tip extends out.
        let tip = CGPoint(x: rect.maxX, y: c.y)
        let baseHalf = r * 0.55
        let baseX = c.x + r * 0.55
        var tri = Path()
        tri.move(to: CGPoint(x: baseX, y: c.y - baseHalf))
        tri.addLine(to: tip)
        tri.addLine(to: CGPoint(x: baseX, y: c.y + baseHalf))
        tri.closeSubpath()
        p.addPath(tri)
        return p
    }
}
