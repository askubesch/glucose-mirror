import SwiftUI

struct StatsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: GlucoseStore

    @State private var days: Int = 1
    @State private var readings: [GlucoseReading] = []
    @State private var loading = false
    @State private var editingTarget = false
    @State private var editLow: Int = 70
    @State private var editHigh: Int = 150

    private let periods: [Int] = [1, 2, 3, 4, 5, 6, 7, 14, 30, 60, 90]

    // In range green; slightly high / low yellow; very high / very low red.
    private let cVeryHigh = Color(red: 0.88, green: 0.19, blue: 0.19)   // red (top)
    private let cHigh = Color(red: 0.97, green: 0.80, blue: 0.18)       // yellow
    private let cInRange = Color(red: 0.30, green: 0.75, blue: 0.30)    // green
    private let cLow = Color(red: 0.95, green: 0.47, blue: 0.47)        // light red
    private let cVeryLow = Color(red: 0.66, green: 0.03, blue: 0.07)    // dark red

    private var dark: Bool { settings.darkMode }
    private var cardBG: Color { Color(white: dark ? 0.12 : 0.955) }
    private var headerLine: Color { Color(white: dark ? 0.28 : 0.82) }
    private var screenBG: Color { Color(white: dark ? 0.0 : 1.0) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                periodPicker
                if !windowReadings.isEmpty {
                    Text(dateRangeText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if loading && readings.isEmpty {
                    ProgressView().padding(.top, 40)
                } else if windowReadings.isEmpty {
                    Text("No data for this range yet.")
                        .foregroundColor(.secondary).padding(.top, 40)
                } else {
                    glucoseCard
                    timeInRangeCard
                }
            }
            .padding(16)
        }
        .background(screenBG.ignoresSafeArea())
        .navigationTitle("Stats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    withAnimation { settings.darkMode.toggle() }
                } label: {
                    Image(systemName: dark ? "sun.max.fill" : "moon.fill")
                }
            }
        }
        .sheet(isPresented: $editingTarget) { targetRangeEditor }
        .onAppear(perform: load)
        .onChange(of: days) { _ in load() }
    }

    // MARK: cards

    private func card<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 18, weight: .semibold))
            Rectangle().fill(headerLine).frame(height: 1)
                .padding(.top, 10).padding(.bottom, 16)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(cardBG))
    }

    private var glucoseCard: some View {
        card("Glucose") {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Average Glucose")
                        .font(.system(size: 14, weight: .medium)).foregroundColor(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(Int(mean.rounded()))").font(.system(size: 32, weight: .bold))
                        Text("mg/dL").font(.system(size: 15, weight: .medium)).foregroundColor(.secondary)
                    }
                }
                HStack(alignment: .top) {
                    statBlock("Std Deviation", "\(Int(sd.rounded()))", "mg/dL")
                    Spacer()
                    statBlock("GMI", String(format: "%.1f%%", gmi), "")
                    Spacer()
                    statBlock("Readings", "\(windowReadings.count)", "")
                }
            }
        }
    }

    private var timeInRangeCard: some View {
        card("Time in Range") {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(Int(pct(.inRange).rounded()))%")
                        .font(.system(size: 28, weight: .bold)).foregroundColor(.primary)
                    Text("In Range").font(.system(size: 16, weight: .semibold)).foregroundColor(.primary)
                    Spacer()
                    if let d = inRangeDelta {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(d >= 0 ? "▲ \(Int(d.rounded()))%" : "▼ \(Int(abs(d).rounded()))%")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.primary)
                            Text("vs prior \(days)d")
                                .font(.system(size: 11)).foregroundColor(.secondary)
                        }
                    }
                }

                HStack(alignment: .center, spacing: 18) {
                    tirBar
                    VStack(alignment: .leading, spacing: 2) {
                        tirRow("Very High", pct(.veryHigh), cVeryHigh, bold: false)
                        tirRow("High", pct(.high), cHigh, bold: false)
                        tirRow("In Range", pct(.inRange), cInRange, bold: true)
                        tirRow("Low", pct(.low), cLow, bold: false)
                        tirRow("Very Low", pct(.veryLow), cVeryLow, bold: false)
                    }
                    Spacer()
                }

                Rectangle().fill(headerLine).frame(height: 1)
                Button {
                    editLow = settings.low
                    editHigh = settings.high
                    editingTarget = true
                } label: {
                    HStack {
                        Text("Target Range")
                            .font(.system(size: 14, weight: .medium)).foregroundColor(.secondary)
                        Spacer()
                        Text("\(settings.low)–\(settings.high) mg/dL")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.primary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    // Tapping Target Range edits the Low and High numbers, which are the same
    // Low and High alarm thresholds. Very Low and Very High are left untouched.
    private var targetRangeEditor: some View {
        NavigationView {
            Form {
                Section(header: Text("Target Range"),
                        footer: Text("These are your Low and High alarm levels. Very Low and Very High don't change.")) {
                    HStack {
                        Text("Low")
                        Spacer()
                        TextField("Low", value: $editLow, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                        Text("mg/dL").foregroundColor(.secondary)
                    }
                    HStack {
                        Text("High")
                        Spacer()
                        TextField("High", value: $editHigh, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                        Text("mg/dL").foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Target Range")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { editingTarget = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let lo = max(settings.urgentLow + 1, min(editLow, settings.urgentHigh - 2))
                        let hi = max(lo + 1, min(editHigh, settings.urgentHigh - 1))
                        settings.low = lo
                        settings.high = hi
                        editingTarget = false
                    }
                }
            }
        }
    }

    // Stacked bar; thin gaps the color of the card separate the segments.
    private var tirBar: some View {
        let segs: [(Double, Color)] = [
            (pct(.veryHigh), cVeryHigh), (pct(.high), cHigh), (pct(.inRange), cInRange),
            (pct(.low), cLow), (pct(.veryLow), cVeryLow)
        ].filter { $0.0 > 0 }
        let h: CGFloat = 116
        let gap: Color = dark ? .black : cardBG
        let gapH: CGFloat = 2
        let n = segs.count
        let availH = h - CGFloat(max(0, n - 1)) * gapH
        let minSeg: CGFloat = 4
        // Proportional heights with a visible floor, then trim any overflow from
        // the biggest segment so all five regions fit without clipping.
        var heights = segs.map { max(minSeg, CGFloat($0.0 / 100) * availH) }
        let over = heights.reduce(0, +) - availH
        if over > 0, let idx = heights.indices.max(by: { heights[$0] < heights[$1] }) {
            heights[idx] = max(minSeg, heights[idx] - over)
        }
        return VStack(spacing: 0) {
            ForEach(Array(segs.enumerated()), id: \.offset) { i, s in
                Rectangle().fill(s.1).frame(height: heights[i])
                if i < n - 1 {
                    Rectangle().fill(gap).frame(height: gapH)   // separator between segments
                }
            }
        }
        .frame(width: 58, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func tirRow(_ label: String, _ p: Double, _ c: Color, bold: Bool) -> some View {
        HStack(spacing: 6) {
            Text("\(Int(p.rounded()))%").monospacedDigit()
            Text(label)
            Spacer()
        }
        .font(.system(size: bold ? 20 : 15, weight: bold ? .bold : .regular))
        .foregroundColor(.primary)
    }

    private func statBlock(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundColor(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.system(size: 23, weight: .bold))
                if !unit.isEmpty { Text(unit).font(.system(size: 12)).foregroundColor(.secondary) }
            }
        }
    }

    // MARK: data

    private func load() {
        var url = settings.nightscoutURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if url == "https://" || url == "http://" { url = "" }
        if url.isEmpty {
            readings = store.readings
            return
        }
        loading = true
        // Fetch two windows' worth (current + prior, for the delta), bounded by date
        // so Nightscout returns the full span even for 60 and 90 day windows.
        let since = Date().addingTimeInterval(-Double(days) * 2 * 86400)
        NightscoutSource.fetchHistory(base: url, token: settings.nightscoutToken,
                                      count: days * 288 * 2 + 288, since: since) { r in
            readings = r
            loading = false
        }
    }

    private func readingsIn(_ start: Date, _ end: Date) -> [GlucoseReading] {
        readings.filter { $0.date >= start && $0.date < end }
    }

    private var windowReadings: [GlucoseReading] {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        return readings.filter { $0.date >= cutoff }
    }

    private var priorReadings: [GlucoseReading] {
        let now = Date()
        return readingsIn(now.addingTimeInterval(-Double(days) * 2 * 86400),
                          now.addingTimeInterval(-Double(days) * 86400))
    }

    private var dateRangeText: String {
        let f = DateFormatter(); f.dateFormat = "MMM d"
        let fy = DateFormatter(); fy.dateFormat = "MMM d, yyyy"
        let end = Date()
        let start = end.addingTimeInterval(-Double(days) * 86400)
        return "\(f.string(from: start)) – \(fy.string(from: end))"
    }

    private var vals: [Double] { windowReadings.map { Double($0.value) } }
    private var mean: Double { vals.isEmpty ? 0 : vals.reduce(0, +) / Double(vals.count) }
    private var sd: Double {
        guard vals.count > 1 else { return 0 }
        let m = mean
        return (vals.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(vals.count)).squareRoot()
    }
    private var gmi: Double { 3.31 + 0.02392 * mean }

    private var inRangeDelta: Double? {
        let prior = priorReadings.map { Double($0.value) }
        guard prior.count > 5 else { return nil }
        let pv = prior.filter { $0 >= Double(settings.low) && $0 <= Double(settings.high) }.count
        let priorPct = Double(pv) / Double(prior.count) * 100
        return pct(.inRange) - priorPct
    }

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

    private var periodPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(periods, id: \.self) { d in
                    Button { days = d } label: {
                        Text("\(d)d")
                            .font(.system(size: 15, weight: days == d ? .semibold : .regular))
                            .padding(.vertical, 7).padding(.horizontal, 14)
                            .background(Capsule().fill(days == d ? Color.accentColor : Color.gray.opacity(0.25)))
                            .foregroundColor(days == d ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }
}
