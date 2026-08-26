import XCTest
import UserNotifications
@testable import ImpulseMirror

/// The ready notification, re-pointed at study reports (0080 swap), and the
/// rules that make it defensible — unchanged from 0056, because they were
/// never about cards:
///
/// The ask is provisional — no prompt at all — and asked lazily, at the first
/// moment there is something worth announcing. Nothing posts over an app the
/// user is already holding. Only a report this wake produced announces (a
/// retry returns nil from the flow and reaches no announce call at all —
/// `StudyWakeTests` pins that from the wake's side). And the body names the
/// study, never quotes it: a lock screen is not a place for reflections.
@MainActor
final class ReviewAnnounceTests: XCTestCase {

    override func setUp() {
        super.setUp()
        ReviewAnnounce.isAppActive = { false }        // backgrounded, by default
    }

    override func tearDown() {
        ReviewAnnounce.isAppActive = { false }
        super.tearDown()
    }

    // MARK: - Authorization

    /// The whole point of provisional: the FIRST announcement is what asks, and
    /// it asks by arriving quietly rather than by interrupting.
    func testTheFirstAnnouncementRequestsProvisionalAuthorization() async throws {
        let center = FakeCenter(status: .notDetermined)
        await ReviewAnnounce.announce(report(), center: center)

        XCTAssertEqual(center.provisionalRequests, 1)
        XCTAssertEqual(center.posted.count, 1)
    }

    func testAlreadyAuthorizedDoesNotAskAgain() async throws {
        let center = FakeCenter(status: .provisional)
        await ReviewAnnounce.announce(report(), center: center)

        XCTAssertEqual(center.provisionalRequests, 0)
        XCTAssertEqual(center.posted.count, 1)
    }

    /// Asked and answered. A user who turned notifications off is never asked
    /// again and never posted to.
    func testADeniedUserIsNeverAskedOrPostedTo() async throws {
        let center = FakeCenter(status: .denied)
        await ReviewAnnounce.announce(report(), center: center)

        XCTAssertEqual(center.provisionalRequests, 0)
        XCTAssertTrue(center.posted.isEmpty)
    }

    func testARefusedProvisionalRequestPostsNothing() async throws {
        let center = FakeCenter(status: .notDetermined, grantProvisional: false)
        await ReviewAnnounce.announce(report(), center: center)

        XCTAssertTrue(center.posted.isEmpty)
    }

    // MARK: - When it fires

    /// A banner over the screen you are already holding is noise; the home's
    /// own surface is right there.
    func testNothingIsPostedWhileTheAppIsActive() async throws {
        ReviewAnnounce.isAppActive = { true }
        let center = FakeCenter(status: .provisional)
        await ReviewAnnounce.announce(report(), center: center)

        XCTAssertTrue(center.posted.isEmpty)
    }

    /// The body is the study's identity — app name and date range — and
    /// nothing the user wrote. Idempotent per study: a second announce for the
    /// same report replaces rather than stacks.
    func testTheNotificationNamesTheStudyAndNeverQuotesIt() async throws {
        let center = FakeCenter(status: .provisional)
        let id = UUID(uuidString: "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")!
        await ReviewAnnounce.announce(report(studyId: id), center: center)

        let posted = try XCTUnwrap(center.posted.first)
        XCTAssertEqual(posted.identifier,
                       "report.aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")
        XCTAssertEqual(posted.title, "Your report is ready")
        XCTAssertEqual(posted.body, "Instagram, Aug 17-23.")
        XCTAssertEqual(posted.userInfo[ReviewAnnounce.studyKey],
                       "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")
    }

    // MARK: - Tap routing

    /// The tap opens **that** study's report, read from disk — no network on
    /// the tap path.
    func testATapOpensTheReportTheNotificationNames() throws {
        let reports = tempReports()
        let older = report(studyId: UUID(), dateRange: "Aug 10-16")
        let newer = report(studyId: UUID(), dateRange: "Aug 17-23")
        try reports.save(older)
        try reports.save(newer)
        let router = StudyReportRouter()

        let routed = ReviewNotificationDelegate.route(
            [ReviewAnnounce.studyKey: older.studyId.uuidString.lowercased()],
            reports: reports, router: router)

        XCTAssertTrue(routed)
        XCTAssertEqual(router.presented?.studyId, older.studyId,
                       "not `latest` — the notification named a study")
    }

    func testATapForAReportThatIsGoneRoutesNowhere() {
        let router = StudyReportRouter()
        XCTAssertFalse(ReviewNotificationDelegate.route(
            [ReviewAnnounce.studyKey: UUID().uuidString],
            reports: tempReports(), router: router))
        XCTAssertNil(router.presented)
    }

    /// A card-era notification (week-keyed userInfo) still delivered after the
    /// upgrade routes nowhere rather than crashing or opening the wrong thing.
    func testACardEraWeekKeyedTapRoutesNowhere() {
        let router = StudyReportRouter()
        XCTAssertFalse(ReviewNotificationDelegate.route(
            ["weekEnding": "2026-07-19"],
            reports: tempReports(), router: router))
        XCTAssertNil(router.presented)
    }

    // MARK: - Helpers

    private func report(studyId: UUID = UUID(),
                        dateRange: String = "Aug 17-23") -> StoredStudyReport {
        StoredStudyReport(
            studyId: studyId,
            generatedAt: Date(),
            report: StudyReport(
                schema: 1,
                meta: .init(packID: "instagram", appName: "Instagram",
                            weekIndex: 1, dateRange: dateRange,
                            startsOn: "2026-08-17", hiddenNote: nil),
                sections: []))
    }

    private func tempReports() -> StudyReportStore {
        StudyReportStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("announce-\(UUID().uuidString)"))
    }
}

/// Records what would have been posted.
private final class FakeCenter: NotificationScheduling, @unchecked Sendable {
    struct Posted {
        let identifier: String
        let title: String
        let body: String
        let userInfo: [String: String]
    }

    private let status: UNAuthorizationStatus
    private let grantProvisional: Bool
    private(set) var provisionalRequests = 0
    private(set) var posted: [Posted] = []

    init(status: UNAuthorizationStatus, grantProvisional: Bool = true) {
        self.status = status
        self.grantProvisional = grantProvisional
    }

    func authorizationStatus() async -> UNAuthorizationStatus { status }

    func requestProvisional() async -> Bool {
        provisionalRequests += 1
        return grantProvisional
    }

    func post(identifier: String, title: String, body: String,
              userInfo: [String: String]) async {
        posted.append(Posted(identifier: identifier, title: title,
                             body: body, userInfo: userInfo))
    }
}
