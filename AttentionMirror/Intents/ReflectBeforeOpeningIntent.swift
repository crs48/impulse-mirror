import AppIntents
import Foundation

/// The interception entry point (0001). A user wires this action into a
/// Shortcuts "Open App" automation; when they open the target, the automation
/// runs this intent, which foregrounds Attention Mirror and starts a reflection.
struct ReflectBeforeOpeningIntent: AppIntent {
    static var title: LocalizedStringResource = "Reflect Before Opening"
    static var description = IntentDescription(
        "Pause and reflect before opening an app, then continue or back out."
    )

    /// Foreground Attention Mirror so the reflection UI can appear.
    static var openAppWhenRun = true

    @Parameter(title: "App")
    var target: TargetAppEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        // Record that the automation fired for this target (drives the
        // SetupAutomationView "✓ working" verification).
        AutomationVerification.recordFired(targetId: target.id)
        ReflectionRouter.shared.begin(targetId: target.id, startedAt: Date(), surface: "appIntent")
        return .result()
    }
}

/// App Shortcuts so the action is discoverable in Shortcuts without extra setup.
struct AttentionMirrorShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ReflectBeforeOpeningIntent(),
            phrases: ["Reflect before opening with \(.applicationName)"],
            shortTitle: "Reflect Before Opening",
            systemImageName: "sparkles"
        )
    }
}
