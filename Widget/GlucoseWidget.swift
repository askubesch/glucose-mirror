import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Timeline

struct GlucoseWidgetEntry: TimelineEntry {
    var date: Date              // when this is on screen
    var readAt: Date?           // when the number was read
    let value: Int?
    let trend: TrendDirection
    let readings: [GlucoseReading]
    let low: Int
    let high: Int
    let urgentLow: Int
    let urgentHigh: Int
    var model: String = ""
    var hours: Double = 3
    var look: WidgetLook = .gluco

    private var ageMinutes: Int? { readAt.map { max(0, Int(date.timeIntervalSince($0) / 60)) } }

    /// Same cutoff as the app: past this, readings have been missed.
    var isOld: Bool { ageMinutes.map { $0 >= 11 } ?? false }

    var ageText: String {
        guard let m = ageMinutes else { return "" }
        if m < 1 { return "now" }
        if m < 60 { return "\(m) min ago" }
        if m < 24 * 60 { return m % 60 == 0 ? "\(m / 60)h ago" : "\(m / 60)h \(m % 60)m ago" }
        return "over a day ago"
    }
}

struct GlucoseWidgetProvider: AppIntentTimelineProvider {
    typealias Entry = GlucoseWidgetEntry
    typealias Intent = GlucoseWidgetConfig

    func placeholder(in context: Context) -> GlucoseWidgetEntry { Self.demo }

    func snapshot(for configuration: GlucoseWidgetConfig, in context: Context) async -> GlucoseWidgetEntry {
        current(configuration)
    }

    func timeline(for configuration: GlucoseWidgetConfig, in context: Context) async -> Timeline<GlucoseWidgetEntry> {
        // Refresh fairly often; the app also nudges it whenever a new reading lands.
        // The same reading is laid out ahead of time at growing ages, so "min ago"
        // keeps counting even if nothing new arrives or iOS delays a refresh.
        let base = current(configuration), now = Date()
        let minutes = Array(0..<20) + Array(stride(from: 20, to: 120, by: 5)) + Array(stride(from: 120, through: 720, by: 60))
        let entries = minutes.map { m -> GlucoseWidgetEntry in
            var e = base
            e.date = now.addingTimeInterval(Double(m) * 60)
            return e
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(300)))
    }

    private func current(_ c: GlucoseWidgetConfig) -> GlucoseWidgetEntry {
        let hours = c.window.hours
        let t = GlucoseShare.thresholds()
        let readings = GlucoseShare.loadReadings()
        let model = GlucoseShare.sensorLabel()
        if let r = GlucoseShare.load() {
            return GlucoseWidgetEntry(date: Date(), readAt: r.date, value: r.value, trend: r.trend, readings: readings,
                                      low: t.low, high: t.high, urgentLow: t.urgentLow, urgentHigh: t.urgentHigh,
                                      model: model, hours: hours, look: c.look)
        }
        return GlucoseWidgetEntry(date: Date(), readAt: nil, value: nil, trend: .none, readings: readings,
                                  low: t.low, high: t.high, urgentLow: t.urgentLow, urgentHigh: t.urgentHigh,
                                  model: model, hours: hours, look: c.look)
    }

    static var demo: GlucoseWidgetEntry {
        var rs: [GlucoseReading] = []
        let now = Date()
        for i in 0..<36 {
            let v = 150 + Int(30 * sin(Double(i) / 5))
            rs.append(GlucoseReading(value: v, date: now.addingTimeInterval(Double(i - 36) * 300), trend: .flat))
        }
        return GlucoseWidgetEntry(date: now, readAt: now, value: 125, trend: .flat, readings: rs,
                                  low: 70, high: 180, urgentLow: 55, urgentHigh: 230, model: "G6", hours: 3)
    }
}

// MARK: - Colored graph (iPhone widgets render in full color, so this matches the app)

struct WidgetGraph: View {
    let entry: GlucoseWidgetEntry
    var hours: Double = 3
    var dark = true

    private let yMin = 40.0
    private var yMax: Double { 300 }

