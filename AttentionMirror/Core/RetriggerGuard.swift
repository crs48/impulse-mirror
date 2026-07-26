import Foundation

/// Breaks deep-link re-trigger loops (0013) by gating **UI re-presentation only —
/// never counting** (0035). Opening the target app from a reflection re-fires the
/// "app opened" automation; a re-fire within this window is not shown a new
/// reflection — and, crucially, the intent reads the guard *in the background* and
/// declines to foreground at all. (A purely in-app check can't help:
/// `openAppWhenRun = true` used to foreground the app before any check ran, so the
/// loop was unbreakable from inside the app.)
///
/// A fire swallowed here still *counts*: the intents log it as a silent `cooldown`
/// open (see `SilentOpen`), because nothing interposed and the app really opened.
/// `SilentOpen` records it only if it resolves a real interception (0044), so this
/// guard gates the surface while the linking decides the counting.
///
/// Backed by `UserDefaults` rather than in-memory state so it survives the
/// background / cold launches the App Intent may run in. The intent and the app
/// share one container, so no App Group is needed for this single-target app.
enum RetriggerGuard {
    static let window: TimeInterval = 20

    // Key namespace predates the 0035 rename (formerly ReflectCooldown); kept so
    // windows armed before an update still hold after it.
    private static let stamps = StampWindow(namespace: "reflectCooldown", window: window)

    /// Per-app automation: skip the UI if we reflected for *this* app within the window.
    static func shouldReflect(_ id: UUID, now: Date = Date()) -> Bool {
        !stamps.isWithin(id, now: now)
    }

    /// No-app / incomplete-setup case (0031): skip if *any* reflection or picker just
    /// happened — the deep-link back re-fires the unconfigured automation, still a loop.
    static func shouldReflectAny(now: Date = Date()) -> Bool {
        !stamps.isWithin(nil, now: now)
    }

    static func stamp(_ id: UUID, at: Date = Date()) { stamps.stamp(id, at: at) }

    /// Stamp only the any-window (used when no specific app is known).
    static func stampAny(at: Date = Date()) { stamps.stampAny(at: at) }
}
