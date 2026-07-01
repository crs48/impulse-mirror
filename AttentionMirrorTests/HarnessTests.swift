import XCTest
import SwiftData
@testable import AttentionMirror

/// The pull-out harness (0029): the logic behind arming, snoozing, reconciling, and
/// reflecting adherence — everything that doesn't need a real notification to fire or
/// a device to render the Live Activity.
@MainActor
final class HarnessTests: XCTestCase {

    /// A throwaway in-memory store so tests never touch the app's real database.
    private func makeContext() -> ModelContext {
        let schema = Schema([HarnessSession.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    // MARK: Reconciliation — an un-acted pull-out becomes "ignored" (data, not a nag)

    func testReconcileMarksPastDueAsIgnored() {
        let ctx = makeContext()
        let past = HarnessSession(targetId: UUID(), targetName: "Instagram", plannedSeconds: 600)
        past.armedAt = Date().addingTimeInterval(-3600)          // fired ~50 min ago, untouched
        let future = HarnessSession(targetId: UUID(), targetName: "YouTube", plannedSeconds: 600)
        ctx.insert(past); ctx.insert(future); try? ctx.save()

        HarnessScheduler.reconcileExpired(context: ctx)

        XCTAssertEqual(past.outcome, HarnessOutcome.ignored)
        XCTAssertNotNil(past.firedAt, "an ignored pull-out still records when it would have fired")
        XCTAssertEqual(future.outcome, HarnessOutcome.armed, "a not-yet-due harness is left alone")
    }

    func testReconcileLeavesResolvedSessionsAlone() {
        let ctx = makeContext()
        let done = HarnessSession(targetId: UUID(), targetName: "X", plannedSeconds: 60)
        done.armedAt = Date().addingTimeInterval(-3600)
        done.outcome = HarnessOutcome.done
        ctx.insert(done); try? ctx.save()

        HarnessScheduler.reconcileExpired(context: ctx)
        XCTAssertEqual(done.outcome, HarnessOutcome.done, "a resolved outcome is never overwritten")
    }

    // MARK: Snooze — "+10 more" resolves this one and arms a fresh, deeper session

    func testSnoozeResolvesOldAndArmsNewWithIncrementedCount() {
        let ctx = makeContext()
        let s = HarnessSession(targetId: UUID(), targetName: "TikTok", plannedSeconds: 600)
        ctx.insert(s); try? ctx.save()

        HarnessScheduler.snooze(sessionId: s.id, context: ctx)

        XCTAssertEqual(s.outcome, HarnessOutcome.snoozed)
        XCTAssertNotNil(s.firedAt)
        let all = (try? ctx.fetch(FetchDescriptor<HarnessSession>())) ?? []
        XCTAssertEqual(all.count, 2, "snooze arms a fresh session")
        let fresh = all.first { $0.outcome == HarnessOutcome.armed }
        XCTAssertEqual(fresh?.snoozeCount, 1, "the new session carries the snooze depth forward")
        XCTAssertEqual(fresh?.plannedSeconds, HarnessScheduler.snoozeMinutes * 60)
    }

    // MARK: Adherence bucketing for the mirror — surfacing is the win

    func testAdherenceBucketing() {
        XCTAssertTrue(HarnessOutcome.surfaced(HarnessOutcome.done))
        XCTAssertTrue(HarnessOutcome.surfaced(HarnessOutcome.wentBackIn))
        XCTAssertFalse(HarnessOutcome.surfaced(HarnessOutcome.ignored))
        XCTAssertFalse(HarnessOutcome.surfaced(HarnessOutcome.snoozed))
    }

    // MARK: The old "A timer" dead end now arms a harness

    func testYouTubeATimerRoutesToHarnessArm() {
        let tree = DialogueCatalog.tree(id: "youtube.bored.timeSink")!
        let aTimer = tree.node("quick")?.choices.first { $0.label == "A timer" }
        XCTAssertEqual(aTimer?.next, "armTimer", "\"A timer\" no longer dead-ends")
        XCTAssertEqual(tree.node("armTimer")?.probe, HarnessScheduler.armModuleId)
        XCTAssertTrue(DialogueCatalog.actionModuleIds.contains(HarnessScheduler.armModuleId),
                      "the action module is exempt from the probe-existence lint")
    }

    // MARK: Off by default

    func testFeatureDefaultsOff() {
        XCTAssertFalse(HarnessSettings.shared.enabled, "the harness is opt-in")
        XCTAssertTrue(HarnessSettings.shared.timeSensitive, "break-through-Focus defaults on")
    }

    // MARK: Quiet hours only defers when opted in

    func testEffectiveSecondsUnchangedWhenQuietHoursOff() {
        HarnessSettings.shared.respectQuietHours = false
        let box = 10 * 60
        XCTAssertEqual(HarnessScheduler.effectiveSeconds(requested: box), box)
    }

    func testEffectiveSecondsDefersOvernightWhenOptedIn() {
        guard QuietHours.isNow else {
            // Only meaningful during quiet hours; the toggle is inert by day.
            HarnessSettings.shared.respectQuietHours = true
            XCTAssertEqual(HarnessScheduler.effectiveSeconds(requested: 600), 600)
            HarnessSettings.shared.respectQuietHours = false
            return
        }
        HarnessSettings.shared.respectQuietHours = true
        XCTAssertGreaterThan(HarnessScheduler.effectiveSeconds(requested: 600), 600,
                             "an overnight pull-out is held until morning")
        HarnessSettings.shared.respectQuietHours = false
    }

    // MARK: Duration memory — the common case is one tap

    func testRemembersLastDurationPerApp() {
        let id = UUID()
        XCTAssertNil(HarnessSettings.shared.lastMinutes(for: id))
        HarnessSettings.shared.rememberMinutes(15, for: id)
        XCTAssertEqual(HarnessSettings.shared.lastMinutes(for: id), 15)
        XCTAssertEqual(HarnessSettings.shared.suggestedMinutes(for: id), 15)
    }
}
