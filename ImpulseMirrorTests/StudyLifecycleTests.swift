import XCTest
import SwiftData
@testable import ImpulseMirror

/// The study state machine (0083 WP5): every transition persists IMMEDIATELY
/// and survives force-quit — proven the only way that means anything, against
/// a real on-disk store that is closed and reopened between every single
/// transition. The OnboardingGate discipline (0079 finding 3, 0082 finding 3),
/// applied to the thing people paid for.
@MainActor
final class StudyLifecycleTests: XCTestCase {

    private var storeURL: URL!

    override func setUp() {
        super.setUp()
        storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lifecycle-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Study.store")
        try? FileManager.default.createDirectory(
            at: storeURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(
            at: storeURL.deletingLastPathComponent())
        super.tearDown()
    }

    /// A fresh container over THE SAME file — each call is a "relaunch".
    private func reopen() throws -> ModelContainer {
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let config = ModelConfiguration(schema: schema, url: storeURL)
        return try ModelContainer(for: schema,
                                  migrationPlan: StudyMigrationPlan.self,
                                  configurations: [config])
    }

    /// One "launch": a fresh container, a body, and the container released at
    /// return — the force-quit between two stages.
    private func launch(_ body: (ModelContext, StudyStore) throws -> Void) throws {
        let ctx = ModelContext(try reopen())
        try body(ctx, StudyStore(context: ctx))
    }

    private func fetch(_ id: UUID, _ ctx: ModelContext) throws -> Study {
        try XCTUnwrap(try ctx.fetch(FetchDescriptor<Study>(
            predicate: #Predicate { $0.id == id })).first)
    }

    private func date(_ s: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.timeZone = .current
        return df.date(from: s)!
    }

    // MARK: - The full walk, force-quit between every step

    /// purchased → configured → active → closingDue → reportReady → archived,
    /// with the container torn down and reopened between EVERY transition.
    /// Each stage first asserts the state the previous stage claims to have
    /// persisted — a transition that only lived in memory fails here, not on
    /// a user's relaunch.
    func testEveryTransitionSurvivesAContainerReload() throws {
        var id: UUID!
        let verification = date("2026-08-17 09:14")

        // Launch 1 — mint (purchased persists via `start`).
        try launch { ctx, store in
            let target = Target(displayName: "Instagram", urlScheme: "instagram://")
            ctx.insert(target)
            id = try store.start(target: target, packId: "instagram",
                                 purchaseTxnId: "txn-1").id
        }

        // Launch 2 — configured.
        try launch { ctx, store in
            let study = try self.fetch(id, ctx)
            XCTAssertEqual(study.stateKind, .purchased, "launch 1's write survived")
            try store.markConfigured(study)
        }

        // Launch 3 — active; day 0 begins at verification (0082's edge: no
        // state exists in which a paid week waits on a confirmation tap).
        try launch { ctx, store in
            let study = try self.fetch(id, ctx)
            XCTAssertEqual(study.stateKind, .configured)
            try store.begin(study, now: verification)
        }

        // Launch 4 — the window persisted day-aligned, then day 7 closes it.
        try launch { ctx, store in
            let study = try self.fetch(id, ctx)
            XCTAssertEqual(study.stateKind, .active)
            let day0 = Calendar.current.startOfDay(for: verification)
            XCTAssertEqual(study.startsAt, day0,
                           "all of day 0 counts, including the reach that triggered setup")
            XCTAssertEqual(study.endsAt,
                           Calendar.current.date(byAdding: .day, value: 7, to: day0))
            XCTAssertNil(store.markClosingDueIfEnded(now: self.date("2026-08-23 12:00")),
                         "mid-week, nothing closes")
            XCTAssertEqual(study.stateKind, .active)
            XCTAssertEqual(store.markClosingDueIfEnded(now: study.endsAt!)?.id, id,
                           "the half-open boundary: endsAt itself is already day 7")
        }

        // Launch 5 — reportReady.
        try launch { ctx, store in
            let study = try self.fetch(id, ctx)
            XCTAssertEqual(study.stateKind, .closingDue)
            try store.markReportReady(study)
        }

        // Launch 6 — archived, and the study no longer blocks the next one.
        try launch { ctx, store in
            let study = try self.fetch(id, ctx)
            XCTAssertEqual(study.stateKind, .reportReady)
            XCTAssertFalse(store.hasActiveStudy,
                           "reportReady is history — the next study may start")
            try store.archive(study)
            XCTAssertEqual(study.stateKind, .archived)
        }

        // Launch 7 — the terminal state is what is on disk.
        let ctx = ModelContext(try reopen())
        XCTAssertEqual(try fetch(id, ctx).stateKind, .archived)
    }

    // MARK: - Refusals

    /// A transition asked of the wrong state throws and changes nothing —
    /// there is no path that skips a step or walks backwards.
    func testTransitionsRefuseTheWrongState() throws {
        let ctx = ModelContext(try reopen())
        let store = StudyStore(context: ctx)
        let target = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(target)
        let study = try store.start(target: target, packId: "instagram")

        // purchased: only markConfigured applies.
        XCTAssertThrowsError(try store.begin(study))
        XCTAssertThrowsError(try store.markReportReady(study))
        XCTAssertThrowsError(try store.archive(study))
        XCTAssertEqual(study.stateKind, .purchased, "refusals mutate nothing")

        try store.markConfigured(study)
        XCTAssertThrowsError(try store.markConfigured(study),
                             "configuring twice is a caller bug, said out loud")
        XCTAssertThrowsError(try store.markReportReady(study))

        try store.begin(study, now: date("2026-08-17 09:00"))
        XCTAssertThrowsError(try store.begin(study)) { error in
            XCTAssertEqual(error as? StudyStore.TransitionRefusal,
                           .wrongState(expected: .configured,
                                       actual: StudyState.active.rawValue))
        }

        // active → closingDue goes through the window check, never directly.
        XCTAssertThrowsError(try store.markReportReady(study),
                             "no report before the window closes")
        store.markClosingDueIfEnded(now: study.endsAt!)
        try store.markReportReady(study)
        try store.archive(study)
        XCTAssertThrowsError(try store.archive(study))
    }

    /// `markClosingDueIfEnded` only ever touches an ACTIVE study past its
    /// window — a purchased study with no window, or someone else's states,
    /// pass through untouched.
    func testCloseOutTouchesOnlyAnEndedActiveStudy() throws {
        let ctx = ModelContext(try reopen())
        let store = StudyStore(context: ctx)
        let target = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(target)
        let study = try store.start(target: target, packId: "instagram")

        XCTAssertNil(store.markClosingDueIfEnded(now: .distantFuture),
                     "a purchased study has no window to end")
        XCTAssertEqual(study.stateKind, .purchased)

        try store.markConfigured(study)
        try store.begin(study, now: date("2026-08-17 09:00"))
        XCTAssertNil(store.markClosingDueIfEnded(
            now: study.endsAt!.addingTimeInterval(-1)))
        XCTAssertNotNil(store.markClosingDueIfEnded(
            now: study.endsAt!.addingTimeInterval(1)))
        XCTAssertEqual(study.stateKind, .closingDue)
    }
}
