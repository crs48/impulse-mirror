import SwiftUI

/// Today's reaches as a dot column per hour (0060 mockup). One dot is one
/// reach, so the count is literally countable; no y-axis needed. Feed it the
/// 24-bucket histogram from `MirrorStats.byHour`.
///
/// The window is fixed 9 AM to 7 PM (decision 2026-07-31): a stable axis
/// every day beats one that shifts with the data. Reaches outside the window
/// render in muted gutter columns beyond the window's ends, on the same
/// baseline (decision 2026-08-04) — night activity is visible as night
/// activity instead of folding into the 9 AM stack and reading as morning.
/// The plot still never under-counts the day; the accessibility summary
/// reports the true total and peak.
struct DotPlot: View {
    let hourly: [Int]          // 24 buckets, hour 0...23
    var range: ClosedRange<Int> = 9...19
    var dot: CGFloat = 7
    /// Columns cap their rendered dots so one runaway hour cannot blow the
    /// layout; the summary still carries the real numbers.
    var maxDots = 8

    /// Breathing room between each gutter and the windowed columns, applied
    /// identically to the dot row and the label row so they stay aligned.
    /// The baseline runs under it, so the day reads as continuous.
    private let gutterGap: CGFloat = 10

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 0) {
                dotColumn(countBefore, muted: true)
                    .padding(.trailing, gutterGap)
                ForEach(Array(range), id: \.self) { hour in
                    dotColumn(count(at: hour), muted: false)
                }
                dotColumn(countAfter, muted: true)
                    .padding(.leading, gutterGap)
            }
            // A floor under the dot area: a quiet day is still a plot, not a
            // stray dot pressed against its own baseline. Four dots' worth of
            // air, whether or not any column uses it.
            .frame(minHeight: dot * 4 + 5 * 3, alignment: .bottom)
            // The full-width rule: the day's line, running under the gutters
            // too, so the window is visibly a stretch of a longer day.
            Rectangle()
                .fill(Tokens.divider)
                .frame(height: 1)
            // Labels sit centered under their own hour columns; the gutters
            // are deliberately unlabeled — the muted tone and the position
            // beyond the ticks say "outside the window" without a legend.
            HStack(alignment: .top, spacing: 0) {
                labelCell("")
                    .padding(.trailing, gutterGap)
                ForEach(Array(range), id: \.self) { hour in
                    labelCell(labeled(hour) ? Self.hourLabel(hour) : "")
                }
                labelCell("")
                    .padding(.leading, gutterGap)
            }
            .font(.amCaption)
            .foregroundStyle(Tokens.textTertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    /// One column of dots, bottom-aligned on the baseline. Gutter columns
    /// render muted: present, countable, but visibly off the clock.
    private func dotColumn(_ count: Int, muted: Bool) -> some View {
        VStack(spacing: 5) {
            ForEach(0..<min(count, maxDots), id: \.self) { _ in
                Circle()
                    .fill(muted ? Tokens.chartMuted : Tokens.chartPrimary)
                    .frame(width: dot, height: dot)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .bottom)
        // 0068 — keyed to the DATA, never to onAppear. A dot animates in when a
        // reach is logged; a snapshot render changes no state, so the golden
        // captures the settled plot and stays deterministic.
        .motion(Motion.content, value: count)
    }

    /// An equal-width cell in the label row; empty cells keep the grid so
    /// the labeled ones land under their columns.
    private func labelCell(_ text: String) -> some View {
        Text(text)
            .fixedSize()
            .frame(maxWidth: .infinity)
    }

    /// The three labelled hours: the window's ends and its middle.
    private func labeled(_ hour: Int) -> Bool {
        hour == range.lowerBound || hour == range.upperBound
            || hour == (range.lowerBound + range.upperBound) / 2
    }

    /// In-window columns are their own bucket, nothing more: the folding the
    /// edges used to do (pre-2026-08-04) belongs to the gutters now.
    private func count(at hour: Int) -> Int {
        guard hourly.count == 24 else { return 0 }
        return hourly[hour]
    }

    /// Everything before the window — midnight through 8 AM on the default
    /// range — pooled into the left gutter.
    private var countBefore: Int {
        guard hourly.count == 24, range.lowerBound > 0 else { return 0 }
        return hourly[0..<range.lowerBound].reduce(0, +)
    }

    /// Everything after the window, pooled into the right gutter.
    private var countAfter: Int {
        guard hourly.count == 24, range.upperBound < 23 else { return 0 }
        return hourly[(range.upperBound + 1)...23].reduce(0, +)
    }

    private var summary: String { Self.summary(hourly) }

    /// A sentence, not 23 dots, for VoiceOver. Static so the accessibility
    /// contract is unit-testable without rendering.
    static func summary(_ hourly: [Int]) -> String {
        let total = hourly.reduce(0, +)
        guard total > 0,
              let peak = hourly.indices.max(by: { hourly[$0] < hourly[$1] }),
              hourly[peak] > 0 else {
            return "No reaches today."
        }
        let times = total == 1 ? "once" : "\(total) times"
        return "Reached \(times) today, most between \(hourLabel(peak)) and \(hourLabel((peak + 1) % 24))."
    }

    /// Locale-aware hour label ("9 AM" or "09", per the user's clock).
    static func hourLabel(_ hour: Int) -> String {
        let cal = Calendar.current
        let base = cal.startOfDay(for: Date())
        let date = cal.date(byAdding: .hour, value: hour, to: base) ?? base
        return date.formatted(.dateTime.hour())
    }
}
