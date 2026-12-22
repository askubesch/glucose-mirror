import SwiftUI

/// Thresholds draw the graph bands and, in dark mode, set the green / yellow /
/// red colors. Each alert can be turned on or off on its own. Values typed in.
struct AlertsView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        List {
            Section(footer: Text("Master switch. With it on, any alert below that is also on beeps when the phone is not silenced. It cannot override silent mode or a Focus on a sideloaded app, so keep using the watch to see your number.")) {
                Toggle("Alerts", isOn: $settings.alertsEnabled)
            }

            Section(footer: Text("Low and High set the in-range band, shown green in dark mode. Below Urgent Low or above Urgent High shows red; anything between the band and those cutoffs shows yellow. Turn each alert on or off on its own.")) {
                row("Urgent Low", value: $settings.urgentLow, on: $settings.urgentLowOn)
                row("Low", value: $settings.low, on: $settings.lowOn)
                row("High", value: $settings.high, on: $settings.highOn)
                row("Urgent High", value: $settings.urgentHigh, on: $settings.urgentHighOn)
            }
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
                .multilineTextAlignment(.trailing)
                .frame(width: 54)
            Text("mg/dL").foregroundColor(.secondary).font(.footnote)
            Toggle("", isOn: on).labelsHidden()
        }
    }
}
