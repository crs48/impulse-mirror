import XCTest
import SwiftData
import UserNotifications
@testable import ImpulseMirror

/// The close side of Reflect After Closing (0078): the pure guard, the
/// notification's quick answers, the background response handling, and the
/// two promises the spec makes to the rest of the product — close rows never
/// count, and the export tells opens from closes.
final class CloseReflectTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_756_000_000)

    // MARK: - The guard

    /// The load-bearing case: our own intercept escalating backgrounds the
    /// target and fires Is Closed seconds into every intercepted session. The
    /// anchor is seconds old, so the guard must eat the fire.
    func testTheInterceptsOwnFalseFireIsTooShort() {
        let verdict = CloseReflectGuard.decide(
            afterModeOn: true, isTracked: true, isPaused: false,
            interceptJustPresented: false,
            latestCountedReachAt: now.addingTimeInterval(-3),
            openSideStamp: now.addingTimeInterval(-2),
            closeCooldownClear: true, now: now)
        XCTAssertEqual(verdict, .skip(.tooShort))
    }

    /// Our own reflection UI covering the app fires its Is Closed automation
    /// (the phantom close). The presentation stamp names that case outright,
    /// so `minSession` no longer has to be sized to eat it.
    func testOurOwnInterceptsPhantomCloseIsNamed() {
        let verdict = CloseReflectGuard.decide(
            afterModeOn: true, isTracked: true, isPaused: false,
            interceptJustPresented: true,
            latestCountedReachAt: now.addingTimeInterval(-20 * 60),
            openSideStamp: nil,
            closeCooldownClear: true, now: now)
        XCTAssertEqual(verdict, .skip(.ownIntercept))
    }

    func testARealSessionEarnsTheQuestion() {
        let anchor = now.addingTimeInterval(-20 * 60)
        let verdict = CloseReflectGuard.decide(
            afterModeOn: true, isTracked: true, isPaused: false,
            interceptJustPresented: false,
            latestCountedReachAt: anchor, openSideStamp: nil,
            closeCooldownClear: true, now: now)
        XCTAssertEqual(verdict, .post(anchor: anchor))
    }

    /// The anchor is the LATER of the admitting reach and the open-side
    /// stamp: a long dwell on the reflection screen before "Open" must not
    /// count toward the session.
    func testTheAnchorIsTheLaterOfReachAndStamp() {
        let reachAt = now.addingTimeInterval(-30 * 60)
        let handOff = now.addingTimeInterval(-10 * 60)
        let verdict = CloseReflectGuard.decide(
            afterModeOn: true, isTracked: true, isPaused: false,
            interceptJustPresented: false,
            latestCountedReachAt: reachAt, openSideStamp: handOff,
            closeCooldownClear: true, now: now)
        XCTAssertEqual(verdict, .post(anchor: handOff))
    }

    /// The app-switcher's late swipe-up: a close fire hours after the session
    /// actually ended asks about a time nobody remembers as "just now".
    func testAStaleSwitcherCloseIsSkipped() {
        let verdict = CloseReflectGuard.decide(
            afterModeOn: true, isTracked: true, isPaused: false,
            interceptJustPresented: false,
            latestCountedReachAt: now.addingTimeInterval(-CloseReflectGuard.staleCap - 60),
            openSideStamp: nil,
            closeCooldownClear: true, now: now)
        XCTAssertEqual(verdict, .skip(.stale))
    }

    /// No anchor at all — a close fire for an app with no recorded admission
    /// (fresh install, purged history) has nothing to measure from.
    func testNoAnchorMeansNoQuestion() {
        let verdict = CloseReflectGuard.decide(
            afterModeOn: true, isTracked: true, isPaused: false,
            interceptJustPresented: false,
            latestCountedReachAt: nil, openSideStamp: nil,
            closeCooldownClear: true, now: now)
        XCTAssertEqual(verdict, .skip(.stale))
    }

    func testTheModeTrackingPauseAndCooldownGatesAllHold() {
        let anchor = now.addingTimeInterval(-20 * 60)
        func decide(mode: Bool = true, tracked: Bool = true,
                    paused: Bool = false, cooldownClear: Bool = true) -> CloseReflectGuard.Verdict {
            CloseReflectGuard.decide(afterModeOn: mode, isTracked: tracked,
                                     isPaused: paused, interceptJustPresented: false,
                                     latestCountedReachAt: anchor,
                                     openSideStamp: nil,
                                     closeCooldownClear: cooldownClear, now: now)
        }
        XCTAssertEqual(decide(mode: false), .skip(.beforeMode))
        XCTAssertEqual(decide(tracked: false), .skip(.untracked))
        XCTAssertEqual(decide(paused: true), .skip(.paused))
        XCTAssertEqual(decide(cooldownClear: false), .skip(.cooldown))
    }

    /// The order the reasons resolve in is part of the contract: before-mode
    /// must win even for an untracked app, so a Release-shaped device never
    /// reports anything but `beforeMode`.
    func testBeforeModeWinsOverEverything() {
        let verdict = CloseReflectGuard.decide(
            afterModeOn: false, isTracked: false, isPaused: true,
            interceptJustPresented: true,
            latestCountedReachAt: nil, openSideStamp: nil,
            closeCooldownClear: false, now: now)
        XCTAssertEqual(verdict, .skip(.beforeMode))
    }

    // MARK: - The gate's after-mode branch

    /// After-mode silences the open intercept — but the cooldown still wins
    /// first (a burst inside a window stays one reach), and pause outranks
    /// the mode (0078 review): a paused open must keep 0054's semantics —
    /// its own reach, no window armed — not collapse into `.afterMode`.
    @MainActor
    func testTheGateGoesSilentInAfterMode() {
        UserDefaults.standard.set(true, forKey: ReflectionTiming.storageKey)
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: ReflectionTiming.storageKey)
        }
        let id = UUID()
        XCTAssertEqual(InterceptionGate.decide(targetId: id), .silent(.afterMode))

        TargetPause.pause(id, until: Date().addingTimeInterval(600))
        addTeardownBlock { TargetPause.forget(id) }
        XCTAssertEqual(InterceptionGate.decide(targetId: id), .silent(.paused),
                       "pause outranks the mode, keeping paused counting semantics")
        TargetPause.forget(id)

        RetriggerGuard.stamp(id)
        addTeardownBlock { RetriggerGuard.forget(id) }
        XCTAssertEqual(InterceptionGate.decide(targetId: id), .silent(.cooldown),
                       "the cooldown echo wins over the mode")
    }

    /// The close cooldown is a double-fire debounce, not a question spacer:
    /// at or above `minSession` it opens a dead zone where a reopen and a
    /// legitimate close inside the window lose BOTH questions (the open
    /// cleared the old one, the cooldown swallows the new one).
    func testTheCloseCooldownStaysBelowMinSession() {
        XCTAssertLessThan(CloseRetriggerGuard.window, CloseReflectGuard.minSession)
    }

    /// The anchor predicate mirrors the counting boundary (0078 review): a
    /// `manual` journal entry written from the mirror minutes ago must not
    /// anchor (or un-stale) a question about a session that ended hours
    /// earlier — the counted open reach is the anchor.
    @MainActor
    func testTheAnchorIgnoresJournalingRows() throws {
        UserDefaults.standard.set(true, forKey: ReflectionTiming.storageKey)
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: ReflectionTiming.storageKey)
        }
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        let openAt = now.addingTimeInterval(-2 * 3600)
        ctx.insert(Reach(target: target, at: openAt,
                         surface: Surface.appIntent.rawValue, intercepted: true))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-60),
                         surface: Surface.manual.rawValue, intercepted: true,
                         reflection: "just journaling"))
        try ctx.save()

        let (verdict, name) = ReflectAfterClosingIntent.gather(
            targetId: target.id, now: now, ctx: ctx)
        XCTAssertEqual(name, "Instagram")
        XCTAssertEqual(verdict, .post(anchor: openAt),
                       "the counted open anchors; the fresher manual row must not")
    }

    // MARK: - The quick answers

    /// The one-tap sentences land in `Reach.reflection` like any other words,
    /// so they pass the same lints the guided scripts do (0071's rules).
    func testQuickAnswersPassEveryCopyLint() {
        XCTAssertEqual(CloseQuickAnswers.all.count, 3,
                       "a notification action row fits three")
        for option in CloseQuickAnswers.all {
            let clause = option.clause ?? ""
            XCTAssertFalse(clause.isEmpty, "every quick answer is a complete sentence")
            for text in [option.label, clause] {
                XCTAssertFalse(text.contains(ReviewLint.emDash), text)
                XCTAssertFalse(text.contains(" | "), text)
                XCTAssertFalse(text.contains("\n"), text)
                let lowered = text.lowercased()
                for phrase in ReviewLint.bannedPhrases {
                    XCTAssertFalse(lowered.contains(phrase),
                                   "banned phrase \"\(phrase)\" in \"\(text)\"")
                }
                for word in ReviewLint.shameVocabulary {
                    XCTAssertFalse(lowered.contains(word),
                                   "shame vocabulary \"\(word)\" in \"\(text)\"")
                }
            }
        }
    }

    // MARK: - Handling a response

    @MainActor
    private func makeContext() -> ModelContext {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @MainActor
    private func seedTarget(_ ctx: ModelContext, name: String = "Instagram") throws -> Target {
        let target = Target(displayName: name, urlScheme: "instagram", sortOrder: 0)
        ctx.insert(target)
        try ctx.save()
        return target
    }

    private func userInfo(for target: Target, closedAt: Date) -> [AnyHashable: Any] {
        [CloseReflectNotice.targetKey: target.id.uuidString,
         CloseReflectNotice.closedAtKey: String(closedAt.timeIntervalSince1970)]
    }

    /// The inline reply: a typed row, timestamped to the CLOSE, not the reply
    /// — a reply an hour later still journals against the session it
    /// describes.
    @MainActor
    func testAnInlineReplyWritesATypedRowAtTheCloseTime() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        let closedAt = now.addingTimeInterval(-3600)

        let handled = CloseReflectNotice.handle(
            actionIdentifier: CloseReflectNotice.replyActionId,
            userText: "  honestly needed that  ",
            userInfo: userInfo(for: target, closedAt: closedAt), ctx: ctx)
        XCTAssertTrue(handled)

        let rows = try ctx.fetch(FetchDescriptor<Reach>())
        XCTAssertEqual(rows.count, 1)
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(row.reflection, "honestly needed that")
        XCTAssertEqual(row.inputKind, .typed)
        XCTAssertEqual(row.surfaceKind, .closeIntent)
        XCTAssertTrue(row.intercepted, "the notification WAS the surface")
        XCTAssertEqual(row.at.timeIntervalSince1970, closedAt.timeIntervalSince1970,
                       accuracy: 0.001, "timestamped to the session end")
    }

    @MainActor
    func testAOneTapAnswerWritesTheButtonsSentence() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)

        let handled = CloseReflectNotice.handle(
            actionIdentifier: "\(CloseReflectNotice.answerActionPrefix)2",
            userText: nil,
            userInfo: userInfo(for: target, closedAt: now), ctx: ctx)
        XCTAssertTrue(handled)

        let row = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Reach>()).first)
        XCTAssertEqual(row.reflection, "I stayed on Instagram longer than I meant to.")
        XCTAssertEqual(row.inputKind, .buttons)
        XCTAssertFalse(row.reflection?.contains(GuidedScript.appToken) ?? true,
                       "the app token must never survive into the words")
    }

    /// An empty reply, an unknown action index, and a removed target all
    /// handle without writing — a skipped question leaves nothing.
    @MainActor
    func testNothingIsWrittenWithoutRealWords() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)

        XCTAssertTrue(CloseReflectNotice.handle(
            actionIdentifier: CloseReflectNotice.replyActionId, userText: "   ",
            userInfo: userInfo(for: target, closedAt: now), ctx: ctx))
        XCTAssertTrue(CloseReflectNotice.handle(
            actionIdentifier: "\(CloseReflectNotice.answerActionPrefix)9", userText: nil,
            userInfo: userInfo(for: target, closedAt: now), ctx: ctx))

        target.isTracked = false
        try ctx.save()
        XCTAssertTrue(CloseReflectNotice.handle(
            actionIdentifier: CloseReflectNotice.replyActionId, userText: "words",
            userInfo: userInfo(for: target, closedAt: now), ctx: ctx))

        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Reach>()).count, 0)
    }

    /// The body tap routes into the reflection screen in after-closing mode,
    /// carrying the close time as `startedAt` so the tapped-through row is
    /// timestamped like an inline reply. The presentation is deferred a beat
    /// (the activation-wedge fix), so the assertion waits it out.
    @MainActor
    func testTheBodyTapRoutesToTheSessionScreen() async throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        let closedAt = now.addingTimeInterval(-900)
        defer { ReflectionRouter.shared.clear() }

        XCTAssertTrue(CloseReflectNotice.handle(
            actionIdentifier: UNNotificationDefaultActionIdentifier, userText: nil,
            userInfo: userInfo(for: target, closedAt: closedAt), ctx: ctx))
        XCTAssertNil(ReflectionRouter.shared.pending,
                     "presentation waits for the scene to settle")
        try await Task.sleep(for: .seconds(1.2))

        let pending = try XCTUnwrap(ReflectionRouter.shared.pending)
        XCTAssertEqual(pending.kind, .app(target.id))
        XCTAssertEqual(pending.mode, .afterClosing)
        XCTAssertEqual(pending.surface, Surface.closeIntent.rawValue)
        XCTAssertEqual(pending.startedAt.timeIntervalSince1970,
                       closedAt.timeIntervalSince1970, accuracy: 0.001)
    }

    @MainActor
    func testAResponseWithoutOurKeysIsNotOurs() {
        XCTAssertFalse(CloseReflectNotice.handle(
            actionIdentifier: CloseReflectNotice.replyActionId, userText: "words",
            userInfo: [ReviewAnnounce.weekKey: "2026-08-23"], ctx: makeContext()))
    }

    // MARK: - The promises to the rest of the product

    /// A week containing close reflections renders the same digest as one
    /// without: `MirrorStats.reaches` is the digest's substrate, and the
    /// exclusion there keeps session notes out of everything downstream.
    @MainActor
    func testTheDigestIsBlindToCloseReflections() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        // All twelve inside one clock hour: the peak-hour pick breaks ties by
        // iteration order, so a spread fixture makes the digest itself wobble
        // between two builds of the SAME data — which is not what this test
        // is about.
        for i in 0..<12 {
            ctx.insert(Reach(target: target,
                             at: now.addingTimeInterval(-3_600 + Double(i) * 60),
                             surface: Surface.appIntent.rawValue, intercepted: true,
                             reflection: i == 0 ? "picked it up out of habit" : nil))
        }
        try ctx.save()
        let before = try XCTUnwrap(RealWeekDigest.build(ctx: ctx, now: now))

        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-1_800),
                         surface: Surface.closeIntent.rawValue, intercepted: true,
                         reflection: "I stayed on Instagram longer than I meant to.",
                         inputMethod: InputMethod.buttons.rawValue))
        try ctx.save()
        let after = try XCTUnwrap(RealWeekDigest.build(ctx: ctx, now: now))

        XCTAssertEqual(before, after,
                       "a session note must change nothing in the weekly digest")
    }

    /// The export's analysis axis (0078): `event` on every row, closes read
    /// "close", journaling reads "journal", and the payload is schema 6.
    @MainActor
    func testTheExportTellsOpensFromCloses() throws {
        let ctx = makeContext()
        let target = try seedTarget(ctx)
        let closedAt = now.addingTimeInterval(-7_200)
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-9_000),
                         surface: Surface.appIntent.rawValue, intercepted: true,
                         reflection: "wanted a break"))
        ctx.insert(Reach(target: target, at: closedAt,
                         surface: Surface.closeIntent.rawValue, intercepted: true,
                         reflection: "I feel good about that time."))
        ctx.insert(Reach(target: target, at: now.addingTimeInterval(-5_000),
                         surface: Surface.manual.rawValue, intercepted: true,
                         reflection: "just writing"))
        try ctx.save()

        let url = try XCTUnwrap(ReflectionsExport.write(ctx: ctx))
        defer { ReflectionsExport.cleanup() }
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(
            with: Data(contentsOf: url)) as? [String: Any])

        XCTAssertEqual(json["schemaVersion"] as? Int, 6)
        let rows = try XCTUnwrap(json["reflections"] as? [[String: Any]])
        XCTAssertEqual(rows.count, 3, "every row carries the axis")
        var events: [String: String] = [:]
        for row in rows {
            let text = try XCTUnwrap(row["text"] as? String)
            events[text] = try XCTUnwrap(row["event"] as? String,
                                         "every row must carry `event`")
        }
        XCTAssertEqual(events["wanted a break"], "open")
        XCTAssertEqual(events["I feel good about that time."], "close")
        XCTAssertEqual(events["just writing"], "journal")

        let closeRow = try XCTUnwrap(rows.first {
            ($0["event"] as? String) == "close"
        })
        let stamp = try XCTUnwrap(ISO8601DateFormatter().date(
            from: try XCTUnwrap(closeRow["timestamp"] as? String)))
        XCTAssertEqual(stamp.timeIntervalSince1970,
                       closedAt.timeIntervalSince1970, accuracy: 1,
                       "a close row's timestamp is the session end")
    }
}
