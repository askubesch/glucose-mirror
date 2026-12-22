import SwiftUI

/// Each alert is set on its own screen: its level, whether it's on, and its own
/// style (sound or vibrate) and which sound. Low and High also set the in-range
/// band on the graph, so their level stays editable even when the alert is off.
struct AlertsView: View {
    @EnvironmentObject var settings: AppSettings
    private var masterOn: Bool { settings.alertsEnabled }

    var body: some View {
        List {
            Section(footer: Text("Master switch. With it on, any alert below that is also on beeps when the phone is not silenced. On a sideloaded app it can't override silent mode or a Focus, so keep using the watch to see your number.")) {
                Toggle("Alerts", isOn: $settings.alertsEnabled)
            }

            Section(footer: Text("Tap an alert to set its level, and its own sound or vibration. Low and High also set the in-range band on the graph.")) {
                row("Urgent Low", $settings.urgentLow, $settings.urgentLowOn, $settings.urgentLowStyle, $settings.urgentLowSound)
                row("Low", $settings.low, $settings.lowOn, $settings.lowStyle, $settings.lowSound)
                row("High", $settings.high, $settings.highOn, $settings.highStyle, $settings.highSound)
                row("Urgent High", $settings.urgentHigh, $settings.urgentHighOn, $settings.urgentHighStyle, $settings.urgentHighSound)
            }
            .disabled(!masterOn)
            .opacity(masterOn ? 1 : 0.4)
        }
        .navigationTitle("Alerts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, _ value: Binding<Int>, _ on: Binding<Bool>,
                     _ style: Binding<String>, _ sound: Binding<String>) -> some View {
        NavigationLink {
            AlertDetailView(title: title, value: value, on: on, style: style, sound: sound)
        } label: {
            HStack(spacing: 10) {
                Text(title)
                Spacer()
                Text("\(value.wrappedValue) mg/dL").foregroundColor(.secondary)
                Text(on.wrappedValue ? "On" : "Off")
                    .font(.footnote)
                    .foregroundColor(on.wrappedValue ? Color(red: 0.30, green: 0.70, blue: 0.30) : .secondary)
            }
        }
    }
}

struct AlertDetailView: View {
    let title: String
    @Binding var value: Int
    @Binding var on: Bool
    @Binding var style: String
    @Binding var sound: String

    private let sounds = ["High Alert", "Low Alert"]

    var body: some View {
        List {
            Section {
                Toggle("Alert me", isOn: $on)
            }

            Section("Level") {
                HStack {
                    Text("Alert at")
                    Spacer()
                    TextField("", value: $value, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .frame(width: 70)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.22)))
                    Text("mg/dL").foregroundColor(.secondary)
                }
            }

            Section("Alert Style") {
                Picker("Type", selection: $style) {
                    Text("Sound").tag("sound")
                    Text("Vibrate only").tag("vibrate")
                }
                if style == "sound" {
                    Picker("Sound", selection: $sound) {
                        ForEach(sounds, id: \.self) { Text($0).tag($0) }
                    }
                    .onChange(of: sound) { SoundPlayer.play($0) }
                    Button { SoundPlayer.play(sound) } label: {
                        Label("Play \(sound)", systemImage: "play.circle")
                    }
                }
            }
            .disabled(!on)
            .opacity(on ? 1 : 0.4)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
