import Foundation

/// Produces lifelike glucose data so the whole interface can be exercised
/// before the real sensor Bluetooth is wired in. Seeds 24h of history and
/// then adds a fresh reading every 5 minutes (sped up in the sim clock to
/// feel alive while testing).
final class SimulatedSource: GlucoseSource {
    let displayName = "Simulator"

    private weak var store: GlucoseStore?
    private var timer: Timer?
    private var value: Double = 130
    private var drift: Double = -1

    func start(into store: GlucoseStore) {
        self.store = store
        store.replaceAll(seedHistory())
        // New sample every 5 minutes, matching a real sensor's cadence so the
        // dots stay evenly spaced.
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        step()
        let reading = GlucoseReading(value: Int(value.rounded()),
                                     date: Date(),
                                     trend: trend())
        store?.add(reading)
    }

    private func step() {
        // Gentle random walk that wanders between ~70 and ~210.
        if Bool.random() && Bool.random() { drift = Double.random(in: -3...3) }
        value += drift + Double.random(in: -1.5...1.5)
        if value < 72 { value = 72; drift = abs(drift) }
        if value > 205 { value = 205; drift = -abs(drift) }
    }

    private func trend() -> TrendDirection {
        switch drift {
        case ..<(-2.5): return .singleDown
        case (-2.5)..<(-1.0): return .fortyFiveDown
        case (-1.0)..<1.0: return .flat
        case 1.0..<2.5: return .fortyFiveUp
        default: return .singleUp
        }
    }

    private func seedHistory() -> [GlucoseReading] {
        var out: [GlucoseReading] = []
        var v = 120.0
        var d = 0.0
        let now = Date()
        // 24h of 5-minute samples = 288 points.
        for i in stride(from: 288, through: 1, by: -1) {
            if Int.random(in: 0...6) == 0 { d = Double.random(in: -4...4) }
            v += d + Double.random(in: -2...2)
            v = min(210, max(70, v))
            let date = now.addingTimeInterval(-Double(i) * 300)
            out.append(GlucoseReading(value: Int(v.rounded()), date: date, trend: .flat))
        }
        value = v
        return out
    }
}
