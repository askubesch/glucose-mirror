import SwiftUI

struct TransmitterView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        List {
            LabeledRow(title: "Sensor", value: "Dexcom \(settings.sensorType.rawValue)")
            LabeledRow(title: "SN", value: settings.transmitterID.isEmpty ? "Simulator" : settings.transmitterID)
            LabeledRow(title: "Connection", value: "Simulated feed")
        }
        .navigationTitle("Transmitter")
        .navigationBarTitleDisplayMode(.inline)
    }
}
