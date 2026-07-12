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

    @MainActor
    func testDailySeriesCountsSilentOpensAndReasonChartsIgnoreThem() {
        let schema = Schema([Target.self, Attempt.self])
        let container = try! ModelContainer(
            for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let ctx = ModelContext(container)
        let app = Target(displayName: "Instagram", urlScheme: "instagram://")
        ctx.insert(app)

        func insert(_ outcome: String, reason: String? = nil, target: Target? = nil) {
            ctx.insert(Attempt(target: target, reasonId: nil, reasonLabel: reason,
                               canonicalKey: nil, outcome: outcome, startedAt: Date(),
                               secondsToDecide: 0))
        }
        insert(Outcome.opened, reason: "bored", target: app)
        insert(Outcome.paused, target: app)
        insert(Outcome.cooldown, target: app)
        insert(Outcome.attempted, target: app)
        insert(Outcome.paused, target: nil)   // all-apps paused fire: unknown app
        try? ctx.save()

        let today = MirrorStats.dailySeries(for: app, days: 1, in: ctx).last!
        XCTAssertEqual(today.opens, 3, "opened + paused + cooldown all count as opens")
        XCTAssertEqual(today.unconfirmed, 1)

        let reasons = MirrorStats.byReason(for: app, in: ctx)
        XCTAssertEqual(reasons.map(\.opens).reduce(0, +), 1,
                       "reason charts stay opened-only; reasonless silent opens don't inflate a “—” bucket")

        // The nil-target row is invisible to every per-app view by construction.
        XCTAssertEqual(MirrorStats.dailySeries(for: app, days: 1, in: ctx).last!.opens, 3)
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
