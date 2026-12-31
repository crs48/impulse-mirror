import XCTest
import SwiftData
import SwiftUI
import UserNotifications
@testable import ImpulseMirror

/// The screen cooldown (0094): when the reflection screen stays away, what an
/// open does instead, and what every sentence about it promises.
///
/// Not to be confused with `testCooldownOutranksEveryStyle` and friends, which
/// are about `RetriggerGuard`'s 20 seconds. Both appear here, by those names.
@MainActor
final class ScreenCooldownTests: XCTestCase {

    /// This suite shares the app's real UserDefaults: every app it invents is
    /// forgotten afterwards, and the three device-wide values are put back.
    private var apps: [UUID] = []
    private var found: [String: Any] = [:]
    private static let deviceWide = [ScreenCooldown.lengthKey, ScreenCooldown.quietAppKey,
                                     ScreenCooldown.explainedKey, NotificationAccess.allowedKey]
    /// The notifications taken back while a test ran, by identifier.
    private var withdrawn: [String] = []
    private let withdraw = OpenReflectNotice.withdraw

    override func setUp() {
        super.setUp()
        OpenReflectNotice.withdraw = { [weak self] in self?.withdrawn.append($0) }
        InterceptionPause.resume()
        for key in Self.deviceWide {
            found[key] = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
        ScreenCooldownState.shared.refresh()
        PauseState.shared.refresh()
    }

    override func tearDown() {
        InterceptionPause.resume()
        apps.forEach { Target.pruneResidue(for: $0) }
        apps = []
        for key in Self.deviceWide { UserDefaults.standard.set(found[key], forKey: key) }
        found = [:]
        ScreenCooldownState.shared.refresh()
        PauseState.shared.refresh()
        NotificationState.shared.note(NotificationAccess.allowed)
        OpenReflectNotice.withdraw = withdraw
        super.tearDown()
    }

    private func app() -> UUID {
        let id = UUID()
        apps.append(id)
        return id
    }

    /// The gate as the seams call it, long after any 20-second window.
    private func decide(_ id: UUID, _ style: MirrorStyle = .screen,
                        allowed: Bool = false) -> InterceptionGate.Decision {
        InterceptionGate.decide(targetId: id, style: style, notificationsAllowed: allowed)
    }

    private let noon = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - The gate

    /// Every style, with and without permission, against a screen that opened
    /// a minute ago, exactly one length ago, and well before that. Only
    /// Standard's answer may depend on it.
    func testEveryStyleInsideAtTheEdgeAndOutside() {
        let length = ScreenCooldown.Length.oneHour.seconds
        for (ago, held) in [(60, true), (length, false), (length * 5, false)] as [(TimeInterval, Bool)] {
            for allowed in [true, false] {
                let id = app()
                ScreenCooldown.stamp(id, at: Date().addingTimeInterval(-ago))
                let quiet: InterceptionGate.Decision = allowed ? .notify : .silent(.countingOnly)
                let context = "opened \(Int(ago))s ago, notifications \(allowed ? "on" : "off")"

                XCTAssertEqual(decide(id, .screen, allowed: allowed), held ? quiet : .present, context)
                XCTAssertEqual(decide(id, .notification, allowed: allowed), quiet, context)
                XCTAssertEqual(decide(id, .count, allowed: allowed), .silent(.countingOnly), context)
            }
        }
    }

    /// Which mirrors get the row, the list, the card and the lines. Asked of
    /// the gate rather than typed out twice: a cooldown belongs exactly where
    /// one changes the answer.
    func testAMirrorHasACooldownExactlyWhereOneChangesTheAnswer() {
        for style in MirrorStyle.allCases {
            let id = app()
            let before = decide(id, style, allowed: true)
            ScreenCooldown.stamp(id)
            XCTAssertEqual(ScreenCooldown.applies(to: style),
                           decide(id, style, allowed: true) != before, style.label)
        }
    }

    func testAnAppWhoseScreenHasNeverOpenedIsAsked() {
        XCTAssertEqual(decide(app()), .present)
    }

    func testOneAppsCooldownIsNotAnothers() {
        let (quiet, other) = (app(), app())
        ScreenCooldown.stamp(quiet)
        XCTAssertEqual(decide(quiet), .silent(.countingOnly))
        XCTAssertEqual(decide(other), .present)
    }

    /// The two rules above it still win, for the reasons they always did: a
    /// re-fire is the same reach, and a pause means nothing asks at all.
    func testTheTwentySecondWindowAndBothPausesStillWin() {
        let id = app()
        ScreenCooldown.stamp(id)

        TargetPause.pause(id, until: Date().addingTimeInterval(600))
        XCTAssertEqual(decide(id, allowed: true), .silent(.paused))
        TargetPause.resume(id)

        InterceptionPause.pause(until: Date().addingTimeInterval(600))
        XCTAssertEqual(decide(id, allowed: true), .silent(.paused))

        RetriggerGuard.stamp(id)
        defer { RetriggerGuard.stampAny(at: .distantPast) }
        XCTAssertEqual(decide(id, allowed: true), .silent(.cooldown))
    }

    /// A quiet open is still a reach of its own, so it has to arm the window
    /// that keeps a burst of re-opens from being counted as several.
    func testAQuietOpenStillArmsTheTwentySecondWindow() {
        let id = app()
        ScreenCooldown.stamp(id)
        XCTAssertTrue(decide(id, allowed: true).armsCooldown)
        XCTAssertTrue(decide(id, allowed: false).armsCooldown)
    }

    /// What the deep link and the home's card read: the screen was due, and
    /// something quieter was sent. Never true of a mirror that is quiet by
    /// choice, by a pause, or because it is the same reach.
    func testOnlyAHeldBackStandardMirrorCountsAsStoodInFor() {
        typealias Decision = InterceptionGate.Decision
        XCTAssertTrue(Decision.notify.standsInForScreen(of: .screen))
        XCTAssertTrue(Decision.silent(.countingOnly).standsInForScreen(of: .screen))

        for quiet in [Decision.present, .silent(.cooldown), .silent(.paused)] {
            XCTAssertFalse(quiet.standsInForScreen(of: .screen), "\(quiet)")
        }
        for style in [MirrorStyle.notification, .count] {
            for decision in [Decision.present, .notify, .silent(.countingOnly),
                             .silent(.paused), .silent(.cooldown)] {
                XCTAssertFalse(decision.standsInForScreen(of: style), "\(style) \(decision)")
            }
        }
    }

    // MARK: - How long

    func testWhoeverHasNotChosenWaitsAnHour() {
        XCTAssertEqual(ScreenCooldown.general, .oneHour)
        XCTAssertEqual(ScreenCooldown.length(for: app()), .oneHour)
    }

    func testEachLengthHoldsForExactlyItself() {
        for length in ScreenCooldown.Length.allCases {
            let id = app()
            ScreenCooldown.general = length
            ScreenCooldown.stamp(id, at: noon)

            let end = noon.addingTimeInterval(length.seconds)
            XCTAssertFalse(ScreenCooldown.isCooling(id, now: end), "\(length) is over at its own edge")
            XCTAssertNil(ScreenCooldown.until(id, now: end))
            guard length != .everyTime else { continue }
            XCTAssertTrue(ScreenCooldown.isCooling(id, now: noon), "\(length)")
            XCTAssertTrue(ScreenCooldown.isCooling(id, now: end.addingTimeInterval(-1)), "\(length)")
            XCTAssertEqual(ScreenCooldown.until(id, now: noon), end)
        }
    }

    func testAnAppsOwnLengthBeatsTheGeneralOne() {
        let (longer, always, follows) = (app(), app(), app())
        ScreenCooldown.setOwn(.threeHours, for: longer)
        ScreenCooldown.setOwn(.everyTime, for: always)
        for id in [longer, always, follows] {
            ScreenCooldown.stamp(id, at: Date().addingTimeInterval(-2 * 3_600))
        }

        XCTAssertEqual(decide(longer), .silent(.countingOnly), "its own three hours are not up")
        XCTAssertEqual(decide(follows), .present, "the general hour is")

        ScreenCooldown.stamp(always)
        ScreenCooldown.stamp(follows)
        XCTAssertEqual(decide(always), .present, "every time means every time, a moment ago included")
        XCTAssertEqual(decide(follows), .silent(.countingOnly))
    }

    /// And the other way about: the general one off, one app still spaced out.
    func testOneAppCanWaitWhileTheRestAreAskedEveryTime() {
        let (waits, other) = (app(), app())
        ScreenCooldown.general = .everyTime
        ScreenCooldown.setOwn(.fifteenMinutes, for: waits)
        [waits, other].forEach { ScreenCooldown.stamp($0) }
        XCTAssertEqual(decide(waits), .silent(.countingOnly))
        XCTAssertEqual(decide(other), .present)
    }

    func testHandingAnAppBackMakesItFollowTheGeneralLengthAgain() {
        let id = app()
        ScreenCooldown.setOwn(.everyTime, for: id)
        ScreenCooldown.setOwn(nil, for: id)
        XCTAssertNil(ScreenCooldown.own(id))
        ScreenCooldown.general = .threeHours
        XCTAssertEqual(ScreenCooldown.length(for: id), .threeHours)
    }

    /// Measured from when the screen opened, whatever the length is by then, so
    /// a change applies to the cooldown already running.
    func testChangingTheLengthWhileCoolingAppliesAtOnce() {
        let id = app()
        ScreenCooldown.stamp(id, at: noon)
        let later = noon.addingTimeInterval(30 * 60)
        XCTAssertEqual(ScreenCooldown.until(id, now: later), noon.addingTimeInterval(3_600))

        ScreenCooldown.general = .fifteenMinutes
        XCTAssertNil(ScreenCooldown.until(id, now: later), "fifteen minutes were already up")

        ScreenCooldown.general = .threeHours
        XCTAssertEqual(ScreenCooldown.until(id, now: later), noon.addingTimeInterval(3 * 3_600))

        ScreenCooldown.setOwn(.everyTime, for: id)
        XCTAssertNil(ScreenCooldown.until(id, now: later))
    }

    /// The `StampWindow` rule: a stamp ahead of the clock is stale, never a
    /// silence that lasts until the clock catches up.
    func testAClockMovedBackDoesNotSilenceAnApp() {
        let id = app()
        ScreenCooldown.stamp(id, at: noon)
        XCTAssertFalse(ScreenCooldown.isCooling(id, now: noon.addingTimeInterval(-60)))

        ScreenCooldown.stamp(id, at: Date().addingTimeInterval(24 * 3_600))
        XCTAssertEqual(decide(id), .present)
    }

    func testALengthFromAnotherBuildReadsAsNeverChosen() {
        let id = app()
        UserDefaults.standard.set("fortnight", forKey: ScreenCooldown.lengthKey)
        UserDefaults.standard.set("fortnight", forKey: "\(ScreenCooldown.lengthKey).\(id.uuidString)")
        XCTAssertEqual(ScreenCooldown.general, ScreenCooldown.defaultLength)
        XCTAssertNil(ScreenCooldown.own(id))
    }

    // MARK: - The setup guide's test

    /// It is never blocked, and the person's first real open still gets the
    /// question. The marker is what survives the order things really happen in:
    /// the guide starts the test, and the intent stamps after the verdict.
    func testATestOfANewSetupIsNeitherBlockedNorUsesUpTheFirstQuestion() {
        let id = app()
        ScreenCooldown.stamp(id)
        XCTAssertEqual(decide(id), .silent(.countingOnly))

        ScreenCooldown.testWillStart(id, style: .screen)
        XCTAssertEqual(decide(id), .present, "the test must raise the screen")
        ScreenCooldown.stamp(id)                 // the intent, once the screen is up
        XCTAssertEqual(decide(id), .present, "the first real open is asked")
        ScreenCooldown.stamp(id)
        XCTAssertEqual(decide(id), .silent(.countingOnly), "and only then does it wait")
    }

    /// A test that never came up must not let a screen hours later go unstamped.
    func testAnAbandonedTestIsForgotten() {
        let id = app()
        ScreenCooldown.testWillStart(id, style: .screen, now: noon)
        let later = noon.addingTimeInterval(11 * 60)
        ScreenCooldown.stamp(id, at: later)
        XCTAssertTrue(ScreenCooldown.isCooling(id, now: later))
    }

    /// Nor one that came up empty, which the guide knows at once. The next open
    /// is a real one, minutes later.
    func testATestThatRaisedNoScreenIsForgotten() {
        let target = Target(displayName: "Instagram", urlScheme: "instagram")
        apps.append(target.id)
        let guide = Guided()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UIHostingController(
            rootView: Guided.Screen(guided: guide, target: target))
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        func pass() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }
        pass()

        for phase in [ScenePhase.inactive, .background, .inactive, .active] {
            guide.phase = phase
            pass()
        }
        ScreenCooldown.stamp(target.id)
        XCTAssertTrue(ScreenCooldown.isCooling(target.id), "the first real screen counts")
    }

