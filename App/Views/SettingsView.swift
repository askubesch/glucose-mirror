import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var controller: CGMController

    private let graphHeights = [250, 300, 350, 400]

    @StateObject private var libreNFC = Libre3Activation()
    @State private var connecting = false
    // The dropdown choice. Saved as the real source only when Connect is pressed.
    @State private var picked: InputSource = .off
    @State private var loadedPick = false
    @State private var lastConnectedURL = ""
    @State private var lastConnectedToken = ""
    // Kept warm so the very first tap actually fires a haptic.
    private let haptics = UIImpactFeedbackGenerator(style: .medium)

    // Grey/locked once connected, until the URL or token is edited in any way.
    private var connectedLocked: Bool {
        controller.status.lowercased().contains("connected to")
            && !lastConnectedURL.isEmpty
            && settings.nightscoutURL == lastConnectedURL
            && settings.nightscoutToken == lastConnectedToken
    }

    var body: some View {
        List {
            Section("Display") {
                Toggle("Dark Mode", isOn: $settings.darkMode)
                Toggle("Color dots by range (dark mode)", isOn: $settings.colorByRange)
                Toggle("Green in-range circle (dark mode)", isOn: $settings.greenInRange)
                Toggle("Green in-range circle (light mode)", isOn: $settings.greenInRangeLight)
                Toggle("White number in circle (light mode)", isOn: $settings.teardropNumberWhiteLight)
                Toggle("Lock Screen Live Activity", isOn: $settings.liveActivityOn)
                Picker("Graph Height", selection: $settings.graphHeight) {
                    ForEach(graphHeights, id: \.self) { Text("\($0) mg/dL").tag($0) }
                }
                Picker("Watch Graph Height", selection: $settings.watchGraphHeight) {
                    ForEach(graphHeights, id: \.self) { Text("\($0) mg/dL").tag($0) }
                }
                Picker("Default watch view", selection: $settings.watchDefaultHours) {
                    Text("Last used").tag(0)
                    Text("1 HR").tag(1)
                    Text("3 HR").tag(3)
                    Text("6 HR").tag(6)
                    Text("12 HR").tag(12)
                    Text("24 HR").tag(24)
                }
            }

            Section {
                Picker("Input source", selection: $picked) {
                    if picked == .off { Text("Choose").tag(InputSource.off) }
                    ForEach(InputSource.allCases.filter { $0 != .off }) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)

                if picked == .nightscout {
                    TextField("Nightscout URL", text: $settings.nightscoutURL)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                        .onAppear {
                            if settings.nightscoutURL.trimmingCharacters(in: .whitespaces).isEmpty {
                                settings.nightscoutURL = "https://"
                            }
                        }
                    TextField("Token (optional)", text: $settings.nightscoutToken)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    Picker("Show as", selection: Binding(
                        get: { settings.nightscoutSensor },
                        set: { settings.nightscoutSensor = $0 }
                    )) {
                        ForEach(SensorType.allCases) { Text($0.displayName).tag($0) }
                    }
                }

                if picked == .dexcomShare { shareLogin }

                if picked == .libreLinkUp {
                    TextField("LibreLinkUp email", text: $settings.libreEmail)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .keyboardType(.emailAddress)
                    SecureField("LibreLinkUp password", text: $settings.librePassword)
                    Toggle("Outside the US", isOn: $settings.libreOutsideUS)
                    Toggle("Pull readings from Libre", isOn: $settings.librePullOn)
                }

                if picked == .libre3 {
                    if let c = settings.libreCredentials {
                        LabeledRow(title: "Sensor", value: c.serial)
                        LabeledRow(title: "BLE", value: c.bleMAC)
                        Button("Rescan sensor") { libreNFC.scan() }
                        Button("Forget sensor", role: .destructive) { settings.libreCredentials = nil }
                    } else {
                        Button("Scan sensor (tap with NFC)") { libreNFC.scan() }
                            .disabled(!libreNFC.isAvailable)
                    }
                    if !libreNFC.status.isEmpty {
                        Text(libreNFC.status).font(.footnote).foregroundColor(.secondary)
                    }
                    LabeledRow(title: "Insertion Time", value: insertion)
                    LabeledRow(title: "Sensor Expires", value: expiry)
                }

                if isDexcomSensor {
                    NavigationLink { PairView() } label: {
                        LabeledRow(title: "Pair New Sensor", value: settings.sensorType.rawValue)
                    }
                    NavigationLink { TransmitterView() } label: {
                        LabeledRow(title: "Transmitter",
                                   value: settings.transmitterID.isEmpty ? "Not set" : settings.transmitterID)
                    }
                    LabeledRow(title: "Insertion Time", value: insertion)
                    LabeledRow(title: "Sensor Expires", value: expiry)
                    LabeledRow(title: "Last Calibration", value: "None")
                }

                Button {
                    haptics.impactOccurred(); haptics.prepare()
                    if !pickedIsConnected {
                        connecting = true
                        settings.inputSource = picked
                        controller.configure(from: settings)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { connecting = false }
                    } else {
                        settings.inputSource = .off
                        controller.configure(from: settings)
                    }
                } label: {
                    Text(connecting ? "Connecting\u{2026}"
                         : (pickedIsConnected ? "Disconnect" : "Connect")).bold()
                }
                .buttonStyle(PressableConnectStyle(active: connecting, locked: false))
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                if !controller.status.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: statusIcon).foregroundColor(statusColor)
                        Text(controller.status).foregroundColor(.secondary)
                    }
                }

                // Optional push to Dexcom Share, any direct sensor including Libre 3.
                // Last, because readings have to come in before they can go out.
                if isDirectSensor {
                    shareLogin
                    Toggle("Upload readings to Share", isOn: $settings.shareUploadOn)
                }
            } header: {
                Text("Input source")
            } footer: {
                Text(sourceFooter)
            }

            Section("Alerts") {
                NavigationLink { AlertsView() } label: { Text("Alerts") }
            }

            Section("Support") {
                NavigationLink { AboutView() } label: { Text("About") }
                LabeledRow(title: "Version", value: Self.appVersion)
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            haptics.prepare()
            libreNFC.onActivated = { creds in settings.libreCredentials = creds }
            if !loadedPick {
                loadedPick = true
                picked = settings.inputSource
                syncSensorToPick()
            }
        }
        .onChange(of: picked) { _ in syncSensorToPick() }
        .onChange(of: settings.sensorTypeRaw) { _ in syncPickToSensor() }
        .onChange(of: settings.shareUploadOn) { _ in controller.refreshUpload(from: settings) }
        .onChange(of: settings.shareUsername) { _ in controller.refreshUpload(from: settings) }
        .onChange(of: settings.sharePassword) { _ in controller.refreshUpload(from: settings) }
        .onChange(of: settings.shareOutsideUS) { _ in controller.refreshUpload(from: settings) }
    }

    /// The one Dexcom login, used to pull from Share or to push to it.
    @ViewBuilder private var shareLogin: some View {
        TextField("Dexcom username", text: $settings.shareUsername)
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
        SecureField("Dexcom password", text: $settings.sharePassword)
        Toggle("Outside the US", isOn: $settings.shareOutsideUS)
    }

    private var pickedIsConnected: Bool {
        picked != .off && controller.connectedInput == picked
    }

    private var sourceFooter: String {
        var t = "Pick your source, fill in its details, then Connect. Connecting a new source disconnects the old one."
        if picked == .libre3 {
            t += " Linking a Libre sensor already in use moves it to this phone, so the official Libre app stops getting its data."
        }
        if isDirectSensor {
            t += " The Dexcom login is only needed to upload readings to Share."
        }
        return t
    }

    /// Picking G4, G6 or G7 sets the pairing and transmitter screens to match.
    private func syncSensorToPick() {
        switch picked {
        case .g4: if settings.sensorType != .g4 { settings.sensorType = .g4 }
        case .g6: if settings.sensorType != .g6 { settings.sensorType = .g6 }
        case .g7: if settings.sensorType != .g7 { settings.sensorType = .g7 }
        default: break
        }
    }

    /// Changing the model on the pairing screen moves the dropdown to match.
    private func syncPickToSensor() {
        guard isDexcomSensor else { return }
        switch settings.sensorType {
        case .g4: picked = .g4
        case .g6: picked = .g6
        case .g7: picked = .g7
        default: break
        }
    }

    /// Reads the build straight from the bundle, so it bumps itself every build.
    static var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "v\(v) (\(b))"
    }

    private var isDirectSensor: Bool { [.g4, .g6, .g7, .libre3].contains(picked) }
    private var isDexcomSensor: Bool { [.g4, .g6, .g7].contains(picked) }

    private var statusIcon: String {
        let s = controller.status.lowercased()
        if s.contains("connected to") { return "checkmark.circle.fill" }
        if s.contains("couldn't") || s.contains("no readings") { return "exclamationmark.triangle.fill" }
        return "arrow.triangle.2.circlepath"
    }
    private var statusColor: Color {
        let s = controller.status.lowercased()
        if s.contains("connected to") { return .green }
        if s.contains("couldn't") || s.contains("no readings") { return .orange }
        return .secondary
    }

    // Only real, reported times for the sensor that is connected now.
    private var insertion: String {
        guard pickedIsConnected, let start = controller.sensorStart else { return "Not reported" }
        return Self.fmt.string(from: start)
    }
    private var expiry: String {
        guard pickedIsConnected, let start = controller.sensorStart,
              let life = controller.sensorLife else { return "Not reported" }
        return Self.fmt.string(from: start.addingTimeInterval(life))
    }
    static let fmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M/d/yy, h:mm a"; return f
    }()
}

struct LabeledRow: View {
    let title: String
    let value: String
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundColor(.secondary)
        }
    }
}

struct AboutView: View {
    var body: some View {
        List {
            LabeledRow(title: "App", value: "Gluco")
            LabeledRow(title: "Version", value: SettingsView.appVersion)
            Section {
                Text("A personal display for your own Dexcom data. Not a medical device. Confirm readings with a fingerstick before acting on them.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Filled button that clearly reacts when pressed: it shifts from blue to green,
/// presses in, and brightens its border so the depression is unmistakable.
struct PressableConnectStyle: ButtonStyle {
    var active: Bool = false
    var locked: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let hot = pressed || active
        let fill: Color = locked ? Color(.systemGray3) : (hot ? Color.green : Color.accentColor)
        return configuration.label
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .foregroundColor(locked ? Color(.systemGray) : .white)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(hot ? 0.9 : 0.0), lineWidth: 2)
            )
            .scaleEffect(pressed ? 0.92 : 1.0)
            .shadow(color: .black.opacity(hot ? 0.0 : 0.25), radius: hot ? 0 : 3, y: hot ? 0 : 2)
            .animation(.easeOut(duration: 0.1), value: pressed)
            .animation(.easeOut(duration: 0.15), value: active)
    }
}
