import Foundation

/// Breaks deep-link re-trigger loops (0013) by gating **UI re-presentation only —
/// never counting** (0035). Opening the target app from a reflection re-fires the
/// "app opened" automation; a re-fire within this window is not shown a new
/// reflection — and, crucially, the intent reads the guard *in the background* and
/// declines to foreground at all. (A purely in-app check can't help:
/// `openAppWhenRun = true` used to foreground the app before any check ran, so the
/// loop was unbreakable from inside the app.)
///
/// A fire swallowed here is the same reach re-firing (0044); nothing new is
/// recorded for it (0054 — whether a reach opened is not a metric we track), so
/// this guard purely gates the surface.
///
/// Backed by `UserDefaults` rather than in-memory state so it survives the
/// background / cold launches the App Intent may run in. The intent and the app
/// share one container, so no App Group is needed for this single-target app.
enum RetriggerGuard {
    static let window: TimeInterval = 20

    /// A question can stand for hours before they come back to it (0094). The
    /// reach it asked about is long over then, and opening the app is a new one.
    static let longestReach: TimeInterval = 10 * 60

    /// The same for a notification they tap. They may do that from inside the
    /// app, and people stay in an app for longer than they look at a question.
    static let longestStay: TimeInterval = 60 * 60

    // Key namespace predates the 0035 rename (formerly ReflectCooldown); kept so
    // windows armed before an update still hold after it.
    private static let stamps = StampWindow(namespace: "reflectCooldown", window: window)

    /// Per-app automation: skip the UI if we reflected for *this* app within the window.
    static func shouldReflect(_ id: UUID, now: Date = Date()) -> Bool {
        !stamps.isWithin(id, now: now)
    }

    /// Incomplete-setup case (0031): the per-app action
    /// fired with no App selected, so there is no per-app window to consult — skip if
    /// *any* reflection just happened, because the deep-link back re-fires the
    /// unconfigured automation, still a loop. The action also asks this for `Visit`
    /// (0094), before it has looked up its app.
    static func shouldReflectAny(now: Date = Date()) -> Bool {
        !stamps.isWithin(nil, now: now)
    }

    static func stamp(_ id: UUID, at: Date = Date()) { stamps.stamp(id, at: at) }

    /// When this app's window was last armed — read by the close side (0087)
    /// as the session anchor: every arming of this window is a moment the user
    /// may be on their way into the app (intent escalation, "Open", or closing
    /// the question without opening it, which includes swiping up; 0094).
    static func lastStamp(_ id: UUID) -> Date? { stamps.last(id) }

    /// Stamp only the any-window (the incomplete-setup screen, which knows no app).
    static func stampAny(at: Date = Date()) { stamps.stampAny(at: at) }

    /// Housekeeping for an untracked target (0054): its per-app stamp key would
    /// otherwise sit in UserDefaults forever.
    static func forget(_ id: UUID) { stamps.forget(id) }
}
