import SwiftUI
import Charts

/// The Overview's one kind of chart (0094): a bar for every stretch somebody was
/// watching, as tall as its count.
///
/// No cap, which is the reason it exists. The home's dots stop at eight and say
/// nothing about it, on purpose (0073), so a busy hour has to be readable
/// somewhere. The tallest bar wears its number and the rest are read off the
/// axis.
struct OverviewChart: View {
    let bars: [OverviewPage.Bar]
    /// What they stand on: the page's own period, or any day for its hours.
    let axis: OverviewPeriod
    var height: CGFloat = 200
    /// Whether the bars grow from one count to the next. Not for a chart that is
    /// out of sight when its counts change: with the calendar open over the page,
    /// iOS stopped such a chart halfway and left it there, with bars at heights
    /// that were nobody's count.
    var moves = true

    var body: some View {
        let labels = axis.axisLabels
        Group {
            if let narrow = axis.narrowAxisLabels {
                // The full names while they fit side by side, and the short
                // ones once they do not: on a small phone with large text the
                // days ran together into "SunMon Tue WedThu".
                ViewThatFits(in: .horizontal) {
                    room(for: labels).overlay { chart(labels) }
                    chart(narrow)
                }
            } else {
                chart(labels)
            }
        }
        .frame(height: height)
        // The axis has a fixed width to fit into. The sentences around the
        // chart keep growing, and every bar still says its name and its number
        // to VoiceOver.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        // A bar changing height says "this day, then that day", which is true
        // between two weeks. Between a week and a month nothing became anything,
        // nor between two pairs of chosen dates, so those are new charts.
        .motion(moves ? Motion.response : nil, value: bars)
        .id(axis.scale == .custom ? AnyHashable(axis.interval) : AnyHashable(axis.scale))
    }

    /// The width the names need, and nothing to see. A chart takes any width it
    /// is given and never asks for one, so this asks for it: the counts at the
    /// side, then a column for every name, each as wide as the widest of them,
    /// because the chart's own columns are all one width.
    private func room(for labels: [Int: String]) -> some View {
        let names = Array(Set(labels.values))
        return HStack(spacing: Tokens.Space.xs) {
            Text((bars.countTicks.last ?? 0).formatted())
            ForEach(labels.keys.sorted(), id: \.self) { _ in
                ZStack { ForEach(names, id: \.self) { Text($0) } }
            }
        }
        .font(.amCaption)
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .hidden()
        .accessibilityHidden(true)
    }

    private func chart(_ labels: [Int: String]) -> some View {
        let ticks = bars.countTicks
        let peak = bars.peak
        return Chart(bars) { bar in
            // Slots as strings, so the scale gives every one of them the same
            // width and keeps the place of the ones nothing is drawn in.
            BarMark(x: .value("When", String(bar.slot)),
                    y: .value("Reaches", bar.count),
                    width: .ratio(0.6))
                .foregroundStyle(bar.isPartial ? Tokens.chartMuted : Tokens.chartPrimary)
                // Kept to the bars' own room. Over the first of them a wide
                // number ran into the counts at the side, and over the last one
                // off the card.
                .annotation(position: .top, spacing: 2,
                            overflowResolution: .init(x: .fit(to: .plot), y: .disabled)) {
                    if bar == peak {
                        Text(bar.count.formatted())
                            .font(.amCaption)
                            .foregroundStyle(Tokens.textPrimary)
                            // The card's own colour, so a grid line stops at
                            // the number instead of running through it.
                            .background(Tokens.surfaceRaised)
                    }
                }
                .accessibilityLabel(bar.name)
                .accessibilityValue(OverviewPage.reaches(bar.count))
        }
        .chartXScale(domain: axis.slots.indices.map(String.init))
        // Room at the top for the number the tallest bar wears.
        .chartYScale(domain: 0...(ticks.last ?? 1), range: .plotDimension(endPadding: 18))
        .chartXAxis {
            AxisMarks(values: labels.keys.sorted().map(String.init)) { mark in
                AxisValueLabel(collisionResolution: .disabled, verticalSpacing: Tokens.Space.s) {
                    if let slot = mark.as(String.self).flatMap(Int.init) {
                        Text(labels[slot] ?? "")
                            .font(.amCaption)
                            .foregroundStyle(Tokens.textSecondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: ticks) { _ in
                AxisGridLine().foregroundStyle(Tokens.divider)
                AxisValueLabel()
                    .font(.amCaption)
                    .foregroundStyle(Tokens.textSecondary)
            }
        }
    }
}
