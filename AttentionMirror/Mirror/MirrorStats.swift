import Foundation
import SwiftData

/// The mirror's aggregation layer (0005, recast 0044) — **pure functions over
/// already-fetched attempts**, so the view renders them and the tests exercise the
/// very same code.
enum MirrorStats {

    /// **The one counting boundary.** A *reach* is an interception (we interposed) or
    /// a paused open (the app slid open with no interception) — both are the user
    /// reaching for the app. A `cooldown` open is *not* a reach; it's the resolution
    /// of one (0044). Manual reflections (started from the mirror, not by reaching)
    /// count only if an open resolved them — i.e. the user continued on to the app.
    @MainActor
    static func reaches(_ attempts: [Attempt]) -> [Attempt] {
        let resolved = Set(attempts.lazy
            .filter { $0.outcome == Outcome.cooldown }
            .compactMap { $0.resolvesId })
        return attempts.filter { a in
            switch a.outcome {
            case Outcome.interception: return a.surface != Surface.manual || resolved.contains(a.id)
            case Outcome.paused:       return true
            default:                   return false   // cooldown opens are opens, not reaches
            }
        }
    }

    /// Confirmed opens — every firing where the app actually came up (0044).
    @MainActor
    static func opens(_ attempts: [Attempt]) -> [Attempt] {
        attempts.filter { Outcome.opens.contains($0.outcome) }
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
    static func dailySeries(_ reaches: [Attempt], days: Int,
                            now: Date = Date(), calendar: Calendar = .current) -> [DayCount] {
        let byDay = Dictionary(grouping: reaches, by: { calendar.startOfDay(for: $0.startedAt) })
        let today = calendar.startOfDay(for: now)
        return (0..<days).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayCount(day: day, total: (byDay[day] ?? []).count)
        }
    }

    // MARK: - Breakdowns

    /// 24 buckets, index == hour.
    @MainActor
    static func byHour(_ reaches: [Attempt], calendar: Calendar = .current) -> [Int] {
        var counts = [Int](repeating: 0, count: 24)
        for a in reaches { counts[calendar.component(.hour, from: a.startedAt)] += 1 }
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
    static func weekOverWeek(_ reaches: [Attempt], now: Date = Date(),
                             calendar: Calendar = .current)
    -> (thisWeek: Int, previous: Int, hasFullPriorWeek: Bool) {
        let today = calendar.startOfDay(for: now)
        guard let weekStart = calendar.date(byAdding: .day, value: -6, to: today),
              let priorWeekStart = calendar.date(byAdding: .day, value: -13, to: today)
        else { return (0, 0, false) }
        let thisWeek = reaches.filter { $0.startedAt >= weekStart }.count
        let previous = reaches.filter { $0.startedAt >= priorWeekStart && $0.startedAt < weekStart }.count
        let full = (reaches.map(\.startedAt).min()).map { $0 <= priorWeekStart } ?? false
        return (thisWeek, previous, full)
    }
}
