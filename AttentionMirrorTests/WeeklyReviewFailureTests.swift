import XCTest
import SwiftData
@testable import AttentionMirror

/// The failure edges of the weekly close-out (0051).
///
/// 0050 fixed the latch-before-work defect; what remained was that a *generated*
/// review could still be lost to a failed disk write, and that a thrown fetch was
/// indistinguishable from an empty week. Both used to spend the week permanently.
/// These tests pin the distinction that matters: **"correctly nothing" latches,
/// "broken" does not.**
final class WeeklyReviewFailureTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!
    /// 0056 — the settled-week ledger the string array became. Per-test, so the
    /// backoff state of one case cannot suppress the attempt in the next.
    private var outbox: ReviewOutbox!
    private var runLog: ReviewRunLog!

    @MainActor
    override func setUp() {
        super.setUp()
        suiteName = "review.failure.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        outbox = ReviewOutbox(defaults: defaults)
        runLog = ReviewRunLog(defaults: defaults)
        ProviderBreaker.reset()
        pinReviewSchedule(.weekly)   // this suite reasons in Sunday-shaped closes
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }


    // MARK: - "Correctly nothing" is terminal

    /// A week with no reaches at all is a correct silence, and it latches so the
    /// app doesn't re-derive the same answer on every foreground.
    @MainActor
    func testAnEmptyWeekLatchesAndIsNotTreatedAsAFailure() async throws {
        let ctx = try inMemoryContext()
        let store = tempStore()

        let produced = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(),
            store: store, defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertNil(produced)
        XCTAssertTrue(outbox.isSettled("2026-07-19"),
                      "an empty week is terminal — it must not be reconsidered")
    }

    /// Below the evidence floor is also correct output (0038), and also terminal.
    @MainActor
    func testABelowFloorWeekLatches() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor - 5, at: date("2026-07-15 21:00"))
        let store = tempStore()

        let produced = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(),
            store: store, defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertNil(produced)
        XCTAssertTrue(outbox.isSettled("2026-07-19"))
    }

    // MARK: - "Broken" is retryable

    /// The bug this doc was written about, in its surviving form: the review is
    /// generated successfully and then the write fails. Pre-0051 the week latched
    /// anyway and the artifact was gone forever.
    @MainActor
    func testAReviewThatFailsToWriteIsRetryableRatherThanLost() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        // A directory path that cannot be written to: the store's parent is a
        // regular file, so `write(to:)` fails for real rather than by injection.
        let blocker = FileManager.default.temporaryDirectory
            .appendingPathComponent("blocker-\(UUID().uuidString)")
        try Data("not a directory".utf8).write(to: blocker)
        let store = ReviewStore(directory: blocker.appendingPathComponent("weeks"))

        let produced = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(),
            store: store, defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertNil(produced, "the write failed, so nothing was produced")
        XCTAssertFalse(outbox.isSettled("2026-07-19"),
                     "a generated-but-unsaved review must leave the week open to retry")
        XCTAssertTrue(FailureLog.shared.records.contains { $0.code == .reviewSaveThrew },
                      "and it must be knowable afterwards")
    }

    /// And once the destination works, the retry succeeds and latches.
    @MainActor
    func testTheRetryAfterAFailedWriteSucceeds() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        let blocker = FileManager.default.temporaryDirectory
            .appendingPathComponent("blocker-\(UUID().uuidString)")
        try Data("not a directory".utf8).write(to: blocker)

        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(),
            store: ReviewStore(directory: blocker.appendingPathComponent("weeks")),
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)
        XCTAssertFalse(outbox.isSettled("2026-07-19"))

        // Same week, a store that works — and a later clock, because 0056's
        // backoff is now in force. That is the point of it: the retry after a
        // failure is spaced rather than immediate, so ten launches during an
        // outage make one call. `nextAttemptAfter` is two hours out after one
        // failed attempt.
        let produced = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 12:00"), writer: StubWriter(),
            store: tempStore(), defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertNotNil(produced, "the week was still open, so the retry wrote it")
        XCTAssertTrue(outbox.isSettled("2026-07-19"))
    }

    /// A writer that throws leaves the week open (0050's behaviour, pinned here so
    /// the 0051 changes cannot regress it).
    @MainActor
    func testAThrowingWriterLeavesTheWeekOpen() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))

        let produced = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-19 19:00"), writer: BrokenWriter(),
            store: tempStore(), defaults: defaults,
            consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertNil(produced)
        XCTAssertFalse(outbox.isSettled("2026-07-19"),
                       "a transport failure inside the deadline must not spend the week")
    }

    // MARK: - The weeks you were away (0055)

    /// The bug this fixes: only the most recent close was ever examined, so a
    /// week you did not open the app during was skipped and could never be
    /// picked up again. The reaches survived; no review was ever written for
    /// them, and nothing said so.
    @MainActor
    func testWeeksMissedWhileAwayAreWrittenOnReturn() async throws {
        let ctx = try inMemoryContext()
        let store = tempStore()
        let target = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)

        // Three weeks of real reaches, ending Sun 2026-07-05, -12 and -19.
        for close in ["2026-07-05 18:00", "2026-07-12 18:00", "2026-07-19 18:00"] {
            let end = date(close)
            for i in 1...14 {
                ctx.insert(Reach(target: target,
                                 at: end.addingTimeInterval(-Double(i) * 3_600),
                                 surface: Surface.appIntent.rawValue, intercepted: true,
                                 reflection: "week of \(close)"))
            }
        }
        try ctx.save()

        // The user opens the app once, on the Wednesday after the third close.
        let newest = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(),
            store: store, defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertEqual(newest?.weekEnding, "2026-07-19",
                       "the most recent week is what surfaces")
        XCTAssertEqual(store.reviews.map(\.weekEnding),
                       ["2026-07-19", "2026-07-12", "2026-07-05"],
                       "and the weeks they were away were written too, not skipped")
    }

    /// Backfill is bounded: coming back after a long absence should not mint a
    /// review for every week since the install.
    @MainActor
    func testBackfillIsBoundedToTheWindow() {
        // The literal, not `backfillCloses` on both sides: widening the window is
        // a decision about how many reviews a returning user is handed, and it
        // should have to come here and say so.
        let closes = WeeklyReviewCoordinator.owedCloses(now: date("2026-07-22 09:00"))
        XCTAssertEqual(closes.count, 4, "four weeks back, about a month")
        XCTAssertEqual(closes.map { self.dayString($0) },
                       ["2026-06-28", "2026-07-05", "2026-07-12", "2026-07-19"],
                       "consecutive Sundays, oldest first")
    }

    /// EVERY week in the window is settled, not just the newest — the reason the
    /// latch had to become a list. A single "last considered week" would record
    /// only 2026-07-19 here, and the three quiet weeks would be re-examined on
    /// every launch forever.
    @MainActor
    func testEveryWeekInTheWindowIsSettledNotJustTheNewest() async throws {
        let ctx = try inMemoryContext()
        let store = tempStore()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)
        // Only the newest week has reaches; the three before it are genuinely
        // empty, which is the case a single-string latch cannot represent.
        let end = date("2026-07-19 18:00")
        for i in 1...14 {
            ctx.insert(Reach(target: target, at: end.addingTimeInterval(-Double(i) * 3_600),
                             surface: Surface.appIntent.rawValue, intercepted: true))
        }
        try ctx.save()

        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(),
            store: store, defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        for week in ["2026-06-28", "2026-07-05", "2026-07-12", "2026-07-19"] {
            XCTAssertTrue(outbox.isSettled(week),
                          "\(week) must be settled, not reconsidered every launch")
        }
    }

    /// A week already written is never rewritten, and a week already settled is
    /// never re-derived — checked by watching the store, and by proving the
    /// second launch reaches no week at all.
    @MainActor
    func testABackfilledWeekIsNotRegeneratedOnTheNextLaunch() async throws {
        let ctx = try inMemoryContext()
        let store = tempStore()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)
        // Reaches in TWO of the window's weeks, so more than one review exists
        // and the assertion cannot be satisfied by the file guard alone.
        for close in ["2026-07-12 18:00", "2026-07-19 18:00"] {
            let end = date(close)
            for i in 1...14 {
                ctx.insert(Reach(target: target, at: end.addingTimeInterval(-Double(i) * 3_600),
                                 surface: Surface.appIntent.rawValue, intercepted: true))
            }
        }
        try ctx.save()

        let consent = TelemetryConsent(defaults: defaults)
        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(),
            store: store, defaults: defaults, consent: consent,
            outbox: outbox, runLog: runLog, announce: false)
        XCTAssertEqual(store.reviews.map(\.weekEnding), ["2026-07-19", "2026-07-12"])
        let afterFirst = store.reviews.map(\.generatedAt)

        let second = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 10:00"), writer: StubWriter(),
            store: store, defaults: defaults, consent: consent,
            outbox: outbox, runLog: runLog, announce: false)
        XCTAssertNil(second, "a second launch has nothing left to write")
        XCTAssertEqual(store.reviews.map(\.generatedAt), afterFirst,
                       "nothing is rewritten on a second launch")
    }

    // MARK: - RealWeekDigest distinguishes empty from broken

    /// `nil` means "no reaches", which is a fact. A throw means the store failed,
    /// which is a fault. Pre-0051 `(try? fetch) ?? []` collapsed them.
    @MainActor
    func testDigestReturnsNilForAnEmptyWeekRatherThanThrowing() throws {
        let ctx = try inMemoryContext()
        XCTAssertNil(try RealWeekDigest.build(ctx: ctx, now: date("2026-07-19 18:00")))
    }

    @MainActor
    func testDigestBuildsWhenThereAreReaches() throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: 6, at: date("2026-07-15 21:00"))
        let digest = try XCTUnwrap(
            try RealWeekDigest.build(ctx: ctx, now: date("2026-07-19 18:00")))
        XCTAssertEqual(digest.totalReaches, 6)
    }

    // MARK: - The status sentence

    @MainActor
    func testStatusExplainsAReadyWeek() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        let store = tempStore()
        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(),
            store: store, defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        // 0061 — pinned, not inherited. `EntitlementState.shared` is mutated by
        // the host app's own launch, so a suite about the *pipeline's* states
        // must say which side of the paid gate it is reasoning about or it
        // asserts against whatever StoreKit last said.
        let text = WeeklyReviewStatus.describe(now: date("2026-07-22 10:00"),
                                              store: store, outbox: outbox,
                                              isSubscribed: true)
        XCTAssertTrue(text.hasPrefix("Ready"), "got: \(text)")
    }

    @MainActor
    func testStatusExplainsAThinWeekWithoutCallingItAFault() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: 2, at: date("2026-07-15 21:00"))
        let store = tempStore()
        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(),
            store: store, defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        // 0061 — pinned, not inherited. `EntitlementState.shared` is mutated by
        // the host app's own launch, so a suite about the *pipeline's* states
        // must say which side of the paid gate it is reasoning about or it
        // asserts against whatever StoreKit last said.
        let text = WeeklyReviewStatus.describe(now: date("2026-07-22 10:00"),
                                              store: store, outbox: outbox,
                                              isSubscribed: true)
        XCTAssertFalse(text.contains("failed"), "a thin week is not a failure: \(text)")
        XCTAssertTrue(text.contains("2026-07-19"))
    }

    /// 0061 — the fifth case, and the only one that is not about a failure.
    ///
    /// Before it, a non-subscriber read "hasn't been written yet — it will be
    /// the next time you open the app", which is both untrue and unactionable:
    /// no wake will ever write it, because no key will ever be minted. The
    /// assertion worth pinning is the *absence* of that promise as much as the
    /// presence of the invitation.
    @MainActor
    func testStatusInvitesRatherThanPromisingWhenNobodyHasPaid() async throws {
        let store = tempStore()
        let text = WeeklyReviewStatus.describe(now: date("2026-07-22 10:00"),
                                              store: store, outbox: outbox,
                                              isSubscribed: false)
        XCTAssertTrue(text.contains("subscription"), "got: \(text)")
        XCTAssertFalse(text.contains("next time you open the app"),
                       "a non-subscriber was promised a review that will never come: \(text)")
        XCTAssertFalse(text.contains("failed"), "not subscribing is not a failure: \(text)")
    }

    // There is deliberately no test for `isSubscribed: nil`. Nil means "ask the
    // shared state", which in a test host is whatever the app's own launch last
    // wrote — so such a test would assert a coincidence. The behaviour it would
    // cover (do not invite before StoreKit has answered) is a property of the
    // `== false` comparison in `describe`, which the two tests above pin from
    // both sides.

    // MARK: - Helpers

    @MainActor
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

    @MainActor
    private func tempStore() -> ReviewStore {
        ReviewStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("review-failure-\(UUID().uuidString)"))
    }

    @MainActor
    private func inMemoryContext() throws -> ModelContext {
        let schema = Schema([Target.self, Reach.self, WebTarget.self])
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        return ModelContext(container)
    }

    private func dayString(_ d: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: d)
    }

    private func date(_ s: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.timeZone = .current
        return df.date(from: s)!
    }
}

/// Always fails, so `attempt()` takes its retry branch.
private struct BrokenWriter: ReviewWriter {
    var name: String { "broken" }
    var isAvailable: Bool { true }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        throw ReviewError.upstream(status: 502, message: nil)
    }
}
