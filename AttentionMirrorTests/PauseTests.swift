import XCTest
import SwiftData
@testable import AttentionMirror

/// The pause + counting guards (0035): expiry math, preset boundaries, the echo
/// window, and the phrasing helper — everything that doesn't need a Shortcuts
/// automation to fire. (What CAN'T be tested here — no foregrounding while
/// paused, silent-open persistence from a background intent run, echo-window
/// sizing — is the doc's on-device validation list.)
final class PauseTests: XCTestCase {

    override func tearDown() {
        // Shares the app's real UserDefaults; leave it unarmed.
        InterceptionPause.resume()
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
        // 0038: a fire inside the re-trigger window is the resolution of a reach — a
        // cooldown open — even while paused. The window check wins over pause.
        let id = UUID()
        RetriggerGuard.stamp(id)       // per-app cooldown window
        RetriggerGuard.stampAny()      // shared window for the all-apps path
        defer { RetriggerGuard.stamp(id, at: .distantPast); RetriggerGuard.stampAny(at: .distantPast) }
        InterceptionPause.pause(until: Date().addingTimeInterval(600))

        XCTAssertEqual(InterceptionGate.decide(targetId: id), .silent(Outcome.cooldown))
        XCTAssertEqual(InterceptionGate.decideAnyApp(), .silent(Outcome.cooldown))
    }

    func testGateCooldownWhenGuardArmedAndNotPaused() {
        let id = UUID()
        RetriggerGuard.stamp(id)
        defer { RetriggerGuard.stamp(id, at: .distantPast); RetriggerGuard.stampAny(at: .distantPast) }

        XCTAssertEqual(InterceptionGate.decide(targetId: id), .silent(Outcome.cooldown))
        XCTAssertEqual(InterceptionGate.decideAnyApp(), .silent(Outcome.cooldown))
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

    // MARK: - SelfOpen guard (0038: our own "Test return" launch isn't a reach)

    func testSelfOpenIsOneShot() {
        SelfOpen.mark()
        XCTAssertTrue(SelfOpen.consumeIfActive(), "the fire our launch provokes is swallowed")
        XCTAssertFalse(SelfOpen.consumeIfActive(), "one-shot — a genuine open right after is not")
    }

    // MARK: - Reaches and opens (0038)

    func testOpensMembership() {
        XCTAssertTrue(Outcome.opens.contains(Outcome.cooldown))
        XCTAssertTrue(Outcome.opens.contains(Outcome.paused))
        XCTAssertFalse(Outcome.opens.contains(Outcome.interception),
                       "an interception is a reach, not by itself an open")
    }

    @MainActor
    private func attempt(_ outcome: String, surface: String = "appIntent",
                         resolves: UUID? = nil) -> Attempt {
        Attempt(target: nil, reasonLabel: nil, canonicalKey: nil,
                outcome: outcome, resolvesId: resolves, startedAt: Date(), surface: surface)
    }

    /// Reaches = interceptions + paused opens; a cooldown open resolves an interception
    /// and is itself an open, not a reach. Opens = cooldown + paused.
    @MainActor
    func testReachesAndOpensPartition() {
        let intercept = attempt(Outcome.interception)
        let rows = [
            intercept,                                             // reach (open iff resolved)
            attempt(Outcome.cooldown, resolves: intercept.id),     // the open of `intercept`
            attempt(Outcome.paused),                               // reach AND open
        ]
        let reaches = MirrorStats.reaches(rows)
        XCTAssertEqual(reaches.count, 2, "interception + paused are reaches; cooldown is not")
        XCTAssertEqual(MirrorStats.opens(rows).count, 2, "cooldown + paused are opens")
        XCTAssertEqual(MirrorStats.dailySeries(reaches, days: 1).last!.total, 2)
    }

    /// A manual reflection (started from the mirror, not by reaching) counts as a reach
    /// only if an open resolved it — i.e. the user continued on to the app.
    @MainActor
    func testManualInterceptionCountsOnlyWhenResolved() {
        let journaledPutDown = attempt(Outcome.interception, surface: Surface.manual)
        let journaledOpened = attempt(Outcome.interception, surface: Surface.manual)
        let rows = [
            journaledPutDown,                                          // journaled, stayed put
            journaledOpened,                                           // journaled, then opened
            attempt(Outcome.cooldown, resolves: journaledOpened.id),   // its open
            attempt(Outcome.interception),                             // a real reach (appIntent)
        ]
        let reaches = MirrorStats.reaches(rows)
        XCTAssertEqual(reaches.count, 2, "the unresolved manual session is excluded")
        XCTAssertTrue(reaches.contains { $0 === journaledOpened })
        XCTAssertFalse(reaches.contains { $0 === journaledPutDown })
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
