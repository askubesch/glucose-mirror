import SwiftUI

/// Kept for familiarity with the original layout. No events are logged.
struct EventsView: View {
    var body: some View {
        List {
            Section {
                Label("Add Event", systemImage: "plus.circle.fill")
                    .foregroundColor(.blue)
            }
            Section("Today") {
                Text("No Events").foregroundColor(.secondary)
            }
        }
        .navigationTitle("Events")
        .navigationBarTitleDisplayMode(.inline)
    }
}
