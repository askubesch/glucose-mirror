import Foundation
import Combine

/// Owns whichever GlucoseSource is active and feeds the shared store.
/// Uses Nightscout when a URL is set, otherwise the simulator. The real
/// G6 / G7 sources plug in here later without touching any view.
final class CGMController: ObservableObject {
    let store: GlucoseStore
    @Published private(set) var sourceName: String = ""
    @Published private(set) var status: String = ""

    private var source: GlucoseSource?

    init(store: GlucoseStore) {
        self.store = store
    }

    /// Pick the source from current settings.
    func configure(from settings: AppSettings) {
        let url = settings.nightscoutURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !url.isEmpty {
            status = "Connecting…"
            let ns = NightscoutSource(base: url, token: settings.nightscoutToken)
            ns.onStatus = { [weak self] msg in DispatchQueue.main.async { self?.status = msg } }
            swap(to: ns)
        } else {
            // No fake data: stay empty until a Nightscout URL is added.
            source?.stop()
            source = nil
            sourceName = ""
            store.replaceAll([])
            status = "Add your Nightscout URL in Settings to see your data"
        }
    }

    private func swap(to newSource: GlucoseSource) {
        source?.stop()
        source = newSource
        sourceName = newSource.displayName
        newSource.start(into: store)
    }
}
