import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var settings: AppSettings

    @State private var hours: Double = 3
    private let ranges: [Double] = [1, 3, 6, 12, 24]

    private var dark: Bool { settings.darkMode }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                topBar
                teardropBlock
                rangePicker
                graph
                Spacer(minLength: 4)
                settingsRow
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background(dark).ignoresSafeArea())
            .navigationBarHidden(true)
        }
    }

    private var topBar: some View {
        HStack {
            Spacer()
            Button {
                withAnimation { settings.darkMode.toggle() }
            } label: {
                Image(systemName: dark ? "sun.max.fill" : "moon.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(Theme.secondaryText(dark))
                    .padding(8)
            }
            .accessibilityLabel(dark ? "Switch to light mode" : "Switch to dark mode")
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var teardropBlock: some View {
        if let r = store.latest {
            let rangeState = Theme.range(for: r.value, settings: settings)
            VStack(spacing: 6) {
                TeardropView(value: r.value,
                             trend: r.trend,
                             tint: Theme.tint(rangeState),
                             stale: store.isStale,
                             dark: dark)
                Text(store.ageLabel)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(store.isStale ? Theme.tint(.low) : Theme.secondaryText(dark))
            }
        } else {
            VStack(spacing: 6) {
                TeardropView(value: 0, trend: .none, tint: Theme.tint(.inRange), stale: true, dark: dark)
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
        NavigationLink {
            GraphDetailView(startHours: hours)
        } label: {
            TrendGraph(readings: store.readings(within: hours),
                       hours: hours,
                       now: store.now,
                       settings: settings,
                       dark: dark)
                .frame(height: 300)
        }
        .buttonStyle(.plain)
    }

    private var settingsRow: some View {
        NavigationLink {
            SettingsView()
        } label: {
            HStack {
                Image(systemName: "gearshape.fill")
                Text("Settings")
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundColor(Theme.secondaryText(dark))
            }
            .font(.system(size: 18))
            .foregroundColor(Theme.primaryText(dark))
            .padding(.vertical, 12)
        }
        .overlay(Divider(), alignment: .top)
    }

    private func label(for r: Double) -> String {
        r == 1 ? "1 hr" : "\(Int(r)) hr"
    }
}
