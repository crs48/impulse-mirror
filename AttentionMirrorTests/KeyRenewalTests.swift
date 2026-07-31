import XCTest
@testable import AttentionMirror

/// Weekly key rotation, and the overlap that makes it survivable (0056).
///
/// The bug these exist to prevent is the one 0056 opened with: before it,
/// nothing in the app ever cleared a key the provider had stopped honouring, so
/// at around day 90 the prune cron deleted it upstream, the app kept the corpse
/// in its Keychain, `hasProvisionedKey` kept reporting true, and every
/// subsequent week fell silently to the template floor. Forever. On every
/// install.
///
/// The structural fix is not "clear it on 401" alone — it is making renewal
/// something that happens **every week**, so the path is exercised constantly
/// rather than once a quarter on an install nobody is watching.
@MainActor
final class KeyRenewalTests: XCTestCase {

    override func setUp() {
        super.setUp()
        ProvisionedKey.clear()
    }

    override func tearDown() {
        ProvisionedKey.clear()
        StubProtocol.reset()
        super.tearDown()
    }

    // MARK: - The renewal window

    /// Day 6 of a ten-day key: three days of life left plus jitter, so no. The
    /// desk would refuse anyway — asking is a request that mints nothing.
    func testDayZeroToSixDoesNotAsk() {
        store(expiresIn: 10 * 86_400)
        XCTAssertFalse(ProvisionedKey.needsRenewal(now: Date()))
        XCTAssertFalse(ProvisionedKey.needsRenewal(now: Date().addingTimeInterval(6 * 86_400)),
                       "still four days of life left")
    }

    /// Day 7+, which is exactly when the desk starts permitting a re-issue.
    /// Jitter can only push this later, never earlier — a device that asked
    /// early would just collect 429s.
    func testTheWindowOpensNoEarlierThanTheDeskAllows() {
        store(expiresIn: 10 * 86_400)
        let sevenDaysIn = Date().addingTimeInterval(7 * 86_400 + ProvisionedKey.renewalJitter())
        XCTAssertTrue(ProvisionedKey.needsRenewal(now: sevenDaysIn))
        XCTAssertFalse(
            ProvisionedKey.needsRenewal(now: Date().addingTimeInterval(7 * 86_400 - 60)),
            "never before the desk's own seven-day rule")
    }

    func testNoKeyAtAllAlwaysNeedsRenewal() {
        XCTAssertTrue(ProvisionedKey.needsRenewal(now: Date()))
    }

    /// Past expiry the key is absent, even though the Keychain still holds it.
    /// This is the assertion that closes the cliff.
    func testAnExpiredKeyIsTreatedAsNoKey() {
        store(expiresIn: -3600)
        XCTAssertNotNil(ProvisionedKey.current(), "the bytes are still there…")
        XCTAssertNil(ProvisionedKey.currentIfValid(), "…but it is not a usable key")
        XCTAssertFalse(ReviewWriterResolver.hasProvisionedKey)
        XCTAssertNil(ReviewWriterResolver.current(), "and no writer is built from it")
    }

    // MARK: - The overlap

    /// The three days between renewal-eligible and dead. A renewal that fails
    /// while the key in hand still works must be swallowed: an unreachable desk
    /// on Sunday must not cost a review the current key can still write.
    func testAFailedRenewalRidesTheOverlap() async throws {
        store(expiresIn: 3 * 86_400)                    // in the window, still valid
        StubProtocol.respond(status: 503, body: "{}")

        try await ReviewWriterResolver.ensureProvisioned(session: StubProtocol.session())

        XCTAssertEqual(ProvisionedKey.current(), "sk-current",
                       "the key we can still use survives a failed renewal")
        XCTAssertNotNil(ReviewWriterResolver.current())
    }

    /// And when the overlap has run out, the same failure is fatal — which after
    /// 0056 means a failed week, not a template one.
    func testAFailedRenewalWithNothingLeftThrows() async {
        store(expiresIn: -60)
        StubProtocol.respond(status: 503, body: "{}")
        do {
            try await ReviewWriterResolver.ensureProvisioned(session: StubProtocol.session())
            XCTFail("expected a throw once there is nothing usable left")
        } catch {
            XCTAssertNil(ReviewWriterResolver.current())
        }
    }

    /// A fresh key makes provisioning a no-op with **no request at all**. Weekly
    /// rotation multiplies desk traffic by ~52 already; an ordinary wake asking
    /// anyway would multiply it by the number of wakes.
    func testAFreshKeyMakesNoRequest() async throws {
        store(expiresIn: 9 * 86_400)
        StubProtocol.respond(status: 500, body: "should never be called")

        try await ReviewWriterResolver.ensureProvisioned(session: StubProtocol.session())

        XCTAssertNil(StubProtocol.lastRequest, "an in-date key must not touch the desk")
    }

