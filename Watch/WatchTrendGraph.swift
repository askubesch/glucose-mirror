import SwiftUI

/// Compact Dexcom G6 watch graph: olive high band, dark in-range, dark-red low
/// band, yellow high line, red low line, white dots, a now line, rounded
/// corners, and the scale label in the top-left.
struct WatchTrendGraph: View {
    let readings: [GlucoseReading]
    let hours: Double
    let now: Date
    let settings: AppSettings
    let scaleLabel: String

    private let yMin: Double = 40

    private let olive   = Color(red: 0.22, green: 0.19, blue: 0.04)
    private let inRange = Color(white: 0.12)
    private let lowRed  = Color(red: 0.26, green: 0.03, blue: 0.03)
    private let highLine = Color(red: 1.00, green: 0.85, blue: 0.00)
    private let lowLine  = Color(red: 1.00, green: 0.20, blue: 0.20)
    private let dots     = Color(white: 0.85)
    private let nowLine  = Color(white: 0.32)
    private let axisText = Color(white: 0.92)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let yMax = Double(settings.watchGraphHeight)
            // Now line sits inset from the right, leaving a future gap like the real app.
            let plotW = w * 0.86

            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    func y(_ v: Double) -> CGFloat {
                        let c = min(yMax, max(yMin, v))
                        return h - CGFloat((c - yMin) / (yMax - yMin)) * h
                    }
                    func x(_ d: Date) -> CGFloat {
                        let span = hours * 3600
                        let start = now.addingTimeInterval(-span)
                        return CGFloat(min(1, max(0, d.timeIntervalSince(start) / span))) * plotW
                    }

                    let highY = y(Double(settings.high))
                    let lowY = y(Double(settings.low))

                    ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: highY)), with: .color(olive))
                    ctx.fill(Path(CGRect(x: 0, y: highY, width: w, height: lowY - highY)), with: .color(inRange))
                    ctx.fill(Path(CGRect(x: 0, y: lowY, width: w, height: h - lowY)), with: .color(lowRed))

                    var hl = Path(); hl.move(to: CGPoint(x: 0, y: highY)); hl.addLine(to: CGPoint(x: w, y: highY))
                    ctx.stroke(hl, with: .color(highLine), lineWidth: 1.8)
                    var ll = Path(); ll.move(to: CGPoint(x: 0, y: lowY)); ll.addLine(to: CGPoint(x: w, y: lowY))
                    ctx.stroke(ll, with: .color(lowLine), lineWidth: 1.8)

                    var nl = Path(); nl.move(to: CGPoint(x: plotW, y: 0)); nl.addLine(to: CGPoint(x: plotW, y: h))
                    ctx.stroke(nl, with: .color(nowLine), lineWidth: 0.5)

                    // Shrink dots on wider windows so they stop merging.
                    let d: CGFloat = hours <= 1 ? 4.8 : (hours <= 3 ? 3.0 : (hours <= 6 ? 2.4 : (hours <= 12 ? 1.9 : 1.5)))
                    for r in readings {
                        let rect = CGRect(x: x(r.date) - d/2, y: y(Double(r.value)) - d/2, width: d, height: d)
                        ctx.fill(Path(ellipseIn: rect), with: .color(dots))
                    }
                }

                Text(scaleLabel)
                    .font(.system(size: 9, weight: .regular))
                    .foregroundColor(Color(white: 0.92))
                    .padding(.leading, 4)
                    .padding(.top, 2)

                // Labels sit in the future gap, both right-aligned to the same edge
                // and resting just above their lines.
                let highFrac = (1 - (Double(settings.high) - yMin) / (yMax - yMin))
                let lowFrac = (1 - (Double(settings.low) - yMin) / (yMax - yMin))
                let edge = w - 3
                let hW = CGFloat("\(settings.high)".count) * 6.2
                let lW = CGFloat("\(settings.low)".count) * 6.2
                Text("\(settings.high)")
                    .font(.system(size: 10)).foregroundColor(axisText)
                    .position(x: edge - hW / 2, y: CGFloat(highFrac) * h - 4)
                Text("\(settings.low)")
                    .font(.system(size: 10)).foregroundColor(axisText)
                    .position(x: edge - lW / 2, y: CGFloat(lowFrac) * h - 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}
