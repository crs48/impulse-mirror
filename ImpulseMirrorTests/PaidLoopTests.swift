import XCTest
import StoreKitTest
import UserNotifications
@testable import ImpulseMirror

/// The **purchase** half of the paid loop (0061): a real StoreKit 2 transaction,
/// its real `jwsRepresentation`, and what the shipping code does with it.
///
/// ## Read this before wondering why it is not in CI
///
/// The loop is verified in two places, and the seam between them is not a
/// preference — it is the one line the tooling actually draws:
///
/// | | Purchase | Everything after it | Runs in CI |
/// | --- | --- | --- | --- |
/// | `scripts/verify-paid-loop.sh` | a harness-minted LocalTesting proof | real desk, real ledger | **yes** |
/// | this suite | **real StoreKit** | real desk | no — Xcode only |
///
/// A StoreKit purchase needs a local store, and a local store reaches the
/// simulator only through machinery Xcode itself runs. Measured, not assumed:
/// with `Products.storekit` referenced from both the scheme's launch action and
/// the test plan, `Product.products(for:)` resolves nothing under
/// `xcodebuild test` from the command line. `SKTestSession` does not rescue it —
/// it constructs happily and the catalog stays empty. So the headless harness
/// supplies the proof instead of buying it, and this suite covers the step it
/// cannot.
///
/// ## Running it
///
/// 1. `scripts/verify-paid-loop.sh` in one terminal, or stand up the desk and
///    fake provider by hand (`scripts/lib/harness.sh` has both).
/// 2. In Xcode, edit the ImpulseMirror scheme → Test → Arguments →
///    Environment Variables, and set `AM_PAID_LOOP=1`,
///    `AM_DESK_BASE_URL=http://localhost:4544`,
///    `AM_OPENROUTER_BASE_URL=http://localhost:4545/api/v1`.
/// 3. Cmd+U.
///
/// Skipped without `AM_PAID_LOOP`, so a fresh clone never tries to buy anything
/// and PR CI never needs Postgres to run the unit suite.
///
/// ## What is real here
///
/// Everything except the signature. The StoreKit API is real, the JWS is
/// real, and `/v1/key` runs the real product-id and expiry checks against a
/// real Postgres ledger. (The generation legs this suite used to drive
/// retired with the weekly review — 0080 swap; see pass 1's note.)
@MainActor
final class PaidLoopTests: XCTestCase {
    private var session: SKTestSession!

