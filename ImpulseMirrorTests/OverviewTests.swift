import XCTest
import SwiftData
import SwiftUI
@testable import ImpulseMirror

/// The Overview's arithmetic and wording (0094). All of it is pure over an
/// injected calendar and `now`, so week starts, clock changes and year ends are
/// tested here rather than waited for.
@MainActor
final class OverviewTests: XCTestCase {

    /// A fixed zone and language: Los Angeles changes its clocks on 2026-03-08
    /// and 2026-11-01.
    func calendar(firstWeekday: Int = 1, locale: String = "en_US") -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        c.locale = Locale(identifier: locale)
        c.firstWeekday = firstWeekday
        return c
    }
    lazy var cal = calendar()

    /// Wednesday, December 16, 2026, at 2 PM. Its week is Dec 13 to 19.
    lazy var now = date(2026, 12, 16, 14)

    var ctx: ModelContext!

    override func setUp() {
        super.setUp()
        let schema = Schema(versionedSchema: SchemaV6.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        ctx = ModelContext(try! ModelContainer(for: schema, configurations: [config]))
    }

    override func tearDown() {
        ctx = nil
        super.tearDown()
    }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    /// An app watched over the given stretches. An open end is a live mirror.
    @discardableResult
    func app(_ name: String, watched periods: [(Date, Date?)], order: Int = 0) -> Target {
        let target = Target(displayName: name, urlScheme: name.lowercased(), sortOrder: order)
        ctx.insert(target)
        for (start, end) in periods {
            target.beginObserving(at: start, in: ctx)
            if let end { target.endObserving(at: end) }
        }
        target.isTracked = target.openPeriod != nil
        return target
    }

    /// Watched since well before anything these tests look at.
    func app(_ name: String, order: Int = 0) -> Target {
        app(name, watched: [(date(2024, 1, 1), nil)], order: order)
    }

    @discardableResult
    func reach(_ target: Target?, _ at: Date, _ surface: Surface = .appIntent,
               words: String? = nil) -> Reach {
        let reach = Reach(target: target, at: at, surface: surface.rawValue,
                          intercepted: true, reflection: words)
        ctx.insert(reach)
        return reach
    }

    func page(_ scale: OverviewScale, _ day: Date? = nil, _ apps: [Target],
              filter: OverviewFilter = OverviewFilter(), _ reaches: [Reach]) -> OverviewPage {
        OverviewPage(period: OverviewPeriod(scale, containing: day ?? now, calendar: cal),
                     apps: apps, filter: filter, reaches: byApp(reaches), now: now)
    }

    /// As the store hands them over.
    func byApp(_ reaches: [Reach]) -> [UUID: [Reach]] {
        Dictionary(grouping: reaches.filter { $0.target != nil }) { $0.target!.id }
    }

    func title(_ scale: OverviewScale, _ day: Date, now: Date? = nil,
               _ calendar: Calendar? = nil) -> String {
        OverviewPeriod(scale, containing: day, calendar: calendar ?? cal).title(now: now ?? self.now)
    }

    // MARK: - Boundaries

    /// Sunday the 13th opens a week in the United States and closes one in most
    /// of Europe.
    func testAWeekStartsWhereTheCalendarSaysItDoes() {
        let sunday = OverviewPeriod(.week, containing: date(2026, 12, 13), calendar: calendar(firstWeekday: 1))
        XCTAssertEqual(sunday.interval.start, date(2026, 12, 13, 0))
        XCTAssertEqual(sunday.interval.end, date(2026, 12, 20, 0))

        let monday = OverviewPeriod(.week, containing: date(2026, 12, 13), calendar: calendar(firstWeekday: 2))
        XCTAssertEqual(monday.interval.start, date(2026, 12, 7, 0))
        XCTAssertEqual(monday.interval.end, date(2026, 12, 14, 0))
        XCTAssertEqual(monday.axisLabels[0], "Mon")
    }

    /// The first moment of a period is inside it and its last boundary is not,
    /// so nothing recorded at midnight is counted twice or dropped.
    func testAPeriodOwnsItsStartAndNotItsEnd() {
        for scale in OverviewScale.allCases {
            let period = OverviewPeriod(scale, containing: now, calendar: cal)
            XCTAssertTrue(period.contains(period.interval.start), scale.rawValue)
            XCTAssertFalse(period.contains(period.interval.end), scale.rawValue)
            XCTAssertEqual(period.previous.interval.end, period.interval.start, scale.rawValue)
            XCTAssertEqual(period.next.interval.start, period.interval.end, scale.rawValue)
        }
    }

    func testMonthAndYearEdges() {
        XCTAssertEqual(OverviewPeriod(.month, containing: date(2026, 2, 10), calendar: cal).slots.count, 28)
        XCTAssertEqual(OverviewPeriod(.month, containing: date(2028, 2, 10), calendar: cal).slots.count, 29)
        XCTAssertEqual(OverviewPeriod(.month, containing: now, calendar: cal).slots.count, 31)
        XCTAssertEqual(OverviewPeriod(.year, containing: now, calendar: cal).slots.count, 12)

        let lastMinute = date(2026, 12, 31, 23, 59)
        let midnight = date(2027, 1, 1, 0)
        for scale in [OverviewScale.month, .year] {
            let ending = OverviewPeriod(scale, containing: lastMinute, calendar: cal)
            XCTAssertEqual(ending.interval.end, midnight)
            XCTAssertEqual(ending.next.interval.start, midnight)
            XCTAssertFalse(ending.contains(midnight))
        }
        // The week does not care that the year ended in the middle of it.
        let week = OverviewPeriod(.week, containing: midnight, calendar: cal)
        XCTAssertEqual(week.interval.start, date(2026, 12, 27, 0))
        XCTAssertEqual(week.slots.count, 7)
    }

    /// Autumn: 1 AM happens twice, and both land in the one bar.
    func testTheLongDayStillHasTwentyFourBars() {
        let reddit = app("Reddit")
        let firstOneThirty = date(2026, 11, 1, 0, 30).addingTimeInterval(3_600)
        let secondOneThirty = firstOneThirty.addingTimeInterval(3_600)
        let elevenThirty = date(2026, 11, 1, 23, 30)
        let day = page(.day, date(2026, 11, 1), [reddit],
                       [firstOneThirty, secondOneThirty, elevenThirty].map { reach(reddit, $0) })

        XCTAssertEqual(day.period.interval.duration, 25 * 3_600)
        XCTAssertEqual(day.bars.count, 24)
        XCTAssertEqual(day.bars[1].count, 2)
        XCTAssertEqual(day.period.slots[1]?.duration, 2 * 3_600)
        XCTAssertEqual(day.bars[23].count, 1)
    }

    /// Spring: 2 AM never happened, so it has no bar, and noon stays at noon.
    func testTheShortDayLeavesOutTheHourThatNeverWas() {
        let reddit = app("Reddit")
        let noon = date(2026, 3, 8, 12, 15)
        let day = page(.day, noon, [reddit], [reach(reddit, noon)])

        XCTAssertEqual(day.period.interval.duration, 23 * 3_600)
        XCTAssertNil(day.period.slots[2])
        XCTAssertEqual(day.bars.map(\.slot), Array(0..<24).filter { $0 != 2 })
        XCTAssertEqual(day.bars.first { $0.slot == 12 }?.count, 1)
        XCTAssertNil(day.blankNote)
        XCTAssertEqual(day.period.axisLabels[6]?.prefix(1), "6")
    }

    // MARK: - Stepping

    func testForwardStopsAtThePeriodWeAreIn() {
        for scale in OverviewScale.allCases {
            let current = OverviewPeriod(scale, containing: now, calendar: cal)
            XCTAssertFalse(current.canStepForward(now: now), scale.rawValue)
            XCTAssertTrue(current.previous.canStepForward(now: now), scale.rawValue)
        }
    }

    func testBackStopsOnceTheHistoryStartsOnScreen() {
        let week = OverviewPeriod(.week, containing: now, calendar: cal)
        XCTAssertTrue(week.canStepBack(to: date(2026, 12, 12, 23, 59)))
        XCTAssertFalse(week.canStepBack(to: date(2026, 12, 13, 0)), "the first moment is on screen")
        XCTAssertFalse(week.canStepBack(to: date(2026, 12, 15)))
        XCTAssertFalse(week.canStepBack(to: nil), "nothing on record")
    }

    func testStepsHonourTheLimitsAndLandWhereTheHistoryStarts() {
        let earliest = date(2026, 12, 3, 9)
        var place = OverviewPlace()
        place.step(1, earliest: earliest, now: now, calendar: cal)
        XCTAssertNil(place.day, "there is nothing after this week")

        place.step(-1, earliest: earliest, now: now, calendar: cal)
        XCTAssertEqual(place.period(now: now, calendar: cal).title(now: now), "Last week")
        place.step(-1, earliest: earliest, now: now, calendar: cal)
        XCTAssertEqual(place.day, earliest)
        let first = place
        place.step(-1, earliest: earliest, now: now, calendar: cal)
        XCTAssertEqual(place, first, "nothing before the first week")

        place.step(1, earliest: earliest, now: now, calendar: cal)
        place.step(1, earliest: earliest, now: now, calendar: cal)
        XCTAssertNil(place.day, "back to now, not to a date that happens to be today")
    }

    /// A page left on this week is still on this week after Saturday midnight;
    /// one deliberately opened on a date stays there.
    func testNowFollowsTheClockAndADateDoesNot() {
        let nextWeek = date(2026, 12, 20, 0, 1)
        XCTAssertEqual(OverviewPlace().period(now: nextWeek, calendar: cal).title(now: nextWeek), "This week")
        XCTAssertEqual(OverviewPlace(day: now).period(now: nextWeek, calendar: cal).title(now: nextWeek),
                       "Last week")
    }

    func testZoomingOutAndBackInKeepsThePlace() {
        var place = OverviewPlace(scale: .day, day: date(2026, 11, 18))
        place.scale = .month
        XCTAssertEqual(place.period(now: now, calendar: cal).title(now: now), "November")
        place.scale = .day
        XCTAssertEqual(place.period(now: now, calendar: cal).title(now: now), "November 18")
    }

    // MARK: - Counting

    /// The one counting rule, reached through `MirrorStats.reaches`: journaling
    /// and session notes are words, never reaches (0054, 0087).
    func testUncountedSurfacesNeverReachANumber() {
        let (reddit, slack) = (app("Reddit"), app("Slack", order: 1))
        let at = date(2026, 12, 14, 9)
        let last = page(.week, date(2026, 12, 8), [reddit, slack], [
            reach(reddit, date(2026, 12, 8)), reach(reddit, date(2026, 12, 8), .manual),
            reach(reddit, date(2026, 12, 1)), reach(reddit, date(2026, 12, 1), .closeIntent),
        ])
        XCTAssertEqual(last.comparison, "That's the same as the week before.")

        let week = page(.week, nil, [reddit, slack], [
            reach(reddit, at), reach(reddit, at, .manual), reach(reddit, at, .closeIntent),
            reach(slack, at, .manual),
        ])
        XCTAssertEqual(week.headline, "You reached for your apps once this week.")
        XCTAssertEqual(week.bars.map(\.count).reduce(0, +), 1)
        XCTAssertEqual(week.byApp.map(\.count), [1, 0])
    }

    /// A web reach belongs to a site and has no app to be listed under.
    func testARowWithNoAppIsNotCounted() {
        reach(app("Reddit"), now)
        reach(nil, now)
        let week = OverviewApps(in: ctx).page(OverviewPlace(), in: ctx, now: now, calendar: cal)
        XCTAssertEqual(week.headline, "You reached for Reddit once this week.")
    }

    /// Nobody was watching on the 8th and 9th, so those days have no bar. A bar
    /// of height zero would say you did not reach. The 10th was watched and
    /// quiet, and does say so.
    func testAnUnwatchedDayIsAbsentAndAQuietOneIsZero() {
        let reddit = app("Reddit", watched: [(date(2026, 11, 1), date(2026, 12, 7, 18)),
                                             (date(2026, 12, 10, 8), nil)])
        let week = page(.week, date(2026, 12, 8), [reddit],
                        [reach(reddit, date(2026, 12, 7, 10)), reach(reddit, date(2026, 12, 12))])

        XCTAssertEqual(week.bars.map(\.slot), [0, 1, 4, 5, 6])
        XCTAssertEqual(week.bars.map(\.count), [0, 1, 0, 0, 1])
        XCTAssertEqual(week.blankNote, "2 of these days are blank because the mirror was removed.")
    }

    /// One app watching is enough for the day to be drawn.
    func testADayAnyChosenAppWasWatchedIsDrawn() {
        let reddit = app("Reddit", watched: [(date(2026, 11, 1), date(2026, 12, 7, 0))])
        let slack = app("Slack", order: 1)
        XCTAssertEqual(page(.week, date(2026, 12, 8), [reddit, slack], []).bars.count, 7)
        XCTAssertNil(page(.week, date(2026, 12, 8), [reddit, slack], []).blankNote)
        XCTAssertEqual(page(.week, date(2026, 12, 8), [reddit, slack],
                            filter: OverviewFilter(reddit.id), []).bars.map(\.slot), [0])
    }

    /// A mirror that is on is "watching" next Friday too, as far as its window
    /// goes. Friday has not happened.
    func testWhatHasNotHappenedYetIsAbsent() {
        let reddit = app("Reddit")
        XCTAssertEqual(page(.day, nil, [reddit], []).bars.map(\.slot), Array(0...14))
        XCTAssertEqual(page(.week, nil, [reddit], []).bars.map(\.slot), Array(0...3))
        XCTAssertEqual(page(.month, nil, [reddit], []).bars.map(\.slot), Array(0..<16))
        XCTAssertEqual(page(.year, now, [reddit], []).bars.map(\.slot), Array(0..<12))
        XCTAssertNil(page(.week, nil, [reddit], []).blankNote)
    }

    /// "We had not met yet" is not "you took the mirror away": the morning
    /// before a mirror was added is blank and says nothing about it.
    func testTimeBeforeTheMirrorIsBlankWithoutAReason() {
        let reddit = app("Reddit", watched: [(date(2026, 12, 9, 12, 20), nil)])
        let day = page(.day, date(2026, 12, 9), [reddit], [])
        XCTAssertEqual(day.bars.map(\.slot), Array(12..<24))
        XCTAssertNil(day.blankNote)

        let week = page(.week, date(2026, 12, 9), [reddit], [])
        XCTAssertEqual(week.bars.map(\.slot), [3, 4, 5, 6])
        XCTAssertNil(week.blankNote)

        let before = page(.week, date(2026, 12, 1), [reddit], [])
        XCTAssertTrue(before.bars.isEmpty)
        XCTAssertEqual(before.headline, "You didn't have a mirror for Reddit yet.")
        XCTAssertNil(before.blankNote)
    }

    func testTheHoursAfterARemovalSayWhy() {
        let reddit = app("Reddit", watched: [(date(2026, 11, 1), date(2026, 12, 9, 21, 30))])
        let day = page(.day, date(2026, 12, 9), [reddit], [])
        XCTAssertEqual(day.bars.map(\.slot), Array(0...21))
        XCTAssertEqual(day.blankNote, "2 of these hours are blank because the mirror was removed.")

        let gone = page(.week, nil, [reddit], [])
        XCTAssertEqual(gone.headline, "You don't have a mirror for Reddit.")
        XCTAssertEqual(gone.blankNote, "These days are blank because the mirror was removed.")
    }

    /// The chart can never leave out something the headline counted, even for an
    /// app whose window is missing.
    func testAReachIsDrawnWhateverTheWindowsSay() {
        let reddit = app("Reddit", watched: [])
        let week = page(.week, nil, [reddit], [reach(reddit, date(2026, 12, 15))])
        XCTAssertEqual(week.bars.map(\.slot), [2])
        XCTAssertEqual(week.headline, "You reached for Reddit once this week.")
    }

    /// An app added on the Mac has no window either. It is still one they have.
    func testAnAppWithoutAWindowIsNotAMissingMirror() {
        let slack = app("Slack", watched: [])
        XCTAssertEqual(page(.week, nil, [slack], []).headline, "You haven't reached for Slack this week.")
        XCTAssertEqual(page(.week, date(2026, 12, 9), [slack], []).headline, "You didn't reach for Slack.")
        let mail = app("Mail", watched: [], order: 1)
        XCTAssertEqual(page(.week, nil, [slack, mail], []).headline, "You haven't reached for your apps this week.")
    }

    // MARK: - Comparing

    func testAnUnfinishedPeriodIsNeverCompared() {
        let reddit = app("Reddit")
        let rows = [date(2026, 12, 15), date(2026, 12, 8), date(2026, 11, 8), date(2025, 6, 8)]
            .map { reach(reddit, $0) }
        for scale in OverviewScale.allCases {
            XCTAssertNil(page(scale, nil, [reddit], rows).comparison, scale.rawValue)
            // And the reads that would feed one are not even made.
            let period = OverviewPeriod(scale, containing: now, calendar: cal)
            XCTAssertEqual(OverviewPage.span(of: period, apps: [reddit], filter: OverviewFilter(), now: now),
                           period.interval)
        }
        XCTAssertNotNil(page(.week, date(2026, 12, 8), [reddit], rows).comparison)
    }

    func testBothPeriodsHaveToHaveBeenWatchedThroughout() {
        let lastWeek = date(2026, 12, 8)
        let late = app("Late", watched: [(date(2026, 12, 2), nil)])
        XCTAssertNil(page(.week, lastWeek, [late], []).comparison, "added during the week before")
        let gap = app("Gap", watched: [(date(2026, 1, 1), date(2026, 12, 9)), (date(2026, 12, 10), nil)])
        XCTAssertNil(page(.week, lastWeek, [gap], []).comparison, "away for a day of it")

        // Watched from the first moment of the earlier week is all of it.
        let exact = app("Exact", watched: [(date(2026, 11, 29, 0), nil)])
        XCTAssertNotNil(page(.week, lastWeek, [exact], []).comparison)
        XCTAssertNil(page(.week, lastWeek, [exact, late], []).comparison, "every app, not any")
    }

    /// A mirror removed in the spring is in neither total, so it does not end
    /// comparisons for good. Choosing it by name still gets none.
    func testAnAppFromLongAgoDoesNotBlockEveryComparison() {
        let reddit = app("Reddit")
        let old = app("Old", watched: [(date(2025, 1, 1), date(2026, 3, 1))], order: 1)
        let lastWeek = date(2026, 12, 8)
        XCTAssertNotNil(page(.week, lastWeek, [reddit, old], []).comparison)
        var both = OverviewFilter(reddit.id)
        both.toggle(old.id)
        XCTAssertNil(page(.week, lastWeek, [reddit, old], filter: both, []).comparison)

        let unknown = app("Unknown", watched: [], order: 2)
        XCTAssertNil(page(.week, lastWeek, [reddit, unknown], []).comparison, "no windows to go by")
    }

    func testComparisonWording() {
        let reddit = app("Reddit")
        func comparison(_ this: Int, _ before: Int, _ scale: OverviewScale = .week) -> String? {
            let period = OverviewPeriod(.week, containing: date(2026, 12, 8), calendar: cal)
            let day = scale == .week ? period.interval.start : date(2026, 12, 8)
            let then = OverviewPeriod(scale, containing: day, calendar: cal).previous.interval.start
            return page(scale, day, [reddit],
                        (0..<this).map { _ in reach(reddit, day) }
                            + (0..<before).map { _ in reach(reddit, then) }).comparison
        }
        XCTAssertEqual(comparison(40, 50), "That's down 20% from 50 the week before.")
        XCTAssertEqual(comparison(15, 10), "That's up 50% from 10 the week before.")
        XCTAssertEqual(comparison(7, 7), "That's the same as the week before.")
        XCTAssertEqual(comparison(0, 0), "That's the same as the week before.")
        XCTAssertEqual(comparison(1_001, 1_000), "That's about the same as the week before.")
        // Out of a handful, or down to nothing, the two numbers say it alone.
        XCTAssertEqual(comparison(18, 2, .day), "That's up from 2 the day before.")
        XCTAssertEqual(comparison(5, 9), "That's down from 9 the week before.")
        XCTAssertEqual(comparison(4, 0), "That's up from none the week before.")
        XCTAssertEqual(comparison(0, 12), "That's down from 12 the week before.")
    }

    /// Comparing goes through the rows once more and should cost about that. It
    /// cost many times the rest of the page while each row asked for
    /// `period.previous`, which looks a month's days up again every time.
    ///
    /// Two pages over the same rows, one with a comparison and one without, and
    /// only their ratio, so the speed of the machine divides out.
    func testComparingCostsOnePassOverTheRows() {
        let compared = app("Reddit")
        let away = app("Slack", watched: [(date(2024, 1, 1), date(2026, 11, 10)), (date(2026, 11, 11), nil)],
                       order: 1)
        let rows = byApp((0..<2_400).map {
            reach($0.isMultiple(of: 2) ? compared : away, date(2026, 10, 1).addingTimeInterval(Double($0) * 2_100))
        })
        let month = OverviewPeriod(.month, containing: date(2026, 11, 3), calendar: cal)
        func cost(_ app: Target, compares: Bool) -> Double {
            (0..<5).map { _ in
                let start = clock()
                let november = OverviewPage(period: month, apps: [compared, away],
                                            filter: OverviewFilter(app.id), reaches: rows, now: now)
                let took = Double(clock() - start)
                XCTAssertEqual(november.comparison != nil, compares)
                return took
            }.min()!
        }
        let ratio = cost(compared, compares: true) / cost(away, compares: false)
        XCTAssertLessThan(ratio, 3, "the same rows cost \(ratio) times as much with a comparison")
    }

    // MARK: - Filtering

    func testChipsAddUpAndTheLastOneOffIsEveryApp() {
        let (a, b) = (UUID(), UUID())
        var filter = OverviewFilter()
        XCTAssertTrue(filter.isAll)
        filter.toggle(a)
        filter.toggle(b)
        XCTAssertTrue(filter.contains(a) && filter.contains(b))
        filter.toggle(a)
        XCTAssertEqual(filter, OverviewFilter(b))
        filter.toggle(b)
        XCTAssertTrue(filter.isAll)
    }

    func testARowNarrowsToOneAppAndAgainToEveryApp() {
        let (a, b) = (UUID(), UUID())
        var filter = OverviewFilter(a)
        filter.toggle(b)
        filter.toggleOnly(b)
        XCTAssertEqual(filter, OverviewFilter(b), "just this one, not added to the others")
        filter.toggleOnly(b)
        XCTAssertTrue(filter.isAll)
    }

    func testEverythingOnThePageAnswersToTheFilter() {
        let (reddit, slack, x) = (app("Reddit"), app("Slack", order: 1), app("X", order: 2))
        let apps = [reddit, slack, x]
        let at = date(2026, 12, 15)
        let rows = [reach(reddit, at, words: "bored"), reach(slack, at, words: "work"),
                    reach(slack, at), reach(x, at, words: "habit")]

        let all = page(.week, nil, apps, rows)
        XCTAssertEqual(all.headline, "You reached for your apps 4 times this week.")
        XCTAssertEqual(all.byApp.map(\.name), ["Slack", "Reddit", "X"], "highest first, then home order")

        let one = page(.week, nil, apps, filter: OverviewFilter(slack.id), rows)
        XCTAssertEqual(one.headline, "You reached for Slack 2 times this week.")
        XCTAssertEqual(one.bars.map(\.count).reduce(0, +), 2)
        XCTAssertEqual(one.words.map(\.text), ["work"])
        XCTAssertTrue(one.byApp.isEmpty, "one app has nothing to be ranked against")

        var two = OverviewFilter(reddit.id)
        two.toggle(x.id)
        let pair = page(.week, nil, apps, filter: two, rows)
        XCTAssertEqual(pair.headline, "You reached for Reddit and X 2 times this week.")
        XCTAssertEqual(pair.byApp.map(\.name), ["Reddit", "X"])
    }

    /// An app nobody was watching all week has no count to list, and a zero
    /// beside its name would be one.
    func testByAppLeavesOutWhatWasNotWatched() {
        let reddit = app("Reddit")
        let old = app("Old", watched: [(date(2025, 1, 1), date(2026, 3, 1))], order: 1)
        XCTAssertEqual(page(.week, nil, [reddit, old], []).byApp.map(\.name), ["Reddit"])
        XCTAssertEqual(page(.year, nil, [reddit, old], []).byApp.map(\.name), ["Reddit", "Old"])
    }

    // MARK: - The store

    func testTheAppsAreTheHomesThenTheRemovedOnesWithReaches() {
        let slack = app("Slack", order: 2)
        let reddit = app("Reddit", order: 1)
        let gone = app("Gone", watched: [(date(2026, 1, 1), date(2026, 3, 1))], order: 0)
        app("Never used", watched: [(date(2026, 1, 1), date(2026, 1, 2))], order: 3)
        reach(gone, date(2026, 2, 3))
        reach(slack, date(2023, 5, 1))

        let apps = OverviewApps(in: ctx)
        XCTAssertEqual(apps.all.map(\.displayName), ["Reddit", "Slack", "Gone"])
        XCTAssertEqual(apps.earliest(OverviewFilter()), date(2023, 5, 1), "a reach older than any window")
        XCTAssertEqual(apps.earliest(OverviewFilter(reddit.id)), date(2024, 1, 1))
        XCTAssertEqual(apps.earliest(OverviewFilter(gone.id)), date(2026, 1, 1))
        XCTAssertNil(OverviewApps().earliest(OverviewFilter()))
    }

    /// The fetch is bounded by the dates on screen, and reaches back one period
    /// further exactly when there is something to compare.
    func testAPageReadsItsOwnPeriodAndTheOneItIsComparedWith() {
        let reddit = app("Reddit")
        for day in [1, 2, 8, 15, 16] { reach(reddit, date(2026, 12, day)) }
        reach(reddit, date(2026, 12, 20, 0))
        let apps = OverviewApps(in: ctx)

        let this = apps.page(OverviewPlace(), in: ctx, now: now, calendar: cal)
        XCTAssertEqual(this.headline, "You reached for Reddit 2 times this week.")
        let last = apps.page(OverviewPlace(day: date(2026, 12, 8)), in: ctx, now: now, calendar: cal)
        XCTAssertEqual(last.headline, "You reached for Reddit once.")
        XCTAssertEqual(last.comparison, "That's down from 2 the week before.")
    }

    // MARK: - Beside the screens that open it

    /// A mirror counts the seven days ending today and this page the calendar's
    /// week, so only one of them can call its stretch "this week".
    func testAMirrorCallsItsSevenDaysByTheirNumber() {
        func note(_ now: Int, _ before: Int) -> String {
            MirrorView.trendNote(app: "Reddit", now: now, before: before)
        }
        let count = "You tried to open Reddit 35 times in the last 7 days"
        XCTAssertEqual(note(35, 20), "\(count), up 75% from 20 in the 7 days before.")
        XCTAssertEqual(note(35, 50), "\(count), down 30% from 50 in the 7 days before.")
        XCTAssertEqual(note(35, 35), "\(count), the same as in the 7 days before.")
        XCTAssertEqual(note(35, 0), "\(count).")
        XCTAssertEqual(note(1, 0), "You tried to open Reddit once in the last 7 days.")
        // Nobody opens a game console, and "GTA 6 2 times" cannot be read.
        XCTAssertEqual(MirrorView.trendNote(app: "GTA 6", isCustom: true, now: 2, before: 0),
                       "You reached for GTA 6 twice in the last 7 days.")
    }

    /// The home's plot leaves out an app whose mirror is gone. The page a tap on
    /// it opens says the same number, and shows "All apps" whenever that is it.
    func testADayOpenedFromTheHomeCountsWhatItsPlotCounted() {
        let (reddit, slack) = (app("Reddit"), app("Slack", order: 1))
        let gone = app("Gone", watched: [(date(2026, 1, 1), date(2026, 12, 16, 13))], order: 2)
        let mirrors = [reddit.id, slack.id]
        let rows = [reach(reddit, date(2026, 12, 14)),
                    reach(slack, date(2026, 12, 15)), reach(gone, date(2026, 12, 15)),
                    reach(gone, date(2026, 12, 16, 9))]
        func opened(_ day: Date, omitsRemovedApps: Bool, home: Int) -> OverviewPlace {
            let snapshot = DaySnapshot(day: cal.startOfDay(for: day), hourly: [home], countsByTarget: [:],
                                       omitsRemovedApps: omitsRemovedApps)
            let place = OverviewPlace(opening: snapshot, mirrors: mirrors, now: now, calendar: cal)
            let page = OverviewPage(period: place.period(now: now, calendar: cal), apps: [reddit, slack, gone],
                                    filter: place.filter, reaches: byApp(rows), now: now)
            XCTAssertEqual(page.bars.map(\.count).reduce(0, +), snapshot.total, page.title)
            return place
        }
        XCTAssertTrue(opened(date(2026, 12, 14), omitsRemovedApps: false, home: 1).filter.isAll)
        XCTAssertEqual(opened(date(2026, 12, 15), omitsRemovedApps: true, home: 1).filter.ids, Set(mirrors))
        let today = opened(now, omitsRemovedApps: true, home: 0)
        XCTAssertEqual(today.filter.ids, Set(mirrors))
        XCTAssertNil(today.day, "today is now, not a date that will be yesterday")
    }

    // MARK: - Words

    func testWordsAreNewestFirstAndSessionNotesAreKeptApart() {
        let (reddit, slack) = (app("Reddit"), app("Slack", order: 1))
        let week = page(.week, nil, [reddit, slack], [
            reach(reddit, date(2026, 12, 14, 9, 5), words: "bored"),
            reach(slack, date(2026, 12, 15, 21, 41), words: "avoiding work"),
            reach(reddit, date(2026, 12, 15, 8), .closeIntent, words: "longer than I meant"),
            // Journaling is not a reach, and is still something they said.
            reach(reddit, date(2026, 12, 13, 7), .manual, words: "a quiet morning"),
            reach(reddit, date(2026, 12, 14), words: ""),
            reach(reddit, date(2026, 12, 8), words: "last week"),
        ])
        XCTAssertEqual(week.words.map(\.text), ["avoiding work", "bored", "a quiet morning"])
        XCTAssertEqual(week.closeWords.map(\.text), ["longer than I meant"])
        XCTAssertTrue(week.caption(week.words[0]).hasPrefix("Slack, Tuesday"), week.caption(week.words[0]))
    }

    /// Each caption says as much of the date as the title above it leaves out.
    /// Only the ends are pinned: whether the system joins them with "at" or a
    /// comma depends on its version.
    func testAQuoteSaysWhen() {
        let at = date(2026, 12, 9, 21, 41)
        for (scale, day) in [(OverviewScale.day, "9:41"), (.week, "Wednesday"),
                             (.month, "Dec 9"), (.year, "Dec 9")] {
            let stamp = OverviewPeriod(scale, containing: at, calendar: cal).stamp(at)
            XCTAssertTrue(stamp.hasPrefix(day), stamp)
            XCTAssertTrue(stamp.contains("9:41") && stamp.hasSuffix("PM"), stamp)
        }
    }

    // MARK: - Wording

    func testTitles() {
        XCTAssertEqual(title(.day, now), "Today")
        XCTAssertEqual(title(.day, date(2026, 12, 15)), "Yesterday")
        XCTAssertEqual(title(.day, date(2026, 12, 9)), "December 9")
        XCTAssertEqual(title(.day, date(2025, 12, 9)), "December 9, 2025")

        XCTAssertEqual(title(.week, now), "This week")
        XCTAssertEqual(title(.week, date(2026, 12, 8)), "Last week")
        XCTAssertEqual(title(.week, date(2026, 11, 18)), "Nov 15 to 21")
        XCTAssertEqual(title(.week, date(2026, 12, 1)), "Nov 29 to Dec 5")
        XCTAssertEqual(title(.week, date(2025, 11, 18)), "Nov 16 to 22, 2025")
        XCTAssertEqual(title(.week, date(2026, 1, 1)), "Dec 28, 2025 to Jan 3")

        XCTAssertEqual(title(.month, now), "December")
        XCTAssertEqual(title(.month, date(2026, 11, 3)), "November")
        XCTAssertEqual(title(.month, date(2025, 12, 3)), "December 2025")

        XCTAssertEqual(title(.year, now), "2026")
        XCTAssertEqual(title(.year, date(2025, 12, 3)), "2025")
    }

    /// The month is said once, at whichever end the reader's own dates put it.
    func testWeekTitlesFollowTheReadersDates() {
        let british = calendar(firstWeekday: 2, locale: "en_GB")
        XCTAssertEqual(title(.week, date(2026, 11, 18), british), "16 to 22 Nov")
        XCTAssertEqual(title(.week, date(2026, 12, 1), british), "30 Nov to 6 Dec")
    }

    func testHeadlinesSayWhoAndHowOften() {
        let names = ["Reddit", "Slack", "X", "YouTube"]
        let apps = names.enumerated().map { app($1, order: $0) }
        let rows = apps.map { reach($0, date(2026, 12, 15)) }
        func headline(_ count: Int, _ scale: OverviewScale = .week) -> String {
            var filter = OverviewFilter()
            apps.prefix(count).forEach { filter.toggle($0.id) }
            return page(scale, nil, apps, filter: filter, rows).headline
        }
        XCTAssertEqual(headline(0), "You reached for your apps 4 times this week.")
        XCTAssertEqual(headline(1), "You reached for Reddit once this week.")
        XCTAssertEqual(headline(2, .month), "You reached for Reddit and Slack 2 times this month.")
        XCTAssertEqual(headline(3, .year), "You reached for Reddit, Slack, and X 3 times this year.")
        XCTAssertEqual(headline(4), "You reached for these apps 4 times this week.")
        XCTAssertEqual(headline(1, .day), "You haven't reached for Reddit today.")
        // The stepper has already named any other period.
        XCTAssertEqual(page(.week, date(2026, 12, 8), apps, rows).headline,
                       "You didn't reach for your apps.")
        XCTAssertEqual(page(.day, date(2026, 12, 15), apps, rows).headline,
                       "You reached for your apps 4 times.")
        XCTAssertEqual(page(.week, date(2020, 1, 1), apps, []).headline, "You didn't have any mirrors yet.")
    }

    /// Whole numbers, a round step, and room above a quiet day.
    func testTheAxisCountsInWholeSteps() {
        let reddit = app("Reddit")
        func ticks(_ count: Int) -> [Int] {
            page(.week, nil, [reddit], (0..<count).map { _ in reach(reddit, now) }).bars.countTicks
        }
        XCTAssertEqual(ticks(0), [0, 2, 4])
        XCTAssertEqual(ticks(1), [0, 2, 4])
        XCTAssertEqual(ticks(8), [0, 2, 4, 6, 8])
        XCTAssertEqual(ticks(14), [0, 5, 10, 15])
        XCTAssertEqual(ticks(21), [0, 10, 20, 30])
        XCTAssertEqual(ticks(401), [0, 200, 400, 600])
    }

    /// The number is written on the tallest bar, and on the latest of them when
    /// several tie. A tie used to leave the chart with no number at all.
    func testTheTallestBarWearsItsNumber() {
        let reddit = app("Reddit")
        // Which bar wears one, given the days of this week with a reach on them.
        func peak(_ days: Int...) -> Int? {
            page(.week, nil, [reddit], days.map { reach(reddit, date(2026, 12, $0)) }).bars.peak?.slot
        }
        XCTAssertNil(peak(), "nothing to be the tallest of")
        XCTAssertEqual(peak(14, 15, 15), 2)
        XCTAssertEqual(peak(14, 14, 15), 1)
        XCTAssertEqual(peak(14, 15), 2, "two days at one each")
    }

    /// A small phone with large text says the days by initial. A calendar's month
    /// and year, and the hours, have nothing shorter to say and always fit.
    func testANarrowAxisNamesTheDaysByInitial() {
        let week = OverviewPeriod(.week, containing: now, calendar: cal).narrowAxisLabels
        XCTAssertEqual((0..<7).compactMap { week?[$0] }, ["S", "M", "T", "W", "T", "F", "S"])
        for scale in [OverviewScale.day, .month, .year] {
            XCTAssertNil(OverviewPeriod(scale, containing: now, calendar: cal).narrowAxisLabels, scale.rawValue)
        }
    }

    /// House rules for everything this page can say: no em dashes, "once" and
    /// never "1 times", and every sentence ends like one.
    func testHouseRulesForCopy() {
        let reddit = app("Reddit", watched: [(date(2025, 6, 10, 10), date(2026, 10, 7, 15)),
                                             (date(2026, 12, 9, 9), nil)])
        let slack = app("Slack", watched: [(date(2025, 6, 1), date(2026, 10, 3))], order: 1)
        let rows = [date(2026, 12, 15), date(2026, 10, 2), date(2026, 9, 2), date(2025, 8, 1)]
            .flatMap { [reach(reddit, $0), reach(slack, $0)] }
        var sentences = 0
        for scale in OverviewScale.allCases {
            var period = OverviewPeriod(scale, containing: now, calendar: cal)
            while period.interval.end > date(2025, 5, 1) {
                for filter in [OverviewFilter(), OverviewFilter(reddit.id), OverviewFilter(slack.id)] {
                    let page = OverviewPage(period: period, apps: [reddit, slack], filter: filter,
                                            reaches: byApp(rows), now: now)
                    for line in [page.headline, page.barNote, page.comparison, page.blankNote, page.hoursNote]
                        .compactMap({ $0 }) {
                        sentences += 1
                        XCTAssertTrue(line.hasSuffix("."), line)
                        XCTAssertFalse(line.contains("\u{2014}"), line)
                        XCTAssertFalse(line.contains(" 1 times"), line)
                    }
                    let labels = [page.title] + (page.bars + page.hours).map(\.name) + period.axisLabels.values
                        + (period.narrowAxisLabels ?? [:]).values
                    for label in labels {
                        XCTAssertFalse(label.isEmpty)
                        XCTAssertFalse(label.contains("\u{2014}"), label)
                    }
                }
                period = period.previous
            }
        }
        XCTAssertGreaterThan(sentences, 1_000)
    }

    #if canImport(UIKit)
    // MARK: - On a screen

    /// The page on a screen of this width, drawn and done growing, for as long as
    /// `look` takes. What it gets are the scroll views, the outermost first, which
    /// is the page itself.
    func onScreen(_ place: OverviewPlace, width: CGFloat, type: DynamicTypeSize,
                  _ look: ([UIScrollView]) -> Void) {
        let screen = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 2_000))
        screen.rootViewController = UIHostingController(
            rootView: NavigationStack { OverviewView(place) }
                .modelContainer(ctx.container)
                .dynamicTypeSize(type))
        // A window with no scene is laid out only when somebody asks.
        screen.isHidden = false
        screen.layoutIfNeeded()
        defer { screen.isHidden = true; screen.rootViewController = nil }

        // The page reads the store as it appears and grows a turn later, so
        // look until its chart is there and it has stopped growing.
        var scrolls: [UIScrollView] = []
        var height: CGFloat { scrolls.first?.contentSize.height ?? 0 }
        for _ in 0..<50 {
            let before = height
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            scrolls = Self.scrollViews(in: screen)
            if height > 300, height == before { break }
        }
        XCTAssertGreaterThan(height, 300, "the page never drew")
        look(scrolls)
    }

    /// The narrowest phone there is, with large text. Nothing is off to the side:
    /// the last scale was, with nothing to say so. And a reflection is all there
    /// however long it is, because a removed app's can be read nowhere else.
    func testNothingIsCutOnASmallPhoneWithLargeText() throws {
        // One app, so the row of apps, which is meant to scroll, is not there.
        let row = reach(app("Reddit"), date(2026, 12, 8))

        // How tall the page is with these words on it, and how tall the words are.
        func measure(_ words: String) throws -> (page: CGFloat, words: CGFloat) {
            row.reflection = words
            try ctx.save()
            var height: CGFloat = 0
            onScreen(OverviewPlace(day: row.at), width: 320, type: .xxxLarge) { scrolls in
                height = scrolls[0].contentSize.height
                for scroll in scrolls {
                    XCTAssertLessThanOrEqual(scroll.contentSize.width, scroll.bounds.width,
                                             "something is off to the side")
                }
            }
            // The screen, less the gutter and the card's own inset on both sides.
            let column = 320 - 2 * (Tokens.gutter + Tokens.Space.m)
            let text = UIHostingController(
                rootView: Text("\u{201C}\(words)\u{201D}").font(.amBody).dynamicTypeSize(.xxxLarge))
            return (height, text.sizeThatFits(in: CGSize(width: column, height: .greatestFiniteMagnitude)).height)
        }

        let short = try measure("Bored")
        let long = try measure("""
            I was waiting for the kettle and my hand went to the phone before I had decided anything. \
            I think I wanted to not be in the kitchen for a minute, which is odd because I like the \
            kitchen. Then I remembered the message I still have not answered, and this felt easier.
            """)
        XCTAssertGreaterThan(long.words, short.words * 6, "too short to be cut")
        XCTAssertEqual(long.page - short.page, long.words - short.words, accuracy: 1, "some of it is cut")
    }

    /// Outermost first, which is the page itself.
    private static func scrollViews(in view: UIView) -> [UIScrollView] {
        view.subviews.flatMap { [$0 as? UIScrollView].compactMap { $0 } + scrollViews(in: $0) }
    }
    #endif
}
