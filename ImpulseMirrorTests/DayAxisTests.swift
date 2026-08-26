import XCTest
@testable import ImpulseMirror

/// The day-slicing predicate (`MirrorStats.onDay`), pure over an injected
/// `now`. This file used to also pin 0073's home day axis — `DayWindow`,
/// `DayPhrase`, the swipe selection — all deleted with the multi-mirror home
/// (0083 WP9); the slicing survives because the study dashboard's "today"
/// count reads through it.
@MainActor
final class DayAxisTests: XCTestCase {

    /// A fixed calendar in a fixed zone. Without this the DST case below is a
    /// coin flip on the machine's own zone, which is the opposite of a test.
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        c.locale = Locale(identifier: "en_US")
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func reach(_ at: Date, surface: Surface = .appIntent) -> Reach {
        Reach(at: at, surface: surface.rawValue, intercepted: true)
    }

    // MARK: - MirrorStats.onDay

    func testOnDayKeepsTheDayAndDropsBothNeighbours() {
        let day = date(2026, 8, 12)
        let reaches = [
            reach(date(2026, 8, 11, 23, 59)),   // the minute before
            reach(date(2026, 8, 12, 0, 0)),     // midnight, the day's first
            reach(date(2026, 8, 12, 13, 30)),
            reach(date(2026, 8, 12, 23, 59)),   // the day's last
            reach(date(2026, 8, 13, 0, 0)),     // midnight, already tomorrow
        ]
        let onDay = MirrorStats.onDay(reaches, day, calendar: cal)
        XCTAssertEqual(onDay.count, 3)
    }

    /// The half-open range is the whole point: `today(_:)`'s open-ended
    /// `>= startOfDay` would sweep in every later day too.
    func testOnDayDoesNotRunToTheEndOfTime() {
        let reaches = [reach(date(2026, 8, 12)), reach(date(2026, 9, 30))]
        XCTAssertEqual(MirrorStats.onDay(reaches, date(2026, 8, 12), calendar: cal).count, 1)
    }

    /// 2026-11-01 is a 25-hour day in Los Angeles. Adding a day to its start
    /// must land on the next midnight, not 23 hours in, or the last hour of
    /// the day falls out of its own bucket.
    func testOnDayCoversAllOfALongDSTDay() {
        let longDay = date(2026, 11, 1)
        let reaches = [
            reach(date(2026, 11, 1, 0, 30)),
            reach(date(2026, 11, 1, 23, 30)),   // hour 23 of a 25-hour day
            reach(date(2026, 11, 2, 0, 30)),
        ]
        XCTAssertEqual(MirrorStats.onDay(reaches, longDay, calendar: cal).count, 2)
    }

    /// A manual reflection is journaling, never a reach (`MirrorStats.reaches`,
    /// 0054). The day axis must not become a way around that rule.
    func testManualReachesAreStillExcludedOnAPastDay() {
        let day = date(2026, 8, 12)
        let reaches = [
            reach(date(2026, 8, 12, 9, 0)),
            reach(date(2026, 8, 12, 10, 0), surface: .manual),
        ]
        let counted = MirrorStats.onDay(MirrorStats.reaches(reaches), day, calendar: cal)
        XCTAssertEqual(counted.count, 1)
    }
}
