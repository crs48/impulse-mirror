import Foundation

/// Prevents deep-link re-trigger loops (0013): opening the target app from the
/// reflection re-fires the "app opened" automation. We persist a short cooldown
/// ("launch pass") so a re-fire within the window is skipped — and, crucially,
/// the intent reads it *in the background* and then declines to foreground at all.
/// (A purely in-app check can't help: `openAppWhenRun = true` used to foreground the
/// app before any check ran, so the loop was unbreakable from inside the app.)
///
/// Backed by `UserDefaults` rather than in-memory state so it survives the
/// background / cold launches the App Intent may run in. The intent and the app
/// share one container, so no App Group is needed for this single-target app.
enum ReflectCooldown {
    static let window: TimeInterval = 20
    private static let store = UserDefaults.standard
    private static let anyKey = "reflectCooldown.lastAny"
    private static func key(_ id: UUID) -> String { "reflectCooldown.app.\(id.uuidString)" }

    /// Per-app automation: skip if we reflected for *this* app within the window.
    static func shouldReflect(_ id: UUID, now: Date = Date()) -> Bool {
        !within(key(id), now)
    }

    /// Multi-app quick mode (0013), where we don't know which app fired:
    /// skip if *any* reflection just happened (still a re-trigger loop).
    static func shouldReflectAny(now: Date = Date()) -> Bool {
        !within(anyKey, now)
    }

    static func stamp(_ id: UUID, at: Date = Date()) {
        store.set(at.timeIntervalSince1970, forKey: key(id))
        store.set(at.timeIntervalSince1970, forKey: anyKey)
    }

    /// Quick mode: stamp only the any-app window when no specific app is known.
    static func stampAny(at: Date = Date()) {
        store.set(at.timeIntervalSince1970, forKey: anyKey)
    }

    private static func within(_ key: String, _ now: Date) -> Bool {
        let last = store.double(forKey: key)
        return last > 0 && now.timeIntervalSince1970 - last < window
    }
}
