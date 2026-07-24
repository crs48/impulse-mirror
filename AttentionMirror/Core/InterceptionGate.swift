import Foundation

/// The one decision every interception seam makes (0035): should this app-open fire
/// present a reflection, or pass through silently and just be counted?
///
/// Extracted so the four seams that intercept — the per-app and all-apps App Intents,
/// the deep-link router, and the macOS activation observer — and the deferred web
/// seam can't each hand-copy (and drift on) the ordering. The rule is fixed here:
///
///  1. **The re-trigger window wins first (0044)** — a fire inside the window a prior
///     interception left is the *resolution* of that reach: silent, logged as a
///     `cooldown` open. This beats pause, so "reflected, hit pause, then continued"
///     is that reflection's open, not a new paused reach.
///  2. **Pause** — otherwise, a paused fire is silent (a `paused` open) so a
///     screen-share stays clean.
///  3. Otherwise, present the reflection (an interception).
///
/// A `.silent(.cooldown)` decision hands off to `SilentOpen.record`, which attaches the
/// open to the reach it resolves only if there is one (0045) — a self-open with none
/// behind it, like "test this scheme", is simply not recorded.
enum InterceptionGate {
    /// Why a firing is passing through silently — a transient classification of *this
    /// firing*, not a stored field (0045).
    enum Reason: Equatable {
        case cooldown   // inside the window a prior reach left → the resolving open of that reach
        case paused     // globally paused → a fresh open with no interception
    }

    enum Decision: Equatable {
        case present            // show the reflection surface (an interception)
        case silent(Reason)     // no UI; record the open (see SilentOpen)
    }

    /// For a seam that knows which app fired (per-app intent, deep link, macOS).
    static func decide(targetId: UUID) -> Decision {
        if !RetriggerGuard.shouldReflect(targetId) { return .silent(.cooldown) }
        if InterceptionPause.isPaused() { return .silent(.paused) }
        return .present
    }

    /// For the all-apps action, which learns the app by asking (no target yet), so it
    /// consults the shared any-window instead of a per-app one.
    static func decideAnyApp() -> Decision {
        if !RetriggerGuard.shouldReflectAny() { return .silent(.cooldown) }
        if InterceptionPause.isPaused() { return .silent(.paused) }
        return .present
    }
}
