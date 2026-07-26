import Foundation
import SwiftData

/// The mirror's aggregation layer (0005, recast 0045) — **pure functions over
/// already-fetched reaches**, so the view renders them and the tests exercise the
/// very same code.
enum MirrorStats {

    /// **The one counting boundary.** Every `Reach` row is a reach — except a `manual`
    /// one (started from the mirror, not by reaching), which counts only if it ended in
    /// an open (the user continued on to the app). Paused reaches carry a coincident
    /// open and are non-manual, so they count (0045).
    @MainActor
    static func reaches(_ all: [Reach]) -> [Reach] {
        all.filter { $0.surface != Surface.manual || !$0.opens.isEmpty }
    }

    /// Confirmed opens — every actual foreground event across these reaches (0045).
    /// Multiple per reach when the app was re-opened inside the cooldown window.
    @MainActor
    static func opens(_ all: [Reach]) -> [Open] {
        all.flatMap { $0.opens }
    }

    // MARK: - Shapes

    struct DayCount: Identifiable {
        var id: Date { day }
        let day: Date
        let total: Int
    }

    // MARK: - Series

    /// Daily counts, oldest to newest, including empty days so gaps stay visible.
    @MainActor
    static func dailySeries(_ reaches: [Reach], days: Int,
                            now: Date = Date(), calendar: Calendar = .current) -> [DayCount] {
        let byDay = Dictionary(grouping: reaches, by: { calendar.startOfDay(for: $0.at) })
        let today = calendar.startOfDay(for: now)
        return (0..<days).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayCount(day: day, total: (byDay[day] ?? []).count)
        }
    }

    // MARK: - Breakdowns

    /// 24 buckets, index == hour.
    @MainActor
    static func byHour(_ reaches: [Reach], calendar: Calendar = .current) -> [Int] {
        var counts = [Int](repeating: 0, count: 24)
        for r in reaches { counts[calendar.component(.hour, from: r.at)] += 1 }
        return counts
    }

    /// Start hour of the heaviest 3-hour window (wrapping past midnight), or nil when
    /// there is nothing to peak.
    static func peakWindowStart(_ hourCounts: [Int]) -> Int? {
        guard hourCounts.reduce(0, +) > 0 else { return nil }
        var best = (start: 0, sum: -1)
        for start in 0..<24 {
            let sum = (0..<3).reduce(0) { $0 + hourCounts[(start + $1) % 24] }
            if sum > best.sum { best = (start, sum) }
        }
        return best.start
    }

    // MARK: - Trend

    /// This week (last 7 days, today included) against the 7 days before it.
    /// `hasFullPriorWeek` guards against comparing to days that hadn't happened yet.
    @MainActor
    static func weekOverWeek(_ reaches: [Reach], now: Date = Date(),
                             calendar: Calendar = .current)
    -> (thisWeek: Int, previous: Int, hasFullPriorWeek: Bool) {
        let today = calendar.startOfDay(for: now)
        guard let weekStart = calendar.date(byAdding: .day, value: -6, to: today),
              let priorWeekStart = calendar.date(byAdding: .day, value: -13, to: today)
        else { return (0, 0, false) }
        let thisWeek = reaches.filter { $0.at >= weekStart }.count
        let previous = reaches.filter { $0.at >= priorWeekStart && $0.at < weekStart }.count
        let full = (reaches.map(\.at).min()).map { $0 <= priorWeekStart } ?? false
        return (thisWeek, previous, full)
    }
}
