import Foundation

/// Handles `attentionmirror://reflect?target=<uuid>` deep links.
///
/// This is the **website / Safari-extension seam** (0002 will redirect here) — **not**
/// the automation transport. Opening this URL *foregrounds* the app unconditionally,
/// which is exactly what would reintroduce the deep-link re-trigger loop (0013/0031) if
/// an automation used it; automations therefore always go through the background-first
/// App Intent (0001). We still apply the per-app guard here so a stray re-entry
/// within the window is skipped rather than re-presenting a reflection.
enum DeepLinkRouter {
    @MainActor
    static func handle(_ url: URL) {
        guard url.scheme == "attentionmirror",
              url.host == "reflect",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let targetParam = components.queryItems?.first(where: { $0.name == "target" })?.value,
              let targetId = UUID(uuidString: targetParam),
              TargetStore.shared.target(id: targetId) != nil
        else { return }
        // Paused (0033): count the reach, present nothing. Caveat: a URL open
        // inherently foregrounds the app (iOS behavior), so this seam can only
        // withhold the reflection surface, not the foregrounding itself.
        if InterceptionPause.isPaused() {
            SilentOpen.log(Outcome.paused, targetId: targetId, surface: "deepLink")
            return
        }
        guard RetriggerGuard.shouldReflect(targetId) else { return }   // skip a re-entry within the window
        RetriggerGuard.stamp(targetId)
        ReflectionRouter.shared.begin(targetId: targetId, startedAt: Date(), surface: "deepLink")
    }
}
