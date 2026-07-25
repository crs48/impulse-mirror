import XCTest
import SwiftUI
import SwiftData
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

    // MARK: - Share export

    /// Every card kind exports at exactly 1080x1920 (@3x story size), and the
    /// artwork is the card's own dark gradient, not the empty-environment
    /// black or white that a missing injection produces.
    // MARK: - The essay line protocol (0048)

    func testEssayLinesParseBulletsAndLede() {
        let caption = "47 reaches this week.\n- One fact.\n\n- \"a quote\"\n  - indented bullet\ntrailing lede"
        XCTAssertEqual(EssayLines.parse(caption), [
            .lede("47 reaches this week."),
            .bullet("One fact."),
            .bullet("\"a quote\""),
            .bullet("indented bullet"),
            .lede("trailing lede"),
        ])
    }

    func testProseCaptionFallsThroughAsASingleLede() {
        // Stored v8-era decks and the paragraph arm keep their rendering.
        XCTAssertEqual(EssayLines.parse("One long paragraph, no bullets."),
                       [.lede("One long paragraph, no bullets.")])
        XCTAssertEqual(EssayLines.parse(""), [])
    }

    func testTemplateEssaySpeaksTheLineProtocol() throws {
        let digest = try DigestFixtures.load("freeform-week")
        let deck = CardDeck.template(for: digest)
        let essay = try XCTUnwrap(deck.copy.first { $0.kind == CardKind.essay.rawValue })
        let lines = EssayLines.parse(essay.caption)
        guard case .lede = lines.first else {
            return XCTFail("the essay opens with a numbers lede: \(lines)")
        }
        let bullets = lines.filter { if case .bullet = $0 { return true }; return false }
        XCTAssertGreaterThanOrEqual(bullets.count, 3,
                                    "the floor deals one fact per line: \(essay.caption)")
    }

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

    // MARK: - nextClose: what the background requests arm for (0050)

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

    // MARK: - The attempt policy: what latches, what retries (0050)

    /// The pre-0050 bug: any failure burned the week forever. A transport
    /// failure must come back `.retry` so the next wake source tries again.
    func testTransportFailureBeforeTheDeadlineRetries() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        let close = date("2026-07-19 18:00")
        let outcome = await WeeklyReviewCoordinator.attempt(
            digest: digest, close: close,
            now: close.addingTimeInterval(3600),          // an hour later
            writer: ThrowingWriter(error: ReviewError.upstream(status: 503, message: "nope")))
        XCTAssertEqual(outcome, .retry)
    }

    /// Past the deadline the offline floor beats saying nothing — and the
    /// stored writer must say "template", not the model that failed.
    func testTransportFailurePastTheDeadlineFallsToTheTemplateFloor() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        let close = date("2026-07-19 18:00")
        let past = close.addingTimeInterval(
            TimeInterval(WeeklyReviewCoordinator.deadlineHours * 3600) + 60)
        let outcome = await WeeklyReviewCoordinator.attempt(
            digest: digest, close: close, now: past,
            writer: ThrowingWriter(error: ReviewError.truncated))

        guard case .produced(let review, let writer) = outcome else {
            return XCTFail("expected the floor to produce a review: \(outcome)")
        }
        XCTAssertEqual(writer, "template",
                       "a fallback review records who actually wrote it")
        XCTAssertFalse(review.headline.isEmpty)
    }

    /// A below-floor week is a terminal, correct "nothing" — never a retry.
    func testBelowEvidenceFloorIsSilentNotRetryable() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        let close = date("2026-07-19 18:00")
        for now in [close.addingTimeInterval(60),
                    close.addingTimeInterval(TimeInterval(48 * 3600))] {
            let outcome = await WeeklyReviewCoordinator.attempt(
                digest: digest, close: close, now: now,
                writer: ThrowingWriter(error: ReviewError.belowEvidenceFloor))
            XCTAssertEqual(outcome, .silent, "before and after the deadline alike")
        }
    }

    func testASucceedingWriterIsRecordedByName() async throws {
        let digest = try DigestFixtures.load("freeform-week")
        let close = date("2026-07-19 18:00")
        let outcome = await WeeklyReviewCoordinator.attempt(
            digest: digest, close: close, now: close, writer: StubWriter())
        XCTAssertEqual(outcome, .produced(StubWriter.review, writer: "stub/model-1"))
    }

    // MARK: - generateIfDue: the latch, end to end

    private func makeContext() -> ModelContext {
        let schema = Schema([Target.self, Reason.self, Attempt.self,
                             JournalEntry.self, CheckInResponse.self, WebTarget.self,
                             WebVisit.self, ChatMessage.self, StateSignal.self,
                             HarnessSession.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    private func scratchDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "WrappedReviewTests-\(UUID().uuidString)")!
        return defaults
    }

    /// An empty store has no reaches, so there is no week to review: terminal,
    /// silent, and latched so it isn't rebuilt on every foreground.
    @MainActor
    func testAWeekWithNoReachesLatchesAndStaysSilent() async {
        let ctx = makeContext()
        let store = await tempStore()
        let defaults = scratchDefaults()
        let now = date("2026-07-22 09:00")

        let stored = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: now, store: store, defaults: defaults)
        XCTAssertNil(stored)
        XCTAssertEqual(defaults.string(forKey: "wrapped.lastConsideredWeek"), "2026-07-19",
                       "the week is latched, so it isn't re-examined every foreground")
    }

    /// A week already on disk is never regenerated, latch or no latch.
    @MainActor
    func testAnAlreadyStoredWeekIsANoOp() async throws {
        let ctx = makeContext()
        let store = await tempStore()
        let defaults = scratchDefaults()
        try store.save(try stored(week: "2026-07-19", headline: "The first write."))

        let again = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), store: store, defaults: defaults)
        XCTAssertNil(again)
        XCTAssertEqual(store.review(for: "2026-07-19")?.review.headline, "The first write.",
                       "the stored week is untouched")
    }

    /// Concurrent callers must produce **one** review, not one each. The
    /// stored-review and latch checks don't cover this on their own:
    /// `generateIfDue` suspends at `writer.write`, and before the in-flight
    /// guard a second caller arriving during that suspension saw an unsaved,
    /// unlatched week and generated it again — two paid model calls and two
    /// banners once the AI writer ships.
    @MainActor
    func testConcurrentCallersGenerateTheWeekExactlyOnce() async throws {
        let ctx = makeContext()
        let store = await tempStore()
        let defaults = scratchDefaults()
        let now = date("2026-07-22 09:00")
        seedAWeekOfReaches(ctx: ctx, upTo: date("2026-07-19 18:00"))

        // A writer that suspends, so every caller is inside the window at once.
        let writer = SlowWriter()
        async let a = WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: now, writer: writer, store: store, defaults: defaults)
        async let b = WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: now, writer: writer, store: store, defaults: defaults)
        async let c = WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: now, writer: writer, store: store, defaults: defaults)
        let produced = await [a, b, c].compactMap { $0 }

        XCTAssertEqual(produced.count, 1, "exactly one caller writes the week")
        XCTAssertEqual(store.reviews.count, 1)
        let writes = await writer.writeCount
        XCTAssertEqual(writes, 1, "the writer is invoked once, not once per caller")
    }

    /// Two apps' worth of reaches inside the closed week, enough to clear the
    /// evidence floor.
    @MainActor
    private func seedAWeekOfReaches(ctx: ModelContext, upTo close: Date) {
        for (i, name) in ["Instagram", "YouTube"].enumerated() {
            let target = Target(displayName: name, urlScheme: name.lowercased(),
                                sfSymbol: "app", sortOrder: i)
            ctx.insert(target)
            for day in 1...6 {
                for n in 0..<3 {
                    ctx.insert(Attempt(
                        target: target, reasonId: nil, reasonLabel: nil,
                        canonicalKey: nil, outcome: Outcome.opened,
                        startedAt: close.addingTimeInterval(
                            -Double(day) * 86_400 + Double(n) * 3_600),
                        secondsToDecide: 4, surface: "appIntent"))
                }
            }
        }
        try? ctx.save()
    }

    // MARK: - The announcement rule (0050)

    /// Nothing generated means nothing to say. The banner never claims content
    /// that doesn't exist.
    func testNothingGeneratedAnnouncesNothing() {
        XCTAssertNil(WeeklyReviewCoordinator.announcement(for: nil,
                                                          now: date("2026-07-19 19:00")))
    }

    func testAnnouncementCarriesTheReviewsOwnHeadline() throws {
        let review = try stored(week: "2026-07-19", headline: "142 reaches across 4 apps.")
        let out = try XCTUnwrap(WeeklyReviewCoordinator.announcement(
            for: review, now: date("2026-07-19 19:00")))
        XCTAssertEqual(out.body, "142 reaches across 4 apps.")
        XCTAssertNil(out.at, "outside quiet hours it lands immediately")
    }

    /// The pre-warm's natural window is overnight, so quiet hours must delay the
    /// banner rather than swallow it — otherwise a 3am generation announces
    /// never, and the backstop has already been cancelled.
    func testQuietHoursDelaysTheAnnouncementToBreakfast() throws {
        let review = try stored(week: "2026-07-19", headline: "A quiet week.")
        let out = try XCTUnwrap(WeeklyReviewCoordinator.announcement(
            for: review, now: date("2026-07-20 03:00")))
        XCTAssertEqual(out.at, date("2026-07-20 08:00"))

        // 23:30 spills over midnight into the next morning.
        let late = try XCTUnwrap(WeeklyReviewCoordinator.announcement(
            for: review, now: date("2026-07-19 23:30")))
        XCTAssertEqual(late.at, date("2026-07-20 08:00"))
    }

    // MARK: - The backstop's re-arm rule (0050)

    /// A repeating trigger can't skip one occurrence, so re-arming between the
    /// announce and 19:00 would fire a weaker duplicate the same evening.
    func testBackstopIsHeldBackAfterAnAnnounceUntilItsHourPasses() {
        XCTAssertFalse(WeeklyReviewCoordinator.shouldArmBackstop(
            now: date("2026-07-19 18:15"), hasReviewForLastClose: true),
            "the review was just announced and 19:00 is still ahead")
        XCTAssertTrue(WeeklyReviewCoordinator.shouldArmBackstop(
            now: date("2026-07-19 19:00"), hasReviewForLastClose: true),
            "at 19:00 the next occurrence is a week out — arm it")
        XCTAssertTrue(WeeklyReviewCoordinator.shouldArmBackstop(
            now: date("2026-07-20 09:00"), hasReviewForLastClose: true),
            "Monday morning re-arms for the coming Sunday")
    }

    /// With no review for the closed week the backstop is the only thing that
    /// will prompt at all, so it always arms.
    func testBackstopAlwaysArmsWhenNothingWasAnnounced() {
        for stamp in ["2026-07-19 18:15", "2026-07-19 19:00", "2026-07-22 09:00"] {
            XCTAssertTrue(WeeklyReviewCoordinator.shouldArmBackstop(
                now: date(stamp), hasReviewForLastClose: false), stamp)
        }
    }
}

// MARK: - Writer doubles

/// A writer that always fails, for the retry/deadline edges.
private struct ThrowingWriter: ReviewWriter {
    let error: Error
    var name: String { "throwing" }
    var isAvailable: Bool { true }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview { throw error }
}

/// A writer that suspends before answering and counts its calls — the shape
/// needed to catch concurrent callers inside the same generation window.
private actor SlowWriter: ReviewWriter {
    private(set) var writeCount = 0

    nonisolated var name: String { "slow" }
    nonisolated var isAvailable: Bool { true }

    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        writeCount += 1
        try? await Task.sleep(nanoseconds: 60_000_000)
        return try await TemplateWriter().write(digest)
    }
}

/// A writer that always succeeds, to prove the writer's name is what gets
/// recorded rather than a hardcoded "template".
private struct StubWriter: ReviewWriter {
    static let review = WeeklyReview(headline: "A stubbed week.", changed: [],
                                     steady: [], noticing: "Nothing.", paragraph: nil)
    var name: String { "stub/model-1" }
    var isAvailable: Bool { true }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview { Self.review }
}
