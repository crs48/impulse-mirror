import SwiftUI

/// Today's reaches as a dot column per hour (0060 mockup). One dot is one
/// reach, so the count is literally countable; no y-axis needed. Feed it the
/// 24-bucket histogram from `MirrorStats.byHour`.
///
/// The window is fixed 9 AM to 7 PM (decision 2026-07-31): a stable axis
/// every day beats one that shifts with the data. Reaches outside the window
/// fold into the edge columns so the plot never under-counts the day; the
/// accessibility summary reports the true total and peak.
struct DotPlot: View {
    let hourly: [Int]          // 24 buckets, hour 0...23
    var range: ClosedRange<Int> = 9...19
    var dot: CGFloat = 7
    /// Columns cap their rendered dots so one runaway hour cannot blow the
    /// layout; the summary still carries the real numbers.
    var maxDots = 8

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(range), id: \.self) { hour in
                    VStack(spacing: 5) {
                        ForEach(0..<min(count(at: hour), maxDots), id: \.self) { _ in
                            Circle()
                                .fill(Tokens.chartPrimary)
                                .frame(width: dot, height: dot)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .bottom)
                }
            }
            Rectangle()
                .fill(Tokens.divider)
                .frame(height: 1)
            HStack {
                Text(Self.hourLabel(range.lowerBound))
                Spacer()
                Text(Self.hourLabel((range.lowerBound + range.upperBound) / 2))
                Spacer()
                Text(Self.hourLabel(range.upperBound))
            }
            .font(.amCaption)
            .foregroundStyle(Tokens.textTertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    /// The column's count: interior hours are their own bucket; the edge
    /// columns absorb everything before / after the window.
    private func count(at hour: Int) -> Int {
        guard hourly.count == 24 else { return 0 }
        if hour == range.lowerBound {
            return hourly[0...hour].reduce(0, +)
        }
        if hour == range.upperBound {
            return hourly[hour...23].reduce(0, +)
        }
        return hourly[hour]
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
