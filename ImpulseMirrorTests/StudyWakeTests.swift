import XCTest
import SwiftData
@testable import ImpulseMirror

/// The study path inside the one wake sequence (0083 WP5, two-phased by Wave
/// 3.5), end to end against a stubbed desk: a closingDue study gets ONE
/// `/v1/study/generate` call — at closingDue, BEFORE the closing UI needs its
/// output (phase A) — validated answers merge into `Reach.clusterId` and the
/// pile proposals + quote picks persist through `StudyProposalsStore`; once
/// the closing flow is complete the report renders from the week plus the
/// persisted proposals with NO further desk call (phase B), the JSON lands on
/// disk, a receipt is owed, and the study transitions to `reportReady`. The
/// hostile half proves the same run with a lying desk ships an honest report
/// without AI sections — and the ProBeta half extends
/// `PipelineRobustnessTests`' pattern: a locked device's wake touches nothing.
@MainActor
final class StudyWakeTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!
    private var outbox: ReviewOutbox!
    private var runLog: ReviewRunLog!
    private var ctx: ModelContext!
    private var container: ModelContainer!
    private var studyReports: StudyReportStore!
    private var reportsDir: URL!
    private var proposals: StudyProposalsStore!
    private var proposalsDir: URL!
    private var packs: StudyPackLibrary!

    override func setUp() {
        super.setUp()
        suiteName = "study.wake.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        outbox = ReviewOutbox(defaults: defaults)
        runLog = ReviewRunLog(defaults: defaults)
        ProviderBreaker.reset()
        ProvisionedKey.clear()
        pinReviewSchedule(.weekly)

        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        container = try! ModelContainer(for: schema, configurations: [config])
        ctx = ModelContext(container)

        reportsDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("study-wake-\(UUID().uuidString)")
        studyReports = StudyReportStore(directory: reportsDir)
        proposalsDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("study-wake-proposals-\(UUID().uuidString)")
        proposals = StudyProposalsStore(directory: proposalsDir)
        packs = StudyPackLibrary(baseURL: StudyTestData.repoURL("Packs"))

        // The default stub landscape a wake sees: no pilot key is coming
        // (404, the PILOT_MODE-off shape) and receipts land (202) — so the
        // weekly half of the sequence stays quiet and the study assertions
        // read cleanly out of the request log.
        StubProtocol.reset()
        StubProtocol.respond(status: 200, body: "{}")
        StubProtocol.respond(path: "/v1/pilot-key", status: 404,
                             body: #"{"error":"not_found"}"#)
        StubProtocol.respond(path: "/v1/receipt", status: 202, body: "{}")
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        ProviderBreaker.reset()
        ProvisionedKey.clear()
        StubProtocol.reset()
        super.tearDown()
    }

    // MARK: - Seeding

    private func date(_ s: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.timeZone = .current
        return df.date(from: s)!
    }

    /// A study whose week (Mon Aug 17 – Sun Aug 23) is over, closing flow
    /// complete, with 6 typed reflections, 1 guided (buttons) one, and 1
    /// skip. Returns the study and the typed reach the user picked for the
    /// share card.
    @discardableResult
    private func seedDueStudy(withClosing: Bool = true) throws -> (study: Study, pick: Reach, logged: [Reach]) {
        let store = StudyStore(context: ctx)
        let target = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(target)
        let study = try store.start(target: target, packId: "instagram",
                                    purchaseTxnId: "txn-1")
        try store.markConfigured(study)
        try store.begin(study, now: date("2026-08-17 09:00"))

        var logged: [Reach] = []
        for (day, time, text) in [
            (17, "08:12", "line at the pharmacy is not moving"),
            (18, "13:40", "avoiding the deck I owe marketing"),
            (19, "21:05", "wanted to see if anyone replied"),
            (20, "09:30", "waiting for the build to finish"),
            (21, "22:15", "could not sleep, wanted company"),
            (22, "12:20", "avoiding the dishes honestly"),
        ] {
            let reach = Reach(target: target, at: date("2026-08-\(day) \(time)"),
                              intercepted: true, reflection: text,
                              inputMethod: InputMethod.typed.rawValue)
            ctx.insert(reach)
            logged.append(reach)
        }
        let guided = Reach(target: target, at: date("2026-08-20 17:00"),
                           intercepted: true,
                           reflection: "I am opening Instagram because I feel restless.",
                           inputMethod: InputMethod.buttons.rawValue)
        ctx.insert(guided)
        logged.append(guided)
        ctx.insert(Reach(target: target, at: date("2026-08-21 10:00"),
                         intercepted: true))    // the skip

        let survey = EntrySurvey(
            questionId1: "hoping_to_find",
            answer1: "people, I think",
            inputMethod1: InputMethod.typed.rawValue)
        ctx.insert(survey)
        survey.study = study

        let pick = logged[2]     // "wanted to see if anyone replied"
        if withClosing {
            let closing = ClosingSurvey(
                sortOutcomes: ["gap": .less, "avoid": .same],
                anomalyAnswers: [.init(detectorId: .lateNight,
                                       text: "that is the bed scroll, yes")],
                intention: "phone stays out of the bedroom",
                shareCardQuoteId: pick.id)
            ctx.insert(closing)
            closing.study = study
        }
        try ctx.save()
        return (study, pick, logged)
    }

    private func id(_ reach: Reach) -> String { reach.id.uuidString.lowercased() }

    /// The desk's happy answer for the seeded week: every logged reflection
    /// classified, the user's eventual pick ranked top — and, when asked for,
    /// one valid pile proposal (two `gap` members, name a verbatim fragment)
    /// for the phase-A tests to find in the sort.
    private func happyAnswers(pick: Reach, logged: [Reach],
                              withPiles: Bool = false) -> String {
        let clusters = ["gap", "avoid", "check", "gap", "alone", "avoid", "blank"]
        let assignments = zip(logged, clusters)
            .map { #"{"reflection_id":"\#(id($0.0))","cluster_id":"\#($0.1)"}"# }
            .joined(separator: ",")
        let piles = withPiles ? """
        ,{"kind":"piles","piles":[
          {"id":"pile-1","parent_cluster_id":"gap",
           "name":"waiting for the build",
           "reflection_ids":["\(id(logged[0]))","\(id(logged[3]))"]}]}
        """ : ""
        return """
        {"schema":1,"answers":[
          {"kind":"classify","assignments":[\(assignments)]},
          {"kind":"quotes","top":["\(id(pick))"],"per_cluster":{}}\(piles)
        ]}
        """
    }

    private func runWake(now: String = "2026-08-24 10:00",
                         gate: ProBeta? = nil,
                         credit: @escaping (Study) -> String? = { _ in "c-test" }) async {
        let unlocked = gate ?? ProBeta(defaults: defaults, arguments: [],
                                       entitled: { false })
        _ = await WeeklyReviewWake.run(
            ctx: ctx, now: date(now), source: .debug, gate: unlocked,
            session: StubProtocol.session(),
            store: ReviewStore(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("wake-reviews-\(UUID().uuidString)")),
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: outbox, runLog: runLog, announce: false,
            studyReports: studyReports, studyProposals: proposals,
            packs: packs, studyCredit: credit)
    }

    private func reload(_ study: Study) throws -> Study {
        let studyId = study.id
        return try XCTUnwrap(try ctx.fetch(FetchDescriptor<Study>(
            predicate: #Predicate { $0.id == studyId })).first)
    }

    // MARK: - The happy path

    func testTheWakeLandsReportReceiptAndReportReady() async throws {
        let (study, pick, logged) = try seedDueStudy()
        StubProtocol.respond(path: "/v1/study/generate", status: 200,
                             body: happyAnswers(pick: pick, logged: logged))

        await runWake()

        // The one desk call, carrying the credit and the section questions —
        // quotes asked over the quotable subset only (0071: buttons excluded
        // BEFORE the wire).
        struct SentRequest: Decodable {
            struct Req: Decodable {
                struct Q: Decodable {
                    struct R: Decodable { let id: String }
                    let kind: String
                    let reflections: [R]
                }
                let schema: Int
                let family: String
                let questions: [Q]
            }
            let credit: String
            let request: Req
        }
        let sentBodies = StubProtocol.bodies(for: "/v1/study/generate")
        XCTAssertEqual(sentBodies.count, 1, "ONE generate call per study")
        let sent = try JSONDecoder().decode(SentRequest.self, from: try XCTUnwrap(sentBodies.first))
        XCTAssertEqual(sent.credit, "c-test")
        XCTAssertEqual(sent.request.schema, 1)
        XCTAssertEqual(sent.request.family, "social_feed")
        XCTAssertEqual(sent.request.questions.map(\.kind),
                       ["classify", "piles", "quotes"])
        let guided = logged.last!
        XCTAssertEqual(sent.request.questions[0].reflections.count, 7,
                       "classify sees every logged reflection, guided included")
        XCTAssertFalse(sent.request.questions[2].reflections
            .contains { $0.id == id(guided) },
            "the quotes question never even offers the buttons-method reflection")

        // The report is on disk — a FRESH store over the same directory reads
        // it back (the force-quit read).
        let reread = StudyReportStore(directory: reportsDir)
        let stored = try XCTUnwrap(reread.report(for: study.id))
        XCTAssertEqual(stored.report.meta.appName, "Instagram")
        XCTAssertEqual(stored.report.sections.map(\.key), SectionKey.canonicalOrder,
                       "every canonical section exactly once, in order")
        func section(_ key: SectionKey) -> StudyReport.Section? {
            stored.report.sections.first { $0.key == key }
        }
        XCTAssertEqual(section(.quotes)?.hidden, false,
                       "the desk's ranked quotes plus the user's pick surface")
        XCTAssertEqual(section(.shareCard)?.hidden, false)
        XCTAssertEqual(section(.answersEcho)?.hidden, false,
                       "the baseline tension line renders against the top cluster")

        // Validated assignments merged into Reach.clusterId (0080 finding 2).
        XCTAssertEqual(logged[0].clusterId, "gap")
        XCTAssertEqual(logged[1].clusterId, "avoid")

        // The state machine advanced, and the receipt for the study's closing
        // day went out as `produced`.
        XCTAssertEqual(try reload(study).stateKind, .reportReady)
        struct SentReceipt: Decodable {
            let week: String
            let outcome: String
        }
        let receipts = StubProtocol.bodies(for: "/v1/receipt")
            .compactMap { try? JSONDecoder().decode(SentReceipt.self, from: $0) }
        XCTAssertTrue(receipts.contains { $0.week == "2026-08-23" && $0.outcome == "produced" },
                      "the finish ping (0063), study edition")
    }

    // MARK: - Hostile answers

    /// A lying desk — unknown cluster ids, unknown kinds, quote picks for
    /// reaches that do not exist, a pile whose name is not a fragment — costs
    /// the report its AI sections and NOTHING else: the report still lands,
    /// canonical and lint-clean, and no invented id touches a Reach row.
    func testHostileAnswersDropAndTheReportRendersWithoutAISections() async throws {
        let (study, pick, logged) = try seedDueStudy()
        StubProtocol.respond(path: "/v1/study/generate", status: 200, body: """
            {"schema":1,"answers":[
              {"kind":"classify","assignments":[
                {"reflection_id":"\(id(logged[0]))","cluster_id":"brainworms"}]},
              {"kind":"chaos","payload":"<script>alert(1)</script>"},
              {"kind":"quotes","top":["11111111-2222-4333-8444-555555555555"],
               "per_cluster":{}},
              {"kind":"piles","piles":[
                {"id":"p1","parent_cluster_id":"gap",
                 "name":"words nobody wrote",
                 "reflection_ids":["\(id(logged[0]))","\(id(logged[1]))"]}]}
            ]}
            """)
        _ = pick

        await runWake()

        let stored = try XCTUnwrap(studyReports.report(for: study.id))
        XCTAssertEqual(stored.report.sections.map(\.key), SectionKey.canonicalOrder)
        func hidden(_ key: SectionKey) -> Bool? {
            stored.report.sections.first { $0.key == key }?.hidden
        }
        XCTAssertEqual(hidden(.quotes), true, "no valid quote survived validation")
        XCTAssertEqual(hidden(.shareCard), true)
        XCTAssertEqual(hidden(.header), false, "the deterministic sections still render")
        XCTAssertEqual(hidden(.counts), false)
        XCTAssertTrue(StudyLint.check(stored.report).isEmpty,
                      "nothing the desk sent reached a sentence")

        for reach in logged {
            XCTAssertNil(reach.clusterId,
                         "an answer batch with an unknown id writes NO cluster ids")
        }
        XCTAssertEqual(try reload(study).stateKind, .reportReady,
                       "a hostile desk cannot strand the study")
    }

    // MARK: - The ProBeta gate (0075, the wake tests' pattern extended)

    /// A locked device's wake is still a no-op with no witnesses — now
    /// including the study path: no desk call, no close-out, no report file.
    func testALockedDevicesWakeTouchesNoStudy() async throws {
        let (study, pick, logged) = try seedDueStudy()
        StubProtocol.respond(path: "/v1/study/generate", status: 200,
                             body: happyAnswers(pick: pick, logged: logged))
        let locked = ProBeta(defaults: defaults, arguments: ["-proBetaLocked"],
                             entitled: { false })

        await runWake(gate: locked)

        XCTAssertTrue(StubProtocol.requestLog.isEmpty,
                      "no desk request of any kind from a locked device")
        XCTAssertEqual(try reload(study).stateKind, .active,
                       "not even the close-out ran — the study is untouched, "
                       + "so it is owed the moment the gate opens")
        XCTAssertNil(studyReports.report(for: study.id))
        XCTAssertNil(proposals.proposals(for: study.id),
                     "phase A never ran either — no proposals, no latch")
    }

    // MARK: - Failure edges

    /// A desk having a bad day leaves the study closingDue and unsettled —
    /// the next wake retries and completes. Late is fine, missing is not.
    func testATransportFailureRetriesOnTheNextWake() async throws {
        let (study, pick, logged) = try seedDueStudy()
        StubProtocol.respond(path: "/v1/study/generate", status: 503,
                             body: #"{"error":"upstream_unavailable"}"#)

        await runWake()

        XCTAssertEqual(try reload(study).stateKind, .closingDue,
                       "the window closed, the report is still owed")
        XCTAssertNil(studyReports.report(for: study.id))
        XCTAssertNil(proposals.proposals(for: study.id),
                     "a transport fault persists NOTHING — the next wake re-asks")
        struct SentReceipt: Decodable { let outcome: String }
        XCTAssertFalse(StubProtocol.bodies(for: "/v1/receipt")
            .compactMap { try? JSONDecoder().decode(SentReceipt.self, from: $0) }
            .contains { $0.outcome == "produced" },
            "nothing was produced, so nothing claims to have been")

        StubProtocol.respond(path: "/v1/study/generate", status: 200,
                             body: happyAnswers(pick: pick, logged: logged))
        await runWake(now: "2026-08-24 14:00")

        XCTAssertEqual(try reload(study).stateKind, .reportReady)
        XCTAssertNotNil(studyReports.report(for: study.id))
    }

    /// A refused or exhausted credit is permanent — the report renders NOW,
    /// without AI sections, instead of holding the week hostage. One wake:
    /// phase A latches the refusal, phase B finalizes in the same pass.
    func testARefusedCreditRendersWithoutAISections() async throws {
        let (study, _, logged) = try seedDueStudy()
        StubProtocol.respond(path: "/v1/study/generate", status: 403,
                             body: #"{"error":"unknown_credit"}"#)

        await runWake()

        let stored = try XCTUnwrap(studyReports.report(for: study.id))
        XCTAssertEqual(stored.report.sections.first { $0.key == .quotes }?.hidden, true)
        XCTAssertEqual(try reload(study).stateKind, .reportReady)
        XCTAssertTrue(logged.allSatisfy { $0.clusterId == nil })
        let latch = try XCTUnwrap(proposals.proposals(for: study.id))
        XCTAssertNil(latch.piles)
        XCTAssertNil(latch.quotes)
    }

    /// No credit at all — a test-seeded or demo-shaped study — makes no desk
    /// call and still gets its deterministic report.
    func testAStudyWithNoCreditRendersWithoutADeskCall() async throws {
        let (study, _, _) = try seedDueStudy()

        await runWake(credit: { _ in nil })

        XCTAssertTrue(StubProtocol.bodies(for: "/v1/study/generate").isEmpty)
        XCTAssertNotNil(studyReports.report(for: study.id))
        XCTAssertEqual(try reload(study).stateKind, .reportReady)
    }

    // MARK: - The two phases (Wave 3.5: the desk call lands BEFORE the closing UI)

    /// Day 7 crossed, closing flow not done: the wake closes the window AND
    /// runs phase A — ONE desk call, cluster ids merged into the rows, the
    /// pile proposals + quote picks durable on disk — but no report and no
    /// receipt until the survey exists. A second wake finds the proposals and
    /// makes no second call.
    func testPhaseAAtClosingDuePersistsProposalsWithOneDeskCall() async throws {
        let (study, pick, logged) = try seedDueStudy(withClosing: false)
        StubProtocol.respond(path: "/v1/study/generate", status: 200,
                             body: happyAnswers(pick: pick, logged: logged,
                                                withPiles: true))

        await runWake()

        XCTAssertEqual(try reload(study).stateKind, .closingDue,
                       "the window closed; the report waits for the closing")
        XCTAssertEqual(StubProtocol.bodies(for: "/v1/study/generate").count, 1)
        XCTAssertNil(studyReports.report(for: study.id),
                     "no report before the closing flow completes")

        // The proposals are DURABLE — a fresh store over the same directory
        // (the force-quit read) hands the closing UI its piles and quotes.
        let reread = StudyProposalsStore(directory: proposalsDir)
        let stored = try XCTUnwrap(reread.proposals(for: study.id))
        XCTAssertEqual(stored.piles?.map(\.name), ["waiting for the build"])
        XCTAssertEqual(stored.quotes?.top, [pick.id])

        // Cluster assignments merged at classification time (0080 finding 2).
        XCTAssertEqual(logged[0].clusterId, "gap")
        XCTAssertEqual(logged[3].clusterId, "gap")

        // Nothing claims to have been produced yet.
        struct SentReceipt: Decodable { let outcome: String }
        XCTAssertFalse(StubProtocol.bodies(for: "/v1/receipt")
            .compactMap { try? JSONDecoder().decode(SentReceipt.self, from: $0) }
            .contains { $0.outcome == "produced" })

        // Idempotent: proposals on disk → no second desk call.
        await runWake(now: "2026-08-24 14:00")
        XCTAssertEqual(StubProtocol.bodies(for: "/v1/study/generate").count, 1,
                       "a second wake at closingDue re-asks nothing")
        XCTAssertEqual(try reload(study).stateKind, .closingDue)
    }

    /// The full resequenced journey: phase A prepares, the closing UI (here:
    /// WP6's writer directly) completes against the prepared piles, and the
    /// finalize wake renders from the persisted proposals with NO further
    /// desk call — same one-call end state as the single-pass flow.
    func testAFinalizeWakeRendersFromPersistedProposalsWithoutACall() async throws {
        let (study, pick, logged) = try seedDueStudy(withClosing: false)
        StubProtocol.respond(path: "/v1/study/generate", status: 200,
                             body: happyAnswers(pick: pick, logged: logged,
                                                withPiles: true))

        await runWake()                                     // phase A

        // The user finishes the closing — sorting the prepared pile, picking
        // the prepared quote (the two steps this fix exists to feed).
        try StudyStore(context: ctx).markClosingComplete(
            studyId: study.id,
            outcome: ClosingOutcome(
                sortOutcomes: ["pile-1": .less],
                anomalyAnswers: nil,
                intention: WeekInstance.Intention(text: "phone stays out of the bedroom",
                                                  doorId: nil),
                shareCardQuoteId: pick.id))

        await runWake(now: "2026-08-24 18:00")              // phase B

        XCTAssertEqual(StubProtocol.bodies(for: "/v1/study/generate").count, 1,
                       "finalize renders from the persisted proposals — no desk call")
        let stored = try XCTUnwrap(studyReports.report(for: study.id))
        XCTAssertEqual(stored.report.sections.map(\.key), SectionKey.canonicalOrder)
        func section(_ key: SectionKey) -> StudyReport.Section? {
            stored.report.sections.first { $0.key == key }
        }
        XCTAssertEqual(section(.quotes)?.hidden, false,
                       "the prepared quotes rode into the report")
        XCTAssertEqual(section(.shareCard)?.hidden, false,
                       "the user's pick from the prepared top quotes")
        XCTAssertEqual(try reload(study).stateKind, .reportReady)
        XCTAssertNotNil(proposals.proposals(for: study.id),
                        "the proposals file outlives the report (regeneration debugging)")
        struct SentReceipt: Decodable { let week: String; let outcome: String }
        XCTAssertTrue(StubProtocol.bodies(for: "/v1/receipt")
            .compactMap { try? JSONDecoder().decode(SentReceipt.self, from: $0) }
            .contains { $0.week == "2026-08-23" && $0.outcome == "produced" })
    }

    /// A permanently dead credit at phase A latches an EMPTY proposals record:
    /// the dead credential is never presented twice, the closing proceeds
    /// degraded (nothing to sort, nothing to pick), and the week still
    /// finishes — reportReady, honest, without AI sections.
    func testADeadCreditWeekClosesDegradedAndStillFinishes() async throws {
        let (study, _, logged) = try seedDueStudy(withClosing: false)
        StubProtocol.respond(path: "/v1/study/generate", status: 403,
                             body: #"{"error":"unknown_credit"}"#)

        await runWake()                                     // phase A: refused

        let latch = try XCTUnwrap(proposals.proposals(for: study.id),
                                  "a refusal latches an empty record")
        XCTAssertNil(latch.piles)
        XCTAssertNil(latch.quotes)
        XCTAssertEqual(StubProtocol.bodies(for: "/v1/study/generate").count, 1)

        await runWake(now: "2026-08-24 14:00")
        XCTAssertEqual(StubProtocol.bodies(for: "/v1/study/generate").count, 1,
                       "the dead credential is never presented twice")

        // The closing completes with nothing sorted and nothing picked —
        // exactly what the degraded UI produces when the stages self-skip.
        try StudyStore(context: ctx).markClosingComplete(
            studyId: study.id, outcome: ClosingOutcome())

        await runWake(now: "2026-08-24 18:00")              // phase B, degraded

        XCTAssertEqual(StubProtocol.bodies(for: "/v1/study/generate").count, 1)
        let stored = try XCTUnwrap(studyReports.report(for: study.id))
        XCTAssertEqual(stored.report.sections.first { $0.key == .quotes }?.hidden, true)
        XCTAssertEqual(try reload(study).stateKind, .reportReady)
        XCTAssertTrue(logged.allSatisfy { $0.clusterId == nil })
    }

    // MARK: - The demo study (gate D4)

    /// The seed mints a completed study — reportReady, report rendered from
    /// the dense fixture narrative — idempotently, and never over a live one.
    func testDemoSeedMintsACompletedStudyOnce() throws {
        DemoSeed.seedDemoStudy(ctx, reports: studyReports, packs: packs)
        DemoSeed.seedDemoStudy(ctx, reports: studyReports, packs: packs)

        let demoId = DemoSeed.demoStudyId
        let rows = try ctx.fetch(FetchDescriptor<Study>(
            predicate: #Predicate { $0.id == demoId }))
        XCTAssertEqual(rows.count, 1, "seeding twice mints one row")
        let demo = try XCTUnwrap(rows.first)
        XCTAssertEqual(demo.stateKind, .reportReady)
        XCTAssertNil(demo.purchaseTxnId,
                     "the demo was never sold — tier selection must not count it")

        let report = try XCTUnwrap(studyReports.report(for: demoId))
        XCTAssertEqual(report.report.meta.appName, "Instagram")
        XCTAssertEqual(report.report.meta.dateRange, "Aug 17-23",
                       "the dense fixture's week, rendered")
        XCTAssertEqual(report.report.sections.map(\.key), SectionKey.canonicalOrder)
    }

    func testDemoSeedRefusesWhileAStudyIsLive() throws {
        try seedDueStudy()
        DemoSeed.seedDemoStudy(ctx, reports: studyReports, packs: packs)

        let demoId = DemoSeed.demoStudyId
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Study>(
            predicate: #Predicate { $0.id == demoId })).count, 0,
            "a demo must never shadow a paid week")
    }
}
