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
///     Two scopes arm the same condition: the global pause (0035) and this
///     app's own pause (0064). They are disjunctive and never write each
///     other's state — an app is silent iff it is globally paused OR
///     app-paused, and each resume affordance clears only the scope it names.
///     Steps 2 and 3 below are indistinguishable in outcome; the order is
///     prose, not policy.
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
        /// Paused → a silent reach, no interception shown. One case for both
        /// scopes (global and per-app, 0064): `SilentOpen` behaves identically
        /// for each, and a scope split would ripple through every seam's switch
        /// for no behavioural difference. It can become an associated value if
        /// a reader ever needs to tell them apart.
        case paused
    }

    enum Decision: Equatable {
        case present            // show the reflection surface (an interception)
        case silent(Reason)     // no UI (see SilentOpen for what, if anything, is recorded)
    }

    /// For a seam that knows which app fired (per-app intent, deep link, macOS).
    static func decide(targetId: UUID) -> Decision {
        if !RetriggerGuard.shouldReflect(targetId) { return .silent(.cooldown) }
        if InterceptionPause.isPaused() { return .silent(.paused) }
        if TargetPause.isPaused(targetId) { return .silent(.paused) }
        return .present
    }

    /// For the all-apps action, which learns the app by asking (no target yet), so it
    /// consults the shared any-window instead of a per-app one.
    ///
    /// Per-app pause (0064) cannot apply here and deliberately isn't faked: there
    /// is no target at decision time, and dismissing the ask sheet *after* the
    /// user has named the app would be a worse surface than the prompt. So the
    /// per-app automations, the deep link and the macOS observer honour per-app
    /// pause; the all-apps automation honours only the global one. Same accepted
    /// shape as the target-less paused reach this path already records.
    static func decideAnyApp() -> Decision {
        if !RetriggerGuard.shouldReflectAny() { return .silent(.cooldown) }
        if InterceptionPause.isPaused() { return .silent(.paused) }
        return .present
    }
}
