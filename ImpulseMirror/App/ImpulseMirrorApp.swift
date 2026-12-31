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
    @State private var debugCover: DebugCover?
    @State private var debugDiagnostics = false

    /// The screens a launch argument can open over the root. One cover between
    /// them, since SwiftUI is unreliable about stacking two on one view.
    private enum DebugCover: Identifiable {
        case mirror
        case overview(OverviewPlace)

        var id: String {
            switch self {
            case .mirror: "mirror"
            case .overview: "overview"
            }
        }
    }
    #endif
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
                    let previewArgs = ["-previewFirstReflection", "-previewSecondReflection", "-previewMirror", "-previewOverview", "-previewPaused", "-previewWeeklyBackground", "-previewProvisionedReview", "-previewCloseQuestion"]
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
                                    at: Calendar.current.date(byAdding: .day, value: -DemoSeed.watchedDays,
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
                    // 0094 — the faces of the question that a launch cannot
                    // otherwise reach:
                    //   -previewOccasion noAddress | journal | afterClosing
                    // `-previewStep` then takes the first tap on any of them,
                    // and on the two reflections above.
                    if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-previewOccasion") {
                        let ctx = AppDatabase.shared.context
                        // Found, or made. A name the catalog does not know has
                        // no address.
                        let mirror = { (name: String) -> UUID in
                            let all = (try? ctx.fetch(FetchDescriptor<Target>())) ?? []
                            if let kept = all.first(where: { $0.displayName == name }) { return kept.id }
                            let e = SchemeRegistry.known.first { $0.name == name }
                            let made = Target(displayName: name, urlScheme: e?.scheme ?? "",
                                              catalogKey: e?.key, sortOrder: 9)
                            ctx.insert(made)
                            made.beginObserving(in: ctx)
                            try? ctx.save()
                            return made.id
                        }
                        switch ProcessInfo.processInfo.arguments.dropFirst(i + 1).first {
                        case "noAddress":
                            ReflectionRouter.shared.begin(targetId: mirror("Snacks"),
                                                          surface: Surface.preview.rawValue)
                        case "journal":
                            // Over the mirror, where the real one starts.
                            let id = mirror("Instagram")
                            MirrorRouter.shared.show(id)
                            try? await Task.sleep(for: .seconds(1))
                            ReflectionRouter.shared.begin(targetId: id,
                                                          surface: Surface.manual.rawValue)
                        case "afterClosing":
                            ReflectionRouter.shared.begin(targetId: mirror("Instagram"),
                                                          surface: Surface.closeIntent.rawValue)
                        default: break
                        }
                    }
                    if ProcessInfo.processInfo.arguments.contains("-previewMirror") {
                        DemoSeed.seedMirror(AppDatabase.shared.context)
                        debugCover = .mirror
                    }
                    // 0094 — the Overview, over a seeded history that has the
                    // awkward cases in it. Companion args pick the scale, how
                    // many periods back, one app, and the dates of a period of
                    // one's own, counted in days back from today:
                    //   -previewOverview -previewOverviewScale month
                    //   -previewOverviewBack 1 -previewOverviewApp Instagram
                    //   -previewOverviewFrom 80 -previewOverviewTo 0
                    if ProcessInfo.processInfo.arguments.contains("-previewOverview") {
                        let ctx = AppDatabase.shared.context
                        DemoSeed.seedOverview(ctx)
                        let args = ProcessInfo.processInfo.arguments
                        func value(_ name: String) -> String? {
                            args.firstIndex(of: name)
                                .flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
                        }
                        let apps = OverviewApps(in: ctx)
                        let app = value("-previewOverviewApp")
                            .flatMap { name in apps.all.first { $0.displayName == name } }
                        var place = OverviewPlace(
                            scale: value("-previewOverviewScale").flatMap(OverviewScale.init(rawValue:)) ?? .week,
                            filter: OverviewFilter(app?.id))
                        for _ in 0..<(value("-previewOverviewBack").flatMap(Int.init) ?? 0) {
                            place.step(-1, earliest: apps.earliest(place.filter), now: .now)
                        }
                        func daysAgo(_ name: String) -> Date? {
                            value(name).flatMap(Int.init)
                                .flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: .now) }
                        }
                        if let from = daysAgo("-previewOverviewFrom") {
                            place.scale = .custom
                            place.pick(from: from, to: daysAgo("-previewOverviewTo") ?? .now)
                        }
                        debugCover = .overview(place)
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
                        adoptedReachId: pending.reachId,
                        fromNotification: pending.fromNotification
                    )
                    // SwiftUI brings the same view back up for the next item,
                    // so the next question stood there with the answers to the
                    // last one, and wrote on its reach (0094).
                    .id(pending.id)
                }
                .task(id: router.pending?.id) {
                    await StayLit.whileNew { router.pending != nil }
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
                        // and whatever would have notified counts instead on the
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
                    guard let pending, !pending.startsInApp else { return }
                    debugCover = nil
                    debugDiagnostics = false
                }
                .fullScreenCover(item: $debugCover) { cover in
                    NavigationStack {
                        switch cover {
                        case .mirror:
                            if let t = TargetStore.shared.all().first { MirrorView(target: t) }
                        case .overview(let place):
                            OverviewView(place)
                        }
                    }
                }
                // A sheet rather than a second fullScreenCover, since SwiftUI is
                // unreliable about stacking two of the latter on one view.
                .sheet(isPresented: $debugDiagnostics) {
                    NavigationStack { DiagnosticsView() }
                }
                #endif
                // 0094 — on the screen, never on the window around it. When
                // Shortcuts starts the app in the background, iOS 17 builds
                // this screen before it passes on what the window was given,
                // and to ask for reaches without a store is no empty answer:
                // Core Data ends the app, so the reflection never came up.
                .modelContainer(AppDatabase.shared.container)
        }
    }
}
