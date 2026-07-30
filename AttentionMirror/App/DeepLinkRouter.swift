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
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return }

        // 0033 — the Safari-extension seam: `?webTarget=<uuid>&url=<page>`. Only
        // ever fired by an explicit user tap on the interstitial, so unconditional
        // foregrounding is correct here (no automation loop to break). The web
        // grace store is the cooldown: an active pass/bounce swallows a re-entry.
        if let webParam = components.queryItems?.first(where: { $0.name == "webTarget" })?.value {
            guard let webId = UUID(uuidString: webParam),
                  WebTargetStore.shared.target(id: webId) != nil,
                  WebGrace.shouldReflect(webId)
            else { return }
            WebGrace.stampBounce(webId)   // a second tap within the minute is a re-entry, not a new reach
            let returnURL = components.queryItems?
                .first(where: { $0.name == "url" })?.value
                .flatMap(URL.init(string:))
                .flatMap { $0.scheme == "https" || $0.scheme == "http" ? $0 : nil }
            ReflectionRouter.shared.beginWeb(targetId: webId, returnURL: returnURL,
                                             startedAt: Date(), surface: Surface.safariExt.rawValue)
            return
        }

        guard let targetParam = components.queryItems?.first(where: { $0.name == "target" })?.value,
              let targetId = UUID(uuidString: targetParam),
              TargetStore.shared.target(id: targetId) != nil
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
