import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: GlucoseStore

    private let graphHeights = [250, 300, 350, 400]

    var body: some View {
        List {
            Section("Display") {
                Toggle("Dark Mode", isOn: $settings.darkMode)
                Picker("Graph Height", selection: $settings.graphHeight) {
                    ForEach(graphHeights, id: \.self) { Text("\($0) mg/dL").tag($0) }
                }
            }

            Section("CGM") {
                NavigationLink { AlertsView() } label: {
                    LabeledRow(title: "Alerts", value: "")
                }
                NavigationLink { PairView() } label: {
                    LabeledRow(title: "Pair New Sensor", value: settings.sensorType.rawValue)
                }
                NavigationLink { TransmitterView() } label: {
                    LabeledRow(title: "Transmitter",
                               value: settings.transmitterID.isEmpty ? "Simulator" : settings.transmitterID)
                }
                LabeledRow(title: "Insertion Time", value: insertion)
                LabeledRow(title: "Sensor Expires", value: expiry)
                LabeledRow(title: "Last Calibration", value: "None")
            }

            Section("Support") {
                NavigationLink { AboutView() } label: { Text("About") }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var insertion: String {
        guard let first = store.readings.first?.date else { return "—" }
        return Self.fmt.string(from: first)
    }
    private var expiry: String {
        guard let first = store.readings.first?.date else { return "—" }
        let days: Double = settings.sensorType == .g6 ? 10 : 10.5
        return Self.fmt.string(from: first.addingTimeInterval(days * 86400))
    }
    static let fmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M/d/yy, h:mm a"; return f
    }()
}

struct LabeledRow: View {
    let title: String
    let value: String
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundColor(.secondary)
        }
    }
}

struct AboutView: View {
    var body: some View {
        List {
            LabeledRow(title: "App", value: "Gluco")
            LabeledRow(title: "Version", value: "1.0")
            Section {
                Text("A personal display for your own Dexcom sensor. Not a medical device. Confirm readings with a fingerstick before acting on them.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
