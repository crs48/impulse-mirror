import XCTest
@testable import ImpulseMirror

/// The robustness machinery that outlives the weekly review (0056 → 0080
/// swap): the outbox's backoff arithmetic and the provider breaker.
///
/// Both are live in the study path — `StudyReviewFlow` counts its desk call
/// against `ProviderBreaker` and refuses to call while it is open — and the
/// outbox ledger still bounds itself and answers the dormant Diagnostics
/// status sentence. What this file no longer covers, because the machinery it
/// drove is deleted: the weekly `generateIfDue` loop (its backoff-consults,
/// wake-source redundancy, dead-letter settlement, clock edges, and receipt
/// owing). The study-path equivalents — one call per wake, retry-on-transport,
/// receipts, the locked gate — are pinned end to end in `StudyWakeTests`, and
/// "no wake generates a weekly review" is pinned there too.
@MainActor
final class PipelineRobustnessTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!
    private var outbox: ReviewOutbox!

    override func setUp() {
        super.setUp()
        suiteName = "pipeline.robustness.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        outbox = ReviewOutbox(defaults: defaults)
        ProviderBreaker.reset()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        ProviderBreaker.reset()
        super.tearDown()
    }

    // MARK: - Backoff

    /// Backoff grows and then stops growing. The ceiling mattered against the
    /// weekly deadline and still bounds how long a "Try again" tap can be
    /// deferred by stale ledger state.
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

    /// The breaker bounds doomed requests across everything a wake examines.
    /// The study path consults it before its one desk call, so a desk outage
    /// costs a bounded burst rather than a call per wake source.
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

    // MARK: - Helpers

    private func date(_ s: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.timeZone = .current
        return df.date(from: s)!
    }
}
