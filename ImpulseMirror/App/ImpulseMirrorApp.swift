import SwiftUI
import SwiftData

@main
struct ImpulseMirrorApp: App {
    @State private var router = ReflectionRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    /// 0072 — resolved ONCE, in `init`, and never re-derived from the gate.
    /// Two reasons it is a stored decision rather than a computed one: the
    /// first rendered frame must already be correct (a `fullScreenCover` over
    /// the home would flash the empty state underneath it on a first launch),
    /// and the gate's "has Mirrors" signal goes true the moment the flow
    /// creates a target — a root that kept asking would swap the screen out
    /// from under the user mid-flow.
    @State private var showOnboarding: Bool
    @State private var onboardingPresenter = OnboardingPresenter.shared
    #endif
    #if DEBUG
    @State private var debugDiagnostics = false
    @State private var debugReport = false
    #endif
    /// Held for the process lifetime (0061). Not `_ =` — a discarded `Task` is
    /// still retained by its own execution, but naming it says the lifetime is
    /// deliberate and gives anything that ever needs to stop listening a handle.
    private let transactionListener: Task<Void, Never>

    init() {
        // 0050 — the weekly pre-warm's launch handlers. In init, not the .task
        // below: BGTaskScheduler requires every handler to be registered before
        // the app finishes launching.
        BackgroundReviewTask.register()
        #if os(iOS)
        // 0056 — the ready notification's tap routing. Also in init, and for the
        // same class of reason: a tap that cold-starts the app is delivered
        // before any `.task` runs, and without a delegate installed by then it
        // is dropped. No permission is requested here — that happens lazily, at
        // the first moment there is a review worth announcing.
        ReviewNotificationDelegate.shared.install()
        #endif
        // 0061 — the StoreKit transaction listener. In init for the reason Apple
        // states outright: a transaction that arrives while nothing is listening
        // is re-delivered on every launch until something finishes it, and an
        // Ask-to-Buy purchase approved while the app was closed arrives exactly
        // that way. It finishes non-study strays only; study consumables are
        // settled solely by `resumeUnfinished` in the bootstrap task below.
        transactionListener = StudyPurchase.startListening()
        #if os(iOS)
        // 0072 — the gate, read before the first frame. Touching
        // `AppDatabase.shared` here is not a new cost: `.modelContainer` below
        // builds the same singleton during this launch anyway.
        //
        // The rewind comes first and only fires under a debug override, which
        // is what makes "present onboarding every launch" mean *the whole
        // flow* rather than "resume at whichever screen was reached last".
        OnboardingGate.rewindIfForced()
        OnboardingGate.completeIfSetupFinished()
        _showOnboarding = State(initialValue:
            OnboardingGate.shouldPresent(ctx: AppDatabase.shared.context))
        #endif
        #if DEBUG
        // 0035 — arm a 1-hour pause so the home banner (and the Settings row's
        // paused state) can be validated in the Simulator. In init, not the .task
        // below: the home view reads the pause state in onAppear, which runs first.
        if ProcessInfo.processInfo.arguments.contains("-previewPaused") {
            InterceptionPause.pause(until: PausePreset.oneHour.endDate())
        }
        #endif
    }

    /// The app's root content (0072). A `ZStack`, not a `Group`: a `Group`
    /// propagates its modifiers to each child, so the `.task` bootstrap below
    /// would attach to whichever branch is showing and **re-run** when
    /// onboarding hands over to the home screen — a second `LegacyCleanup`
    /// sweep and a second `WebIngest` per launch. The stack is one stable view
    /// that owns the bootstrap, the reflection cover, and the deep-link handler
    /// regardless of what is inside it.
    ///
    /// That the reflection cover lives out here is also what lets the guided
    /// walk's live test work when it lands: the real intercept fires while
    /// onboarding is on screen, and it must appear *above* it.
    @ViewBuilder
    private var root: some View {
        ZStack {
            #if os(iOS)
            if showOnboarding {
                // A cross-fade out, where the steps *inside* the flow slide.
                // The difference is deliberate: sliding says "one more step of
                // this", and the home screen is not one — it is the app the
                // flow was preparing. The first frame is unaffected either way,
                // since `showOnboarding` starts at its resolved value and an
                // initial render animates nothing.
                OnboardingHost {
                    withAnimation(Motion.transition) { showOnboarding = false }
                }
                .transition(.opacity)
            } else {
                HomeView()
                    .transition(.opacity)
            }
            #else
            // macOS never onboards (0072): interception there is the
            // NSWorkspace activation observer, not Shortcuts automations, so
            // the flow's whole subject is absent. The Mac target compiles all
            // of ImpulseMirror/, so the code above still has to build here —
            // it just never runs.
            HomeView()
            #endif
        }
    }

