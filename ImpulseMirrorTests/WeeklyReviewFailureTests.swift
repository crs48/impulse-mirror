import XCTest
import SwiftData
@testable import ImpulseMirror

/// What survives of the weekly failure suite after the 0080 swap: the digest's
/// empty-vs-broken distinction (`RealWeekDigest` is kept, dormant) and the
/// Diagnostics status sentence (`WeeklyReviewStatus`, still on screen until
/// WP9/WP10 retire the row — its copy must keep meaning what it says over
/// whatever ledger state an upgraded device carries).
///
/// The deleted majority drove `WeeklyReviewCoordinator.generateIfDue` through
/// its latch, backfill, and settle edges — machinery the swap removed
/// outright. The study path's failure posture is pinned end to end in
/// `StudyWakeTests`.
@MainActor
final class WeeklyReviewFailureTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!
    private var outbox: ReviewOutbox!

    override func setUp() {
        super.setUp()
        suiteName = "review.failure.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        outbox = ReviewOutbox(defaults: defaults)
        pinReviewSchedule(.weekly)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    // MARK: - RealWeekDigest distinguishes empty from broken

    /// `nil` means "no reaches", which is a fact. A throw means the store failed,
    /// which is a fault. Pre-0051 `(try? fetch) ?? []` collapsed them.
    func testDigestReturnsNilForAnEmptyWeekRatherThanThrowing() throws {
        let ctx = try inMemoryContext()
        XCTAssertNil(try RealWeekDigest.build(ctx: ctx, now: date("2026-07-19 18:00")))
    }

    func testDigestBuildsWhenThereAreReaches() throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: 6, at: date("2026-07-15 21:00"))
        let digest = try XCTUnwrap(
            try RealWeekDigest.build(ctx: ctx, now: date("2026-07-19 18:00")))
        XCTAssertEqual(digest.totalReaches, 6)
    }

    // MARK: - The status sentence
    //
    // State is written directly into the store and the outbox now — the
    // ledger shapes are exactly what the retired pipeline left behind on a
    // real device, and the sentence must keep describing them truthfully.

    func testStatusExplainsAReadyWeek() throws {
        let store = tempStore()
        try store.save(storedReview(week: "2026-07-19"))

        // 0061 — pinned, not inherited. `EntitlementState.shared` is mutated by
        // the host app's own launch, so a suite about the ledger's states must
        // say which side of the paid gate it is reasoning about or it asserts
        // against whatever StoreKit last said.
        let text = WeeklyReviewStatus.describe(now: date("2026-07-22 10:00"),
                                              store: store, outbox: outbox,
                                              isSubscribed: true)
        XCTAssertTrue(text.hasPrefix("Ready"), "got: \(text)")
    }

    func testStatusExplainsAThinWeekWithoutCallingItAFault() {
        outbox.settle("2026-07-19", as: .silent, now: date("2026-07-22 09:00"))

        let text = WeeklyReviewStatus.describe(now: date("2026-07-22 10:00"),
                                              store: tempStore(), outbox: outbox,
                                              isSubscribed: true)
        XCTAssertFalse(text.contains("failed"), "a thin week is not a failure: \(text)")
        XCTAssertTrue(text.contains("2026-07-19"))
    }

    /// 0061 — the fifth case, and the only one that is not about a failure.
    ///
    /// Before it, a non-subscriber read "hasn't been written yet — it will be
    /// the next time you open the app", which is both untrue and unactionable.
    /// Doubly untrue since the swap: no wake writes weekly reviews for anyone.
    /// The assertion worth pinning is the *absence* of that promise as much as
    /// the presence of the invitation.
    func testStatusInvitesRatherThanPromisingWhenNobodyHasPaid() {
        let text = WeeklyReviewStatus.describe(now: date("2026-07-22 10:00"),
                                              store: tempStore(), outbox: outbox,
                                              isSubscribed: false)
        XCTAssertTrue(text.contains("subscription"), "got: \(text)")
        XCTAssertFalse(text.contains("next time you open the app"),
                       "a non-subscriber was promised a review that will never come: \(text)")
        XCTAssertFalse(text.contains("failed"), "not subscribing is not a failure: \(text)")
    }

    // There is deliberately no test for `isSubscribed: nil`. Nil means "ask the
    // shared state", which in a test host is whatever the app's own launch last
    // wrote — so such a test would assert a coincidence.

    // MARK: - Helpers

    private func seed(_ ctx: ModelContext, reaches: Int, at when: Date) {
        let app = Target(displayName: "Instagram", urlScheme: "instagram")
        ctx.insert(app)
        for i in 0..<reaches {
            let r = Reach(target: app, at: when.addingTimeInterval(Double(i) * 60),
                          intercepted: true)
            ctx.insert(r)
        }
        try? ctx.save()
    }

    private func storedReview(week: String) throws -> StoredReview {
        let digest = try DigestFixtures.load("freeform-week")
        var review = WeeklyReview.empty
        review.headline = "A week."
        return StoredReview(weekEnding: week, generatedAt: Date(),
                            writer: "stub/model-1", digest: digest, review: review)
    }

    private func tempStore() -> ReviewStore {
        ReviewStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("review-failure-\(UUID().uuidString)"))
    }

    private func inMemoryContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        return ModelContext(container)
    }

    private func date(_ s: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.timeZone = .current
        return df.date(from: s)!
    }
}
