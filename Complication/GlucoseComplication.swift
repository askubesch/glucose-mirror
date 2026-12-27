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
/// Complications render as a silhouette, so this uses faint gridlines and dots
/// only, never filled bands (filled areas turn into a solid white block).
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
            ctx.stroke(hl, with: .color(.white.opacity(0.35)), lineWidth: 0.5)
            var ll = Path(); ll.move(to: CGPoint(x: 0, y: lY)); ll.addLine(to: CGPoint(x: size.width, y: lY))
            ctx.stroke(ll, with: .color(.white.opacity(0.35)), lineWidth: 0.5)
            for (i, r) in entry.readings.enumerated() {
                let p = CGPoint(x: x(i), y: y(Double(r.value)))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.0, y: p.y - 1.0, width: 2.0, height: 2.0)),
                         with: .color(rangeColor(r.value, entry)))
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
            // Dim standard circle like the Dexcom complication, with the number
            // and arrow colored by range on top. A bright filled disc renders
            // solid white on this face and hides everything, so this uses
            // AccessoryWidgetBackground (the faint circle) instead.
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Text(text)
                        .font(.system(size: 20, weight: .semibold))
                        .minimumScaleFactor(0.5)
                    if entry.trend != .none {
                        Image(systemName: arrowSymbol(entry.trend))
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .foregroundStyle(color)
            }
            .fullColorComplication()

        case .accessoryCorner:
            // Number + arrow stacked in the corner tip, with a colored curved
            // gauge wrapping the bezel. The gauge arc is the one place a corner
            // complication can show real color; watchOS forces the tip text to
            // the face's own complication color on most faces.
            let frac = max(0, min(1, (Double(entry.value ?? entry.low) - 40) / (300 - 40)))
            VStack(spacing: -2) {
                Text(text).font(.system(size: 22, weight: .regular))
                if entry.trend != .none {
                    Image(systemName: arrowSymbol(entry.trend)).font(.system(size: 11, weight: .regular))
                }
            }
            .foregroundStyle(color)
            .widgetLabel {
                Gauge(value: frac) { Text(" ") }
                    .tint(color)
            }

        case .accessoryRectangular:
            // Colored graph fills the whole slot; number tucked top-left over it.
            ZStack(alignment: .topLeading) {
                MiniGraph(entry: entry)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                HStack(spacing: 2) {
                    Text(text).font(.system(size: 14, weight: .regular))
                    if entry.trend != .none {
                        Image(systemName: arrowSymbol(entry.trend)).font(.system(size: 9, weight: .regular))
                    }
                }
                .foregroundStyle(rangeColor(entry.value, entry))
                .shadow(color: .black.opacity(0.8), radius: 1)
                .padding(.leading, 3)
                .padding(.top, 1)
            }
            .fullColorComplication()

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
    /// Best effort to keep the range colors on a face that would otherwise tint
    /// third-party complications to its accent color. Only has an effect on
    /// watchOS 11+; a no-op (but still full color where the face allows) below.
    @ViewBuilder func fullColorComplication() -> some View {
        if #available(watchOSApplicationExtension 11.0, *) {
            self.widgetAccentedRenderingMode(.fullColor)
        } else {
            self
        }
    }

    /// watchOS 10+ requires widgets to adopt a container background or they
    /// render the "Please adopt containerBackground" placeholder.
    @ViewBuilder func widgetContainerBackground() -> some View {
        if #available(watchOSApplicationExtension 10.0, *) {
            self.containerBackground(for: .widget) { AccessoryWidgetBackground() }
        } else {
            self.background(AccessoryWidgetBackground())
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
