import ActivityKit
import WidgetKit
import SwiftUI

struct GlucoseLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GlucoseActivityAttributes.self) { context in
            lockScreen(context.state)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("\(context.state.value)").font(.title2.bold()).foregroundColor(color(context.state))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(arrow(context.state.trendRaw)).font(.title2).foregroundColor(.white)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(ageText(context.state.date)).font(.caption).foregroundColor(.secondary)
                }
            } compactLeading: {
                Text("\(context.state.value)").foregroundColor(color(context.state))
            } compactTrailing: {
                Text(arrow(context.state.trendRaw))
            } minimal: {
                Text("\(context.state.value)").foregroundColor(color(context.state))
            }
        }
    }

    private func lockScreen(_ s: GlucoseActivityAttributes.ContentState) -> some View {
        HStack(spacing: 10) {
            Text("\(s.value)").font(.system(size: 34, weight: .bold)).foregroundColor(color(s))
            Text(arrow(s.trendRaw)).font(.title).foregroundColor(.white)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("Gluco").font(.caption).foregroundColor(.secondary)
                Text(ageText(s.date)).font(.caption2).foregroundColor(.secondary)
            }
        }
    }

    private func color(_ s: GlucoseActivityAttributes.ContentState) -> Color {
        if s.value >= s.high { return Color(red: 1.0, green: 0.85, blue: 0.0) }
        if s.value <= s.low  { return Color(red: 1.0, green: 0.2, blue: 0.2) }
        return .green
    }
    private func arrow(_ raw: String) -> String {
        switch TrendDirection(rawValue: raw) ?? .flat {
        case .doubleUp:      return "\u{21C8}"
        case .singleUp:      return "\u{2191}"
        case .fortyFiveUp:   return "\u{2197}"
        case .fortyFiveDown: return "\u{2198}"
        case .singleDown:    return "\u{2193}"
        case .doubleDown:    return "\u{21CA}"
        default:             return "\u{2192}"
        }
    }
    private func ageText(_ d: Date) -> String {
        let m = Int(max(0, Date().timeIntervalSince(d)) / 60)
        return m < 1 ? "now" : "\(m) min ago"
    }
}
