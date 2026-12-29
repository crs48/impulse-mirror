import Foundation
import SwiftData

/// The mirror's aggregation layer (0005, recast 0045) — **pure functions over
/// already-fetched reaches**, so the view renders them and the tests exercise the
/// very same code.
enum MirrorStats {

    /// **The one counting boundary.** Every `Reach` row is a reach — except the
    /// two non-reach citizens of the table: a `manual` one (a reflection the
    /// user started deliberately from the mirror is journaling, not a reach —
    /// 0054) and a `closeIntent` one (a session note answered after the app
    /// closed — 0087; the session's reach was already counted at the open).
    /// `byHand` starts from the mirror too, but it is a reach, so it counts (0094).
    /// One exclusion here keeps both out of the mirror, the weekly digest, and
    /// the research corpus at once, since all three consume this output.
    static let uncounted: Set<String> =
        [Surface.manual.rawValue, Surface.closeIntent.rawValue]

    @MainActor
    static func reaches(_ all: [Reach]) -> [Reach] {
        all.filter { !uncounted.contains($0.surface) }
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

    /// The reaches on `now`'s day — the home screen's substrate (0060): its
    /// headline, dot plot, and per-app counts all read one day of one fetch.
    @MainActor
    static func today(_ reaches: [Reach], now: Date = Date(),
                      calendar: Calendar = .current) -> [Reach] {
        let dayStart = calendar.startOfDay(for: now)
        return reaches.filter { $0.at >= dayStart }
    }

    /// The reaches that fall on `day`'s calendar date (0073, the home's day
    /// axis). `today(_:)` is this with `day = now` and no upper bound; a past
    /// day needs the half-open range, because "everything after midnight" is
    /// the whole future.
    @MainActor
    static func onDay(_ reaches: [Reach], _ day: Date,
                      calendar: Calendar = .current) -> [Reach] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return reaches.filter { $0.at >= start && $0.at < end }
    }

    /// Per-app counts keyed by target id (0060, the home rows' "14 today").
    /// Web reaches carry no `target` and fall out — the home card lists apps.
    @MainActor
    static func countByTarget(_ reaches: [Reach]) -> [UUID: Int] {
        reaches.reduce(into: [:]) { counts, r in
            guard let id = r.target?.id else { return }
            counts[id, default: 0] += 1
        }
    }

    /// 24 buckets, index == hour.
    @MainActor
    static func byHour(_ reaches: [Reach], calendar: Calendar = .current) -> [Int] {
        byHour(reaches.map(\.at), calendar: calendar)
    }

    /// The same, from dates that were already read off their rows. A model is slow
    /// to read, and the Overview counts a year of them three ways (0094).
    static func byHour(_ dates: [Date], calendar: Calendar = .current) -> [Int] {
        var counts = [Int](repeating: 0, count: 24)
        for at in dates { counts[calendar.component(.hour, from: at)] += 1 }
        return counts
    }

    /// How many of these dates fall in each of these stretches (0094): the
    /// Overview's days, weeks and months, which are the calendar's rather than a
    /// fixed number of days back from today. Oldest stretch first, and half-open
    /// like every other range here.
    static func counts(_ dates: [Date], in spans: [DateInterval]) -> [Int] {
        var counts = [Int](repeating: 0, count: spans.count)
        let ends = spans.map(\.end)
        for at in dates {
            if let i = ends.firstIndex(where: { at < $0 }), at >= spans[i].start { counts[i] += 1 }
        }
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

    /// The same three hours, but only when they stand out (0094): ten reaches more
    /// than any other three hours, and half as many again.
    ///
    /// Some three hours are always the heaviest. Out of a few reaches, or a day
    /// spread evenly, that is chance, and with two busy times a day it is half
    /// the story.
    static func clearPeakStart(_ hourCounts: [Int]) -> Int? {
        guard let start = peakWindowStart(hourCounts) else { return nil }
        func sum(_ from: Int) -> Int { (0..<3).reduce(0) { $0 + hourCounts[(from + $1) % 24] } }
        let (peak, next) = (sum(start), (3...21).map { sum(start + $0) }.max() ?? 0)
        return peak >= next + 10 && peak * 2 >= next * 3 ? start : nil
    }

    // MARK: - Trend

    /// This week (last 7 days, today included) against the 7 days before it.
    ///
    /// `hasFullPriorWeek` answers "is the comparison worth making", and until
    /// 0077 it answered a different question badly: it asked whether the
    /// EARLIEST REACH was older than the window, using first-reach as a stand-in
    /// for when we started watching. That is wrong in both directions — an app
    /// tracked for months that simply went quiet reported `false` and silently
    /// dropped its comparison, while an app removed halfway through the prior
    /// week reported `true` and compared a half-watched week to a whole one.
    ///
    /// Now the caller passes what it actually knows. `observed` is asked
    /// whether each window was covered end to end; a caller with no observation
    /// record (tests, fixtures) can pass nil and keep the old reach-based
    /// approximation, which is documented as an approximation rather than
    /// mistaken for the real thing.
    @MainActor
    static func weekOverWeek(_ reaches: [Reach], now: Date = Date(),
                             calendar: Calendar = .current,
                             observed: ((DateInterval) -> Bool)? = nil)
    -> (thisWeek: Int, previous: Int, hasFullPriorWeek: Bool) {
        let today = calendar.startOfDay(for: now)
        guard let weekStart = calendar.date(byAdding: .day, value: -6, to: today),
              let priorWeekStart = calendar.date(byAdding: .day, value: -13, to: today)
        else { return (0, 0, false) }
        let thisWeek = reaches.filter { $0.at >= weekStart }.count
        let previous = reaches.filter { $0.at >= priorWeekStart && $0.at < weekStart }.count
        let full: Bool
        if let observed {
            // BOTH windows have to be whole. A fully observed prior week is
            // useless as a baseline if this week is the one with the hole in it.
            full = observed(DateInterval(start: priorWeekStart, end: weekStart))
                && observed(DateInterval(start: weekStart, end: now))
        } else {
            full = (reaches.map(\.at).min()).map { $0 <= priorWeekStart } ?? false
        }
        return (thisWeek, previous, full)
    }
}
