import Foundation
import SwiftData

/// The mirror's aggregation layer (0005) — **pure functions over already-fetched
/// attempts**, so the view renders them and the tests exercise the very same code.
///
/// It takes `[Attempt]` rather than fetching, for two reasons. The view's data is a
/// live `@Query` (fetching again here would be a second, non-reactive read), and a
/// pure function is directly testable. Before this, the file fetched its own rows,
/// which quietly made it a *second* implementation of the same maths: `MirrorView`
/// grew its own copies, this one drifted out of use, and the counting rule below was
/// applied in only one of them. Everything now funnels through `reaches`.
enum MirrorStats {

    /// **The one counting boundary.** Every statistic on the mirror starts here, so
    /// `isCountedReach` (Attempt.swift) can never be applied to some numbers and
    /// forgotten on others — the drift that let a manual journaling session count as
    /// an unconfirmed reach in one place and vanish in another.
    @MainActor
    static func reaches(_ attempts: [Attempt]) -> [Attempt] {
        attempts.filter(\.isCountedReach)
    }

    // MARK: - Shapes

    struct DayCount: Identifiable {
        var id: Date { day }
        let day: Date
        let total: Int          // every counted reach that day
        let opens: Int          // confirmed opens (Outcome.allOpens)
        let unconfirmed: Int    // reached, open never confirmed
    }

    /// `key == nil` is a real bucket, not an absence: silent paused/cooldown
    /// pass-throughs (0035) and reflections closed before answering carry no reason.
    /// The view supplies the label, so user-facing copy stays in the view.
    struct ReasonCount: Identifiable {
        var id: String { key ?? "\u{0000}none" }
        let key: String?
        let count: Int
    }

    // MARK: - Series

    /// Daily counts, oldest to newest, including empty days so gaps stay visible
    /// rather than silently compressing.
    @MainActor
    static func dailySeries(_ reaches: [Attempt], days: Int,
                            now: Date = Date(), calendar: Calendar = .current) -> [DayCount] {
        let byDay = Dictionary(grouping: reaches, by: { calendar.startOfDay(for: $0.startedAt) })
        let today = calendar.startOfDay(for: now)
        return (0..<days).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let items = byDay[day] ?? []
            // Silent pass-throughs (paused / cooldown) are confirmed opens: nothing
            // interposed, the app simply opened (0035).
            return DayCount(day: day,
                            total: items.count,
                            opens: items.filter { Outcome.allOpens.contains($0.outcome) }.count,
                            unconfirmed: items.filter { $0.outcome == Outcome.attempted }.count)
        }
    }

    /// Daily counts for a single reason bucket — one sparkline series.
    @MainActor
    static func dailyCounts(_ reaches: [Attempt], canonicalKey: String?, days: Int,
                            now: Date = Date(), calendar: Calendar = .current) -> [Int] {
        let matching = reaches.filter { $0.canonicalKey == canonicalKey }
        return dailySeries(matching, days: days, now: now, calendar: calendar).map(\.total)
    }

    // MARK: - Breakdowns

    /// Per-canonical-reason counts over **every** counted reach (not just confirmed
    /// opens), so the breakdown adds up to the attempts count shown beside it.
    @MainActor
    static func byCanonical(_ reaches: [Attempt]) -> [ReasonCount] {
        Dictionary(grouping: reaches, by: { $0.canonicalKey })
            .map { ReasonCount(key: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
    }

    /// 24 buckets, index == hour.
    @MainActor
    static func byHour(_ reaches: [Attempt], calendar: Calendar = .current) -> [Int] {
        var counts = [Int](repeating: 0, count: 24)
        for a in reaches { counts[calendar.component(.hour, from: a.startedAt)] += 1 }
        return counts
    }

    /// Start hour of the heaviest 3-hour window (wrapping past midnight), or nil when
    /// there is nothing to peak. The insight the hour chart exists for.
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
    ///
    /// `hasFullPriorWeek` is the honesty guard: without it a user two days into
    /// tracking gets "110% more than the week before", because the earlier week is
    /// mostly days that had not happened yet. That is a comparison against nothing.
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
