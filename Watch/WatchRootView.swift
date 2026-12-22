import SwiftUI

/// The Dexcom G6 watch face: black background, gray "Dexcom G6", a large number
/// that is white in range, yellow when high, red when low, a thin trend arrow,
/// and the dark graph. Swipe left or right to cycle the time scale; it wraps.
struct WatchRootView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var settings: AppSettings

    @State private var hours: Double = 3
    private let ranges: [Double] = [1, 3, 6, 12, 24]

    private let label = Color(white: 0.62)          // "Dexcom G6"
    private let high = Color(red: 0.98, green: 0.82, blue: 0.10)
    private let low  = Color(red: 0.90, green: 0.22, blue: 0.22)

    private func numberColor(_ v: Int) -> Color {
        if v >= settings.high { return high }
        if v <= settings.low { return low }
        return .white
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Dexcom \(settings.sensorType.rawValue)")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(label)

            if let r = store.latest {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(r.value)")
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                    trendArrow(r.trend)
                        .font(.system(size: 24, weight: .semibold))
                }
                .foregroundColor(numberColor(r.value))
                Text("mg/dL")
                    .font(.system(size: 13))
                    .foregroundColor(label)
            } else {
                Text("--")
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text("mg/dL")
                    .font(.system(size: 13))
                    .foregroundColor(label)
            }

            WatchTrendGraph(readings: store.readings(within: hours),
                            hours: hours,
                            now: store.now,
                            settings: settings,
                            scaleLabel: "\(Int(hours))HR")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 3)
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

    /// Thin arrows like the real watch app. Double shows two arrows together.
    @ViewBuilder private func trendArrow(_ t: TrendDirection) -> some View {
        switch t {
        case .doubleUp:
            HStack(spacing: -4) { Image(systemName: "arrow.up"); Image(systemName: "arrow.up") }
        case .singleUp:      Image(systemName: "arrow.up")
        case .fortyFiveUp:   Image(systemName: "arrow.up.right")
        case .flat:          Image(systemName: "arrow.right")
        case .fortyFiveDown: Image(systemName: "arrow.down.right")
        case .singleDown:    Image(systemName: "arrow.down")
        case .doubleDown:
            HStack(spacing: -4) { Image(systemName: "arrow.down"); Image(systemName: "arrow.down") }
        case .none:          EmptyView()
        }
    }
}
