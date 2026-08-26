import XCTest
import SwiftData
@testable import ImpulseMirror

/// Removing a mirror (0076): what survives, what stops, and what a removed app
/// is allowed to keep feeding.
///
/// Since the WP9 cutover the seams no longer consult `isTracked` at all —
/// `StudyStore.seamAdmits` (study-only, unconditional) decides everything,
/// and `StudySeamTests` below pins that. What this first class still pins is
/// the store-level contract removal promises — the tombstone, the residue
/// sweep — and what the weekly review may still say about a removed app.
@MainActor
final class RemovalTests: XCTestCase {

    private func makeContext() -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    /// The act itself, exactly as `TrackedAppsView`'s untrack performs it
    /// (the one removal surface left since the multi-mirror home went, 0083
    /// WP9). Duplicated rather than called because the view needs an
    /// environment; if these lines ever diverge from the view's, this test
    /// is the alarm.
    private func remove(_ target: Target, in ctx: ModelContext) {
        target.isTracked = false
        Target.pruneResidue(for: target.id)
        try? ctx.save()
    }

    // MARK: What survives

    /// The tombstone contract (0076). Removal keeps the row so a Shortcuts
    /// automation pinned to this UUID still resolves — deleting it instead
    /// would answer every fire with the incomplete-setup screen — and keeps
    /// every reach so re-adding restores the history.
    func testRemovalKeepsTheRowItsIdAndEveryReach() throws {
        let ctx = makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 0)
        ctx.insert(target)
        let id = target.id
        for i in 0..<5 {
            ctx.insert(Reach(target: target,
                             at: Date().addingTimeInterval(-Double(i + 1) * 3_600),
                             surface: Surface.appIntent.rawValue, intercepted: true,
                             reflection: i == 0 ? "just checking" : nil))
        }
        try ctx.save()

        remove(target, in: ctx)

