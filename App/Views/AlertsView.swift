import SwiftUI

/// These thresholds draw the graph bands and, in dark mode, set the
/// green / yellow / red dot and number colors. No audible alarms are used.
struct AlertsView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        List {
            Section(footer: Text("With this on, the phone beeps on a Low or High when it is not silenced. It cannot override silent mode or a Focus on a sideloaded app, so keep using the watch to see your number.")) {
                Toggle("Alerts", isOn: $settings.alertsEnabled)
            }

            Section(footer: Text("Low and High set the in-range band, shown green in dark mode. Below Urgent Low or above Urgent High shows red; anything between the band and those cutoffs shows yellow.")) {
                Stepper(value: $settings.urgentLow, in: 40...80, step: 1) {
                    LabeledRow(title: "Urgent Low", value: "\(settings.urgentLow) mg/dL")
                }
                Stepper(value: $settings.low, in: 60...110, step: 1) {
                    LabeledRow(title: "Low", value: "\(settings.low) mg/dL")
                }
                Stepper(value: $settings.high, in: 120...300, step: 5) {
                    LabeledRow(title: "High", value: "\(settings.high) mg/dL")
                }
                Stepper(value: $settings.urgentHigh, in: 180...400, step: 5) {
                    LabeledRow(title: "Urgent High", value: "\(settings.urgentHigh) mg/dL")
                }
            }
        }
        .navigationTitle("Alerts")
        .navigationBarTitleDisplayMode(.inline)
    }
}
