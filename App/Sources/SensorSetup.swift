import Foundation

/// Where the Bluetooth link to a transmitter stands, in terms a person setting
/// up a sensor cares about.
enum SensorLink: Equatable {
    case idle
    case searching
    case otherFound(String)   // a Dexcom transmitter is near, but not this serial
    case connecting
    case pairing              // iOS is about to show, or is showing, its pairing pop up
    case paired
    case failed(String)
}

/// Where the sensor session on that transmitter stands.
enum SensorSession: Equatable {
    case unknown
    case none
    case starting
    case warmup
    case running
    case needsCalibration     // waiting for a fingerstick before it gives readings
    case paused(String)       // running, but no usable reading right now
    case ended(String)        // failed or needs replacing
}

/// A fingerstick on its way to the transmitter, and what came of it.
enum CalibrationState: Equatable {
    case idle
    case waiting(Int, Date)           // value, and when the fingerstick was taken
    case accepted(Int, needsSecond: Bool)
    case failed(String)
}
