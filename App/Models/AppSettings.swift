import SwiftUI
import Combine

enum SensorType: String, CaseIterable, Identifiable {
    case g4 = "G4"
    case g6 = "G6"
    case g7 = "G7"
    case libre3plus = "Libre3Plus"
    var id: String { rawValue }

    /// Full label for headers and the wide widget, e.g. "Dexcom G6" / "FreeStyle Libre 3+".
    var displayName: String {
        switch self {
        case .g4, .g6, .g7: return "Dexcom \(rawValue)"
        case .libre3plus:   return "FreeStyle Libre 3+"
        }
    }

    /// Short label for the small widget, e.g. "G6" / "Libre 3+".
    var shortName: String {
        switch self {
        case .g4, .g6, .g7: return rawValue
        case .libre3plus:   return "Libre 3+"
        }
    }
}

enum InputSource: String, CaseIterable, Identifiable {
    case off, nightscout, dexcomShare, libreLinkUp, g6app, g4, g6, g7, libre3
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off:          return "None (off)"
        case .nightscout:   return "Nightscout"
        case .dexcomShare:  return "Dexcom Share"
        case .libreLinkUp:  return "LibreLinkUp (Libre shared)"
        case .g4:           return "Dexcom G4"
        case .g6app:        return "Dexcom G6 app"
        case .g6:           return "Dexcom G6 (direct)"
        case .g7:           return "Dexcom G7"
        case .libre3:       return "Libre 3 (direct)"
        }
    }
}

