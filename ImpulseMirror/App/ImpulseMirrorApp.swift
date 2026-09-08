import SwiftUI
import SwiftData
#if DEBUG && os(iOS)
import UserNotifications   // 0087 — the -previewCloseQuestion affordance
#endif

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
    @State private var debugMirror = false
    @State private var debugDiagnostics = false
    #endif
    /// Held for the process lifetime (0061). Not `_ =` — a discarded `Task` is
    /// still retained by its own execution, but naming it says the lifetime is
    /// deliberate and gives anything that ever needs to stop listening a handle.
    private let entitlementListener: Task<Void, Never>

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
        // that way. It provisions nothing — it only drops a key a revoked
        // entitlement no longer justifies.
        entitlementListener = Entitlement.startListening()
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
                TargetsListView()
                    .transition(.opacity)
            }
            #else
            // macOS never onboards (0072): interception there is the
            // NSWorkspace activation observer, not Shortcuts automations, so
            // the flow's whole subject is absent. The Mac target compiles all
            // of ImpulseMirror/, so the code above still has to build here —
            // it just never runs.
            TargetsListView()
            #endif
        }
    }

    var body: some Scene {
        WindowGroup {
            root
                .task {
                    LegacyCleanup.run()                          // 0054 — pre-0054 residue sweep
                    WebIngest.run()                              // 0033 — captures, fresh rules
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
                    let previewArgs = ["-previewFirstReflection", "-previewSecondReflection", "-previewMirror", "-previewPaused", "-previewWeeklyBackground", "-previewProvisionedReview", "-previewEntitledReview", "-previewCloseQuestion"]
                    if previewArgs.contains(where: { ProcessInfo.processInfo.arguments.contains($0) }),
                       TargetStore.shared.all().isEmpty {
                        let ctx = AppDatabase.shared.context
                        for (i, name) in ["Instagram", "YouTube"].enumerated() {
                            if let e = SchemeRegistry.known.first(where: { $0.name == name }) {
                                let t = Target(displayName: e.name, urlScheme: e.scheme,
                                               sfSymbol: e.symbol, catalogKey: e.key,
                                               sortOrder: i)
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
                    // 0087 — schedule the close question 10s out so the
                    // tap-through can be exercised headlessly (the frozen
                    // tap-through device find, 2026-08-28). A SYSTEM trigger,
                    // not an in-app sleep: the app is homed before it fires
                    // and a suspended Task never posts. Alert delivery is
                    // requested first so the Simulator shows a tappable
                    // banner; content mirrors `CloseReflectNotice.post`.
                    if ProcessInfo.processInfo.arguments.contains("-previewCloseQuestion"),
                       let first = TargetStore.shared.all().first {
                        Task {
                            await CloseReflectNotice.requestAlertDelivery()
                            // The SHARED builders (0087 review): this must
                            // exercise exactly what production posts, or the
                            // headless tap-through validates a drifted copy.
                            let content = UNMutableNotificationContent()
                            content.title = CloseReflectNotice.questionTitle(
                                targetName: first.displayName)
                            content.body = CloseReflectNotice.questionBody
                            content.categoryIdentifier = CloseReflectNotice.categoryId
                            content.userInfo = CloseReflectNotice.questionUserInfo(
                                targetId: first.id,
                                closedAt: Date(timeIntervalSinceNow: -900))
                            try? await UNUserNotificationCenter.current().add(
                                UNNotificationRequest(
                                    identifier: CloseReflectNotice.identifier(for: first.id),
                                    content: content,
                                    trigger: UNTimeIntervalNotificationTrigger(
                                        timeInterval: 10, repeats: false)))
                        }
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
                    if ProcessInfo.processInfo.arguments.contains("-previewMirror") {
                        DemoSeed.seedMirror(AppDatabase.shared.context)
                        debugMirror = true
                    }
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
                    // 0045 — present the wrapped review carousel (template deck
                    // over the freeform fixture) so the card UI can be validated
                    // headlessly. Optional companion arg picks the starting card:
                    //   -previewWrapped -previewWrappedCard clock
                    if ProcessInfo.processInfo.arguments.contains("-previewWrapped"),
                       let digest = try? DigestFixtures.load("freeform-week") {
                        let args = ProcessInfo.processInfo.arguments
                        let start = args.firstIndex(of: "-previewWrappedCard")
                            .flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
                            .flatMap(CardKind.init(rawValue:))
                        let stored = StoredReview(weekEnding: digest.weekEnding,
                                                  generatedAt: Date(), writer: "template",
                                                  digest: digest, review: .empty)
                        WrappedReviewRouter.shared.present(stored, startAt: start)
                    }
                    // 0050 — run the background pre-warm's handler body inline,
                    // so generate → re-arm is exercisable in the
                    // Simulator (where BGTaskScheduler itself won't fire).
                    // Seeds a week and forgets the latch so there is something
                    // to write, then presents what the pre-warm produced.
                    if ProcessInfo.processInfo.arguments.contains("-previewWeeklyBackground") {
                        DemoSeed.seedMirror(AppDatabase.shared.context)
                        WeeklyReviewCoordinator.forgetConsideredWeek()
                        // `run()` returns nil when TargetsListView's own .task
                        // won the race and already generated this week — which
                        // is the latch working, not a failure. Present whatever
                        // the closed week produced either way.
                        _ = await BackgroundReviewTask.run()
                        WrappedReviewRouter.shared.presentLatest()
                    }
                    // 0061 — the same run, through the PAID gate:
                    //   -previewEntitledReview -entitlementJWS <jws>
                    //
                    // The proof is supplied rather than purchased, and that
                    // split is forced rather than chosen. A StoreKit purchase
                    // needs a local store, a local store reaches the simulator
                    // only through a test plan Xcode itself syncs, and this
                    // process is started by `simctl launch`. `PaidLoopTests`
                    // covers the purchase where a purchase can happen; this
                    // covers every link after it, headlessly, in CI.
                    //
                    // Not a hole in the gate: the desk still verifies the proof,
                    // and it only accepts a self-minted one when it is running
                    // with `APPLE_ENVIRONMENT=LocalTesting` **and** the payload
                    // says `environment: "LocalTesting"` — which a Sandbox or
                    // Production desk refuses outright.
                    if ProcessInfo.processInfo.arguments.contains("-previewEntitledReview") {
                        DemoSeed.seedMirror(AppDatabase.shared.context)
                        let args = ProcessInfo.processInfo.arguments
                        let jws = args.firstIndex(of: "-entitlementJWS")
                            .flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } ?? ""
                        do {
                            let grant = try await ProvisionedKey.obtainEntitled(jws: jws)
                            Log.review.info("entitled key obtained, model \(grant.model, privacy: .public)")
                        } catch {
                            // Not fatal here: with no floor beneath it the run
                            // below records an honest failure, and the writer
                            // name logged at the end is what says which happened.
                            Log.review.error("entitled key failed: \(String(describing: error), privacy: .public)")
                        }
                        WeeklyReviewCoordinator.forgetClosedWeek()
                        let stored = await WeeklyReviewCoordinator.generateIfDue(
                            ctx: AppDatabase.shared.context,
                            writer: ReviewWriterResolver.current(),
                            source: .debug)
                        Log.review.info("entitled run wrote: \(stored?.writer ?? "nothing", privacy: .public)")
                        // 0063 — the finish ping on the PAID credential, which is
                        // the half the delivery ledger exists for. Like the pilot
                        // affordance below, this path calls `generateIfDue`
                        // directly and so bypasses the wake sources that flush;
                        // `verify-paid-loop.sh` reads the row back out of the
                        // ledger and joins it to its entitlement.
                        //
                        // The credential is passed explicitly rather than left to
                        // `defaultCredential()`. There is no StoreKit purchase in
                        // this affordance — the proof is minted by the harness and
                        // handed in above, because `Product.products(for:)`
                        // resolves nothing under a CLI-driven run — so asking
                        // StoreKit would yield nil, fall through to the pilot id,
                        // and be refused by a `PILOT_MODE=false` desk. That is
                        // exactly what happened, and it read as "a paid install
                        // wrote a review and the desk was never told".
                        await ReviewReceiptOutbox.flushOwed(
                            credential: { .entitled(jws: jws) })
                        WrappedReviewRouter.shared.presentLatest()
                    }
                    // 0053 — the end-to-end pilot run: obtain a desk key, generate
                    // the closed week with the resolved writer, present the deck.
                    // The whole loop in one launch argument, so testing it does
                    // not require it to be Sunday.
                    //   -previewProvisionedReview [-pilotToken <token>]
                    if ProcessInfo.processInfo.arguments.contains("-previewProvisionedReview") {
                        DemoSeed.seedMirror(AppDatabase.shared.context)
                        let args = ProcessInfo.processInfo.arguments
                        let token = args.firstIndex(of: "-pilotToken")
                            .flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } ?? ""
                        // Key FIRST. `TargetsListView`'s own .task is racing this
                        // one, and whichever generation runs while no key is
                        // cached writes a template week that then blocks every
                        // later attempt. Obtain, *then* discard whatever the race
                        // produced, then generate.
                        do {
                            let grant = try await ProvisionedKey.obtainPilot(token: token)
                            Log.review.info("pilot key obtained, model \(grant.model, privacy: .public)")
                        } catch {
                            // Not fatal: the resolver falls to the template floor
                            // and the run still produces a review. The writer name
                            // logged below is what says which one happened.
                            Log.review.error("pilot key failed: \(String(describing: error), privacy: .public)")
                        }
                        // Discard the stored week too, not just the latch: a week
                        // already written by the floor would otherwise stand, and
                        // this affordance would re-present it while appearing to
                        // have generated something.
                        WeeklyReviewCoordinator.forgetClosedWeek()
                        let stored = await WeeklyReviewCoordinator.generateIfDue(
                            ctx: AppDatabase.shared.context,
                            writer: ReviewWriterResolver.current(),
                            source: .debug)
                        // The assertion under test. Since 0056 there is no
                        // template floor to mask a failure: "nothing" means the
                        // model path failed and the week was recorded as failed.
                        Log.review.info("pilot run wrote: \(stored?.writer ?? "nothing", privacy: .public)")
                        // 0063 — report what settled, so the harness can assert
                        // the finish ping reached the desk. The shipping wake
                        // paths flush here too; this affordance bypasses them
                        // (it calls `generateIfDue` directly), so without this
                        // line the one run the e2e script drives would be the
                        // only run in the codebase that never reports.
                        await ReviewReceiptOutbox.flushOwed()
                        WrappedReviewRouter.shared.presentLatest()
                    }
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
                // The arrival shield (0087): while an outside-caused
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
                        surface: pending.surface,
                        mode: pending.mode,
                        adoptedReachId: pending.reachId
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
                        #if DEBUG
                        // 0087 — the lazy expiry sweep: stale questions
                        // vanish whenever the app comes active. Gated on the
                        // toggle (0087 review): with the feature off no
                        // question can exist, and the sweep is an XPC round
                        // trip this hot path should not pay for nothing —
                        // the toggle-off transition runs one final sweep.
                        if ReflectionTiming.afterClosingEnabled {
                            CloseReflectNotice.expireStaleQuestions()
                        }
                        #endif
                        #if os(iOS)
                        // 0090 — the gate reads a cached answer to "will this
                        // device deliver a notification", because it is
                        // synchronous and the system's answer is not. This is
                        // where a permission turned off in iOS Settings while
                        // we were away reaches it: one refresh per activation,
                        // and the Minimal mirrors fall back to counting on the
                        // very next fire. The sweep runs unconditionally, one
                        // XPC round trip on a path that already makes several
                        // — unlike the close side above, styles are not behind
                        // a toggle, so there is no cheap way to know whether a
                        // question can exist.
                        Task { await NotificationState.shared.refresh() }
                        OpenReflectNotice.expireStaleQuestions()
                        #endif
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
                // The stand-down for the root's own debug covers (0087
                // review pass 4): the reflection's UIKit sweep dismisses
                // them without resyncing these bindings, and nothing else
                // resets them — SwiftUI would re-present the cover the
                // moment the reflection ends.
                .onChange(of: router.pending) { _, pending in
                    guard pending != nil,
                          pending?.surface != Surface.manual.rawValue else { return }
                    debugMirror = false
                    debugDiagnostics = false
                }
                .fullScreenCover(isPresented: $debugMirror) {
                    if let t = TargetStore.shared.all().first {
                        NavigationStack { MirrorView(target: t) }
                    }
                }
                // A sheet rather than a second fullScreenCover, since SwiftUI is
                // unreliable about stacking two of the latter on one view.
                .sheet(isPresented: $debugDiagnostics) {
                    NavigationStack { DiagnosticsView() }
                }
                #endif
        }
        .modelContainer(AppDatabase.shared.container)
    }
}
