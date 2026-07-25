import XCTest
import SwiftData
@testable import AttentionMirror

/// The 0052 telemetry guarantees, as tests.
///
/// The corpus's whole claim is "closed vocabularies, no free text, no identifier".
/// A claim that isn't mechanically enforced is a claim that will drift — the same
/// bet `ReviewLint` and `server/test/log.test.ts` already make. Everything here
/// runs against an in-memory container and a scratch `UserDefaults` suite, so no
/// test touches the app's real consent state.
final class TelemetryTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "telemetry.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    // MARK: - Consent defaults and migration

    @MainActor
    func testResearchIsOffByDefaultAndTheOtherTwoAreOn() {
        let consent = TelemetryConsent(defaults: defaults)
        XCTAssertTrue(consent.isEnabled(.operational))
        XCTAssertTrue(consent.isEnabled(.product))
        XCTAssertFalse(consent.isEnabled(.research),
                       "a pre-ticked Art. 9 box is not consent — research must start off")
    }

    @MainActor
    func testAnExplicitOptOutSurvivesReinitialization() {
        TelemetryConsent(defaults: defaults).set(.operational, false)
        XCTAssertFalse(TelemetryConsent(defaults: defaults).isEnabled(.operational),
                       "`object(forKey:)` must distinguish a stored false from an absent key")
    }

    @MainActor
    func testLegacy0015ConsentMigratesIntoTheOperationalScope() {
        defaults.set(true, forKey: TelemetryConsent.legacyKey)
        XCTAssertTrue(TelemetryConsent(defaults: defaults).isEnabled(.operational))
    }

    @MainActor
    func testAbsentLegacyConsentDoesNotSilentlyOptAnyoneIn() {
        // The 0015 key gated *attaching* a crash summary to a hand-filed report.
        // Someone who never turned it on must not be treated as having opted into
        // anything — they simply land on the documented default.
        let consent = TelemetryConsent(defaults: defaults)
        XCTAssertNil(defaults.object(forKey: TelemetryConsent.legacyKey))
        XCTAssertTrue(consent.isEnabled(.operational))
        XCTAssertFalse(consent.isEnabled(.research))
    }

    @MainActor
    func testMigrationRunsOnceAndDoesNotOverrideALaterOptOut() {
        defaults.set(true, forKey: TelemetryConsent.legacyKey)
        TelemetryConsent(defaults: defaults).set(.operational, false)
        XCTAssertFalse(TelemetryConsent(defaults: defaults).isEnabled(.operational),
                       "re-running migration must not resurrect the legacy value")
    }

    // MARK: - The vocabularies stay in sync with their sources

    func testEveryTrackedAppInTheRegistryHasAnAppCode() {
        // If someone adds a tracked app and forgets AppCode, the corpus silently
        // reports `.other` and a whole app vanishes from the research. Fail loudly.
        let missing = SchemeRegistry.known
            .map(\.name)
            .filter { AppCode(displayName: $0) == .other }
        XCTAssertTrue(missing.isEmpty,
                      "SchemeRegistry apps with no AppCode case: \(missing)")
    }

    func testEveryCanonicalReasonHasAReasonCode() {
        let missing = CanonicalReason.catalog
            .map(\.key)
            .filter { ReasonCode(rawValue: $0) == nil }
        XCTAssertTrue(missing.isEmpty,
                      "CanonicalReason keys with no ReasonCode case: \(missing)")
    }

    func testAppCodeNormalizesTheRegistrysDisplayNames() {
        XCTAssertEqual(AppCode(displayName: "Apple News"), .applenews)
        XCTAssertEqual(AppCode(displayName: "Disney+"), .disney)
        XCTAssertEqual(AppCode(displayName: "eBay"), .ebay)
        XCTAssertEqual(AppCode(displayName: "iMessage"), .imessage)
    }

    func testUnknownAndUserTypedAppNamesCollapseToOther() {
        XCTAssertEqual(AppCode(displayName: "SomeObscureApp"), .other)
        XCTAssertEqual(AppCode(displayName: "My Therapist's Portal"), .other)
        XCTAssertEqual(AppCode(displayName: nil), .other)
    }

    // MARK: - The payload leaks nothing

    /// A deliberately hostile week: a user-typed reason label, a sensitive target,
    /// a web target, an unregistered app, and a journaling session.
    @MainActor
    private func hostileWeek(in ctx: ModelContext) -> [Attempt] {
        let instagram = Target(displayName: "Instagram", urlScheme: "instagram")
        let secret = Target(displayName: "Grindr", urlScheme: "grindr", isSensitive: true)
        let obscure = Target(displayName: "SomeObscureApp", urlScheme: "obscure")
        let site = WebTarget(host: "embarrassing-forum.example", displayName: "a forum")
        for t in [instagram, secret, obscure] { ctx.insert(t) }
        ctx.insert(site)

        let base = Date(timeIntervalSince1970: 1_770_000_000)   // fixed, not `now`
        var out: [Attempt] = []

        // The one row that SHOULD be represented.
        out.append(Attempt(target: instagram, reasonId: nil,
                           reasonLabel: "because I felt utterly worthless tonight",
                           canonicalKey: "lonely", outcome: Outcome.opened,
                           startedAt: base, secondsToDecide: 2))
        // Sensitive target — excluded entirely.
        out.append(Attempt(target: secret, reasonId: nil,
                           reasonLabel: "a private thing I typed",
                           canonicalKey: "desire", outcome: Outcome.opened,
                           startedAt: base, secondsToDecide: 40))
        // Web target — excluded entirely (a domain is a fingerprint).
        let web = Attempt(target: nil, webTarget: site, reasonId: nil,
                          reasonLabel: "doomscrolling the forum again",
                          canonicalKey: "bored", outcome: Outcome.opened,
                          startedAt: base, secondsToDecide: 10,
                          surface: "safariExt")
        out.append(web)
        // Unregistered app — represented, but only as `.other`.
        out.append(Attempt(target: obscure, reasonId: nil, reasonLabel: nil,
                           canonicalKey: "habit", outcome: Outcome.attempted,
                           startedAt: base, secondsToDecide: 60))
        // A manual journaling session that never opened — not a reach.
        out.append(Attempt(target: instagram, reasonId: nil, reasonLabel: nil,
                           canonicalKey: "bored", outcome: Outcome.attempted,
                           startedAt: base, secondsToDecide: 3,
                           surface: Surface.manual))
        out.forEach { ctx.insert($0) }
        return out
    }

    @MainActor
    func testPayloadCarriesNoUserContentWhatsoever() throws {
        let ctx = try inMemoryContext()
        let attempts = hostileWeek(in: ctx)
        let payload = try XCTUnwrap(
            ResearchPayload.build(from: attempts, week: "2026-W30", appVersion: "0.1.0"))
        let json = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)

        // No user-typed reason label, in any form.
        for label in attempts.compactMap(\.reasonLabel) {
            XCTAssertFalse(json.contains(label), "leaked a reason label: \(label)")
        }
        // No sensitive app name, and no web host at all.
        XCTAssertFalse(json.lowercased().contains("grindr"))
        XCTAssertFalse(json.contains("embarrassing-forum.example"))
        // An unregistered app collapses rather than leaking its name.
        XCTAssertFalse(json.contains("SomeObscureApp"))
        XCTAssertTrue(payload.cells.contains { $0.app == .other })
        // And no identifier smuggled itself in.
        for banned in ["uuid", "identifier", "idfv", "deviceid", "originaltransaction"] {
            XCTAssertFalse(json.lowercased().contains(banned), "leaked \(banned)")
        }
    }

    @MainActor
    func testPayloadExcludesSensitiveWebAndManualRows() throws {
        let ctx = try inMemoryContext()
        let payload = try XCTUnwrap(
            ResearchPayload.build(from: hostileWeek(in: ctx), week: "2026-W30"))
        // Of five rows, exactly two are eligible: the Instagram reach and the
        // unregistered-app reach. Sensitive, web, and manual-unopened are all out.
        XCTAssertEqual(payload.cells.reduce(0) { $0 + $1.reaches }, 2)
        XCTAssertEqual(Set(payload.cells.map(\.app)), [.instagram, .other])
        XCTAssertFalse(payload.cells.contains { $0.reason == .desire },
                       "the sensitive row's reason must not appear either")
    }

    @MainActor
    func testPayloadBucketsHoursAndDeliberationRatherThanExactValues() throws {
        let ctx = try inMemoryContext()
        let app = Target(displayName: "Reddit", urlScheme: "reddit")
        ctx.insert(app)
        let at = Date(timeIntervalSince1970: 1_770_000_000)
        let rows = [1.0, 12.0, 90.0].map { seconds in
            Attempt(target: app, reasonId: nil, reasonLabel: nil, canonicalKey: "bored",
                    outcome: Outcome.opened, startedAt: at, secondsToDecide: seconds)
        }
        rows.forEach { ctx.insert($0) }

        let payload = try XCTUnwrap(ResearchPayload.build(from: rows, week: "2026-W30"))
        XCTAssertEqual(Set(payload.cells.map(\.deliberation)),
                       [.quick, .considered, .long])
        // The hour is a bucket in 0...23, and no exact second survives anywhere.
        for cell in payload.cells { XCTAssertTrue((0...23).contains(cell.hour)) }
        let json = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
        XCTAssertFalse(json.contains("90"), "an exact deliberation time leaked")
    }

    @MainActor
    func testAWeekOfOnlyExcludedRowsProducesNoPayload() throws {
        let ctx = try inMemoryContext()
        let secret = Target(displayName: "Grindr", urlScheme: "grindr", isSensitive: true)
        ctx.insert(secret)
        let row = Attempt(target: secret, reasonId: nil, reasonLabel: nil,
                          canonicalKey: "desire", outcome: Outcome.opened,
                          startedAt: Date(), secondsToDecide: 5)
        ctx.insert(row)
        XCTAssertNil(ResearchPayload.build(from: [row], week: "2026-W30"),
                     "nothing eligible must mean no request at all, not an empty one")
    }

    func testISOWeekIsWeekGranularNotDaily() {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "UTC")!
        // 2026-07-20 is a Monday; 2026-07-24 the Friday of the same ISO week.
        let monday = DateComponents(calendar: cal, year: 2026, month: 7, day: 20).date!
        let friday = DateComponents(calendar: cal, year: 2026, month: 7, day: 24).date!
        XCTAssertEqual(ResearchPayload.isoWeek(monday, calendar: cal),
                       ResearchPayload.isoWeek(friday, calendar: cal))
        XCTAssertEqual(ResearchPayload.isoWeek(monday, calendar: cal), "2026-W30")
    }

    // MARK: - Submission honours consent

    @MainActor
    func testNoContributionWithoutExplicitConsent() async throws {
        let ctx = try inMemoryContext()
        let attempts = hostileWeek(in: ctx)
        let consent = TelemetryConsent(defaults: defaults)   // research off by default
        var sent = 0

        let result = await ResearchContribution.submitIfConsented(
            attempts: attempts, week: "2026-W30", consent: consent,
            defaults: defaults, send: { _ in sent += 1 })

        XCTAssertNil(result)
        XCTAssertEqual(sent, 0, "a fresh install must send nothing")
    }

    @MainActor
    func testConsentedWeekContributesExactlyOnce() async throws {
        let ctx = try inMemoryContext()
        let attempts = hostileWeek(in: ctx)
        let consent = TelemetryConsent(defaults: defaults)
        consent.set(.research, true)
        var sent = 0

        for _ in 0..<3 {
            _ = await ResearchContribution.submitIfConsented(
                attempts: attempts, week: "2026-W30", consent: consent,
                defaults: defaults, send: { _ in sent += 1 })
        }
        XCTAssertEqual(sent, 1, "several wake sources in one week must not double-count")
    }

    @MainActor
    func testAFailedSubmissionIsNotLatchedAndRetriesNextTime() async throws {
        let ctx = try inMemoryContext()
        let attempts = hostileWeek(in: ctx)
        let consent = TelemetryConsent(defaults: defaults)
        consent.set(.research, true)

        var attemptsMade = 0
        let failing: (ResearchPayload) async throws -> Void = { _ in
            attemptsMade += 1
            throw ReviewError.upstream(status: 503, message: nil)
        }
        // Bound the await outside the assertion: XCTAssertNil takes an autoclosure,
        // which cannot carry an `await`.
        let failed = await ResearchContribution.submitIfConsented(
            attempts: attempts, week: "2026-W30", consent: consent,
            defaults: defaults, send: failing)
        XCTAssertNil(failed)
        XCTAssertNil(defaults.string(forKey: ResearchContribution.lastWeekKey),
                     "a failed send must leave the week open")

        var succeeded = false
        _ = await ResearchContribution.submitIfConsented(
            attempts: attempts, week: "2026-W30", consent: consent,
            defaults: defaults, send: { _ in succeeded = true })
        XCTAssertEqual(attemptsMade, 1)
        XCTAssertTrue(succeeded)
    }

    @MainActor
    func testStoppingClearsTheLocalContributionState() async throws {
        let ctx = try inMemoryContext()
        let consent = TelemetryConsent(defaults: defaults)
        consent.set(.research, true)
        _ = await ResearchContribution.submitIfConsented(
            attempts: hostileWeek(in: ctx), week: "2026-W30",
            consent: consent, defaults: defaults, send: { _ in })
        XCTAssertNotNil(defaults.string(forKey: ResearchContribution.lastWeekKey))

        ResearchContribution.stopAndForget(defaults: defaults)
        XCTAssertNil(defaults.string(forKey: ResearchContribution.lastWeekKey))
    }

    /// The exact wire shape, pinned. 0052's validation list says "read the JSON by
    /// hand"; asserting the key set is the same check, done once and kept forever —
    /// and it fails the moment someone adds a field, which eyeballing would not.
    @MainActor
    func testPayloadJSONHasExactlyTheAgreedKeys() throws {
        let ctx = try inMemoryContext()
        let payload = try XCTUnwrap(
            ResearchPayload.build(from: hostileWeek(in: ctx), week: "2026-W30"))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(payload)) as? [String: Any])

        XCTAssertEqual(Set(object.keys),
                       ["schema", "week", "appVersion", "platform", "cells"])
        let cells = try XCTUnwrap(object["cells"] as? [[String: Any]])
        for cell in cells {
            XCTAssertEqual(Set(cell.keys),
                           ["app", "reason", "hour", "reaches", "opens", "deliberation"])
        }
        // The server rejects unknown keys, so client and server agree by
        // construction — but only if this stays true.
        XCTAssertEqual(object["week"] as? String, "2026-W30")
        XCTAssertEqual(object["schema"] as? Int, 1)
    }

    // MARK: - The close-out only contributes a week the user actually saw

    /// The corpus must never contain a week the user never got a review for. A
    /// `.retry` week (transport failure, still inside the deadline) leaves the
    /// latch untouched and must contribute nothing.
    @MainActor
    func testAFailedGenerationContributesNothing() async throws {
        let ctx = try inMemoryContext()
        seedReach(in: ctx, at: date("2026-07-15 23:00"))
        let store = ReviewStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString))
        let consent = TelemetryConsent(defaults: defaults)
        consent.set(.research, true)

        let stored = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-19 19:00"),
            writer: AlwaysThrowingWriter(), store: store,
            defaults: defaults, consent: consent)

        XCTAssertNil(stored, "the writer threw, so nothing was produced")
        XCTAssertNil(defaults.string(forKey: ResearchContribution.lastWeekKey),
                     "a week the user never saw must not reach the corpus")
    }

    /// And the converse: research consent is downstream of the review, never a
    /// precondition for it. A corpus that is unreachable must not cost the user
    /// the review they actually asked for.
    @MainActor
    func testTheReviewStillGeneratesWhenTheCorpusIsUnreachable() async throws {
        let ctx = try inMemoryContext()
        seedReach(in: ctx, at: date("2026-07-15 23:00"))
        let store = ReviewStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString))
        let consent = TelemetryConsent(defaults: defaults)
        consent.set(.research, true)
        // No CORPUS_BASE_URL override in tests, so the real POST is attempted
        // against a host that does not resolve — the failure path, for real.
        let stored = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-19 19:00"),
            store: store, defaults: defaults, consent: consent)

        XCTAssertNotNil(stored, "the review is the user's, and it must survive")
        XCTAssertNil(defaults.string(forKey: ResearchContribution.lastWeekKey),
                     "the failed contribution is not latched, so a later week retries")
    }

    // MARK: - Errors that leave the device carry no content

    func testUpstreamErrorTelemetryCodeDropsTheProviderMessage() {
        // The realistic hostile case: a provider rejects a generation and echoes
        // the offending content back in its error body, which OpenRouterClient
        // then packs into `message` (up to 300 chars of metadata.raw).
        let leaked = "content policy: 'I opened Instagram because I felt worthless'"
        let error = ReviewError.upstream(status: 400, message: leaked)

        // The human-facing description is allowed to carry it — it renders on the
        // developer's own lab cards, on the developer's own device.
        XCTAssertTrue(error.description.contains(leaked))
        // What crosses the network must not.
        XCTAssertEqual(error.telemetryCode, "upstream_400")
        XCTAssertFalse(error.telemetryCode.contains("Instagram"))
        XCTAssertFalse(error.telemetryCode.contains("worthless"))
    }

    func testEveryReviewErrorTelemetryCodeIsAShortClosedToken() {
        let cases: [ReviewError] = [
            .belowEvidenceFloor, .missingKey, .malformedResponse, .truncated,
            .upstream(status: 503, message: "anything at all, however long"),
        ]
        for error in cases {
            let code = error.telemetryCode
            // Lowercase, underscores and digits only — nothing free-form can hide
            // in a token shaped like this.
            XCTAssertTrue(code.allSatisfy { $0.isLowercase || $0 == "_" || $0.isNumber },
                          "telemetryCode is not a closed token: \(code)")
            XCTAssertLessThanOrEqual(code.count, 24)
        }
    }

    // MARK: - The failure ledger

    @MainActor
    func testLedgerRoundTripsThroughDiskAndCapsItsGrowth() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let log = FailureLog(directory: dir)
        for _ in 0..<(FailureLog.cap + 25) { log.record(.reviewDigestEmpty) }
        XCTAssertEqual(log.records.count, FailureLog.cap)

        // Survives a relaunch — the whole reason this is not OSLogStore.
        XCTAssertEqual(FailureLog(directory: dir).records.count, FailureLog.cap)

        log.clear()
        XCTAssertTrue(FailureLog(directory: dir).records.isEmpty)
    }

    @MainActor
    func testLedgerDetailIsTruncatedAndCodesStayClosed() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let log = FailureLog(directory: dir)
        log.record(.reviewWriterThrew, detail: String(repeating: "x", count: 5_000))
        let record = try XCTUnwrap(log.records.first)
        XCTAssertLessThanOrEqual(record.detail?.count ?? 0, 200)
        // Every code is a member of the closed vocabulary, by construction.
        for r in log.records {
            XCTAssertNotNil(FailureCode(rawValue: r.code.rawValue))
        }
    }

    // MARK: - Helpers

    /// Enough reaches to clear `WeeklyDigest.evidenceFloor` (10), so the close-out
    /// tests exercise the produced path rather than the below-floor one.
    @MainActor
    private func seedReach(in ctx: ModelContext, at when: Date) {
        let app = Target(displayName: "Instagram", urlScheme: "instagram")
        ctx.insert(app)
        for i in 0..<(WeeklyDigest.evidenceFloor + 4) {
            ctx.insert(Attempt(target: app, reasonId: nil, reasonLabel: nil,
                               canonicalKey: "lonely", outcome: Outcome.opened,
                               startedAt: when.addingTimeInterval(Double(i) * 60),
                               secondsToDecide: 3))
        }
        try? ctx.save()
    }

    private func date(_ s: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.timeZone = .current
        return df.date(from: s)!
    }

    @MainActor
    private func inMemoryContext() throws -> ModelContext {
        let schema = Schema([Target.self, Reason.self, Attempt.self, JournalEntry.self,
                             CheckInResponse.self, WebTarget.self, WebVisit.self,
                             ChatMessage.self, StateSignal.self, HarnessSession.self])
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        return ModelContext(container)
    }
}

