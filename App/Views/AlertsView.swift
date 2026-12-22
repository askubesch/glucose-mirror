import SwiftUI

/// These thresholds draw the graph bands and, in dark mode, set the
/// green / yellow / red dot and number colors. Values are typed in.
struct AlertsView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        List {
            Section(footer: Text("With this on, the phone beeps on a Low or High when it is not silenced. It cannot override silent mode or a Focus on a sideloaded app, so keep using the watch to see your number.")) {
                Toggle("Alerts", isOn: $settings.alertsEnabled)
            }

            Section(footer: Text("Low and High set the in-range band, shown green in dark mode. Below Urgent Low or above Urgent High shows red; anything between the band and those cutoffs shows yellow.")) {
                field("Urgent Low", value: $settings.urgentLow)
                field("Low", value: $settings.low)
                field("High", value: $settings.high)
                field("Urgent High", value: $settings.urgentHigh)
            }
        }
        .navigationTitle("Alerts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func field(_ title: String, value: Binding<Int>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("", value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 70)
            Text("mg/dL").foregroundColor(.secondary)
        }
    }
}
