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
                    ForEach(SensorType.dexcomCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section(footer: Text(selected.pairingHint)) {
                TextField(fieldLabel, text: $code)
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

    private var fieldLabel: String {
        switch selected {
        case .g4: return "Receiver serial"
        case .g6: return "Transmitter SN"
        case .g7: return "Sensor code"
        case .libre3plus: return "Sensor"
        }
    }
}