    /// The guide with its test under way, sent to the other app and back.
    private final class Guided: ObservableObject {
        @Published var phase = ScenePhase.active

        struct Screen: View {
            @ObservedObject var guided: Guided
            let target: Target
            var body: some View {
                ShortcutSetupGuide(testing: target).environment(\.scenePhase, guided.phase)
            }
        }
    }

    /// The guide itself says a test is starting. Reading it does not.
    func testTheGuideMakesRoomForItsTest() throws {
        let target = Target(displayName: "Instagram", urlScheme: "instagram")
        apps.append(target.id)
        ScreenCooldown.stamp(target.id)

        try picture(ShortcutSetupGuide(target: target, onDone: {}))
        XCTAssertEqual(decide(target.id), .silent(.countingOnly))

        RetriggerGuard.stamp(target.id)
        XCTAssertEqual(decide(target.id), .silent(.cooldown))
        try picture(ShortcutSetupGuide(testing: target))
        XCTAssertEqual(decide(target.id), .present, "the test must raise the screen")
        ScreenCooldown.stamp(target.id)
        XCTAssertEqual(decide(target.id), .present, "and the first real open is still asked")
    }

    func testQuietStylesDoNotReserveTheNextRealScreen() throws {
        for style in [MirrorStyle.notification, .count] {
            let target = Target(displayName: "Instagram", urlScheme: "instagram")
            apps.append(target.id)
            target.mirrorStyle = style
            RetriggerGuard.stamp(target.id)
            try picture(ShortcutSetupGuide(testing: target))
            XCTAssertTrue(RetriggerGuard.shouldReflect(target.id))
            target.mirrorStyle = .screen
            ScreenCooldown.stamp(target.id)
            XCTAssertTrue(ScreenCooldown.isCooling(target.id))
        }
    }

