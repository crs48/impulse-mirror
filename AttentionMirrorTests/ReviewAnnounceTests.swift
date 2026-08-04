import XCTest
import SwiftData
import UserNotifications
@testable import AttentionMirror

/// The ready notification (0056), and the four rules that make it defensible.
///
/// 0054 removed the notification layer because it had shipped without a
/// permission ask ever having been designed, and set the condition for its
/// return: deliberately, with the ask designed in. The ask is provisional — no
/// prompt at all — and these pin the rest: only a produced week, never a failed
/// one, never over an app the user is already holding, and once per backfill.
@MainActor
final class ReviewAnnounceTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "announce.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        ReviewAnnounce.isAppActive = { false }        // backgrounded, by default
        ProviderBreaker.reset()
        pinReviewSchedule(.weekly)   // this suite reasons in Sunday-shaped closes
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        ReviewAnnounce.isAppActive = { false }
        super.tearDown()
    }

    // MARK: - Authorization

    /// The whole point of provisional: the FIRST announcement is what asks, and
    /// it asks by arriving quietly rather than by interrupting.
    func testTheFirstAnnouncementRequestsProvisionalAuthorization() async throws {
        let center = FakeCenter(status: .notDetermined)
        await ReviewAnnounce.announce(try review(), center: center)

        XCTAssertEqual(center.provisionalRequests, 1)
        XCTAssertEqual(center.posted.count, 1)
    }

    func testAlreadyAuthorizedDoesNotAskAgain() async throws {
        let center = FakeCenter(status: .provisional)
        await ReviewAnnounce.announce(try review(), center: center)

        XCTAssertEqual(center.provisionalRequests, 0)
        XCTAssertEqual(center.posted.count, 1)
    }

    /// Asked and answered. A user who turned notifications off is never asked
    /// again and never posted to.
    func testADeniedUserIsNeverAskedOrPostedTo() async throws {
        let center = FakeCenter(status: .denied)
        await ReviewAnnounce.announce(try review(), center: center)

        XCTAssertEqual(center.provisionalRequests, 0)
        XCTAssertTrue(center.posted.isEmpty)
    }

    func testARefusedProvisionalRequestPostsNothing() async throws {
        let center = FakeCenter(status: .notDetermined, grantProvisional: false)
        await ReviewAnnounce.announce(try review(), center: center)

        XCTAssertTrue(center.posted.isEmpty)
    }

    // MARK: - When it fires

    /// A banner over the screen you are already holding is noise; the home row's
    /// unviewed dot is right there.
    func testNothingIsPostedWhileTheAppIsActive() async throws {
        ReviewAnnounce.isAppActive = { true }
        let center = FakeCenter(status: .provisional)
        await ReviewAnnounce.announce(try review(), center: center)

        XCTAssertTrue(center.posted.isEmpty)
    }

    func testTheNotificationCarriesTheHeadlineAndTheWeek() async throws {
        let center = FakeCenter(status: .provisional)
        await ReviewAnnounce.announce(try review(week: "2026-07-19",
                                                 headline: "A quiet week."),
                                      center: center)

        let posted = try XCTUnwrap(center.posted.first)
        XCTAssertEqual(posted.identifier, "review.2026-07-19",
                       "idempotent per week: a second announce replaces rather than stacks")
        XCTAssertEqual(posted.title, "Your week is ready")
        XCTAssertEqual(posted.body, "A quiet week.")
        XCTAssertEqual(posted.userInfo[ReviewAnnounce.weekKey], "2026-07-19")
    }

    // MARK: - Through the coordinator

    /// The rule that matters most: a failed week posts nothing. A notification
    /// saying "we couldn't write your week" is a push about our own bug,
    /// delivered to somebody who cannot act on it.
    func testAFailedWeekAnnouncesNothing() async throws {
        let center = FakeCenter(status: .provisional)
        let ctx = try inMemoryContext()
        seed(ctx, reaches: WeeklyDigest.evidenceFloor + 4, at: date("2026-07-15 21:00"))
        let past = date("2026-07-19 18:00")
            .addingTimeInterval(TimeInterval(WeeklyReviewCoordinator.deadlineHours * 3600) + 60)

        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: past, writer: AlwaysFailingWriter(), store: tempStore(),
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: ReviewOutbox(defaults: defaults),
            runLog: ReviewRunLog(defaults: defaults), announcer: center)

        XCTAssertTrue(center.posted.isEmpty, "a lost week is not something to push about")
    }

    /// A returning user whose backfill writes four weeks gets **one**
    /// notification, for the newest — not four.
    func testABackfillOfFourWeeksPostsOneNotification() async throws {
        let center = FakeCenter(status: .provisional)
        let ctx = try inMemoryContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)
        for close in ["2026-06-28", "2026-07-05", "2026-07-12", "2026-07-19"] {
            let end = date("\(close) 18:00")
            for i in 1...14 {
                ctx.insert(Reach(target: target, at: end.addingTimeInterval(-Double(i) * 3_600),
                                 surface: Surface.appIntent.rawValue, intercepted: true))
            }
        }
        try ctx.save()
        let store = tempStore()

        _ = await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, now: date("2026-07-22 09:00"), writer: StubWriter(), store: store,
            defaults: defaults, consent: TelemetryConsent(defaults: defaults),
            outbox: ReviewOutbox(defaults: defaults),
            runLog: ReviewRunLog(defaults: defaults), announcer: center)

        XCTAssertEqual(store.reviews.count, 4, "four weeks were written…")
        XCTAssertEqual(center.posted.count, 1, "…and announced once")
        XCTAssertEqual(center.posted.first?.identifier, "review.2026-07-19",
                       "the newest week is the one announced")
    }

    // MARK: - Tap routing

    /// The tap opens **that** week, not `latest`. With 0042's history, an older
    /// week's notification opening the newest one is simply wrong.
    func testATapOpensTheWeekTheNotificationNames() async throws {
        let store = tempStore()
        try store.save(try stored(week: "2026-07-12", headline: "The older week."))
        try store.save(try stored(week: "2026-07-19", headline: "The newest week."))
        let router = WrappedReviewRouter()

        let routed = ReviewNotificationDelegate.route(
            [ReviewAnnounce.weekKey: "2026-07-12"], store: store, router: router)

        XCTAssertTrue(routed)
        XCTAssertEqual(router.presented?.weekEnding, "2026-07-12",
                       "not `latest` — the notification named a week")
    }

    func testATapForAWeekThatIsGoneRoutesNowhere() async throws {
        let store = tempStore()
        let router = WrappedReviewRouter()
        XCTAssertFalse(ReviewNotificationDelegate.route(
            [ReviewAnnounce.weekKey: "2026-07-12"], store: store, router: router))
        XCTAssertNil(router.presented)
    }

    // MARK: - Helpers

    private func review(week: String = "2026-07-19",
                        headline: String = "A week.") throws -> StoredReview {
        try stored(week: week, headline: headline)
    }

    private func stored(week: String, headline: String) throws -> StoredReview {
        let digest = try DigestFixtures.load("freeform-week")
        var review = WeeklyReview(headline: headline, changed: [], steady: [],
                                  noticing: "Nothing.")
        review.cards = []
        return StoredReview(weekEnding: week, generatedAt: Date(), writer: "stub/model-1",
                            digest: digest, review: review)
    }

    private func seed(_ ctx: ModelContext, reaches: Int, at when: Date) {
        let app = Target(displayName: "Instagram", urlScheme: "instagram")
        ctx.insert(app)
        for i in 0..<reaches {
            ctx.insert(Reach(target: app, at: when.addingTimeInterval(Double(i) * 60),
                             intercepted: true))
        }
        try? ctx.save()
    }

    private func tempStore() -> ReviewStore {
        ReviewStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("announce-\(UUID().uuidString)"))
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

/// Always fails, for the abandoned-week path.
private struct AlwaysFailingWriter: ReviewWriter {
    var name: String { "always-failing" }
    var isAvailable: Bool { true }
    func write(_ digest: WeeklyDigest) async throws -> WeeklyReview {
        throw ReviewError.upstream(status: 503, message: nil)
    }
}