    private var isPaidLoop: Bool {
        ProcessInfo.processInfo.environment["AM_PAID_LOOP"] == "1"
    }

    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(isPaidLoop, "set AM_PAID_LOOP=1 — see scripts/verify-paid-loop.sh")
        session = try SKTestSession(configurationFileNamed: "Products")
        session.disableDialogs = true
        session.clearTransactions()
        // A month every thirty seconds, so a multi-period test costs a coffee's
        // worth of wall clock rather than a week's.
        session.timeRate = .monthlyRenewalEveryThirtySeconds
        ProvisionedKey.clear()
        ProviderBreaker.reset()
    }

    override func tearDown() async throws {
        session?.clearTransactions()
        ProvisionedKey.clear()
        try await super.tearDown()
    }

    // MARK: - Pass 1 — buy, key, receipt

    /// The 0080 swap cut this pass down: it used to drive a real weekly
    /// generation and assert the announcement, and nothing generates weekly
    /// reviews any more (the study path's generation is `StudyWakeTests`'
    /// subject, against a stubbed desk; `verify-paid-loop.sh`'s generation
    /// legs are retired with it). What still needs THIS harness — a real
    /// StoreKit purchase against a real desk — is the credential chain:
    /// purchase → JWS → key grant → receipt accepted.
    func testAPurchaseProducesAKeyAndTheDeskAcceptsItsReceipt() async throws {
        _ = try await session.buyProduct(identifier: Entitlement.monthlyProductId)

        // 1 — the entitlement is real, and its JWS is what the desk verifies.
        let proof = await Entitlement.currentJWS()
        let jws = try XCTUnwrap(proof, "a completed purchase produced no entitlement")

        // 2 — the REAL /v1/key path: real product-id check, real ledger write,
        // real audit row. The shell script asserts the last two in SQL.
        let grant = try await ProvisionedKey.obtainEntitled(jws: jws)
        XCTAssertEqual(try XCTUnwrap(grant.expiresAt).timeIntervalSinceNow / 86_400,
                       10, accuracy: 1,
                       "the paid path is not setting a ten-day key expiry — "
                       + "before 0061 it minted immortal keys")
        XCTAssertFalse(grant.modelList.isEmpty, "the grant carries no models to fall back through")

        // 3 — the finish ping, on the PAID credential (0063).
        //
        // Asserted through `send` rather than `flushOwed`, because an empty
        // queue afterwards would prove nothing: `flushOwed` drops a refused
        // receipt as deliberately as a delivered one, so a 403 and a 202 leave
        // identical state. `send` returns which it was.
        ReviewReceiptOutbox.owe(week: "2026-08-23", outcome: .produced)
        let owed = try XCTUnwrap(ReviewReceiptOutbox.owed().first)
        let sent = await ReviewReceiptOutbox.send(owed, as: .entitled(jws: jws))
        XCTAssertEqual(sent, .delivered,
                       "the desk refused a receipt from a paying, entitled install")
        ReviewReceiptOutbox.clear()
    }

    // MARK: - Pass 2 — the lapse

    func testALapsedSubscriptionGetsNoKeyAndNoWriter() async throws {
        _ = try await session.buyProduct(identifier: Entitlement.monthlyProductId)
        try session.expireSubscription(productIdentifier: Entitlement.monthlyProductId)
        ProvisionedKey.clear()

        // An expired-but-present transaction must be refused by the DESK, not
        // only by the client. That is the gate that will protect revenue, and a
        // client-side check is a check that can be argued with.
        if let jws = await Entitlement.currentJWS() {
            do {
                _ = try await ProvisionedKey.obtainEntitled(jws: jws)
                XCTFail("the desk minted a key for a lapsed subscription")
            } catch ReviewError.missingKey {
                // 403 — correct.
            }
        }
        XCTAssertNil(ReviewWriterResolver.current(),
                     "a lapsed install must resolve to no writer, not to a floor")
    }

    // MARK: - Pass 0 — the local store resolves the product

    /// Cheap, and the first thing to look at when a purchase fails: does the
    /// store the harness stood up actually contain the products the app asks
    /// for? A drift between `Products.storekit`'s `productID`s and
    /// `Entitlement.productIds` shows up here as a short list, rather than
    /// three paragraphs downstream as an opaque StoreKit error.
    func testTheLocalStoreResolvesTheProducts() async throws {
        // Where the file actually is, before asking what is in it. A missing
        // resource and a misparsed one look identical from `Product.products`.
        let url = Bundle(for: Self.self).url(forResource: "Products", withExtension: "storekit")
        XCTAssertNotNil(url, "Products.storekit is not in the test bundle")
        if let url {
            let raw = try String(contentsOf: url, encoding: .utf8)
            for id in Entitlement.productIds {
                XCTAssertTrue(raw.contains(id),
                              "the bundled configuration does not name \(id)")
            }
        }
        let products = try await Entitlement.products()
        XCTAssertEqual(Set(products.map(\.id)), Entitlement.productIds,
                       "the local store does not carry exactly the products the "
                       + "app sells — check ImpulseMirror/Testing/Products.storekit")
        // Cheapest first is the paywall's display order: monthly, then yearly.
        XCTAssertEqual(products.map(\.id),
                       [Entitlement.monthlyProductId, Entitlement.yearlyProductId])
        XCTAssertTrue(products.allSatisfy { $0.type == .autoRenewable })
        // One group is what lets a subscriber SWITCH durations (a crossgrade)
        // rather than stack two subscriptions.
        XCTAssertEqual(Set(products.compactMap { $0.subscription?.subscriptionGroupID }).count, 1,
                       "monthly and yearly must share one subscription group")
    }

    // MARK: - Pass 3 — never subscribed

    func testWithNoPurchaseThereIsNoProofAndNoWriter() async throws {
        // `clearTransactions` in setUp already put us here; stating it as its
        // own test is what makes the *absence* an assertion rather than a
        // precondition nobody checks.
        let jws = await Entitlement.currentJWS()
        XCTAssertNil(jws, "an install that never purchased produced an entitlement")
        XCTAssertNil(ReviewWriterResolver.current())
    }

    // MARK: - Pass 4 — the provider revokes the key

    func testARevokedKeyIsDiscardedAndReProvisionedFromAFreshProof() async throws {
        _ = try await session.buyProduct(identifier: Entitlement.monthlyProductId)
        let proof = await Entitlement.currentJWS()
        let jws = try XCTUnwrap(proof)
        _ = try await ProvisionedKey.obtainEntitled(jws: jws)
        XCTAssertNotNil(ProvisionedKey.currentIfValid())

        // The fake provider's control plane, exactly as the pilot harness drives
        // it. A revoked key 401s, which is what should send the app down its
        // invalidate-and-re-provision path.
        try await control("revoke")
        let writer = try XCTUnwrap(ReviewWriterResolver.current())
        let digest = try DigestFixtures.load("freeform-week")
        do {
            _ = try await writer.write(digest)
            XCTFail("a revoked key still wrote a review")
        } catch {
            // The coordinator does this on a 401/403; doing it here keeps the
            // assertion about ProvisionedKey rather than about the coordinator,
            // which pass 1 already covers.
            ProvisionedKey.invalidate()
        }
        XCTAssertNil(ProvisionedKey.current(), "a revoked key stayed in the Keychain")

        // ...and a fresh proof re-provisions. The desk's weekly rule refuses a
        // second mint inside seven days, so this asserts the refusal is read as
        // "no key is coming", not as a fault.
        let reProof = await Entitlement.currentJWS()
        let second = try XCTUnwrap(reProof)
        do {
            _ = try await ProvisionedKey.obtainEntitled(jws: second)
        } catch ReviewError.missingKey {
            // The weekly rule, working. Also a correct outcome here.
        }
    }

    /// Drive the fake provider's control plane. Only reachable on localhost and
    /// only when the harness pointed us at it.
    private func control(_ path: String) async throws {
        let base = try XCTUnwrap(ProcessInfo.processInfo.environment["AM_OPENROUTER_BASE_URL"],
                                 "the harness did not point the app at a fake provider")
        // …/api/v1 → …/__control/<path>
        let root = try XCTUnwrap(URL(string: base)?.deletingLastPathComponent()
            .deletingLastPathComponent())
        var req = URLRequest(url: root.appendingPathComponent("__control/\(path)"))
        req.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: req)
    }
}
