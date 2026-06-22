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
            // Onboarding is the ROOT when incomplete — not a cover stacked over the
            // list — so the first frame is the onboarding itself, with no blank
            // TargetsListView flashing behind a presenting cover at launch. The
            // onboarding flow presents the live-test reflection cover itself.
            Group {
                if onboarding.completed {
                    TargetsListView()
                        .fullScreenCover(item: Binding(
                            get: { router.pending },
                            set: { if $0 == nil { router.pending = nil } }
                        )) { pending in
                            ReflectionContainer(
                                targetId: pending.targetId,
                                startedAt: pending.startedAt,
                                surface: pending.surface
                            )
                        }
                } else {
                    OnboardingFlow()
                }
            }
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
