import SwiftUI

/// Thresholds draw the graph bands and, in dark mode, set the green / yellow /
/// red colors. Each alert can be turned on or off on its own. When the master
/// Alerts switch is off, the per-alert toggles and sound options grey out.
struct AlertsView: View {
    @EnvironmentObject var settings: AppSettings

    private let sounds = ["High Alert", "Low Alert"]

    private var masterOn: Bool { settings.alertsEnabled }

    var body: some View {
        List {
            Section(footer: Text("Master switch. With it on, any alert below that is also on beeps when the phone is not silenced. It cannot override silent mode or a Focus on a sideloaded app, so keep using the watch to see your number.")) {
                Toggle("Alerts", isOn: $settings.alertsEnabled)
            }

            Section(footer: Text("Low and High set the in-range band, shown green in dark mode. Below Urgent Low or above Urgent High shows red; anything between the band and those cutoffs shows yellow. The numbers stay editable even with the master off, since they draw the bands.")) {
                row("Urgent Low", value: $settings.urgentLow, on: $settings.urgentLowOn)
                row("Low", value: $settings.low, on: $settings.lowOn)
                row("High", value: $settings.high, on: $settings.highOn)
                row("Urgent High", value: $settings.urgentHigh, on: $settings.urgentHighOn)
            }

            Section("Alert Style") {
                Picker("Type", selection: $settings.alertStyle) {
                    Text("Sound").tag("sound")
                    Text("Vibrate only").tag("vibrate")
                }
                if settings.alertStyle == "sound" {
                    Picker("Sound", selection: $settings.alertSound) {
                        ForEach(sounds, id: \.self) { Text($0).tag($0) }
                    }
                    .onChange(of: settings.alertSound) { SoundPlayer.play($0) }
                    Button {
                        SoundPlayer.play(settings.alertSound)
                    } label: {
                        Label("Play \(settings.alertSound)", systemImage: "play.circle")
                    }
                }
            }
            .disabled(!masterOn)
            .opacity(masterOn ? 1 : 0.4)
        }
        .navigationTitle("Alerts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, value: Binding<Int>, on: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Text(title)
            Spacer()
            TextField("", value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .frame(width: 60)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.22)))
            Text("mg/dL").foregroundColor(.secondary).font(.footnote)
            Toggle("", isOn: on)
                .labelsHidden()
                .disabled(!masterOn)
                .opacity(masterOn ? 1 : 0.4)
        }
    }
}
