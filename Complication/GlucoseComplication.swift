import WidgetKit
import SwiftUI

/// Watch complications showing the latest glucose and trend. Supports the
/// circular (center/middle) and corner families, plus inline. Reads the latest
/// reading from the shared App Group that the watch app writes.
struct GlucoseEntry: TimelineEntry {
    let date: Date
    let value: Int?
    let trend: TrendDirection
}

struct GlucoseProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlucoseEntry {
        GlucoseEntry(date: Date(), value: 120, trend: .flat)
    }
    func getSnapshot(in context: Context, completion: @escaping (GlucoseEntry) -> Void) {
        completion(current())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<GlucoseEntry>) -> Void) {
        let entry = current()
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(300))))
    }
    private func current() -> GlucoseEntry {
        if let r = GlucoseShare.load() {
            return GlucoseEntry(date: r.date, value: r.value, trend: r.trend)
        }
        return GlucoseEntry(date: Date(), value: nil, trend: .none)
    }
}

private func arrowSymbol(_ t: TrendDirection) -> String {
    switch t {
    case .doubleUp: return "arrow.up"
    case .singleUp: return "arrow.up"
    case .fortyFiveUp: return "arrow.up.right"
    case .flat: return "arrow.right"
    case .fortyFiveDown: return "arrow.down.right"
    case .singleDown: return "arrow.down"
    case .doubleDown: return "arrow.down"
    case .none: return ""
    }
}

struct GlucoseComplicationView: View {
    @Environment(\.widgetFamily) var family
    var entry: GlucoseEntry

    private var text: String { entry.value.map { "\($0)" } ?? "--" }

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: -2) {
                Text(text).font(.system(size: 22, weight: .bold)).minimumScaleFactor(0.6)
                if entry.trend != .none {
                    Image(systemName: arrowSymbol(entry.trend)).font(.system(size: 11, weight: .bold))
                }
            }
            .containerBackground(.clear, for: .widget)
        case .accessoryCorner:
            Text(text)
                .font(.system(size: 20, weight: .semibold))
                .widgetLabel("mg/dL")
                .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            HStack(spacing: 5) {
                Text(text).font(.system(size: 26, weight: .bold))
                if entry.trend != .none {
                    Image(systemName: arrowSymbol(entry.trend)).font(.system(size: 15, weight: .bold))
                }
                Text("mg/dL").font(.system(size: 13)).foregroundColor(.secondary)
                Spacer(minLength: 0)
            }
            .containerBackground(.clear, for: .widget)
        case .accessoryInline:
            if entry.trend != .none {
                Label("\(text) mg/dL", systemImage: arrowSymbol(entry.trend))
            } else {
                Text("\(text) mg/dL")
            }
        default:
            Text(text).containerBackground(.clear, for: .widget)
        }
    }
}

@main
struct GlucoseComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlucoseComplication", provider: GlucoseProvider()) { entry in
            GlucoseComplicationView(entry: entry)
        }
        .configurationDisplayName("Glucose")
        .description("Your latest glucose and trend.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
