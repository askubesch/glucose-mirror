import SwiftUI

struct GraphDetailView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State var startHours: Double
    private let ranges: [Double] = [1, 3, 6, 12, 24]
    private var dark: Bool { settings.darkMode }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 0) {
                ForEach(ranges, id: \.self) { r in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { startHours = r }
                    } label: {
                        Text(r == 1 ? "1 hr" : "\(Int(r)) hr")
                            .font(.system(size: 16, weight: startHours == r ? .semibold : .regular))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(startHours == r ? Theme.background(dark) : .clear)
                                    .shadow(color: startHours == r ? .black.opacity(0.12) : .clear, radius: 2, y: 1)
                            )
                            .foregroundColor(Theme.primaryText(dark))
                    }
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.innerDisc(dark)))
            .padding(.horizontal, 12)

            TrendGraph(readings: store.readings(within: startHours),
                       hours: startHours,
                       now: store.now,
                       settings: settings,
                       dark: dark)
                .padding(.horizontal, 8)

            Spacer()
        }
        .padding(.top, 10)
        .background(Theme.background(dark).ignoresSafeArea())
        .navigationTitle("Graph")
        .navigationBarTitleDisplayMode(.inline)
    }
}
