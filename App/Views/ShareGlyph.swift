import SwiftUI

/// The Dexcom-style Share mark: a small upward cluster of dots, not a wifi arc.
struct ShareGlyph: View {
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let d = size.width * 0.19
            func dot(_ fx: CGFloat, _ fy: CGFloat) {
                let rect = CGRect(x: fx * size.width - d / 2,
                                  y: fy * size.height - d / 2,
                                  width: d, height: d)
                ctx.fill(Path(ellipseIn: rect), with: .color(color))
            }
            dot(0.50, 0.14)
            dot(0.33, 0.50); dot(0.67, 0.50)
            dot(0.16, 0.86); dot(0.50, 0.86); dot(0.84, 0.86)
        }
        .frame(width: 24, height: 20)
    }
}
