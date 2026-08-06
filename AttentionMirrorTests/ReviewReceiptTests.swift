import XCTest
@testable import AttentionMirror

/// The finish ping (0063).
///
/// Two properties matter here and they pull in opposite directions. The receipt
/// must be **durable** — a week that settled while the desk was down still has
/// to be reported, or the desk's sweep reads our transport failure as the
/// user's lost review. And it must be **inert** — nothing about reporting may
/// delay, block, or fail a generation, because the user asked for a weekly
/// review and not for our telemetry.
@MainActor
final class ReviewReceiptTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        // A suite of its own: these tests write the owed queue, and standard
        // defaults are shared with every other test in the bundle.
        defaults = UserDefaults(suiteName: "receipt-tests")!
        defaults.removePersistentDomain(forName: "receipt-tests")
        StubProtocol.reset()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: "receipt-tests")
        StubProtocol.reset()
        super.tearDown()
    }

    private let pilot = ReceiptCredential.pilot(id: "11111111-2222-3333-4444-555555555555")

    // MARK: - The closed shape

    /// The key-set pin (0063), in the tradition of
    /// `TelemetryTests.testPilotIdNeverReachesAContribution`.
    ///
    /// The receipt's whole defensibility is that it cannot carry content. That
    /// is a claim about a *key set*, not about today's callers, so it is pinned
    /// here rather than asserted in a comment: the next field somebody wants to
    /// add — the wake source, the latency, the model that wrote it — is a good
    /// idea in isolation and turns an availability signal into a usage trace.
    /// Adding one should require editing this test, the zod schema, the CHECK
    /// constraint, and the privacy copy, in that order.
    func testTheWireBodyHasNoRoomForContent() throws {
        let receipt = ReviewReceipt(week: "2026-08-09", outcome: "failed",
                                    errorCode: "upstream_429")
        let data = try JSONEncoder().encode(
            ReviewReceiptOutbox.wireBody(receipt, pilot))
        let object = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(Set(object.keys), ["week", "outcome", "errorCode", "pilotId"])
    }

    /// The paid credential is the JWS the key route already takes, and no pilot
    /// id rides along with it — exactly one credential per receipt, which is
    /// what the desk's schema refines on.
    func testAnEntitledReceiptCarriesTheProofAndNoPilotId() throws {
        let receipt = ReviewReceipt(week: "2026-08-09", outcome: "produced",
                                    errorCode: nil)
        let data = try JSONEncoder().encode(
            ReviewReceiptOutbox.wireBody(receipt, .entitled(jws: "eyJ-proof")))
        let object = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: data) as? [String: Any])

        // `errorCode` is nil and therefore absent — Swift omits nil optionals,
        // and the desk's schema has it nullish for exactly this reason.
        XCTAssertEqual(Set(object.keys), ["week", "outcome", "jws"])
        XCTAssertEqual(object["jws"] as? String, "eyJ-proof")
    }

    /// `.retry` is not a delivery outcome. An unsettled week is the pipeline
    /// still working, and a receipt for one would make "did this week land"
    /// unanswerable from the desk's table.
    func testAnUnsettledWeekOwesNothing() {
        ReviewReceiptOutbox.owe(week: "2026-08-09", outcome: .retry, defaults: defaults)
        XCTAssertTrue(ReviewReceiptOutbox.owed(defaults).isEmpty)
    }

    // MARK: - Owed until acknowledged

    /// 202 is the acknowledgement, and only 202 clears the debt.
    func testAnAcknowledgedReceiptIsDropped() async {
        ReviewReceiptOutbox.owe(week: "2026-08-09", outcome: .produced, defaults: defaults)
        StubProtocol.respond(status: 202, body: #"{"ok":true}"#)

        await ReviewReceiptOutbox.flushOwed(credential: { self.pilot },
                                            defaults: defaults,
                                            session: StubProtocol.session())

        XCTAssertTrue(ReviewReceiptOutbox.owed(defaults).isEmpty)
        XCTAssertEqual(StubProtocol.lastRequest?.url?.path, "/v1/receipt")
    }

    /// The durability property. A desk that is down must not cost us the fact
    /// that a week settled — otherwise our own outage arrives at the sweep
    /// disguised as the user's missing review, which is the exact confusion
    /// this ledger exists to remove.
    func testATransportFailureLeavesTheReceiptOwed() async {
        ReviewReceiptOutbox.owe(week: "2026-08-09", outcome: .produced, defaults: defaults)
        StubProtocol.respond(status: 503, body: #"{"error":"unavailable"}"#)

        await ReviewReceiptOutbox.flushOwed(credential: { self.pilot },
                                            defaults: defaults,
                                            session: StubProtocol.session())

        XCTAssertEqual(ReviewReceiptOutbox.owed(defaults).map(\.week), ["2026-08-09"])

        // ...and the next wake settles it, which is the half that makes the
        // first half worth having.
        StubProtocol.respond(status: 202, body: #"{"ok":true}"#)
        await ReviewReceiptOutbox.flushOwed(credential: { self.pilot },
                                            defaults: defaults,
                                            session: StubProtocol.session())
        XCTAssertTrue(ReviewReceiptOutbox.owed(defaults).isEmpty)
    }

    /// A refusal is not a transport failure. The desk has judged this receipt on
    /// its merits, and re-sending it every wake for a month would be a retry
    /// loop with no exit.
    func testARefusedReceiptIsDroppedRatherThanRetriedForever() async {
        ReviewReceiptOutbox.owe(week: "2026-08-09", outcome: .produced, defaults: defaults)
        StubProtocol.respond(status: 403, body: #"{"error":"unknown_subscription"}"#)

        await ReviewReceiptOutbox.flushOwed(credential: { self.pilot },
                                            defaults: defaults,
                                            session: StubProtocol.session())

        XCTAssertTrue(ReviewReceiptOutbox.owed(defaults).isEmpty)
    }

    /// 429 is the desk having a moment, not a judgement — kept, unlike a 403.
    func testARateLimitedReceiptStaysOwed() async {
        ReviewReceiptOutbox.owe(week: "2026-08-09", outcome: .produced, defaults: defaults)
        StubProtocol.respond(status: 429, body: #"{"error":"rate_limited"}"#)

        await ReviewReceiptOutbox.flushOwed(credential: { self.pilot },
                                            defaults: defaults,
                                            session: StubProtocol.session())

        XCTAssertEqual(ReviewReceiptOutbox.owed(defaults).count, 1)
    }

    /// One row per week, always. A week that settles `failed` and is then
    /// retried into `produced` must send the current answer — the desk's
    /// primary key is `(id, week)`, so sending both would leave the ledger's
    /// truth up to arrival order.
    func testAWeekThatSettlesTwiceOwesOneCurrentReceipt() {
        ReviewReceiptOutbox.owe(week: "2026-08-09", outcome: .failed,
                                errorCode: "upstream_500", defaults: defaults)
        ReviewReceiptOutbox.owe(week: "2026-08-09", outcome: .produced, defaults: defaults)

        let owed = ReviewReceiptOutbox.owed(defaults)
        XCTAssertEqual(owed.count, 1)
        XCTAssertEqual(owed.first?.outcome, "produced")
        XCTAssertNil(owed.first?.errorCode)
    }

    /// A backfill settles four weeks; all four are owed and all four go.
    func testABackfillReportsEveryWeekItSettled() async {
        for week in ["2026-07-19", "2026-07-26", "2026-08-02", "2026-08-09"] {
            ReviewReceiptOutbox.owe(week: week, outcome: .produced, defaults: defaults)
        }
        StubProtocol.respond(status: 202, body: #"{"ok":true}"#)
        StubProtocol.countRequests = true

        await ReviewReceiptOutbox.flushOwed(credential: { self.pilot },
                                            defaults: defaults,
                                            session: StubProtocol.session())

        XCTAssertEqual(StubProtocol.requestCount, 4)
        XCTAssertTrue(ReviewReceiptOutbox.owed(defaults).isEmpty)
    }

    /// The queue is bounded. A device that cannot reach the desk for months has
    /// a bigger problem than its backlog, and an unbounded list in UserDefaults
    /// is a slow leak nobody would ever notice.
    func testTheOwedQueueIsBounded() {
        for day in 1...20 {
            ReviewReceiptOutbox.owe(week: String(format: "2026-08-%02d", day),
                                    outcome: .produced, defaults: defaults)
        }
        let owed = ReviewReceiptOutbox.owed(defaults)
        XCTAssertEqual(owed.count, ReviewReceiptOutbox.limit)
        // The newest survive: a stale week nobody can act on is the right thing
        // to drop first.
        XCTAssertEqual(owed.last?.week, "2026-08-20")
    }

    /// No credential, no request — and crucially, nothing dropped. An install
    /// between a lapsed subscription and a renewal still owes these receipts.
    func testWithoutACredentialNothingIsSentAndNothingIsLost() async {
        ReviewReceiptOutbox.owe(week: "2026-08-09", outcome: .produced, defaults: defaults)
        StubProtocol.respond(status: 202, body: #"{"ok":true}"#)
        StubProtocol.countRequests = true

        await ReviewReceiptOutbox.flushOwed(credential: { nil },
                                            defaults: defaults,
                                            session: StubProtocol.session())

        XCTAssertEqual(StubProtocol.requestCount, 0)
        XCTAssertEqual(ReviewReceiptOutbox.owed(defaults).count, 1)
    }
}