/// User-facing settings. Uses @Published backed by UserDefaults so views
/// refresh when anything changes (@AppStorage does not publish from inside
/// an ObservableObject).
final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard

    @Published var darkMode: Bool { didSet { d.set(darkMode, forKey: "darkMode") } }
    @Published var high: Int { didSet { d.set(high, forKey: "highThreshold") } }
    @Published var low: Int { didSet { d.set(low, forKey: "lowThreshold") } }
    @Published var urgentLow: Int { didSet { d.set(urgentLow, forKey: "urgentLow") } }
    @Published var urgentHigh: Int { didSet { d.set(urgentHigh, forKey: "urgentHigh") } }
    @Published var graphHeight: Int { didSet { d.set(graphHeight, forKey: "graphHeight") } }
    @Published var watchGraphHeight: Int { didSet { d.set(watchGraphHeight, forKey: "watchGraphHeight") } }
    // Which time-scale the watch opens on: 0 = last used; else hours (1/3/6/12/24).
    @Published var watchDefaultHours: Int { didSet { d.set(watchDefaultHours, forKey: "watchDefaultHours") } }
    // Watch-side memory of the last time-scale the user viewed (used when default = Last).
    @Published var lastWatchHours: Int { didSet { d.set(lastWatchHours, forKey: "lastWatchHours") } }
    @Published var sensorTypeRaw: String { didSet { d.set(sensorTypeRaw, forKey: "sensorTypeRaw") } }
    // What the sensor label reads when the data is coming from Nightscout.
    @Published var nightscoutSensorRaw: String { didSet { d.set(nightscoutSensorRaw, forKey: "nightscoutSensorRaw") } }
    @Published var transmitterID: String { didSet { d.set(transmitterID, forKey: "transmitterID") } }
    // Each Dexcom keeps its own number, so switching never mixes them up.
    @Published var g4Serial: String { didSet { d.set(g4Serial, forKey: "g4Serial") } }
    @Published var g7Code: String { didSet { d.set(g7Code, forKey: "g7Code") } }
    @Published var g6SensorCode: String { didSet { d.set(g6SensorCode, forKey: "g6SensorCode") } }
    @Published var liveActivityOn: Bool { didSet { d.set(liveActivityOn, forKey: "liveActivityOn") } }
    @Published var alertsEnabled: Bool { didSet { d.set(alertsEnabled, forKey: "alertsEnabled") } }
    @Published var urgentLowOn: Bool { didSet { d.set(urgentLowOn, forKey: "urgentLowOn") } }
    @Published var lowOn: Bool { didSet { d.set(lowOn, forKey: "lowOn") } }
    @Published var highOn: Bool { didSet { d.set(highOn, forKey: "highOn") } }
    @Published var urgentHighOn: Bool { didSet { d.set(urgentHighOn, forKey: "urgentHighOn") } }
    @Published var sharingOn: Bool { didSet { d.set(sharingOn, forKey: "sharingOn") } }
    @Published var alertStyle: String { didSet { d.set(alertStyle, forKey: "alertStyle") } }   // legacy, unused
    @Published var alertSound: String { didSet { d.set(alertSound, forKey: "alertSound") } }   // legacy, unused
    // Per-alarm style ("sound" | "vibrate") and sound ("High Alert" | "Low Alert").
    @Published var urgentLowStyle: String { didSet { d.set(urgentLowStyle, forKey: "urgentLowStyle") } }
    @Published var urgentLowSound: String { didSet { d.set(urgentLowSound, forKey: "urgentLowSound") } }
    @Published var lowStyle: String { didSet { d.set(lowStyle, forKey: "lowStyle") } }
    @Published var lowSound: String { didSet { d.set(lowSound, forKey: "lowSound") } }
    @Published var highStyle: String { didSet { d.set(highStyle, forKey: "highStyle") } }
    @Published var highSound: String { didSet { d.set(highSound, forKey: "highSound") } }
    @Published var urgentHighStyle: String { didSet { d.set(urgentHighStyle, forKey: "urgentHighStyle") } }
    @Published var urgentHighSound: String { didSet { d.set(urgentHighSound, forKey: "urgentHighSound") } }

    // Per-alert "For More Than" (sustained minutes before it fires) and "Repeat"
    // (snooze minutes after it fires). 0 For = fires immediately; 0 Repeat = fires once.
    @Published var urgentLowFor: Int { didSet { d.set(urgentLowFor, forKey: "urgentLowFor") } }
    @Published var urgentLowRepeat: Int { didSet { d.set(urgentLowRepeat, forKey: "urgentLowRepeat") } }
    @Published var lowFor: Int { didSet { d.set(lowFor, forKey: "lowFor") } }
    @Published var lowRepeat: Int { didSet { d.set(lowRepeat, forKey: "lowRepeat") } }
    @Published var highFor: Int { didSet { d.set(highFor, forKey: "highFor") } }
    @Published var highRepeat: Int { didSet { d.set(highRepeat, forKey: "highRepeat") } }
    @Published var urgentHighFor: Int { didSet { d.set(urgentHighFor, forKey: "urgentHighFor") } }
    @Published var urgentHighRepeat: Int { didSet { d.set(urgentHighRepeat, forKey: "urgentHighRepeat") } }
    // Alert when readings stop arriving.
    // Use the G6 transmitter's 5 minute wake to refresh internet sources.
    @Published var wakeWithG6: Bool { didSet { d.set(wakeWithG6, forKey: "wakeWithG6") } }
    @Published var noDataOn: Bool { didSet { d.set(noDataOn, forKey: "noDataOn") } }
    @Published var noDataMinutes: Int { didSet { d.set(noDataMinutes, forKey: "noDataMinutes") } }
    @Published var colorByRange: Bool { didSet { d.set(colorByRange, forKey: "colorByRange") } }
    @Published var greenInRange: Bool { didSet { d.set(greenInRange, forKey: "greenInRange") } }
    @Published var greenInRangeLight: Bool { didSet { d.set(greenInRangeLight, forKey: "greenInRangeLight") } }
    @Published var teardropNumberWhiteLight: Bool { didSet { d.set(teardropNumberWhiteLight, forKey: "teardropNumberWhiteLight") } }
    @Published var nightscoutURL: String { didSet { d.set(nightscoutURL, forKey: "nightscoutURL") } }
    @Published var nightscoutToken: String { didSet { d.set(nightscoutToken, forKey: "nightscoutToken") } }
    @Published var shareUsername: String { didSet { d.set(shareUsername, forKey: "shareUsername") } }
    @Published var sharePassword: String { didSet { d.set(sharePassword, forKey: "sharePassword") } }
    @Published var shareOutsideUS: Bool { didSet { d.set(shareOutsideUS, forKey: "shareOutsideUS") } }
    @Published var shareUploadOn: Bool { didSet { d.set(shareUploadOn, forKey: "shareUploadOn") } }
    /// Sensor name the watch shows ("G4"/"G6"/"G7"), pushed from the phone's active source.
    @Published var sensorLabel: String = "G6"
    @Published var shareUploadSerial: String { didSet { d.set(shareUploadSerial, forKey: "shareUploadSerial") } }
    // FreeStyle Libre via LibreLinkUp (follower pull).
    @Published var libreEmail: String { didSet { d.set(libreEmail, forKey: "libreEmail") } }
    @Published var librePassword: String { didSet { d.set(librePassword, forKey: "librePassword") } }
    @Published var libreOutsideUS: Bool { didSet { d.set(libreOutsideUS, forKey: "libreOutsideUS") } }
    // Direct Libre: the NFC-scanned sensor identity (JSON) and the mode toggle.
    @Published var libreSensorJSON: String { didSet { d.set(libreSensorJSON, forKey: "libreSensorJSON") } }
    // The single chosen input source. Exactly one source is ever used.
    @Published var inputSourceRaw: String { didSet { d.set(inputSourceRaw, forKey: "inputSourceRaw") } }
    // Direct Libre: the full NFC activation result (pin + BLE address), JSON.
    @Published var libreCredentialsJSON: String { didSet { d.set(libreCredentialsJSON, forKey: "libreCredentialsJSON") } }

    var libreSensor: LibreSensorID? {
        get {
            guard let data = libreSensorJSON.data(using: .utf8), !libreSensorJSON.isEmpty else { return nil }
            return try? JSONDecoder().decode(LibreSensorID.self, from: data)
        }
        set {
            if let v = newValue, let data = try? JSONEncoder().encode(v) {
                libreSensorJSON = String(data: data, encoding: .utf8) ?? ""
            } else { libreSensorJSON = "" }
        }
    }

    init() {
        darkMode = d.object(forKey: "darkMode") as? Bool ?? false
        high = d.object(forKey: "highThreshold") as? Int ?? 180
        low = d.object(forKey: "lowThreshold") as? Int ?? 70
        urgentLow = d.object(forKey: "urgentLow") as? Int ?? 55
        urgentHigh = d.object(forKey: "urgentHigh") as? Int ?? 230
        graphHeight = d.object(forKey: "graphHeight") as? Int ?? 300
        watchGraphHeight = d.object(forKey: "watchGraphHeight") as? Int ?? 300
        watchDefaultHours = d.object(forKey: "watchDefaultHours") as? Int ?? 0   // 0 = Last used
        lastWatchHours = d.object(forKey: "lastWatchHours") as? Int ?? 1
        sensorTypeRaw = d.object(forKey: "sensorTypeRaw") as? String ?? SensorType.g6.rawValue
        nightscoutSensorRaw = d.object(forKey: "nightscoutSensorRaw") as? String ?? SensorType.g6.rawValue
        transmitterID = d.object(forKey: "transmitterID") as? String ?? ""
        let oldID = d.object(forKey: "transmitterID") as? String ?? ""
        let oldType = d.object(forKey: "sensorTypeRaw") as? String ?? ""
        g4Serial = d.object(forKey: "g4Serial") as? String ?? (oldType == "G4" ? oldID : "")
        g7Code = d.object(forKey: "g7Code") as? String ?? (oldType == "G7" ? oldID : "")
        g6SensorCode = d.object(forKey: "g6SensorCode") as? String ?? ""
        liveActivityOn = d.object(forKey: "liveActivityOn") as? Bool ?? false
        alertsEnabled = d.object(forKey: "alertsEnabled") as? Bool ?? false
        urgentLowOn = d.object(forKey: "urgentLowOn") as? Bool ?? true
        lowOn = d.object(forKey: "lowOn") as? Bool ?? true
        highOn = d.object(forKey: "highOn") as? Bool ?? true
        urgentHighOn = d.object(forKey: "urgentHighOn") as? Bool ?? true
        sharingOn = d.object(forKey: "sharingOn") as? Bool ?? false
        alertStyle = d.object(forKey: "alertStyle") as? String ?? "sound"
        alertSound = d.object(forKey: "alertSound") as? String ?? "High Alert"
        urgentLowStyle = d.object(forKey: "urgentLowStyle") as? String ?? "sound"
        urgentLowSound = d.object(forKey: "urgentLowSound") as? String ?? "Low Alert"
        lowStyle = d.object(forKey: "lowStyle") as? String ?? "sound"
        lowSound = d.object(forKey: "lowSound") as? String ?? "Low Alert"
        highStyle = d.object(forKey: "highStyle") as? String ?? "sound"
        highSound = d.object(forKey: "highSound") as? String ?? "High Alert"
        urgentHighStyle = d.object(forKey: "urgentHighStyle") as? String ?? "sound"
        urgentHighSound = d.object(forKey: "urgentHighSound") as? String ?? "High Alert"
        urgentLowFor = d.object(forKey: "urgentLowFor") as? Int ?? 0
        urgentLowRepeat = d.object(forKey: "urgentLowRepeat") as? Int ?? 30
        lowFor = d.object(forKey: "lowFor") as? Int ?? 15
        lowRepeat = d.object(forKey: "lowRepeat") as? Int ?? 30
        highFor = d.object(forKey: "highFor") as? Int ?? 15
        highRepeat = d.object(forKey: "highRepeat") as? Int ?? 60
        urgentHighFor = d.object(forKey: "urgentHighFor") as? Int ?? 0
        urgentHighRepeat = d.object(forKey: "urgentHighRepeat") as? Int ?? 30
        wakeWithG6 = d.object(forKey: "wakeWithG6") as? Bool ?? false
        noDataOn = d.object(forKey: "noDataOn") as? Bool ?? false
        noDataMinutes = d.object(forKey: "noDataMinutes") as? Int ?? 20
        colorByRange = d.object(forKey: "colorByRange") as? Bool ?? true
        greenInRange = d.object(forKey: "greenInRange") as? Bool ?? false
        greenInRangeLight = d.object(forKey: "greenInRangeLight") as? Bool ?? false
        teardropNumberWhiteLight = d.object(forKey: "teardropNumberWhiteLight") as? Bool ?? false
        nightscoutURL = d.object(forKey: "nightscoutURL") as? String ?? ""
        nightscoutToken = d.object(forKey: "nightscoutToken") as? String ?? ""
        shareUsername = d.object(forKey: "shareUsername") as? String ?? ""
        sharePassword = d.object(forKey: "sharePassword") as? String ?? ""
        shareOutsideUS = d.object(forKey: "shareOutsideUS") as? Bool ?? false
        shareUploadOn = d.object(forKey: "shareUploadOn") as? Bool ?? false
        shareUploadSerial = d.object(forKey: "shareUploadSerial") as? String ?? "SM00000000"
        libreEmail = d.object(forKey: "libreEmail") as? String ?? ""
        librePassword = d.object(forKey: "librePassword") as? String ?? ""
        libreOutsideUS = d.object(forKey: "libreOutsideUS") as? Bool ?? false
        libreSensorJSON = d.object(forKey: "libreSensorJSON") as? String ?? ""
        inputSourceRaw = d.object(forKey: "inputSourceRaw") as? String ?? "off"
        libreCredentialsJSON = d.object(forKey: "libreCredentialsJSON") as? String ?? ""
        // Listening to the Dexcom app used to be a switch under Dexcom G6. Move
        // anyone on it once, so an update never starts driving the transmitter
        // while the Dexcom app is using it.
        if !d.bool(forKey: "g6appMoved") {
            d.set(true, forKey: "g6appMoved")
            if inputSourceRaw == "g6", d.object(forKey: "g6WithDexcomApp") as? Bool ?? true {
                inputSourceRaw = "g6app"
                d.set("g6app", forKey: "inputSourceRaw")
            }
        }
        if d.object(forKey: "inputSourceRaw") == nil {
            let ns = (d.object(forKey: "nightscoutURL") as? String ?? "")
            if !transmitterID.trimmingCharacters(in: .whitespaces).isEmpty {
                switch sensorTypeRaw {
                case "G4": inputSourceRaw = "g4"
                case "G7": inputSourceRaw = "g7"
                case "Libre3Plus": inputSourceRaw = "libre3"
                default:   inputSourceRaw = "g6app"   // safe: only listens
                }
            } else if libreCredentials != nil {
                inputSourceRaw = "libre3"
            } else if !ns.isEmpty && ns != "https://" && ns != "http://" {
                inputSourceRaw = "nightscout"
            } else if d.bool(forKey: "librePullOn") && !libreEmail.trimmingCharacters(in: .whitespaces).isEmpty {
                inputSourceRaw = "libreLinkUp"
            } else if d.bool(forKey: "sharePullOn") && !shareUsername.trimmingCharacters(in: .whitespaces).isEmpty {
                inputSourceRaw = "dexcomShare"
            }
        }
    }

    var sensorType: SensorType {
        get { SensorType(rawValue: sensorTypeRaw) ?? .g6 }
        set { sensorTypeRaw = newValue.rawValue }
    }

    var nightscoutSensor: SensorType {
        get { SensorType(rawValue: nightscoutSensorRaw) ?? .g6 }
        set { nightscoutSensorRaw = newValue.rawValue }
    }

    /// A Libre connected directly: direct mode on with a sensor scanned in.
    /// A direct connection knows its own hardware, so no dropdown is needed.
    var libreCredentials: Libre3Credentials? {
        get {
            guard !libreCredentialsJSON.isEmpty, let data = libreCredentialsJSON.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(Libre3Credentials.self, from: data)
        }
        set {
            if let v = newValue, let data = try? JSONEncoder().encode(v) {
                libreCredentialsJSON = String(data: data, encoding: .utf8) ?? ""
            } else { libreCredentialsJSON = "" }
        }
    }

    var inputSource: InputSource {
        get { InputSource(rawValue: inputSourceRaw) ?? .off }
        set { inputSourceRaw = newValue.rawValue }
    }

    /// The sensor name to show. A direct connection self-identifies: a scanned
    /// Libre is always a Libre 3+, a paired Dexcom is the model you paired. Only
    /// bridge feeds (Nightscout, Dexcom Share, LibreLinkUp) can't tell the
    /// hardware, so those fall back to the dropdown label.
    var displaySensor: SensorType {
        switch inputSource {
        case .libre3: return .libre3plus
        case .g4:     return .g4
        case .g6, .g6app: return .g6
        case .g7:     return .g7
        default:      return nightscoutSensor
        }
    }
}
