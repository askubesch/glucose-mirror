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
    case paused(String)       // running, but no usable reading right now
    case ended(String)        // failed or needs replacing
}
