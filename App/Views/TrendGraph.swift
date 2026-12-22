import SwiftUI

/// Scatter-dot trend graph with the G6 target bands. Y axis runs 40 to the
/// configured graph height; X axis spans the selected number of hours.
struct TrendGraph: View {
    let readings: [GlucoseReading]
    let hours: Double
    let now: Date
    let settings: AppSettings
    let dark: Bool
    var showYLabels: Bool = true
    var showXLabels: Bool = true

    private let yMin: Double = 40

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let plotRight = showYLabels ? w - 44 : w
            let plotBottom = showXLabels ? h - 24 : h
            let yMax = Double(settings.graphHeight)

            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    let plot = CGRect(x: 0, y: 0, width: plotRight, height: plotBottom)

                    func y(_ v: Double) -> CGFloat {
                        let clamped = min(yMax, max(yMin, v))
                        let frac = (clamped - yMin) / (yMax - yMin)
                        return plot.height - CGFloat(frac) * plot.height
                    }
                    func x(_ date: Date) -> CGFloat {
                        let span = hours * 3600
                        let start = now.addingTimeInterval(-span)
                        // Small right buffer so the newest dot never sits flush on the edge.
                        let total = span * 1.04
                        let frac = date.timeIntervalSince(start) / total
                        return CGFloat(min(1, max(0, frac))) * plot.width
                    }

                    // Bands.
                    let highY = y(Double(settings.high))
                    let lowY = y(Double(settings.low))
                    ctx.fill(Path(CGRect(x: 0, y: 0, width: plot.width, height: highY)),
                             with: .color(Theme.highBand(dark)))
                    ctx.fill(Path(CGRect(x: 0, y: highY, width: plot.width, height: lowY - highY)),
                             with: .color(Theme.targetBand(dark)))
                    ctx.fill(Path(CGRect(x: 0, y: lowY, width: plot.width, height: plot.height - lowY)),
                             with: .color(Theme.lowBand(dark)))

                    // Thin separators between the bands, like the original.
                    let sep = dark ? Color.white.opacity(0.16) : Color.white
                    for yy in [highY, lowY] {
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: yy))
                        line.addLine(to: CGPoint(x: plot.width, y: yy))
                        ctx.stroke(line, with: .color(sep), lineWidth: 2)
                    }

                    // Dots. In dark mode they take the Nightscout green/yellow/red
                    // scale by value; in light mode they stay the plain G6 black.
                    let pts = readings
                    let colored = dark && settings.colorByRange
                    for (i, r) in pts.enumerated() {
                        let px = x(r.date)
                        let py = y(Double(r.value))
                        let isLast = i == pts.count - 1
                        let col = colored ? Theme.nightscout(for: r.value, settings: settings) : Theme.dot(false)
                        let d: CGFloat = isLast ? 7 : 4
                        let rect = CGRect(x: px - d/2, y: py - d/2, width: d, height: d)
                        if isLast {
                            ctx.fill(Path(ellipseIn: rect), with: .color(Theme.background(dark)))
                            ctx.stroke(Path(ellipseIn: rect), with: .color(col), lineWidth: 2)
                        } else {
                            ctx.fill(Path(ellipseIn: rect), with: .color(col))
                        }
                    }
                }
                .frame(width: plotRight, height: plotBottom)

                if showYLabels {
                    yLabels(plotRight: plotRight, plotBottom: plotBottom, yMax: yMax)
                }
                if showXLabels {
                    xLabels(plotRight: plotRight, plotBottom: plotBottom)
                }
            }
        }
    }

    private func yLabels(plotRight: CGFloat, plotBottom: CGFloat, yMax: Double) -> some View {
        let marks = yMarks(max: Int(yMax))
        return ForEach(marks, id: \.self) { v in
            let frac = (Double(v) - yMin) / (yMax - yMin)
            let yPos = plotBottom - CGFloat(frac) * plotBottom
            Text("\(v)")
                .font(.system(size: 15))
                .foregroundColor(Theme.secondaryText(dark))
                .position(x: plotRight + 22, y: yPos)
        }
    }

    private func xLabels(plotRight: CGFloat, plotBottom: CGFloat) -> some View {
        let count = 3
        let fmt = DateFormatter()
        fmt.dateFormat = "ha"
        return ForEach(0...count, id: \.self) { i in
            let frac = Double(i) / Double(count)
            let date = now.addingTimeInterval(-hours * 3600 * (1 - frac))
            let label = i == count ? "Now" : fmt.string(from: date).lowercased()
            Text(label)
                .font(.system(size: 15))
                .foregroundColor(Theme.secondaryText(dark))
                .position(x: CGFloat(frac) * plotRight, y: plotBottom + 12)
        }
    }

    private func yMarks(max: Int) -> [Int] {
        switch max {
        case ...250: return [40, 100, 150, 200]
        case ...350: return [40, 100, 200, 300]
        default:     return [40, 100, 200, 300, 400]
        }
    }
}
