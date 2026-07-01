import Foundation

/// Handles `attentionmirror://reflect?target=<uuid>` deep links.
///
/// This is the **website / Safari-extension seam** (0002 will redirect here) — **not**
/// the automation transport. Opening this URL *foregrounds* the app unconditionally,
/// which is exactly what would reintroduce the deep-link re-trigger loop (0013/0024) if
/// an automation used it; automations therefore always go through the background-first
/// App Intent (0001). We still apply the per-app cooldown here so a stray re-entry
/// within the window is skipped rather than re-presenting a reflection.
enum DeepLinkRouter {
    @MainActor
    static func handle(_ url: URL) {
        guard url.scheme == "attentionmirror",
              url.host == "reflect",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let targetParam = components.queryItems?.first(where: { $0.name == "target" })?.value,
              let targetId = UUID(uuidString: targetParam),
              TargetStore.shared.target(id: targetId) != nil,
              ReflectCooldown.shouldReflect(targetId)   // skip a re-entry within the window
        else { return }
        ReflectCooldown.stamp(targetId)
        ReflectionRouter.shared.begin(targetId: targetId, startedAt: Date(), surface: "deepLink")
    }
}
