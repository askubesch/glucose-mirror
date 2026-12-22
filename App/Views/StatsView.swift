import SwiftUI

struct StatsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: GlucoseStore

    @State private var days: Int = 1
    @State private var readings: [GlucoseReading] = []
    @State private var loading = false

    private let periods: [Int] = [1, 2, 3, 4, 5, 6, 7, 14, 30]

    private let cVeryHigh = Color(red: 0.95, green: 0.60, blue: 0.12)
    private let cHigh = Color(red: 0.95, green: 0.80, blue: 0.20)
    private let cInRange = Color(red: 0.30, green: 0.75, blue: 0.30)
    private let cLow = Color(red: 0.90, green: 0.32, blue: 0.32)
    private let cVeryLow = Color(red: 0.80, green: 0.12, blue: 0.12)

    var body: some View {
        List {
            Section {
                periodPicker
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }

            if loading && readings.isEmpty {
                Section { HStack { Spacer(); ProgressView(); Spacer() } }
            } else if windowReadings.isEmpty {
                Section { Text("No data for this range yet.").foregroundColor(.secondary) }
            } else {
                glucoseSection
                timeInRangeSection
            }
        }
        .navigationTitle("Stats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    withAnimation { settings.darkMode.toggle() }
                } label: {
                    Image(systemName: settings.darkMode ? "sun.max.fill" : "moon.fill")
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: days) { _ in load() }
    }

    private var periodPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(periods, id: \.self) { d in
                    Button { days = d } label: {
                        Text(d == 1 ? "24h" : "\(d)d")
                            .font(.system(size: 15, weight: days == d ? .semibold : .regular))
                            .padding(.vertical, 7).padding(.horizontal, 14)
                            .background(Capsule().fill(days == d ? Color.accentColor : Color.gray.opacity(0.25)))
                            .foregroundColor(days == d ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private var glucoseSection: some View {
        Section("Glucose") {
            Text("Average Glucose").font(.subheadline).foregroundColor(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(mean.rounded()))").font(.system(size: 46, weight: .bold))
                Text("mg/dL").foregroundColor(.secondary)
            }
            HStack {
                statBlock("Std Deviation", "\(Int(sd.rounded()))", "mg/dL")
                Spacer()
                statBlock("GMI", String(format: "%.1f%%", gmi), "")
                Spacer()
                statBlock("Readings", "\(windowReadings.count)", "")
            }
        }
    }

    private var timeInRangeSection: some View {
        Section("Time in Range") {
            HStack(alignment: .center, spacing: 18) {
                tirBar
                VStack(alignment: .leading, spacing: 7) {
                    tirRow("Very High", pct(.veryHigh), cVeryHigh, bold: false)
                    tirRow("High", pct(.high), cHigh, bold: false)
                    tirRow("In Range", pct(.inRange), cInRange, bold: true)
                    tirRow("Low", pct(.low), cLow, bold: false)
                    tirRow("Very Low", pct(.veryLow), cVeryLow, bold: false)
                }
                Spacer()
            }
            .padding(.vertical, 4)
            LabeledRow(title: "Target Range", value: "\(settings.low)–\(settings.high) mg/dL")
        }
    }

    private var tirBar: some View {
        VStack(spacing: 0) {
            seg(pct(.veryHigh), cVeryHigh)
            seg(pct(.high), cHigh)
            seg(pct(.inRange), cInRange)
            seg(pct(.low), cLow)
            seg(pct(.veryLow), cVeryLow)
        }
        .frame(width: 26, height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func seg(_ p: Double, _ c: Color) -> some View {
        Rectangle().fill(c).frame(height: max(0, CGFloat(p / 100) * 150))
    }

    private func tirRow(_ label: String, _ p: Double, _ c: Color, bold: Bool) -> some View {
        HStack(spacing: 6) {
            Text("\(Int(p.rounded()))%").monospacedDigit()
            Text(label)
            Spacer()
        }
        .font(.system(size: bold ? 17 : 15, weight: bold ? .bold : .regular))
        .foregroundColor(c)
    }

    private func statBlock(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundColor(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.system(size: 24, weight: .bold))
                if !unit.isEmpty { Text(unit).font(.caption).foregroundColor(.secondary) }
            }
        }
    }

    // MARK: data

    private func load() {
        let url = settings.nightscoutURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if url.isEmpty {
            readings = store.readings
            return
        }
        loading = true
        NightscoutSource.fetchHistory(base: url, token: settings.nightscoutToken,
                                      count: days * 288) { r in
            readings = r
            loading = false
        }
    }

    private var windowReadings: [GlucoseReading] {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        return readings.filter { $0.date >= cutoff }
    }

    private var vals: [Double] { windowReadings.map { Double($0.value) } }
    private var mean: Double { vals.isEmpty ? 0 : vals.reduce(0, +) / Double(vals.count) }
    private var sd: Double {
        guard vals.count > 1 else { return 0 }
        let m = mean
        return (vals.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(vals.count)).squareRoot()
    }
    private var gmi: Double { 3.31 + 0.02392 * mean }

    private enum Band { case veryLow, low, inRange, high, veryHigh }
    private func pct(_ b: Band) -> Double {
        guard !vals.isEmpty else { return 0 }
        let n = vals.filter { v in
            switch b {
            case .veryLow: return v < Double(settings.urgentLow)
            case .low: return v >= Double(settings.urgentLow) && v < Double(settings.low)
            case .inRange: return v >= Double(settings.low) && v <= Double(settings.high)
            case .high: return v > Double(settings.high) && v <= Double(settings.urgentHigh)
            case .veryHigh: return v > Double(settings.urgentHigh)
            }
        }.count
        return Double(n) / Double(vals.count) * 100
    }
}
