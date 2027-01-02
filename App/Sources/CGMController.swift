import Foundation
import Combine
import UIKit

/// Owns whichever GlucoseSource is active and feeds the shared store.
/// Prefers a direct Bluetooth connection to the transmitter. Nightscout is an
/// optional backup used only when no transmitter serial is set.
final class CGMController: ObservableObject {
    let store: GlucoseStore
    @Published private(set) var sourceName: String = ""
    /// The source actually running now, which can differ from the dropdown.
    @Published private(set) var connectedInput: InputSource = .off
    /// When the running sensor really started, as reported by the sensor or
    /// transmitter. Nil when it hasn't been reported. Never estimated.
    @Published private(set) var sensorStart: Date?
    @Published private(set) var sensorLife: TimeInterval?
    // Setup progress for a direct G6.
    @Published private(set) var link: SensorLink = .idle
    @Published private(set) var session: SensorSession = .unknown
    @Published private(set) var startError: String?
    @Published private(set) var lastContact: Date?
    @Published private(set) var calibration: CalibrationState = .idle
    @Published private(set) var lastCalibrated: Date?
    @Published private(set) var status: String = ""
    @Published private(set) var log: [String] = []

    @Published private(set) var wakeState: TransmitterWake.State = .off
    @Published private(set) var lastWake: Date?
    private var wake: TransmitterWake?

    private var source: GlucoseSource?
    private var uploader: DexcomShareUploader?
    @Published private(set) var uploadState: ShareUploadState = .off
    private var uploadCheck: DexcomShareUploader?
    private var uploadCancellable: AnyCancellable?

    init(store: GlucoseStore) {
        self.store = store
    }