    var body: some Scene {
        WindowGroup {
            root
                .task {
                    LegacyCleanup.run()                          // 0054 — pre-0054 residue sweep
                    WebIngest.run()                              // 0033 — captures, fresh rules
                    // 0083 WP5 — settle any study purchase a previous run left
                    // unfinished (provision → record → finish; the desk's
                    // idempotency makes the retry free). Behind the ProBeta
                    // gate for the same load-bearing reason as the wake's: the
                    // unit-test host launches locked, so a test suite's
                    // StoreKit transactions are never settled against the
                    // production desk by the host racing them.
                    if ProBeta.shared.isActive {
                        await StudyPurchase.resumeUnfinished(history: StudyStore.shared)
                    }
                    // On-device crash/hang awareness (0015) — no network, no
                    // third party; shared only if the user opts in when reporting.
                    CrashDiagnostics.shared.start()
                    // 0052 — the operational and product streams. Both check
                    // consent themselves and both no-op without a credential, so
                    // this is a no-op on a fresh clone and for anyone opted out.
                    CrashReporter.shared.startIfConsented()
                    UsageAnalytics.shared.startIfConsented()
                    #if DEBUG
                    // Preview affordances need targets to exist; seeding no longer
                    // creates any, so seed a couple here for the preview args.
                    let previewArgs = ["-previewFirstReflection", "-previewSecondReflection", "-previewPaused"]
                    if previewArgs.contains(where: { ProcessInfo.processInfo.arguments.contains($0) }),
                       TargetStore.shared.all().isEmpty {
                        let ctx = AppDatabase.shared.context
                        for (i, name) in ["Instagram", "YouTube"].enumerated() {
                            if let e = SchemeRegistry.known.first(where: { $0.name == name }) {
                                let t = Target(displayName: e.name, urlScheme: e.scheme,
                                               sfSymbol: e.symbol, sortOrder: i)
                                ctx.insert(t)
                                // 0077 — open a backdated observation window.
                                // This is the one target-creating path outside
                                // `MirrorCreation`, and without a window every
                                // seeded day reads as unobserved: the preview
                                // mirror draws no bars at all and captions
                                // itself "blank because the mirror was
                                // removed". Backdated well past anything
                                // `DemoSeed` writes, so the seeded history
                                // falls inside it.
                                t.beginObserving(
                                    at: Calendar.current.date(byAdding: .day, value: -90,
                                                              to: Date()) ?? Date(),
                                    in: ctx)
                            }
                        }
                        try? ctx.save()
                    }
                    // Test affordance: auto-open the reflection for the first
                    // target so the UI can be validated headlessly in the Simulator.
                    if ProcessInfo.processInfo.arguments.contains("-previewFirstReflection"),
                       let first = TargetStore.shared.all().first {
                        DemoSeed.seedMirror(AppDatabase.shared.context)   // so trends show
                        ReflectionRouter.shared.begin(targetId: first.id, surface: Surface.preview.rawValue)
                    }
                    // Open the reflection for the *second* target, whose seeded
                    // words read differently — to eyeball both voices.
                    if ProcessInfo.processInfo.arguments.contains("-previewSecondReflection") {
                        DemoSeed.seedMirror(AppDatabase.shared.context)
                        let all = TargetStore.shared.all()
                        if all.count > 1 {
                            ReflectionRouter.shared.begin(targetId: all[1].id, surface: Surface.preview.rawValue)
                        }
                    }
                    // (-previewMirror died with the multi-mirror home, 0083
                    // WP9: the home shows a study dashboard now, and
                    // -previewDemoStudy is the affordance that seeds one.)
                    // 0051 — open the diagnostics screen headlessly, with a couple
                    // of ledger rows seeded, so its rendering can be validated.
                    if ProcessInfo.processInfo.arguments.contains("-previewDiagnostics") {
                        FailureLog.shared.record(.reviewDigestEmpty, detail: "2026-07-19")
                        FailureLog.shared.record(.dataSaveThrew, detail: "saveContent()")
                        debugDiagnostics = true
                    }
                    // The no-app screen (0031): the per-app incomplete-setup notice.
                    if ProcessInfo.processInfo.arguments.contains("-previewIncompleteSetup") {
                        ReflectionRouter.shared.beginIncompleteSetup()
                    }
                    // 0083 WP5 — the pre-seeded demo study (gate D4): a
                    // reportReady study rendered from the dense fixture, so
                    // the report surface (WP7) and App Review's walk-through
                    // have a completed week to open without living one.
                    if ProcessInfo.processInfo.arguments.contains("-previewDemoStudy") {
                        DemoSeed.seedDemoStudy(AppDatabase.shared.context)
                    }
                    // (-previewWrapped died with the old home, 0083 WP9: the
                    // card deck's presentation cover lived on the multi-mirror
                    // home, which is gone — WP7's swap PR deletes the deck.)
                    // 0083 WP7 — present the study report rendered from a
                    // frozen golden, so the long scroll can be validated
                    // headlessly in the Simulator:
                    //   -previewReport [-previewReportSparse]
                    if ProcessInfo.processInfo.arguments.contains("-previewReport") {
                        debugReport = true
                    }
                    // (The weekly-writer affordances — -previewWeeklyBackground,
                    // -previewEntitledReview, -previewProvisionedReview — died
                    // with the weekly review and its e2e workflows, 0080 swap /
                    // WP10 sweep. The desk key route itself is still pokeable
                    // from a device via Settings → Developer → Pilot Desk.)
                    // 0033 — seed a tracked web rule (domain + a page-scoped one) and
                    // publish to the App Group, so the Safari-extension flow can be
                    // exercised in the Simulator without tapping through capture first.
                    if ProcessInfo.processInfo.arguments.contains("-previewWebTracking") {
                        let ctx = AppDatabase.shared.context
                        if WebTargetStore.shared.all().isEmpty {
                            ctx.insert(WebTarget(host: "example.com", displayName: "example.com"))
                            ctx.insert(WebTarget(host: "example.org", displayName: "example.org",
                                                 matchScope: WebMatchScope.page, path: "/tracked",
                                                 sortOrder: 1))
                            try? ctx.save()
                        }
                        WebRulesPublisher.publish()
                        if ProcessInfo.processInfo.arguments.contains("-previewWebReflection"),
                           let first = WebTargetStore.shared.all().first {
                            ReflectionRouter.shared.beginWeb(targetId: first.id,
                                                             returnURL: URL(string: "https://\(first.host)/feed"),
                                                             surface: Surface.preview.rawValue)
                        }
                    }
                    #endif
                }
                // The arrival shield (0084): while an outside-caused
                // reflection is pending, plain paper covers the app's own UI
                // so the cover's slide reveals quiet surface, not a flash of
                // whatever screen stood beneath. Inserted with the same state
                // change that presents, and unanimated by default, so it is
                // up before the first visible frame.
                .overlay {
                    if router.shieldsArrival {
                        Tokens.surface.ignoresSafeArea()
                            // Failsafe (review, 2026-08-24): the shield keys
                            // on pending, not on the cover actually
                            // presenting. If the presentation is ever refused
                            // the cover's own dismissal can never clear it —
                            // so a tap on bare shield (only reachable when no
                            // cover stands over it) clears the pending
                            // reflection instead of bricking the app.
                            .contentShape(Rectangle())
                            .onTapGesture { router.clear() }
                    }
                }
                .fullScreenCover(item: $router.pending) { pending in
                    ReflectionContainer(
                        kind: pending.kind,
                        startedAt: pending.startedAt,
                        surface: pending.surface
                    )
                }
                // Completion by deed, mid-session (Ananta, 2026-08-24): the
                // reflection that just ran IS the setup succeeding, and
                // `showOnboarding` was resolved once at launch — so without
                // this, "See your mirror" dropped the cover onto the
                // onboarding guide still standing beneath it. When the cover
                // comes down and the setup target has fired, onboarding is
                // over and the app is the thing to land on.
                .onChange(of: router.pending) { _, pending in
                    guard pending == nil, showOnboarding else { return }
                    OnboardingGate.completeIfSetupFinished()
                    if OnboardingProgress.shared.completed {
                        withAnimation(Motion.transition) { showOnboarding = false }
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        // 0033 — fold the extensions' App Group droppings into
                        // SwiftData: share-sheet captures.
                        WebIngest.run()
                    }
                }
                .onOpenURL { url in DeepLinkRouter.handle(url) }
                #if os(iOS)
                // 0072 — the developer panel's replay. The gate itself is read
                // once at launch (see `showOnboarding`), so re-entry needs its
                // own channel; a counter rather than a flag, so a second replay
                // still registers.
                .onChange(of: onboardingPresenter.replayRequests) { _, _ in
                    withAnimation(Motion.transition) { showOnboarding = true }
                }
                #endif
                #if DEBUG
                // A sheet rather than a second fullScreenCover, since SwiftUI is
                // unreliable about stacking two of the latter on one view.
                .sheet(isPresented: $debugDiagnostics) {
                    NavigationStack { DiagnosticsView() }
                }
                // 0083 WP7 — the report over a frozen golden (see the
                // -previewReport handler above). A sheet for the same
                // stacking reason as diagnostics.
                .sheet(isPresented: $debugReport) {
                    NavigationStack {
                        StudyReportView(document:
                            ProcessInfo.processInfo.arguments.contains("-previewReportSparse")
                                ? ReportGoldens.sparse() : ReportGoldens.dense())
                    }
                }
                #endif
        }
        .modelContainer(AppDatabase.shared.container)
    }
}
