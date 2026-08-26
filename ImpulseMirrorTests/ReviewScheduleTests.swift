import XCTest
import SwiftData
@testable import ImpulseMirror

/// Pin the cadence a suite reasons about, and put it back afterwards.
///
/// `ReviewSchedule.active` is process-wide, and every other review suite was
/// written against Sunday-shaped closes. Without this, changing the cadence
/// would silently rewrite what a dozen unrelated assertions mean — which is
/// exactly the class of accident a configurable schedule invites.
extension XCTestCase {
    func pinReviewSchedule(_ schedule: ReviewSchedule) {
        let previous = ReviewSchedule.active
        ReviewSchedule.active = schedule
        addTeardownBlock { ReviewSchedule.active = previous }
    }
}

/// The close cadence (`ReviewSchedule`) and the close-identity rules.
///
/// Since the 0080 swap nothing generates or arms on these instants — the
/// schedule survives as close IDENTITY (stored card-era files, the purge's
/// unlatch, the dormant Diagnostics sentence), so the calendar math and the
/// key format stay pinned: at day resolution two same-day closes would share
/// an identity, and a stored review's key must never change meaning under a
/// cadence flip.
final class ReviewScheduleTests: XCTestCase {

    // MARK: - The configuration itself

    /// The cadence in force, asserted outright. A test cadence shipped by
    /// accident should fail here and say which of the two it is.
    ///
    /// 0061 restored `.weekly`: the twice-daily schedule existed to watch the
    /// pipeline run without waiting for Sunday, and the two full-stack harnesses
    /// now do that in ten minutes without changing what users experience.
    func testTheActiveCadenceIsWeekly() {
        XCTAssertEqual(ReviewSchedule.active, .weekly,
                       "a review closes Sunday at 18:00 local; if this is "
                       + ".twiceDaily, the testing cadence is about to ship")
        XCTAssertEqual(ReviewSchedule.twiceDaily.hours, [8, 14])
        XCTAssertTrue(ReviewSchedule.twiceDaily.weekdays.isEmpty, "every day, not one")
    }

    func testTheWeeklyCadenceIsStillSundayAtSix() {
        XCTAssertEqual(ReviewSchedule.weekly.hours, [18])
        XCTAssertEqual(ReviewSchedule.weekly.weekdays, [1], "Calendar's Sunday")
    }

    // MARK: - lastClose / nextClose under the testing cadence

    func testLastCloseIsTheMostRecentOfTheDaysTwo() {
        let schedule = ReviewSchedule.twiceDaily
        XCTAssertEqual(WeeklyReviewCoordinator.lastClose(now: date("2026-08-01 09:00"),
                                                         schedule: schedule),
                       date("2026-08-01 08:00"))
        XCTAssertEqual(WeeklyReviewCoordinator.lastClose(now: date("2026-08-01 20:00"),
                                                         schedule: schedule),
                       date("2026-08-01 14:00"))
    }

    /// Before the first close of the day the answer belongs to *yesterday
    /// afternoon* — the boundary that a day-resolution key cannot express.
    func testBeforeTheMorningCloseTheLastOneIsYesterdayAfternoon() {
        XCTAssertEqual(WeeklyReviewCoordinator.lastClose(now: date("2026-08-01 07:59"),
                                                         schedule: .twiceDaily),
                       date("2026-07-31 14:00"))
    }

