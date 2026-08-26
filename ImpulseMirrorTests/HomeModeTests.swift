import XCTest
import SwiftData
@testable import ImpulseMirror

/// The study-only home (0083 WP9): the two-mode derivation, the day math,
/// the once-per-study complete card, the funnel-data delete door, and the
/// Diagnostics report status. Everything runs against an injected in-memory
/// context — the shared singletons and the real `AppDatabase` are never
/// touched.
@MainActor
final class HomeModeTests: XCTestCase {

    private var ctx: ModelContext!
    private var store: StudyStore!

    override func setUp() {
        super.setUp()
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        ctx = ModelContext(container)
        store = StudyStore(context: ctx)
    }

    private func makeTarget(_ name: String = "Instagram") -> Target {
        let target = Target(displayName: name, urlScheme: "\(name.lowercased())://")
        ctx.insert(target)
        return target
    }

    @discardableResult
    private func makeStudy(_ state: StudyState, for target: Target,
                           startsAt: Date? = nil, endsAt: Date? = nil) throws -> Study {
        let study = Study(packId: "instagram", startsAt: startsAt,
                          endsAt: endsAt, state: state)
        ctx.insert(study)
        study.target = target
        try ctx.save()
        return study
    }

    // MARK: - Mode derivation (0082 finding 3)

    func testNoStudyDerivesBrowseAndTheSeamsAreSilent() {
        XCTAssertEqual(HomeMode.derive(live: store.activeStudy), .browse)
        // Browse mode's contract is the seams', asserted at the store: with
        // zero studies, nothing is admitted anywhere (0082 validation 1).
        XCTAssertFalse(store.seamAdmits(targetId: UUID()))
    }

    func testPaidStatesDeriveAwaitingSetup() throws {
        let target = makeTarget()
        let study = try makeStudy(.purchased, for: target)
        XCTAssertEqual(HomeMode.derive(live: store.activeStudy),
                       .awaitingSetup(appName: "Instagram"))

        study.state = StudyState.configured.rawValue
        try ctx.save()
        XCTAssertEqual(HomeMode.derive(live: store.activeStudy),
                       .awaitingSetup(appName: "Instagram"))
    }

    func testActiveStudyDerivesRunningWithItsDayNumber() throws {
        let cal = Calendar.current
        let now = Date()
        let day0 = cal.startOfDay(for: now)
        let target = makeTarget()
        try makeStudy(.active, for: target, startsAt: day0,
                      endsAt: cal.date(byAdding: .day, value: 7, to: day0))

        XCTAssertEqual(HomeMode.derive(live: store.activeStudy, now: now),
                       .running(appName: "Instagram", dayNumber: 1),
                       "the verification day is Day 1, never Day 0")

        let day3 = cal.date(byAdding: .day, value: 2, to: now)!
        XCTAssertEqual(HomeMode.derive(live: store.activeStudy, now: day3),
                       .running(appName: "Instagram", dayNumber: 3))
    }

    func testClosingDueSplitsOnTheClosingSurvey() throws {
        let now = Date()
        let target = makeTarget()
        let study = try makeStudy(.closingDue, for: target,
                                  startsAt: now.addingTimeInterval(-8 * 86_400),
                                  endsAt: now.addingTimeInterval(-86_400))

        XCTAssertEqual(HomeMode.derive(live: store.activeStudy, now: now),
                       .closingDue(appName: "Instagram"),
                       "no survey yet: the closing door")

        try store.markClosingComplete(studyId: study.id, outcome: ClosingOutcome())
        XCTAssertEqual(HomeMode.derive(live: store.activeStudy, now: now),
                       .buildingReport(appName: "Instagram"),
                       "survey done, report pending: the quiet building line")
    }

    func testFinishedStatesDeriveBrowse() throws {
        let target = makeTarget()
        let study = try makeStudy(.reportReady, for: target)
        XCTAssertNil(store.activeStudy, "reportReady is not a live state")
        XCTAssertEqual(HomeMode.derive(live: store.activeStudy), .browse)

        study.state = StudyState.archived.rawValue
        try ctx.save()
        XCTAssertEqual(HomeMode.derive(live: store.activeStudy), .browse)
    }

    // MARK: - Day math

    func testDayNumberClampsToTheWeek() {
        let cal = Calendar.current
        let day0 = cal.startOfDay(for: Date())
        func day(_ offset: Int, hour: Int = 12) -> Date {
            cal.date(byAdding: DateComponents(day: offset, hour: hour), to: day0)!
        }
        XCTAssertEqual(HomeMode.dayNumber(startsAt: day0, now: day(0)), 1)
        XCTAssertEqual(HomeMode.dayNumber(startsAt: day0, now: day(6)), 7)
        XCTAssertEqual(HomeMode.dayNumber(startsAt: day0, now: day(9)), 7,
                       "clock skew can never print Day 9")
        XCTAssertEqual(HomeMode.dayNumber(startsAt: day(0), now: day(-1)), 1,
                       "nor Day 0 or below")
    }

    // MARK: - The study-complete card (0082 finding 2: exactly once)

