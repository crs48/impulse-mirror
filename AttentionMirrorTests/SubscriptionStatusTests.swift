import XCTest
@testable import AttentionMirror

/// The subscription snapshot and every sentence built from it (0069).
///
/// This is the dividend of `SubscriptionSnapshot` being a plain struct rather
/// than a `Product.SubscriptionInfo.Status` passed around: a `Status` cannot be
/// constructed outside StoreKit, so none of this would be testable — the copy
/// for a declined card would first render in front of a subscriber whose card
/// had actually been declined.
@MainActor
final class SubscriptionStatusTests: XCTestCase {

    private func snap(_ phase: SubscriptionSnapshot.Phase,
                      productId: String = Entitlement.monthlyProductId,
                      price: String? = "$1.99",
                      until: Date? = nil) -> SubscriptionSnapshot {
        SubscriptionSnapshot(phase: phase, productId: productId,
                             planName: productId == Entitlement.yearlyProductId
                                ? "Yearly" : "Monthly",
                             price: price, until: until, transactionId: 1)
    }

    // MARK: - pick: the most-alive status describes the group

    func testPickPrefersTheLivingSubscriptionOverTheDeadOne() {
        // Family Sharing (or a crossgrade caught mid-flight) yields several
        // rows; an expired one must never shadow a subscribed one.
        let picked = SubscriptionSnapshot.pick([
            snap(.expired), snap(.subscribed), snap(.revoked),
        ])
        XCTAssertEqual(picked?.phase, .subscribed)
    }

    func testPickPrefersGraceOverCancelled() {
        // Both still entitle; grace is the one that needs the subscriber to
        // act, so it is the one worth describing.
        let picked = SubscriptionSnapshot.pick([snap(.cancelled), snap(.gracePeriod)])
        XCTAssertEqual(picked?.phase, .gracePeriod)
    }

    func testPickOfNothingIsNil() {
        XCTAssertNil(SubscriptionSnapshot.pick([]))
    }

    // MARK: - entitlement per phase

    func testEntitlementSurvivesCancellationAndGraceButNotRetry() {
        XCTAssertTrue(snap(.subscribed).isEntitled)
        XCTAssertTrue(snap(.cancelled).isEntitled,
                      "cancelled still entitles until the period ends")
        XCTAssertTrue(snap(.gracePeriod).isEntitled,
                      "grace is the whole point of the grace period")
        XCTAssertFalse(snap(.billingRetry).isEntitled)
        XCTAssertFalse(snap(.expired).isEntitled)
        XCTAssertFalse(snap(.revoked).isEntitled)
    }

    // MARK: - the Settings status line

    func testStatusLineNamesTheRenewalForASubscriber() {
        let line = SubscriptionSettingsSection.statusLine(
            snap(.subscribed, until: date("2027-08-14 00:00")))
        XCTAssertTrue(line.contains("$1.99"), "got: \(line)")
        XCTAssertTrue(line.contains("renews"), "got: \(line)")
    }

    func testStatusLineForACancelledPlanSaysReviewsStopAndStayOnDevice() {
        let line = SubscriptionSettingsSection.statusLine(
            snap(.cancelled, until: date("2027-08-14 00:00")))
        XCTAssertTrue(line.contains("Ends"), "got: \(line)")
        XCTAssertTrue(line.contains("stay on your device"), "got: \(line)")
    }

    func testStatusLineForGraceNamesTheFixNotTheJargon() {
        let line = SubscriptionSettingsSection.statusLine(snap(.gracePeriod))
        XCTAssertTrue(line.contains("payment"), "got: \(line)")
        XCTAssertTrue(line.contains("keep working"), "got: \(line)")
        XCTAssertFalse(line.lowercased().contains("grace"),
                       "'grace period' is Apple's word, not a person's: \(line)")
    }

    func testStatusLineForBillingRetrySaysPausedAndFixable() {
        let line = SubscriptionSettingsSection.statusLine(snap(.billingRetry))
        XCTAssertTrue(line.contains("paused"), "got: \(line)")
        XCTAssertTrue(line.contains("payment method"), "got: \(line)")
    }

    // MARK: - the diagnostics copy

    func testDescribePausesRatherThanInvitingDuringBillingRetry() {
        // Billing retry drops the entitlement, so `isSubscribed` reads false —
        // exactly the state where the pre-0069 copy invited a PAYING
        // subscriber to subscribe. The retry sentence must win.
        let text = WeeklyReviewStatus.describe(now: date("2026-07-22 10:00"),
                                               store: tempStore(), outbox: outbox,
                                               isSubscribed: false,
                                               phase: .billingRetry)
        XCTAssertTrue(text.contains("paused"), "got: \(text)")
        XCTAssertTrue(text.contains("no need to subscribe again"), "got: \(text)")
        XCTAssertFalse(text.contains("part of the subscription"),
                       "a delinquent subscriber was invited to subscribe: \(text)")
    }

    func testDescribePrefixesGraceWithoutHidingThePipelineStatus() {
        let text = WeeklyReviewStatus.describe(now: date("2026-07-22 10:00"),
                                               store: tempStore(), outbox: outbox,
                                               isSubscribed: true,
                                               phase: .gracePeriod)
        XCTAssertTrue(text.contains("payment didn't go through"), "got: \(text)")
        // The pipeline's own sentence still follows: grace means reviews still
        // run, so the status must keep saying what the pipeline is doing.
        XCTAssertTrue(text.contains("week"), "got: \(text)")
    }

    // MARK: - fixtures

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var outbox: ReviewOutbox!

    override func setUp() {
        super.setUp()
        suiteName = "subscription.status.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        outbox = ReviewOutbox(defaults: defaults)
        pinReviewSchedule(.weekly)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func tempStore() -> ReviewStore {
        ReviewStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("subscription-status-\(UUID().uuidString)"))
    }

    private func date(_ s: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.timeZone = .current
        return df.date(from: s)!
    }
}
