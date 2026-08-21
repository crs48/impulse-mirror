import XCTest
import SwiftData
@testable import AttentionMirror

/// Observation windows (0075): when we were watching, and what the app is
/// allowed to claim about the days we were not.
///
/// The distinction under test is the one the store could not express before:
/// a zero that means "you did not reach for it" versus a zero that means
/// "nobody was looking". Every assertion here is about keeping those apart.
@MainActor
final class ObservationWindowTests: XCTestCase {

    private func makeContext() -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    private func day(_ offset: Int, from now: Date = Date()) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: now)!
    }

    // MARK: Opening and closing

    func testTrackingOpensAnUnclosedWindow() {
        let ctx = makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)

        target.beginObserving(in: ctx)

        XCTAssertEqual(target.periods.count, 1)
        XCTAssertNil(target.openPeriod?.end, "a live window has no end")
    }

    /// Re-tracking an app that is already open must not stack a second window,
    /// or every coverage test double-counts the overlap.
    func testBeginObservingIsIdempotent() {
        let ctx = makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)

        target.beginObserving(in: ctx)
        target.beginObserving(in: ctx)
        target.beginObserving(in: ctx)

        XCTAssertEqual(target.periods.count, 1)
    }

    func testRemoveThenReAddLeavesTwoDisjointWindowsWithTheGapBetween() {
        let ctx = makeContext()
        let target = Target(displayName: "TikTok", urlScheme: "tiktok", sortOrder: 0)
        ctx.insert(target)

        target.beginObserving(at: day(-20), in: ctx)
        target.endObserving(at: day(-14))
        target.beginObserving(at: day(-4), in: ctx)

        XCTAssertEqual(target.periods.count, 2)
        XCTAssertFalse(target.observed(at: day(-9)), "the gap is not observed")
        XCTAssertTrue(target.observed(at: day(-16)), "before the removal is")
        XCTAssertTrue(target.observed(at: day(-2)), "after the re-add is")
    }

    /// The whole reason the blind set stays small: a paused app is still being
    /// watched. Its reaches are recorded with `intercepted == false` (0067), so
    /// those days are observed and silent, which is a different fact.
    func testPauseDoesNotBoundAWindow() {
        let ctx = makeContext()
        let target = Target(displayName: "Slack", urlScheme: "slack", sortOrder: 0)
        ctx.insert(target)
        let id = target.id
        defer { TargetPause.forget(id) }

        target.beginObserving(at: day(-10), in: ctx)
        TargetPause.pause(id, until: .distantFuture)

        XCTAssertEqual(target.periods.count, 1)
        XCTAssertNil(target.openPeriod?.end)
        XCTAssertTrue(target.observed(at: Date()), "paused days are observed")
    }

    func testEndObservingIsSafeToCallTwice() {
        let ctx = makeContext()
        let target = Target(displayName: "X", urlScheme: "x", sortOrder: 0)
        ctx.insert(target)
        target.beginObserving(at: day(-5), in: ctx)

        // Captured once: `day(-1)` is relative to `Date()` at each call, so
        // comparing two separate calls fails on sub-second drift alone.
        let firstClose = day(-1)
        target.endObserving(at: firstClose)
        target.endObserving(at: Date())

        XCTAssertEqual(target.periods.count, 1)
        XCTAssertEqual(target.periods.first?.end, firstClose, "the first close is the real one")
    }

    // MARK: Coverage

    func testFullyObservedIsFalseAcrossAGapAndTrueEitherSide() {
        let ctx = makeContext()
        let target = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)
        target.beginObserving(at: day(-30), in: ctx)
        target.endObserving(at: day(-15))
        target.beginObserving(at: day(-7), in: ctx)

        XCTAssertTrue(target.fullyObserved(DateInterval(start: day(-25), end: day(-20))))
        XCTAssertTrue(target.fullyObserved(DateInterval(start: day(-5), end: day(-1))))
        XCTAssertFalse(target.fullyObserved(DateInterval(start: day(-12), end: day(-9))),
                       "wholly inside the gap")
        XCTAssertFalse(target.fullyObserved(DateInterval(start: day(-16), end: day(-14))),
                       "straddles the close")
        XCTAssertFalse(target.fullyObserved(DateInterval(start: day(-20), end: day(-2))),
                       "spans the gap: two windows do not add up to one")
    }

    /// The invariant behind keeping both fields: `trackedSince` is the
    /// first-ever start and never moves, while each period carries its own.
    func testTrackedSinceIsTheEarliestPeriodStartAcrossARemoveAndReAdd() {
        let ctx = makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)
        let first = day(-40)
        target.trackedSince = first

        target.beginObserving(at: first, in: ctx)
        target.endObserving(at: day(-20))
        target.beginObserving(at: day(-3), in: ctx)

        XCTAssertEqual(target.firstObserved, first)
        XCTAssertEqual(target.trackedSince, target.firstObserved,
                       "trackedSince is derivable from periods, and must stay equal to their minimum")
    }

    // MARK: What the app is allowed to claim

    /// The mirror's trend caption withholds its comparison when either window
    /// has a hole in it. Before 0075 this used first-reach as a coverage proxy
    /// and would happily compare a half-watched week to a whole one.
    func testWeekOverWeekWithholdsTheComparisonWhenAWindowIsNotWhole() {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)
        // Watched the prior week, removed partway through this one.
        target.beginObserving(at: day(-30, from: now), in: ctx)
        target.endObserving(at: day(-3, from: now))

        var reaches: [Reach] = []
        for i in 1...12 {
            let r = Reach(target: target, at: day(-i, from: now),
                          surface: Surface.appIntent.rawValue, intercepted: true)
            ctx.insert(r)
            reaches.append(r)
        }

        let result = MirrorStats.weekOverWeek(reaches, now: now, observed: target.fullyObserved)
        XCTAssertFalse(result.hasFullPriorWeek,
                       "this week has a hole, so there is no honest comparison to draw")
    }

    func testWeekOverWeekStillComparesWhenBothWindowsAreWhole() {
        let ctx = makeContext()
        let now = Date()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)
        target.beginObserving(at: day(-60, from: now), in: ctx)

        var reaches: [Reach] = []
        for i in 1...12 {
            let r = Reach(target: target, at: day(-i, from: now),
                          surface: Surface.appIntent.rawValue, intercepted: true)
            ctx.insert(r)
            reaches.append(r)
        }

        let result = MirrorStats.weekOverWeek(reaches, now: now, observed: target.fullyObserved)
        XCTAssertTrue(result.hasFullPriorWeek)
    }

    /// The fabrication this doc exists to kill: an app nobody was watching last
    /// week must not be described to the writer as "up from 0 last week".
    func testTheDigestInventsNoBaselineForAnAppItWasNotWatching() throws {
        let ctx = makeContext()
        let now = Date()
        let fresh = Target(displayName: "TikTok", urlScheme: "tiktok", sortOrder: 0)
        let old = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 1)
        ctx.insert(fresh)
        ctx.insert(old)
        // TikTok was added two days ago; Instagram has been watched for months.
        fresh.beginObserving(at: day(-2, from: now), in: ctx)
        old.beginObserving(at: day(-90, from: now), in: ctx)

        for i in 1...6 {
            ctx.insert(Reach(target: fresh, at: day(-i, from: now).addingTimeInterval(-3600),
                             surface: Surface.appIntent.rawValue, intercepted: true))
        }
        for i in 1...13 {
            ctx.insert(Reach(target: old, at: day(-i, from: now).addingTimeInterval(-3600),
                             surface: Surface.appIntent.rawValue, intercepted: true))
        }
        try ctx.save()

        let digest = try XCTUnwrap(try RealWeekDigest.build(ctx: ctx, now: now))
        let tiktok = try XCTUnwrap(digest.apps.first { $0.app == "TikTok" })
        XCTAssertNil(tiktok.comparison,
                     "0 was never measured for a week nobody was watching")
        let instagram = try XCTUnwrap(digest.apps.first { $0.app == "Instagram" })
        XCTAssertNotNil(instagram.comparison, "a fully observed app still compares")
    }

    // MARK: - Regressions from the 0075 review

    /// A brand-new mirror is not a removed one. Before the fix every one of the
    /// charted days read unobserved — today included, because the window opened
    /// after the day's midpoint — so the chart drew NO bars and captioned itself
    /// "14 of these days are blank because the mirror was removed", contradicting
    /// the headline that counted the very reach it was hiding.
    func testANewlyAddedMirrorHasNoRemovalGapAndDoesNotHideTodaysBar() {
        let ctx = makeContext()
        let target = Target(displayName: "TikTok", urlScheme: "tiktok", sortOrder: 0)
        ctx.insert(target)
        target.beginObserving(in: ctx)   // starts now, mid-afternoon in real life

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        XCTAssertTrue(target.observed(on: today),
                      "the day tracking began must keep its bar: it holds reaches")
        for offset in 1..<14 {
            let day = cal.date(byAdding: .day, value: -offset, to: today)!
            XCTAssertFalse(target.observed(on: day), "we were not watching yet")
            XCTAssertTrue(target.isBeforeTracking(day),
                          "and that is 'not yet', never 'removed'")
        }
    }

    /// The distinction the caption depends on: a gap is after tracking began.
    func testARemovalGapIsDistinguishedFromTheTimeBeforeTracking() {
        let ctx = makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)
        target.beginObserving(at: day(-10), in: ctx)
        target.endObserving(at: day(-6))
        target.beginObserving(at: day(-2), in: ctx)

        XCTAssertTrue(target.isBeforeTracking(day(-12)), "predates the first window")
        XCTAssertFalse(target.isBeforeTracking(day(-4)), "a real gap")
        XCTAssertFalse(target.observed(on: day(-4)))
    }

    /// A target with no windows says nothing rather than claiming a removal.
    func testATargetWithNoWindowsClaimsNoRemoval() {
        let ctx = makeContext()
        let target = Target(displayName: "Slack", urlScheme: "slack", sortOrder: 0)
        ctx.insert(target)
        XCTAssertTrue(target.isBeforeTracking(Date()))
    }

    /// Removing one app mid-week must not erase the days it WAS watched, and so
    /// must not drag the week under the evidence floor and silence the review
    /// for every other app.
    func testRemovingOneAppMidWeekDoesNotSilenceTheWholeReview() throws {
        let ctx = makeContext()
        let now = Date()
        let kept = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        let removed = Target(displayName: "TikTok", urlScheme: "tiktok", sortOrder: 1)
        ctx.insert(kept)
        ctx.insert(removed)
        kept.beginObserving(at: day(-60, from: now), in: ctx)
        removed.beginObserving(at: day(-60, from: now), in: ctx)

        // Six and five: eleven together clears the floor of ten, neither alone.
        for i in 1...6 {
            ctx.insert(Reach(target: kept, at: day(-i, from: now),
                             surface: Surface.appIntent.rawValue, intercepted: true))
        }
        for i in 1...5 {
            ctx.insert(Reach(target: removed, at: day(-i, from: now),
                             surface: Surface.appIntent.rawValue, intercepted: true,
                             reflection: "scrolling again"))
        }
        try ctx.save()

        // Removed today, after every one of those reaches happened.
        removed.isTracked = false
        removed.endObserving(at: now)
        try ctx.save()

        let digest = try XCTUnwrap(try RealWeekDigest.build(ctx: ctx, now: now))
        XCTAssertEqual(digest.totalReaches, 11,
                       "what happened while we were watching still happened")
        XCTAssertTrue(digest.meetsEvidenceFloor,
                      "one removal must not silence the week for the other apps")
        XCTAssertFalse((digest.reachLog ?? []).contains { $0.contains("scrolling again") },
                       "but a removed app's words stop going to the writer")
        XCTAssertFalse(digest.quotable.contains { $0.contains("scrolling again") },
                       "nor as a quotable answer")
    }

    /// Two targets can share a display name (a grandfathered app beside its
    /// catalog namesake). `appWeeks` groups by name, so the merged group must
    /// only get a comparison when EVERY target behind it was watched.
    func testANameSharedWithAPartlyObservedTargetGetsNoComparison() throws {
        let ctx = makeContext()
        let now = Date()
        let old = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        let grandfathered = Target(displayName: "Reddit", urlScheme: "reddit-custom", sortOrder: 1)
        ctx.insert(old)
        ctx.insert(grandfathered)
        old.beginObserving(at: day(-90, from: now), in: ctx)
        grandfathered.beginObserving(at: day(-3, from: now), in: ctx)   // added Wednesday

        for i in 1...13 {
            ctx.insert(Reach(target: old, at: day(-i, from: now).addingTimeInterval(-3600),
                             surface: Surface.appIntent.rawValue, intercepted: true))
        }
        for i in 1...2 {
            ctx.insert(Reach(target: grandfathered, at: day(-i, from: now).addingTimeInterval(-1800),
                             surface: Surface.appIntent.rawValue, intercepted: true))
        }
        try ctx.save()

        let digest = try XCTUnwrap(try RealWeekDigest.build(ctx: ctx, now: now))
        let reddit = try XCTUnwrap(digest.apps.first { $0.app == "Reddit" })
        XCTAssertNil(reddit.comparison,
                     "half of this group was not watched last week, so its baseline is part-measured")
    }
}
