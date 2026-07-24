import XCTest
@testable import AttentionMirror

/// The 0045 plumbing: review persistence and the Sunday close-out clock.
final class WrappedReviewTests: XCTestCase {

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

    @MainActor
    func testStoreRoundTripsThroughDisk() async throws {
        let store = await tempStore()
        store.save(try stored(week: "2026-07-19"))
        store.save(try stored(week: "2026-07-12"))
        XCTAssertEqual(store.latest?.weekEnding, "2026-07-19", "newest week first")

        // A second store over the same directory reads the same reviews back.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WrappedReviewTests-reload-\(UUID().uuidString)")
        let a = ReviewStore(directory: dir)
        a.save(try stored(week: "2026-07-19", headline: "It was Tuesday all week."))
        let b = ReviewStore(directory: dir)
        XCTAssertEqual(b.latest?.review.headline, "It was Tuesday all week.")
    }

    @MainActor
    func testHeadlineBeforeFeedsTheRepetitionGuard() async throws {
        let store = await tempStore()
        store.save(try stored(week: "2026-07-12", headline: "Older."))
        store.save(try stored(week: "2026-07-19", headline: "Newer."))
        XCTAssertEqual(store.headlineBefore("2026-07-19"), "Older.")
        XCTAssertNil(store.headlineBefore("2026-07-12"),
                     "the first stored week has no prior headline")
    }

    @MainActor
    func testMarkViewedClearsTheBadgeOnce() async throws {
        let store = await tempStore()
        store.save(try stored(week: "2026-07-19"))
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
}
