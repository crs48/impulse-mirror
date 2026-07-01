import SwiftUI
import SwiftData
import UserNotifications

@main
struct AttentionMirrorApp: App {
    @State private var router = ReflectionRouter.shared
    @State private var onboarding = OnboardingState.shared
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
                    // Open the ambiguous-app disambiguation chat (0024) with a couple
                    // of tracked apps seeded so the "which app?" chips show.
                    if ProcessInfo.processInfo.arguments.contains("-previewDisambiguation") {
                        OnboardingState.shared.completed = true
                        let ctx = AppDatabase.shared.context
                        if TargetStore.shared.tracked().isEmpty {
                            for (i, name) in ["Instagram", "YouTube", "TikTok"].enumerated() {
                                if let e = SchemeRegistry.known.first(where: { $0.name == name }) {
                                    ctx.insert(Target(displayName: e.name, urlScheme: e.scheme,
                                                      sfSymbol: e.symbol, sortOrder: i))
                                }
                            }
                            try? ctx.save()
                        }
                        ReflectionRouter.shared.beginUnlinked()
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
