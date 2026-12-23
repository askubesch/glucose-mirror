import WidgetKit
import SwiftUI

/// Watch complications: a range-colored circle (circular slot), a range-colored
/// ring with the number (corner slot), and a mini trend graph like the old
/// Dexcom center complication (rectangular slot). Reads the latest reading,
/// recent history, and thresholds from the shared App Group.
struct GlucoseEntry: TimelineEntry {
    let date: Date
    let value: Int?
    let trend: TrendDirection
    let readings: [GlucoseReading]
    let low: Int
    let high: Int
    let urgentLow: Int
    let urgentHigh: Int
}

struct GlucoseProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlucoseEntry { demo() }
    func getSnapshot(in context: Context, completion: @escaping (GlucoseEntry) -> Void) { completion(current()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<GlucoseEntry>) -> Void) {
        completion(Timeline(entries: [current()], policy: .after(Date().addingTimeInterval(300))))
    }
    private func demo() -> GlucoseEntry {
        GlucoseEntry(date: Date(), value: 120, trend: .flat, readings: [], low: 70, high: 180, urgentLow: 55, urgentHigh: 230)
    }
    private func current() -> GlucoseEntry {
        let t = GlucoseShare.thresholds()
        let readings = GlucoseShare.loadReadings()
        if let r = GlucoseShare.load() {
            return GlucoseEntry(date: r.date, value: r.value, trend: r.trend, readings: readings,
                                low: t.low, high: t.high, urgentLow: t.urgentLow, urgentHigh: t.urgentHigh)
        }
        return GlucoseEntry(date: Date(), value: nil, trend: .none, readings: readings,
                            low: t.low, high: t.high, urgentLow: t.urgentLow, urgentHigh: t.urgentHigh)
    }
}

private func arrowSymbol(_ t: TrendDirection) -> String {
    switch t {
    case .doubleUp, .singleUp: return "arrow.up"
    case .fortyFiveUp: return "arrow.up.right"
    case .flat: return "arrow.right"
    case .fortyFiveDown: return "arrow.down.right"
    case .singleDown, .doubleDown: return "arrow.down"
    case .none: return ""
    }
}

private let lightGreen  = Color(red: 0.52, green: 0.80, blue: 0.45)
private let lightYellow = Color(red: 0.96, green: 0.84, blue: 0.38)
private let lightRed    = Color(red: 0.92, green: 0.52, blue: 0.52)

private func rangeColor(_ v: Int?, _ e: GlucoseEntry) -> Color {
    guard let v = v else { return Color(white: 0.5) }
    if v >= e.urgentHigh || v <= e.urgentLow { return lightRed }
    if v > e.high || v < e.low { return lightYellow }
    return lightGreen
}

/// Compact trend graph for the rectangular slot, like the old Dexcom center.
struct MiniGraph: View {
    let entry: GlucoseEntry
    private let yMin = 40.0, yMax = 300.0
    var body: some View {
        Canvas { ctx, size in
            func y(_ v: Double) -> CGFloat {
                size.height - CGFloat((min(yMax, max(yMin, v)) - yMin) / (yMax - yMin)) * size.height
            }
            func x(_ i: Int) -> CGFloat {
                entry.readings.count <= 1 ? 0 : CGFloat(i) / CGFloat(entry.readings.count - 1) * size.width
            }
            let hY = y(Double(entry.high)), lY = y(Double(entry.low))
            var hl = Path(); hl.move(to: CGPoint(x: 0, y: hY)); hl.addLine(to: CGPoint(x: size.width, y: hY))
            ctx.stroke(hl, with: .color(.gray.opacity(0.7)), lineWidth: 0.5)
            var ll = Path(); ll.move(to: CGPoint(x: 0, y: lY)); ll.addLine(to: CGPoint(x: size.width, y: lY))
            ctx.stroke(ll, with: .color(.gray.opacity(0.7)), lineWidth: 0.5)
            for (i, r) in entry.readings.enumerated() {
                let p = CGPoint(x: x(i), y: y(Double(r.value)))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 0.9, y: p.y - 0.9, width: 1.8, height: 1.8)),
                         with: .color(.white))
            }
        }
    }
}

struct GlucoseComplicationView: View {
    @Environment(\.widgetFamily) var family
    var entry: GlucoseEntry

    private var text: String { entry.value.map { "\($0)" } ?? "--" }
    private var color: Color { rangeColor(entry.value, entry) }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                Circle().fill(color)
                VStack(spacing: -3) {
                    Text(text).font(.system(size: 19, weight: .bold)).foregroundColor(.black)
                        .minimumScaleFactor(0.6)
                    if entry.trend != .none {
                        Image(systemName: arrowSymbol(entry.trend)).font(.system(size: 10, weight: .bold))
                            .foregroundColor(.black)
                    }
                }
            }

        case .accessoryCorner:
            Text(text)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(color)
                .widgetLabel {
                    Gauge(value: Double(min(max(entry.value ?? entry.low, entry.urgentLow + 1), entry.urgentHigh - 1)),
                          in: Double(entry.urgentLow)...Double(entry.urgentHigh)) { EmptyView() }
                        .tint(color)
                }

        case .accessoryRectangular:
            HStack(spacing: 5) {
                VStack(alignment: .leading, spacing: -2) {
                    Text(text).font(.system(size: 20, weight: .semibold))
                    if entry.trend != .none {
                        Image(systemName: arrowSymbol(entry.trend)).font(.system(size: 11, weight: .semibold))
                    }
                }
                MiniGraph(entry: entry)
            }

        case .accessoryInline:
            if entry.trend != .none {
                Label("\(text) mg/dL", systemImage: arrowSymbol(entry.trend))
            } else {
                Text("\(text) mg/dL")
            }

        default:
            Text(text)
        }
    }
}

extension View {
    /// watchOS 10+ requires widgets to adopt a container background or they
    /// render the "Please adopt containerBackground" placeholder.
    @ViewBuilder func widgetContainerBackground() -> some View {
        if #available(watchOSApplicationExtension 10.0, *) {
            self.containerBackground(for: .widget) { Color.clear }
        } else {
            self
        }
    }
}

@main
struct GlucoseComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlucoseComplication", provider: GlucoseProvider()) { entry in
            GlucoseComplicationView(entry: entry)
                .widgetContainerBackground()
        }
        .configurationDisplayName("Glucose")
        .description("Your latest glucose and trend.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
