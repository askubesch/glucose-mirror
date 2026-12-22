import SwiftUI

/// Choose G6 or G7 and enter the pairing detail. In v1 this stores the choice;
/// the real Bluetooth pairing hooks in here next.
struct PairView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var selected: SensorType = .g6
    @State private var code: String = ""

    var body: some View {
        List {
            Section("Sensor") {
                Picker("Sensor", selection: $selected) {
                    ForEach(SensorType.allCases) { Text("Dexcom \($0.rawValue)").tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section(footer: Text(selected.pairingHint)) {
                TextField(selected == .g6 ? "Transmitter SN" : "Sensor code", text: $code)
                    .textInputAutocapitalization(.characters)
                    .disableAutocorrection(true)
            }

            Section {
                Button("Save") {
                    settings.sensorType = selected
                    settings.transmitterID = code
                }
                .disabled(code.isEmpty)
            }
        }
        .navigationTitle("Pair New")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { selected = settings.sensorType }
    }
}
