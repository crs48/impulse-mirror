import SwiftUI
import SwiftData

@main
struct AttentionMirrorApp: App {
    @State private var router = ReflectionRouter.shared

    var body: some Scene {
        WindowGroup {
            TargetsListView()
                .task {
                    SeedData.installIfNeeded(AppDatabase.shared.context)
                    #if DEBUG
                    // Test affordance: auto-open the reflection for the first
                    // target so the UI can be validated headlessly in the Simulator.
                    if ProcessInfo.processInfo.arguments.contains("-previewFirstReflection"),
                       let first = TargetStore.shared.all().first {
                        ReflectionRouter.shared.begin(targetId: first.id, surface: "preview")
                    }
                    #endif
                }
                .fullScreenCover(item: $router.pending) { pending in
                    ReflectionContainer(
                        targetId: pending.targetId,
                        startedAt: pending.startedAt,
                        surface: pending.surface
                    )
                }
                .onOpenURL { url in DeepLinkRouter.handle(url) }
        }
        .modelContainer(AppDatabase.shared.container)
    }
}