        let targets = try ctx.fetch(FetchDescriptor<Target>())
        XCTAssertEqual(targets.count, 1, "removal must never delete the row")
        XCTAssertEqual(targets.first?.id, id, "the UUID is a permanent public identifier")
        XCTAssertFalse(targets.first?.isTracked ?? true)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Reach>()).count, 5,
                       "nothing is destroyed: there is no delete verb (0076 §F)")
    }

    /// Re-adding is the whole reason removal is soft: the words come back, and
    /// the automation never had to be rebuilt because the id never moved.
    func testReAddingRestoresTheHistory() throws {
        let ctx = makeContext()
        let target = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)
        ctx.insert(Reach(target: target, at: Date(), surface: Surface.appIntent.rawValue,
                         intercepted: true, reflection: "bored"))
        try ctx.save()
        let id = target.id

        remove(target, in: ctx)
        target.isTracked = true
        try ctx.save()

        let restored = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Target>()).first)
        XCTAssertEqual(restored.id, id)
        XCTAssertEqual(restored.reaches.count, 1)
        XCTAssertEqual(restored.reaches.first?.reflection, "bored")
    }

    // MARK: What is cleared

    /// A removed app must not resurrect a stale pause, cooldown stamp or
    /// "working" marker when it comes back. (`PauseTests` pins the pause half of
    /// this from the other direction; this is the whole-residue statement.)
    func testRemovalClearsTheAppsResidue() throws {
        let ctx = makeContext()
        let target = Target(displayName: "Slack", urlScheme: "slack", sortOrder: 0)
        ctx.insert(target)
        try ctx.save()
        let id = target.id
        defer { Target.pruneResidue(for: id) }

        TargetPause.pause(id, until: .distantFuture)
        RetriggerGuard.stamp(id)
        AutomationVerification.recordFired(targetId: id)

        remove(target, in: ctx)

        XCTAssertFalse(TargetPause.isPaused(id), "a re-added app must not wake up silenced")
        XCTAssertTrue(RetriggerGuard.shouldReflect(id), "the cooldown window goes with the app")
        XCTAssertFalse(AutomationVerification.hasFired(targetId: id),
                       "re-tracking legitimately starts back at Test")
    }

    // MARK: What stops flowing

    /// What removal does to the weekly review, after the 0077 review corrected
    /// it. The app's reaches STAY — they happened while we were watching, and
    /// dropping them retroactively could pull the week under the evidence floor
    /// and silence the review for every other app. Its words stop going to the
    /// writer, which is the actual 0066 rule: text the user can neither see nor
    /// remove.
    func testARemovedAppKeepsItsCountsAndLosesItsWords() throws {
        let ctx = makeContext()
        let now = Date()
        let kept = Target(displayName: "Instagram", urlScheme: "instagram", sortOrder: 0)
        let removed = Target(displayName: "Reddit", urlScheme: "reddit", sortOrder: 1)
        ctx.insert(kept)
        ctx.insert(removed)
        kept.beginObserving(at: Date(timeIntervalSince1970: 1_700_000_000), in: ctx)
        removed.beginObserving(at: Date(timeIntervalSince1970: 1_700_000_000), in: ctx)

        for i in 0..<12 {
            let at = now.addingTimeInterval(-Double(i + 1) * 3_600)
            ctx.insert(Reach(target: kept, at: at, surface: Surface.appIntent.rawValue,
                             intercepted: true, reflection: i == 0 ? "habit" : nil))
            ctx.insert(Reach(target: removed, at: at, surface: Surface.appIntent.rawValue,
                             intercepted: true, reflection: i == 0 ? "avoiding the email" : nil))
        }
        try ctx.save()

        let before = try XCTUnwrap(try RealWeekDigest.build(ctx: ctx, now: now))
        XCTAssertTrue(before.reachLog?.contains { $0.contains("avoiding the email") } ?? false,
                      "precondition: the words are in the log while it is tracked")

        removed.isTracked = false
        removed.endObserving(at: now)
        try ctx.save()

        let after = try XCTUnwrap(try RealWeekDigest.build(ctx: ctx, now: now))
        XCTAssertTrue(after.apps.contains { $0.app == "Reddit" },
                      "the reaches happened while we were watching, so they still count")
        XCTAssertEqual(after.totalReaches, before.totalReaches,
                       "and the week's total does not move under the evidence floor")
        XCTAssertFalse((after.reachLog ?? []).contains { $0.contains("avoiding the email") },
                       "but its words stop reaching the writer")
        XCTAssertFalse(after.quotable.contains { $0.contains("avoiding the email") },
                       "nor as a quotable answer")
    }

    /// The counting half of "we should not be tracking untracked apps". The
    /// seams return before recording, so a removed app's reach count is frozen
    /// at whatever it was — this pins the store-side consequence the digest test
    /// depends on.
    func testARemovedAppsReachesAreFrozenNotGrowing() throws {
        let ctx = makeContext()
        let target = Target(displayName: "X", urlScheme: "x", sortOrder: 0)
        ctx.insert(target)
        ctx.insert(Reach(target: target, at: Date(), surface: Surface.appIntent.rawValue,
                         intercepted: true, reflection: nil))
        try ctx.save()

        remove(target, in: ctx)

        // Nothing in the app writes a reach for it: the seams admit only the
        // active study's app (`StudyStore.seamAdmits`), and this store holds
        // no study at all — so no fire for it can reach `SilentOpen` or the
        // reflection router.
        let tracked = try ctx.fetch(FetchDescriptor<Target>(
            predicate: #Predicate { $0.isTracked }))
        XCTAssertTrue(tracked.isEmpty, "and the untrack itself stuck")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Reach>()).count, 1)
    }
}

/// The 0076 pattern, widened to the study scopes (0082 finding 1) and made
/// unconditional by the WP9 cutover: any fire outside the active study's
/// app-and-week is the removed-app shape — the seam returns having shown and
/// recorded NOTHING, and with no study at all that means every fire. Like
/// `RemovalTests` above, the real seams are not driven here (they read the
/// app's shared singletons and foreground); what is pinned is the store-side
/// contract every seam now shares, via the same guard sequence each
/// performs. The sequence is duplicated rather than called for the same
/// reason `remove(_:in:)` is above — if it ever diverges from the seams',
/// this test is the alarm.
@MainActor
final class StudySeamTests: XCTestCase {

    private var ctx: ModelContext!
    private var studyStore: StudyStore!

