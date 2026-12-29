import Foundation

/// "Did this happen for this app (or for *any* app) within the last N seconds?"
///
/// Used by `RetriggerGuard` (0035) to gate the reflection *surface* — and, since
/// 0044, the same window decides whether a silent fire is the *resolution* of a
/// reach (a `cooldown` open) or a fresh one. Same store, same clock, same
/// per-target-plus-shared-any-key layout, in one place.
///
/// `UserDefaults`-backed rather than in-memory because the App Intents read these
/// windows in background / cold-launch runs; the intent and the app share one
/// container, so no App Group is needed for this single-target app.
struct StampWindow {
    /// Prefixes the keys. Existing key names are load-bearing — a rename orphans the
    /// windows armed by the previous build, so this is fixed per call site.
    private let namespace: String
    private let store = UserDefaults.standard

    let window: TimeInterval

    init(namespace: String, window: TimeInterval) {
        self.namespace = namespace
        self.window = window
    }

    private var anyKey: String { "\(namespace).lastAny" }
    private func key(_ id: UUID) -> String { "\(namespace).app.\(id.uuidString)" }

    /// Stamps this app's window *and* the shared any-window: a seam that knows the
    /// target still arms the any-window for the consumers that don't (the
    /// incomplete-setup guard, whose misconfigured action names no app, and the
    /// check for `Visit`, 0094).
    func stamp(_ id: UUID, at: Date = Date()) {
        store.set(at.timeIntervalSince1970, forKey: key(id))
        store.set(at.timeIntervalSince1970, forKey: anyKey)
    }

    /// Stamp only the shared window, for a fire with no target known
    /// (the incomplete-setup screen).
    func stampAny(at: Date = Date()) {
        store.set(at.timeIntervalSince1970, forKey: anyKey)
    }

    /// Un-arm a window we armed speculatively and then learned we should not have
    /// (a deep-link that turned out not to launch anything).
    func clear(_ id: UUID) {
        store.removeObject(forKey: key(id))
        store.removeObject(forKey: anyKey)
    }

    /// Un-arm just the shared any-window (for a one-shot guard that fires once).
    func clearAny() { store.removeObject(forKey: anyKey) }

    /// Drop this app's key without touching the shared any-window — housekeeping
    /// for a target that is going away (0054), not an un-arm of a live window.
    func forget(_ id: UUID) { store.removeObject(forKey: key(id)) }

    /// When this app's window (or, with nil, the shared any-window) was last
    /// stamped — the raw timestamp, not the in/out verdict (0087). The close
    /// side reads the open side's per-app stamp as its session anchor: it is
    /// a record of the last moment the user was handed into the app, which is
    /// exactly what "how long was the session" must measure from.
    func last(_ id: UUID?) -> Date? {
        let stored = store.double(forKey: id.map(key) ?? anyKey)
        guard stored > 0 else { return nil }
        return Date(timeIntervalSince1970: stored)
    }

    /// Non-nil id → that app's window; nil → the shared any-window.
    func isWithin(_ id: UUID?, now: Date = Date()) -> Bool {
        let last = store.double(forKey: id.map(key) ?? anyKey)
        guard last > 0 else { return false }
        let elapsed = now.timeIntervalSince1970 - last
        // A stamp in the *future* means the clock moved backward (a manual change, or
        // a large NTP correction) since we wrote it. Without the lower bound, `elapsed`
        // is negative, every fire reads as "inside the window", and the app silently
        // stops reflecting and stops counting until the clock catches up. Treat a
        // future stamp as stale instead: fail open, not shut.
        return elapsed >= 0 && elapsed < window
    }
}
