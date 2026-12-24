import SwiftUI

/// The Dexcom G6 reading: a gray teardrop whose tail points to the trend, a
/// thin white ring, a light-grey inner disc with the number, and the real
/// SingleArrow / DoubleArrow asset seated in the tail. Geometry is measured
/// from the G6 app: tail tip at 1.42R, arrow point at 1.34R, back at 1.07R,
/// which gives the constant (non-tapering) gray margin because the asset's
/// point and the tail's point are both 90 degrees.
struct TeardropView: View {
    let value: Int
    let trend: TrendDirection
    let discColor: Color
    let numberColor: Color
    let stale: Bool
    let dark: Bool

    private let size: CGFloat = 196
    private var R: CGFloat { size * 0.35 }
    // Outer teardrop gray; darker in dark mode so it doesn't glare against black.
    private var teardropGray: Color { dark ? Color(white: 0.38) : Color(red: 0.569, green: 0.569, blue: 0.584) }
    private var disc: Color { stale ? Theme.innerDisc(dark) : discColor }
    // Ring and arrow are black in dark mode, white in light, like the real G6.
    private var ink: Color { dark ? .black : .white }

    // Arrow native aspect (height / width) of the cropped assets.
    private var arrowAspect: CGFloat { trend.isDouble ? 176.0 / 168.0 : 196.0 / 108.0 }
    private var arrowAlong: CGFloat { (trend.isDouble ? 0.46 : 0.274) * R }
    private var arrowCenter: CGFloat { (trend.isDouble ? 1.12 : 1.207) * R }
    private var angle: Double { trend.pointerAngle * .pi / 180 }

    var body: some View {
        ZStack {
            // Gray teardrop, tail rotated to the trend. Round-join stroke softens
            // the tail point so the corner isn't razor sharp.
            TeardropShape()
                .fill(teardropGray)
                .overlay(TeardropShape().stroke(teardropGray, style: StrokeStyle(lineWidth: R * 0.05, lineJoin: .round)))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(trend.pointerAngle))

            // Trend arrow drawn in code (90-degree point, concave back) so it
            // always renders. Seated in the tail, rotated with the tail.
            if trend != .none {
                ArrowGlyph(double: trend.isDouble)
                    .fill(ink)
                    .overlay(
                        ArrowGlyph(double: trend.isDouble)
                            .stroke(ink, style: StrokeStyle(lineWidth: arrowAlong * 0.15,
                                                            lineCap: .round, lineJoin: .round))
                    )
                    .frame(width: arrowAlong, height: arrowAlong * arrowAspect)
                    .rotationEffect(.degrees(trend.pointerAngle))
                    .offset(x: arrowCenter * CGFloat(cos(angle)),
                            y: arrowCenter * CGFloat(sin(angle)))
            }

            // Ring (black in dark mode), then the colored inner disc.
            Circle()
                .fill(ink)
                .frame(width: 2 * R * 0.855, height: 2 * R * 0.855)
            Circle()
                .fill(disc)
                .frame(width: 2 * R * 0.80, height: 2 * R * 0.80)

            VStack(spacing: -1) {
                Text("\(value)")
                    .font(.system(size: R * 0.60, weight: .bold))
                    .foregroundColor(stale ? Theme.secondaryText(dark) : numberColor)
                Text("mg/dL")
                    .font(.system(size: R * 0.185, weight: .medium))
                    .foregroundColor((stale ? Theme.secondaryText(dark) : numberColor).opacity(0.6))
            }
        }
        .frame(width: size, height: size)
    }
}

/// The white trend arrow, pointing right in its own frame. 90-degree point and
/// a concave back that hugs the circle. Double draws two stacked chevrons.
struct ArrowGlyph: Shape {
    var double: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        if double {
            // two stacked chevrons (the look Leila approved)
            head(&p, in: CGRect(x: r.minX, y: r.minY, width: r.width * 0.52, height: r.height))
            head(&p, in: CGRect(x: r.minX + r.width * 0.48, y: r.minY, width: r.width * 0.52, height: r.height))
        } else {
            head(&p, in: r)
        }
        return p
    }
    private func head(_ p: inout Path, in r: CGRect) {
        let apex = CGPoint(x: r.maxX, y: r.midY)
        let backX = r.minX
        p.move(to: apex)
        p.addLine(to: CGPoint(x: backX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: backX, y: r.maxY),
                       control: CGPoint(x: r.minX + r.width * 0.30, y: r.midY))   // chevron concave back
        p.closeSubpath()
    }
}

/// Circle of radius R plus a tangent tail coming to a 90-degree point at 1.42R.
struct TeardropShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let R = rect.width * 0.35
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let tip = 1.42 * R
        let a = acos(1.0 / 1.42)           // tangent angle (Double)
        let ca = CGFloat(cos(a)), sa = CGFloat(sin(a))

        p.move(to: CGPoint(x: c.x + tip, y: c.y))
        p.addLine(to: CGPoint(x: c.x + R * ca, y: c.y + R * sa))             // lower tangent
        p.addArc(center: c, radius: R,
                 startAngle: .radians(a), endAngle: .radians(2 * .pi - a),
                 clockwise: false)                                           // major arc
        p.closeSubpath()
        return p
    }
}
