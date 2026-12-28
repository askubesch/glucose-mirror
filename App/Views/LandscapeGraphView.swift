import SwiftUI

/// A wide landscape graph shown on tap. The app stays portrait-locked, so the
/// content is rotated to sit sideways inside the portrait window. Pull down
/// from the bottom of the phone to close.
struct LandscapeGraphView: View {
    @EnvironmentObject var store: GlucoseStore
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @Binding var hours: Double
    @State private var drag: CGFloat = 0

    private let ranges: [Double] = [1, 3, 6, 12, 24]
    private var dark: Bool { settings.darkMode }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Theme.background(dark).ignoresSafeArea()
                content
                    .frame(width: h, height: w)   // authored landscape, then rotated
                    .rotationEffect(.degrees(90))  // same direction as the Nightscout mod
                    .position(x: w / 2, y: h / 2)
            }
            .offset(y: drag)
            .gesture(
                DragGesture()
                    .onChanged { v in if v.translation.height > 0 { drag = v.translation.height } }
                    .onEnded { v in
                        if v.translation.height > 110 { dismiss() }
                        else { withAnimation(.easeOut(duration: 0.2)) { drag = 0 } }
                    }
            )
        }
    }

    private var content: some View {
        VStack(spacing: 14) {
            // Number + arrow centered at the top, with the pull-to-close hint off
            // to the side.
            ZStack {
                if let r = store.latest {
                    // Match the dots: black in light mode, white in dark mode.
                    let numColor = store.isStale
                        ? Theme.secondaryText(dark)
                        : Theme.dot(dark)
                    // The number stays dead-centered; the arrow is pinned just to
                    // the right of it as an overlay so it doesn't shift the number.
                    Text("\(r.value)")
                        .font(.system(size: 52, weight: .bold))
                        .foregroundColor(numColor)
                        .overlay(alignment: .trailing) {
                            if r.trend != .none {
                                ArrowGlyph(double: r.trend.isDouble)
                                    .fill(numColor)
                                    .frame(width: r.trend.isDouble ? 40 : 24, height: 34)
                                    .rotationEffect(.degrees(r.trend.pointerAngle))
                                    .frame(width: 46, height: 46)
                                    .alignmentGuide(.trailing) { d in d[.leading] - 10 }
                            }
                        }
                        .frame(maxWidth: .infinity)
                }
                HStack {
                    Spacer()
                    Text("pull down to close")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.secondaryText(dark))
                }
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 0) {
                ForEach(ranges, id: \.self) { r in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { hours = r }
                    } label: {
                        Text(r == 1 ? "1 hr" : "\(Int(r)) hr")
                            .font(.system(size: 16, weight: hours == r ? .semibold : .regular))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(hours == r ? Theme.background(dark) : .clear)
                                    .shadow(color: hours == r ? .black.opacity(0.12) : .clear, radius: 2, y: 1)
                            )
                            .foregroundColor(Theme.primaryText(dark))
                    }
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.innerDisc(dark)))

            TrendGraph(readings: store.readings(within: hours),
                       hours: hours,
                       now: store.now,
                       settings: settings,
                       dark: dark)
        }
        .padding(22)
    }
}
