import SwiftUI

/// "Connect \(app) via Apple Shortcuts" (0078, replacing 0072's three-step
/// prose) — the guided walk, and the one place it is written.
///
/// This is the step every app in this category hits and most users fail at:
/// iOS offers no API to create a personal automation, so it has to be built by
/// hand and all we can do is name its ingredients exactly and open the right
/// place. The screen now does that in two layers: a diagram of the mechanics
/// (what the automation *is*), and collapsed steps of how to build it, each
/// expanding to the detail for that step. Collapsed, the whole thing reads in
/// five seconds; the detail is opt-in. Shortcuts was rebuilt in iOS 27, so
/// there are two sets of steps, and `ShortcutWalk` holds both (0094).
///
/// Shared by onboarding and by `AppSetupView`'s add-a-mirror sheet, per 0031's
/// rule that there is exactly one per-app setup surface "so they can't drift".
/// The guide owns the teaching; each host supplies its own chrome — onboarding
/// its flow, `AppSetupView` its Close and its untrack row.
struct ShortcutSetupGuide: View {
    /// What the host already provides above this view.
    ///
    /// The two hosts differ in a way the guide cannot guess at: onboarding is
    /// a bare full-screen step, while the add-a-mirror sheet arrives inside a
    /// `NavigationStack` that already carries a title and a Close button.
    /// Drawn the same in both, the sheet got two titles stacked and twice the
    /// top spacing.
    enum Chrome {
        /// No navigation bar: the guide draws its own title and the standard
        /// top inset for a bar-less screen.
        case standalone
        /// A navigation bar above, carrying the title. The guide starts at the
        /// subtitle, on the ordinary under-bar spacing the home screen uses.
        case underNavigationBar
    }

    let target: Target
    /// Called by the secondary action only ("Set up later", or "Done" once
    /// Shortcuts has been opened). "Open Shortcuts" deliberately does NOT
    /// call it: the user comes back mid-build, and a guide that finished
    /// itself on the way out greeted them with the instructions gone.
    var onDone: () -> Void
    /// Hosts that can untrack render a row for it; onboarding passes nil.
    var onUntrack: (() -> Void)?
    var chrome: Chrome = .standalone

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The one open accordion row, if any. One at a time: the open row is the
    /// current step, and a fully-expanded card is the wall of text this
    /// design exists to kill. Per-presentation UI state, never persisted.
    @State private var expandedStep: Int?

    /// Whether "Open Shortcuts" has been tapped this presentation. Once it
    /// has, "Set up later" is a lie — they are setting up right now — so the
    /// secondary reads "Done" instead. Not persisted: a fresh arrival at the
    /// screen starts the offer over.
    @State private var openedShortcuts = false

    /// Scrolled far enough into the steps that the escape hatch yields its
    /// row to content (Ananta, 2026-08-24). Driven by the scroll offset.
    @State private var scrolledIntoSteps = false

    /// The test (0078): when the test launch left the app, and what came of it.
    /// `testStartedAt` non-nil means a verdict is owed the next time the app
    /// is active; both are per-presentation, like the accordion itself.
    #if DEBUG
    @State private var testOnAppear = false
    #endif
    @State private var testStartedAt: Date?
    @State private var testResult: TestVerdict?
    /// 0094 — have they left since the test began? Only a mirror we cannot open
    /// needs asking: its test starts with them still here.
    @State private var leftForTest = false
    @Environment(\.scenePhase) private var scenePhase

    /// The test's four endings. The two self-resolving misconfigurations are
    /// deliberately absent: "Ask Each Time" gets iOS's own picker at fire
    /// time, and an empty App field foregrounds the incomplete-setup screen
    /// from the intent's nil-target branch.
    private enum TestVerdict: Equatable {
        case working
        case wrongApp(String)
        case didNotFire
        case openFailed
        case paused
    }

    private var app: String { target.displayName }

    /// Title Case, per the app's rule on `PrimaryAction`: short prepositions
    /// stay lowercase, so "via" does.
    private var title: String { "Connect \(app) via Apple Shortcuts" }

    /// Silent never asks (0094), and this comes right after somebody picked it.
    private var asks: Bool { target.mirrorStyle != .count }

