import Foundation
import Combine

/// Owns whichever GlucoseSource is active and feeds the shared store.
/// For v1 this is the simulator; the real G6 / G7 sources plug in here
/// without touching any view.
final class CGMController: ObservableObject {
    let store: GlucoseStore
    @Published private(set) var sourceName: String = ""

    private var source: GlucoseSource?

    init(store: GlucoseStore) {
        self.store = store
    }

    func useSimulator() {
        swap(to: SimulatedSource())
    }

    private func swap(to newSource: GlucoseSource) {
        source?.stop()
        source = newSource
        sourceName = newSource.displayName
        newSource.start(into: store)
    }
}
