import XCTest
import SwiftUI
import SwiftData
@testable import ImpulseMirror

/// What outlives the card deck (0080 swap) of the 0045 plumbing: the stored-
/// review archive, the close-identity clock, and the model chain.
///
/// The deleted halves — the share-export geometry, the essay line protocol,
/// the attempt policy, and the `generateIfDue` latch — pinned generation
/// machinery that is gone: nothing generates a weekly review any more
/// (`StudyWakeTests` pins that absence), and the study report's share path
/// has its own geometry tests in `ReportViewTests`.
final class WrappedReviewTests: XCTestCase {

    override func setUp() {
        super.setUp()
        // Every close assertion below is written in Sundays and 18:00s, so the
        // cadence is pinned rather than inherited from whatever
        // `ReviewSchedule.active` happens to be. `ReviewScheduleTests` is where
        // the *active* cadence is proved.
        pinReviewSchedule(.weekly)
    }

    private func tempStore() async -> ReviewStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WrappedReviewTests-\(UUID().uuidString)")
        return await MainActor.run { ReviewStore(directory: dir) }
    }

    private func stored(week: String, headline: String = "A week.") throws -> StoredReview {
        let digest = try DigestFixtures.load("freeform-week")
        var review = WeeklyReview.empty
        review.headline = headline
        return StoredReview(weekEnding: week, generatedAt: Date(),
                            writer: "template", digest: digest, review: review)
    }

    // MARK: - The archive
    //
    // Stored card-era reviews remain on disk after the swap — the archive is
    // the user's history, and the purge rule (`ReviewStorePurgeTests`) only
    // ever deletes the pre-0054 era. These pin that the store still round-
    // trips, orders, and marks them.

    @MainActor
    func testStoreRoundTripsThroughDisk() async throws {
        let store = await tempStore()
        try store.save(try stored(week: "2026-07-19"))
        try store.save(try stored(week: "2026-07-12"))
        XCTAssertEqual(store.latest?.weekEnding, "2026-07-19", "newest week first")

        // A second store over the same directory reads the same reviews back.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WrappedReviewTests-reload-\(UUID().uuidString)")
        let a = ReviewStore(directory: dir)
        try a.save(try stored(week: "2026-07-19", headline: "It was Tuesday all week."))
        let b = ReviewStore(directory: dir)
        XCTAssertEqual(b.latest?.review.headline, "It was Tuesday all week.")
    }

    @MainActor
    func testHeadlineBeforeFeedsTheRepetitionGuard() async throws {
        let store = await tempStore()
        try store.save(try stored(week: "2026-07-12", headline: "Older."))
        try store.save(try stored(week: "2026-07-19", headline: "Newer."))
        XCTAssertEqual(store.headlineBefore("2026-07-19"), "Older.")
        XCTAssertNil(store.headlineBefore("2026-07-12"),
                     "the first stored week has no prior headline")
    }

    @MainActor
    func testMarkViewedClearsTheBadgeOnce() async throws {
        let store = await tempStore()
        try store.save(try stored(week: "2026-07-19"))
        XCTAssertTrue(store.hasUnviewed)
        store.markViewed("2026-07-19")
        XCTAssertFalse(store.hasUnviewed)
        let viewedAt = store.latest?.viewedAt
        XCTAssertNotNil(viewedAt)
        store.markViewed("2026-07-19")
        XCTAssertEqual(store.latest?.viewedAt, viewedAt,
                       "a second view never rewrites the first-viewed stamp")
    }

    // MARK: - The close-out clock
    //
    // Nothing generates or arms on these instants any more; they survive as
    // close IDENTITY (stored files are named by them, the purge unlatches by
    // them, the dormant status sentence reads them), so the calendar math
    // stays pinned.

    private func date(_ string: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.timeZone = .current
        return df.date(from: string)!
    }

    func testLastCloseIsTheMostRecentSundayEvening() {
        // 2026-07-19 is a Sunday; 2026-07-22 a Wednesday.
        let close = WeeklyReviewCoordinator.lastClose(now: date("2026-07-22 09:00"))
        XCTAssertEqual(close, date("2026-07-19 18:00"))
    }

    func testSundayBeforeSixStillBelongsToLastWeek() {
        let close = WeeklyReviewCoordinator.lastClose(now: date("2026-07-19 17:59"))
        XCTAssertEqual(close, date("2026-07-12 18:00"),
                       "at 5:59pm Sunday the week has not closed yet")
        let after = WeeklyReviewCoordinator.lastClose(now: date("2026-07-19 18:00"))
        XCTAssertEqual(after, date("2026-07-19 18:00"))
    }

    func testNextCloseIsTheComingSundayEvening() {
        // Wednesday 2026-07-22 → the Sunday after it.
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-07-22 09:00")),
                       date("2026-07-26 18:00"))
    }

    func testNextCloseOnSundayStraddlesTheCloseHour() {
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-07-19 17:59")),
                       date("2026-07-19 18:00"),
                       "before the close, today's close is still ahead of us")
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-07-19 18:00")),
                       date("2026-07-26 18:00"),
                       "at the close, the next one is a week out — never the same instant")
    }

    func testNextCloseCrossesMonthAndYearBoundaries() {
        // 2026-08-02 is a Sunday: the close is in a different month from Friday.
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-07-31 12:00")),
                       date("2026-08-02 18:00"))
        // 2027-01-03 is the first Sunday of the new year.
        XCTAssertEqual(WeeklyReviewCoordinator.nextClose(now: date("2026-12-31 12:00")),
                       date("2027-01-03 18:00"))
    }

    /// Across a DST transition the answer stays "Sunday, 18:00 *local*" — which
    /// is a different number of elapsed seconds, and that is the point.
    func testNextCloseIsLocalSixPMAcrossADSTTransition() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        // US DST ends Sunday 2026-11-01. From the Friday before, the next close
        // is that Sunday at 18:00 local — after the clocks went back, so it is
        // 18:00 on the wall and *not* 18:00 minus an hour of elapsed time.
        let friday = try XCTUnwrap(cal.date(from: DateComponents(
            year: 2026, month: 10, day: 30, hour: 12)))
        let next = try XCTUnwrap(WeeklyReviewCoordinator.nextClose(now: friday, calendar: cal))
        XCTAssertEqual(cal.component(.hour, from: next), 18)
        XCTAssertEqual(cal.component(.day, from: next), 1)
        XCTAssertEqual(cal.component(.weekday, from: next), 1, "a Sunday")
    }

    // MARK: - The model chain
    //
    // `ModelChainWriter` stays live: the canary resolves through it, and the
    // fall-sideways rules are about credentials and provider outages, not
    // cards.

    /// 0056 — the chain walks past a model that fails and reports the one that
    /// actually wrote the week. Reporting the primary would hide exactly the
    /// problem the chain exists to survive: a primary quietly broken for a month.
    @MainActor
    func testTheModelChainFallsToTheNextModelAndSaysWhichWrote() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        let chain = ModelChainWriter(writers: [
            ThrowingWriter(error: ReviewError.upstream(status: 404, message: "retired")),
            StubWriter(),
        ])
        let review = try await chain.write(digest)
        XCTAssertEqual(review.headline, StubWriter.review.headline)
        XCTAssertEqual(chain.name, "stub/model-1",
                       "the chain must name the model that wrote it")
    }

    /// A missing credential is about the request, not the model — asking four
    /// models the same unauthorised question wastes three calls.
    @MainActor
    func testTheModelChainStopsImmediatelyOnAMissingKey() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        let counter = CountingWriter(error: ReviewError.missingKey)
        let chain = ModelChainWriter(writers: [counter, counter, counter])
        do {
            _ = try await chain.write(digest)
            XCTFail("expected a throw")
        } catch ReviewError.missingKey {
            let calls = await counter.calls
            XCTAssertEqual(calls, 1, "the walk stops at a credential failure")
        }
    }
}

// MARK: - Writer doubles

/// A writer that always fails, for the fall-sideways edge.
private struct ThrowingWriter: ReviewWriter {
    let error: Error
    var name: String { "throwing" }
    var isAvailable: Bool { true }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview { throw error }
}

/// Counts how many times the chain asked it.
private actor CountingWriter: ReviewWriter {
    let error: ReviewError
    private(set) var calls = 0

    init(error: ReviewError) { self.error = error }

    nonisolated var name: String { "counting" }
    nonisolated var isAvailable: Bool { true }

    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        calls += 1
        throw error
    }
}

/// A writer that always succeeds, to prove the writer's name is what gets
/// recorded rather than a hardcoded "template".
private struct StubWriter: ReviewWriter {
    static let review = WeeklyReview(headline: "A stubbed week.", changed: [],
                                     steady: [], noticing: "Nothing.")
    var name: String { "stub/model-1" }
    var isAvailable: Bool { true }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview { Self.review }
}
