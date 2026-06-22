import AppIntents
import Foundation

/// The interception entry point (0001). A user wires this action into a
/// Shortcuts "Open App" automation; when they open the target, the automation
/// runs this intent, which foregrounds Attention Mirror and starts a reflection.
///
/// The app parameter is **optional** (0013): a per-app automation sets it; a single
/// multi-app automation may leave it unset, in which case the app asks which app.
struct ReflectBeforeOpeningIntent: AppIntent {
    static var title: LocalizedStringResource = "Reflect Before Opening"
    static var description = IntentDescription(
        "Pause and reflect before opening an app, then continue or back out."
    )

    /// Foreground Attention Mirror so the reflection UI can appear.
    static var openAppWhenRun = true

    @Parameter(title: "App")
    var target: TargetAppEntity?

    @MainActor
    func perform() async throws -> some IntentResult {
        if let target {
            // Skip if we just reflected for this app (deep-link re-trigger loop, 0013).
            guard ReflectCooldown.shouldReflect(target.id) else { return .result() }
            // Stamp on open as a debounce/safety net: this guards the loop even if the
            // reflection is never cleanly resolved (force-quit, abnormal exit). The
            // resolution paths (ReflectionView) re-stamp to re-anchor the window to when
            // the user actually leaves, so a slow reflection doesn't outlast the window.
            ReflectCooldown.stamp(target.id)
            AutomationVerification.recordFired(targetId: target.id)
            ReflectionRouter.shared.begin(targetId: target.id, startedAt: Date(), surface: "appIntent")
            CheckInScheduler.scheduleNext()   // event-contingent mid-session check-in (0004)
        } else {
            // Multi-app automation didn't pass the app → ask in-app which one.
            guard ReflectCooldown.shouldReflectAny() else { return .result() }
            // Same debounce-on-open as the per-app path; the chooser-cancel path re-stamps.
            ReflectCooldown.stampAny()
            AutomationVerification.recordAnyFired()
            ReflectionRouter.shared.beginUnknown()
        }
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
