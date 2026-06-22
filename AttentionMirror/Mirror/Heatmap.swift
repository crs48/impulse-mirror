import SwiftUI

/// The "git-open-log" (0005): a grayscale dot grid where each day is a dot —
/// **size ∝ total activity, shade ∝ opens**. Deliberately impressionistic (a
/// texture of your month, not a precise dashboard); tap-for-exact lives elsewhere.
/// Honors Increase Contrast by widening the shade ramp.
struct Heatmap: View {
    let days: [MirrorStats.DayCount]   // oldest → newest
    var rows = 7

    @Environment(\.accessibilityShowButtonShapes) private var increaseContrast

    var body: some View {
        Canvas { ctx, size in
            guard !days.isEmpty else { return }
            let cols = Int(ceil(Double(days.count) / Double(rows)))
            let gx = size.width / CGFloat(max(cols, 1))
            let gy = size.height / CGFloat(rows)
            let cell = min(gx, gy)
            let maxTotal = max(1, days.map { $0.opens + $0.unconfirmed }.max() ?? 1)
            let maxOpens = max(1, days.map(\.opens).max() ?? 1)
            let floorShade = increaseContrast ? 0.12 : 0.06

            for (i, d) in days.enumerated() {
                let col = i / rows, row = i % rows
                let cx = gx * (CGFloat(col) + 0.5)
                let cy = gy * (CGFloat(row) + 0.5)
                let total = d.opens + d.unconfirmed
                let r = 1.5 + CGFloat(total) / CGFloat(maxTotal) * (cell / 2 - 2)
                let shade = total == 0 ? floorShade : 0.18 + 0.82 * CGFloat(d.opens) / CGFloat(maxOpens)
                let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(.primary.opacity(shade)))
            }
        }
        .frame(height: CGFloat(rows) * 15)
        .accessibilityElement()
        .accessibilityLabel("Open-log heatmap. Larger, darker dots mean more activity and more opens, across recent weeks.")
    }
}