    // MARK: - Jitter

    /// Stable for a given install — it is derived from the pilot id, not stored,
    /// so it must not wander between calls or the renewal moment would drift.
    func testJitterIsStableForAnInstall() {
        XCTAssertEqual(ProvisionedKey.renewalJitter(), ProvisionedKey.renewalJitter())
    }

    /// And spread across six hours over a population. Every install in a
    /// timezone becomes eligible in the same hour of Sunday evening, and each
    /// request the desk answers is an OpenRouter mint.
    func testJitterSpreadsAPopulationAcrossSixHours() {
        // The hash is over the id, so a population of ids is the population of
        // jitters. Reproduced here rather than calling `renewalJitter`, which
        // reads the single installed id.
        func jitter(_ id: String) -> TimeInterval {
            var hash: UInt64 = 5381
            for byte in id.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
            return TimeInterval(hash % (6 * 3600))
        }
        let values = (0..<500).map { _ in jitter(UUID().uuidString) }
        XCTAssertLessThanOrEqual(values.max() ?? 0, 6 * 3600)
        XCTAssertGreaterThanOrEqual(values.min() ?? 0, 0)
        // Six buckets of an hour each; a spread this size should touch them all.
        let buckets = Set(values.map { Int($0 / 3600) })
        XCTAssertEqual(buckets.count, 6, "the spike is flattened across the whole window")
    }

    // MARK: - Invalidation

    func testInvalidateClearsEverythingButThePilotId() {
        let id = ProvisionedKey.pilotId()
        store(expiresIn: 5 * 86_400)

        ProvisionedKey.invalidate()

        XCTAssertNil(ProvisionedKey.current())
        XCTAssertNil(ProvisionedKey.currentModel())
        XCTAssertNil(ProvisionedKey.currentExpiry())
        XCTAssertEqual(ProvisionedKey.pilotId(), id,
                       "the id must survive: the desk's one-per-week rule counts against it, "
                       + "and minting a fresh one to escape a refusal is the abuse it bounds")
    }

    /// End to end: a revoked key, then a wake. The next `ensureProvisioned` must
    /// actually ask — the pre-0056 code would have skipped it, holding the
    /// corpse forever.
    func testAfterInvalidationTheNextWakeReProvisions() async throws {
        store(expiresIn: 5 * 86_400)
        ProvisionedKey.invalidate()

        let expiry = Date().addingTimeInterval(10 * 86_400)
        StubProtocol.respond(status: 200, body: """
        {"key":"sk-fresh","model":"m","models":["m"],
         "expiresAt":"\(ISO8601DateFormatter().string(from: expiry))"}
        """)
        try await ReviewWriterResolver.ensureProvisioned(session: StubProtocol.session())

        XCTAssertNotNil(StubProtocol.lastRequest, "the desk was asked")
        XCTAssertEqual(ProvisionedKey.current(), "sk-fresh")
        XCTAssertNotNil(ReviewWriterResolver.current())
    }

    /// Concurrent callers ask the desk **once**.
    ///
    /// Found by `scripts/verify-weekly-review.sh` on its first run: a clean
    /// install minted two keys. The wake sources race by design, `obtainPilot`
    /// suspends at the network call, and the desk has no lock — so both requests
    /// found no prior row and both minted. The device keeps one; the other is an
    /// orphan burning against the daily cap, on every install, once weekly
    /// rotation makes provisioning a routine event rather than a one-off.
    func testConcurrentCallersAskTheDeskExactlyOnce() async throws {
        let expiry = Date().addingTimeInterval(10 * 86_400)
        StubProtocol.respond(status: 200, body: """
        {"key":"sk-once","model":"m","models":["m"],
         "expiresAt":"\(ISO8601DateFormatter().string(from: expiry))"}
        """)
        StubProtocol.countRequests = true

        let session = StubProtocol.session()
        async let a = ProvisionedKey.obtainPilot(session: session)
        async let b = ProvisionedKey.obtainPilot(session: session)
        async let c = ProvisionedKey.obtainPilot(session: session)
        let grants = try await [a, b, c]

        XCTAssertEqual(StubProtocol.requestCount, 1,
                       "three racing wake sources must mint one key, not three")
        XCTAssertEqual(Set(grants.map(\.key)), ["sk-once"])
    }

    private func store(expiresIn seconds: TimeInterval) {
        ProvisionedKey.store(.init(key: "sk-current", model: "m", models: ["m"],
                                   expiresAt: Date().addingTimeInterval(seconds)))
    }
}