    override func setUp() {
        super.setUp()
        let schema = Schema(versionedSchema: StudySchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        ctx = ModelContext(container)
        studyStore = StudyStore(context: ctx)
    }

    /// The seam sequence as every seam performs it since 0083 WP9 — the App
    /// Intent, the deep-link router, and the Mac activation observer alike:
    /// the study-scope consult, alone and unconditional, and only then may
    /// anything be recorded. (The 0076 `isTracked` check died with the
    /// multi-mirror home: the study row is the whole authority.) The
    /// recording stand-in is a plain interception reach; which branch of the
    /// gate would fire is irrelevant to what this class pins, namely that the
    /// guard lets NOTHING through.
    private func fire(_ target: Target, at now: Date = Date()) throws {
        guard studyStore.seamAdmits(targetId: target.id, at: now) else { return }  // 0083 WP9
        ctx.insert(Reach(target: target, at: now,
                         surface: Surface.appIntent.rawValue, intercepted: true))
        try ctx.save()
    }

    private func reachCount() throws -> Int {
        try ctx.fetchCount(FetchDescriptor<Reach>())
    }

    /// With an active study for app A: app B's automation fires forever (the
    /// user's Shortcuts survive every pivot), and every one of those fires
    /// must leave the store untouched — no reach, no counter, nothing.
    func testDuringAStudyAnotherAppsFireRecordsNothing() throws {
        let now = Date()
        let instagram = Target(displayName: "Instagram", urlScheme: "instagram://")
        let reddit = Target(displayName: "Reddit", urlScheme: "reddit://")
        ctx.insert(instagram)
        ctx.insert(reddit)
        let study = try studyStore.start(target: instagram, packId: "instagram")
        study.state = StudyState.active.rawValue
        study.startsAt = now.addingTimeInterval(-86_400)
        study.endsAt = now.addingTimeInterval(6 * 86_400)
        try ctx.save()

        try fire(reddit, at: now)
        XCTAssertEqual(try reachCount(), 0,
                       "app B is .otherApp: pass through, record nothing (0076 semantics)")

        try fire(instagram, at: now)
        XCTAssertEqual(try reachCount(), 1,
                       "the studied app, inside its week, still records")
    }

    /// After `endsAt` the studied app's own automation keeps firing — the app
    /// cannot remove it — and records nothing. The only mention is the
    /// study-complete card inside the app (0082 finding 2), never a row.
    func testAfterTheStudyEndsItsOwnFireRecordsNothing() throws {
        let now = Date()
        let instagram = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(instagram)
        let study = try studyStore.start(target: instagram, packId: "instagram")
        study.state = StudyState.closingDue.rawValue
        study.startsAt = now.addingTimeInterval(-8 * 86_400)
        study.endsAt = now.addingTimeInterval(-86_400)
        try ctx.save()

        try fire(instagram, at: now)
        XCTAssertEqual(try reachCount(), 0,
                       "day 8+: hand back immediately — no screen, no Reach, no counter")
    }

    /// Study-only, unconditionally (0083 WP9 — the WP2 fallthrough is gone):
    /// with no study ever, NOTHING records. Tracked or untracked makes no
    /// difference any more — outside a study there is no logging anywhere
    /// (0082's decision, asserted on the store, not the UI).
    func testWithNoStudyEverTheSeamsRecordNothing() throws {
        let tracked = Target(displayName: "Instagram", urlScheme: "instagram://")
        let removed = Target(displayName: "Reddit", urlScheme: "reddit://", isTracked: false)
        ctx.insert(tracked)
        ctx.insert(removed)
        try ctx.save()

        try fire(tracked)
        try fire(removed)
        XCTAssertEqual(try reachCount(), 0,
                       "no study ever: no reach, no counter, nothing (0082)")
    }

    /// The same silence between studies: an archived study admits no one,
    /// its own app included — browse mode logs nothing.
    func testBetweenStudiesTheSeamsRecordNothing() throws {
        let instagram = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(instagram)
        let done = Study(packId: "instagram", state: .archived)
        ctx.insert(done)
        done.target = instagram
        try ctx.save()

        try fire(instagram)
        XCTAssertEqual(try reachCount(), 0,
                       "between studies is browse mode: no logging anywhere")
    }
}
