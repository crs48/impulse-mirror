import Foundation

/// The one decision every interception seam makes (0035): should this app-open fire
/// present a reflection, or pass through silently?
///
/// Extracted so the four seams that intercept — the per-app and all-apps App Intents,
/// the deep-link router, and the macOS activation observer — and the deferred web
/// seam can't each hand-copy (and drift on) the ordering. The rule is fixed here:
///
///  1. **The re-trigger window wins first (0044)** — a fire inside the window a
///     prior interception left is the echo of that same reach: silent, and
///     nothing new is recorded. This beats pause, so "reflected, hit pause, then
///     continued" stays one reach, not a new paused one.
///  2. **Pause** — otherwise, a paused fire is silent but still a reach
///     (`intercepted == false`), so a screen-share stays clean and honest.
///  3. Otherwise, present the reflection (an interception).
///
/// **A paused fire deliberately does NOT arm the cooldown window** (Ananta, 0054
/// review). The window belongs to an interception: it exists so the re-open that
/// follows a reflection isn't counted twice. Pausing is a separate mechanism, and
/// the two coexist — a pause begun inside a live window still defers to rule 1.
/// So a run of opens while paused records a reach each; that is the intended
/// reading, not a missing stamp.
///
/// A `.silent` decision hands off to `SilentOpen.record`, which mints a reach for
/// the paused case and nothing for the cooldown echo (0054). A self-open, like
/// "test this scheme", is swallowed entirely.
enum InterceptionGate {
    /// Why a firing is passing through silently — a transient classification of *this
    /// firing*, not a stored field (0045).
    enum Reason: Equatable {
        case cooldown   // inside the window a prior reach left → the same reach's echo
        case paused     // globally paused → a silent reach, no interception shown
    }

    enum Decision: Equatable {
        case present            // show the reflection surface (an interception)
        case silent(Reason)     // no UI (see SilentOpen for what, if anything, is recorded)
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
