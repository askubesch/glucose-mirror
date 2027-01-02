import SwiftUI

struct TransmitterView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var controller: CGMController
    @State private var confirmStart = false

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
                        confirmStart = true
                    } label: {
                        Text("Start new sensor")
                    }
                    .disabled(controller.connectedInput != .g6 || !G6SensorCode.isValid(settings.g6SensorCode))
                    .confirmationDialog("Start a new sensor session?", isPresented: $confirmStart, titleVisibility: .visible) {
                        Button("Start new sensor", role: .destructive) {
                            controller.startNewG6Session(code: settings.g6SensorCode)
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This ends any session now running on the transmitter and begins a 2-hour warmup.")
                    }
                } header: {
                    Text("Start a new sensor")
                } footer: {
                    Text("Apply the new sensor, enter its 4-digit code, then tap Start new sensor. The button turns on when G6 is connected and the code is a valid G6 code. The code is sent to the transmitter to calibrate the sensor. Warmup is about 2 hours. Watch the Bluetooth log below for the start response.")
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