    func testCompleteCardKeysOnReportReadyAndArchivesAway() throws {
        let target = makeTarget()
        XCTAssertNil(store.newestAwaitingReport, "no card with no studies")

        let study = try makeStudy(.reportReady, for: target)
        XCTAssertEqual(store.newestAwaitingReport?.id, study.id,
                       "the card stands while the report is unacknowledged")

        try store.archive(study)
        XCTAssertNil(store.newestAwaitingReport,
                     "acknowledged: the card never comes back for this study")
        XCTAssertEqual(store.archivedStudies.map(\.id), [study.id],
                       "the report stays reachable from the archive list")
    }

    func testASecondStudyGetsItsOwnCardOnce() throws {
        let target = makeTarget()
        let first = try makeStudy(.reportReady, for: target)
        try store.archive(first)

        let second = try makeStudy(.reportReady, for: target)
        XCTAssertEqual(store.newestAwaitingReport?.id, second.id,
                       "each study earns exactly one card of its own")
        try store.archive(second)
        XCTAssertNil(store.newestAwaitingReport)
        XCTAssertEqual(store.archivedStudies.count, 2)
    }

    // MARK: - The funnel-data delete door (0082 risk item)

    func testDeleteDoorRemovesOnlyUnattachedBaselineRows() throws {
        let target = makeTarget()
        let study = try makeStudy(.archived, for: target)

        // The never-buyer's answers (unattached) and a study's own baseline.
        try store.recordBaselineAnswer(slot: 0, questionId: "close_feeling",
                                       text: "drained", inputMethod: "typed",
                                       study: nil)
        try store.recordBaselineAnswer(slot: 0, questionId: "close_feeling",
                                       text: "curious", inputMethod: "typed",
                                       study: study)

        XCTAssertEqual(store.unattachedBaselineCount, 1)
        XCTAssertEqual(try store.deleteUnattachedFunnelData(), 1)
        XCTAssertEqual(store.unattachedBaselineCount, 0)

        let remaining = try ctx.fetch(FetchDescriptor<EntrySurvey>())
        XCTAssertEqual(remaining.count, 1, "the study's own baseline is untouched")
        XCTAssertEqual(remaining.first?.answer1, "curious")
        XCTAssertNotNil(remaining.first?.study)
    }

    func testDeleteDoorIsIdempotent() throws {
        try store.recordBaselineAnswer(slot: 0, questionId: "q", text: "words",
                                       inputMethod: "typed", study: nil)
        XCTAssertEqual(try store.deleteUnattachedFunnelData(), 1)
        XCTAssertEqual(try store.deleteUnattachedFunnelData(), 0)
    }

    // MARK: - Copy (repo law: no em dashes in user copy)

    func testHomeCopyCarriesNoEmDashes() {
        var lines = [
            HomePhrase.dayLabel(3),
            HomePhrase.closingLine(appName: "Instagram"),
            HomePhrase.buildingLine(appName: "Instagram"),
            HomePhrase.setupLine(appName: "Instagram"),
            HomePhrase.completeTitle(appName: "Instagram"),
            HomePhrase.completeBody(appName: "Instagram"),
            HomePhrase.removeAutomationNote,
            HomePhrase.archiveDetail(startsAt: Date()),
            HomePhrase.archiveDetail(startsAt: nil),
        ]
        for count in [0, 1, 14] {
            lines.append(HomePhrase.todayHeadline(count: count, appName: "Instagram"))
        }
        for line in lines {
            XCTAssertFalse(line.contains("\u{2014}"), line)
        }
        XCTAssertEqual(HomePhrase.todayHeadline(count: 1, appName: "Instagram"),
                       "You reached for Instagram once today.",
                       "a sentence never reads '1 times'")
    }

    // MARK: - Diagnostics: the last-study-report line (WP9's row swap)

    private func makeReports() throws -> StudyReportStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("home-mode-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return StudyReportStore(directory: dir)
    }

    func testReportStatusSpeaksForEveryState() throws {
        let reports = try makeReports()
        XCTAssertTrue(StudyReportStatus.describe(store: store, reports: reports)
            .contains("No study report yet"))

        let target = makeTarget()
        let study = try makeStudy(.active, for: target,
                                  startsAt: Date(), endsAt: Date().addingTimeInterval(7 * 86_400))
        XCTAssertTrue(StudyReportStatus.describe(store: store, reports: reports)
            .contains("running"))

        study.state = StudyState.closingDue.rawValue
        try ctx.save()
        XCTAssertTrue(StudyReportStatus.describe(store: store, reports: reports)
            .contains("closing questions"))

        try store.markClosingComplete(studyId: study.id, outcome: ClosingOutcome())
        XCTAssertTrue(StudyReportStatus.describe(store: store, reports: reports)
            .contains("being built"))

        study.state = StudyState.archived.rawValue
        try ctx.save()
        let report = StudyReport(
            schema: 1,
            meta: StudyReport.Meta(packID: "instagram", appName: "Instagram",
                                   weekIndex: 1, dateRange: "Aug 17 to Aug 23",
                                   hiddenNote: nil),
            sections: [])
        try reports.save(StoredStudyReport(studyId: study.id,
                                           generatedAt: Date(), report: report))
        let line = StudyReportStatus.describe(store: store, reports: reports)
        XCTAssertTrue(line.contains("Instagram report was built"), line)
        XCTAssertFalse(line.contains("\u{2014}"), "no em dashes in user copy")
    }
}