    private var subtitle: Text {
        Text("Impulse Mirror uses Apple Shortcuts to \(asks ? "appear" : "notice") when you reach for \(app). Setup will take ")
        + Text("about a minute").fontWeight(.semibold)
        + Text(".")
    }

    var body: some View {
        ScrollViewReader { proxy in
            guide(ShortcutWalk(.current, app: app, opensApp: !target.isCustom), proxy)
        }
    }

    private func guide(_ walk: ShortcutWalk, _ proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Standalone draws its own header, in the shared component the
                // picker uses, so the two steps of the flow keep one rhythm.
                // Under a bar the title is the bar's, so only the line is
                // drawn — the sheet got two stacked titles when it was not.
                if chrome == .standalone {
                    OnboardingScreenHeader(title: title, subtitle: subtitle)
                } else {
                    subtitle
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ConnectDiagram(app: app, lastStep: target.isCustom
                               ? CustomMirrorCopy.diagramEnd(app, style: target.mirrorStyle)
                               : "\(app) opens",
                               asks: asks)
                    .padding(.top, OnboardingScreenHeader.toContent)

                SectionLabel("How to connect")
                    .padding(.top, Tokens.Space.xl)

                Card {
                    ForEach(Array(walk.steps.enumerated()), id: \.offset) { index, step in
                        if index > 0 {
                            CardDivider(inset: Self.dividerInset)
                        }
                        AccordionStepRow(number: index + 1,
                                         title: step.title,
                                         expandedStep: $expandedStep) {
                            if let detail = step.detail {
                                drawerText(detail)
                            }
                            ShortcutStepArt(drawing: step.drawing, app: app,
                                            appInTrigger: walk.appInTrigger)
                                .padding(.top, Tokens.Space.m)
                                .padding(.bottom, Tokens.Space.s)
                        }
                        .id(Self.stepId(index + 1))
                    }
                    // The test (0078). Not one of the walk's steps because its
                    // drawer is a live thing — a launch button and a verdict —
                    // rather than copy and a drawing.
                    CardDivider(inset: Self.dividerInset)
                    AccordionStepRow(number: walk.testNumber,
                                     title: "Test your mirror",
                                     expandedStep: $expandedStep) {
                        testDrawer
                    }
                    .id(Self.stepId(walk.testNumber))
                }
                .padding(.top, Tokens.Space.m)
                // One attachment for all the rows, on the card: attached per
                // row, every observer of the same value would tick at once.
                // `toggled` — a drawer opening or closing is a state flip,
                // and the light impact is the quietest beat in the vocabulary
                // (Ananta, 2026-08-24: "minor").
                .sensoryFeedback(Motion.Feedback.toggled, trigger: expandedStep)

                if let onUntrack {
                    UntrackRow(app: app, action: onUntrack)
                        .padding(.top, Tokens.Space.xl)
                }
            }
            .padding(.horizontal, Tokens.gutter)
            // Bar-less screens open on the standard inset; under a bar, the
            // ordinary under-bar step the home screen uses.
            .padding(.top, chrome == .standalone ? OnboardingLayout.topInset : Tokens.Space.m)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: GuideScrollOffsetKey.self,
                                           value: geo.frame(in: .named("guideScroll")).minY)
                }
            )
        }
        .coordinateSpace(name: "guideScroll")
        // The preference path below is the iOS 17 fallback only: on modern
        // iOS the ScrollView coalesces GeometryReader preference updates and
        // the offset never arrives during a scroll (device, 2026-08-24).
        // `onScrollGeometryChange` is the supported way.
        .onPreferenceChange(GuideScrollOffsetKey.self) { minY in
            setScrolledIntoSteps(minY < -72)
        }
        .guideScrollTracking(threshold: 72) { scrolled in
            setScrolledIntoSteps(scrolled)
        }
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            // The accordion made this the first screen long enough to scroll
            // beneath its buttons, so the footer carries its own ground: a
            // short fade into solid surface (Ananta, 2026-08-24 — a fade, not
            // the hard edge the first fix drew).
            actionFooter
        }
        // Opening a row brings it to the top of the viewport (Ananta,
        // 2026-08-24): a tall drawing opened low on the screen was otherwise
        // mostly below the fold, and the user scrolled after every tap. In
        // the same animation as the expansion, so the two read as one motion;
        // under Reduce Motion the jump still happens, unanimated, because
        // landing on the content is the point and losing it is worse than a
        // cut. Closing a row scrolls nothing — taking the scroll position
        // away on a collapse is the instability this screen was cured of.
        .onChange(of: expandedStep) { _, step in
            guard let step else { return }
            withAnimation(reduceMotion ? nil : Motion.content) {
                proxy.scrollTo(Self.stepId(step), anchor: .top)
            }
        }
        // And again while the drawer opens (0094). A scroll goes only as far as
        // the page reaches at that moment, and the page grows with the drawer, so
        // the last steps stayed low: the test opened with its button behind "Open
        // Shortcuts". A step that is at the top already does not move.
        .task(id: expandedStep) {
            guard let step = expandedStep else { return }
            for _ in 1...3 {
                guard (try? await Task.sleep(for: .seconds(0.15))) != nil else { return }
                withAnimation(reduceMotion ? nil : Motion.content) {
                    proxy.scrollTo(Self.stepId(step), anchor: .top)
                }
            }
        }
        #if DEBUG
        .onAppear {
            if testOnAppear {
                testOnAppear = false
                beginTest()
            }
        }
        #endif
        // The test's verdict (0078). Delivered when this app comes forward
        // again after a test launch — which happens twice on success: once
        // when the intercept escalates over the target (the fire is recorded
        // BEFORE escalation, so `working` lands even then), and again when
        // the user comes back for good.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { leftForTest = true }
            guard phase == .active, let started = testStartedAt,
                  leftForTest || !target.isCustom else { return }
            testStartedAt = nil
            // Every verdict is windowed to THIS test (review, 2026-08-24):
            // the sticky `hasFired` alone called a deleted automation
            // "Working" from a firing months old.
            if let last = AutomationVerification.lastFiring, last.at >= started {
                if last.targetId == target.id {
                    testResult = .working
                } else {
                    // A firing for another app inside the window. Usually the
                    // action's App field aimed wrong — but it can also be a
                    // detour into another working mirror, which the data
                    // cannot distinguish; the copy hedges accordingly.
                    let name = TargetStore.shared.target(id: last.targetId)?.displayName
                        ?? "another app"
                    testResult = .wrongApp(name)
                }
            } else {
                testResult = .didNotFire
            }
        }
        // A verdict pushes Try Again down, on iOS 27 all the way behind the
        // footer. So it comes up, as far as the page goes, the way an opened
        // row does (0094).
        .onChange(of: testResult) { _, verdict in
            guard verdict != nil else { return }
            if verdict != .working { ScreenCooldown.testCameToNothing(target.id) }
            withAnimation(reduceMotion ? nil : Motion.content) {
                proxy.scrollTo(Self.verdictId, anchor: .top)
            }
        }
    }

    /// Prepare both windows before launching the app. A SwiftUI change
    /// observer may otherwise run after Shortcuts has already fired.
    private func beginTest() {
        let now = Date()
        ScreenCooldown.testWillStart(target.id, style: target.mirrorStyle, now: now)
        testResult = nil
        testStartedAt = now
        leftForTest = false
    }

    /// The test's drawer: the invitation, the verdict when there is one, and
    /// the launch button. The button launches WITHOUT stamping
    /// `RetriggerGuard` — the intercept's own Continue stamps precisely so
    /// the automation's echo is swallowed, and here the echo is the test.
    @ViewBuilder
    private var testDrawer: some View {
        // 0090 — what "working" looks like depends on the style, and a test
        // that promises a screen to a Silent mirror reads as a broken mirror.
        drawerText(testInvitation)
        if let testResult {
            testVerdict(testResult)
                .id(Self.verdictId)
                .padding(.top, Tokens.Space.m)
        }
        if target.isCustom, testStartedAt != nil {
            verdictText(CustomMirrorCopy.testWaiting(app))
                .padding(.top, Tokens.Space.m)
                .padding(.bottom, Tokens.Space.s)
        } else if testResult != .working {
            Button {
                // A paused mirror fires silently, so a test during a pause
                // could only mislead — say so instead of launching (review,
                // 2026-08-24).
                guard !InterceptionPause.isPaused()
                        && !TargetPause.isPaused(target.id) else {
                    testResult = .paused
                    return
                }
                beginTest()
                // 0094 — there is nothing to launch, so opening it is theirs to
                // do. The verdict on the way back is the same one.
                if target.isCustom { return }
                TargetLauncher.open(target) { opened in
                    if !opened {
                        testResult = .openFailed
                        testStartedAt = nil
                    }
                }
            } label: {
                Text(testResult != nil ? "Try Again"
                     : target.isCustom ? CustomMirrorCopy.testAction : "Open \(app)")
                    .font(.amAction)
                    .foregroundStyle(Tokens.textPrimary)
                    .padding(.horizontal, Tokens.Space.l)
                    .frame(height: Tokens.secondaryHeight)
                    .background(Capsule().strokeBorder(Tokens.outline,
                                                       lineWidth: Tokens.outlineWidth))
            }
            .buttonStyle(.pressable)
            .padding(.top, Tokens.Space.m)
            .padding(.bottom, Tokens.Space.s)
        }
    }

    /// The invitation, per style (0090). All three styles need this same
    /// automation — it is the automation that counts — so all three are
    /// tested here; only the promise differs.
    private var testInvitation: String {
        if target.isCustom {
            return CustomMirrorCopy.testNote(app, style: target.mirrorStyle)
        }
        switch target.mirrorStyle {
        case .screen:
            return "Tap below. \(app) should open with your mirror in front of it."
        case .notification:
            return "Tap below. \(app) should open, and a push notification should "
                 + "arrive a moment later."
        case .count:
            return "Tap below. \(app) should open with nothing in front of it, and "
                 + "your mirror should count it."
        }
    }

    @ViewBuilder
    private func testVerdict(_ verdict: TestVerdict) -> some View {
        switch verdict {
        case .working:
            HStack(spacing: Tokens.Space.s) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Text("Working. \(app) is connected.")
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.textPrimary)
            }
            .padding(.bottom, Tokens.Space.s)
            .accessibilityElement(children: .combine)
        case .wrongApp(let other):
            verdictText("Your mirror ran for \(other), not \(app). If that "
                        + "isn\u{2019}t what you expected, open the automation in Shortcuts and "
                        + (target.isCustom ? CustomMirrorCopy.wrongApp(app)
                                           : "set App to \(app). Same app, both places."))
        case .paused:
            verdictText("Impulse Mirror is paused right now, so a test "
                        + "wouldn\u{2019}t show anything. Resume first, then test.")
        case .didNotFire:
            // Deliberately short: the checklist for "configured correctly" IS
            // the steps sitting directly above this row, each with its
            // picture. A compressed restatement here would be a second, worse
            // copy of them. The hint names what no step does (0094).
            verdictText("Your mirror didn\u{2019}t run. Double check that your "
                        + "automation is configured correctly."
                        + ShortcutsVersion.current.didNotRunHint)
        case .openFailed:
            verdictText("\(app) didn\u{2019}t open. Is it installed on this device?")
        }
    }

    private func verdictText(_ s: String) -> some View {
        Text(s)
            .font(.amBody)
            .foregroundStyle(Tokens.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The shared voice of every drawer's copy line. The steps arrive with
    /// their link already read (`ShortcutWalk.copy`); a plain `String` is shown
    /// exactly as it is, because it may hold an app's name (0094).
    private func drawerText(_ s: AttributedString) -> some View {
        Text(s)
            .font(.amBody)
            .foregroundStyle(Tokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Tokens.Space.s)
    }

    private func drawerText(_ s: String) -> some View {
        drawerText(AttributedString(s))
    }

    private static func stepId(_ number: Int) -> String { "step-\(number)" }
    private static let verdictId = "verdict"

    private var actionFooter: some View {
        ActionStack {
            // The escape hatch, and the only one in the flow (0072): this
            // is the step a person may genuinely be unable to finish right
            // now, and stranding them here is worse than letting them out
            // with the Mirror created and the automation pending. After
            // Shortcuts has been opened it reads "Done", and it is also
            // how the screen ends: the primary no longer finishes, so the
            // guide survives the round trips a real build takes.
            //
            // Onboarding only: under a navigation bar the host's Close is
            // this same exit, and two ways out of one screen read as a
            // question (Ananta, 2026-08-24). And only near the top: once
            // the user has scrolled into the steps they are setting up, not
            // leaving, and the ghost's row is better spent on content —
            // scrolling back up brings the exit back.
            if chrome == .standalone && !scrolledIntoSteps {
                SecondaryAction(openedShortcuts ? "Done" : "Set up later",
                                action: onDone)
            }
            PrimaryAction("Open Shortcuts") {
                // The bare scheme, not step 1's link: that link navigates
                // on every tap (and on iOS 27 makes another empty shortcut),
                // so returning to a half-built automation lost the user's
                // place. The bare scheme foregrounds Shortcuts as it was,
                // and step 1 says where to go from there. And no onDone():
                // finishing on the way out is how the instructions
                // vanished before the user was done reading them.
                if let url = ShortcutsApp.app { openURL(url) }
                openedShortcuts = true
            }
        }
        .padding(.top, Tokens.Space.l)
        .background {
            // The blur-gradient fade Ananta asked for (2026-08-24), built by
            // hand: a material masked by a vertical gradient, so the ground
            // is genuinely blurred content fading in — the header's look.
            // The fade lives in the top-padding strip, IN POINTS: a
            // fractional mask put the taller standalone footer's ghost
            // button in the transparent zone, raw text over text (device
            // screenshot, 2026-08-24). Regular material, not thin — thin
            // barely frosted the pale card beneath.
            Rectangle()
                .fill(.regularMaterial)
                .mask(
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: Tokens.Space.l)
                        Rectangle().fill(Color.black)
                    }
                )
                .ignoresSafeArea()
        }
    }

    private func setScrolledIntoSteps(_ scrolled: Bool) {
        guard scrolled != scrolledIntoSteps else { return }
        withAnimation(reduceMotion ? nil : Motion.response) {
            scrolledIntoSteps = scrolled
        }
    }

    /// The divider starts where the step titles do: past the row's leading
    /// gutter, the 30pt number circle, and the gap after it.
    private static let dividerInset = Tokens.gutter + 30 + Tokens.Space.m
}

