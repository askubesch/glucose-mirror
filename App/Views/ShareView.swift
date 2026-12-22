import SwiftUI

/// Dexcom Share screen. Real Share uploads readings to your followers over
/// the internet and turns on once the sensor is connected and you've signed
/// in to Dexcom Share. In this build it shows the screen and its true state.
struct ShareView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        List {
            Section(footer: Text("Real Dexcom Share uploads your readings to your followers over the internet. It goes live once your sensor is connected and you sign in to Dexcom Share.")) {
                Toggle("Sharing", isOn: $settings.sharingOn)
            }

            Section {
                LabeledRow(title: "Sharing status", value: settings.sharingOn ? "On" : "Off")
            }

            Section {
                connection
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .listRowBackground(Color.clear)
            }

            Section("Followers") {
                Text(settings.sharingOn ? "Managed in your Dexcom Share account" : "No followers")
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Dexcom Share")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var connection: some View {
        let on = settings.sharingOn
        let tint: Color = on ? Color(red: 0.36, green: 0.73, blue: 0.20) : Color(white: 0.6)
        return HStack(spacing: 10) {
            Image(systemName: "iphone")
                .font(.system(size: 30))
                .padding(10)
                .overlay(Circle().stroke(tint, lineWidth: 3))
            Capsule().fill(tint).frame(width: 70, height: 20)
                .overlay(Text("Internet").font(.system(size: 11, weight: .semibold)).foregroundColor(.white))
            Image(systemName: "cloud.fill")
                .font(.system(size: 30))
                .padding(10)
                .overlay(Circle().stroke(tint, lineWidth: 3))
        }
        .foregroundColor(Color(white: 0.3))
    }
}
