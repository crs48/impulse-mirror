import AppIntents
import Foundation

/// The **all-apps** interception action (0031): one automation covers many apps, and
/// the reflection asks which app you opened. It takes no parameters, so there is
/// nothing to configure on the action and no "Ask Each Time" state to mis-set.
///
/// Same background-first design as the per-app action (0013): run in the background,
/// check the cooldown, and only foreground when there is a reflection to show — the
/// deep-link back re-fires the automation and the guard swallows the re-fire silently.
/// ⚠️ **DO NOT RENAME THIS TYPE** (0055 audit): the Swift type name is the
/// action's persistent identifier in Shortcuts, so a rename breaks every
/// automation already built on it, with nothing to detect it. Title and
/// description are safe to reword.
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
        // 0035 — the shared decision, any-app flavor (this action learns the app by
        // *asking*, so it has no target yet and consults the shared any-window). A
        // silent fire is logged with no target and never foregrounds: paused keeps a
        // screen-share clean, cooldown is the loop-breaker. Accepted trade: a paused
        // all-apps open can't know which app, so its Reach has no target.
        switch InterceptionGate.decideAnyApp() {
        case .silent(let reason):
            await SilentOpen.record(reason, targetId: nil, surface: Surface.appIntentAllApps.rawValue)
            return .result()
        case .present:
            try await escalateToForeground()
            RetriggerGuard.stampAny()
            await MainActor.run { ReflectionRouter.shared.beginAskApp() }
            return .result()
        }
    }
}
