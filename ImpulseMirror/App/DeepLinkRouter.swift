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
        #if os(iOS)
        // 0094: before anything is read from it. Whatever the link asks for,
        // it is what brought them here.
        Visit.shared.cameByLink()
        #endif
        guard url.scheme == "impulsemirror",
              url.host == "reflect",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return }

        // 0076 — tracked, not merely extant. A removed mirror does not
        // intercept on any seam, and this one is reachable by a hand-built
        // automation or a stale link, so it needs the same check the App Intent
        // makes. The row itself survives removal on purpose (see `Target`), so
        // existence alone stopped being the question.
        guard let targetParam = components.queryItems?.first(where: { $0.name == "target" })?.value,
              let targetId = UUID(uuidString: targetParam),
              let target = TargetStore.shared.target(id: targetId),
              target.isTracked
        else { return }
        // 0035 — one shared decision (pause, then the re-trigger guard, else present)
        // so this seam counts silent opens exactly like the intents and the Mac
        // observer. Caveat: a URL open inherently foregrounds the app (iOS behavior),
        // so a silent decision here withholds the reflection surface, not the app.
        let decision = InterceptionGate.decide(targetId: targetId,
                                               style: target.mirrorStyle,
                                               notificationsAllowed: NotificationAccess.allowed)
        if decision.armsCooldown { RetriggerGuard.stamp(targetId) }
        switch decision {
        // 0094 — a screen held back by its cooldown is NOT withheld here, for
        // the reason `.notify` is not, below: we are already in front, and
        // someone would land on our home with no question and no explanation.
        // Nor does it start a cooldown, since none applies on this seam.
        case .silent(let reason) where !decision.standsInForScreen(of: target.mirrorStyle):
            SilentOpen.record(reason, targetId: targetId, surface: Surface.deepLink.rawValue)
        case .silent, .notify, .present:
            // 0090 — a `.notify` decision on a seam that has ALREADY brought
            // us forward presents the screen instead. A notification exists
            // to avoid foregrounding the app; once we are foreground it is
            // strictly worse than the screen it was standing in for, and a
            // banner over our own reflection surface is the case 0087's
            // `willPresent` had to defend against. Opening this URL
            // foregrounds us unconditionally (iOS behaviour), so the two
            // branches genuinely are the same branch here.
            ReflectionRouter.shared.begin(targetId: targetId, startedAt: Date(), surface: Surface.deepLink.rawValue)
        }
    }
}
