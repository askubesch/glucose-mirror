import SwiftUI

struct TransmitterView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var controller: CGMController

    var body: some View {
        List {
            LabeledRow(title: "Sensor", value: settings.sensorType.displayName)
            LabeledRow(title: "SN", value: settings.transmitterID.isEmpty ? "Not set" : settings.transmitterID)
            LabeledRow(title: "Connection",
                       value: controller.status.isEmpty ? "Idle" : controller.status)

            if settings.sensorType == .g6 && !settings.transmitterID.isEmpty {
                Section {
                    TextField("Sensor code (4 digits)", text: $settings.g6SensorCode)
                        .keyboardType(.numberPad)
                    Button {
                        controller.startNewG6Session()
                    } label: {
                        Text("Start new sensor")
                    }
                } header: {
                    Text("Start a new sensor")
                } footer: {
                    Text("Apply the new sensor, enter its 4-digit code, then tap Start new sensor. The transmitter runs about a 2-hour warmup. Watch the Bluetooth log below for the start response.")
                }
            }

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
