import XCTest
import SwiftUI
@testable import AttentionMirror

/// The 0045 plumbing: review persistence, the Sunday close-out clock, and
/// the share-export geometry.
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

    // MARK: - Share export

    /// Every card kind exports at exactly 1080x1920 (@3x story size), and the
    /// artwork is the card's own dark gradient, not the empty-environment
    /// black or white that a missing injection produces.
    @MainActor
    func testShareExportIsStorySizedForEveryCardKind() throws {
        let digest = try DigestFixtures.load("freeform-week")
        let deck = CardDeck.template(for: digest)
        XCTAssertEqual(deck.manifest.count, CardKind.allCases.count,
                       "the fixture deals the full deck, so every kind gets exercised")
        for entry in deck.manifest {
            let card = ResolvedCard(entry: entry, copy: try XCTUnwrap(deck.copy(for: entry)),
                                    archetype: deck.archetype, digest: digest)
            let cg = try XCTUnwrap(ShareCardRenderer.renderCG(card), entry.kind.rawValue)
            XCTAssertEqual(cg.width, 1080, entry.kind.rawValue)
            XCTAssertEqual(cg.height, 1920, entry.kind.rawValue)

            let mean = try XCTUnwrap(averageColor(cg), entry.kind.rawValue)
            XCTAssertGreaterThan(mean.a, 0.95, "\(entry.kind.rawValue): opaque artwork")
            let brightness = (mean.r + mean.g + mean.b) / 3
            XCTAssertGreaterThan(brightness, 0.02,
                                 "\(entry.kind.rawValue): not the all-black of a failed render")
            XCTAssertLessThan(brightness, 0.6,
                              "\(entry.kind.rawValue): dark-art card, not a white sheet")
        }
    }

    /// Draws the image into a 1x1 RGBA context — the mean color, cheaply.
    private func averageColor(_ image: CGImage) -> (r: Double, g: Double, b: Double, a: Double)? {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1,
                                  bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Double(pixel[0]) / 255, Double(pixel[1]) / 255,
                Double(pixel[2]) / 255, Double(pixel[3]) / 255)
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
