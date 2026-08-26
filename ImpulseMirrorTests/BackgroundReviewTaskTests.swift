import XCTest
import SwiftData
@testable import ImpulseMirror

/// The background pre-warm (0050, re-pointed at studies by the 0080 swap).
///
/// What can be asserted here is the arming decision — the wake arms for the
/// active study's end date and for nothing else — plus the plumbing facts
/// (identifiers registered in the plist, `arm` safe to call repeatedly).
/// Whether iOS ever runs the task is a device-only question, deliberately not
/// what the pipeline's correctness rests on: the foreground wake closes the
/// window either way, and `StudyWakeTests` proves that end to end.
@MainActor
final class BackgroundReviewTaskTests: XCTestCase {

    // MARK: - What the wake arms for

    /// No study, nothing to wake for: the pre-warm submits nothing at all.
    /// (The weekly cadence retired with the card review — a device with only
    /// old-style reach data must never arm a weekly close again.)
    func testWithNoStudyThereIsNothingToArmFor() throws {
        let ctx = try inMemoryContext()
        XCTAssertNil(WeeklyReviewWake.nextStudyWake(ctx: ctx,
                                                    now: date("2026-08-20 09:00")))
    }

    /// An active study arms for its end instant — the moment the window can
    /// close — so day 7 is handled even on a phone left in a drawer.
    func testAnActiveStudyArmsForItsEndDate() throws {
        let ctx = try inMemoryContext()
        let study = try seedActiveStudy(ctx, beginning: date("2026-08-17 09:00"))

        let wake = WeeklyReviewWake.nextStudyWake(ctx: ctx,
                                                  now: date("2026-08-20 09:00"))
        XCTAssertEqual(wake, study.endsAt)
    }

    /// Once the end has passed, the running wake is the one that handles it —
    /// arming for an instant already behind us would spin.
    func testAStudyPastItsEndArmsNothing() throws {
        let ctx = try inMemoryContext()
        _ = try seedActiveStudy(ctx, beginning: date("2026-08-17 09:00"))
        XCTAssertNil(WeeklyReviewWake.nextStudyWake(ctx: ctx,
                                                    now: date("2026-08-25 09:00")))
    }

    /// Re-arming is safe to call repeatedly and must not throw off-device.
    /// On the Simulator `submit()` throws `unavailable` and is swallowed —
    /// the same thing Background App Refresh being off looks like, which is
    /// why this is a "does not crash" assertion rather than a queue check.
    /// Nil arms nothing, by the same contract.
    func testArmIsSafeToCallRepeatedlyAndWithNil() {
        BackgroundReviewTask.arm(now: date("2026-08-20 09:00"),
                                 at: date("2026-08-24 00:00"))
        BackgroundReviewTask.arm(now: date("2026-08-20 09:00"),
                                 at: date("2026-08-24 00:00"))
        BackgroundReviewTask.arm(now: date("2026-08-20 09:00"), at: nil)
    }

    // MARK: - Plumbing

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

    @discardableResult
    private func seedActiveStudy(_ ctx: ModelContext,
                                 beginning: Date) throws -> Study {
        let store = StudyStore(context: ctx)
        let target = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(target)
        let study = try store.start(target: target, packId: "instagram",
                                    purchaseTxnId: "txn-bg")
        try store.markConfigured(study)
        try store.begin(study, now: beginning)
        try ctx.save()
        return study
    }

    private func inMemoryContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: StudySchemaV1.self)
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
