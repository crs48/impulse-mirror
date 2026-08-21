import Foundation

/// When a review period closes.
///
/// Until now the cadence was two integers and a `weekday == 1` literal spread
/// across `lastClose`, `nextClose` and `owedCloses`, so changing it meant
/// editing the scheduler, the identity string and the backfill window at once
/// and hoping the three still agreed. It is one value now: the coordinator asks
/// the schedule which instants are closes, and nothing else in the app knows.
///
/// The schedule deliberately does **not** own the digest window. Every close
/// still summarises the trailing seven days (`RealWeekDigest.build`), because a
/// six-hour window would sit under the evidence floor and settle silently —
/// which would exercise the pipeline's give-up path rather than its working one.
struct ReviewSchedule: Equatable {
    /// Weekdays a period closes on, in `Calendar`'s numbering (1 = Sunday).
    /// **Empty means every day.**
    let weekdays: Set<Int>
    /// Local hours at which a period closes, on each closing day.
    let hours: [Int]

    /// The shipping cadence: a week closes Sunday at 18:00 local (0045,
    /// rescheduled by 0050).
    static let weekly = ReviewSchedule(weekdays: [1], hours: [18])

    /// **The testing cadence, 1 Aug 2026.** Every day at 08:00 and 14:00 local,
    /// so the whole pipeline — wake, renew, generate, announce — can be watched
    /// twice a day instead of once a week.
    ///
    /// Two closes a day is what forced `closeKey` to carry the hour: at day
    /// resolution the 14:00 review would share an identity with the 08:00 one,
    /// `weekExists` would refuse it as already written, and the second run of
    /// every day would silently do nothing while looking healthy.
    static let twiceDaily = ReviewSchedule(weekdays: [], hours: [8, 14])

    /// The cadence in force. **`.weekly` again since 0061** — the twice-daily
    /// cadence was a way to watch the pipeline run without waiting for Sunday,
    /// and `scripts/verify-paid-loop.sh` and `verify-weekly-review.sh` now do
    /// that in ten minutes without changing what shipping users experience.
    ///
    /// Switch to `.twiceDaily` to watch it by hand on a device; the scheduling
    /// tests prove both cadences still behave, and `closeKey` carries the hour
    /// only under a multi-close cadence, so flipping back and forth does not
    /// orphan a stored review.
    ///
    /// A `var` so a test can pin the cadence it is reasoning about: the
    /// generation entry points read `.active` rather than taking a parameter,
    /// and a suite that asserts Sunday-shaped week keys would otherwise be
    /// asserting against whatever cadence happens to be configured.
    static var active = weekly

    /// Does a period close on this day at all?
    func isCloseDay(_ day: Date, calendar: Calendar) -> Bool {
        weekdays.isEmpty || weekdays.contains(calendar.component(.weekday, from: day))
    }

    /// Every close falling on `day`, ascending. Empty on a day nothing closes.
    func closes(on day: Date, calendar: Calendar) -> [Date] {
        guard isCloseDay(day, calendar: calendar) else { return [] }
        let ymd = calendar.dateComponents([.year, .month, .day], from: day)
        return hours.sorted().compactMap { hour in
            var comps = ymd
            comps.hour = hour
            return calendar.date(from: comps)
        }
    }

    /// How many closes a single day carries — the reason a close identity needs
    /// the hour, and the divisor for how far back the backfill has to look.
    var closesPerDay: Int { max(1, hours.count) }

    /// Days between one closing day and the next. Used only to size the search
    /// window, so an over-estimate is harmless and an under-estimate is not.
    var daysBetweenCloseDays: Int { weekdays.isEmpty ? 1 : 7 }
}
