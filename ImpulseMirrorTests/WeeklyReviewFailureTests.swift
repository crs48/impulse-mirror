import XCTest
import SwiftData
@testable import ImpulseMirror

/// What survives of the weekly failure suite after the 0080 swap and WP10's
/// subscription deletion: the digest's empty-vs-broken distinction.
/// (`RealWeekDigest` is kept, dormant — the parked web seam's un-parking list
/// names its target filter, so the type stays exercised.)
///
/// The deleted majority drove `WeeklyReviewCoordinator.generateIfDue` through
/// its latch, backfill, and settle edges — machinery the swap removed
/// outright — and pinned `WeeklyReviewStatus`'s Diagnostics sentence, which
/// WP10 deleted with the subscription (`StudyReportStatus` is the Diagnostics
/// row now). The study path's failure posture is pinned end to end in
/// `StudyWakeTests`.
@MainActor
final class WeeklyReviewFailureTests: XCTestCase {

    override func setUp() {
        super.setUp()
        // The digest windows over the close clock, and these assertions were
        // written against Sunday-shaped closes.
        pinReviewSchedule(.weekly)
    }

    // MARK: - RealWeekDigest distinguishes empty from broken

    /// `nil` means "no reaches", which is a fact. A throw means the store failed,
    /// which is a fault. Pre-0051 `(try? fetch) ?? []` collapsed them.
    func testDigestReturnsNilForAnEmptyWeekRatherThanThrowing() throws {
        let ctx = try inMemoryContext()
        XCTAssertNil(try RealWeekDigest.build(ctx: ctx, now: date("2026-07-19 18:00")))
    }

    func testDigestBuildsWhenThereAreReaches() throws {
        let ctx = try inMemoryContext()
        seed(ctx, reaches: 6, at: date("2026-07-15 21:00"))
        let digest = try XCTUnwrap(
            try RealWeekDigest.build(ctx: ctx, now: date("2026-07-19 18:00")))
        XCTAssertEqual(digest.totalReaches, 6)
    }

    // MARK: - Helpers

    private func seed(_ ctx: ModelContext, reaches: Int, at when: Date) {
        let app = Target(displayName: "Instagram", urlScheme: "instagram")
        ctx.insert(app)
        for i in 0..<reaches {
            let r = Reach(target: app, at: when.addingTimeInterval(Double(i) * 60),
                          intercepted: true)
            ctx.insert(r)
        }
        try? ctx.save()
    }

    private func inMemoryContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV4.self)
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
