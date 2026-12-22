import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var settings: AppSettings

    @State private var hours: Double = 3
    @State private var showLandscape = false
    private let ranges: [Double] = [1, 3, 6, 12, 24]

    private var dark: Bool { settings.darkMode }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                topBar
                teardropBlock
                rangePicker
                graph
                bottomRows
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background(dark).ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .fullScreenCover(isPresented: $showLandscape) {
            LandscapeGraphView(hours: $hours)
                .environmentObject(store)
                .environmentObject(settings)
        }
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .center, spacing: 12) {
                NavigationLink { ShareView() } label: {
                    VStack(spacing: 1) {
                        ShareGlyph(color: .blue)
                        Text("Share").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.blue)
                }
                NavigationLink { AlertsView() } label: {
                    Image(systemName: settings.alertsEnabled ? "bell.fill" : "bell.slash.fill")
                        .font(.system(size: 22))
                        .foregroundColor(.blue)
                }
            }
            Spacer()
            Button {
                withAnimation { settings.darkMode.toggle() }
            } label: {
                Image(systemName: dark ? "sun.max.fill" : "moon.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(Theme.secondaryText(dark))
                    .padding(6)
            }
            .accessibilityLabel(dark ? "Switch to light mode" : "Switch to dark mode")
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var teardropBlock: some View {
        if let r = store.latest {
            VStack(spacing: 6) {
                TeardropView(value: r.value,
                             trend: r.trend,
                             ringColor: ringColor(r.value),
                             numberColor: numberColor(r.value),
                             stale: store.isStale,
                             dark: dark)
                Text(store.ageLabel)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(store.isStale ? Theme.tint(.low) : Theme.secondaryText(dark))
            }
        } else {
            VStack(spacing: 6) {
                TeardropView(value: 0, trend: .none,
                             ringColor: Theme.tint(.inRange),
                             numberColor: Theme.secondaryText(dark),
                             stale: true, dark: dark)
                Text("waiting for first reading")
                    .font(.system(size: 16))
                    .foregroundColor(Theme.secondaryText(dark))
            }
        }
    }

    private var rangePicker: some View {
        HStack(spacing: 0) {
            ForEach(ranges, id: \.self) { r in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { hours = r }
                } label: {
                    Text(label(for: r))
                        .font(.system(size: 15, weight: hours == r ? .semibold : .regular))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(hours == r ? Theme.background(dark) : Color.clear)
                                .shadow(color: hours == r ? .black.opacity(0.12) : .clear, radius: 2, y: 1)
                        )
                        .foregroundColor(Theme.primaryText(dark))
                }
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.innerDisc(dark)))
    }

    private var graph: some View {
        TrendGraph(readings: store.readings(within: hours),
                   hours: hours,
                   now: store.now,
                   settings: settings,
                   dark: dark)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { showLandscape = true }
            .gesture(
                DragGesture(minimumDistance: 24)
                    .onEnded { v in
                        guard abs(v.translation.width) > abs(v.translation.height) else { return }
                        step(widen: v.translation.width < 0)
                    }
            )
    }

    private var bottomRows: some View {
        VStack(spacing: 0) {
            navRow(icon: "chart.bar.fill", title: "Stats") { StatsView() }
            navRow(icon: "gearshape.fill", title: "Settings") { SettingsView() }
        }
    }

    private func navRow<Destination: View>(icon: String, title: String,
                                           @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink { destination() } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundColor(.blue)
                Text(title)
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(Theme.secondaryText(dark))
            }
            .font(.system(size: 18))
            .foregroundColor(Theme.primaryText(dark))
            .padding(.vertical, 12)
        }
        .overlay(Divider(), alignment: .top)
    }

    // Swipe left widens (more hours), swipe right tightens (fewer hours).
    // Wraps around so you can keep swiping one way through all the scales.
    private func step(widen: Bool) {
        guard let i = ranges.firstIndex(of: hours) else { hours = 3; return }
        let n = ranges.count
        let next = widen ? (i + 1) % n : (i - 1 + n) % n
        withAnimation(.easeInOut(duration: 0.2)) { hours = ranges[next] }
    }

    private var colored: Bool { dark && settings.colorByRange }

    private func ringColor(_ value: Int) -> Color {
        // Light mode and dark-without-color keep the G6 gray teardrop regardless of value.
        colored ? Theme.nightscout(for: value, settings: settings)
                : Color(red: 0.569, green: 0.569, blue: 0.584)   // #919195
    }
    private func numberColor(_ value: Int) -> Color {
        colored ? Theme.nightscout(for: value, settings: settings)
                : Theme.primaryText(false)
    }

    private func label(for r: Double) -> String {
        r == 1 ? "1 hr" : "\(Int(r)) hr"
    }
}
