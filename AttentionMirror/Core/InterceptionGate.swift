import Foundation

/// The one decision every interception seam makes (0035): should this app-open fire
/// present a reflection, or pass through silently and just be counted?
///
/// Extracted so the four seams that intercept — the per-app and all-apps App Intents,
/// the deep-link router, and the macOS activation observer — and the deferred web
/// seam can't each hand-copy (and drift on) the ordering. The rule is fixed here:
///
///  1. **Pause wins first** — a paused fire is silent so a screen-share stays clean.
///  2. **The re-trigger guard gates the UI, never the counting** — a fire inside the
///     window shows nothing but still logs a `"cooldown"` open.
///  3. Otherwise, present the reflection.
///
/// A `.silent` decision hands its outcome to `SilentOpen.log`, which is the only
/// place a row is ever suppressed (the echo of our own deep-link-out).
enum InterceptionGate {
    enum Decision: Equatable {
        case present            // show the reflection surface
        case silent(String)     // no UI; log this Outcome as a confirmed open
    }

    /// For a seam that knows which app fired (per-app intent, deep link, macOS).
    static func decide(targetId: UUID) -> Decision {
        if InterceptionPause.isPaused() { return .silent(Outcome.paused) }
        return RetriggerGuard.shouldReflect(targetId) ? .present : .silent(Outcome.cooldown)
    }

    /// For the all-apps action, which learns the app by asking (no target yet), so it
    /// consults the shared any-window instead of a per-app one.
    static func decideAnyApp() -> Decision {
        if InterceptionPause.isPaused() { return .silent(Outcome.paused) }
        return RetriggerGuard.shouldReflectAny() ? .present : .silent(Outcome.cooldown)
    }
}
