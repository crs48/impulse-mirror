import SwiftUI
import Charts

/// A word-sized trend line (Tufte sparkline, 0005). Neutral, axis-less, embeds in
/// buttons and rows.
struct Sparkline: View {
    let values: [Int]
    var height: CGFloat = 22
    var tint: Color = Tokens.chartPrimary

    var body: some View {
        Chart(Array(values.enumerated()), id: \.offset) { i, v in
            LineMark(x: .value("Day", i), y: .value("Count", v))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(tint)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
