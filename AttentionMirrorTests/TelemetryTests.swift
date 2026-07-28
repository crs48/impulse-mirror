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

    /// A deliberately hostile week: a user-typed reflection, a sensitive target,
    /// a web target, an unregistered app, and a journaling session.
    @MainActor
    private func hostileWeek(in ctx: ModelContext) -> [Reach] {
        let instagram = Target(displayName: "Instagram", urlScheme: "instagram")
        let secret = Target(displayName: "Grindr", urlScheme: "grindr", isSensitive: true)
        let obscure = Target(displayName: "SomeObscureApp", urlScheme: "obscure")
        let site = WebTarget(host: "embarrassing-forum.example", displayName: "a forum")
        for t in [instagram, secret, obscure] { ctx.insert(t) }
        ctx.insert(site)

        let base = Date(timeIntervalSince1970: 1_770_000_000)   // fixed, not `now`
        func opened(_ r: Reach) -> Reach {
            // Insert the reach BEFORE attaching its open — relating a child to a
            // not-yet-inserted parent is the fragile ordering that crashed
            // PauseTests' container; every suite now inserts parent-first.
            ctx.insert(r)
            let o = Open(at: r.at.addingTimeInterval(3)); o.reach = r; ctx.insert(o)
            return r
        }
        var out: [Reach] = []

        // The one row that SHOULD be represented.
        out.append(opened(Reach(target: instagram, at: base, intercepted: true,
                                reflection: "because I felt utterly worthless tonight",
                                inputMethod: InputMethod.typed)))
        // Sensitive target — excluded entirely.
        out.append(opened(Reach(target: secret, at: base, intercepted: true,
                                reflection: "a private thing I typed",
                                inputMethod: InputMethod.typed, isSensitive: true)))
        // Web target — excluded entirely (a domain is a fingerprint).
        out.append(opened(Reach(webTarget: site, at: base, surface: "safariExt",
                                intercepted: true,
                                reflection: "doomscrolling the forum again",
                                inputMethod: InputMethod.typed)))
        // Unregistered app, walked away — represented, but only as `.other`.
        out.append(Reach(target: obscure, at: base, intercepted: true))
        // A manual journaling session that never opened — not a reach.
        out.append(Reach(target: instagram, at: base, surface: Surface.manual,
                         intercepted: true))
        out.forEach { ctx.insert($0) }
        return out
    }

    @MainActor
    func testPayloadCarriesNoUserContentWhatsoever() throws {
        let ctx = try inMemoryContext()
        let reaches = hostileWeek(in: ctx)
        let payload = try XCTUnwrap(
            ResearchPayload.build(from: reaches, week: "2026-W30", appVersion: "0.1.0"))
        let json = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)

        // No user-typed reflection, in any form.
        for words in reaches.compactMap(\.reflection) {
            XCTAssertFalse(json.contains(words), "leaked a reflection: \(words)")
        }
        // No sensitive app name, and no web host at all.
        XCTAssertFalse(json.lowercased().contains("grindr"))
        XCTAssertFalse(json.contains("embarrassing-forum.example"))
        // An unregistered app collapses rather than leaking its name.
        XCTAssertFalse(json.contains("SomeObscureApp"))
        XCTAssertTrue(payload.cells.contains { $0.app == .other })
        // And no identifier smuggled itself in.
        for banned in ["uuid", "identifier", "idfv", "deviceid", "originaltransaction",
                       "pilot"] {
            XCTAssertFalse(json.lowercased().contains(banned), "leaked \(banned)")
        }
    }

    /// 0053 — the pilot id must never reach the corpus.
    ///
    /// 0052's whole claim is that no column can join a `contributions` row to
    /// the entitlement ledger. A pilot id would be exactly that column: the desk
    /// stores it as a ledger primary key, so a payload carrying it would make
    /// every contributed week attributable to a specific install. The rule lives
    /// in a comment on `ProvisionedKey.pilotId()`; this is the version that
    /// fails a build.
    @MainActor
    func testPilotIdNeverReachesAContribution() throws {
        let ctx = try inMemoryContext()
        // Mint one, so a leak would have something real to leak. Reading it
        // twice also pins the property the desk's one-per-week rule depends on:
        // the id is STABLE. It is not stable from the Keychain alone — a read on
        // a locked device fails and a naive read-or-mint returns a fresh uuid
        // every time — which is why `pilotId()` has a UserDefaults mirror and a
        // memo. This assertion is what caught that, on a CI runner whose
        // keychain does not behave like a warm local simulator's.
        let pilotId = ProvisionedKey.pilotId()
        XCTAssertEqual(pilotId, ProvisionedKey.pilotId())
        XCTAssertFalse(pilotId.isEmpty)
        // The memo alone would satisfy the equality above, so check the durable
        // layer directly: a mirror that never gets written means the id does not
        // survive a relaunch, and the weekly rule breaks across process
        // boundaries instead of within one.
        XCTAssertEqual(UserDefaults.standard.string(forKey: "pilot.installId.mirror"),
                       pilotId,
                       "the pilot id was not persisted outside the in-process memo")

        let payload = try XCTUnwrap(
            ResearchPayload.build(from: hostileWeek(in: ctx), week: "2026-W30"))
        let json = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)

        XCTAssertFalse(json.contains(pilotId), "the pilot id reached the corpus payload")
        // Belt and braces: the payload's key set is closed, so there is nowhere
        // for an id to live even if someone added one to the Reach model.
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(payload)) as? [String: Any])
        XCTAssertEqual(Set(object.keys),
                       ["schema", "week", "appVersion", "platform", "cells"])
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
        // Post-0045 no reason is collected at all — every cell says so honestly.
        XCTAssertTrue(payload.cells.allSatisfy { $0.reason == ReasonCode.none })
    }

    /// Post-0045 the model records no decision timing, so deliberation is always
    /// the constant placeholder (server compatibility; zero signal, excluded from
    /// analysis per RESEARCH_METHODOLOGY.md) — and hours stay bucketed.
    @MainActor
    func testPayloadBucketsHoursAndSendsThePlaceholderDeliberation() throws {
        let ctx = try inMemoryContext()
        let app = Target(displayName: "Reddit", urlScheme: "reddit")
        ctx.insert(app)
        let at = Date(timeIntervalSince1970: 1_770_000_000)
        let rows = (0..<3).map { i -> Reach in
            let r = Reach(target: app, at: at.addingTimeInterval(Double(i) * 3_600),
                          intercepted: true)
            ctx.insert(r)
            let o = Open(at: r.at.addingTimeInterval(2)); o.reach = r; ctx.insert(o)
            return r
        }

        let payload = try XCTUnwrap(ResearchPayload.build(from: rows, week: "2026-W30"))
        XCTAssertEqual(Set(payload.cells.map(\.deliberation)), [Deliberation.placeholder])
        // The hour is a bucket in 0...23; no exact timestamp survives anywhere.
        for cell in payload.cells { XCTAssertTrue((0...23).contains(cell.hour)) }
    }

    @MainActor
    func testAWeekOfOnlyExcludedRowsProducesNoPayload() throws {
        let ctx = try inMemoryContext()
        let secret = Target(displayName: "Grindr", urlScheme: "grindr", isSensitive: true)
        ctx.insert(secret)
        let row = Reach(target: secret, at: Date(), intercepted: true, isSensitive: true)
        ctx.insert(row)
        let o = Open(at: Date()); o.reach = row; ctx.insert(o)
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
        let reaches = hostileWeek(in: ctx)
        let consent = TelemetryConsent(defaults: defaults)   // research off by default
        var sent = 0

        let result = await ResearchContribution.submitIfConsented(
            reaches: reaches, week: "2026-W30", consent: consent,
            defaults: defaults, send: { _ in sent += 1 })

        XCTAssertNil(result)
        XCTAssertEqual(sent, 0, "a fresh install must send nothing")
    }

    @MainActor
    func testConsentedWeekContributesExactlyOnce() async throws {
        let ctx = try inMemoryContext()
        let reaches = hostileWeek(in: ctx)
        let consent = TelemetryConsent(defaults: defaults)
        consent.set(.research, true)
        var sent = 0

        for _ in 0..<3 {
            _ = await ResearchContribution.submitIfConsented(
                reaches: reaches, week: "2026-W30", consent: consent,
                defaults: defaults, send: { _ in sent += 1 })
        }
        XCTAssertEqual(sent, 1, "several wake sources in one week must not double-count")
    }

    @MainActor
    func testAFailedSubmissionIsNotLatchedAndRetriesNextTime() async throws {
        let ctx = try inMemoryContext()
        let reaches = hostileWeek(in: ctx)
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
            reaches: reaches, week: "2026-W30", consent: consent,
            defaults: defaults, send: failing)
        XCTAssertNil(failed)
        XCTAssertNil(defaults.string(forKey: ResearchContribution.lastWeekKey),
                     "a failed send must leave the week open")

        var succeeded = false
        _ = await ResearchContribution.submitIfConsented(
            reaches: reaches, week: "2026-W30", consent: consent,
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
            reaches: hostileWeek(in: ctx), week: "2026-W30",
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
            let r = Reach(target: app, at: when.addingTimeInterval(Double(i) * 60),
                          intercepted: true)
            ctx.insert(r)
            let o = Open(at: r.at.addingTimeInterval(3)); o.reach = r; ctx.insert(o)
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
        let schema = Schema([Target.self, Reach.self, Open.self,
                             CheckInResponse.self, WebTarget.self, WebVisit.self])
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