    // Dark keeps the original widget colors. Light uses the app's light graph.
    private var olive: Color { dark ? Color(red: 0.22, green: 0.19, blue: 0.04) : Color(red: 1.0, green: 0.96, blue: 0.88) }
    private var inRange: Color { dark ? Color(white: 0.12) : Color(red: 0.91, green: 0.91, blue: 0.92) }
    private var lowBand: Color { dark ? Color(red: 0.26, green: 0.03, blue: 0.03) : Color(red: 0.98, green: 0.89, blue: 0.90) }
    private var highLine: Color { dark ? Color(red: 1.00, green: 0.85, blue: 0.00) : Color(red: 0.87, green: 0.60, blue: 0.02) }
    private var lowLine: Color { dark ? Color(red: 1.00, green: 0.20, blue: 0.20) : Color(red: 0.88, green: 0.12, blue: 0.12) }
    private var dots: Color { dark ? Color(white: 0.92) : .black }
    private var nowLine: Color { dark ? Color(white: 0.45) : Color(white: 0.60) }
    private var axisText: Color { dark ? Color(white: 0.92) : Color(white: 0.25) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let plotW = w * 0.86
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    func y(_ v: Double) -> CGFloat {
                        let c = min(yMax, max(yMin, v))
                        return h - CGFloat((c - yMin) / (yMax - yMin)) * h
                    }
                    func x(_ d: Date) -> CGFloat {
                        let span = hours * 3600
                        let start = entry.date.addingTimeInterval(-span)
                        return CGFloat(min(1, max(0, d.timeIntervalSince(start) / span))) * plotW
                    }
                    let hY = y(Double(entry.high)), lY = y(Double(entry.low))
                    ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: hY)), with: .color(olive))
                    ctx.fill(Path(CGRect(x: 0, y: hY, width: w, height: lY - hY)), with: .color(inRange))
                    ctx.fill(Path(CGRect(x: 0, y: lY, width: w, height: h - lY)), with: .color(lowBand))

                    var hl = Path(); hl.move(to: CGPoint(x: 0, y: hY)); hl.addLine(to: CGPoint(x: w, y: hY))
                    ctx.stroke(hl, with: .color(highLine), lineWidth: 1.6)
                    var ll = Path(); ll.move(to: CGPoint(x: 0, y: lY)); ll.addLine(to: CGPoint(x: w, y: lY))
                    ctx.stroke(ll, with: .color(lowLine), lineWidth: 1.6)

                    var nl = Path(); nl.move(to: CGPoint(x: plotW, y: 0)); nl.addLine(to: CGPoint(x: plotW, y: h))
                    ctx.stroke(nl, with: .color(nowLine), lineWidth: 0.6)

                    let cutoff = entry.date.addingTimeInterval(-hours * 3600)
                    // 1 hour matches the watch app's dots. Longer windows need smaller ones.
                    let d: CGFloat = hours <= 1 ? 4.8 : 2.6
                    for r in entry.readings where r.date >= cutoff {
                        let rect = CGRect(x: x(r.date) - d/2, y: y(Double(r.value)) - d/2, width: d, height: d)
                        let dc: Color = r.value > entry.high ? highLine
                                      : (r.value < entry.low ? lowLine : dots)
                        ctx.fill(Path(ellipseIn: rect), with: .color(dc))
                    }
                }
                Text("\(Int(hours))HR")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundColor(dark ? .white : axisText)
                    .padding(.leading, 4).padding(.top, 2)

                let highFrac = (1 - (Double(entry.high) - yMin) / (yMax - yMin))
                let lowFrac = (1 - (Double(entry.low) - yMin) / (yMax - yMin))
                let edge = w - 3
                let hW = CGFloat("\(entry.high)".count) * 6.4
                let lW = CGFloat("\(entry.low)".count) * 6.4
                Text("\(entry.high)").font(.system(size: 11)).foregroundColor(axisText)
                    .position(x: edge - hW / 2, y: CGFloat(highFrac) * h - 5)
                Text("\(entry.low)").font(.system(size: 11)).foregroundColor(axisText)
                    .position(x: edge - lW / 2, y: CGFloat(lowFrac) * h - 5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}

// MARK: - Widget view

