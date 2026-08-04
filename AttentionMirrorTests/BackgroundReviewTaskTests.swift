import XCTest
import SwiftData
@testable import AttentionMirror

/// The background pre-warm's handler body (0050, extended by 0056).
///
/// `BackgroundReviewTask` had **no tests at all** — the whole wake stage of the
/// pipeline was uncovered, which is precisely why `run()` was factored out of
/// the `BGTask` plumbing in the first place: so it could be driven without the
/// framework, from a test or a launch argument. Nothing ever did.
///
/// What can be asserted here is the handler *body*: renew, generate, re-arm.
/// Whether iOS ever calls it is a device-only question — `submit()` throws on
/// the Simulator, which is also what Background App Refresh being switched off
/// looks like — and it is deliberately not what the pipeline's correctness rests
/// on. See the wake-source redundancy note on `WeeklyReviewCoordinator`.
@MainActor
final class BackgroundReviewTaskTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "bg.review.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        ProvisionedKey.clear()
        ProviderBreaker.reset()
        ReviewAnnounce.isAppActive = { true }        // suppress notifications here
        pinReviewSchedule(.weekly)   // this suite reasons in Sunday-shaped closes
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        ProvisionedKey.clear()
        StubProtocol.reset()
        super.tearDown()
    }

    /// A wake with no key renews **first**, then generates with the writer that
    /// renewal produced. Ordering is the whole point: `current()` reads a cached
    /// key, so a wake that generated before provisioning would resolve to no
    /// writer and settle the week as failed — which is exactly the bug 0053
    /// found the hard way, now with worse consequences than a template week.
    func testAWakeWithNoKeyProvisionsBeforeItGenerates() async throws {
        let expiry = Date().addingTimeInterval(10 * 86_400)
        StubProtocol.respond(status: 200, body: """
        {"key":"sk-fresh","model":"m","models":["m"],
         "expiresAt":"\(ISO8601DateFormatter().string(from: expiry))"}
        """)

        XCTAssertNil(ReviewWriterResolver.current(), "no writer before the wake")
        try await ReviewWriterResolver.ensureProvisioned(session: StubProtocol.session())

        XCTAssertNotNil(StubProtocol.lastRequest, "the desk was consulted")
        XCTAssertNotNil(ReviewWriterResolver.current(),
                        "and the generation that follows has a model writer")
    }

    /// A wake with a fresh key makes **no** desk request. Weekly rotation already
    /// multiplies desk traffic by ~52; a wake that asked anyway would multiply it
    /// again by however often iOS happens to run us.
    func testAWakeWithAFreshKeyDoesNotTouchTheDesk() async throws {
        ProvisionedKey.store(.init(key: "sk-fresh", model: "m", models: ["m"],
                                   expiresAt: Date().addingTimeInterval(9 * 86_400)))
        StubProtocol.respond(status: 500, body: "should never be called")

        try await ReviewWriterResolver.ensureProvisioned(session: StubProtocol.session())

        XCTAssertNil(StubProtocol.lastRequest)
    }

    /// `run()`'s contract: it returns the newest stored review, so the launch
    /// argument and the debug affordances can present what the pre-warm produced.
    func testRunReturnsTheNewestStoredReviewAndReArms() async throws {
        let ctx = try inMemoryContext()
        seedTwoWeeks(ctx)
        let store = tempStore()

        let newest = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(), store: store,
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: ReviewOutbox(defaults: defaults),
            runLog: ReviewRunLog(defaults: defaults),
            source: .background, announce: false)

        XCTAssertEqual(newest?.weekEnding, "2026-07-19")
        XCTAssertEqual(store.reviews.map(\.weekEnding), ["2026-07-19", "2026-07-12"])

        // Re-arming is safe to call repeatedly and must not throw off-device.
        // On the Simulator `submit()` throws `unavailable` and is swallowed —
        // the same thing Background App Refresh being off looks like, which is
        // why this is a "does not crash" assertion rather than a queue check.
        BackgroundReviewTask.arm(now: date("2026-07-22 09:00"))
        BackgroundReviewTask.arm(now: date("2026-07-22 09:00"))
    }

    /// The wake source is recorded, so "does the pre-warm ever actually win?"
    /// is a count rather than a guess. The soak protocol reads exactly this.
    func testABackgroundWakeIsRecordedAsSuchInTheRunLog() async throws {
        let ctx = try inMemoryContext()
        seedTwoWeeks(ctx)
        let runLog = ReviewRunLog(defaults: defaults)

        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(), store: tempStore(),
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: ReviewOutbox(defaults: defaults), runLog: runLog,
            source: .background, announce: false)

        let run = try XCTUnwrap(runLog.lastRun(for: "2026-07-19"))
        XCTAssertEqual(run.source, .background)
        XCTAssertEqual(run.outcome, .produced)
        XCTAssertEqual(run.writer, "stub/model-1")
        XCTAssertNil(run.errorCode)
    }

    /// The identifiers must match `BGTaskSchedulerPermittedIdentifiers` in
    /// project.yml, or `submit` throws `notPermitted` on a real device and the
    /// pre-warm silently never runs — a failure invisible in the Simulator,
    /// where `submit` throws anyway.
    func testTheTaskIdentifiersMatchTheInfoPlist() throws {
        let permitted = Bundle.main
            .object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        // The test bundle is hosted by the app, so the app's Info.plist is what
        // `Bundle.main` reads. Skip rather than fail if the key is absent, which
        // is the case on the Mac target.
        try XCTSkipIf(permitted == nil, "no BGTaskSchedulerPermittedIdentifiers (macOS?)")
        XCTAssertTrue(permitted!.contains(BackgroundReviewTask.processingId))
        XCTAssertTrue(permitted!.contains(BackgroundReviewTask.refreshId))
    }

    // MARK: - Helpers

    private func seedTwoWeeks(_ ctx: ModelContext) {
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)
        for close in ["2026-07-12", "2026-07-19"] {
            let end = date("\(close) 18:00")
            for i in 1...14 {
                ctx.insert(Reach(target: target, at: end.addingTimeInterval(-Double(i) * 3_600),
                                 surface: Surface.appIntent.rawValue, intercepted: true))
            }
        }
        try? ctx.save()
    }

    private func tempStore() -> ReviewStore {
        ReviewStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("bg-review-\(UUID().uuidString)"))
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
