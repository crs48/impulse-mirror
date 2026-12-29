import XCTest
@testable import ImpulseMirror

/// The home's day axis (0073): the day-slicing predicate and the copy that
/// names a day. Both are pure functions over an injected `now`, so every
/// branch is exercised here rather than on a device on the right afternoon.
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

    // MARK: - DayWindow

    func testWindowIsFourteenDaysEndingToday() {
        let now = date(2026, 8, 16)
        let days = DayWindow.days(earliest: date(2025, 1, 1), now: now, calendar: cal)
        XCTAssertEqual(days.count, 14)
        XCTAssertEqual(days.last, cal.startOfDay(for: now))
        XCTAssertEqual(days.first, cal.startOfDay(for: date(2026, 8, 3)))
    }

    /// A young store gets a short pager rather than pages for days the app was
    /// not installed for.
    func testWindowStopsAtTheFirstReach() {
        let now = date(2026, 8, 16)
        let days = DayWindow.days(earliest: date(2026, 8, 14, 21), now: now, calendar: cal)
        XCTAssertEqual(days.count, 3)
        XCTAssertEqual(days.first, cal.startOfDay(for: date(2026, 8, 14)))
    }

    func testWindowIsTodayAloneWhenNothingHasBeenRecorded() {
        let now = date(2026, 8, 16)
        XCTAssertEqual(DayWindow.days(earliest: nil, now: now, calendar: cal),
                       [cal.startOfDay(for: now)])
    }

    /// Walking a day at a time rather than adding 86,400 seconds: over a DST
    /// change the seconds arithmetic repeats a date and the pager grows a
    /// duplicate page.
    func testWindowHasNoDuplicateDaysAcrossDST() {
        let now = date(2026, 11, 5)
        let days = DayWindow.days(earliest: date(2026, 10, 1), now: now, calendar: cal)
        XCTAssertEqual(Set(days).count, days.count)
        XCTAssertEqual(days.count, 14)
    }

    // MARK: - DayWindow.selection (seeding and the midnight rollover)

    func testSelectionSeedsWithToday() {
        let window = DayWindow.days(earliest: date(2026, 8, 1), now: date(2026, 8, 16), calendar: cal)
        XCTAssertEqual(DayWindow.selection(current: nil, previousToday: nil, window: window),
                       window.last)
    }

    /// The bug this rule exists for: at midnight the day the user was standing
    /// on is still inside the window, so "is it still in the window?" leaves
    /// them on what is now yesterday. Standing on today has to move forward.
    func testSelectionFollowsMidnightWhenStandingOnToday() {
        let yesterday = cal.startOfDay(for: date(2026, 8, 16))
        let window = DayWindow.days(earliest: date(2026, 8, 1),
                                   now: date(2026, 8, 17), calendar: cal)
        XCTAssertTrue(window.contains(yesterday), "the old today is still in the new window")
        XCTAssertEqual(DayWindow.selection(current: yesterday,
                                           previousToday: yesterday,
                                           window: window),
                       cal.startOfDay(for: date(2026, 8, 17)))
    }

    /// Someone reading last Tuesday at 00:01 stays on last Tuesday.
    func testSelectionLeavesADeliberateDayAloneAcrossMidnight() {
        let tuesday = cal.startOfDay(for: date(2026, 8, 11))
        let window = DayWindow.days(earliest: date(2026, 8, 1),
                                   now: date(2026, 8, 17), calendar: cal)
        XCTAssertEqual(DayWindow.selection(current: tuesday,
                                           previousToday: cal.startOfDay(for: date(2026, 8, 16)),
                                           window: window),
                       tuesday)
    }

    /// A day that has aged out of the fourteen comes forward to today rather
    /// than leaving the pager pointed at a page that no longer exists.
    func testSelectionRecoversWhenTheDayFallsOffTheBack() {
        let window = DayWindow.days(earliest: date(2026, 1, 1),
                                   now: date(2026, 8, 17), calendar: cal)
        XCTAssertEqual(DayWindow.selection(current: cal.startOfDay(for: date(2026, 7, 1)),
                                           previousToday: cal.startOfDay(for: date(2026, 8, 16)),
                                           window: window),
                       window.last)
    }

    // MARK: - DayPhrase.when

    func testWhenNamesTheNearDaysRelatively() {
        let now = date(2026, 8, 16)
        XCTAssertEqual(DayPhrase.when(date(2026, 8, 16, 9), now: now, calendar: cal), "today")
        XCTAssertEqual(DayPhrase.when(date(2026, 8, 15, 23), now: now, calendar: cal), "yesterday")
    }

    /// Two relative days, then dates. No weekday form at any distance: it
    /// would be a third rule that expires after six days.
    func testWhenGoesStraightToTheDateAfterYesterday() {
        let now = date(2026, 8, 16)                       // a Sunday
        for (day, digits) in [(date(2026, 8, 14), "14"), (date(2026, 8, 9), "9")] {
            let phrase = DayPhrase.when(day, now: now, calendar: cal)
            XCTAssertTrue(phrase.hasPrefix("on "), phrase)
            XCTAssertTrue(phrase.contains(digits), phrase)
            XCTAssertTrue(phrase.contains("August"), phrase)
        }
    }

    /// Two days back is a date, not "on Friday".
    func testWhenNeverNamesAWeekday() {
        let now = date(2026, 8, 16)
        for back in 2...13 {
            let day = cal.date(byAdding: .day, value: -back, to: now)!
            let phrase = DayPhrase.when(day, now: now, calendar: cal)
            for weekday in ["Monday", "Tuesday", "Wednesday", "Thursday",
                            "Friday", "Saturday", "Sunday"] {
                XCTAssertFalse(phrase.contains(weekday), phrase)
            }
        }
    }

    /// Past the weekday window, a day in a previous year has to say which one.
    func testWhenCarriesTheYearOnceItIsNotThisOne() {
        let now = date(2026, 1, 10)
        let phrase = DayPhrase.when(date(2025, 12, 28), now: now, calendar: cal)
        XCTAssertTrue(phrase.contains("2025"), phrase)
    }

    /// In Beirut the clocks go forward at midnight, so that Sunday begins at
    /// 01:00 and is 23 hours long. It was still "Today" on the Monday (0094).
    func testADayWithoutAMidnightIsYesterdayTheDayAfter() {
        cal.timeZone = TimeZone(identifier: "Asia/Beirut")!
        let sunday = date(2027, 3, 28)
        XCTAssertEqual(cal.component(.hour, from: cal.startOfDay(for: sunday)), 1, "the day this is about")
        func title(on day: Date) -> String { DayPhrase.title(sunday, now: day, calendar: cal) }
        XCTAssertEqual(title(on: date(2027, 3, 28, 23)), "Today")
        XCTAssertEqual(title(on: date(2027, 3, 29, 0, 5)), "Yesterday")
        XCTAssertEqual(title(on: date(2027, 3, 29, 23)), "Yesterday")
        XCTAssertEqual(title(on: date(2027, 3, 30)), "March 28")
        XCTAssertEqual(DayPhrase.title(date(2027, 3, 27), now: sunday, calendar: cal), "Yesterday")
    }

    // MARK: - DayPhrase.headline

    /// Only today wears its day: on any other page the display line above has
    /// already said which day it is, in the loudest type on the screen.
    func testHeadlineOnlyNamesTheDayOnToday() {
        let now = date(2026, 8, 16)
        XCTAssertEqual(DayPhrase.headline(count: 23, day: now, now: now, calendar: cal),
                       "You reached for your apps 23 times today")
        XCTAssertEqual(DayPhrase.headline(count: 106, day: date(2026, 8, 15),
                                          now: now, calendar: cal),
                       "You reached for your apps 106 times")
        XCTAssertEqual(DayPhrase.headline(count: 41, day: date(2026, 8, 12),
                                          now: now, calendar: cal),
                       "You reached for your apps 41 times")
    }

    // MARK: - DayPhrase.display

    /// The line that stands where the greeting stands, so it has to be in the
    /// greeting's voice: a capitalized statement ending in a period.
    func testDisplayNamesTheDayInTheGreetingsVoice() {
        let now = date(2026, 8, 16)
        XCTAssertEqual(DayPhrase.display(now, now: now, calendar: cal), "Today.")
        XCTAssertEqual(DayPhrase.display(date(2026, 8, 15), now: now, calendar: cal),
                       "Yesterday.")
    }

    /// Everything before yesterday is a date, from two days back onward.
    func testDisplayIsADateFromTwoDaysBack() {
        let now = date(2026, 8, 16)
        for back in 2...13 {
            let day = cal.date(byAdding: .day, value: -back, to: now)!
            let line = DayPhrase.display(day, now: now, calendar: cal)
            XCTAssertTrue(line.contains("August"), line)
            XCTAssertTrue(line.hasSuffix("."), line)
        }
    }

    func testDisplayCarriesTheYearOnceItIsNotThisOne() {
        let now = date(2026, 1, 10)
        XCTAssertTrue(DayPhrase.display(date(2025, 12, 28), now: now, calendar: cal)
                          .contains("2025"))
    }

    /// "1 times" is the failure this branch exists to prevent.
    func testHeadlineSaysOnceForASingleReach() {
        let now = date(2026, 8, 16)
        XCTAssertEqual(DayPhrase.headline(count: 1, day: now, now: now, calendar: cal),
                       "You reached for your apps once today")
    }

    /// Today's empty state is a claim about a day still running; a past day's
    /// is settled, and the tense has to say so.
    func testHeadlineChangesTenseForAnEmptyPastDay() {
        let now = date(2026, 8, 16)
        XCTAssertEqual(DayPhrase.headline(count: 0, day: now, now: now, calendar: cal),
                       "You haven't reached for your apps today")
        XCTAssertEqual(DayPhrase.headline(count: 0, day: date(2026, 8, 15),
                                          now: now, calendar: cal),
                       "You didn't reach for your apps")
    }

    /// 0094 — the count takes in mirrors people named themselves, and a book is
    /// not one of your apps.
    func testHeadlineDoesNotCallEverythingAnApp() {
        let now = date(2026, 8, 16), past = date(2026, 8, 15)
        func line(_ count: Int, _ day: Date) -> String {
            DayPhrase.headline(count: count, day: day, onlyApps: false, now: now, calendar: cal)
        }
        XCTAssertEqual(line(9, now), "You reached for something 9 times today")
        XCTAssertEqual(line(1, past), "You reached for something once")
        XCTAssertEqual(line(0, now), "You haven't reached for anything today")
        XCTAssertEqual(line(0, past), "You didn't reach for anything")
    }

    /// 0094 — people name mirrors "GTA 6" and "PS5", and "GTA 6 2 times" is two
    /// numbers in a row. After a name like that the count is a word.
    func testACountIsAWordAfterANameThatEndsInANumber() {
        let said = [(1, "once"), (2, "twice"), (3, "three times"), (12, "twelve times"),
                    (21, "twenty-one times")]
        for (count, words) in said {
            XCTAssertEqual(DayPhrase.times(count, after: "GTA 6"), words)
        }
        for name in ["PS5", "bet365", "パズル６"] {
            XCTAssertEqual(DayPhrase.times(2, after: name), "twice", name)
        }
        for name in ["Instagram", "9GAG", "GTA (6)", ""] {
            XCTAssertEqual(DayPhrase.times(1, after: name), "once", name)
            XCTAssertEqual(DayPhrase.times(12, after: name), "12 times", name)
        }
    }

    /// House rule: no em dashes in user-facing copy.
    func testCopyCarriesNoEmDashes() {
        let now = date(2026, 8, 16)
        for back in 0...14 {
            let day = cal.date(byAdding: .day, value: -back, to: now)!
            for count in [0, 1, 14] {
                for onlyApps in [true, false] {
                    let line = DayPhrase.headline(count: count, day: day, onlyApps: onlyApps,
                                                  now: now, calendar: cal)
                    XCTAssertFalse(line.contains("\u{2014}"), line)
                }
            }
            XCTAssertFalse(DayPhrase.display(day, now: now, calendar: cal)
                               .contains("\u{2014}"))
        }
    }

    // MARK: - DayPhrase.rowDetail

    func testRowDetailOnlyWearsTheWordToday() {
        let now = date(2026, 8, 16)
        XCTAssertEqual(DayPhrase.rowDetail(count: 14, day: now, now: now, calendar: cal),
                       "14 today")
        XCTAssertEqual(DayPhrase.rowDetail(count: 14, day: date(2026, 8, 15),
                                           now: now, calendar: cal),
                       "14")
    }
}