struct GlucoseWidgetView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) private var phoneScheme
    var entry: GlucoseWidgetEntry

    private var text: String { entry.value.map { "\($0)" } ?? "---" }

    private var dark: Bool {
        switch entry.look {
        case .gluco: return GlucoseShare.isDark()
        case .phone: return phoneScheme == .dark
        case .light: return false
        case .dark:  return true
        }
    }
    private var ink: Color { dark ? .white : Color(red: 0.15, green: 0.15, blue: 0.17) }

    private func numberColor(_ v: Int?) -> Color {
        guard let v = v else { return ink }
        if entry.isOld { return ink.opacity(0.4) }   // not current, so no range color either
        if !dark {
            if v >= entry.high { return Color(red: 0.72, green: 0.47, blue: 0.0) }
            if v <= entry.low { return Color(red: 0.83, green: 0.08, blue: 0.10) }
            return ink
        }
        if v >= entry.high { return Color(red: 0.98, green: 0.82, blue: 0.10) }
        if v <= entry.low { return Color(red: 0.95, green: 0.26, blue: 0.26) }
        return .white
    }

    @ViewBuilder private func arrow(_ t: TrendDirection) -> some View {
        switch t {
        case .doubleUp: HStack(spacing: -5) { Image(systemName: "arrow.up"); Image(systemName: "arrow.up") }
        case .singleUp: Image(systemName: "arrow.up")
        case .fortyFiveUp: Image(systemName: "arrow.up.right")
        case .flat: Image(systemName: "arrow.right")
        case .fortyFiveDown: Image(systemName: "arrow.down.right")
        case .singleDown: Image(systemName: "arrow.down")
        case .doubleDown: HStack(spacing: -5) { Image(systemName: "arrow.down"); Image(systemName: "arrow.down") }
        case .none: EmptyView()
        }
    }

    private var numberSize: CGFloat { family == .systemSmall ? 24 : 28 }

    // "Dexcom G6" on the long widget, just "G6" on the small one; blank until the
    // app has written which sensor is selected.
    private var sensorLabel: String {
        guard !entry.model.isEmpty else { return "" }
        let t = SensorType(rawValue: entry.model)
        return family == .systemSmall ? (t?.shortName ?? entry.model) : (t?.displayName ?? entry.model)
    }

    private var header: some View {
        // .center (not .firstTextBaseline) so the glyphs sit in the true middle
        // of the row instead of riding low on the font's baseline, which is what
        // made the number look like it was hugging the graph with a gap above it.
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                if !sensorLabel.isEmpty {
                    Text(sensorLabel)
                        .font(.system(size: family == .systemSmall ? 11 : 13, weight: .semibold))
                        .foregroundColor(ink.opacity(0.8))
                }
                if !entry.ageText.isEmpty {
                    Text(entry.ageText)
                        .font(.system(size: family == .systemSmall ? 10 : 11, weight: entry.isOld ? .semibold : .regular))
                        .foregroundColor(ink.opacity(entry.isOld ? 1 : 0.65))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: 6) {
                Text(text).font(.system(size: numberSize, weight: .regular))
                arrow(entry.trend).font(.system(size: numberSize * 0.72, weight: .regular))
            }
            .foregroundColor(numberColor(entry.value))
            .fixedSize()
        }
        // Leading inset matches the trailing one so the sensor label clears the
        // rounded top-left corner instead of looking clipped by it.
        .padding(.leading, 10)
        .padding(.trailing, 10)
        // A fixed strip a bit taller than the number itself, centered within it,
        // so there's even breathing room above and below instead of all the
        // slack landing above the text.
        .frame(height: numberSize * 1.3)
    }

    var body: some View {
        // The small widget gets a little breathing room on the sides and bottom
        // so the graph and its labels don't look clipped. The medium (long) one
        // stays edge to edge, and the top stays tight on both.
        let small = family == .systemSmall
        VStack(spacing: 0) {
            header
            WidgetGraph(entry: entry, hours: entry.hours, dark: dark)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, small ? 6 : 0)
                .padding(.bottom, small ? 6 : 0)
        }
        .widgetBackground(dark ? Color.black : Color.white)
    }
}

// Background that adopts the containerBackground API on iOS 17+.
extension View {
    @ViewBuilder func widgetBackground(_ color: Color) -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            self.containerBackground(color, for: .widget)
        } else {
            self.background(color)
        }
    }
}

struct GlucoseWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "GlucoseWidget",
                               intent: GlucoseWidgetConfig.self,
                               provider: GlucoseWidgetProvider()) { entry in
            GlucoseWidgetView(entry: entry)
        }
        .configurationDisplayName("Gluco")
        .description("Your glucose and trend graph. Pick a 1, 3, 6, 12, or 24 hour window.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

@main
struct GlucoseWidgetBundle: WidgetBundle {
    var body: some Widget {
        GlucoseWidget()
        GlucoseLiveActivity()
    }
}
