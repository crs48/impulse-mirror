import Foundation
import SwiftData

/// Suppresses double-counting the automation re-fire caused by our own
/// deep-link-out (Open / snooze / pasted scheme / harness "go back in"). Stamped
/// ONLY at those moments; checked before logging a silent (paused/cooldown) open.
///
/// This is the counting-side sibling of `RetriggerGuard` (0035): that guard decides
/// whether a reflection *surface* re-presents; this one decides whether a fire is
/// the *same reach* we already logged as "opened".
///
/// **Per-target** (like `RetriggerGuard`): deep-linking to Instagram must not
/// swallow a genuine TikTok open a few seconds later — that's the whole point of
/// pausing for rapid task switching. The all-apps action fires with no target, so
/// it consults the shared any-window, mirroring `RetriggerGuard.shouldReflectAny`.
///
/// **Window == the re-trigger window**, deliberately: within that window a fire is
/// UI-suppressed and would otherwise log a `"cooldown"` row, so the echo must cover
/// exactly that span or a re-fire arriving in the gap becomes a phantom open. Tie
/// them together so they can't drift; `RetriggerGuard.window` is the one knob.
enum DeepLinkEcho {
    static var window: TimeInterval { RetriggerGuard.window }
    private static let store = UserDefaults.standard
    private static let anyKey = "deepLinkEcho.lastAny"
    private static func key(_ id: UUID) -> String { "deepLinkEcho.app.\(id.uuidString)" }

    static func stamp(_ id: UUID, at: Date = Date()) {
        store.set(at.timeIntervalSince1970, forKey: key(id))
        store.set(at.timeIntervalSince1970, forKey: anyKey)
    }

    /// Non-nil id → this app's window; nil (all-apps fire) → the shared any-window.
    static func isRecent(_ id: UUID?, now: Date = Date()) -> Bool {
        within(id.map(key) ?? anyKey, now)
    }

    private static func within(_ key: String, _ now: Date) -> Bool {
        let last = store.double(forKey: key)
        return last > 0 && now.timeIntervalSince1970 - last < window
    }
}

/// Every automation fire counts (0035) — pause and the re-trigger guard gate the
/// UI, never the counting. This logs the silent branches' confirmed opens; the
/// echo check above is the single thing that ever suppresses a row.
enum SilentOpen {
    @MainActor
    static func log(_ outcome: String, targetId: UUID?, surface: String) {
        guard !DeepLinkEcho.isRecent(targetId) else { return }   // same reach, already logged
        let ctx = AppDatabase.shared.context
        ctx.insert(Attempt(target: targetId.flatMap { TargetStore.shared.target(id: $0) },
                           reasonId: nil, reasonLabel: nil, canonicalKey: nil,
                           outcome: outcome, startedAt: Date(),
                           secondsToDecide: 0, surface: surface))
        try? ctx.save()
    }
}
