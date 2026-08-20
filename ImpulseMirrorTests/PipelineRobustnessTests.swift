import XCTest
import SwiftData
@testable import ImpulseMirror

/// The robustness layer (0056): backoff, the breaker, the outbox, wake-source
/// redundancy, and the clock.
///
/// These cover the mechanisms this codebase borrowed from server-side digest
/// pipelines — an idempotency key, exponential backoff, a dead letter queue —
/// which it had exactly one of before (the week key) and needed all three of
/// once the template floor stopped papering over failures.
@MainActor
final class PipelineRobustnessTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!
    private var outbox: ReviewOutbox!
    private var runLog: ReviewRunLog!

    override func setUp() {
        super.setUp()
        suiteName = "pipeline.robustness.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        outbox = ReviewOutbox(defaults: defaults)
        runLog = ReviewRunLog(defaults: defaults)
        ProviderBreaker.reset()
        pinReviewSchedule(.weekly)   // this suite reasons in Sunday-shaped closes
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        ProviderBreaker.reset()
        super.tearDown()
    }

    // MARK: - Backoff

    /// The headline number: ten wakes during an outage make **one** model call.
    /// Before the backoff every wake source retried immediately, so ten app
    /// launches meant ten failing requests against a $0.05 weekly key budget.
    func testTenWakesDuringAnOutageMakeOneCall() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        let writer = CountingBrokenWriter()
        let now = date("2026-07-19 19:00")

        for _ in 0..<10 {
            _ = await WeeklyReviewCoordinator.generateIfDue(
                ctx: ctx, now: now, writer: writer, store: tempStore(),
                defaults: defaults, consent: TelemetryConsent(defaults: defaults),
                outbox: outbox, runLog: runLog, announce: false)
        }

        XCTAssertEqual(writer.calls, 1,
                       "nine of the ten wakes were inside the backoff and made no request")
        XCTAssertFalse(outbox.isSettled("2026-07-19"),
                       "and the week is still open — a backoff is not a settlement")
    }

    /// Backoff grows and then stops growing. The ceiling matters: six hours
    /// against a 48-hour deadline leaves plenty of clean attempts, where an
    /// unbounded doubling would wait out the whole window after five failures.
    func testBackoffDoublesThenCapsAtSixHours() {
        let start = date("2026-07-19 19:00")
        var expected: [TimeInterval] = []
        for attempt in 1...6 {
            outbox.recordRetry("2026-07-19", code: "upstream_503", now: start)
            expected.append(min(pow(2.0, Double(attempt)) * 3600, ReviewOutbox.maxBackoff))
            let next = try? XCTUnwrap(outbox.record(for: "2026-07-19")?.nextAttemptAfter)
            XCTAssertEqual(next?.timeIntervalSince(start) ?? 0, expected[attempt - 1],
                           accuracy: 1, "attempt \(attempt)")
        }
        XCTAssertEqual(expected.last, ReviewOutbox.maxBackoff)
    }

    func testAnAttemptIsAllowedOnceTheBackoffHasPassed() {
        let start = date("2026-07-19 19:00")
        outbox.recordRetry("2026-07-19", code: "upstream_503", now: start)
        XCTAssertFalse(outbox.mayAttempt("2026-07-19", now: start.addingTimeInterval(3599)))
        XCTAssertTrue(outbox.mayAttempt("2026-07-19", now: start.addingTimeInterval(7201)))
    }

    // MARK: - The breaker

    /// The backoff bounds retries per week; the breaker bounds them across the
    /// four weeks a backfill examines in one pass. Without it, one dead key
    /// costs four doomed requests per wake instead of one.
    func testTheBreakerOpensAfterThreeTransportFailures() {
        for _ in 0..<ProviderBreaker.threshold {
            XCTAssertFalse(ProviderBreaker.isOpen)
            ProviderBreaker.recordFailure(.upstream(status: 503, message: nil))
        }
        XCTAssertTrue(ProviderBreaker.isOpen)
        ProviderBreaker.recordSuccess()
        XCTAssertFalse(ProviderBreaker.isOpen, "any success closes it")
    }

    /// Errors about the *request* say nothing about whether the provider is
    /// reachable. Counting them would open the breaker on a bug of ours.
    func testTheBreakerIgnoresRequestShapedFailures() {
        for _ in 0..<10 {
            ProviderBreaker.recordFailure(.belowEvidenceFloor)
            ProviderBreaker.recordFailure(.missingKey)
            ProviderBreaker.recordFailure(.malformedResponse)
        }
        XCTAssertFalse(ProviderBreaker.isOpen)
    }

    // MARK: - The dead letter queue

    func testAFailedWeekLandsInTheDeadLetterQueueWithItsReason() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        let past = date("2026-07-19 18:00")
            .addingTimeInterval(TimeInterval(WeeklyReviewCoordinator.deadlineHours * 3600) + 60)

        let produced = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: past, writer: CountingBrokenWriter(), store: tempStore(),
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertNil(produced, "no template stood in — that is the point")
        XCTAssertEqual(outbox.failed.map(\.weekEnding), ["2026-07-19"])
        XCTAssertEqual(outbox.record(for: "2026-07-19")?.lastErrorCode, "upstream_503")
        XCTAssertTrue(FailureLog.shared.records.contains { $0.code == .reviewWeekAbandoned },
                      "and it is the one code that reaches Sentry at error level")
        XCTAssertEqual(FailureCode.reviewWeekAbandoned.severity, .error)
    }

    /// A thin week is not a failure. Conflating the two would make the new error
    /// stream useless inside a week.
    func testAThinWeekIsSilentAndRaisesNoErrorLevelEvent() async throws {
        FailureLog.shared.clear()
        let ctx = try inMemoryContext()
        seed(ctx, reaches: 2, at: date("2026-07-15 21:00"))

        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(),
            store: tempStore(), defaults: defaults,
            consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertEqual(outbox.record(for: "2026-07-19")?.state, .silent)
        XCTAssertTrue(outbox.failed.isEmpty)
        XCTAssertFalse(FailureLog.shared.records.contains { $0.code.severity == .error },
                       "a correct silence must never wake anybody up")
    }

    /// The evidence floor, with the template writer entirely absent from the
    /// path. It used to be checked ONLY inside `TemplateWriter.write`, so
    /// deleting the template without hoisting it would have handed a two-reach
    /// week to a model.
    func testTheEvidenceFloorHoldsWithNoTemplateInThePath() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: 2, at: date("2026-07-15 21:00"))
        let writer = CountingStubWriter()

        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: writer, store: tempStore(),
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertEqual(writer.calls, 0, "a below-floor week never reaches a model")
    }

    /// The property that must hold no matter what else changes.
    func testNoPathProducesATemplateWrittenWeek() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        let store = tempStore()

        for (writer, now) in [
            (CountingBrokenWriter() as ReviewWriter?, date("2026-07-19 19:00")),
            (CountingBrokenWriter() as ReviewWriter?, date("2026-07-25 09:00")),
            (nil as ReviewWriter?, date("2026-07-25 09:00")),
        ] {
            let fresh = ReviewOutbox(defaults: UserDefaults(suiteName: UUID().uuidString)!)
            _ = await WeeklyReviewCoordinator.generateIfDue(
                ctx: ctx, now: now, writer: writer, store: store, defaults: defaults,
                consent: TelemetryConsent(defaults: defaults),
                outbox: fresh, runLog: runLog, announce: false)
        }
        XCTAssertFalse(store.reviews.contains { $0.writer == "template" },
                       "the floor is gone; nothing but a model may write a week")
    }

    // MARK: - Wake-source redundancy

    /// The property the whole design rests on: **any one trigger alone settles
    /// the week**. The background pre-warm is a latency optimisation, not the
    /// guarantee — Apple cannot promise a particular Sunday either.
    func testEachWakeSourceAloneSettlesTheWeek() async throws {
        for source in [ReviewRun.Source.background, .foreground, .debug] {
            let ctx = try inMemoryContext()
            seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
            let isolated = ReviewOutbox(defaults: UserDefaults(suiteName: UUID().uuidString)!)
            let store = tempStore()

            let produced = await WeeklyReviewCoordinator.generateIfDue(
                ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(), store: store,
                defaults: defaults, consent: TelemetryConsent(defaults: defaults),
                outbox: isolated, runLog: runLog, source: source, announce: false)

            XCTAssertNotNil(produced, "\(source.rawValue) alone must be sufficient")
            XCTAssertEqual(isolated.record(for: "2026-07-19")?.state, .produced)
            XCTAssertEqual(runLog.lastRun(for: "2026-07-19")?.source, source,
                           "and the receipt records which trigger did it")
        }
    }

    // MARK: - The Pro beta gate (0075)

    /// A locked device's wake is a no-op with no witnesses: no desk request,
    /// no run-log entry, no failed week. Before the gate, a non-subscriber's
    /// wake fell through to the pilot route, 404ed against a desk with
    /// `PILOT_MODE` off, and settled the week as failed — a ledger entry and a
    /// network call for a feature the user cannot see.
    func testALockedDevicesWakeCallsNothingAndRecordsNothing() async throws {
        defer { StubProtocol.reset() }
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        let store = tempStore()
        let locked = ProBeta(defaults: defaults, arguments: ["-proBetaLocked"],
                             entitled: { false })
        StubProtocol.respond(status: 500, body: "must never be asked")

        let stored = await WeeklyReviewWake.run(
            ctx: ctx, now: date("2026-07-22 09:00"), source: .foreground,
            gate: locked, session: StubProtocol.session(), store: store,
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertNil(stored)
        XCTAssertNil(StubProtocol.lastRequest, "no desk call from a locked device")
        XCTAssertNil(runLog.lastRun(for: "2026-07-19"), "no run-log entry either")
        XCTAssertNil(outbox.record(for: "2026-07-19"),
                     "the week is not settled — it is untouched, so it is owed "
                     + "the moment the gate opens")
        XCTAssertTrue(store.reviews.isEmpty)
    }

    /// An unlocked device's wake behaves exactly as before the gate existed:
    /// the desk is consulted, the generation runs, and the week's outcome is
    /// recorded — here a failure, because the stub desk is down, which is the
    /// cheapest way to prove the sequence executed without a model call.
    func testAnUnlockedDevicesWakeRunsTheWholeSequence() async throws {
        defer { StubProtocol.reset(); ProvisionedKey.clear() }
        ProvisionedKey.clear()
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        let store = tempStore()
        let unlocked = ProBeta(defaults: defaults, arguments: [], entitled: { false })
        StubProtocol.respond(status: 500, body: "desk down")

        _ = await WeeklyReviewWake.run(
            ctx: ctx, now: date("2026-07-22 09:00"), source: .foreground,
            gate: unlocked, session: StubProtocol.session(), store: store,
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertNotNil(StubProtocol.lastRequest, "the desk was consulted")
        let run = try XCTUnwrap(runLog.lastRun(for: "2026-07-19"),
                                "the attempt is on the record")
        XCTAssertEqual(run.source, .foreground)
    }

    // MARK: - The finish ping (0063)

    /// A produced week owes the desk a receipt, and owing it is the LAST thing
    /// that happens — strictly after the review is on disk and the week is
    /// latched.
    ///
    /// The ordering is the assertion. A receipt claiming a review that failed to
    /// save would be a lie told to the one ledger built to catch lies, and the
    /// delivery sweep would then read healthiest exactly when the pipeline was
    /// most broken.
    func testAProducedWeekOwesAReceiptForThatWeek() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        ReviewReceiptOutbox.clear(defaults)

        let produced = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(), store: tempStore(),
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, source: .background, announce: false)

        XCTAssertNotNil(produced)
        XCTAssertEqual(receipt(for: "2026-07-19")?.outcome, "produced")
        // The backfill settles the three older closes too, and each owes its own
        // receipt. That is the design working: a week with no reaches is
        // `silent`, and reporting it is what stops the desk reading a quiet
        // month as three lost reviews.
        XCTAssertEqual(ReviewReceiptOutbox.owed(defaults).count,
                       WeeklyReviewCoordinator.backfillCloses)
    }

    /// A thin week owes a receipt too, and it says `silent` — not `failed`.
    ///
    /// This is the distinction the whole ledger turns on. "Nothing to say" and
    /// "we lost your review" are opposite facts, and a desk that could not tell
    /// them apart would page somebody every time a quiet user had a quiet week.
    func testAThinWeekOwesASilentReceiptRatherThanAFailedOne() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: 2, at: date("2026-07-15 21:00"))     // below the floor
        ReviewReceiptOutbox.clear(defaults)

        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(), store: tempStore(),
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, source: .background, announce: false)

        XCTAssertEqual(receipt(for: "2026-07-19")?.outcome, "silent")
    }

    /// The inertness property: **reporting must never cost a review.**
    ///
    /// A week with no writer is abandoned past the deadline, and it owes a
    /// `failed` receipt carrying the reason. The receipt is *owed*, not sent —
    /// nothing here touches the network, which is what guarantees that a desk
    /// having a bad Sunday cannot turn into a user's missing review.
    func testAFailedWeekOwesAReceiptCarryingTheReasonAndCostsNothing() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        ReviewReceiptOutbox.clear(defaults)
        let store = tempStore()

        // No writer at all — the 0056 shape: nothing to write with, past the
        // deadline, so the week is abandoned rather than templated.
        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-26 09:00"), writer: nil, store: store,
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, source: .background, announce: false)

        XCTAssertEqual(outbox.record(for: "2026-07-19")?.state, .failed)
        let owed = try XCTUnwrap(receipt(for: "2026-07-19"))
        XCTAssertEqual(owed.outcome, "failed")
        XCTAssertEqual(owed.errorCode, ReviewError.missingKey.telemetryCode,
                       "the desk must learn WHY, in the same closed vocabulary Sentry gets")
    }

    /// An unsettled week owes nothing. Retries are the pipeline working, and a
    /// receipt per retry would turn the ledger into a log of our own patience.
    func testARetryingWeekOwesNoReceiptUntilItSettles() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        ReviewReceiptOutbox.clear(defaults)

        // Inside the deadline with no writer: `.retry`, not `.failed`.
        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-19 21:00"), writer: nil, store: tempStore(),
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, source: .background, announce: false)

        XCTAssertEqual(outbox.record(for: "2026-07-19")?.state, .open)
        XCTAssertNil(receipt(for: "2026-07-19"),
                     "an unsettled week must owe nothing — retries are the pipeline working")
    }

    /// The owed receipt for one week, if there is one. The backfill settles up
    /// to four closes per run, so every one of these tests has neighbours in the
    /// queue and none of them may assert on `.first`.
    private func receipt(for week: String) -> ReviewReceipt? {
        ReviewReceiptOutbox.owed(defaults).first { $0.week == week }
    }

    // MARK: - The clock

    /// The case that actually happens: a timezone change while travelling, or an
    /// NTP correction. A settled week must not come back, and `owedCloses` must
    /// not mint a week that has not closed yet.
    func testAClockMovingBackwardsDoesNotUnsettleAWeekOrInventOne() async throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        let store = tempStore()

        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(), store: store,
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)
        XCTAssertTrue(outbox.isSettled("2026-07-19"))

        // The clock jumps back three hours.
        let rewound = date("2026-07-22 06:00")
        XCTAssertTrue(outbox.isSettled("2026-07-19"), "a settled week stays settled")
        let again = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: rewound, writer: StubWriter(), store: store,
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)
        XCTAssertNil(again, "and it is not rewritten")

        // And no close in the future is ever owed.
        for close in WeeklyReviewCoordinator.owedCloses(now: rewound) {
            XCTAssertLessThanOrEqual(close, rewound, "an unclosed week is never owed")
        }
    }

    /// Five weeks away loses exactly the fifth — the bound is deliberate
    /// (coming back after a year must not mint fifty-two reviews) and it should
    /// be asserted rather than assumed.
    func testFiveWeeksAwayLosesOnlyTheFifth() async throws {
        let ctx = try inMemoryContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)
        let closes = ["2026-06-21", "2026-06-28", "2026-07-05", "2026-07-12", "2026-07-19"]
        for close in closes {
            let end = date("\(close) 18:00")
            for i in 1...14 {
                ctx.insert(Reach(target: target, at: end.addingTimeInterval(-Double(i) * 3_600),
                                 surface: Surface.appIntent.rawValue, intercepted: true))
            }
        }
        try ctx.save()
        let store = tempStore()

        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(), store: store,
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false)

        XCTAssertEqual(store.reviews.map(\.weekEnding).sorted(),
                       ["2026-06-28", "2026-07-05", "2026-07-12", "2026-07-19"])
        XCTAssertNil(store.review(for: "2026-06-21"),
                     "the fifth week is gone, and nothing claims otherwise")
    }

    // MARK: - Helpers

    private func seed(_ ctx: ModelContext, reaches: Int, at when: Date) {
        let app = Target(displayName: "Instagram", urlScheme: "instagram")
        ctx.insert(app)
        for i in 0..<reaches {
            ctx.insert(Reach(target: app, at: when.addingTimeInterval(Double(i) * 60),
                             intercepted: true))
        }
        try? ctx.save()
    }

    private func tempStore() -> ReviewStore {
        ReviewStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("robustness-\(UUID().uuidString)"))
    }

    private func inMemoryContext() throws -> ModelContext {
        let schema = Schema([Target.self, Reach.self, WebTarget.self])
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

/// Always fails, and counts how often it was asked — the shape needed to prove
/// the backoff actually suppresses requests rather than merely delaying them.
private final class CountingBrokenWriter: ReviewWriter {
    private(set) var calls = 0
    var name: String { "counting-broken" }
    var isAvailable: Bool { true }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        calls += 1
        throw ReviewError.upstream(status: 503, message: nil)
    }
}

/// Succeeds, and counts — for proving a below-floor week never reaches a model.
private final class CountingStubWriter: ReviewWriter {
    private(set) var calls = 0
    var name: String { "counting-stub" }
    var isAvailable: Bool { true }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        calls += 1
        return .deckComplete(for: digest, headline: "Counted.")
    }
}
