import XCTest
import SwiftData
@testable import ImpulseMirror

/// Removing a mirror (0076): what survives, what stops, and what a removed app
/// is allowed to keep feeding.
///
/// The two seams that had the hole — `ReflectBeforeOpeningIntent.perform()` and
/// `DeepLinkRouter.handle` — are NOT exercised here: both read
/// `TargetStore.shared`, which is wired to the app's real `AppDatabase` and
/// takes no injected context, and the intent additionally foregrounds. Their
/// check is one line each against the same flag this file pins, and the
/// behaviour they produce is on the doc's on-device validation list ("open a
/// removed app with its automation still installed"). What is tested here is
/// everything reachable without a device: the store-level contract removal
/// promises, and what the weekly review may still say about a removed app.
/// wire.
@MainActor
final class RemovalTests: XCTestCase {

    private func makeContext() -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    /// The act itself, exactly as `MirrorView.remove()` performs it. Duplicated
    /// rather than called because the view needs an environment; if these three
    /// lines ever diverge from the view's, this test is the alarm.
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
    /// this from the other direction, and `ScreenCooldownTests` everything the
    /// screen cooldown keeps, 0094; this is the whole-residue statement.)
    func testRemovalClearsTheAppsResidue() throws {
        let ctx = makeContext()
        let target = Target(displayName: "Slack", urlScheme: "slack", sortOrder: 0)
        ctx.insert(target)
        try ctx.save()
        let id = target.id
        defer { Target.pruneResidue(for: id) }

        TargetPause.pause(id, until: .distantFuture)
        RetriggerGuard.stamp(id)
        ScreenCooldown.stamp(id)
        AutomationVerification.recordFired(targetId: id)

        remove(target, in: ctx)

        XCTAssertFalse(TargetPause.isPaused(id), "a re-added app must not wake up silenced")
        XCTAssertTrue(RetriggerGuard.shouldReflect(id), "the cooldown window goes with the app")
        XCTAssertFalse(ScreenCooldown.isCooling(id), "and so does the longer one")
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

        // Nothing in the app writes a reach for an untracked target; the seams
        // check `isTracked` before `SilentOpen` or the reflection router can run.
        let tracked = try ctx.fetch(FetchDescriptor<Target>(
            predicate: #Predicate { $0.isTracked }))
        XCTAssertTrue(tracked.isEmpty, "no seam can find it to attribute a reach to")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Reach>()).count, 1)
    }
}
