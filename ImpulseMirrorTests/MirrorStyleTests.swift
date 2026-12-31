import XCTest
import SwiftData
import UserNotifications
@testable import ImpulseMirror

/// Mirror styles (0090): the gate's ordering, what each style records, and the
/// copy rules the picker leans on.
///
/// The gate half is deliberately here rather than in `PauseTests`: those tests
/// are about pause, and the one thing this feature must not do is make pause
/// look like a fourth style.
@MainActor
final class MirrorStyleTests: XCTestCase {

    override func setUp() {
        super.setUp()
        InterceptionPause.resume()
        UserDefaults.standard.removeObject(forKey: NotificationAccess.allowedKey)
    }

    override func tearDown() {
        InterceptionPause.resume()
        UserDefaults.standard.removeObject(forKey: NotificationAccess.allowedKey)
        super.tearDown()
    }

    private func clearWindow(_ id: UUID) {
        RetriggerGuard.stamp(id, at: .distantPast)
    }

    // MARK: - The ordering: cooldown, then pause, then style

    func testEachStyleDecidesItsOwnWayWhenNothingElseApplies() {
        let id = UUID()
        clearWindow(id)

        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .screen,
                                               notificationsAllowed: false), .present)
        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .count,
                                               notificationsAllowed: false),
                       .silent(.countingOnly))
        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .notification,
                                               notificationsAllowed: true), .notify)
    }

    /// Pause is a temporary override of a standing choice, so it has to beat
    /// every style identically — a paused Silent mirror and a paused Standard
    /// mirror are the same silence.
    func testPauseOutranksEveryStyle() {
        let id = UUID()
        clearWindow(id)
        InterceptionPause.pause(until: Date().addingTimeInterval(600))
        defer { InterceptionPause.resume() }

        for style in MirrorStyle.allCases {
            XCTAssertEqual(InterceptionGate.decide(targetId: id, style: style,
                                                   notificationsAllowed: true),
                           .silent(.paused),
                           "\(style.label) must be silent while paused, like every other style")
        }
    }

    func testPerAppPauseOutranksEveryStyle() {
        let id = UUID()
        clearWindow(id)
        TargetPause.pause(id, until: Date().addingTimeInterval(600))
        defer { TargetPause.resume(id) }

        for style in MirrorStyle.allCases {
            XCTAssertEqual(InterceptionGate.decide(targetId: id, style: style,
                                                   notificationsAllowed: true),
                           .silent(.paused))
        }
    }

    /// The window still wins over everything, style included: a fire inside it
    /// is the echo of a reach already recorded, whatever the mirror is set to.
    func testCooldownOutranksEveryStyle() {
        let id = UUID()
        RetriggerGuard.stamp(id)
        defer { clearWindow(id); RetriggerGuard.stampAny(at: .distantPast) }

        for style in MirrorStyle.allCases {
            XCTAssertEqual(InterceptionGate.decide(targetId: id, style: style,
                                                   notificationsAllowed: true),
                           .silent(.cooldown))
        }
    }

    // MARK: - Notifications off

    /// The fallback is behaviour, never a rewrite: a Minimal mirror on a
    /// device that has not allowed notifications behaves as Silent, and the
    /// mirror's stored style is not this function's business at all.
    func testMinimalFallsBackToCountingWithoutPermission() {
        let id = UUID()
        clearWindow(id)

        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .notification,
                                               notificationsAllowed: false),
                       .silent(.countingOnly))
    }

    func testGrantingPermissionRestoresTheQuestionWithNoOtherChange() {
        let id = UUID()
        clearWindow(id)
        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .notification,
                                               notificationsAllowed: false),
                       .silent(.countingOnly))
        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .notification,
                                               notificationsAllowed: true),
                       .notify)
    }

    // MARK: - Defaults

    /// Every mirror written before this feature has a nil `style`, and must go
    /// on behaving exactly as it did.
    func testAnUnsetStyleReadsAsStandard() {
        let target = Target(displayName: "Reddit", urlScheme: "reddit://")
        target.style = nil
        XCTAssertEqual(target.mirrorStyle, .screen)
    }

    /// A store written by a build with a different vocabulary must open, not
    /// trap — the `Reach.surfaceKind` rule.
    func testAnUnknownStoredStyleDegradesToStandard() {
        let target = Target(displayName: "Reddit", urlScheme: "reddit://")
        target.style = "chatty"
        XCTAssertEqual(target.mirrorStyle, .screen)
    }

    func testSettingTheStyleRoundTripsThroughTheStoredString() {
        let target = Target(displayName: "Reddit", urlScheme: "reddit://")
        for style in MirrorStyle.allCases {
            target.mirrorStyle = style
            XCTAssertEqual(target.style, style.rawValue)
            XCTAssertEqual(target.mirrorStyle, style)
        }
    }

    // MARK: - Copy

    /// The permission sentence is the tail of Minimal's description and
    /// nothing else's, and it goes away once the device has said yes. Both
    /// halves matter: the first is what lets the picker be read before it
    /// asks, the second is what stops it being a warning about nothing.
    func testOnlyMinimalCarriesThePermissionSentenceAndOnlyUntilAllowed() {
        for style in MirrorStyle.allCases {
            let note = style.permissionNote(notificationsAllowed: false)
            if style == .notification {
                XCTAssertEqual(note, "You'll need to allow push notifications.")
            } else {
                XCTAssertNil(note, "\(style.label) needs no permission and must not warn about one")
            }
            XCTAssertNil(style.permissionNote(notificationsAllowed: true),
                         "an allowed device is warned about nothing")
        }
    }

    /// The note is its own sentence, not the tail of the description (Ananta):
    /// the one line that is about to cost a system prompt should not be
    /// skimmable as the fourth clause of a paragraph.
    func testThePermissionNoteIsNotPartOfTheDescription() {
        let blurb = MirrorStyle.notification.blurb(app: "Reddit")
        XCTAssertFalse(blurb.contains("allow push notifications"),
                       "the description says what happens; the note says what it costs")
    }

    /// Silent's description says the shortcut still runs. All three styles
    /// need the same automation, and without this line the Shortcuts setup walk
    /// immediately after picking Silent reads as a mistake.
    func testSilentSaysTheShortcutStillRuns() {
        XCTAssertTrue(MirrorStyle.count.blurb(app: "Reddit").contains("shortcut"))
    }

    /// Every description names the app it is about, the way the connect guide
    /// does.
    func testEveryDescriptionNamesItsApp() {
        for style in MirrorStyle.allCases {
            XCTAssertTrue(style.blurb(app: "Reddit").contains("Reddit"), style.label)
        }
    }

    /// The repo's standing rule.
    func testStyleCopyAvoidsEmDashes() {
        for style in MirrorStyle.allCases {
            for copy in [style.label,
                         style.blurb(app: "Maps"),
                         style.permissionNote(notificationsAllowed: false) ?? ""] {
                XCTAssertFalse(copy.contains("\u{2014}"), "em dash in: \(copy)")
            }
        }
    }

    // MARK: - What each style records

    private func makeContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        return ModelContext(container)
    }

    /// A Silent mirror and a Minimal one both still count: the number on the
    /// home row and in the weekly digest means the same thing in all three
    /// styles, which is the property that lets a user change their mind
    /// without breaking their own history.
    func testEveryStyleProducesACountedReach() throws {
        let ctx = try makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit://")
        ctx.insert(target)

        // A screen reach, a notify reach, and a silent counting one.
        for (intercepted, words) in [(true, "on purpose"), (true, nil), (false, nil)] as [(Bool, String?)] {
            let reach = Reach(target: target, at: Date(), surface: Surface.appIntent.rawValue,
                              intercepted: intercepted, reflection: words)
            ctx.insert(reach)
        }
        try ctx.save()

        let all = try ctx.fetch(FetchDescriptor<Reach>())
        XCTAssertEqual(MirrorStats.reaches(all).count, 3,
                       "no style's reach is excluded from the count")
    }

    /// The seam's rule, stated as a sequence: a live decision stamps, so the
    /// burst behind it collapses to one reach exactly as an intercept's does.
    /// Pause is the one exception, and it is an exception about pause.
    func testASilentBurstCollapsesToOneReachButAPausedBurstDoesNot() {
        let id = UUID()
        clearWindow(id)

        // Silent: the seam stamps on `.countingOnly`, so the second fire is
        // the first one's echo.
        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .count,
                                               notificationsAllowed: false),
                       .silent(.countingOnly))
        RetriggerGuard.stamp(id)
        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .count,
                                               notificationsAllowed: false),
                       .silent(.cooldown), "one burst, one reach")
        clearWindow(id)

        // Paused: no stamp, by design (0054) — every fire in the burst is its
        // own reach.
        InterceptionPause.pause(until: Date().addingTimeInterval(600))
        defer { InterceptionPause.resume() }
        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .count,
                                               notificationsAllowed: false),
                       .silent(.paused))
        XCTAssertEqual(InterceptionGate.decide(targetId: id, style: .count,
                                               notificationsAllowed: false),
                       .silent(.paused), "a paused fire arms nothing")
    }

    /// A question that never went out must stop claiming a surface (review,
    /// 2026-09-07). The reach itself stands: the app really was opened, and
    /// that is what a reach records.
    func testAnUndeliveredQuestionLeavesACountedButUnaskedReach() throws {
        let ctx = try makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit://")
        ctx.insert(target)
        let reach = Reach(target: target, at: Date(), surface: Surface.appIntent.rawValue,
                          intercepted: true)
        ctx.insert(reach)
        try ctx.save()

        reach.intercepted = false   // what `SilentOpen.markUnasked` writes
        try ctx.save()

        let all = try ctx.fetch(FetchDescriptor<Reach>())
        XCTAssertEqual(MirrorStats.reaches(all).count, 1, "the open still counts")
        XCTAssertFalse(try XCTUnwrap(all.first).intercepted,
                       "but nothing was ever shown for it")
    }

    #if os(iOS)
    // MARK: - The notification's answers

    /// One open, one row. The reach is written when the question is POSTED,
    /// so counting never waits on an answer, and the reply lands on that same
    /// row rather than minting a second one.
    func testAnInlineReplyWritesOntoTheReachTheQuestionWasPostedFor() throws {
        let ctx = try makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit://")
        ctx.insert(target)
        let reach = Reach(target: target, at: Date(), surface: Surface.appIntent.rawValue,
                          intercepted: true)
        ctx.insert(reach)
        try ctx.save()

        let handled = OpenReflectNotice.handle(
            actionIdentifier: OpenReflectNotice.replyActionId,
            userText: "bored, waiting for the kettle",
            userInfo: OpenReflectNotice.questionUserInfo(targetId: target.id, reachId: reach.id),
            ctx: ctx)

        XCTAssertTrue(handled)
        let all = try ctx.fetch(FetchDescriptor<Reach>())
        XCTAssertEqual(all.count, 1, "one open is one reach, however it is answered")
        XCTAssertEqual(all.first?.reflection, "bored, waiting for the kettle")
        XCTAssertEqual(all.first?.inputMethod, InputMethod.typed.rawValue)
    }

    func testAnEmptyReplySavesNothing() throws {
        let ctx = try makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit://")
        ctx.insert(target)
        let reach = Reach(target: target, at: Date(), surface: Surface.appIntent.rawValue,
                          intercepted: true)
        ctx.insert(reach)
        try ctx.save()

        _ = OpenReflectNotice.handle(
            actionIdentifier: OpenReflectNotice.replyActionId,
            userText: "   ",
            userInfo: OpenReflectNotice.questionUserInfo(targetId: target.id, reachId: reach.id),
            ctx: ctx)

        let all = try ctx.fetch(FetchDescriptor<Reach>())
        XCTAssertEqual(all.count, 1)
        XCTAssertNil(all.first?.reflection, "an empty reply is not an answer")
    }

    /// The mirror was removed while the question sat in Notification Center.
    /// The response is still ours — that is `handle`'s only contract — and the
    /// write is dropped.
    func testAReplyForARemovedMirrorIsHandledAndDropped() throws {
        let ctx = try makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit://", isTracked: false)
        ctx.insert(target)
        let reach = Reach(target: target, at: Date(), surface: Surface.appIntent.rawValue,
                          intercepted: true)
        ctx.insert(reach)
        try ctx.save()

        let handled = OpenReflectNotice.handle(
            actionIdentifier: OpenReflectNotice.replyActionId,
            userText: "words for a mirror that is gone",
            userInfo: OpenReflectNotice.questionUserInfo(targetId: target.id, reachId: reach.id),
            ctx: ctx)

        XCTAssertTrue(handled, "still ours")
        XCTAssertNil(try ctx.fetch(FetchDescriptor<Reach>()).first?.reflection)
    }

    /// The body tap lands on the answers (0094), so it says where it came from.
    /// Nothing else does, whether or not it brings a reach to write on.
    func testOnlyTheBodyTapSaysItCameFromTheNotification() async throws {
        let target = UUID(), reach = UUID()
        defer { ReflectionRouter.shared.clear() }

        XCTAssertTrue(OpenReflectNotice.handle(
            actionIdentifier: UNNotificationDefaultActionIdentifier, userText: nil,
            userInfo: OpenReflectNotice.questionUserInfo(targetId: target, reachId: reach),
            ctx: try makeContext()))
        for _ in 0..<100 where ReflectionRouter.shared.pending == nil {
            try await Task.sleep(for: .milliseconds(50))
        }

        let asked = try XCTUnwrap(ReflectionRouter.shared.pending, "the tap never arrived")
        XCTAssertTrue(asked.fromNotification)
        XCTAssertEqual(asked.kind, .app(target))
        XCTAssertEqual(asked.reachId, reach)
        XCTAssertEqual(asked.surface, Surface.appIntent.rawValue)
        XCTAssertEqual(asked.mode, .beforeOpening)

        for surface in Surface.allCases {
            ReflectionRouter.shared.begin(targetId: target, surface: surface.rawValue, reachId: reach)
            XCTAssertEqual(ReflectionRouter.shared.pending?.surface, surface.rawValue)
            XCTAssertEqual(ReflectionRouter.shared.pending?.fromNotification, false, surface.rawValue)
        }
    }

    /// A response carrying nothing we recognise is not ours, and must not be
    /// swallowed: the same delegate routes the weekly review's taps.
    func testAResponseWithoutOurTargetIsNotOurs() throws {
        let ctx = try makeContext()
        XCTAssertFalse(OpenReflectNotice.handle(actionIdentifier: "whatever",
                                                userText: nil,
                                                userInfo: ["week": "2026-09-01"],
                                                ctx: ctx))
    }
    #endif

    // MARK: - The observable face

    /// The picker and the styles list watch `NotificationState`, not the raw
    /// latch, so that turning notifications on in iOS Settings and coming back
    /// clears the warning without a navigation (device, 2026-09-07). Publishing
    /// is guarded on a real change, the way `PauseState` guards its own.
    func testNotificationStatePublishesOnlyRealChanges() {
        let state = NotificationState.shared
        let before = state.allowed

        state.note(before)
        XCTAssertEqual(state.allowed, before, "noting the same answer changes nothing")

        state.note(!before)
        XCTAssertEqual(state.allowed, !before)
        state.note(before)
        XCTAssertEqual(state.allowed, before)
    }

    // MARK: - Changing a style

    /// Styles and observation windows are orthogonal (0077): a Silent mirror
    /// is still being watched, and only removal closes a window. Worth a test
    /// because "tracking only" sounds like it should mean something to a type
    /// called `TrackingPeriod` and does not.
    func testChangingTheStyleLeavesObservationWindowsAlone() throws {
        let ctx = try makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit://")
        ctx.insert(target)
        target.beginObserving(in: ctx)
        try ctx.save()

        let before = target.periods.map(\.id)
        for style in MirrorStyle.allCases {
            MirrorStyleWriter.apply(style, to: target, in: ctx)
        }

        XCTAssertEqual(target.periods.map(\.id), before,
                       "no style opens or closes a window")
        XCTAssertNotNil(target.openPeriod, "a Silent mirror is still being watched")
    }

    func testWritingTheSameStyleTwiceIsANoOp() throws {
        let ctx = try makeContext()
        let target = Target(displayName: "Reddit", urlScheme: "reddit://")
        ctx.insert(target)
        try ctx.save()

        MirrorStyleWriter.apply(.count, to: target, in: ctx)
        MirrorStyleWriter.apply(.count, to: target, in: ctx)
        XCTAssertEqual(target.mirrorStyle, .count)
    }

    /// One question, not two (0090). The notification's body is the screen's
    /// own sentence, and an early draft of this feature had it asking a
    /// second, slightly different one.
    func testTheNotificationAsksTheScreensQuestion() {
        #if os(iOS)
        XCTAssertEqual(OpenReflectNotice.questionBody(targetName: "Reddit"),
                       QuickReflectionCopy.prompt(app: "Reddit"))
        // Nor is it another one where the tap leads (0094).
        for script in [GuidedScript.fromNotification, GuidedScript.fromNotificationCustom] {
            XCTAssertEqual(script[0].promptText(appName: "Reddit"),
                           OpenReflectNotice.questionBody(targetName: "Reddit"))
        }
        XCTAssertEqual(OpenReflectNotice.questionTitle, "Reflect before opening",
                       "the title names what the notification is, not which app it is about")
        #endif
    }
}
