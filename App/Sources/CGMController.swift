import Foundation
import Combine

/// Owns whichever GlucoseSource is active and feeds the shared store.
/// Uses Nightscout when a URL is set, otherwise the simulator. The real
/// G6 / G7 sources plug in here later without touching any view.
final class CGMController: ObservableObject {
    let store: GlucoseStore
    @Published private(set) var sourceName: String = ""

    private var source: GlucoseSource?

    init(store: GlucoseStore) {
        self.store = store
    }

    /// Pick the source from current settings.
    func configure(from settings: AppSettings) {
        let url = settings.nightscoutURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !url.isEmpty {
            swap(to: NightscoutSource(base: url, token: settings.nightscoutToken))
        } else {
            swap(to: SimulatedSource())
        }
    }

    private func swap(to newSource: GlucoseSource) {
        source?.stop()
        source = newSource
        sourceName = newSource.displayName
        newSource.start(into: store)
    }
}
