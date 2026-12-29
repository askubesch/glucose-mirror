import SwiftUI

/// The Dexcom G6 watch face: black background, gray "Dexcom Gx" label that
/// follows the active sensor, a plain-sans number that is white in range,
/// yellow when high, red when low, a thin trend arrow, and a tall graph that
/// fills the bottom of the screen edge to edge. Swipe to cycle the time scale.
struct WatchRootView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var settings: AppSettings

    @State private var hours: Double = 1
    @State private var revertWork: DispatchWorkItem?
    private let ranges: [Double] = [1, 3, 6, 12, 24]
    private let revertDelay: TimeInterval = 3600   // a wider view stays an hour before returning to 1HR

    private let label = Color(white: 0.62)
    private let high = Color(red: 0.98, green: 0.82, blue: 0.10)
    private let low  = Color(red: 0.90, green: 0.22, blue: 0.22)

    private func numberColor(_ v: Int) -> Color {
        if v >= settings.high { return high }
        if v <= settings.low { return low }
        return .white
    }

    var body: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 8) {
                // Compact top cluster: no blank lines between the clock, the label,
                // the number and mg/dL. Negative spacing cancels the font's leading.
                VStack(alignment: .leading, spacing: -4) {
                    Text(SensorType(rawValue: settings.sensorLabel)?.displayName ?? settings.sensorLabel)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(label)
                        .frame(maxWidth: .infinity, alignment: .trailing)

                    if let r = store.latest {
                        HStack(alignment: .center, spacing: 6) {
                            Text("\(r.value)")
                                .font(.system(size: 38, weight: .regular))
                            trendArrow(r.trend)
                                .font(.system(size: 30, weight: .regular))
                        }
                        .foregroundColor(numberColor(r.value))
                        Text("mg/dL")
                            .font(.system(size: 11))
                            .foregroundColor(.white)
                    } else {
                        Text("---")
                            .font(.system(size: 38, weight: .medium))
                            .foregroundColor(label)
                        Text("No data yet")
                            .font(.system(size: 12))
                            .foregroundColor(label)
                    }
                }

                // Graph fills everything below the cluster, pushing it up.
                WatchTrendGraph(readings: store.readings(within: hours),
                                hours: hours,
                                now: store.now,
                                settings: settings,
                                scaleLabel: "\(Int(hours))HR")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 4)
            .padding(.top, -16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea(edges: .bottom)
        .onAppear { hours = openingHours }
        .gesture(
            DragGesture(minimumDistance: 18)
                .onEnded { v in
                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                    cycle(widen: v.translation.width < 0)
                }
        )
    }

    // The scale the app opens on: the chosen default, or the last one viewed
    // when the default is set to "Last used" (watchDefaultHours == 0).
    private var openingHours: Double {
        settings.watchDefaultHours == 0 ? Double(settings.lastWatchHours)
                                        : Double(settings.watchDefaultHours)
    }

    private func cycle(widen: Bool) {
        guard let i = ranges.firstIndex(of: hours) else { hours = openingHours; return }
        let n = ranges.count
        let next = widen ? (i + 1) % n : (i - 1 + n) % n
        withAnimation(.easeInOut(duration: 0.2)) { hours = ranges[next] }
        settings.lastWatchHours = Int(ranges[next])
        scheduleRevert()
    }

    // With a fixed default, hold a changed view for an hour then slide back to
    // that default; the timer is armed once on leaving it and is NOT restarted
    // by later swipes. With "Last used" there is no revert.
    private func scheduleRevert() {
        let target = Double(settings.watchDefaultHours)
        if settings.watchDefaultHours == 0 { revertWork?.cancel(); revertWork = nil; return }
        if hours == target { revertWork?.cancel(); revertWork = nil; return }
        guard revertWork == nil else { return }
        let work = DispatchWorkItem {
            withAnimation(.easeInOut(duration: 0.3)) { hours = target }
            settings.lastWatchHours = Int(target)
            revertWork = nil
        }
        revertWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + revertDelay, execute: work)
    }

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