    // MARK: - What the intent does, end to end

    /// Runs the real App Intent against the app's own store, which is the only
    /// one it can reach, and takes its rows out again.
    private func fire(_ style: MirrorStyle, times: Int = 1, simultaneous: Int = 1,
                      before: (UUID) -> Void) async throws -> [(intercepted: Bool, counted: Bool)] {
        let ctx = AppDatabase.shared.context
        let target = Target(displayName: "Cooldown test", urlScheme: "cooldown-test")
        target.mirrorStyle = style
        ctx.insert(target)
        try ctx.save()
        let id = target.id
        apps.append(id)
        func rows() throws -> [Reach] {
            try ctx.fetch(FetchDescriptor<Reach>()).filter { $0.target?.id == id }
        }
        defer {
            (try? rows())?.forEach(ctx.delete)
            ctx.delete(target)
            try? ctx.save()
        }
        before(id)

        let entity = TargetAppEntity(target)
        for _ in 0..<times {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<simultaneous {
                    group.addTask {
                        let intent = ReflectBeforeOpeningIntent()
                        intent.target = entity
                        _ = try await intent.perform()
                    }
                }
                try await group.waitForAll()
            }
            RetriggerGuard.forget(id)            // the next open is a new reach
        }
        return try rows().map { ($0.intercepted, MirrorStats.reaches([$0]).count == 1) }
    }

    /// A Standard mirror's open, with iOS's answer to coming forward supplied.
    /// The mirror leaves the store as it answers: the app is running around this
    /// test, and would draw the screen and log a reach of its own.
    private func openAMirror(iOSAgrees: Bool, before: (UUID) -> Void = { _ in },
                             meanwhile: @escaping (UUID) -> Void = { _ in }) async throws -> UUID {
        struct Declined: Error {}
        let ctx = AppDatabase.shared.context
        let target = Target(displayName: "Cooldown test", urlScheme: "cooldown-test")
        ctx.insert(target)
        try ctx.save()
        let id = target.id
        apps.append(id)
        let intent = ReflectBeforeOpeningIntent()
        intent.target = TargetAppEntity(target)

        before(id)
        let comeForward = ReflectBeforeOpeningIntent.comeForward
        defer { ReflectBeforeOpeningIntent.comeForward = comeForward }
        ReflectBeforeOpeningIntent.comeForward = { _ in
            try await MainActor.run {
                XCTAssertFalse(ScreenCooldown.isCooling(id), "nothing has opened yet")
                ctx.delete(target)
                try ctx.save()
                if !iOSAgrees { throw Declined() }
                meanwhile(id)
            }
        }
        do { _ = try await intent.perform() } catch is Declined {}
        return id
    }

    /// What the router was asked to show, waited for because it lets another
    /// screen leave first, and taken down again.
    private func shown(within seconds: Int = 3) async -> PendingReflection? {
        for _ in 0..<seconds * 20 where ReflectionRouter.shared.pending == nil {
            try? await Task.sleep(for: .milliseconds(50))
        }
        defer { ReflectionRouter.shared.clear() }
        return ReflectionRouter.shared.pending
    }

    func testTheScreenComingUpStartsTheCooldown() async throws {
        let id = try await openAMirror(iOSAgrees: true)
        let screen = await shown()
        XCTAssertEqual(screen?.kind, .app(id))
        XCTAssertEqual(screen?.surface, Surface.appIntent.rawValue)
        XCTAssertTrue(ScreenCooldown.isCooling(id))
        XCTAssertNotNil(ScreenCooldownState.shared.until(id), "and published, not just stored")
        XCTAssertEqual(withdrawn, [OpenReflectNotice.identifier(for: id)])
    }

    /// Coming forward can be refused, and then nothing was shown: the next open
    /// must still ask, and the question already waiting is still the only one.
    func testAScreenThatNeverCameUpStartsNoCooldown() async throws {
        let id = try await openAMirror(iOSAgrees: false)
        XCTAssertNil(ReflectionRouter.shared.pending)
        XCTAssertEqual(decide(id), .present)
        XCTAssertEqual(withdrawn, [])
    }

    /// Two automations for one app, on a system that asks before each of them
    /// may come forward (iOS 17 to 25). The second gets its yes when they have
    /// answered the first.
    func testAnAutomationAllowedAfterTheOtherWasAnsweredAsksNothing() async throws {
        let id = try await openAMirror(iOSAgrees: true, meanwhile: { RetriggerGuard.stamp($0) })
        XCTAssertNil(ReflectionRouter.shared.pending)
        XCTAssertFalse(ScreenCooldown.isCooling(id), "one open is one reach, and the first screen was its question")
    }

    func testFutureStampDoesNotSuppressAnEscalatedOpen() async throws {
        let id = try await openAMirror(iOSAgrees: true, before: {
            let future = Date().addingTimeInterval(3600)
            RetriggerGuard.stamp($0, at: future)
            ScreenCooldown.stamp($0, at: future)
        })
        let screen = await shown()
        XCTAssertEqual(screen?.kind, .app(id))
        XCTAssertFalse(RetriggerGuard.shouldReflect(id))
        XCTAssertTrue(ScreenCooldown.isCooling(id))
    }

    func testRefusedSetupScreenDoesNotExemptTheNextOpen() async throws {
        let id = try await openAMirror(iOSAgrees: false, before: {
            ScreenCooldown.testWillStart($0, style: .screen)
        })
        ScreenCooldown.stamp(id)
        XCTAssertTrue(ScreenCooldown.isCooling(id))
    }

    func testSimultaneousQuietOpensCountOnce() async throws {
        for allowed in [false, true] {
            let rows = try await fire(.screen, simultaneous: 2) {
                ScreenCooldown.stamp($0)
                NotificationAccess.set(allowed)
            }
            XCTAssertEqual(rows.count, 1)
            XCTAssertEqual(rows.first?.counted, true)
        }
    }

    func testEveryQuietOpenIsRecordedAndCounted() async throws {
        let rows = try await fire(.screen, times: 3) { ScreenCooldown.stamp($0) }
        XCTAssertEqual(rows.count, 3, "one reach per open, screen or no screen")
        XCTAssertTrue(rows.allSatisfy(\.counted))
        XCTAssertTrue(rows.allSatisfy { !$0.intercepted }, "nothing asked, and the row says so")
    }

    /// Permission believed on, so the question is posted. The test host has no
    /// real permission, which is exactly the stale-cache case: the reach must
    /// survive the post failing.
    func testAQuietOpenThatNotifiesIsCountedOnceToo() async throws {
        let rows = try await fire(.screen) {
            ScreenCooldown.stamp($0)
            NotificationAccess.set(true)
        }
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.allSatisfy(\.counted))
    }

    /// Measured from the screen, not from the open: someone who opens an app
    /// all day is still asked now and then.
    func testAQuietOpenDoesNotRestartTheCooldown() async throws {
        let opened = Date().addingTimeInterval(-40 * 60)
        _ = try await fire(.screen, times: 2) { ScreenCooldown.stamp($0, at: opened) }
        let id = try XCTUnwrap(apps.last)
        XCTAssertEqual(try XCTUnwrap(ScreenCooldown.until(id)).timeIntervalSince1970,
                       opened.addingTimeInterval(3_600).timeIntervalSince1970, accuracy: 0.001)
    }

    /// Nothing but the reflection screen itself starts one: not Minimal's
    /// notification, not Silent's count.
    func testNeitherANotificationNorACountStartsACooldown() async throws {
        for style in [MirrorStyle.notification, .count] {
            _ = try await fire(style) { _ in NotificationAccess.set(true) }
            XCTAssertNil(ScreenCooldown.until(try XCTUnwrap(apps.last)), "\(style)")
        }
    }

    func testTheHomeIsToldAboutAHeldBackMirrorAndNoOther() async throws {
        for style in [MirrorStyle.notification, .count] {
            _ = try await fire(style) { ScreenCooldown.stamp($0) }
            XCTAssertNil(ScreenCooldown.quietApp, "\(style) is quiet by choice")
        }
        _ = try await fire(.screen) { ScreenCooldown.stamp($0) }
        XCTAssertEqual(ScreenCooldown.quietApp, apps.last)
        XCTAssertEqual(ScreenCooldownState.shared.quietApp, apps.last, "and published, not just stored")
    }

    // MARK: - Everything else that shows the screen

    /// What a call leaves pending, cleared again before the next frame so that
    /// nothing is drawn. The router swaps a reflection that is already pending
    /// at once, where it would wait for any other screen to leave.
    private func asked(_ ask: (ReflectionRouter) -> Void) -> PendingReflection? {
        let router = ReflectionRouter.shared
        let showing = PendingReflection(kind: .incompleteSetup, startedAt: noon, surface: "test")
        router.pending = showing
        defer { router.clear() }
        ask(router)
        return router.pending == showing ? nil : router.pending
    }

    /// A link, a tapped notification and writing started in the app all come
    /// through `begin`. Only the screen going up over an app, on the phone or as
    /// the Mac's panel, comes through the other one.
    func testOnlyTheScreenOverAnAppStartsACooldown() {
        for surface in Surface.allCases {
            let id = app()
            XCTAssertEqual(asked { $0.begin(targetId: id, surface: surface.rawValue) }?.kind, .app(id))
            XCTAssertFalse(ScreenCooldown.isCooling(id), surface.rawValue)
        }
        for surface in [Surface.appIntent, .macAppOpen] {
            let id = app()
            XCTAssertEqual(asked { $0.beginIntercept(targetId: id, surface: surface.rawValue) }?.surface,
                           surface.rawValue)
            XCTAssertTrue(ScreenCooldown.isCooling(id), surface.rawValue)
        }
    }

    /// Two automations for one app, the old one never deleted. Both run, and both
    /// are told to ask before either has armed the window.
    func testTwoAutomationsForOneAppAskOnce() {
        let (id, other) = (app(), app())
        let router = ReflectionRouter.shared
        func ask(_ id: UUID) -> UUID? {
            router.beginIntercept(targetId: id, surface: Surface.appIntent.rawValue)
            return router.pending?.id
        }
        let first = asked { _ in
            let question = ask(id)
            XCTAssertEqual(ask(id), question, "one open, one question")
        }
        XCTAssertEqual(first?.kind, .app(id))

        XCTAssertEqual(asked { _ in _ = ask(id); _ = ask(other) }?.kind, .app(other), "another app is another reach")

        // Nor do they use up what the guide's test sets aside, being one screen.
        ScreenCooldown.testWillStart(id, style: .screen)
        _ = asked { _ in _ = ask(id); _ = ask(id) }
        XCTAssertFalse(ScreenCooldown.isCooling(id), "a test leaves no cooldown")

        // One that has been standing for longer is no part of this open.
        _ = asked { router in
            router.begin(targetId: id, startedAt: Date(timeIntervalSinceNow: -60))
            let old = router.pending?.id
            XCTAssertNotEqual(ask(id), old)
        }
    }

    /// One mirror, one question: the screen takes back the notification an
    /// earlier open left waiting. Writing that is about no open leaves it, and a
    /// tap has already taken its own.
    func testTheScreenTakesBackTheQuestionLeftWaiting() {
        for surface in Surface.allCases {
            let id = app()
            withdrawn = []
            _ = asked { $0.begin(targetId: id, surface: surface.rawValue) }
            XCTAssertEqual(withdrawn, [.manual, .closeIntent].contains(surface)
                           ? [] : [OpenReflectNotice.identifier(for: id)], surface.rawValue)
        }
        withdrawn = []
        _ = asked { $0.begin(targetId: app(), reachId: UUID()) }
        XCTAssertEqual(withdrawn, [])
    }

    /// Both answers to the notification, through the code iOS calls.
    func testAnsweringANotificationStartsNoCooldown() async {
        let (id, reach) = (app(), UUID())
        let question = OpenReflectNotice.questionUserInfo(targetId: id, reachId: reach)

        OpenReflectNotice.handle(actionIdentifier: OpenReflectNotice.replyActionId,
                                 userText: "out of habit", userInfo: question)
        XCTAssertFalse(ScreenCooldown.isCooling(id), "a reply")

        OpenReflectNotice.handle(actionIdentifier: UNNotificationDefaultActionIdentifier,
                                 userText: nil, userInfo: question)
        let screen = await shown()
        XCTAssertEqual(screen?.reachId, reach)
        XCTAssertFalse(ScreenCooldown.isCooling(id), "a tap")
    }

    /// The Mac has no test target, so its two lines are read here, not run: the
    /// panel starts a cooldown as the screen does, and an app turned off in its
    /// picker leaves nothing behind.
    func testTheMacTakesPart() throws {
        func source(_ file: String) throws -> String {
            try String(contentsOfFile: #filePath.replacingOccurrences(
                of: "ImpulseMirrorTests/ScreenCooldownTests.swift", with: "ImpulseMirrorMac/\(file)"),
                       encoding: .utf8)
        }
        let observer = try source("MacActivationObserver.swift")
        XCTAssertTrue(observer.contains("ReflectionRouter.shared.beginIntercept(targetId: target.id"))
        XCTAssertFalse(observer.contains("ReflectionRouter.shared.begin("), "that one starts none")
        XCTAssertTrue(try source("MacAppPicker.swift").contains("Target.pruneResidue(for: existing.id)"))
    }

    // MARK: - A link

    /// Opening our URL has already put us in front, so the question is asked
    /// whatever the cooldown says: the alternative is our home screen, with no
    /// question and no explanation. It neither starts a cooldown nor owes the
    /// home a card, and a pause still withholds it.
    func testALinkAsksWhateverTheCooldownSays() throws {
        let ctx = AppDatabase.shared.context
        let target = Target(displayName: "Cooldown test", urlScheme: "cooldown-test")
        ctx.insert(target)
        try ctx.save()
        apps.append(target.id)
        defer {
            target.reaches.forEach(ctx.delete)
            ctx.delete(target)
            try? ctx.save()
        }
        let link = try XCTUnwrap(URL(string: "impulsemirror://reflect?target=\(target.id.uuidString)"))
        func followed() -> PendingReflection? {
            RetriggerGuard.forget(target.id)
            return asked { _ in DeepLinkRouter.handle(link) }
        }

        XCTAssertEqual(followed()?.surface, Surface.deepLink.rawValue)
        XCTAssertFalse(ScreenCooldown.isCooling(target.id), "no cooldown applies here, so none starts")

        ScreenCooldown.stamp(target.id)
        for allowed in [false, true] {
            NotificationAccess.set(allowed)
            XCTAssertEqual(followed()?.kind, .app(target.id), "notifications \(allowed ? "on" : "off")")
        }
        XCTAssertNil(ScreenCooldown.quietApp)

        TargetPause.pause(target.id, until: Date().addingTimeInterval(600))
        XCTAssertNil(followed(), "a pause is a different promise")
    }

    // MARK: - The home's card

    func testTheCardIsShownOncePerDeviceEver() {
        let (first, second) = (app(), app())
        let state = ScreenCooldownState.shared
        state.openedQuietly(first)
        XCTAssertEqual(state.quietApp, first)
        state.openedQuietly(second)
        XCTAssertEqual(state.quietApp, second, "until it is answered it names the latest app")

        state.markExplained()
        XCTAssertNil(state.quietApp)
        state.openedQuietly(first)
        XCTAssertNil(state.quietApp, "never again on this device")
    }

    /// Nothing asks while the app is paused, on its own or with the rest, so
    /// the card's "in between" would be untrue. It comes back with the asking.
    func testTheCardWaitsOutAPause() {
        let target = Target(displayName: "Instagram", urlScheme: "instagram")
        apps.append(target.id)
        let state = ScreenCooldownState.shared
        func card() -> UUID? { state.toExplain(among: [target])?.id }
        XCTAssertNil(card())
        state.openedQuietly(target.id)
        XCTAssertEqual(card(), target.id)
        XCTAssertNil(state.toExplain(among: []), "a removed app is not explained")

        PauseState.shared.pause(app: target.id, .oneHour)
        XCTAssertNil(card())
        PauseState.shared.resume(app: target.id)
        PauseState.shared.pause(.oneHour)
        XCTAssertNil(card())
        PauseState.shared.resume()
        XCTAssertEqual(card(), target.id)

        PauseState.shared.pause(app: app(), .oneHour)
        XCTAssertEqual(card(), target.id, "another app's pause is not this one's")
        TargetPause.pause(target.id, until: Date().addingTimeInterval(600))
        XCTAssertNil(card(), "armed in an earlier launch, and not yet published in this one")
        TargetPause.resume(target.id)
        target.mirrorStyle = .count
        XCTAssertNil(card(), "a Silent mirror never opens it")
    }

    func testChoosingALengthAnswersTheCard() {
        for choose in [{ $0.setGeneral(.threeHours) }, { $0.setOwn(.everyTime, for: self.app()) }]
            as [(ScreenCooldownState) -> Void] {
            UserDefaults.standard.removeObject(forKey: ScreenCooldown.explainedKey)
            let state = ScreenCooldownState.shared
            state.openedQuietly(app())
            XCTAssertNotNil(state.quietApp)
            choose(state)
            XCTAssertNil(state.quietApp)
        }
    }

    // MARK: - What a screen can watch

    func testTheStatePublishesWhatTheSeamsDo() {
        let id = app()
        let state = ScreenCooldownState.shared
        state.refresh(appIds: [id])
        XCTAssertNil(state.until(id))

        state.screenOpened(id)
        XCTAssertNotNil(state.until(id))
        state.setOwn(.everyTime, for: id)
        XCTAssertNil(state.until(id))
        XCTAssertEqual(state.length(for: id), .everyTime)
        state.setOwn(nil, for: id)
        XCTAssertNotNil(state.until(id))
        XCTAssertEqual(state.length(for: id), state.general)
    }

    /// The line on a mirror's page and after a save: only for a Standard mirror
    /// that really is being held back, and never on top of a pause.
    func testTheLineAppearsOnlyWhileTheScreenIsHeldBack() {
        let target = Target(displayName: "Instagram", urlScheme: "instagram")
        apps.append(target.id)
        let state = ScreenCooldownState.shared
        state.refresh(appIds: [target.id])
        XCTAssertNil(state.note(for: target))

        state.screenOpened(target.id)
        XCTAssertNotNil(state.note(for: target))
        target.mirrorStyle = .count
        XCTAssertNil(state.note(for: target), "a Silent mirror never opens it")
        target.mirrorStyle = .screen

        PauseState.shared.pause(app: target.id, .oneHour)
        XCTAssertNil(state.note(for: target))
        PauseState.shared.resume(app: target.id)
        PauseState.shared.pause(.oneHour)
        XCTAssertNil(state.note(for: target))
        PauseState.shared.resume()
        XCTAssertNotNil(state.note(for: target))
    }

    // MARK: - The confirmation

    /// The line after a save is an extra, and the buttons under it are the way
    /// out. At the largest text it used to push both off the screen, and the
    /// close button with them.
    func testTheConfirmationKeepsItsButtonsAtEveryTextSize() throws {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let store = try ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let target = Target(displayName: "Instagram", urlScheme: "instagram")
        store.mainContext.insert(target)
        try store.mainContext.save()
        apps.append(target.id)

        // What each phone leaves between its safe areas.
        for (phone, room) in [("SE", CGSize(width: 375, height: 647)),
                              ("17 Pro", CGSize(width: 402, height: 778))] {
            for text in [DynamicTypeSize.large, .accessibility5] {
                func confirmation() throws -> CGImage {
                    try picture(QuickReflectionView(savedFor: target, reachesToday: 4)
                                    .modelContainer(store)
                                    .dynamicTypeSize(text), room)
                }
                ScreenCooldown.forget(target.id)
                ScreenCooldownState.shared.refresh()
                let without = try confirmation()
                ScreenCooldownState.shared.screenOpened(target.id)
                for notifies in [false, true] {
                    NotificationState.shared.note(notifies)
                    let with = try confirmation()
                    let place = "\(phone), \(text), notifications \(notifies ? "on" : "off")"
                    let buttons = with.height - 120
                    XCTAssertTrue(looksTheSame(with, without, rows: 0..<56), "header: \(place)")
                    XCTAssertTrue(looksTheSame(with, without, rows: buttons..<with.height), "buttons: \(place)")
                    XCTAssertFalse(looksTheSame(with, without, rows: 56..<buttons), "no line at all: \(place)")
                }
            }
        }
    }

    /// A view as a phone would stand it: in a window of that size.
    @discardableResult
    private func picture(_ view: some View,
                         _ size: CGSize = CGSize(width: 402, height: 778)) throws -> CGImage {
        let window = UIWindow(windowScene: try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: view)
        host.safeAreaRegions = []
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return try XCTUnwrap(UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }.cgImage)
    }

    private func looksTheSame(_ a: CGImage, _ b: CGImage, rows: Range<Int>) -> Bool {
        guard a.bytesPerRow == b.bytesPerRow, a.height == b.height,
              let x = a.dataProvider?.data as Data?, let y = b.dataProvider?.data as Data? else { return false }
        let bytes = rows.lowerBound * a.bytesPerRow..<rows.upperBound * a.bytesPerRow
        return zip(x[bytes], y[bytes]).allSatisfy { abs(Int($0) - Int($1)) <= 8 }
    }

    // MARK: - Removing a mirror

    func testRemovingAMirrorLeavesNothingBehind() {
        let id = app()
        ScreenCooldown.setOwn(.threeHours, for: id)
        ScreenCooldown.stamp(id)
        ScreenCooldown.testWillStart(id, style: .screen)
        ScreenCooldown.noteQuietOpen(id)

        Target.pruneResidue(for: id)

        let left = UserDefaults.standard.dictionaryRepresentation().filter {
            $0.key.contains(id.uuidString) || ($0.value as? String) == id.uuidString
        }
        XCTAssertEqual(left.keys.sorted(), [])
        XCTAssertEqual(decide(id), .present, "a re-added app starts with a question")
    }

    /// What the screens read, and not only what is stored: an app added straight
    /// back must not find its old card on the home.
    func testAMirrorAddedStraightBackStartsAfresh() async {
        let target = Target(displayName: "Instagram", urlScheme: "instagram")
        apps.append(target.id)
        let state = ScreenCooldownState.shared
        for onMain in [true, false] {
            state.screenOpened(target.id)
            state.openedQuietly(target.id)
            XCTAssertNotNil(state.toExplain(among: [target]))

            let id = target.id
            if onMain {
                Target.pruneResidue(for: id)
            } else {
                await Task.detached { Target.pruneResidue(for: id) }.value
                for _ in 0..<40 where state.quietApp != nil { try? await Task.sleep(for: .milliseconds(50)) }
            }
            XCTAssertNil(state.toExplain(among: [target]))
            XCTAssertNil(state.note(for: target))
        }
    }

    func testRemovingAnotherMirrorLeavesTheCardAlone() {
        let (named, removed) = (app(), app())
        ScreenCooldown.noteQuietOpen(named)
        Target.pruneResidue(for: removed)
        XCTAssertEqual(ScreenCooldown.quietApp, named)
    }

    // MARK: - Words

    /// Every sentence there is, for each length and for both kinds of device.
    private func sentences(notifies: Bool) -> [String] {
        let lengths = ScreenCooldown.Length.allCases
        return [CooldownPhrase.about(app: nil, notifies: notifies),
                CooldownPhrase.about(app: "Reddit", notifies: notifies),
                CooldownPhrase.quiet(until: noon, app: "Reddit", notifies: notifies, now: noon)]
            + lengths.map { CooldownPhrase.cardBody(app: "Reddit", length: $0, notifies: notifies) }
    }

    private var everythingElse: [String] {
        [CooldownPhrase.title, CooldownPhrase.sameAsOthers, CooldownPhrase.listTitle,
         CooldownPhrase.listNote, CooldownPhrase.listEmpty, CooldownPhrase.cardChange,
         CooldownPhrase.cardTitle(app: "Reddit"), CooldownPhrase.cardSettings]
            + ScreenCooldown.Length.allCases.map(CooldownPhrase.label)
            + [true, false].flatMap {
                [CooldownPhrase.offer(asked: $0), CooldownPhrase.offerAction(asked: $0),
                 CooldownPhrase.cardNotify(asked: $0)]
            }
    }

    func testTheHouseCopyRules() {
        for line in sentences(notifies: true) + sentences(notifies: false) + everythingElse {
            XCTAssertFalse(line.contains("\u{2014}"), "no em dashes: \(line)")
            XCTAssertFalse(line.contains("1 times"), line)
            XCTAssertFalse(line.first?.isLowercase ?? true, line)
            // The product's word for it. "Full screen" is ours.
            XCTAssertFalse(line.lowercased().contains("full screen"), line)
        }
    }

    /// The one worry the owners had: an open with nothing in front of it must
    /// never be explained as if something would appear, or the other way round.
    func testEverySentenceSaysWhatReallyHappensInBetween() {
        for line in sentences(notifies: true) {
            XCTAssertTrue(line.contains("push notification asks"), line)
        }
        for line in sentences(notifies: false) {
            XCTAssertFalse(line.contains("notification"), line)
            XCTAssertTrue(line.contains("your mirror still counts it")
                          || line.contains("Your mirror still counts it"), line)
        }
    }

    func testTheHeldBackLineReadsAsASentence() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let line = CooldownPhrase.quiet(until: noon.addingTimeInterval(600), app: "Instagram",
                                        notifies: false, screen: "this screen",
                                        now: noon, calendar: calendar)
        XCTAssertTrue(line.hasPrefix("Until "), line)
        XCTAssertTrue(line.hasSuffix(", Instagram opens without this screen. Your mirror still counts it."), line)
    }

    /// Once iOS has spent its prompt the button leads to Settings, and has to
    /// say so before it does.
    func testTheOfferNamesWhereItLeads() {
        XCTAssertEqual(CooldownPhrase.offerAction(asked: false), "Turn on notifications")
        XCTAssertFalse(CooldownPhrase.offer(asked: false).contains("Settings"))
        XCTAssertEqual(CooldownPhrase.offerAction(asked: true), "Open Settings")
        XCTAssertTrue(CooldownPhrase.offer(asked: true).contains("in Settings"))

        XCTAssertEqual(CooldownPhrase.cardNotify(asked: false), "Notify me instead")
        XCTAssertEqual(CooldownPhrase.cardNotify(asked: true), "Open Settings")
        XCTAssertTrue(CooldownPhrase.cardSettings.contains("in Settings"))
    }

    /// The first-run slide is read before anyone has chosen a length.
    func testTheFirstRunDoesNotPromiseAQuestionAtEveryOpen() {
        let slide = OnboardingPage.reflect.spokenHeadline
        for promise in ["each time", "every time", "whenever", "always"] {
            XCTAssertFalse(slide.contains(promise), slide)
        }
    }

    /// Standard's own sentence is shown at every length, so it may promise
    /// neither every open nor a wait. For something we cannot open as well.
    func testStandardsSentenceIsTrueAtEveryLength() {
        for blurb in [true, false].map({ MirrorStyle.screen.blurb(app: "Reddit", opensApp: $0) }) {
            XCTAssertTrue(blurb.hasSuffix(" You choose how often the screen opens."), blurb)
            XCTAssertFalse(blurb.contains("every time"), blurb)
            for length in ScreenCooldown.Length.allCases {
                XCTAssertFalse(blurb.contains(CooldownPhrase.label(length)), blurb)
            }
        }
    }

    /// The lengths are listed as they are declared, and a list that jumps about
    /// is one nobody can read.
    func testTheLengthsAreListedFromShortToLong() {
        let seconds = ScreenCooldown.Length.allCases.map(\.seconds)
        XCTAssertEqual(seconds, seconds.sorted())
        XCTAssertEqual(Set(seconds).count, seconds.count)
    }

    // MARK: - Beside the other mirrors

    /// A mirror somebody named and never connected opens no screen by itself,
    /// so a length would be a setting for nothing.
    func testAMirrorThatOnlyCountsATapHasNoCooldown() {
        let named = Target(displayName: "The TV", urlScheme: "", style: .screen)
        let reddit = Target(displayName: "Reddit", urlScheme: "reddit://", catalogKey: "reddit")
        let quiet = Target(displayName: "Chess", urlScheme: "chess://", catalogKey: "chess", style: .count)
        apps += [named, reddit, quiet].map(\.id)

        XCTAssertEqual(CooldownView.withACooldown([named, reddit, quiet]).map(\.displayName), ["Reddit"])
        AutomationVerification.recordFired(targetId: named.id)
        XCTAssertEqual(CooldownView.withACooldown([named, reddit, quiet]).map(\.displayName), ["The TV", "Reddit"],
                       "connected, it opens the screen like any other")
    }

    func testOnlyAnOpenIsFollowedByTheLine() {
        let opens = Surface.allCases.filter { CooldownConfirmation.follows($0.rawValue) }
        for surface in [Surface.manual, .byHand, .closeIntent] { XCTAssertFalse(opens.contains(surface), surface.rawValue) }
        for surface in [Surface.appIntent, .deepLink, .macAppOpen] { XCTAssertTrue(opens.contains(surface), surface.rawValue) }
    }
}
