import SwiftUI
import UIKit

/// The steps that follow Connect for a Dexcom G6, shown as rows in the Input
/// source box. Step 1 is the transmitter, step 2 the sensor. Step 2 appears
/// only after the transmitter is paired.
struct G6SetupRows: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var controller: CGMController
    @State private var showReplace = false
    @State private var confirmStart = false
    @State private var showCalibrate = false
    @State private var calText = ""
    @State private var confirmCal = false

    var body: some View {
        transmitterStep
        if controller.link == .paired { sensorStep }
        NavigationLink { BluetoothLogView() } label: { Text("Bluetooth log") }
    }

    // MARK: step 1, the transmitter

    @ViewBuilder private var transmitterStep: some View {
        switch controller.link {
        case .idle, .searching:
            StepRow(.working, "Looking for transmitter \(serial)",
                    "It wakes about every 5 minutes, so this can take that long. Keep the phone close.")
        case .otherFound(let name):
            StepRow(.problem, "Found \(name), not \(serial)",
                    "Still looking for yours. If the serial is wrong, tap Cancel and correct it.")
        case .connecting:
            StepRow(.working, listening ? "Found it, listening for the Dexcom app" : "Found it, connecting",
                    listening ? "The first reading can take about 5 minutes." : nil)
        case .pairing:
            StepRow(.action, "Tap Pair when your iPhone asks",
                    "A pop up from iOS asks to pair with the transmitter. If you miss it, it comes back the next time the transmitter wakes, within about 5 minutes.")
        case .paired:
            if let t = controller.lastContact, store.now.timeIntervalSince(t) > 12 * 60 {
                StepRow(.problem, listening ? "No readings heard lately" : "Transmitter paired, but out of contact",
                        "Last heard from it \(Int(store.now.timeIntervalSince(t) / 60)) minutes ago. Keep the phone close.")
            } else {
                StepRow(.done, listening ? "Listening to transmitter \(serial)" : "Transmitter \(serial) paired", nil)
            }
        case .failed(let why):
            StepRow(.problem, listening ? "Not getting readings" : "Transmitter not connected", why)
        }
    }

    // MARK: step 2, the sensor

    @ViewBuilder private var sensorStep: some View {
        switch controller.session {
        case .unknown:
            StepRow(.working, "Checking for a running sensor", nil)
        case .none:
            StepRow(.action, "No sensor is running",
                    listening ? "Start the new sensor in the Dexcom app."
                              : "Put the new sensor and transmitter on, then enter the 4 digit code from the sensor's label.")
            startRows
        case .starting:
            StepRow(.working, "Starting the sensor",
                    "The start goes out the next time the transmitter wakes, within about 5 minutes. Keep Gluco open and the phone close.")
        case .warmup:
            StepRow(.done, "Sensor started, warming up", warmupText)
            timeRows
        case .running:
            StepRow(.done, "Sensor running", nil)
            timeRows
            calibrationRows
            replaceRows
        case .needsCalibration:
            StepRow(.action, "Sensor needs a fingerstick",
                    listening ? "Enter it in the Dexcom app."
                              : "It was started without a code, so it gives no readings until you calibrate it.")
            timeRows
            calibrationRows
            replaceRows
        case .paused(let why):
            StepRow(.problem, "No reading right now", why)
            timeRows
            replaceRows
        case .ended(let why):
            StepRow(.problem, "Sensor needs attention", why)
            startRows
        }
    }

    @ViewBuilder private var timeRows: some View {
        if let start = controller.sensorStart {
            LabeledRow(title: "Sensor Started", value: SettingsView.fmt.string(from: start))
            if let life = controller.sensorLife {
                LabeledRow(title: "Sensor Expires", value: SettingsView.fmt.string(from: start.addingTimeInterval(life)))
            }
        }
    }

    @ViewBuilder private var calibrationRows: some View {
        LabeledRow(title: "Last Calibrated",
                   value: controller.lastCalibrated.map { SettingsView.fmt.string(from: $0) } ?? "None")
        if !listening { calibrationEntry }
    }

    @ViewBuilder private var calibrationEntry: some View {
        switch controller.calibration {
        case .idle: EmptyView()
        case .waiting(let v, let taken):
            StepRow(.working, "Calibration \(v) saved, waiting to send",
                    "Taken \(SettingsView.fmt.string(from: taken)). Gluco keeps trying each time the transmitter wakes, for up to an hour, and sends the time with it.")
        case .accepted(let v, let second):
            StepRow(second ? .action : .done, "Calibration \(v) accepted", second ? "The transmitter wants a second fingerstick." : nil)
        case .failed(let why):
            StepRow(.problem, "Calibration not accepted", why)
        }
        Button(showCalibrate ? "Cancel calibration" : "Enter a calibration") {
            showCalibrate.toggle(); calText = ""; hideKeyboard()
        }
        if showCalibrate {
            TextField("Fingerstick (mg/dL)", text: $calText)
                .keyboardType(.numberPad)
            Button("Send to transmitter") { hideKeyboard(); confirmCal = true }
                .disabled(calValue == nil)
                .confirmationDialog("Calibrate to \(calValue ?? 0) mg/dL?", isPresented: $confirmCal, titleVisibility: .visible) {
                    Button("Send") {
                        if let v = calValue { controller.calibrateG6(v) }
                        showCalibrate = false; calText = ""
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(calMessage)
                }
        }
    }

    private var calValue: Int? {
        guard let v = Int(calText.trimmingCharacters(in: .whitespaces)), (40...400).contains(v) else { return nil }
        return v
    }
    private var calMessage: String {
        let now = store.isStale ? "" : (store.latest.map { "The sensor reads \($0.value) now. " } ?? "")
        return now + "This changes the readings the transmitter gives from here on. Use a fresh fingerstick from clean hands while your glucose is steady."
    }

    @ViewBuilder private var replaceRows: some View {
        if !listening {
            Button(showReplace ? "Keep this sensor" : "Start a new sensor") { showReplace.toggle() }
            if showReplace || controller.startError != nil { startRows }
        }
    }

    @ViewBuilder private var startRows: some View {
        if !listening { startEntry }
    }

    @ViewBuilder private var startEntry: some View {
        if let e = controller.startError {
            StepRow(.problem, "The sensor did not start", e)
        }
        TextField("Sensor code (4 digits)", text: $settings.g6SensorCode)
            .keyboardType(.numberPad)
        if settings.g6SensorCode.count >= 4 && !codeOK {
            Text("That isn't a G6 sensor code. Check the label.")
                .font(.footnote).foregroundColor(.orange)
        }
        Button("Start sensor") {
            hideKeyboard()
            if controller.sensorStart != nil { confirmStart = true } else { start() }
        }
        .disabled(!codeOK)
        .confirmationDialog("End the current sensor?", isPresented: $confirmStart, titleVisibility: .visible) {
            Button("End it and start the new one", role: .destructive) { start() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This stops the sensor running on the transmitter now and begins a 2 hour warmup.")
        }
    }

    private func start() {
        showReplace = false
        controller.startNewG6Session(code: settings.g6SensorCode)
    }

    private var listening: Bool { controller.connectedInput == .g6app }
    private var codeOK: Bool { G6SensorCode.isValid(settings.g6SensorCode) }
    private var serial: String { settings.transmitterID.trimmingCharacters(in: .whitespaces).uppercased() }
    private var warmupText: String {
        guard let s = controller.sensorStart else { return "Readings begin about 2 hours after the start." }
        let f = DateFormatter(); f.timeStyle = .short; f.dateStyle = .none
        return "Readings begin about \(f.string(from: s.addingTimeInterval(2 * 3600)))."
    }
}

/// One line of setup progress: an icon for its state, a title, and what to do.
struct StepRow: View {
    enum Kind { case working, action, done, problem }
    let kind: Kind
    let title: String
    let detail: String?

    init(_ kind: Kind, _ title: String, _ detail: String?) {
        self.kind = kind; self.title = title; self.detail = detail
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            icon.frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                if let d = detail { Text(d).font(.footnote).foregroundColor(.secondary) }
            }
        }
    }

    @ViewBuilder private var icon: some View {
        switch kind {
        case .working: ProgressView()
        case .action:  Image(systemName: "hand.tap.fill").foregroundColor(.blue)
        case .done:    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
        case .problem: Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
        }
    }
}

struct BluetoothLogView: View {
    @EnvironmentObject var controller: CGMController
    var body: some View {
        List {
            if controller.log.isEmpty { Text("Nothing logged yet.").foregroundColor(.secondary) }
            ForEach(Array(controller.log.enumerated().reversed()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Bluetooth log")
        .navigationBarTitleDisplayMode(.inline)
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
