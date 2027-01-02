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

                sourceFields

                if picked == .g6app {
                    shareLogin
                    Text("This login fills in readings Gluco missed, from Dexcom Share. Share has to be on in the Dexcom app.")
                        .font(.footnote).foregroundColor(.secondary)
                }

                if [.nightscout, .dexcomShare, .libreLinkUp].contains(picked) { wakeRows }

                // Setup steps, each confirmed on screen once it's connected.
                if isG6 && pickedIsConnected { G6SetupRows() }

                // Connect is always the last thing for the source.
                connectRows

                // Optional push to Dexcom Share, any direct sensor including Libre 3.
                // Its own connection, so it has its own button at the bottom.
                if isDirectSensor { uploadRows }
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
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: settings.wakeWithG6) { _ in controller.refreshWake(from: settings) }
        .onChange(of: settings.transmitterID) { _ in controller.refreshWake(from: settings) }
        .onChange(of: settings.shareUsername) { _ in controller.refreshUpload(from: settings) }
        .onChange(of: settings.sharePassword) { _ in controller.refreshUpload(from: settings) }
        .onChange(of: settings.shareOutsideUS) { _ in controller.refreshUpload(from: settings) }
    }

    /// Keeps an internet source updating in the background.
    @ViewBuilder private var wakeRows: some View {
        Toggle("Update in background with my G6", isOn: $settings.wakeWithG6)
        if settings.wakeWithG6 {
            TextField("Transmitter serial (6 characters)", text: $settings.transmitterID)
                .textInputAutocapitalization(.characters)
                .disableAutocorrection(true)
            switch controller.wakeState {
            case .off:
                Text(pickedIsConnected ? "Enter the serial of the transmitter you're wearing." : "Starts when you press Connect.")
                    .font(.footnote).foregroundColor(.secondary)
            case .looking:
                StepRow(.working, "Looking for your transmitter", "Keep Gluco open until it's found. It can take about 5 minutes.")
            case .ready:
                StepRow(.done, "Waking with your transmitter",
                        controller.lastWake.map { "Last woke \(Self.fmt.string(from: $0))" } ?? "Waiting for its next wake, within about 5 minutes.")
            case .bluetoothOff:
                StepRow(.problem, "Bluetooth is off or not allowed for Gluco", nil)
            }
            Text("Your Dexcom app stays in charge of the transmitter. Gluco only notices when it wakes.")
                .font(.footnote).foregroundColor(.secondary)
        }
    }

    /// The one Dexcom login, used to pull from Share or to push to it.
    @ViewBuilder private var shareLogin: some View {
        TextField("Dexcom username", text: $settings.shareUsername)
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
        SecureField("Dexcom password", text: $settings.sharePassword)
        Toggle("Outside the US", isOn: $settings.shareOutsideUS)
    }

    /// The details the picked source needs before Connect.
    @ViewBuilder private var sourceFields: some View {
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
            LabeledRow(title: "Sensor Started", value: insertion)
            LabeledRow(title: "Sensor Expires", value: expiry)
        }

        if picked == .g4 {
            TextField("Receiver serial", text: $settings.g4Serial)
                .textInputAutocapitalization(.characters)
                .disableAutocorrection(true)
                .disabled(pickedIsConnected)
            Text("Start new sensors on the G4 receiver itself. Keep it on and close to the phone.")
                .font(.footnote).foregroundColor(.secondary)
        }

        if isG6 {
            TextField("Transmitter serial (6 characters)", text: $settings.transmitterID)
                .textInputAutocapitalization(.characters)
                .disableAutocorrection(true)
                .disabled(pickedIsConnected)
            Text(picked == .g6app
                 ? "Gluco listens while the Dexcom G6 app on this iPhone runs the transmitter. Start and calibrate sensors in that app."
                 : "Gluco runs the transmitter itself. Don't use this while the Dexcom G6 app is using it. Pick Dexcom G6 app instead.")
                .font(.footnote).foregroundColor(.secondary)
        }

        if picked == .g7 {
            Text("The direct G7 connection isn't finished, so Connect is off. A G7 can still come in through Dexcom Share or Nightscout.")
                .font(.footnote).foregroundColor(.secondary)
        }
    }

    @ViewBuilder private var connectRows: some View {
        if !pickedIsConnected, let m = missing, !m.isEmpty {
            Text(m).font(.footnote).foregroundColor(.secondary)
        }
        // Only for the source on screen. The G6 shows its own steps in place of this line.
        if picked == controller.connectedInput && !isG6 && !controller.status.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: statusIcon).foregroundColor(statusColor)
                Text(controller.status).foregroundColor(.secondary)
            }
        }
        Button {
            hideKeyboard()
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
            Text(connectLabel).bold()
        }
        .buttonStyle(PressableConnectStyle(active: connecting, locked: false))
        .disabled(!pickedIsConnected && missing != nil)
        .opacity(!pickedIsConnected && missing != nil ? 0.4 : 1)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowSeparator(.hidden, edges: .bottom)
    }

    /// Sending readings on to Dexcom Share, connected separately from the sensor.
    @ViewBuilder private var uploadRows: some View {
        Text("Upload to Dexcom Share").bold().padding(.top, 6)
        Group { shareLogin }.disabled(settings.shareUploadOn || controller.uploadState == .signingIn)
        switch controller.uploadState {
        case .off:
            if uploadLoginMissing {
                Text("Enter your Dexcom login.").font(.footnote).foregroundColor(.secondary)
            }
        case .signingIn:
            StepRow(.working, "Signing in to Dexcom Share", nil)
        case .on(let last):
            StepRow(.done, "Connected to Dexcom Share",
                    last.map { "Last upload \(Self.fmt.string(from: $0))" }
                        ?? (controllerIsDirect ? "The next reading will upload." : "Uploads start once a sensor is connected above."))
        case .failed(let why):
            StepRow(.problem, "Not uploading", why)
        }
        Button {
            hideKeyboard()
            haptics.impactOccurred(); haptics.prepare()
            if settings.shareUploadOn { controller.disconnectUpload(from: settings) }
            else { controller.connectUpload(from: settings) }
        } label: {
            Text(settings.shareUploadOn ? "Disconnect from Share"
                 : (controller.uploadState == .signingIn ? "Connecting\u{2026}" : "Connect to Share")).bold()
        }
        .buttonStyle(PressableConnectStyle(active: controller.uploadState == .signingIn, locked: false))
        .disabled(uploadBlocked)
        .opacity(uploadBlocked && controller.uploadState != .signingIn ? 0.4 : 1)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }

    private var uploadLoginMissing: Bool {
        settings.shareUsername.trimmingCharacters(in: .whitespaces).isEmpty || settings.sharePassword.isEmpty
    }
    private var uploadBlocked: Bool {
        !settings.shareUploadOn && (uploadLoginMissing || controller.uploadState == .signingIn)
    }
    private var controllerIsDirect: Bool {
        [InputSource.g4, .g6, .g7, .libre3].contains(controller.connectedInput)
    }

    private var connectLabel: String {
        if connecting { return "Connecting\u{2026}" }
        if !pickedIsConnected { return "Connect" }
        return isG6 && controller.link != .paired ? "Cancel" : "Disconnect"
    }

    /// What is still needed before Connect can do anything, or nil when ready.
    private var missing: String? {
        func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }
        switch picked {
        case .off: return "Choose an input source."
        case .nightscout:
            let u = settings.nightscoutURL.trimmingCharacters(in: .whitespaces)
            return u.isEmpty || u == "https://" || u == "http://" ? "Enter your Nightscout address." : nil
        case .dexcomShare:
            return blank(settings.shareUsername) || settings.sharePassword.isEmpty ? "Enter your Dexcom login." : nil
        case .libreLinkUp:
            return blank(settings.libreEmail) || settings.librePassword.isEmpty ? "Enter your LibreLinkUp login." : nil
        case .libre3: return settings.libreCredentials == nil ? "Scan your sensor first." : nil
        case .g4: return blank(settings.g4Serial) ? "Enter the receiver serial." : nil
        case .g6, .g6app:
            let n = settings.transmitterID.trimmingCharacters(in: .whitespaces).count
            return n == 6 ? nil : "Enter the 6 character serial from the back of the transmitter."
        case .g7: return ""
        }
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
            t += " Uploading to Share is optional. Leave it off if the Dexcom app already uploads to the same account."
        }
        return t
    }

    /// Reads the build straight from the bundle, so it bumps itself every build.
    static var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "v\(v) (\(b))"
    }

    private var isG6: Bool { picked == .g6 || picked == .g6app }
    private var isDirectSensor: Bool { [.g4, .g6, .g7, .libre3].contains(picked) }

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
