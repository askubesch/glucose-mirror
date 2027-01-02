import SwiftUI

/// Each alert is set on its own screen: its level, whether it's on, and its own
/// style (sound or vibrate) and which sound. Low and High also set the in-range
/// band on the graph, so their level stays editable even when the alert is off.
struct AlertsView: View {
    @EnvironmentObject var settings: AppSettings
    private var masterOn: Bool { settings.alertsEnabled }

    var body: some View {
        List {
            Section(footer: Text("Master switch. With it on, any alert below that is also on sounds when Gluco isn't on screen. Opening Gluco silences it, and so does Silence on the alert. When Gluco is on screen you see a banner with no sound. When the phone is on silent, alerts make no sound.")) {
                Toggle("Alerts", isOn: $settings.alertsEnabled)
            }

            Section(footer: Text("Tap an alert to set its level, and its own sound or vibration. Low and High also set the in-range band on the graph.")) {
                row("Urgent Low", $settings.urgentLow, $settings.urgentLowOn, $settings.urgentLowStyle, $settings.urgentLowSound, $settings.urgentLowFor, $settings.urgentLowRepeat, above: false)
                row("Low", $settings.low, $settings.lowOn, $settings.lowStyle, $settings.lowSound, $settings.lowFor, $settings.lowRepeat, above: false)
                row("High", $settings.high, $settings.highOn, $settings.highStyle, $settings.highSound, $settings.highFor, $settings.highRepeat, above: true)
                row("Urgent High", $settings.urgentHigh, $settings.urgentHighOn, $settings.urgentHighStyle, $settings.urgentHighSound, $settings.urgentHighFor, $settings.urgentHighRepeat, above: true)
            }
            .disabled(!masterOn)
            .opacity(masterOn ? 1 : 0.4)

            Section(footer: Text("Tells you when Gluco stops getting readings. With Nightscout, Dexcom Share or LibreLinkUp, iOS pauses Gluco after you leave it, so this also goes off then unless Update in background is on.")) {
                Toggle("No Readings", isOn: $settings.noDataOn)
                if settings.noDataOn {
                    Picker("After", selection: $settings.noDataMinutes) {
                        ForEach([15, 20, 30, 45, 60], id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                }
            }
            .disabled(!masterOn)
            .opacity(masterOn ? 1 : 0.4)
        }
        .navigationTitle("Alerts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, _ value: Binding<Int>, _ on: Binding<Bool>,
                     _ style: Binding<String>, _ sound: Binding<String>,
                     _ forMin: Binding<Int>, _ repeatMin: Binding<Int>, above: Bool) -> some View {
        NavigationLink {
            AlertDetailView(title: title, value: value, on: on, style: style, sound: sound,
                            forMin: forMin, repeatMin: repeatMin, above: above)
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
    @Binding var forMin: Int
    @Binding var repeatMin: Int
    let above: Bool

    private let sounds = ["High Alert", "Low Alert"]
    private let forOptions = [0, 5, 10, 15, 20, 25, 30]
    private let repeatOptions = [0, 30, 45, 60, 90, 120, 180, 240]

    static func timeLabel(_ m: Int) -> String {
        if m == 0 { return "0 minute" }
        let h = m / 60, mm = m % 60
        if h == 0 { return "\(m) minutes" }
        let hs = h == 1 ? "1 hour" : "\(h) hours"
        return mm == 0 ? hs : "\(hs), \(mm) minutes"
    }

    var body: some View {
        List {
            Section {
                Toggle("Alert me", isOn: $on)
            }

            Section("Level") {
                HStack {
                    Text(above ? "Notify me above" : "Notify me below")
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

            Section(footer: Text("How long the glucose must stay \(above ? "above" : "below") the level before this alert sounds, and how long it waits before sounding again once you've been alerted.")) {
                NavigationLink {
                    MinuteWheelView(title: "For More Than", selection: $forMin, options: forOptions)
                } label: {
                    HStack { Text("For More Than"); Spacer(); Text(Self.timeLabel(forMin)).foregroundColor(.secondary) }
                }
                NavigationLink {
                    MinuteWheelView(title: "Repeat", selection: $repeatMin, options: repeatOptions)
                } label: {
                    HStack { Text("Repeat"); Spacer(); Text(Self.timeLabel(repeatMin)).foregroundColor(.secondary) }
                }
            }
            .disabled(!on)
            .opacity(on ? 1 : 0.4)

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

/// Full-screen wheel picker, pushed like the Dexcom "For More Than" / "Repeat" screens.
struct MinuteWheelView: View {
    let title: String
    @Binding var selection: Int
    let options: [Int]

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(options, id: \.self) { Text(AlertDetailView.timeLabel($0)).tag($0) }
        }
        .pickerStyle(.wheel)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