/// A writer that always fails, so `generateIfDue` takes the `.retry` branch.
private struct AlwaysThrowingWriter: ReviewWriter {
    var name: String { "always-throwing" }
    var isAvailable: Bool { true }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        throw ReviewError.upstream(status: 503, message: nil)
    }
}

/// The DSN validator (0052). A malformed DSN must no-op rather than be handed to
/// `SentrySDK.start`, which rejects it — leaving an app that looks instrumented
/// and reports nothing.
@MainActor
final class SentryDSNTests: XCTestCase {

    func testAWellFormedDSNIsAccepted() {
        XCTAssertTrue(CrashReporter.isWellFormed(
            "https://abc123@o4508218312753152.ingest.us.sentry.io/4511796624883713"))
        XCTAssertTrue(CrashReporter.isWellFormed(
            "https://abc123@o1.ingest.de.sentry.io/2"))
    }

    /// The one that actually happened: xcconfig treats `//` as a comment, so a
    /// literal DSN is truncated to exactly this.
    func testTheXcconfigTruncatedDSNIsRejected() {
        XCTAssertFalse(CrashReporter.isWellFormed("https:"))
        XCTAssertFalse(CrashReporter.isWellFormed("https://"))
    }

    func testOtherMalformedDSNsAreRejected() {
        for bad in [
            "",                                             // empty
            "not-a-url",                                    // no scheme
            "https://o1.ingest.us.sentry.io/2",             // no public key
            "https://abc123@o1.ingest.us.sentry.io",        // no project id
            "https://abc123@o1.ingest.us.sentry.io/",       // empty project id
            "https://abc123@localhost/2",                   // no dot in host
            "ftp://abc123@o1.ingest.us.sentry.io/2",        // wrong scheme
        ] {
            XCTAssertFalse(CrashReporter.isWellFormed(bad), "should reject: \(bad)")
        }
    }
}
