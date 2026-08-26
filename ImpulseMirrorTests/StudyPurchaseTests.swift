import XCTest
import StoreKitTest
import SwiftData
@testable import ImpulseMirror

/// The week-study purchase (WP4): tier selection, the desk protocol at
/// `/v1/study/provision`, and the ordering property the whole design hangs on
/// — provision BEFORE finish, so a crash between purchase and provision
/// self-heals through unfinished-transaction redelivery (0079 finding 1).
///
/// The ordering tests drive `StudyPurchase.settle` with plain closures — the
/// ProvisionedKey test style — because the property is about sequence, not
/// StoreKit. The desk-protocol tests reuse `StubProtocol`, the same seam
/// `DeskContractTests` proved. The one test that buys a real StoreKit
/// consumable is gated behind `AM_PAID_LOOP=1` because a local store resolves
/// products only under machinery Xcode itself runs — measured (by the deleted
/// PaidLoopTests, whose subscription passes died with the subscription):
/// with `Products.storekit` referenced from both the scheme's launch action
/// and the test plan, `Product.products(for:)` resolves nothing under
/// headless `xcodebuild test`, and `SKTestSession` constructs happily while
/// the catalog stays empty. Run it from Xcode with `AM_PAID_LOOP=1` in the
/// scheme's test environment. The configuration-file assertions below run
/// everywhere.
@MainActor
final class StudyPurchaseTests: XCTestCase {

