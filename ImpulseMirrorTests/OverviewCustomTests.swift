import SwiftData
import SwiftUI
import XCTest
#if os(iOS)
import notify
#endif
@testable import ImpulseMirror

/// The Overview's later half (0094): dates of one's own, the hours of the day,
/// and mirrors that are no app. The calendar, the clock and everything the tests
/// are built from are `OverviewTests`'.
extension OverviewTests {

    /// The page over chosen dates, both of them included.
    private func page(_ days: ClosedRange<Date>, _ apps: [Target], filter: OverviewFilter = OverviewFilter(),
                      _ reaches: [Reach]) -> OverviewPage {
        OverviewPage(period: OverviewPeriod(days, calendar: cal), apps: apps, filter: filter,
                     reaches: byApp(reaches), now: now)
    }

    /// The last so many days, today included.
    private func last(_ days: Int) -> ClosedRange<Date> {
        cal.date(byAdding: .day, value: 1 - days, to: now)!...now
    }

    /// The system puts a narrow space of its own between "9" and "PM".
    private func plain(_ sentence: String?) -> String? {
        sentence?.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// A mirror the person named themself.
    private func named(_ name: String, order: Int = 0) -> Target {
        let mirror = app(name, order: order)
        mirror.urlScheme = ""
        XCTAssertTrue(mirror.isCustom)
        return mirror
    }

    // MARK: - Chosen dates

    /// At whatever time of day they were picked.
    func testBothChosenDaysAreIncluded() {
        let days = OverviewPeriod(date(2026, 12, 1, 23, 59)...date(2026, 12, 4, 0, 1), calendar: cal)
        XCTAssertEqual(days.interval.start, date(2026, 12, 1, 0))
        XCTAssertEqual(days.interval.end, date(2026, 12, 5, 0))
        XCTAssertEqual(days.slots.count, 4)
        XCTAssertEqual(OverviewPeriod(now...now, calendar: cal).slots.count, 1, "the same day twice is that day")
    }

    /// Up to thirty-one days, up to twenty-six weeks, and longer than that.
    func testABarIsADayThenAWeekThenAMonth() {
        func units(_ days: Int...) -> [OverviewPeriod.Unit] {
            days.map { OverviewPeriod(last($0), calendar: cal).unit }
        }
        XCTAssertEqual(units(1, 31), [.day, .day])
        XCTAssertEqual(units(32, 182), [.week, .week])
        XCTAssertEqual(units(183, 800), [.month, .month])

        // An hour more or less, where the clocks change, is not a day.
        let autumn = OverviewPeriod(date(2026, 10, 10)...date(2026, 11, 9), calendar: cal)
        XCTAssertEqual(autumn.unit, .day)
        XCTAssertEqual(autumn.slots.count, 31)
        let spring = OverviewPeriod(date(2026, 2, 10)...date(2026, 3, 13), calendar: cal)
        XCTAssertEqual(spring.unit, .week, "thirty-two days, less an hour")
    }

    /// In Chile the clocks go forward at midnight, so one Sunday begins at one.
    func testADayWithoutAMidnightIsADay() {
        var chile = cal
        chile.timeZone = TimeZone(identifier: "America/Santiago")!
        let sunday = chile.date(from: DateComponents(year: 2026, month: 9, day: 6, hour: 12))!
        XCTAssertEqual(chile.component(.hour, from: chile.startOfDay(for: sunday)), 1)

        let days = chile.date(byAdding: .day, value: -1, to: sunday)!...sunday
        let weekend = OverviewPeriod(days, calendar: chile)
        let hour: TimeInterval = 3_600
        XCTAssertEqual(weekend.slots.map { $0?.duration }, [24 * hour, 23 * hour])
        XCTAssertEqual(weekend.previous.slots.count, 2)
        XCTAssertEqual(weekend.previous.interval.end, weekend.interval.start)
        XCTAssertEqual(weekend.next.slots.count, 2)
        XCTAssertEqual(weekend.next.interval.start, weekend.interval.end)
    }

    /// The weeks in between are whole ones, wherever a week starts.
    func testChosenWeeksAreTheCalendarsWeeks() {
        for first in [1, 2, 7] {
            let calendar = calendar(firstWeekday: first)
            let period = OverviewPeriod(date(2026, 10, 14)...date(2026, 12, 8), calendar: calendar)
            let starts = period.slots.compactMap { $0?.start }
            XCTAssertEqual(starts.first, date(2026, 10, 14, 0))
            XCTAssertEqual(Set(starts.dropFirst().map { calendar.component(.weekday, from: $0) }), [first])
            XCTAssertEqual(period.slots.last??.end, date(2026, 12, 9, 0))
        }
    }

    // MARK: - Where they come from

    func testCustomOpensOnTheLastThirtyDays() {
        let reddit = app("Reddit")
        reach(reddit, date(2026, 11, 16, 23, 59))
        reach(reddit, date(2026, 11, 17, 0))
        reach(reddit, now)
        let page = OverviewApps(in: ctx).page(OverviewPlace(scale: .custom), in: ctx, now: now, calendar: cal)
        XCTAssertEqual(page.title, "Nov 17 to Dec 16")
        XCTAssertEqual(page.bars.count, 30)
        XCTAssertEqual(page.headline, "You reached for Reddit 2 times in the last 30 days.")
    }

    /// Not before the first thing on record, not after today, and neither of the
    /// two past the other.
    func testNoDateLeavesTheDaysThereAre() {
        let earliest = date(2026, 12, 3, 9)
        let (today, everything) = (date(2026, 12, 16, 0), date(2026, 12, 3, 0)...date(2026, 12, 16, 0))
        func dates(_ from: Date, _ to: Date) -> ClosedRange<Date> {
            var place = OverviewPlace(scale: .custom)
            place.pick(from: from, to: to, now: now, calendar: cal)
            return place.dates(earliest: earliest, now: now, calendar: cal)
        }
        XCTAssertEqual(OverviewPlace().dates(earliest: earliest, now: now, calendar: cal), everything,
                       "thirty days ago there was nothing yet")
        XCTAssertEqual(dates(date(2020, 1, 1), date(2030, 1, 1)), everything)
        XCTAssertEqual(dates(date(2026, 12, 9), date(2026, 12, 5)), date(2026, 12, 5, 0)...date(2026, 12, 5, 0))
        XCTAssertEqual(OverviewPlace().dates(earliest: nil, now: now, calendar: cal), today...today)
        XCTAssertEqual(OverviewPlace.days(since: earliest, now: now, calendar: cal), everything)
    }

    /// An app that came later has later limits. The dates stay what was picked,
    /// for the apps they were picked for.
    func testOtherAppsNarrowTheDatesAndGiveThemBack() {
        let reddit = app("Reddit")
        let slack = app("Slack", watched: [(date(2026, 11, 20, 15), nil)], order: 1)
        let apps = OverviewApps(in: ctx)
        var place = OverviewPlace(scale: .custom)
        place.pick(from: date(2026, 11, 1), to: date(2026, 11, 30), now: now, calendar: cal)
        func title(_ filter: OverviewFilter) -> String {
            place.filter = filter
            return apps.page(place, in: ctx, now: now, calendar: cal).title
        }
        XCTAssertEqual(title(OverviewFilter(slack.id)), "Nov 20 to 30")
        XCTAssertEqual(title(OverviewFilter(reddit.id)), "Nov 1 to 30")
        place.scale = .week
        XCTAssertEqual(title(OverviewFilter()), "This week")
        place.scale = .custom
        XCTAssertEqual(title(OverviewFilter()), "Nov 1 to 30", "kept while another scale was up")
    }

    /// The rule `day` has: a page left open on today goes on to tomorrow with it.
    func testTodayMovesOnAndAPickedDateStays() {
        let tomorrow = date(2026, 12, 17, 0, 1)
        var place = OverviewPlace(scale: .custom)
        func dates() -> ClosedRange<Date> {
            place.dates(earliest: date(2024, 1, 1), now: tomorrow, calendar: cal)
        }
        XCTAssertEqual(dates(), date(2026, 11, 18, 0)...date(2026, 12, 17, 0))
        place.pick(from: date(2026, 12, 1), to: now, now: now, calendar: cal)
        XCTAssertEqual(dates(), date(2026, 12, 1, 0)...date(2026, 12, 17, 0))
        place.pick(from: date(2026, 12, 1), to: date(2026, 12, 15), now: now, calendar: cal)
        XCTAssertEqual(dates(), date(2026, 12, 1, 0)...date(2026, 12, 15, 0))
    }

    /// VoiceOver is told of another period. A chip and a date say themselves.
    func testOnlyAStepOrAScaleTurnsThePage() {
        let here = OverviewPlace()
        var there = here
        there.filter.toggle(UUID())
        there.pick(from: date(2026, 12, 1), to: now, now: now, calendar: cal)
        XCTAssertFalse(there.turnsPage(from: here))
        there.step(-1, earliest: date(2024, 1, 1), now: now, calendar: cal)
        XCTAssertTrue(there.turnsPage(from: here))
        XCTAssertTrue(OverviewPlace(scale: .custom).turnsPage(from: here))
    }

    // MARK: - What they are called

    func testHeadlinesOverChosenDates() {
        let reddit = app("Reddit")
        let rows = [date(2026, 12, 16, 9), date(2026, 12, 2), date(2026, 10, 1)].map { reach(reddit, $0) }
        func headline(_ days: ClosedRange<Date>) -> String { page(days, [reddit], rows).headline }
        XCTAssertEqual(headline(last(30)), "You reached for Reddit 2 times in the last 30 days.")
        XCTAssertEqual(headline(now...now), "You reached for Reddit once today.")
        // The two dates are just above, and too many days are not a number to read.
        XCTAssertEqual(headline(last(90)), "You reached for Reddit 3 times.")
        XCTAssertEqual(headline(date(2026, 12, 1)...date(2026, 12, 9)), "You reached for Reddit once.")
        XCTAssertEqual(headline(date(2026, 12, 3)...date(2026, 12, 9)), "You didn't reach for Reddit.")
        XCTAssertEqual(page(last(30), [reddit], []).headline,
                       "You haven't reached for Reddit in the last 30 days.")
        XCTAssertEqual(DayPhrase.times(1_234, calendar: cal), "1,234 times")
    }

    func testTitlesAndStampsOfChosenDates() {
        func period(_ from: Date, _ to: Date) -> OverviewPeriod { OverviewPeriod(from...to, calendar: cal) }
        XCTAssertEqual(period(date(2026, 12, 7), date(2026, 12, 13)).title(now: now), "Dec 7 to 13")
        XCTAssertEqual(period(date(2026, 12, 9), date(2026, 12, 9)).title(now: now), "Dec 9")
        XCTAssertEqual(period(date(2025, 11, 3), date(2026, 1, 9)).title(now: now), "Nov 3, 2025 to Jan 9")

        let at = date(2026, 1, 9, 21, 41)
        XCTAssertTrue(period(at, at).stamp(at).hasPrefix("9:41"), "one day, which the dates have named")
        XCTAssertTrue(period(date(2026, 1, 1), at).stamp(at).hasPrefix("Jan 9"))
        XCTAssertFalse(period(date(2026, 1, 1), at).stamp(at).contains("2026"))
        XCTAssertTrue(period(date(2025, 11, 3), at).stamp(at).hasPrefix("Jan 9, 2026"), "there are two years to be in")
    }

    /// Against the same number of days just before, and only once they are over.
    func testChosenDatesAreComparedWithAsManyBefore() {
        let reddit = app("Reddit")
        let rows = (0..<40).map { _ in reach(reddit, date(2026, 12, 1, 0)) }
            + (0..<50).map { _ in reach(reddit, date(2026, 11, 21, 0)) }
            + [reach(reddit, date(2026, 11, 20, 23, 59))]
        XCTAssertEqual(page(date(2026, 12, 1)...date(2026, 12, 10), [reddit], rows).comparison,
                       "That's down 20% from 50 in the 10 days before.")
        XCTAssertEqual(page(date(2026, 11, 21)...date(2026, 11, 21), [reddit], rows).comparison,
                       "That's up from 1 the day before.")
        XCTAssertNil(page(date(2026, 12, 1)...now, [reddit], rows).comparison, "today is not over")

        let new = app("Slack", watched: [(date(2026, 11, 25), nil)], order: 1)
        XCTAssertNil(page(date(2026, 12, 1)...date(2026, 12, 10), [new], []).comparison)
    }

    /// Nobody was watching for a stretch in the middle, and that is still not a
    /// week or a month without a reach.
    func testUnwatchedWeeksAndMonthsAreAbsent() {
        let reddit = app("Reddit", watched: [(date(2025, 1, 1), date(2026, 8, 30, 0)), (date(2026, 11, 1, 0), nil)])
        let weeks = page(date(2026, 8, 16)...now, [reddit], [])
        XCTAssertEqual(weeks.bars.map(\.slot), [0, 1] + Array(11...17))
        XCTAssertEqual(weeks.blankNote, "9 of these weeks are blank because the mirror was removed.")
        let months = page(date(2026, 1, 1)...now, [reddit], [])
        XCTAssertEqual(months.bars.map(\.slot), Array(0...7) + [10, 11])
        XCTAssertEqual(months.blankNote, "2 of these months are blank because the mirror was removed.")
    }

    // MARK: - Bars of part of a week

    /// One reach on every day, so that a short week is a low bar.
    private func daily(_ app: Target) -> [Reach] {
        (0..<550).map { reach(app, cal.date(byAdding: .day, value: -$0, to: now)!) }
    }

    /// Fewer days to reach on is not fewer reaches. The bar is drawn faint and the
    /// caption says which one it is; with only whole weeks it says what a bar is.
    func testAWeekCutShortIsMarkedAndSaidSo() {
        let reddit = app("Reddit")
        let rows = daily(reddit)
        let (wednesday, sunday) = (date(2026, 10, 14), date(2026, 10, 18))
        let saturday = date(2026, 12, 12)
        func weeks(_ from: Date, _ to: Date) -> (partial: [Int], note: String?) {
            let page = page(from...to, [reddit], rows)
            return (page.bars.filter(\.isPartial).map(\.slot), page.barNote)
        }
        XCTAssertEqual(weeks(wednesday, now).partial, [0, 9])
        XCTAssertEqual(weeks(wednesday, now).note, "The first and last bars cover only part of a week.")
        XCTAssertEqual(weeks(wednesday, saturday).partial, [0])
        XCTAssertEqual(weeks(wednesday, saturday).note, "The first bar covers only part of a week.")
        XCTAssertEqual(weeks(sunday, now).partial, [8])
        XCTAssertEqual(weeks(sunday, now).note, "The last bar covers only part of a week.")
        XCTAssertEqual(weeks(sunday, saturday).partial, [])
        XCTAssertEqual(weeks(sunday, saturday).note, "Each bar is a week.")
    }

    /// The same for the month a year is in the middle of. A bar with nothing in it
    /// has nothing to explain, and one on its own nothing to look small beside.
    func testAYearMarksTheMonthWeAreIn() {
        let reddit = app("Reddit")
        let rows = daily(reddit)
        let year = page(.year, nil, [reddit], rows)
        XCTAssertEqual(year.bars.filter(\.isPartial).map(\.slot), [11])
        XCTAssertEqual(year.barNote, "The last bar covers only part of a month.")
        XCTAssertNil(page(.year, nil, [reddit], [rows[60]]).barNote)
        XCTAssertNil(page(.year, date(2025, 8, 8), [reddit], rows).barNote, "a year that is over")
        for scale in [OverviewScale.day, .week, .month] {
            let page = page(scale, nil, [reddit], rows)
            XCTAssertFalse(page.bars.contains(where: \.isPartial), scale.rawValue)
            XCTAssertNil(page.barNote, scale.rawValue)
        }

        let new = app("Slack", watched: [(date(2026, 12, 2), nil)], order: 1)
        let first = page(.year, nil, [new], [reach(new, now)])
        XCTAssertEqual(first.bars.map(\.isPartial), [false])
        XCTAssertNil(first.barNote)
    }

    /// Two days of September beside a whole October look like a quiet month. The
    /// day a mirror was added is watched, so one added on the first has all of it.
    func testAMonthNobodyWatchedAllOfIsMarked() {
        func year(_ day: Date? = nil, _ watched: [(Date, Date?)]...) -> OverviewPage {
            let apps = watched.enumerated().map { app("App \($0.offset)", watched: $0.element, order: $0.offset) }
            return page(.year, day, apps, daily(apps[0]))
        }
        func partial(_ page: OverviewPage) -> [String] { page.bars.filter(\.isPartial).map(\.name) }

        let since = date(2026, 9, 29, 15)
        var shown = year(nil, [(since, nil)])
        XCTAssertEqual(partial(shown), ["Sep 29 to 30", "Dec 1 to 16"])

        shown = year(nil, [(date(2026, 9, 1, 15), nil)])
        XCTAssertEqual(partial(shown), ["Dec 1 to 16"], "from the first of the month on")

        shown = year(nil, [(since, nil)], [(date(2024, 1, 1), nil)])
        XCTAssertEqual(partial(shown), ["Dec 1 to 16"], "the other one was watched all along")

        shown = year(nil, [(since, nil)], [])
        XCTAssertEqual(partial(shown), ["Dec 1 to 16"], "nothing says when the other one was")

        // Removed on the tenth and back on the twentieth, in a year that is over.
        shown = year(date(2025, 8, 8), [(date(2024, 1, 1), date(2025, 8, 10, 9)), (date(2025, 8, 20), nil)])
        XCTAssertEqual(partial(shown), ["August"])
        XCTAssertEqual(shown.barNote, "One of these bars covers only part of a month.")
        shown = year(date(2025, 8, 8), [(date(2024, 1, 1), date(2025, 8, 10, 9)), (date(2025, 9, 20), nil)])
        XCTAssertEqual(partial(shown), ["Aug 1 to 10, 2025", "Sep 20 to 30, 2025"])
        XCTAssertEqual(shown.barNote, "2 of these bars cover only part of a month.")
        shown = year(date(2025, 8, 8), [(date(2024, 1, 1), date(2025, 8, 10, 9)), (date(2025, 8, 10, 11), nil)])
        XCTAssertEqual(partial(shown), [], "every day was watched")
    }

    /// The first bar is the first one drawn, wherever in the year it stands.
    func testTheCaptionCountsTheBarsThatAreThere() {
        let reddit = app("Reddit", watched: [(date(2026, 9, 29), nil)])
        let rows = (0..<79).map { reach(reddit, cal.date(byAdding: .day, value: -$0, to: now)!) }
        let year = page(.year, nil, [reddit], rows)
        XCTAssertEqual(year.bars.map(\.slot), [8, 9, 10, 11])
        XCTAssertEqual(year.barNote, "The first and last bars cover only part of a month.")
        XCTAssertEqual(page(.year, nil, [reddit], Array(rows.suffix(20))).barNote,
                       "The first bar covers only part of a month.", "nothing in December to explain")
    }

    /// Only an eye can see a faint bar, so its name says which days are in it.
    func testAPartialBarIsNamedByItsDays() {
        let reddit = app("Reddit")
        let rows = daily(reddit)
        let weeks = page(date(2026, 10, 14)...now, [reddit], rows).bars.map(\.name)
        XCTAssertEqual(weeks.prefix(2), ["Oct 14 to 17", "Oct 18 to 24"])
        XCTAssertEqual(weeks.last, "Dec 13 to 16")
        XCTAssertEqual(page(.year, nil, [reddit], rows).bars.suffix(2).map(\.name), ["November", "Dec 1 to 16"])
        let months = page(date(2025, 6, 20)...now, [reddit], rows).bars.map(\.name)
        XCTAssertEqual(months.prefix(2), ["Jun 20 to 30, 2025", "July 2025"], "two years to be in")
        XCTAssertEqual(months.suffix(2), ["November 2026", "Dec 1 to 16"])
    }

    // MARK: - Their axis

    func testTheAxisSaysWhatABarIs() {
        func axis(_ from: Date, _ to: Date) -> [Int: String] { OverviewPeriod(from...to, calendar: cal).axisLabels }
        func narrow(_ from: Date, _ to: Date) -> [Int: String]? {
            OverviewPeriod(from...to, calendar: cal).narrowAxisLabels
        }
        // Days: by name for a week of them, and by date, with the month where one starts.
        XCTAssertEqual(axis(date(2026, 12, 14), now), [0: "Mon", 1: "Tue", 2: "Wed"])
        XCTAssertEqual(axis(date(2026, 11, 17), now), [0: "Nov 17", 7: "24", 14: "Dec 1", 21: "8", 28: "15"])
        XCTAssertEqual(narrow(date(2026, 11, 17), now), [0: "Nov 17", 14: "Dec 1", 28: "15"])

        // Weeks: by the month they start in.
        XCTAssertEqual(axis(date(2026, 10, 14), now), [0: "Oct", 3: "Nov", 8: "Dec"])
        XCTAssertEqual(narrow(date(2026, 10, 14), now), [0: "O", 3: "N", 8: "D"])
        XCTAssertEqual(axis(date(2026, 7, 27), now), [1: "Aug", 6: "Sep", 10: "Oct", 14: "Nov", 19: "Dec"],
                       "August would run into July")
        XCTAssertEqual(axis(date(2026, 11, 27), date(2027, 1, 4)), [0: "Nov", 2: "Dec", 6: "Jan"],
                       "with room for both")

        // Months: by initial, and by the year once there are too many of them.
        XCTAssertEqual((0..<14).compactMap { axis(date(2025, 11, 3), now)[$0] }.joined(), "NDJFMAMJJASOND")
        XCTAssertEqual(narrow(date(2025, 11, 3), now), [2: "2026"])
        XCTAssertEqual(axis(date(2024, 11, 3), now), [2: "2025", 14: "2026"])
    }

    // MARK: - When you reach

    /// The reaches above it and no others: inside the dates, of the chosen apps,
    /// and only what counts.
    func testTheHoursAddUpTheSameReaches() {
        let (reddit, slack) = (app("Reddit"), app("Slack", order: 1))
        let rows = [reach(reddit, date(2026, 12, 14, 21, 5)), reach(reddit, date(2026, 12, 15, 21, 50)),
                    reach(slack, date(2026, 12, 15, 9)), reach(reddit, date(2026, 12, 15, 10), .manual),
                    reach(reddit, date(2026, 12, 8, 7))]
        let week = page(.week, nil, [reddit, slack], rows)
        XCTAssertEqual(week.hours.map(\.slot), [9, 21])
        XCTAssertEqual(week.hours.map(\.count), [1, 2])
        XCTAssertEqual(week.hours.map { plain($0.name) }, ["9 AM to 10 AM", "9 PM to 10 PM"])
        XCTAssertEqual(week.clock.slots.count, 24)
        XCTAssertEqual(page(.week, nil, [reddit, slack], filter: OverviewFilter(slack.id), rows).hours.map(\.slot), [9])

        XCTAssertTrue(page(.day, date(2026, 12, 15), [reddit, slack], rows).hours.isEmpty,
                      "a day's own bars are the hours")
        XCTAssertEqual(page(now...now, [reddit], [reach(reddit, now)]).hours.map(\.slot), [14],
                       "a chosen day has one bar, and that is not the hours")
        XCTAssertTrue(page(.week, nil, [reddit], []).hours.isEmpty)
    }

    /// Some three hours are always the heaviest. A sentence says so only when they
    /// stand out.
    func testAPeakIsNamedOnlyWhenItStandsOut() {
        func start(_ hours: ClosedRange<Int>..., each counts: Int..., rest: Int = 0) -> Int? {
            var day = [Int](repeating: rest, count: 24)
            for (three, count) in zip(hours, counts) { for hour in three { day[hour % 24] = count } }
            return MirrorStats.clearPeakStart(day)
        }
        XCTAssertNil(MirrorStats.clearPeakStart([Int](repeating: 0, count: 24)))
        XCTAssertNil(start(21...23, each: 3), "nine reaches")
        XCTAssertEqual(start(21...23, each: 4), 21)
        XCTAssertNil(start(8...10, 21...23, each: 20, 20), "two busy times a day")
        XCTAssertNil(start(21...23, each: 14, rest: 10), "an even day")
        XCTAssertNil(start(8...10, 21...23, each: 20, 29), "more, but not by half")
        XCTAssertEqual(start(8...10, 21...23, each: 20, 30), 21)
        XCTAssertEqual(start(23...25, each: 9, rest: 1), 23, "across midnight")

        let reddit = app("Reddit")
        let evenings = (0..<12).map { reach(reddit, date(2026, 12, 2 + $0, 21 + $0 % 3)) }
        XCTAssertEqual(plain(page(last(30), [reddit], evenings).hoursNote),
                       "You reached most often between 9 PM and 12 AM.")
        XCTAssertNil(page(last(30), [reddit], Array(evenings.prefix(5))).hoursNote)
    }

    // MARK: - Mirrors that are no app

    /// The home's words: "something" and "anything" as soon as one of them may be a
    /// book. A name is still a name.
    func testAMirrorThatIsNoAppIsNotCalledOne() {
        let real = ["Reddit", "Slack", "X"].enumerated().map { app($1, order: $0) }
        let (hobbit, gta) = (named("The Hobbit", order: 3), named("GTA 6", order: 4))
        let apps = real + [hobbit, gta]
        let rows = (apps + [gta]).map { reach($0, date(2026, 12, 15)) }
        func week(_ chosen: [Target], _ rows: [Reach]) -> OverviewPage {
            page(.week, nil, apps, filter: OverviewFilter(Set(chosen.map(\.id))), rows)
        }
        XCTAssertEqual(week([], rows).headline, "You reached for something 6 times this week.")
        XCTAssertEqual(week([], []).headline, "You haven't reached for anything this week.")
        XCTAssertEqual(week([], rows).byAppTitle, "By mirror")

        XCTAssertEqual(week(real + [hobbit], rows).headline, "You reached for something 4 times this week.")
        XCTAssertEqual(week([hobbit, gta], rows).headline, "You reached for The Hobbit and GTA 6 three times this week.")
        XCTAssertEqual(week([gta], rows).headline, "You reached for GTA 6 twice this week.")

        // Among real apps nothing changes.
        XCTAssertEqual(week(real, rows).byAppTitle, "By app")
        XCTAssertEqual(page(.week, nil, real, rows).headline, "You reached for your apps 3 times this week.")
        XCTAssertEqual(page(.week, date(2020, 1, 1), apps, filter: OverviewFilter(Set(([hobbit] + real).map(\.id))), [])
            .headline, "You didn't have these mirrors yet.")
    }

    func testTheChipForAllOfThemSaysMirrors() {
        app("Reddit", watched: [(date(2024, 1, 1), nil)])
        XCTAssertEqual(OverviewApps(in: ctx).allTitle, "All apps")
        _ = named("The Hobbit", order: 1)
        XCTAssertEqual(OverviewApps(in: ctx).allTitle, "All mirrors")
    }

    // MARK: - Asking an AI

    /// The whole log is what is offered, so whatever is on screen does not matter.
    func testTheLogIsOfferedOnceThereIsOne() throws {
        let reddit = app("Reddit")
        XCTAssertFalse(OverviewApps(in: ctx).hasReaches)
        for surface in MirrorStats.uncounted {
            reach(reddit, date(2024, 5, 4), Surface(rawValue: surface)!)
        }
        XCTAssertFalse(OverviewApps(in: ctx).hasReaches, "the drawer would have nothing to ask about")
        #if os(iOS)
        let (page, screen) = try show(OverviewPlace())
        XCTAssertTrue(screen.eventually { screen.texts.contains(page.headline) })
        XCTAssertFalse(screen.texts.contains("Ask an AI about your data"))
        #endif
        reach(reddit, date(2024, 5, 5))
        XCTAssertTrue(OverviewApps(in: ctx).hasReaches)
    }

    /// "You didn't reach for Monsters, Inc.." had two.
    func testANameWithAFullStopOfItsOwnEndsTheSentence() {
        let film = named("Monsters, Inc.")
        XCTAssertEqual(page(.week, date(2026, 12, 9), [film], []).headline, "You didn't reach for Monsters, Inc.")
        XCTAssertEqual(page(.week, nil, [film], []).headline, "You haven't reached for Monsters, Inc. this week.")
    }

    // MARK: - Two with one name

    /// A removed mirror's name can be given to another one.
    func testARemovedMirrorSaysSoWhereItsNameIsTaken() {
        let (old, new) = (named("GTA"), named("GTA", order: 1))
        let hobbit = named("The Hobbit", order: 2)
        old.isTracked = false
        hobbit.isTracked = false
        let rows = [reach(new, now), reach(new, now), reach(old, now, words: "bored"), reach(hobbit, now)]
        let apps = OverviewApps(in: ctx)
        XCTAssertEqual(apps.all.map { apps.names[$0.id] }, ["GTA", "GTA (removed)", "The Hobbit"])

        let page = page(.week, nil, apps.all, filter: OverviewFilter([old.id, new.id]), rows)
        XCTAssertEqual(page.headline, "You reached for GTA and GTA (removed) 3 times this week.")
        XCTAssertEqual(page.byApp.map(\.name), ["GTA", "GTA (removed)"])
        XCTAssertEqual(page.words.map(\.app), ["GTA (removed)"])

        // One name to the app, however they spell it.
        new.displayName = "gta"
        XCTAssertEqual(OverviewPage.names(of: [new, old]), [new.id: "gta", old.id: "GTA (removed)"])
    }

    func testTwoRemovedNamesakesStayDistinctAcrossTheOverview() {
        let old = named("GTA"), later = named("gta", order: 1)
        old.trackedSince = date(2025, 1, 1)
        later.trackedSince = date(2026, 1, 1)
        old.isTracked = false
        later.isTracked = false
        let rows = [reach(old, now, words: "one"), reach(later, now - 60, words: "two")]
        let apps = OverviewApps(in: ctx)
        let expected = [old.id: "GTA (removed)", later.id: "gta (removed 2)"]
        XCTAssertEqual(apps.names, expected)
        XCTAssertEqual(OverviewPage.names(of: [later, old]), expected, "independent of fetch order")
        let page = page(.week, nil, apps.all, rows)
        XCTAssertEqual(page.byApp.map(\.name), ["GTA (removed)", "gta (removed 2)"])
        XCTAssertEqual(page.words.map(\.app), page.byApp.map(\.name))

        let literal = named("GTA (removed)")
        let names = OverviewPage.names(of: [old, later, literal])
        XCTAssertEqual(names[literal.id], "GTA (removed)")
        XCTAssertEqual(Set(names.values.map(MirrorName.key)).count, 3)
    }

    #if canImport(UIKit)
    // MARK: - On a screen

    /// On a phone 375 points wide, at the ordinary size, and as tall as every chip.
    func testTheFiveScalesShareALineOnASmallPhone() {
        func height(_ phone: CGFloat, _ type: DynamicTypeSize) -> CGFloat {
            UIHostingController(rootView: ScaleChips(scale: .constant(.custom)).dynamicTypeSize(type))
                .sizeThatFits(in: CGSize(width: phone - 2 * Tokens.gutter, height: .greatestFiniteMagnitude)).height
        }
        XCTAssertEqual(height(375, .large), Tokens.secondaryHeight)
        XCTAssertGreaterThan(height(320, .large), Tokens.secondaryHeight, "wrapped, rather than cut off")
        XCTAssertGreaterThan(height(375, .accessibility2), Tokens.secondaryHeight)
    }

    /// A date picker never wraps and never shrinks. On the narrowest phone it took
    /// the whole page sideways with it, at the largest sizes, and the page's own
    /// scroll view grew along, so it is measured against the phone.
    func testTheDatesFitTheNarrowestPhoneAtEverySize() throws {
        reach(app("Reddit"), .now)
        try ctx.save()
        for type in [DynamicTypeSize.large, .xxxLarge, .accessibility3, .accessibility5] {
            onScreen(OverviewPlace(scale: .custom), width: 320, type: type) { scrolls in
                for scroll in scrolls {
                    XCTAssertLessThanOrEqual(scroll.contentSize.width, 320, "\(type)")
                }
            }
        }
    }
    #endif

    #if os(iOS)
    /// iOS measures a new date field with today's date in it and leaves it at that:
    /// a wider date came out short ("11/30/26") and a narrower one beside a gap.
    /// Today cannot be as wide as both of these.
    func testADateFieldIsAsWideAsItsDate() throws {
        let days = [(1, 1), (11, 30)].map { month, day in
            Calendar.current.date(from: DateComponents(year: 2024, month: month, day: day))!
        }
        let screen = try XCTUnwrap(TestScreen(VStack {
            ForEach(days, id: \.self) { DayField(name: "From", date: $0, days: days[0]...Date.now) { _ in } }
        }))
        addTeardownBlock { @MainActor in screen.close() }
        XCTAssertTrue(screen.eventually {
            let fields = screen.views(UIDatePicker.self)
            return fields.count == days.count && fields.allSatisfy {
                abs($0.bounds.width - $0.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width) < 1
            }
        })
    }

    /// The page as somebody sees it, in the calendar of the device.
    private func show(_ place: OverviewPlace) throws -> (page: OverviewPage, screen: TestScreen) {
        try ctx.save()
        let page = OverviewApps(in: ctx).page(place, in: ctx)
        let screen = try XCTUnwrap(TestScreen(NavigationStack { OverviewView(place) }
            .modelContainer(ctx.container)))
        addTeardownBlock { @MainActor in screen.close() }
        return (page, screen)
    }

    /// Whole parts of the page could be taken off it without a test noticing.
    func testThePageSaysAllThatItWorkedOut() throws {
        func at(_ month: Int, _ day: Int, _ hour: Int = 21) -> Date {
            Calendar.current.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
        }
        let (reddit, slack) = (app("Reddit", watched: [(at(1, 1), nil)]),
                               app("Slack", watched: [(at(1, 1), nil)], order: 1))
        for day in 10...30 { reach(reddit, at(10, day), words: "bored") }
        for day in 1...12 { reach(reddit, at(8, day)) }
        reach(slack, at(11, 20, 9), .closeIntent, words: "nothing new")
        reach(slack, at(11, 20, 9))
        var place = OverviewPlace(scale: .custom)
        place.pick(from: at(10, 9), to: at(12, 17))

        let (page, screen) = try show(place)
        let said = [page.headline, try XCTUnwrap(page.barNote), try XCTUnwrap(page.comparison),
                    page.byAppTitle, "When you reach", try XCTUnwrap(page.hoursNote),
                    "Your reflections", "What you noticed after closing", "Ask an AI about your data"]
        XCTAssertTrue(screen.eventually { screen.texts.contains(page.headline) })
        let texts = screen.texts
        for sentence in said + (page.bars + page.hours).map(\.name) {
            XCTAssertTrue(texts.contains(sentence), sentence)
        }

        // Twenty of the twenty-one, and all of them only for as long as this
        // period is on screen.
        XCTAssertEqual(texts.filter { $0.contains("bored") }.count, 20)
        XCTAssertTrue(screen.press("Show all"))
        XCTAssertTrue(screen.eventually { !screen.texts.contains("Show all") })
        for scale in ["Month", "Custom"] {
            XCTAssertTrue(screen.press(scale))
            screen.spin(0.5)
        }
        XCTAssertTrue(screen.eventually { screen.texts.contains("Show all") })
    }

    /// In a second window on a Mac. The page went on asking about it, and nothing
    /// on it could put that right.
    func testAnAppThatHasLeftTheListIsLetGo() throws {
        let (reddit, gone) = (app("Reddit"), app("Slack", order: 1))
        reach(reddit, .now)
        gone.isTracked = false
        let list = OverviewApps(in: ctx).all
        XCTAssertEqual(OverviewFilter([gone.id, reddit.id]).kept(among: list), OverviewFilter(reddit.id))
        XCTAssertEqual(OverviewFilter(gone.id).kept(among: list), OverviewFilter(), "every app again")

        let (_, screen) = try show(OverviewPlace(filter: OverviewFilter(gone.id)))
        let all = OverviewApps(in: ctx).page(OverviewPlace(), in: ctx).headline
        XCTAssertTrue(screen.eventually { screen.texts.contains(all) }, all)
    }

    /// Locking takes away what the page shows, and not the page. Taken for the
    /// page, it closed the drawer, and on a Mac, which locks as soon as another app
    /// comes forward, that app lost the file it was reading.
    func testTheDrawerStaysWhenThePageUnderItLocks() throws {
        // A simulator has no passcode, so without a face there is nothing to lock.
        let (wasLocked, hadAFace) = (AppLock.shared.enabled, BiometricLock.isAvailable)
        let enrollment = "com.apple.BiometricKit.enrollmentChanged"
        var token: Int32 = 0
        notify_register_check(enrollment, &token)
        notify_set_state(token, 1)
        notify_post(enrollment)
        AppLock.shared.enabled = false
        addTeardownBlock { @MainActor in
            AppLock.shared.enabled = wasLocked
            notify_set_state(token, hadAFace ? 1 : 0)
            notify_post(enrollment)
            notify_cancel(token)
            ReflectionsExport.cleanup()
        }

        reach(app("Reddit"), .now)
        let (_, screen) = try show(OverviewPlace())
        guard screen.eventually({ BiometricLock.isAvailable }) else { throw XCTSkip("no face to enroll here") }
        XCTAssertTrue(screen.eventually { screen.press("Ask an AI about your data") })
        XCTAssertTrue(screen.eventually { screen.cover != nil })
        screen.spin(0.7)

        AppLock.shared.enabled = true
        XCTAssertTrue(screen.eventually { screen.texts.contains("Unlock") })
        screen.spin(0.7)
        XCTAssertNotNil(screen.cover)
        XCTAssertTrue(FileManager.default.fileExists(atPath: FileManager.default.temporaryDirectory
            .appendingPathComponent("impulse-mirror-export.json").path))
    }
    #endif
}
