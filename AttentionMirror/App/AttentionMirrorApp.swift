import SwiftUI
import SwiftData
import UserNotifications

@main
struct AttentionMirrorApp: App {
    @State private var router = ReflectionRouter.shared
    @State private var checkInRouter = CheckInRouter.shared
    #if DEBUG
    @State private var debugMirror = false
    #endif

    var body: some Scene {
        WindowGroup {
            TargetsListView()
                .task {
                    UNUserNotificationCenter.current().delegate = CheckInNotificationDelegate.shared
                    SeedData.installIfNeeded(AppDatabase.shared.context)
                    // On-device crash/hang awareness (0015) — no network, no
                    // third party; shared only if the user opts in when reporting.
                    CrashDiagnostics.shared.start()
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
                // Onboarding is disabled for now (internal tool) — the app drops
                // straight onto the home view (empty state until apps are added).
                .fullScreenCover(item: $router.pending) { pending in
                    ReflectionContainer(
                        targetId: pending.targetId,
                        startedAt: pending.startedAt,
                        surface: pending.surface
                    )
                }
                .sheet(item: $checkInRouter.pending) { pending in
                    CheckInView(item: pending.item) { checkInRouter.clear() }
                        .presentationDetents([.medium])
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
