import AppIntents
import Foundation

/// The **all-apps** interception action (0031): one automation covers many apps, and
/// the reflection asks which app you opened. It takes no parameters, so there is
/// nothing to configure on the action and no "Ask Each Time" state to mis-set.
///
/// Same background-first design as the per-app action (0013): run in the background,
/// check the cooldown, and only foreground when there is a reflection to show — the
/// deep-link back re-fires the automation and the guard swallows the re-fire silently.
struct ReflectAllAppsIntent: AppIntent, PlatformContinuableIntent {
    static var title: LocalizedStringResource = "Reflect Before Opening (All Apps)"
    static var description = IntentDescription(
        "Starts a reflection and asks which app you're opening. Add this to one automation that runs for all the apps you track."
    )

    #if os(iOS)
    /// iOS 26 lets us declare background-first with on-demand foreground escalation,
    /// so the cooldown skip path never foregrounds. Earlier versions get the same
    /// background-first behavior from `ForegroundContinuableIntent` itself.
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }
    #endif

    func perform() async throws -> some IntentResult {
        // Paused (0035): count the open, never foreground — and since this action
        // learns the app by *asking* (an interactable surface), a paused fire can't
        // know the app: the Attempt is logged with no target. Accepted trade.
        if InterceptionPause.isPaused() {
            await SilentOpen.log(Outcome.paused, targetId: nil, surface: "appIntentAllApps")
            return .result()
        }
        // The guard gates the UI, not the counting (0035): a pass-through open in
        // the window logs as "cooldown" (unless it's our own deep-link echo).
        guard RetriggerGuard.shouldReflectAny() else {
            await SilentOpen.log(Outcome.cooldown, targetId: nil, surface: "appIntentAllApps")
            return .result()
        }
        try await escalateToForeground()
        RetriggerGuard.stampAny()
        await MainActor.run { ReflectionRouter.shared.beginAskApp() }
        return .result()
    }
}
