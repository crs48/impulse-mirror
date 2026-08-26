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

        // 0082/0083 WP9 — the study-scope consult, unconditional: only the
        // active study's app, inside its watched week, intercepts. Everything
        // else — a stale link, a hand-built automation for an unstudied app,
        // a fire after day 7 — returns here having shown and recorded
        // nothing. The 0076 `isTracked` check died with the multi-mirror
        // home: the study row is the whole authority now, and an admitted
        // target is by construction one the store still holds. Full rule:
        // `StudyStore.seamAdmits`.
        guard StudyStore.shared.seamAdmits(targetId: targetId) else { return }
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
