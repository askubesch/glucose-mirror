import SwiftUI

/// The Dexcom-style teardrop: a tinted dial with a pointer that rotates to
/// the trend, a lighter inner disc, and the upright number inside.
struct TeardropView: View {
    let value: Int
    let trend: TrendDirection
    let ringColor: Color
    let numberColor: Color
    let stale: Bool
    let dark: Bool

    private let size: CGFloat = 240

    var body: some View {
        ZStack {
            // Outer tinted teardrop, rotated to the trend around its center.
            TeardropShape()
                .fill(stale ? Color(white: dark ? 0.35 : 0.72) : ringColor)
                .frame(width: size, height: size)
                .rotationEffect(.degrees(trend.pointerAngle))

            // Inner disc and number stay upright and centered.
            Circle()
                .fill(Theme.innerDisc(dark))
                .frame(width: size * 0.55, height: size * 0.55)

            VStack(spacing: 0) {
                Text("\(value)")
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .foregroundColor(stale ? Theme.secondaryText(dark) : numberColor)
                Text("mg/dL")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundColor(Theme.secondaryText(dark))
                    .padding(.top, -2)
            }
            .monospacedDigit()
        }
        .frame(width: size, height: size)
    }
}

/// A centered dial with an elongated triangular pointer on its right edge,
/// giving the Dexcom teardrop silhouette. The circle is centered so rotating
/// the whole shape only sweeps the pointer.
struct TeardropShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let s = min(rect.width, rect.height)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = s / 2 * 0.68

        p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))

        // Pointer: base sits inside the circle, tip reaches near the edge.
        let tip = CGPoint(x: c.x + s / 2 * 0.98, y: c.y)
        let baseX = c.x + r * 0.38
        let baseHalf = r * 0.72
        var tri = Path()
        tri.move(to: CGPoint(x: baseX, y: c.y - baseHalf))
        tri.addLine(to: tip)
        tri.addLine(to: CGPoint(x: baseX, y: c.y + baseHalf))
        tri.closeSubpath()
        p.addPath(tri)
        return p
    }
}
