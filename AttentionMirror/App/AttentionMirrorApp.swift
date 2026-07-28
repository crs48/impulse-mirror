import SwiftUI
import SwiftData
import UserNotifications

@main
struct AttentionMirrorApp: App {
    @State private var router = ReflectionRouter.shared
    @State private var checkInRouter = CheckInRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var debugMirror = false
    @State private var debugDiagnostics = false
    #endif

    init() {
        // 0050 — the weekly pre-warm's launch handlers. In init, not the .task
        // below: BGTaskScheduler requires every handler to be registered before
        // the app finishes launching.
        BackgroundReviewTask.register()
        #if DEBUG
        // 0035 — arm a 1-hour pause so the home banner (and the Settings row's
        // paused state) can be validated in the Simulator. In init, not the .task
        // below: the home view reads the pause state in onAppear, which runs first.
        if ProcessInfo.processInfo.arguments.contains("-previewPaused") {
            InterceptionPause.pause(until: PausePreset.oneHour.endDate())
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            TargetsListView()
                .task {
                    UNUserNotificationCenter.current().delegate = CheckInNotificationDelegate.shared
                    WebIngest.run()                              // 0033 — captures, visit slices, fresh rules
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
                    let previewArgs = ["-previewFirstReflection", "-previewSecondReflection", "-previewMirror", "-previewAskApp", "-previewPaused", "-previewWeeklyBackground", "-previewProvisionedReview"]
                    if previewArgs.contains(where: { ProcessInfo.processInfo.arguments.contains($0) }),
                       TargetStore.shared.all().isEmpty {
                        let ctx = AppDatabase.shared.context
                        for (i, name) in ["Instagram", "YouTube"].enumerated() {
                            if let e = SchemeRegistry.known.first(where: { $0.name == name }) {
                                ctx.insert(Target(displayName: e.name, urlScheme: e.scheme,
                                                  sfSymbol: e.symbol, sortOrder: i))
                            }
                        }
                        try? ctx.save()
                    }
                    // Test affordance: auto-open the reflection for the first
                    // target so the UI can be validated headlessly in the Simulator.
                    if ProcessInfo.processInfo.arguments.contains("-previewFirstReflection"),
                       let first = TargetStore.shared.all().first {
                        DemoSeed.seedMirror(AppDatabase.shared.context)   // so trends show
                        ReflectionRouter.shared.begin(targetId: first.id, surface: "preview")
                    }
                    // Open the reflection for the *second* target (different reason
                    // profile) — to verify per-app suggestion ranking (0019).
                    if ProcessInfo.processInfo.arguments.contains("-previewSecondReflection") {
                        DemoSeed.seedMirror(AppDatabase.shared.context)
                        let all = TargetStore.shared.all()
                        if all.count > 1 {
                            ReflectionRouter.shared.begin(targetId: all[1].id, surface: "preview")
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
                        FailureLog.shared.record(.dataSaveThrew, detail: "resolve(outcome:)")
                        debugDiagnostics = true
                    }
                    // The two no-app screens (0031): the all-apps ask and the per-app
                    // incomplete-setup notice.
                    if ProcessInfo.processInfo.arguments.contains("-previewAskApp") {
                        ReflectionRouter.shared.beginAskApp()
                    }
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
                    // so generate → announce → re-arm is exercisable in the
                    // Simulator (where BGTaskScheduler itself won't fire).
                    // Seeds a week and forgets the latch so there is something
                    // to write, then presents what the pre-warm produced.
                    if ProcessInfo.processInfo.arguments.contains("-previewWeeklyBackground") {
                        DemoSeed.seedMirror(AppDatabase.shared.context)
                        WeeklyReviewCoordinator.forgetConsideredWeek()
                        _ = await CheckInScheduler.requestAuthorization()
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
                            writer: ReviewWriterResolver.current())
                        // The assertion under test. "template" here means the model
                        // path failed and `attempt`'s fallback saved the week —
                        // correct product behaviour, and a failed E2E run.
                        Log.review.info("pilot run wrote: \(stored?.writer ?? "nothing", privacy: .public)")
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
                                                             surface: "preview")
                        }
                    }
                    #endif
                }
                // Onboarding is disabled for now (internal tool) — the app drops
                // straight onto the home view (empty state until apps are added).
                .fullScreenCover(item: $router.pending) { pending in
                    ReflectionContainer(
                        kind: pending.kind,
                        startedAt: pending.startedAt,
                        surface: pending.surface
                    )
                }
                .sheet(item: $checkInRouter.pending) { pending in
                    CheckInView(item: pending.item) { checkInRouter.clear() }
                        .presentationDetents([.medium])
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        // 0033 — fold the extensions' App Group droppings into
                        // SwiftData: share-sheet captures and Safari visit slices.
                        WebIngest.run()
                    }
                }
                .onOpenURL { url in DeepLinkRouter.handle(url) }
                #if DEBUG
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