/// The visible untrack affordance. Shared by the setup guide and the working
/// mirror's manage sheet, so there is one account of what removal does.
///
/// It is `DestructiveAction`, the same red capsule the mirror screen ends with
/// (Ananta, 2026-09-08). It used to be a `minus.circle` label reading
/// "Remove <App> Mirror" over two sentences of caption, and it disagreed with
/// itself at both ends: the drawer it opens asks "Remove the <App> mirror?"
/// and commits with "Remove Mirror", so one act was title-cased and app-named
/// here, lower-cased and article-led a tap later. Three surfaces, one verb,
/// settles it.
///
/// The caption went with the icon. 0076 kept it in step with the removal
/// confirm — which is the argument for deleting it rather than for having it:
/// `RemoveMirrorSheet` states the same four consequences as a list, before
/// anything happens, which is where a consequence belongs. Nothing is lost but
/// the second copy that had to be maintained.
struct UntrackRow: View {
    let app: String
    let action: () -> Void

    var body: some View {
        DestructiveAction("Remove Mirror", action: action)
            .accessibilityHint("Stops asking before \(app) opens")
    }
}

private extension View {
    /// Scroll-past-threshold tracking through the supported API on iOS 18+
    /// (macOS 15+); older OSes keep the caller's preference-key fallback.
    @ViewBuilder
    func guideScrollTracking(threshold: CGFloat,
                             onChange: @escaping (Bool) -> Void) -> some View {
        if #available(iOS 18, macOS 15, *) {
            onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > threshold
            } action: { _, scrolled in
                onChange(scrolled)
            }
        } else {
            self
        }
    }
}

