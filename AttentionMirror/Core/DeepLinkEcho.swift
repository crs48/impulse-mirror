import Foundation
import SwiftData

/// Suppresses double-counting the automation re-fire caused by our own
/// deep-link-out (Open / snooze / pasted scheme / harness "go back in"). Stamped
/// ONLY at those moments; checked before logging a silent (paused/cooldown) open.
///
/// This is the counting-side sibling of `RetriggerGuard` (0033): that guard decides
/// whether a reflection *surface* re-presents; this one decides whether a fire is
/// the *same reach* we already logged as "opened". Short on purpose — a missed echo
/// costs one phantom row per reflected open (systematic), an over-long window eats
/// a genuine instant re-open (occasional) — so bias long, but not 20 s long.
///
/// ⚠️ TUNE ON DEVICE (0033): automations don't fire in the simulator. Measure the
/// gap between our deep-link-out and the re-fire's Attempt timestamp in Export
/// data, and keep this comfortably above it.
enum DeepLinkEcho {
    static let window: TimeInterval = 10
    private static let key = "deepLinkEcho.last"

    static func stamp(at: Date = Date()) {
        UserDefaults.standard.set(at.timeIntervalSince1970, forKey: key)
    }

    static func isRecent(now: Date = Date()) -> Bool {
        let last = UserDefaults.standard.double(forKey: key)
        return last > 0 && now.timeIntervalSince1970 - last < window
    }
}

/// Every automation fire counts (0033) — pause and the re-trigger guard gate the
/// UI, never the counting. This logs the silent branches' confirmed opens; the
/// echo check above is the single thing that ever suppresses a row.
enum SilentOpen {
    @MainActor
    static func log(_ outcome: String, targetId: UUID?, surface: String) {
        guard !DeepLinkEcho.isRecent() else { return }   // same reach, already logged
        let ctx = AppDatabase.shared.context
        ctx.insert(Attempt(target: targetId.flatMap { TargetStore.shared.target(id: $0) },
                           reasonId: nil, reasonLabel: nil, canonicalKey: nil,
                           outcome: outcome, startedAt: Date(),
                           secondsToDecide: 0, surface: surface))
        try? ctx.save()
    }
}
