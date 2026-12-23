import SwiftUI

struct TransmitterView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var controller: CGMController

    var body: some View {
        List {
            LabeledRow(title: "Sensor", value: "Dexcom \(settings.sensorType.rawValue)")
            LabeledRow(title: "SN", value: settings.transmitterID.isEmpty ? "Not set" : settings.transmitterID)
            LabeledRow(title: "Connection",
                       value: controller.status.isEmpty ? "Idle" : controller.status)

            if !settings.transmitterID.isEmpty {
                Section(footer: Text("Clears the paired sensor so the app can use Nightscout or Dexcom Share instead.")) {
                    Button(role: .destructive) {
                        settings.transmitterID = ""
                    } label: {
                        Text("Disconnect this sensor")
                    }
                }
            }

            if !controller.log.isEmpty {
                Section("Bluetooth log") {
                    ForEach(Array(controller.log.enumerated().reversed()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Transmitter")
        .navigationBarTitleDisplayMode(.inline)
    }
}