/// The guide content's offset in its scroll view; negative once scrolled.
private struct GuideScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// The mechanics diagram (0078): what the automation does, drawn before the
/// steps say how to build it. You reach for the app, the mirror asks why, the
/// app opens. The tiles are still; the dots carry the only motion — one pulse
/// traveling left to right, tracing the reach through the mirror. The pulse
/// is `OnboardingMotion.connectDot`, the sanctioned exception named there.
private struct ConnectDiagram: View {
    let app: String
    /// Handed in, because on a mirror the person named themself (0094) the last
    /// step can be theirs, and the picture must not promise it.
    let lastStep: String
    /// False for Silent, which only counts (0094).
    let asks: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The row height every tile and dot group centers in; also the halo's
    /// diameter, which is what sets it.
    private static let rowHeight: CGFloat = 88
    private static let tileSide: CGFloat = 64

    /// One shared clock for the three scoped `TimelineView`s below, so the
    /// waves and the mirror's moment hold their phase relationship exactly.
    /// Scoped timelines, not one wrapping the whole drawing (review,
    /// 2026-08-24): `TimelineView(.animation)` re-invokes its closure every
    /// display frame, and only the dots and the halo consume the clock — the
    /// tiles and captions were being rebuilt at up to 120Hz for nothing.
    @State private var origin = Date()

