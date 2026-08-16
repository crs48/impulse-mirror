import Foundation

/// One day of the home screen, already aggregated (0073). A value, so a page
/// can be drawn from it without touching the store, and so the snapshot tests
/// can build one by hand.
struct DaySnapshot {
    /// `startOfDay` for the day this describes. Also the cache key.
    let day: Date
    /// 24 buckets, index == hour, from `MirrorStats.byHour`.
    let hourly: [Int]
    /// Per tracked app, from `MirrorStats.countByTarget`.
    let countsByTarget: [UUID: Int]

    var total: Int { hourly.reduce(0, +) }

    static func empty(_ day: Date) -> DaySnapshot {
        DaySnapshot(day: day, hourly: Array(repeating: 0, count: 24), countsByTarget: [:])
    }
}

/// Which days the home can swipe between (0073).
///
/// **Fourteen days, and no further** (Ananta): the swipe is for recent context,
/// not archaeology. The same span the mirror's bars cover, so the two screens
/// agree about how much recent history there is, and few enough pages that the
/// pager's `LazyHStack` never has to be clever. Reaching a day older than this
/// is a picker's job, and a picker sets the same selected day this window
/// hands out, so it can land later without disturbing any of this.
enum DayWindow {

    /// How far back the gesture goes.
    static let span = 14

    /// The swipeable days, **oldest first, today last** (the pager's natural
    /// left-to-right order, so the trailing anchor lands on today).
    ///
    /// `earliest` is the day of the first reach ever recorded; days before it
    /// are omitted rather than drawn empty, because a page for a day the app
    /// did not exist for says nothing true. A nil `earliest` (nothing recorded
    /// yet) collapses the window to today alone.
    static func days(earliest: Date?, now: Date = .now,
                     calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        guard let earliest else { return [today] }
        let floor = max(calendar.startOfDay(for: earliest),
                        calendar.date(byAdding: .day, value: -(span - 1), to: today) ?? today)
        // Walk forward from the floor. Counting days rather than adding a
        // fixed number of seconds keeps DST transitions from landing two
        // pages on the same date.
        var days: [Date] = []
        var day = min(floor, today)
        while day <= today {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
    }
}
