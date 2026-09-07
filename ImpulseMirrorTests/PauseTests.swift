import XCTest
import SwiftData
@testable import ImpulseMirror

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
        RetriggerGuard.stamp(id)       // also arms the shared any-window
        defer { RetriggerGuard.stamp(id, at: .distantPast); RetriggerGuard.stampAny(at: .distantPast) }
        InterceptionPause.pause(until: Date().addingTimeInterval(600))

        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .screen,
                                                       notificationsAllowed: false), .silent(.cooldown))
    }

    func testGateCooldownWhenGuardArmedAndNotPaused() {
        let id = UUID()
        RetriggerGuard.stamp(id)
        defer { RetriggerGuard.stamp(id, at: .distantPast); RetriggerGuard.stampAny(at: .distantPast) }

        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .screen,
                                                       notificationsAllowed: false), .silent(.cooldown))
    }

    func testGatePresentsWhenClear() {
        let id = UUID()
        RetriggerGuard.stamp(id, at: .distantPast)   // window not armed

        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .screen,
                                                       notificationsAllowed: false), .present)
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

        XCTAssertEqual(InterceptionGate.decide(targetId: paused, style: .screen,
                                                       notificationsAllowed: false), .silent(.paused))
        XCTAssertEqual(InterceptionGate.decide(targetId: other, style: .screen,
                                                       notificationsAllowed: false), .present,
                       "the whole point: the other mirrors keep asking")
    }

    func testGateCooldownPreemptsAnAppPause() {
        // Rule 1 still wins: an echo of a prior interception is that same reach,
        // whatever pause was armed since.
        let id = appId()
        RetriggerGuard.stamp(id)
        defer { RetriggerGuard.stamp(id, at: .distantPast); RetriggerGuard.stampAny(at: .distantPast) }
        TargetPause.pause(id, until: Date().addingTimeInterval(600))

        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .screen,
                                                       notificationsAllowed: false), .silent(.cooldown))
    }

    // The all-apps blind spot this feature had to accept — a paused app still
    // raising the ask sheet — died with the all-apps action itself (0064's
    // retirement). `decideAnyApp` is gone, so the test that guarded the trade
    // is gone with it: every remaining seam knows its target.

    /// A paused fire arms no cooldown window (0055's rule, inherited): the gate
    /// is a pure decision, so a run of opens while paused records a reach each.
    func testAnAppPausedDecisionArmsNoCooldown() {
        let id = appId()
        RetriggerGuard.stamp(id, at: .distantPast)
        TargetPause.pause(id, until: Date().addingTimeInterval(600))

        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .screen,
                                                       notificationsAllowed: false), .silent(.paused))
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
        XCTAssertEqual(InterceptionGate.decide(targetId: app, style: .screen,
                                                       notificationsAllowed: false), .present)
        XCTAssertEqual(InterceptionGate.decide(targetId: other, style: .screen,
                                                       notificationsAllowed: false), .present)

        // global only — every mirror is silent
        InterceptionPause.pause(until: soon)
        XCTAssertEqual(InterceptionGate.decide(targetId: app, style: .screen,
                                                       notificationsAllowed: false), .silent(.paused))
        XCTAssertEqual(InterceptionGate.decide(targetId: other, style: .screen,
                                                       notificationsAllowed: false), .silent(.paused))

        // both — indistinguishable at the seam
        TargetPause.pause(app, until: soon)
        XCTAssertEqual(InterceptionGate.decide(targetId: app, style: .screen,
                                                       notificationsAllowed: false), .silent(.paused))

        // app only — the global resume leaves this app's pause standing
        InterceptionPause.resume()
        XCTAssertEqual(InterceptionGate.decide(targetId: app, style: .screen,
                                                       notificationsAllowed: false), .silent(.paused),
                       "resuming everything must not silently promise this app back")
        XCTAssertEqual(InterceptionGate.decide(targetId: other, style: .screen,
                                                       notificationsAllowed: false), .present)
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

    // MARK: - Copy: every pause surface promises the counting continues (0067)

    /// Pause silences the interception interface, never the tracking. Both
    /// scopes have to make that promise (0067 gave the note a per-app variant;
    /// before that it was one string, after the sheet forked its own copy once
    /// and 0066 pulled it back). Neither may quietly drop half of it.
    func testThePauseNoteSaysTheCountingContinues() {
        for copy in [PausePhrase.stillCountedNote().lowercased(),
                     PausePhrase.stillCountedNote(app: "Reddit").lowercased()] {
            XCTAssertTrue(copy.contains("count"),
                          "pause copy must say the counting continues: \(copy)")
            XCTAssertTrue(copy.contains("without prompting for reflection"),
                          "and that the asking stops, naming what was asked: \(copy)")
        }
    }

    /// The per-app note speaks about the app, not "your apps" — a drawer titled
    /// "Pause Reddit Reflections" explaining what happens to apps in general
    /// read as boilerplate under a specific heading.
    func testThePerAppNoteNamesTheApp() {
        let copy = PausePhrase.stillCountedNote(app: "Reddit")
        XCTAssertTrue(copy.contains("Reddit"), "got: \(copy)")
        XCTAssertFalse(copy.lowercased().contains("apps open"),
                       "the per-app note must not fall back to the general subject: \(copy)")
    }

    /// The scope resolver both surfaces go through, so a new caller can't pick
    /// the wrong title for its scope.
    func testSheetTitleFollowsItsScope() {
        XCTAssertEqual(PausePhrase.sheetTitle(app: nil), PausePhrase.globalSheetTitle)
        XCTAssertEqual(PausePhrase.sheetTitle(app: "Reddit"), "Pause Reddit Reflections")
    }

    func testPerAppCopyNamesTheApp() {
        XCTAssertEqual(PausePhrase.appSheetTitle("Instagram"), "Pause Instagram Reflections")
        XCTAssertEqual(PausePhrase.pauseAppMenuItem("Instagram"), "Pause Instagram…")
        XCTAssertEqual(PausePhrase.globalSheetTitle, "Pause All Reflections",
                       "the global scope names the thing paused and its breadth (0090)")
    }

    /// A paused row says the one word (0067). The count used to ride along so
    /// "still counted" was visible without opening anything; Ananta cut it,
    /// leaving the promise to the pause sheet and the banner.
    func testPausedRowSaysOnlyPaused() {
        XCTAssertEqual(PausePhrase.pausedRowDetail, "Paused")
    }

    /// No em dashes in user-facing copy (the repo's standing rule).
    func testPauseCopyAvoidsEmDashes() {
        for copy in [PausePhrase.stillCountedNote(),
                     PausePhrase.stillCountedNote(app: "Maps"),
                     PausePhrase.globalSheetTitle,
                     PausePhrase.appSheetTitle("Maps"),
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
        let schema = Schema(versionedSchema: SchemaV5.self)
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
