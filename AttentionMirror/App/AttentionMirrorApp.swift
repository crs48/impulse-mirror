import SwiftUI
import SwiftData
import UserNotifications

@main
struct AttentionMirrorApp: App {
    @State private var router = ReflectionRouter.shared
    @State private var onboarding = OnboardingState.shared
    @State private var checkInRouter = CheckInRouter.shared
    @State private var harnessRouter = HarnessRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var debugMirror = false
    #endif

    var body: some Scene {
        WindowGroup {
            TargetsListView()
                .task {
                    UNUserNotificationCenter.current().delegate = CheckInNotificationDelegate.shared
                    HarnessScheduler.registerCategory()          // 0029 — actionable pull-out
                    HarnessScheduler.reconcileExpired()          // mark un-acted harnesses ignored
                    SeedData.installIfNeeded(AppDatabase.shared.context)
                    // On-device crash/hang awareness (0015) — no network, no
                    // third party; shared only if the user opts in when reporting.
                    CrashDiagnostics.shared.start()
                    #if DEBUG
                    // 0024 — fail fast in debug if any dialogue tree has a dangling
                    // edge or an unreachable node (the same check the unit test runs).
                    let dialogueIssues = DialogueCatalog.issues()
                    assert(dialogueIssues.isEmpty, "Dialogue catalog issues: \(dialogueIssues)")
                    #endif
                    #if DEBUG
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
                    if ProcessInfo.processInfo.arguments.contains("-resetOnboarding") {
                        OnboardingState.shared.restart()
                    }
                    if ProcessInfo.processInfo.arguments.contains("-previewMirror") {
                        OnboardingState.shared.completed = true   // skip onboarding so the mirror shows
                        DemoSeed.seedMirror(AppDatabase.shared.context)
                        debugMirror = true
                    }
                    #endif
                }
                // Reflection cover for normal use. While onboarding is active, the
                // onboarding flow presents its own cover (above it), so gate this one.
                .fullScreenCover(item: Binding(
                    get: { onboarding.completed ? router.pending : nil },
                    set: { if $0 == nil { router.pending = nil } }
                )) { pending in
                    ReflectionContainer(
                        targetId: pending.targetId,
                        startedAt: pending.startedAt,
                        surface: pending.surface
                    )
                }
                .fullScreenCover(isPresented: Binding(
                    get: { !onboarding.completed },
                    set: { if $0 == false { onboarding.completed = true } }
                )) {
                    OnboardingFlow()
                }
                .sheet(item: $checkInRouter.pending) { pending in
                    CheckInView(item: pending.item) { checkInRouter.clear() }
                        .presentationDetents([.medium])
                }
                // 0029 — a tapped pull-out lands on the decompress screen. Gated on
                // onboarding so it never overlaps the intro cover.
                .fullScreenCover(item: Binding(
                    get: { onboarding.completed ? harnessRouter.pending : nil },
                    set: { if $0 == nil { harnessRouter.pending = nil } }
                )) { pending in
                    DecompressView(pending: pending) { harnessRouter.clear() }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { HarnessScheduler.reconcileExpired() }
                }
                .onOpenURL { url in DeepLinkRouter.handle(url) }
                #if DEBUG
                .fullScreenCover(isPresented: $debugMirror) {
                    if let t = TargetStore.shared.all().first {
                        NavigationStack { MirrorView(target: t) }
                    }
                }
                #endif
        }
        .modelContainer(AppDatabase.shared.container)
    }
}
