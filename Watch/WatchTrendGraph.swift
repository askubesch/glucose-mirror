import SwiftUI

/// Compact dark graph for the watch: olive high band, navy in-range, dark-red
/// low band, cream high line and red low line, light-blue dots, a now line,
/// and the scale label in the top-left.
struct WatchTrendGraph: View {
    let readings: [GlucoseReading]
    let hours: Double
    let now: Date
    let settings: AppSettings
    let scaleLabel: String

    private let yMin: Double = 40

    // Watch palette from the Dexcom G6 watch look.
    private let olive = Color(red: 0.32, green: 0.32, blue: 0.10)
    private let navy = Color(red: 0.04, green: 0.09, blue: 0.22)
    private let lowRed = Color(red: 0.24, green: 0.03, blue: 0.03)
    private let highLine = Color(red: 0.92, green: 0.92, blue: 0.62)
    private let lowLine = Color(red: 0.90, green: 0.22, blue: 0.22)
    private let dots = Color(red: 0.52, green: 0.72, blue: 1.0)
    private let nowLine = Color(red: 0.35, green: 0.50, blue: 0.85)
    private let axisText = Color(red: 0.75, green: 0.80, blue: 0.95)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let yMax = Double(settings.graphHeight)

            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    func y(_ v: Double) -> CGFloat {
                        let c = min(yMax, max(yMin, v))
                        return h - CGFloat((c - yMin) / (yMax - yMin)) * h
                    }
                    func x(_ d: Date) -> CGFloat {
                        let span = hours * 3600
                        let start = now.addingTimeInterval(-span)
                        return CGFloat(min(1, max(0, d.timeIntervalSince(start) / span))) * w
                    }

                    let highY = y(Double(settings.high))
                    let lowY = y(Double(settings.low))

                    ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: highY)), with: .color(olive))
                    ctx.fill(Path(CGRect(x: 0, y: highY, width: w, height: lowY - highY)), with: .color(navy))
                    ctx.fill(Path(CGRect(x: 0, y: lowY, width: w, height: h - lowY)), with: .color(lowRed))

                    var hl = Path(); hl.move(to: CGPoint(x: 0, y: highY)); hl.addLine(to: CGPoint(x: w, y: highY))
                    ctx.stroke(hl, with: .color(highLine), lineWidth: 1)
                    var ll = Path(); ll.move(to: CGPoint(x: 0, y: lowY)); ll.addLine(to: CGPoint(x: w, y: lowY))
                    ctx.stroke(ll, with: .color(lowLine), lineWidth: 1)

                    // Now line near the right edge.
                    var nl = Path(); nl.move(to: CGPoint(x: w - 1, y: 0)); nl.addLine(to: CGPoint(x: w - 1, y: h))
                    ctx.stroke(nl, with: .color(nowLine), lineWidth: 1)

                    for r in readings {
                        let d: CGFloat = 3
                        let rect = CGRect(x: x(r.date) - d/2, y: y(Double(r.value)) - d/2, width: d, height: d)
                        ctx.fill(Path(ellipseIn: rect), with: .color(dots))
                    }
                }

                Text(scaleLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(axisText)
                    .padding(.leading, 3)
                    .padding(.top, 1)

                // High / low value labels on the right.
                let highY = (1 - (Double(settings.high) - yMin) / (yMax - yMin))
                let lowY = (1 - (Double(settings.low) - yMin) / (yMax - yMin))
                Text("\(settings.high)")
                    .font(.system(size: 10)).foregroundColor(axisText)
                    .position(x: w - 14, y: CGFloat(highY) * h)
                Text("\(settings.low)")
                    .font(.system(size: 10)).foregroundColor(axisText)
                    .position(x: w - 12, y: CGFloat(lowY) * h)
            }
        }
    }
}