    func testNextCloseIsTheOtherEndOfTheSameDayThenTomorrowMorning() {
        let schedule = ReviewSchedule.twiceDaily
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-08-01 09:00"),
                                                         schedule: schedule),
                       date("2026-08-01 14:00"))
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-08-01 15:00"),
                                                         schedule: schedule),
                       date("2026-08-02 08:00"))
    }

    /// Standing exactly on a close, the next one is never the same instant —
    /// otherwise `BackgroundReviewTask.arm` would schedule for a moment already
    /// gone and iOS would run it immediately, forever.
    func testStandingOnACloseTheNextOneIsStrictlyLater() {
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-08-01 08:00"),
                                                         schedule: .twiceDaily),
                       date("2026-08-01 14:00"))
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-08-01 14:00"),
                                                         schedule: .twiceDaily),
                       date("2026-08-02 08:00"))
    }

    func testNextCloseCrossesMonthAndYearBoundaries() {
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-08-31 15:00"),
                                                         schedule: .twiceDaily),
                       date("2026-09-01 08:00"))
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-12-31 15:00"),
                                                         schedule: .twiceDaily),
                       date("2027-01-01 08:00"))
    }

    /// 08:00 *local*, not 08:00 minus an hour of elapsed time — the same
    /// property the weekly cadence has across a DST transition, which is worth
    /// re-asserting because a daily cadence crosses one far more often.
    func testTheCloseIsLocalWallClockAcrossADSTTransition() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        // US DST ends Sunday 2026-11-01.
        let saturdayEvening = try XCTUnwrap(cal.date(from: DateComponents(
            year: 2026, month: 10, day: 31, hour: 20)))
        let next = try XCTUnwrap(WeeklyReviewCoordinator.nextClose(
            now: saturdayEvening, calendar: cal, schedule: .twiceDaily))
        XCTAssertEqual(cal.component(.hour, from: next), 8)
        XCTAssertEqual(cal.component(.day, from: next), 1)
    }

    // MARK: - Backfill

    /// Four owed closes is now two days rather than a month, and they arrive
    /// oldest first — the order each review's `lastHeadline` depends on.
    func testTheBackfillWindowIsTheLastFourClosesOldestFirst() {
        let closes = WeeklyReviewCoordinator.owedCloses(now: date("2026-08-01 09:00"),
                                                        schedule: .twiceDaily)
        XCTAssertEqual(closes, [date("2026-07-30 14:00"),
                                date("2026-07-31 08:00"),
                                date("2026-07-31 14:00"),
                                date("2026-08-01 08:00")])
    }

    /// The weekly cadence's window is unchanged — the schedule generalised the
    /// walk, it did not move the shipping behaviour.
    func testTheWeeklyBackfillWindowIsUnchanged() {
        let closes = WeeklyReviewCoordinator.owedCloses(now: date("2026-07-22 09:00"),
                                                        schedule: .weekly)
        XCTAssertEqual(closes, [date("2026-06-28 18:00"),
                                date("2026-07-05 18:00"),
                                date("2026-07-12 18:00"),
                                date("2026-07-19 18:00")])
    }

    // MARK: - Close identity

    /// The regression the hour exists to prevent. Two closes, one day, two
    /// identities — at day resolution the afternoon review is refused as
    /// already written and never exists.
    func testTwoClosesOnOneDayHaveDifferentIdentities() {
        let morning = WeeklyReviewCoordinator.closeKey(date("2026-08-01 08:00"),
                                                       schedule: .twiceDaily)
        let afternoon = WeeklyReviewCoordinator.closeKey(date("2026-08-01 14:00"),
                                                         schedule: .twiceDaily)
        XCTAssertEqual(morning, "2026-08-01-08")
        XCTAssertEqual(afternoon, "2026-08-01-14")
        XCTAssertLessThan(morning, afternoon,
                          "lexicographic order is chronological order — "
                          + "headlineBefore and the store's sort both rely on it")
    }

    /// One close a day keeps the plain day key it has always had, so reverting
    /// the cadence does not orphan a single stored review.
    func testTheWeeklyCadenceKeepsDayResolutionKeys() {
        XCTAssertEqual(WeeklyReviewCoordinator.closeKey(date("2026-07-19 18:00"),
                                                        schedule: .weekly),
                       "2026-07-19")
    }

    func testLabelsRenderKeysForPeopleAndLeaveDayKeysAlone() {
        XCTAssertEqual(WeeklyReviewCoordinator.label(forKey: "2026-08-01-14"),
                       "2026-08-01 14:00")
        XCTAssertEqual(WeeklyReviewCoordinator.label(forKey: "2026-07-19"),
                       "2026-07-19", "a review stored before the cadence changed")
    }

    // MARK: - What the end-to-end section proved, and where it went
    //
    // This file used to prove the close identity end to end through
    // `generateIfDue` (two closes on one day → two reviews; a second run at
    // the same close → nothing). The 0080 swap retired weekly generation
    // outright, so the identity rules above are the whole contract now, and
    // "the wake generates no weekly review" is pinned in `StudyWakeTests`.

    // MARK: - Helpers

    private func date(_ s: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.timeZone = .current
        return df.date(from: s)!
    }
}
