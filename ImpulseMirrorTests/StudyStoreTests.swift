import XCTest
import SwiftData
@testable import ImpulseMirror

/// `StudyStore` (0083 WP2): the code-enforced single-active rule, the seam
/// predicate's four answers, and the TRANSITIONAL seam rule in both of its
/// modes. Everything here runs against an injected in-memory context — the
/// store's `shared` instance and the real `AppDatabase` are never touched.
@MainActor
final class StudyStoreTests: XCTestCase {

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

    /// A live study for `target`, mid-week: started yesterday, ends in six
    /// days. The shape every `.active` assertion wants.
    @discardableResult
    private func makeActiveStudy(for target: Target,
                                 now: Date = Date()) throws -> Study {
        let study = try store.start(target: target, packId: "instagram")
        study.state = StudyState.active.rawValue
        study.startsAt = now.addingTimeInterval(-86_400)
        study.endsAt = now.addingTimeInterval(6 * 86_400)
        try ctx.save()
        return study
    }

    // MARK: - Single-active, enforced in code

    func testStartRefusesWhileAStudyIsLive() throws {
        let instagram = makeTarget("Instagram")
        let reddit = makeTarget("Reddit")
        try store.start(target: instagram, packId: "instagram")

        XCTAssertThrowsError(try store.start(target: reddit, packId: "reddit")) { error in
            XCTAssertEqual(error as? StudyStore.StartRefusal, .activeStudyExists,
                           "one study at a time — a StudyStore rule, never a schema constraint (0065)")
        }
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Study>()), 1,
                       "the refusal minted nothing")
    }

    /// Every live state blocks a second study — a freshly-purchased credit
    /// (0082: a $14.99 credit must never be shadowed) exactly as much as a
    /// running week or a pending closing survey.
    func testEveryLiveStateBlocksASecondStudy() throws {
        let target = makeTarget()
        let other = makeTarget("Reddit")
        let study = try store.start(target: target, packId: "instagram")

        for state in StudyState.live {
            study.state = state.rawValue
            try ctx.save()
            XCTAssertTrue(store.hasActiveStudy, "\(state) is a live state")
            XCTAssertThrowsError(try store.start(target: other, packId: "reddit"),
                                 "\(state) must refuse a second study")
        }
    }

    func testStartAllowedOnceTheStudyLeavesItsLiveStates() throws {
        let target = makeTarget()
        let study = try store.start(target: target, packId: "instagram")

        for state in [StudyState.reportReady, .archived] {
            study.state = state.rawValue
            try ctx.save()
            XCTAssertFalse(store.hasActiveStudy, "\(state) is history, not a live study")
        }

        let second = try store.start(target: target, packId: "instagram", weekIndex: 2)
        XCTAssertEqual(second.weekIndex, 2, "the repeat study starts cleanly")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Study>()), 2,
                       "history accumulates; nothing is deleted")
    }

    /// If a bug ever leaves two live rows, the store must still answer
    /// deterministically: the newest `createdAt` wins.
    func testNewestLiveRowWinsWhenABugLeavesTwo() throws {
        let target = makeTarget()
        let older = Study(packId: "instagram", state: .active)
        ctx.insert(older)
        older.target = target
        older.createdAt = Date(timeIntervalSince1970: 1_755_000_000)
        let newer = Study(packId: "instagram", state: .active)
        ctx.insert(newer)
        newer.target = target
        newer.createdAt = Date(timeIntervalSince1970: 1_755_500_000)
        try ctx.save()

        XCTAssertEqual(store.activeStudy?.id, newer.id, "newest live row wins, always")
    }

    // MARK: - The seam predicate's four answers (0082 finding 1)

    func testScopeIsNoStudyWhenNothingIsLive() throws {
        let target = makeTarget()
        XCTAssertEqual(store.scope(forTarget: target.id, at: Date()), .noStudy,
                       "an empty store is browse mode")

        let archived = Study(packId: "instagram", state: .archived)
        ctx.insert(archived)
        archived.target = target
        try ctx.save()
        XCTAssertEqual(store.scope(forTarget: target.id, at: Date()), .noStudy,
                       "a store with only finished studies is browse mode too")
    }

    func testScopeIsOtherAppForAFireOffTheStudiedTarget() throws {
        let instagram = makeTarget("Instagram")
        let reddit = makeTarget("Reddit")
        try makeActiveStudy(for: instagram)

        XCTAssertEqual(store.scope(forTarget: reddit.id, at: Date()), .otherApp)
    }

    func testScopeIsActiveInsideTheStudiedWeek() throws {
        let instagram = makeTarget("Instagram")
        try makeActiveStudy(for: instagram)

        XCTAssertEqual(store.scope(forTarget: instagram.id, at: Date()), .active,
                       "the one scope that logs")
    }

    func testScopeIsEndedOutsideTheWindow() throws {
        let now = Date()
        let instagram = makeTarget("Instagram")
        let study = try store.start(target: instagram, packId: "instagram")
        study.state = StudyState.closingDue.rawValue
        study.startsAt = now.addingTimeInterval(-8 * 86_400)
        study.endsAt = now.addingTimeInterval(-86_400)
        try ctx.save()

        XCTAssertEqual(store.scope(forTarget: instagram.id, at: now), .ended,
                       "day 8+: the automation fires forever, the mirror stays down")
    }

    /// The window is half-open and unset dates cover nothing: before day 0 —
    /// purchased, configured, or mid-setup — the studied app does not
    /// intercept either (0082: no logging outside the watched week).
    func testTheWindowIsHalfOpenAndUnsetDatesCoverNothing() throws {
        let now = Date()
        let instagram = makeTarget("Instagram")
        let study = try store.start(target: instagram, packId: "instagram")

        XCTAssertEqual(store.scope(forTarget: instagram.id, at: now), .ended,
                       "a purchased study with no window yet does not log")

        study.state = StudyState.active.rawValue
        study.startsAt = now
        study.endsAt = now.addingTimeInterval(7 * 86_400)
        try ctx.save()
        XCTAssertTrue(study.covers(study.startsAt!), "day 0's first instant is inside")
        XCTAssertFalse(study.covers(study.endsAt!),
                       "the closing instant belongs to nobody — the TrackingPeriod rule")
        XCTAssertEqual(store.scope(forTarget: instagram.id, at: study.endsAt!), .ended)
    }

    // MARK: - The transitional seam rule (0083 WP2; Wave 3 deletes it)

    func testSeamAdmitsEverythingWhileNoStudyRowExists() throws {
        let target = makeTarget()
        XCTAssertFalse(store.containsAnyStudy)
        XCTAssertTrue(store.seamAdmits(targetId: target.id),
                      "no studies ever: legacy behavior, unchanged — mirrors keep logging")
        XCTAssertTrue(store.seamAdmits(targetId: UUID()),
                      "even an unknown target falls through to the legacy checks")
    }

    func testSeamAdmitsOnlyTheActiveStudysAppOnceAnyStudyExists() throws {
        let now = Date()
        let instagram = makeTarget("Instagram")
        let reddit = makeTarget("Reddit")
        let study = try makeActiveStudy(for: instagram, now: now)

        XCTAssertTrue(store.seamAdmits(targetId: instagram.id, at: now),
                      "the studied app, inside its week: the one admitted fire")
        XCTAssertFalse(store.seamAdmits(targetId: reddit.id, at: now),
                       ".otherApp records nothing and shows nothing")
        XCTAssertFalse(store.seamAdmits(targetId: instagram.id,
                                        at: study.endsAt!.addingTimeInterval(60)),
                       ".ended records nothing and shows nothing")
    }

    /// The moment ANY study row exists — even a finished one — the legacy
    /// fallthrough is over: study-only semantics for every app, everywhere.
    func testAFinishedStudyStillEndsTheLegacyFallthrough() throws {
        let instagram = makeTarget("Instagram")
        let archived = Study(packId: "instagram", state: .archived)
        ctx.insert(archived)
        archived.target = instagram
        try ctx.save()

        XCTAssertTrue(store.containsAnyStudy)
        XCTAssertFalse(store.seamAdmits(targetId: instagram.id),
                       "between studies is browse mode: no logging anywhere (0082)")
    }
}