    private var defaults: UserDefaults!
    private static let suite = "StudyPurchaseTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: Self.suite)
        defaults.removePersistentDomain(forName: Self.suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: Self.suite)
        StubProtocol.reset()
        super.tearDown()
    }

    // MARK: - Tier selection (0082 finding 4)

    func testTheFirstTierIsOfferedOnlyBeforeAnyProvisionedStudy() {
        let fresh = HistorySpy(hasEverProvisionedStudy: false)
        XCTAssertEqual(StudyPurchase.tier(history: fresh), .first)

        let returning = HistorySpy(hasEverProvisionedStudy: true)
        XCTAssertEqual(StudyPurchase.tier(history: returning), .repeat)
    }

    func testEachTierSellsItsOwnProduct() {
        XCTAssertEqual(StudyPurchase.productId(for: .first),
                       "com.impulsemirror.app.study.first")
        XCTAssertEqual(StudyPurchase.productId(for: .repeat),
                       "com.impulsemirror.app.study.repeat")
        XCTAssertEqual(StudyPurchase.productIds.count, 2)
    }

    /// The shipping history since WP5 (the Wave 1 retro's swap): tier
    /// selection reads `StudyStore` — a `Study` row minted by a purchase is
    /// the durable record, and the deleted `PersistedStudyCount` UserDefaults
    /// latch is gone. A row WITHOUT a `purchaseTxnId` (the D4 demo study,
    /// test seeds) deliberately does not flip the tier: nothing was sold.
    func testTheStudyStoreBackedHistoryFlipsTheTierOnAPurchasedRow() throws {
        StudyCreditVault.clear()
        defer { StudyCreditVault.clear() }
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let ctx = ModelContext(container)
        let store = StudyStore(context: ctx)

        XCTAssertFalse(store.hasEverProvisionedStudy)
        XCTAssertEqual(StudyPurchase.tier(history: store), .first)

        // A demo-shaped row: no transaction. Still first-tier pricing.
        let demo = Study(packId: "instagram", state: .reportReady)
        ctx.insert(demo)
        try ctx.save()
        XCTAssertEqual(StudyPurchase.tier(history: store), .first,
                       "a row nobody paid for must not misprice the first real study")

        let target = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(target)
        try store.start(target: target, packId: "instagram",
                        purchaseTxnId: "txn-1")

        XCTAssertTrue(store.hasEverProvisionedStudy)
        XCTAssertEqual(StudyPurchase.tier(history: store), .repeat)
        // A second reader over the same context sees the same answer — the
        // row is persisted state, not instance state.
        XCTAssertTrue(StudyStore(context: ctx).hasEverProvisionedStudy)
    }

    /// The crash window the vault covers: paid and settled, killed before the
    /// funnel minted the row. The vaulted credit — written between provision
    /// and finish() — keeps the tier honest until the row exists.
    func testAVaultedCreditAloneFlipsTheTier() throws {
        StudyCreditVault.clear()
        defer { StudyCreditVault.clear() }
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let store = StudyStore(context: ModelContext(container))

        XCTAssertEqual(StudyPurchase.tier(history: store), .first)
        StudyCreditVault.store(.init(credit: "c-1", tier: .first,
                                     transactionId: "txn-9"))
        XCTAssertEqual(StudyPurchase.tier(history: store), .repeat)
    }

    // MARK: - Provision before finish (the ordering seam)

    func testProvisionRunsBeforeRecordBeforeFinish() async throws {
        var order: [String] = []
        let credit = StudyPurchase.Credit(credit: "c-1", tier: .first,
                                          transactionId: "txn-1")

        let settled = try await StudyPurchase.settle(
            jws: "eyJ-proof",
            provision: { jws in
                XCTAssertEqual(jws, "eyJ-proof")
                order.append("provision")
                return credit
            },
            recordProvisioned: { _ in order.append("record") },
            finish: { order.append("finish") })

        XCTAssertEqual(order, ["provision", "record", "finish"],
                       "the crash-healing order is provision → record → finish")
        XCTAssertEqual(settled, credit)
    }

    /// The half that pays for the ordering: when the desk cannot be reached,
    /// the transaction must NOT finish — an unfinished transaction re-delivers
    /// on the next launch and the settle retries against an idempotent desk.
    /// Finishing here would be a paid purchase nobody remembers.
    func testAFailedProvisionNeverFinishesAndNeverRecords() async {
        var finished = false
        var recorded = false

        do {
            _ = try await StudyPurchase.settle(
                jws: "eyJ-proof",
                provision: { _ in throw ReviewError.upstream(status: 503, message: "study desk") },
                recordProvisioned: { _ in recorded = true },
                finish: { finished = true })
            XCTFail("a failed provision must throw")
        } catch ReviewError.upstream(let status, _) {
            XCTAssertEqual(status, 503)
        } catch {
            XCTFail("got \(error)")
        }

        XCTAssertFalse(finished,
                       "the transaction was finished with no provision — the redelivery self-heal is destroyed")
        XCTAssertFalse(recorded, "no study was provisioned, so none may be recorded")
    }

    /// The listener-side guarantee: `StudyPurchase.startListening` finishes
    /// every verified transaction EXCEPT study products, which would otherwise
    /// consume the redelivery `resumeUnfinished` depends on. The exclusion is
    /// keyed on the product-id set, pinned here — these two ids ARE the app's
    /// whole catalog since WP10 deleted the subscription, so anything else the
    /// listener sees is a stray it may safely finish.
    func testTheListenerExclusionCoversExactlyTheStudyProducts() {
        XCTAssertEqual(StudyPurchase.productIds,
                       ["com.impulsemirror.app.study.first",
                        "com.impulsemirror.app.study.repeat"])
    }

    // MARK: - The desk protocol (StubProtocol, the DeskContractTests seam)

    func testProvisionPostsTheJWSToTheStudyRoute() async throws {
        StubProtocol.respond(status: 200, body:
            #"{"credit":"c-opaque","tier":"first","transactionId":"txn-9"}"#)

        let credit = try await StudyPurchase.provision(jws: "eyJ-proof",
                                                       session: StubProtocol.session())

        XCTAssertEqual(credit, StudyPurchase.Credit(credit: "c-opaque", tier: .first,
                                                    transactionId: "txn-9"))
        let request = try XCTUnwrap(StubProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/v1/study/provision")
        let body = try XCTUnwrap(StubProtocol.lastBody)
        XCTAssertEqual(String(data: body, encoding: .utf8), #"{"jws":"eyJ-proof"}"#)
    }

    func testARepeatTierGrantDecodes() async throws {
        StubProtocol.respond(status: 200, body:
            #"{"credit":"c-2","tier":"repeat","transactionId":"txn-10"}"#)
        let credit = try await StudyPurchase.provision(jws: "eyJ",
                                                       session: StubProtocol.session())
        XCTAssertEqual(credit.tier, .repeat)
    }

    /// 403 — the desk refused the proof (garbage, someone else's app, or a
    /// subscription product at the study door). `.missingKey` rather than an
    /// upstream error: no study is coming from this proof, which is a
    /// situation, not a breakage — the same vocabulary as the key routes.
    func testADeskRefusalReadsAsMissingKey() async {
        StubProtocol.respond(status: 403, body: #"{"error":"not_entitled"}"#)
        do {
            _ = try await StudyPurchase.provision(jws: "eyJ-bad",
                                                  session: StubProtocol.session())
            XCTFail("expected a throw")
        } catch ReviewError.missingKey {
            // the assertion
        } catch {
            XCTFail("got \(error) — a refusal was mistaken for a transport failure")
        }
    }

    func testAnUpstreamFailureSurfacesItsStatus() async {
        StubProtocol.respond(status: 503, body: #"{"error":"upstream_unavailable"}"#)
        do {
            _ = try await StudyPurchase.provision(jws: "eyJ",
                                                  session: StubProtocol.session())
            XCTFail("expected a throw")
        } catch ReviewError.upstream(let status, _) {
            XCTAssertEqual(status, 503)
        } catch {
            XCTFail("got \(error)")
        }
    }

    /// A 200 whose body cannot be decoded throws rather than fabricating a
    /// credit — the settle then leaves the transaction unfinished, which is
    /// the correct posture toward a desk speaking a shape we do not know.
    func testAMalformedGrantThrows() async {
        StubProtocol.respond(status: 200, body: #"{"kredit":"oops"}"#)
        do {
            _ = try await StudyPurchase.provision(jws: "eyJ",
                                                  session: StubProtocol.session())
            XCTFail("expected a decoding throw")
        } catch is DecodingError {
            // the assertion
        } catch {
            XCTFail("got \(error)")
        }
    }

    // MARK: - The local store configuration

    /// The cheap drift check, PaidLoopTests pass-0 style: the bundled
    /// configuration must name both study consumables, so a purchase failure
    /// shows up here as a missing string rather than downstream as an opaque
    /// StoreKit error. Runs headless — it reads the FILE, not the store.
    func testTheLocalStoreConfigurationNamesBothStudyConsumables() throws {
        let url = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: "Products", withExtension: "storekit"),
            "Products.storekit is not in the test bundle")
        let raw = try String(contentsOf: url, encoding: .utf8)
        for id in StudyPurchase.productIds {
            XCTAssertTrue(raw.contains(id),
                          "the bundled configuration does not name \(id)")
        }
        XCTAssertTrue(raw.contains(#""type" : "Consumable""#),
                      "the study products must be consumables (0079's product-type decision)")
        // WP10's ratchet: the subscription is deleted, and the local store
        // must not quietly resurrect it — a RecurringSubscription here would
        // mean a paywallless product the app can neither sell nor manage.
        XCTAssertFalse(raw.contains("RecurringSubscription"),
                       "a subscription product crept back into Products.storekit")
        XCTAssertFalse(raw.contains("com.impulsemirror.app.pro."),
                       "a retired subscription product id crept back into Products.storekit")
    }

    // MARK: - A real StoreKit purchase (Xcode / harness only)

    /// The one test that buys: a REAL consumable purchase whose JWS settles
    /// through the ordering seam against a stubbed desk. Gated because the
    /// local store resolves nothing under headless `xcodebuild test` (see the
    /// suite header), so this runs under `AM_PAID_LOOP=1` from Xcode.
    func testAConsumablePurchaseSettlesProvisionFirst() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["AM_PAID_LOOP"] == "1",
            "set AM_PAID_LOOP=1 in the scheme's test environment (Xcode only)")

        let session = try SKTestSession(configurationFileNamed: "Products")
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }

        _ = try await session.buyProduct(identifier: StudyPurchase.firstProductId)

        var order: [String] = []
        var settledJWS: String?
        for await result in Transaction.unfinished {
            guard case .verified(let txn) = result,
                  StudyPurchase.productIds.contains(txn.productID) else { continue }
            _ = try await StudyPurchase.settle(
                jws: result.jwsRepresentation,
                provision: { jws in
                    settledJWS = jws
                    order.append("provision")
                    return .init(credit: "c-live", tier: .first, transactionId: nil)
                },
                recordProvisioned: { _ in order.append("record") },
                finish: {
                    order.append("finish")
                    await txn.finish()
                })
            break
        }

        XCTAssertEqual(order, ["provision", "record", "finish"])
        XCTAssertFalse(try XCTUnwrap(settledJWS).isEmpty,
                       "a real purchase must present a real JWS to the desk")
    }
}

/// A history the tests can pin, so tier selection is a value question.
@MainActor
private final class HistorySpy: StudyPurchaseHistory {
    var hasEverProvisionedStudy: Bool
    private(set) var recorded = 0

    init(hasEverProvisionedStudy: Bool) {
        self.hasEverProvisionedStudy = hasEverProvisionedStudy
    }

    func recordProvisionedStudy() {
        recorded += 1
        hasEverProvisionedStudy = true
    }
}