    private func clock(_ date: Date) -> Double? {
        reduceMotion ? nil : date.timeIntervalSince(origin)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Tokens.Space.s) {
            column(caption: "you reach for \(app)") {
                squareTile("bubble.left")
            }
            dots(gap: 0)
            column(caption: asks ? "your mirror asks why" : "your mirror counts it") {
                mirrorTile
            }
            dots(gap: 1)
            column(caption: lastStep) {
                squareTile("arrow.up.right")
            }
        }
        // One utterance: the diagram is a sentence drawn as a picture, and
        // three tiles plus captions read as six stops saying less.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You reach for \(app). Your mirror \(asks ? "asks why" : "counts it"). \(lastStep).")
    }

    private func column(caption: String,
                        @ViewBuilder tile: () -> some View) -> some View {
        VStack(spacing: Tokens.Space.m) {
            tile()
                .frame(height: Self.rowHeight)
            Text(caption)
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private func squareTile(_ symbol: String) -> some View {
        RoundedRectangle(cornerRadius: Tokens.bannerRadius, style: .continuous)
            .fill(Tokens.chip)
            .frame(width: Self.tileSide, height: Self.tileSide)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(Tokens.onChip)
            )
    }

    /// The middle tile is the mirror, and the emphasized one: a circle where
    /// its neighbours are squares, larger, with a halo. The halo is a flat
    /// concentric fill, not a glow — softness is a foreign material here.
    ///
    /// The mirror as the round mic disc (Ananta, 2026-08-24, third pass —
    /// after a generic phone and then a rimmed pane both missed): "your
    /// mirror asks why" is a voice-first ask, and the tap-to-speak disc
    /// with its mic is the exact control the user meets when the mirror
    /// first fires. Mockup 38a's halo, no outline, and the sheen still
    /// crosses on the wave's arrival.
    private var mirrorTile: some View {
        ZStack {
            Circle()
                .fill(Tokens.chip)
                .opacity(0.45)
                .frame(width: Self.rowHeight, height: Self.rowHeight)
            Circle()
                .fill(Tokens.chip)
                .frame(width: 66, height: 66)
                .overlay(
                    Image(systemName: asks ? "mic" : "number")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(Tokens.onChip)
                )
                .overlay {
                    // Only the sheen consumes the clock, so only the sheen
                    // lives inside the timeline — the disc and glyph are
                    // built once, same discipline as the dots.
                    TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { tl in
                        // Over the glyph: the light is on the glass in front.
                        if let sheen = OnboardingMotion.connectSheen(clock(tl.date)) {
                            MirrorSheen(span: 66, position: sheen,
                                        tint: OnboardingArt.discGlint,
                                        widthRatio: 0.7, profile: .feathered)
                        }
                    }
                }
                .clipShape(Circle())
        }
    }

    /// Three dots of a six-dot story: indices 0-2 carry the wave into the
    /// mirror, 3-5 carry it out after the mirror's moment. At rest the dots
    /// are plain sand — the mockup's static frame; the pulse darkens each in
    /// turn with an ink overlay, which adapts where a fixed gold would not.
    private func dots(gap: Int) -> some View {
        TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { tl in
            let t = clock(tl.date)
            HStack(spacing: Tokens.Space.s) {
                ForEach(0..<3, id: \.self) { i in
                    let pulse = OnboardingMotion.connectDot(t,
                                                            index: gap * 3 + i,
                                                            of: 6)
                    Circle()
                        .fill(Tokens.chip)
                        .overlay(
                            Circle()
                                .fill(Tokens.textPrimary)
                                .opacity(0.55 * pulse)
                        )
                        .frame(width: 6, height: 6)
                }
            }
        }
        .frame(height: Self.rowHeight)
    }
}

