import SwiftUI

/// These thresholds draw the graph bands. No audible alarms are used,
/// matching how you run it.
struct AlertsView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        List {
            Section(footer: Text("High and Low set where the amber and pink bands fall on the graph. This build does not sound alarms.")) {
                Stepper(value: $settings.urgentLow, in: 55...80, step: 1) {
                    LabeledRow(title: "Urgent Low", value: "\(settings.urgentLow) mg/dL")
                }
                Stepper(value: $settings.low, in: 60...100, step: 1) {
                    LabeledRow(title: "Low", value: "\(settings.low) mg/dL")
                }
                Stepper(value: $settings.high, in: 120...300, step: 5) {
                    LabeledRow(title: "High", value: "\(settings.high) mg/dL")
                }
            }
        }
        .navigationTitle("Alerts")
        .navigationBarTitleDisplayMode(.inline)
    }
}
