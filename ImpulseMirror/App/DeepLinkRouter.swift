import Foundation

/// Handles `impulsemirror://reflect?target=<uuid>` deep links.
///
/// **Not** the automation transport. Opening this URL *foregrounds* the app
/// unconditionally, which is exactly what would reintroduce the deep-link
/// re-trigger loop (0013/0031) if an automation used it; automations therefore
/// always go through the background-first App Intent (0001). We still apply the
/// per-app guard here so a stray re-entry within the window is skipped rather
/// than re-presenting a reflection.
///
/// Launch scope (0066): the `?webTarget=` branch — the Safari-extension
/// hand-off (0033) — is gone with the web park, so a crafted web link no longer
/// opens a reflection. Restore it from history to un-park.
enum DeepLinkRouter {
    @MainActor
    static func handle(_ url: URL) {
        guard url.scheme == "impulsemirror",
              url.host == "reflect",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return }

        guard let targetParam = components.queryItems?.first(where: { $0.name == "target" })?.value,
              let targetId = UUID(uuidString: targetParam)
        else { return }

        // 0083 WP2 (TRANSITIONAL) — the study-scope consult, BEFORE the 0076
        // tracked check: no studies ever → legacy behavior unchanged; any
        // study → only the active study's app intercepts, everything else
        // returns having shown and recorded nothing. Full rule and the Wave 3
        // removal plan: `StudyStore.seamAdmits`.
        guard StudyStore.shared.seamAdmits(targetId: targetId) else { return }

        // 0076 — tracked, not merely extant. A removed mirror does not
        // intercept on any seam, and this one is reachable by a hand-built
        // automation or a stale link, so it needs the same check the App Intent
        // makes. The row itself survives removal on purpose (see `Target`), so
        // existence alone stopped being the question.
        guard TargetStore.shared.target(id: targetId)?.isTracked == true
        else { return }
        // 0035 — one shared decision (pause, then the re-trigger guard, else present)
        // so this seam counts silent opens exactly like the intents and the Mac
        // observer. Caveat: a URL open inherently foregrounds the app (iOS behavior),
        // so a silent decision here withholds the reflection surface, not the app.
        switch InterceptionGate.decide(targetId: targetId) {
        case .silent(let reason):
            SilentOpen.record(reason, targetId: targetId, surface: Surface.deepLink.rawValue)
        case .present:
            RetriggerGuard.stamp(targetId)
            ReflectionRouter.shared.begin(targetId: targetId, startedAt: Date(), surface: Surface.deepLink.rawValue)
        }
    }
}
