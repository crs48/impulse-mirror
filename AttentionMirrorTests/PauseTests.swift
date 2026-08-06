import XCTest
import SwiftData
@testable import AttentionMirror

/// The pause + counting guards (0035): expiry math, preset boundaries, the echo
/// window, and the phrasing helper — everything that doesn't need a Shortcuts
/// automation to fire. (What CAN'T be tested here — no foregrounding while
/// paused, silent-open persistence from a background intent run, echo-window
/// sizing — is the doc's on-device validation list.)
final class PauseTests: XCTestCase {

    /// Per-app pause keys touched by a test, cleared in tearDown — this suite
    /// shares the app's real UserDefaults.
    private var pausedApps: [UUID] = []

    /// A fresh target id whose per-app pause is cleaned up automatically.
    private func appId() -> UUID {
        let id = UUID()
        pausedApps.append(id)
        return id
    }

    override func tearDown() {
        // Shares the app's real UserDefaults; leave it unarmed.
        InterceptionPause.resume()
        pausedApps.forEach { TargetPause.forget($0) }
        pausedApps = []
        super.tearDown()
    }

    // MARK: - InterceptionPause — lazy expiry, no timers

    func testPauseIsActiveUntilItsEndDateAndNotAfter() {
        let now = Date()
        let end = now.addingTimeInterval(60)
        InterceptionPause.pause(until: end)

        XCTAssertTrue(InterceptionPause.isPaused(now: now))
        XCTAssertEqual(InterceptionPause.until(now: now)!.timeIntervalSince1970,
                       end.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertFalse(InterceptionPause.isPaused(now: now.addingTimeInterval(61)),
                       "expiry is a pure date comparison — no timer, no cleanup pass")
        XCTAssertNil(InterceptionPause.until(now: now.addingTimeInterval(61)))
    }

    func testResumeClearsAnArmedPause() {
        InterceptionPause.pause(until: Date().addingTimeInterval(3600))
        XCTAssertTrue(InterceptionPause.isPaused())

        InterceptionPause.resume()
        XCTAssertFalse(InterceptionPause.isPaused())
        XCTAssertNil(InterceptionPause.until())
    }

    func testIndefinitePauseRoundTripsDistantFuture() {
        InterceptionPause.pause(until: .distantFuture)
        XCTAssertTrue(InterceptionPause.isPaused())
        // .distantFuture must survive the epoch-seconds round trip exactly, so the
        // "until I unpause" phrasing keys off it.
        XCTAssertEqual(InterceptionPause.until(), .distantFuture)
        XCTAssertEqual(PausePhrase.describe(InterceptionPause.until()!), "until you unpause")
    }

    // MARK: - PausePreset boundaries

    func testShortPresetsAddTheirIntervals() {
        let now = Date()
        XCTAssertEqual(PausePreset.debugTwoMinutes.endDate(from: now), now.addingTimeInterval(2 * 60))
        XCTAssertEqual(PausePreset.eightHours.endDate(from: now), now.addingTimeInterval(8 * 60 * 60))
        XCTAssertEqual(PausePreset.oneHour.endDate(from: now), now.addingTimeInterval(60 * 60))
        XCTAssertEqual(PausePreset.untilUnpaused.endDate(from: now), .distantFuture)
    }

    func testUntilTomorrowFromTheEveningIsNextMorningEight() {
        let cal = laCalendar()
        let evening = date(cal, y: 2026, m: 7, d: 11, h: 21)
        XCTAssertEqual(PausePreset.untilTomorrow.endDate(from: evening, calendar: cal),
                       date(cal, y: 2026, m: 7, d: 12, h: 8))
    }

    func testUntilTomorrowJustAfterMidnightIsTheComingEight() {
        // Armed at 1 AM, "tomorrow" colloquially means the morning a few hours
        // away — the do-not-disturb convention — not 31 hours out.
        let cal = laCalendar()
        let lateNight = date(cal, y: 2026, m: 7, d: 12, h: 1)
        XCTAssertEqual(PausePreset.untilTomorrow.endDate(from: lateNight, calendar: cal),
                       date(cal, y: 2026, m: 7, d: 12, h: 8))
    }

    func testUntilTomorrowAcrossSpringForwardStillLandsOnEightLocal() {
        // US DST starts 2026-03-08 (02:00 → 03:00). The end must be 8 AM local
        // wall-clock, not "N hours later".
        let cal = laCalendar()
        let beforeChange = date(cal, y: 2026, m: 3, d: 7, h: 22)
        let end = PausePreset.untilTomorrow.endDate(from: beforeChange, calendar: cal)
        let parts = cal.dateComponents([.year, .month, .day, .hour], from: end)
        XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour], [2026, 3, 8, 8])
    }


    // MARK: - InterceptionGate — the one decision every seam shares

    func testGateCooldownPreemptsPause() {
        // 0044: a fire inside the re-trigger window is the resolution of a reach — a
        // cooldown open — even while paused. The window check wins over pause.
        let id = UUID()
        RetriggerGuard.stamp(id)       // per-app cooldown window
        RetriggerGuard.stampAny()      // shared window for the all-apps path
        defer { RetriggerGuard.stamp(id, at: .distantPast); RetriggerGuard.stampAny(at: .distantPast) }
        InterceptionPause.pause(until: Date().addingTimeInterval(600))

        XCTAssertEqual(InterceptionGate.decide(targetId: id), .silent(.cooldown))
        XCTAssertEqual(InterceptionGate.decideAnyApp(), .silent(.cooldown))
    }

    func testGateCooldownWhenGuardArmedAndNotPaused() {
        let id = UUID()
        RetriggerGuard.stamp(id)
        defer { RetriggerGuard.stamp(id, at: .distantPast); RetriggerGuard.stampAny(at: .distantPast) }

        XCTAssertEqual(InterceptionGate.decide(targetId: id), .silent(.cooldown))
        XCTAssertEqual(InterceptionGate.decideAnyApp(), .silent(.cooldown))
    }

    func testGatePresentsWhenClear() {
        let id = UUID()
        RetriggerGuard.stamp(id, at: .distantPast)   // window not armed
        RetriggerGuard.stampAny(at: .distantPast)

        XCTAssertEqual(InterceptionGate.decide(targetId: id), .present)
        XCTAssertEqual(InterceptionGate.decideAnyApp(), .present)
    }

    // MARK: - Guard coexistence (the two windows are independent stores)

    func testPauseAndRetriggerWindowsCoexistIndependently() {
        // The pause window and the re-trigger window are separate UserDefaults stores;
        // arming one must not disturb the other.
        let id = UUID()
        RetriggerGuard.stamp(id)
        defer { RetriggerGuard.stamp(id, at: .distantPast) }   // read as unarmed
        InterceptionPause.pause(until: Date().addingTimeInterval(600))

        XCTAssertTrue(InterceptionPause.isPaused())
        XCTAssertFalse(RetriggerGuard.shouldReflect(id))
    }

    // MARK: - TargetPause — the same mechanism, one app wide (0064)

    func testAppPauseIsActiveUntilItsEndDateAndNotAfter() {
        let id = appId()
        let now = Date()
        TargetPause.pause(id, until: now.addingTimeInterval(60))

        XCTAssertTrue(TargetPause.isPaused(id, now: now))
        XCTAssertFalse(TargetPause.isPaused(id, now: now.addingTimeInterval(61)),
                       "expiry is a pure date comparison, exactly as the global pause")
        XCTAssertNil(TargetPause.until(id, now: now.addingTimeInterval(61)))
    }

    /// An end date already in the past is expired, never "paused forever" — the
    /// same fail-open posture `StampWindow` takes for a clock that moved.
    func testAnAppPauseEndingInThePastReadsAsExpired() {
        let id = appId()
        TargetPause.pause(id, until: Date().addingTimeInterval(-60))
        XCTAssertFalse(TargetPause.isPaused(id))
    }

    func testAppPauseIsScopedToItsOwnApp() {
        let paused = appId(), other = appId()
        TargetPause.pause(paused, until: Date().addingTimeInterval(600))

        XCTAssertTrue(TargetPause.isPaused(paused))
        XCTAssertFalse(TargetPause.isPaused(other), "one app's pause is not another's")
    }

    func testIndefiniteAppPauseRoundTripsDistantFuture() {
        let id = appId()
        TargetPause.pause(id, until: .distantFuture)
        XCTAssertEqual(TargetPause.until(id), .distantFuture)
        XCTAssertEqual(PausePhrase.describe(TargetPause.until(id)!), "until you unpause")
    }

    func testResumingAnAppClearsItsPause() {
        let id = appId()
        TargetPause.pause(id, until: Date().addingTimeInterval(600))
        TargetPause.resume(id)
        XCTAssertFalse(TargetPause.isPaused(id))
        XCTAssertNil(TargetPause.until(id))
    }

    /// Untracking an app clears its pause with the rest of its residue, so a
    /// re-tracked app never resurrects a stale one.
    func testPruneResidueClearsAnAppPause() {
        let id = appId()
        TargetPause.pause(id, until: .distantFuture)
        Target.pruneResidue(for: id)
        XCTAssertFalse(TargetPause.isPaused(id))
    }

    // MARK: - The gate with two pause scopes (0064)

    func testGateSilencesAPausedAppAndOnlyThatApp() {
        let paused = appId(), other = appId()
        RetriggerGuard.stamp(paused, at: .distantPast)
        RetriggerGuard.stamp(other, at: .distantPast)
        RetriggerGuard.stampAny(at: .distantPast)
        TargetPause.pause(paused, until: Date().addingTimeInterval(600))

        XCTAssertEqual(InterceptionGate.decide(targetId: paused), .silent(.paused))
        XCTAssertEqual(InterceptionGate.decide(targetId: other), .present,
                       "the whole point: the other mirrors keep asking")
    }

    func testGateCooldownPreemptsAnAppPause() {
        // Rule 1 still wins: an echo of a prior interception is that same reach,
        // whatever pause was armed since.
        let id = appId()
        RetriggerGuard.stamp(id)
        defer { RetriggerGuard.stamp(id, at: .distantPast); RetriggerGuard.stampAny(at: .distantPast) }
        TargetPause.pause(id, until: Date().addingTimeInterval(600))

        XCTAssertEqual(InterceptionGate.decide(targetId: id), .silent(.cooldown))
    }

    /// The all-apps action learns the app by asking, so it has no target to
    /// consult — an accepted, documented blind spot.
    func testAllAppsGateIgnoresAppPauses() {
        let id = appId()
        RetriggerGuard.stampAny(at: .distantPast)
        TargetPause.pause(id, until: .distantFuture)

        XCTAssertEqual(InterceptionGate.decideAnyApp(), .present)
    }

    /// A paused fire arms no cooldown window (0055's rule, inherited): the gate
    /// is a pure decision, so a run of opens while paused records a reach each.
    func testAnAppPausedDecisionArmsNoCooldown() {
        let id = appId()
        RetriggerGuard.stamp(id, at: .distantPast)
        TargetPause.pause(id, until: Date().addingTimeInterval(600))

        XCTAssertEqual(InterceptionGate.decide(targetId: id), .silent(.paused))
        XCTAssertTrue(RetriggerGuard.shouldReflect(id),
                      "deciding must not stamp — the window belongs to an interception")
    }

    // MARK: - The two scopes are disjunctive and never write each other

    /// The truth table from 0064: silent iff globally paused OR app-paused.
    func testScopeTruthTable() {
        let app = appId(), other = appId()
        for id in [app, other] { RetriggerGuard.stamp(id, at: .distantPast) }
        let soon = Date().addingTimeInterval(600)

        // neither
        XCTAssertEqual(InterceptionGate.decide(targetId: app), .present)
        XCTAssertEqual(InterceptionGate.decide(targetId: other), .present)

        // global only — every mirror is silent
        InterceptionPause.pause(until: soon)
        XCTAssertEqual(InterceptionGate.decide(targetId: app), .silent(.paused))
        XCTAssertEqual(InterceptionGate.decide(targetId: other), .silent(.paused))

        // both — indistinguishable at the seam
        TargetPause.pause(app, until: soon)
        XCTAssertEqual(InterceptionGate.decide(targetId: app), .silent(.paused))

        // app only — the global resume leaves this app's pause standing
        InterceptionPause.resume()
        XCTAssertEqual(InterceptionGate.decide(targetId: app), .silent(.paused),
                       "resuming everything must not silently promise this app back")
        XCTAssertEqual(InterceptionGate.decide(targetId: other), .present)
    }

    func testArmingOneScopeNeverWritesTheOther() {
        let id = appId()
        TargetPause.pause(id, until: Date().addingTimeInterval(600))
        XCTAssertFalse(InterceptionPause.isPaused(), "an app pause is not a global one")

        TargetPause.resume(id)
        InterceptionPause.pause(until: Date().addingTimeInterval(600))
        XCTAssertFalse(TargetPause.isPaused(id), "a global pause is not written per app")
    }

    // MARK: - PausePhrase (copy: no em dashes, sensible day boundaries)

    func testPhraseForIndefinitePause() {
        XCTAssertEqual(PausePhrase.describe(.distantFuture), "until you unpause")
    }

    func testPhraseMentionsTomorrowAcrossADayBoundary() {
        let cal = laCalendar()
        let evening = date(cal, y: 2026, m: 7, d: 11, h: 21)
        let end = date(cal, y: 2026, m: 7, d: 12, h: 8)
        let phrase = PausePhrase.describe(end, now: evening, calendar: cal)
        XCTAssertTrue(phrase.hasPrefix("until tomorrow at "), "got: \(phrase)")
    }

    func testPhraseOmitsTheDayWithinToday() {
        let cal = laCalendar()
        let now = date(cal, y: 2026, m: 7, d: 11, h: 14)
        let end = date(cal, y: 2026, m: 7, d: 11, h: 15)
        let phrase = PausePhrase.describe(end, now: now, calendar: cal)
        XCTAssertTrue(phrase.hasPrefix("until "), "got: \(phrase)")
        XCTAssertFalse(phrase.contains("tomorrow"))
    }

    // MARK: - Copy: every pause surface promises the counting continues (0064)

    /// Pause silences the interception interface, never the tracking. A surface
    /// that drops this sentence is the bug the caption exists to prevent.
    func testEveryPauseDescriptionSaysReachesAreStillCounted() {
        let surfaces = [PausePhrase.stillCountedNote,
                        PausePhrase.globalSheetNote,
                        PausePhrase.appSheetNote("Instagram")]
        for copy in surfaces {
            XCTAssertTrue(copy.lowercased().contains("still counted"),
                          "pause copy must say the counting continues: \(copy)")
        }
    }

    func testPerAppCopyNamesTheApp() {
        XCTAssertTrue(PausePhrase.appSheetNote("Instagram").contains("Instagram"))
        XCTAssertEqual(PausePhrase.appSheetTitle("Instagram"), "Pause Instagram")
        XCTAssertEqual(PausePhrase.pauseAppMenuItem("Instagram"), "Pause Instagram…")
    }

    /// The count survives the pause label: "still counted" has to be visible on
    /// the row, not just promised in a drawer the user has closed.
    func testPausedRowKeepsItsCount() {
        XCTAssertEqual(PausePhrase.pausedRowDetail(count: "3 today"), "Paused · 3 today")
    }

    /// No em dashes in user-facing copy (the repo's standing rule).
    func testPauseCopyAvoidsEmDashes() {
        for copy in [PausePhrase.stillCountedNote, PausePhrase.globalSheetNote,
                     PausePhrase.appSheetNote("Maps"), PausePhrase.appSheetTitle("Maps"),
                     PausePhrase.pauseAppMenuItem("Maps")] {
            XCTAssertFalse(copy.contains("\u{2014}"), "em dash in: \(copy)")
        }
    }

    // 0059 — `testSelfOpenIsOneShot` sat here, guarding the one-shot window that the
    // custom-app form's "Test return" armed. Its subject is deleted, and a test that
    // outlives its production code defends the remnant rather than the behaviour.

    // MARK: - Reaches (0045, slimmed 0054)

    @MainActor
    private func makeContext() -> ModelContext {
        // The explicit Schema + ModelConfiguration(schema:) pattern, same as every
        // other test suite. (The variadic ModelContainer(for:) + schema-less config
        // trapped inside SwiftData on the first insert.)
        let schema = Schema([Reach.self, Target.self, WebTarget.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    /// Insert a reach and return it.
    @MainActor
    @discardableResult
    private func reach(_ ctx: ModelContext, surface: String = "appIntent",
                       intercepted: Bool = true) -> Reach {
        let r = Reach(at: Date(), surface: surface, intercepted: intercepted)
        ctx.insert(r)
        return r
    }

    /// Every reach counts, intercepted or paused (0054: no opens dimension).
    @MainActor
    func testReachesPartition() {
        let ctx = makeContext()
        reach(ctx, intercepted: true)     // interception
        reach(ctx, intercepted: true)     // interception
        reach(ctx, intercepted: false)    // paused: still a reach
        try? ctx.save()

        let all = (try? ctx.fetch(FetchDescriptor<Reach>())) ?? []
        XCTAssertEqual(MirrorStats.reaches(all).count, 3, "all three are reaches")
        XCTAssertEqual(MirrorStats.dailySeries(MirrorStats.reaches(all), days: 1).last!.total, 3)
    }

    /// A manual reflection (started from the mirror, not by reaching) is journaling —
    /// never a reach (0054).
    @MainActor
    func testManualSessionsNeverCount() {
        let ctx = makeContext()
        reach(ctx, surface: Surface.manual.rawValue)                      // journaling → excluded
        reach(ctx, surface: Surface.manual.rawValue)                      // journaling → excluded
        let realReach = reach(ctx, surface: "appIntent")         // a real reach
        try? ctx.save()

        let all = (try? ctx.fetch(FetchDescriptor<Reach>())) ?? []
        let reaches = MirrorStats.reaches(all)
        XCTAssertEqual(reaches.count, 1, "manual sessions are journaling, not reaches")
        XCTAssertTrue(reaches.contains { $0.id == realReach.id })
    }

    // MARK: - Clock skew

    /// A stamp in the future (the clock moved backward since we wrote it) must not read
    /// as "inside the window". Without a lower bound the elapsed time is negative, every
    /// fire looks recent, and the app silently stops reflecting AND stops counting until
    /// the clock catches up.
    func testAStampInTheFutureIsTreatedAsStaleNotRecent() {
        let id = UUID()
        let now = Date()
        RetriggerGuard.stamp(id, at: now.addingTimeInterval(3_600))   // clock jumped back an hour
        defer { RetriggerGuard.stamp(id, at: .distantPast) }
        XCTAssertTrue(RetriggerGuard.shouldReflect(id, now: now),
                      "a future stamp must not suppress the reflection forever")
    }

    // MARK: - Helpers

    private func laCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return cal
    }

    private func date(_ cal: Calendar, y: Int, m: Int, d: Int, h: Int, min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
}