    /// Pick the source from current settings.
    func configure(from settings: AppSettings) {
        let serial = settings.transmitterID.trimmingCharacters(in: .whitespacesAndNewlines)
        var url = settings.nightscoutURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if url == "https://" || url == "http://" { url = "" }

        // Rebuild the Share upload hookup from scratch each time.
        uploadCancellable = nil
        uploader = nil
        uploadCheck = nil
        uploadState = settings.shareUploadOn ? .on(lastUpload: nil) : .off
        sensorStart = nil
        sensorLife = nil
        link = .idle; session = .unknown; startError = nil; lastContact = nil
        calibration = .idle; lastCalibrated = nil
        let g4Serial = settings.g4Serial.trimmingCharacters(in: .whitespacesAndNewlines)
        let g7Code = settings.g7Code.trimmingCharacters(in: .whitespacesAndNewlines)

        if [InputSource.g6app, .g4, .g6, .g7, .libre3].contains(settings.inputSource) { store.restoreSaved() }
        lastFill = .distantPast

        // Exactly one source, chosen explicitly. No precedence, no fallback.
        switch settings.inputSource {
        case .g6 where !serial.isEmpty, .g6app where !serial.isEmpty:
            status = "Starting Bluetooth…"; log = []
            let g6 = DexcomG6Source(transmitterID: serial, listenOnly: settings.inputSource == .g6app)
            g6.onStatus = { [weak self] msg in DispatchQueue.main.async { self?.status = msg } }
            g6.onLog = appendLog
            let key = "sensorStart.g6." + serial.uppercased()
            sensorLife = 10 * 86400
            sensorStart = UserDefaults.standard.object(forKey: key) as? Date
            g6.onMissed = { [weak self, weak settings] in
                // Give the Dexcom app's own upload time to reach the internet.
                self?.stayAwake(26)
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                    if let self = self, let settings = settings { self.fillGaps(from: settings, now: true) }
                }
            }
            g6.onLink = { [weak self, weak g6] l in
                guard let self = self, let g6 = g6, self.source === g6 else { return }
                if l == .paired { self.lastContact = Date() }
                if self.link != l { self.link = l }
            }
            g6.onSessionState = { [weak self, weak g6] s in
                guard let self = self, let g6 = g6, self.source === g6 else { return }
                if self.session != s { self.session = s }
            }
            g6.onCalibration = { [weak self, weak g6] c in
                guard let self = self, let g6 = g6, self.source === g6 else { return }
                self.calibration = c
            }
            g6.onLastCalibrated = { [weak self, weak g6] d in
                guard let self = self, let g6 = g6, self.source === g6 else { return }
                if let old = self.lastCalibrated, let new = d, abs(new.timeIntervalSince(old)) < 60 { return }
                self.lastCalibrated = d
            }
            g6.onStartResult = { [weak self, weak g6, weak settings] err in
                guard let self = self, let g6 = g6, self.source === g6 else { return }
                self.startError = err
                if err == nil { settings?.g6SensorCode = "" }   // used up, don't offer it again
            }
            g6.onSession = { [weak self, weak g6] date in
                guard let self = self, let g6 = g6, self.source === g6 else { return }
                // The transmitter counts in seconds, so ignore tiny drift.
                if let old = self.sensorStart, let new = date, abs(new.timeIntervalSince(old)) < 60 { return }
                self.sensorStart = date
                UserDefaults.standard.set(date, forKey: key)
            }
            swap(to: g6); startUploadIfNeeded(from: settings)

        case .g7 where !g7Code.isEmpty:
            status = "Starting Bluetooth…"; log = []
            let g7 = DexcomG7Source(pairingCode: g7Code)
            g7.onStatus = { [weak self] msg in DispatchQueue.main.async { self?.status = msg } }
            g7.onLog = appendLog
            swap(to: g7); startUploadIfNeeded(from: settings)

        case .g4 where !g4Serial.isEmpty:
            status = "Starting Bluetooth…"; log = []
            let g4 = DexcomG4ShareSource(receiverSerial: g4Serial)
            g4.onStatus = { [weak self] msg in DispatchQueue.main.async { self?.status = msg } }
            g4.onLog = appendLog
            swap(to: g4); startUploadIfNeeded(from: settings)

        case .libre3 where settings.libreCredentials != nil:
            status = "Starting Bluetooth…"; log = []
            let libre3 = Libre3DirectSource(credentials: settings.libreCredentials!)
            libre3.onStatus = { [weak self] msg in DispatchQueue.main.async { self?.status = msg } }
            libre3.onLog = appendLog
            sensorStart = settings.libreCredentials?.startDate
            sensorLife = settings.libreCredentials?.wearSeconds
            swap(to: libre3); startUploadIfNeeded(from: settings)

        case .libreLinkUp where !settings.libreEmail.trimmingCharacters(in: .whitespaces).isEmpty
                                && !settings.librePassword.isEmpty:
            status = "Connecting…"
            let libre = LibreLinkUpSource(email: settings.libreEmail,
                                          password: settings.librePassword,
                                          outsideUS: settings.libreOutsideUS)
            libre.onStatus = { [weak self] msg in DispatchQueue.main.async { self?.status = msg } }
            swap(to: libre)

        case .nightscout where !url.isEmpty:
            status = "Connecting…"
            let ns = NightscoutSource(base: url, token: settings.nightscoutToken)
            ns.onStatus = { [weak self] msg in DispatchQueue.main.async { self?.status = msg } }
            swap(to: ns)

        case .dexcomShare where !settings.shareUsername.trimmingCharacters(in: .whitespaces).isEmpty
                                && !settings.sharePassword.isEmpty:
            status = "Connecting…"
            let share = DexcomShareSource(username: settings.shareUsername,
                                          password: settings.sharePassword,
                                          outsideUS: settings.shareOutsideUS)
            share.onStatus = { [weak self] msg in DispatchQueue.main.async { self?.status = msg } }
            swap(to: share)

        default:
            source?.stop()
            source = nil
            sourceName = ""
            store.replaceAll([])
            status = settings.inputSource == .off
                ? "No input source. Pick one in Settings, then Connect."
                : "Add this source's details in Settings, then Connect."
        }
        connectedInput = source == nil ? .off : settings.inputSource
        refreshWake(from: settings)
    }

    /// Start or stop using the G6 transmitter to wake Gluco. Internet sources only.
    func refreshWake(from settings: AppSettings) {
        let serial = settings.transmitterID.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let want = settings.wakeWithG6 && serial.count == 6 && source is FetchingSource
        if want, wake?.serial == serial { return }
        wake?.stop(); wake = nil
        wakeState = .off; lastWake = nil
        guard want else { return }
        let w = TransmitterWake(serial: serial)
        w.onState = { [weak self, weak w] s in
            guard let self = self, let w = w, self.wake === w else { return }
            self.wakeState = s
        }
        w.onWake = { [weak self] in self?.fetchOnWake() }
        wake = w
        w.start()
    }

    /// Fetch now and again 20 seconds later, since a new reading takes a moment
    /// to reach the internet. Asks iOS for the time to finish.
    private func fetchOnWake() {
        lastWake = Date()
        stayAwake(26)
        (source as? FetchingSource)?.refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            (self?.source as? FetchingSource)?.refresh()
        }
    }

    private var lastFill = Date.distantPast
    private var shareFiller: DexcomShareSource?

    /// A direct sensor only gives what Gluco was there to hear. Fill the holes in
    /// the last 24 hours from Dexcom Share, where the Dexcom app uploads.
    func fillGaps(from settings: AppSettings, now: Bool = false) {
        guard [InputSource.g6app, .g4, .g6, .g7, .libre3].contains(connectedInput) else { return }
        let user = settings.shareUsername.trimmingCharacters(in: .whitespaces)
        guard !user.isEmpty, !settings.sharePassword.isEmpty else { return }
        guard now || (Date().timeIntervalSince(lastFill) > 10 * 60 && store.gap(hours: 24) != nil) else { return }
        // Unless this fills something, wait longer before the next try.
        lastFill = Date().addingTimeInterval(20 * 60)
        stayAwake(20)
        let share = DexcomShareSource(username: user, password: settings.sharePassword, outsideUS: settings.shareOutsideUS)
        shareFiller = share
        share.fetchOnce { [weak self] past in
            guard let self = self else { return }
            self.shareFiller = nil
            let n = self.store.fill(past, check: true)
            if n > 0 {
                self.lastFill = Date()
                self.appendLog("Filled in \(n) readings from Dexcom Share")
            }
        }
    }

    /// Ask iOS to let Gluco finish a fetch that began in the background.
    private func stayAwake(_ seconds: Double) {
        let app = UIApplication.shared
        var task = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard task != .invalid else { return }
            app.endBackgroundTask(task); task = .invalid
        }
        task = app.beginBackgroundTask(withName: "gluco.fetch", expirationHandler: end)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: end)
    }

    /// Apply Share upload changes right away, without reconnecting the sensor.
    /// Sign in to Dexcom Share and, only if that works, turn uploading on.
    func connectUpload(from settings: AppSettings) {
        let c = DexcomShareUploader(username: settings.shareUsername.trimmingCharacters(in: .whitespaces),
                                    password: settings.sharePassword,
                                    outsideUS: settings.shareOutsideUS,
                                    receiverSN: settings.shareUploadSerial)
        uploadCheck = c
        uploadState = .signingIn
        c.check { [weak self, weak c, weak settings] problem in
            guard let self = self, let settings = settings, let c = c, self.uploadCheck === c else { return }
            self.uploadCheck = nil
            if let p = problem { self.uploadState = .failed(p); return }
            settings.shareUploadOn = true
            self.refreshUpload(from: settings)
        }
    }

    func disconnectUpload(from settings: AppSettings) {
        uploadCheck = nil
        settings.shareUploadOn = false
        refreshUpload(from: settings)
    }

    func refreshUpload(from settings: AppSettings) {
        uploadCancellable = nil
        uploader = nil
        uploadCheck = nil
        uploadState = settings.shareUploadOn ? .on(lastUpload: nil) : .off
        guard [InputSource.g4, .g6, .g7, .libre3].contains(connectedInput) else { return }
        startUploadIfNeeded(from: settings)
    }

    /// While on a direct Bluetooth source, push each new reading up to Dexcom
    /// Share so it shows in the Follow app.
    private func startUploadIfNeeded(from settings: AppSettings) {
        // The Dexcom app already uploads these readings. Two uploaders would clash.
        if settings.inputSource == .g6app { return }
        guard settings.shareUploadOn,
              !settings.shareUsername.trimmingCharacters(in: .whitespaces).isEmpty,
              !settings.sharePassword.isEmpty else { return }
        let up = DexcomShareUploader(username: settings.shareUsername.trimmingCharacters(in: .whitespaces),
                                     password: settings.sharePassword,
                                     outsideUS: settings.shareOutsideUS,
                                     receiverSN: settings.shareUploadSerial)
        up.onState = { [weak self, weak up] s in
            guard let self = self, let up = up, self.uploader === up else { return }
            self.uploadState = s
        }
        uploader = up
        uploadCancellable = store.readingsPublisher
            .dropFirst()
            .sink { readings in
                guard let last = readings.max(by: { $0.date < $1.date }) else { return }
                up.upload(value: last.value, trend: last.trend, date: last.date)
            }
    }

    /// Kick off a new G6 sensor session on the live G6 source.
    func startNewG6Session(code: String) { startError = nil; (source as? DexcomG6Source)?.beginNewSession(code: code) }

    /// Send a fingerstick to the G6 transmitter.
    func calibrateG6(_ value: Int) { (source as? DexcomG6Source)?.calibrate(value) }

    private func appendLog(_ line: String) {
        DispatchQueue.main.async {
            self.log.append(line)
            if self.log.count > 60 { self.log.removeFirst(self.log.count - 60) }
        }
    }

    private func swap(to newSource: GlucoseSource) {
        source?.stop()
        source = newSource
        sourceName = newSource.displayName
        newSource.start(into: store)
    }
}
