import SwiftUI

@main
struct GlucoseMirrorApp: App {
    @StateObject private var store: GlucoseStore
    @StateObject private var controller: CGMController
    @StateObject private var settings = AppSettings()

    init() {
        let s = GlucoseStore()
        _store = StateObject(wrappedValue: s)
        _controller = StateObject(wrappedValue: CGMController(store: s))
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .environmentObject(controller)
                .environmentObject(settings)
                .preferredColorScheme(settings.darkMode ? .dark : .light)
                .onAppear {
                    controller.configure(from: settings)
                    WatchLink.shared.activate()
                }
                .onChange(of: store.readings) { _ in WatchLink.shared.send(store.readings) }
                .onChange(of: settings.transmitterID) { _ in controller.configure(from: settings) }
                .onChange(of: settings.sensorTypeRaw) { _ in controller.configure(from: settings) }
                .onChange(of: settings.nightscoutURL) { _ in controller.configure(from: settings) }
                .onChange(of: settings.shareUsername) { _ in controller.configure(from: settings) }
                .onChange(of: settings.sharePassword) { _ in controller.configure(from: settings) }
                .onChange(of: settings.shareUploadOn) { _ in controller.configure(from: settings) }
        }
    }
}
