import Foundation

/// Breaks deep-link re-trigger loops (0013) by gating **UI re-presentation only —
/// never counting** (0033). Opening the target app from a reflection re-fires the
/// "app opened" automation; a re-fire within this window is not shown a new
/// reflection — and, crucially, the intent reads the guard *in the background* and
/// declines to foreground at all. (A purely in-app check can't help:
/// `openAppWhenRun = true` used to foreground the app before any check ran, so the
/// loop was unbreakable from inside the app.)
///
/// Since 0033, a fire swallowed here still *counts*: the intents log it as a
/// silent "cooldown" open (see `SilentOpen`), because nothing interposed and the
/// app really opened. Whether that log is a duplicate of an open we already
/// recorded is `DeepLinkEcho`'s call, not this guard's.
///
/// Backed by `UserDefaults` rather than in-memory state so it survives the
/// background / cold launches the App Intent may run in. The intent and the app
/// share one container, so no App Group is needed for this single-target app.
enum RetriggerGuard {
    static let window: TimeInterval = 20
    private static let store = UserDefaults.standard
    // Key names predate the 0033 rename (formerly ReflectCooldown); kept so
    // windows armed before an update still hold after it.
    private static let anyKey = "reflectCooldown.lastAny"
    private static func key(_ id: UUID) -> String { "reflectCooldown.app.\(id.uuidString)" }

    /// Per-app automation: skip the UI if we reflected for *this* app within the window.
    static func shouldReflect(_ id: UUID, now: Date = Date()) -> Bool {
        !within(key(id), now)
    }

    /// No-app / incomplete-setup case (0031): skip if *any* reflection or picker just
    /// happened — the deep-link back re-fires the unconfigured automation, still a loop.
    static func shouldReflectAny(now: Date = Date()) -> Bool {
        !within(anyKey, now)
    }

    static func stamp(_ id: UUID, at: Date = Date()) {
        store.set(at.timeIntervalSince1970, forKey: key(id))
        store.set(at.timeIntervalSince1970, forKey: anyKey)
    }

    /// Stamp only the any-window (used when no specific app is known).
    static func stampAny(at: Date = Date()) {
        store.set(at.timeIntervalSince1970, forKey: anyKey)
    }

    private static func within(_ key: String, _ now: Date) -> Bool {
        let last = store.double(forKey: key)
        return last > 0 && now.timeIntervalSince1970 - last < window
    }
}
