import SwiftUI

/// The Dexcom G6-style watch face: dark only, blue number and arrow, the
/// olive / navy / red graph. Swipe left or right to cycle the scale; it wraps
/// so you can keep swiping one way through all of them.
struct WatchRootView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var settings: AppSettings

    @State private var hours: Double = 3
    private let ranges: [Double] = [1, 3, 6, 12, 24]

    private let blue = Color(red: 0.45, green: 0.68, blue: 1.0)

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Dexcom \(settings.sensorType.rawValue)")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(blue)

            if let r = store.latest {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(r.value)")
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                    Text(arrow(r.trend))
                        .font(.system(size: 26, weight: .bold))
                }
                .foregroundColor(blue)
                Text("mg/dL")
                    .font(.system(size: 13))
                    .foregroundColor(blue)
            } else {
                Text("--")
                    .font(.system(size: 42, weight: .bold))
                    .foregroundColor(blue)
            }

            WatchTrendGraph(readings: store.readings(within: hours),
                            hours: hours,
                            now: store.now,
                            settings: settings,
                            scaleLabel: "\(Int(hours))HR")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.black.ignoresSafeArea())
        .gesture(
            DragGesture(minimumDistance: 18)
                .onEnded { v in
                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                    cycle(widen: v.translation.width < 0)
                }
        )
    }

    private func cycle(widen: Bool) {
        guard let i = ranges.firstIndex(of: hours) else { hours = 3; return }
        let n = ranges.count
        let next = widen ? (i + 1) % n : (i - 1 + n) % n
        withAnimation(.easeInOut(duration: 0.2)) { hours = ranges[next] }
    }

    private func arrow(_ t: TrendDirection) -> String {
        switch t {
        case .doubleUp: return "⇈"
        case .singleUp: return "↑"
        case .fortyFiveUp: return "↗"
        case .flat: return "→"
        case .fortyFiveDown: return "↘"
        case .singleDown: return "↓"
        case .doubleDown: return "⇊"
        case .none: return ""
        }
    }
}