/// One collapsible step (0078). A custom row rather than `DisclosureGroup`:
/// the native control fights non-default styling (bounce on expand, chevron
/// ownership) and its accessibility label swallows the expanded content. Here
/// the label sits on the header button, so the detail stays independently
/// readable.
private struct AccordionStepRow<Drawer: View>: View {
    let number: Int
    let title: String
    @Binding var expandedStep: Int?
    /// What the row reveals: copy and a drawing for a build step, the live
    /// test in the last row. The row owns the header, the reveal mechanics,
    /// and the accessibility shape; the drawer owns only its content.
    @ViewBuilder var drawer: () -> Drawer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isExpanded: Bool { expandedStep == number }

    /// Once opened, the drawer stays mounted so re-opening reveals instantly.
    @State private var everOpened = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                // The drawer's content goes in first, while the row still stands where it
                // did (0094). Put in together with the movement it was at its final place
                // at once, and showed its lower part while the row was still on the way.
                everOpened = true
                withAnimation(reduceMotion ? nil : Motion.content) {
                    expandedStep = isExpanded ? nil : number
                }
            } label: {
                HStack(alignment: .center, spacing: Tokens.Space.m) {
                    Text("\(number)")
                        .font(.amLabel)
                        .foregroundStyle(Tokens.onChip)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Tokens.chip))
                    Text(title)
                        .font(.amBody.weight(.semibold))
                        .foregroundStyle(Tokens.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.amCaption.weight(.semibold))
                        .foregroundStyle(Tokens.textTertiary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Step \(number). \(title)")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Collapses the details."
                                          : "Expands the details.")

            // Always present, revealed by an animated, clipped height — not
            // `if isExpanded` insertion. Inserted content cross-fades while
            // both rows' frames move, so switching drawers briefly showed the
            // closing row's art half-transparent over the divider and the
            // opening one fading in beneath it: the churn Ananta could feel
            // but not name (2026-08-24). A clipped drawer conceals and
            // reveals fully-opaque content, so the only motion is the edge.
            // One full-width block below the header, everything sharing a
            // left edge (Ananta, 2026-08-24): content hanging at the title's
            // indent while the drawing spanned the row gave the open step a
            // ragged left edge — the eye re-anchored twice on the way from
            // title to picture.
            VStack(alignment: .leading, spacing: 0) {
                // Mounted on first expansion and kept thereafter (review,
                // 2026-08-24): every drawer permanently built behind
                // their clips meant hundreds of hidden views re-evaluated on
                // every state change. `.identity` so the first mount arrives
                // with no insertion fade — the fade-while-moving churn is the
                // thing this drawer design exists to prevent.
                if everOpened {
                    drawer()
                        .transition(.identity)
                }
            }
            // As wide as the row from the start (0094). Empty it had no width, so the
            // first opening also grew sideways and cut the drawing off at the right.
            .frame(maxWidth: .infinity, alignment: .leading)
            // fixedSize first: without it the animating frame PROPOSES its
            // in-between heights to the content, and the drawing re-lays-out
            // every frame — its parts visibly moving relative to each other
            // (Ananta, 2026-08-24). Fixed, the content holds its ideal size
            // and the clip edge reveals one rigid image.
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: isExpanded ? nil : 0, alignment: .top)
            .clipped()
            // `clipped()` clips drawing, not touches (review, 2026-08-24):
            // without this, a collapsed drawer's full-height content overhung
            // the card invisibly and the test's launch button answered taps on
            // blank paper.
            .allowsHitTesting(isExpanded)
            .accessibilityHidden(!isExpanded)
        }
        // m + xs, not m: rows at 16pt read as a table rather than as
        // tappable steps, and the extra step per row is where most of the
        // card's new air comes from (Ananta, 2026-08-24 — "a little
        // cramped").
        .padding(.vertical, Tokens.Space.m + Tokens.Space.xs)
        .padding(.horizontal, Tokens.gutter)
    }
}

#if DEBUG
extension ShortcutSetupGuide {
    /// The guide with its test just begun, which is otherwise a tap away (0094).
    init(testing target: Target) {
        self.init(target: target, onDone: {})
        _testOnAppear = State(initialValue: true)
    }
}
#endif
