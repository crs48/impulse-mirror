import XCTest
import SwiftData
@testable import AttentionMirror

/// The pause + counting guards (0035): expiry math, preset boundaries, the echo
/// window, and the phrasing helper — everything that doesn't need a Shortcuts
/// automation to fire. (What CAN'T be tested here — no foregrounding while
/// paused, silent-open persistence from a background intent run, echo-window
/// sizing — is the doc's on-device validation list.)
final class PauseTests: XCTestCase {

    private let echoId = UUID()

    override func tearDown() {
        // These enums share the app's real UserDefaults; leave them unarmed.
        // A .distantPast stamp stores a negative epoch, which reads as "never".
        InterceptionPause.resume()
        DeepLinkEcho.stamp(echoId, at: .distantPast)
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

    // MARK: - DeepLinkEcho — per-target, suppress only the immediate re-fire

    func testEchoWindowCoversJustUnderItsWidthAndNoMore() {
        let t = Date()
        DeepLinkEcho.stamp(echoId, at: t)
        XCTAssertTrue(DeepLinkEcho.isRecent(echoId, now: t.addingTimeInterval(DeepLinkEcho.window - 0.1)))
        XCTAssertFalse(DeepLinkEcho.isRecent(echoId, now: t.addingTimeInterval(DeepLinkEcho.window)),
                       "a fire past the window is a genuine open and must be logged")
    }

    func testEchoNeverStampedReadsNotRecent() {
        XCTAssertFalse(DeepLinkEcho.isRecent(UUID()), "an app we never deep-linked to is not an echo")
    }

    /// Deep-linking to one app must not swallow a different app's genuine open.
    func testEchoIsPerTargetNotGlobal() {
        let instagram = UUID(), tiktok = UUID()
        DeepLinkEcho.stamp(instagram)
        XCTAssertTrue(DeepLinkEcho.isRecent(instagram), "the app we deep-linked to is an echo")
        XCTAssertFalse(DeepLinkEcho.isRecent(tiktok),
                       "a different app opened within the window is a real reach, not our echo")
        // The all-apps action (nil target) rides the shared any-window, which the
        // per-app stamp also arms — mirroring RetriggerGuard.
        XCTAssertTrue(DeepLinkEcho.isRecent(nil))
    }

    /// The echo must cover the whole re-trigger window, or a re-fire arriving in the
    /// gap between the two would log a phantom cooldown open.
    func testEchoWindowMatchesRetriggerWindow() {
        XCTAssertEqual(DeepLinkEcho.window, RetriggerGuard.window)
    }

    // MARK: - InterceptionGate — the one decision every seam shares

    func testGatePausePreemptsCooldown() {
        let id = UUID()
        RetriggerGuard.stamp(id)   // cooldown window active
        defer { RetriggerGuard.stamp(id, at: .distantPast); RetriggerGuard.stampAny(at: .distantPast) }
        InterceptionPause.pause(until: Date().addingTimeInterval(600))

        XCTAssertEqual(InterceptionGate.decide(targetId: id), .silent(Outcome.paused))
        XCTAssertEqual(InterceptionGate.decideAnyApp(), .silent(Outcome.paused))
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

    // MARK: - Guard coexistence (the intents check pause FIRST)

    func testPauseAndRetriggerWindowsCoexistIndependently() {
        // While paused, the intents log "paused" without consulting the re-trigger
        // guard — its armed state must not disturb the pause's, or vice versa.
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

    // MARK: - Silent opens in the stats (0035: day counts include them, reason charts don't)

    /// The single source of truth both MirrorView and MirrorStats read, so the
    /// live dashboard and the helper can't disagree about what an open is.
    func testAllOpensMembership() {
        XCTAssertTrue(Outcome.allOpens.contains(Outcome.opened))
        XCTAssertTrue(Outcome.allOpens.contains(Outcome.paused))
        XCTAssertTrue(Outcome.allOpens.contains(Outcome.cooldown))
        XCTAssertFalse(Outcome.allOpens.contains(Outcome.attempted),
                       "a put-down (attempted) is NOT an open")
    }

    /// Builds the attempts the mirror would hold for one app. These go through
    /// `MirrorStats.reaches` exactly as `MirrorView` does, so the assertions below
    /// cover the code the screen actually runs (they used to cover a fetch-based
    /// helper the app had stopped calling).
    @MainActor
    private func attempts(_ rows: [(outcome: String, key: String?, surface: String)]) -> [Attempt] {
        rows.map {
            Attempt(target: nil, reasonId: nil, reasonLabel: nil, canonicalKey: $0.key,
                    outcome: $0.outcome, startedAt: Date(), secondsToDecide: 0, surface: $0.surface)
        }
    }

    @MainActor
    func testDailySeriesCountsSilentOpensAndReasonChartsIgnoreThem() {
        let rows = attempts([
            (Outcome.opened, "bored", "appIntent"),
            (Outcome.paused, nil, "appIntent"),
            (Outcome.cooldown, nil, "appIntent"),
            (Outcome.attempted, "bored", "appIntent"),
        ])
        let reaches = MirrorStats.reaches(rows)

        let today = MirrorStats.dailySeries(reaches, days: 1).last!
        XCTAssertEqual(today.opens, 3, "opened + paused + cooldown all count as opens")
        XCTAssertEqual(today.unconfirmed, 1)
        XCTAssertEqual(today.total, 4)

        // The reason breakdown counts every reach, and reasonless silent opens get
        // their own nil bucket rather than inflating a real reason.
        let buckets = MirrorStats.byCanonical(reaches)
        XCTAssertEqual(buckets.first(where: { $0.key == "bored" })?.count, 2)
        XCTAssertEqual(buckets.first(where: { $0.key == nil })?.count, 2,
                       "the two silent pass-throughs carry no reason")
    }

    // MARK: - The reach-counting rule (isCountedReach)

    /// A manual reflection started from the mirror is journaling, not a reach — unless
    /// the user went on to open the app. This is the rule every mirror statistic hangs
    /// on, so it is pinned here rather than left to the one call site that applies it.
    @MainActor
    func testManualSessionsOnlyCountAsReachesWhenTheyEndInAnOpen() {
        let rows = attempts([
            (Outcome.attempted, "bored", Surface.manual),   // journaled, stayed put
            (Outcome.opened, "bored", Surface.manual),      // journaled, then opened
            (Outcome.attempted, "bored", "appIntent"),      // a real reach, put down
        ])
        XCTAssertFalse(rows[0].isCountedReach, "journaling without opening is not a reach")
        XCTAssertTrue(rows[1].isCountedReach, "continuing on to the app makes it a reach")
        XCTAssertTrue(rows[2].isCountedReach, "an automation fire is a reach by definition")

        let reaches = MirrorStats.reaches(rows)
        XCTAssertEqual(reaches.count, 2)
        let today = MirrorStats.dailySeries(reaches, days: 1).last!
        XCTAssertEqual(today.total, 2, "the mirror-started journaling session is excluded")
        XCTAssertEqual(today.unconfirmed, 1,
                       "only the real put-down is unconfirmed; journaling is not a phantom reach")
    }

    // MARK: - Clock skew

    /// A stamp in the future (the clock moved backward since we wrote it) must not read
    /// as "inside the window". Without a lower bound the elapsed time is negative, every
    /// fire looks recent, and the app silently stops reflecting AND stops counting until
    /// the clock catches up.
    func testAStampInTheFutureIsTreatedAsStaleNotRecent() {
        let id = UUID()
        let now = Date()
        DeepLinkEcho.stamp(id, at: now.addingTimeInterval(3_600))   // clock jumped back an hour
        XCTAssertFalse(DeepLinkEcho.isRecent(id, now: now),
                       "a future stamp must fail open, not swallow every open")

        RetriggerGuard.stamp(id, at: now.addingTimeInterval(3_600))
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
