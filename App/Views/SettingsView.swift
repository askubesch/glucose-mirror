import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var controller: CGMController

    private let graphHeights = [250, 300, 350, 400]

    @StateObject private var libreNFC = Libre3Activation()
    @State private var connecting = false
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
                Picker("Input source", selection: $settings.inputSource) {
                    ForEach(InputSource.allCases.filter { $0 != .off }) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
            } header: {
                Text("Input source")
            } footer: {
                Text("Pick your source here. Its fields appear below, and Connect is at the bottom.")
            }

            if settings.inputSource == .nightscout {
            Section {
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
            } header: {
                Text("Data")
            } footer: {
                Text("For a direct Bluetooth connection with no internet, enter your Dexcom G6 serial under Pair New Sensor below. Nightscout here is an optional backup, used only when no serial is set. Token is optional, only if your site needs one.")
            }
            }

            if settings.inputSource == .dexcomShare || isDirectSensor {
            Section {
                TextField("Dexcom username", text: $settings.shareUsername)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                SecureField("Dexcom password", text: $settings.sharePassword)
                Toggle("Outside the US", isOn: $settings.shareOutsideUS)
            } header: {
                Text("Dexcom Account")
            } footer: {
                Text("Your Dexcom login. On its own it does nothing until you turn on pull or upload below.")
            }
            }

            if settings.inputSource == .libreLinkUp {
            Section {
                TextField("LibreLinkUp email", text: $settings.libreEmail)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .keyboardType(.emailAddress)
                SecureField("LibreLinkUp password", text: $settings.librePassword)
                Toggle("Outside the US", isOn: $settings.libreOutsideUS)
                Toggle("Pull readings from Libre", isOn: $settings.librePullOn)
            } header: {
                Text("FreeStyle Libre — Copy (LibreLinkUp)")
            } footer: {
                Text("Mirror your Libre 3 through LibreLinkUp. Keep the FreeStyle Libre 3 app running and sharing to a LibreLinkUp connection, then sign in here with that LibreLinkUp login. When this is on it is used ahead of Nightscout.")
            }
            }

            if settings.inputSource == .libre3 {
            Section {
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
                Toggle("Use direct Bluetooth when available", isOn: $settings.libreDirectOn)
            } header: {
                Text("FreeStyle Libre — Direct (experimental)")
            } footer: {
                Text("Talk to the sensor straight over Bluetooth, no Libre app in the middle. Tap your sensor to link it, then turn on direct Bluetooth. Linking a sensor already in use moves it to this phone, so your official Libre app stops getting data from it. The LibreLinkUp copy above stays on as the fallback.")
            }
            .onAppear {
                libreNFC.onActivated = { creds in settings.libreCredentials = creds }
            }
            }

            if isDirectSensor {
            Section {
                Toggle("Upload readings to Share", isOn: $settings.shareUploadOn)
            } header: {
                Text("Share — Push Out")
            } footer: {
                Text("While you're connected to a sensor over Bluetooth, push your readings up to Share so they appear in the Dexcom Follow app. This is the opposite of pulling in, you'd use it when your data comes from a sensor, not from Share.")
            }
            }

            if isDexcomSensor {
            Section("CGM") {
                NavigationLink { AlertsView() } label: {
                    LabeledRow(title: "Alerts", value: "")
                }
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
            }

            Section {
                Button {
                    haptics.impactOccurred(); haptics.prepare()
                    if controller.sourceName.isEmpty {
                        connecting = true
                        controller.configure(from: settings)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { connecting = false }
                    } else {
                        settings.inputSource = .off
                        controller.configure(from: settings)
                    }
                } label: {
                    Text(connecting ? "Connecting…"
                         : (controller.sourceName.isEmpty ? "Connect" : "Disconnect")).bold()
                }
                .buttonStyle(PressableConnectStyle(active: connecting, locked: false))
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                if !controller.status.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: statusIcon).foregroundColor(statusColor)
                        Text(controller.status).foregroundColor(.secondary)
                    }
                }
            } header: {
                Text("Connect")
            } footer: {
                Text("Connect starts the source you picked above. Disconnect stops it and uses nothing.")
            }

            Section("Support") {
                NavigationLink { AboutView() } label: { Text("About") }
                LabeledRow(title: "Version", value: Self.appVersion)
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { haptics.prepare() }
    }

    /// Reads the build straight from the bundle, so it bumps itself every build.
    static var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "v\(v) (\(b))"
    }

    private var isDirectSensor: Bool { [.g4, .g6, .g7, .libre3].contains(settings.inputSource) }
    private var isDexcomSensor: Bool { [.g4, .g6, .g7].contains(settings.inputSource) }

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

    private var insertion: String {
        guard let first = store.readings.first?.date else { return "—" }
        return Self.fmt.string(from: first)
    }
    private var expiry: String {
        guard let first = store.readings.first?.date else { return "—" }
        let days: Double = settings.sensorType == .g6 ? 10 : 10.5
        return Self.fmt.string(from: first.addingTimeInterval(days * 86400))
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
