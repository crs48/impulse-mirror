import Foundation

/// The one decision every interception seam makes (0035): should this app-open fire
/// present a reflection, or pass through silently?
///
/// Extracted so the three seams that intercept — the per-app App Intent, the
/// deep-link router, and the macOS activation observer — and the deferred web
/// seam can't each hand-copy (and drift on) the ordering. The rule is fixed here:
///
///  1. **The re-trigger window wins first (0044)** — a fire inside the window a
///     prior interception left is the echo of that same reach: silent, and
///     nothing new is recorded. This beats pause, so "reflected, hit pause, then
///     continued" stays one reach, not a new paused one.
///  2. **Pause** — otherwise, a paused fire is silent but still a reach
///     (`intercepted == false`), so a screen-share stays clean and honest.
///     Two scopes arm this same condition: the global pause (0035) and this
///     app's own pause (0067). They are disjunctive and never write each
///     other's state — an app is silent iff it is globally paused OR
///     app-paused, and each resume affordance clears only the scope it names.
///     The two checks are indistinguishable in outcome, so their order inside
///     this rule is prose, not policy.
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
///
/// **One rule lives outside this file (0076).** A fire for a *removed* app never
/// reaches here: each seam checks `Target.isTracked` first and returns having
/// shown and recorded nothing. It is not a fourth case because every case here
/// is about a target the user still tracks — `.silent(_)` exists to keep
/// counting while the screen stays quiet, and a removed app must not be counted
/// at all. It is not folded into `decide` because this gate is synchronous on
/// all three seams' actors and otherwise reads only UserDefaults, and the
/// tracked flag lives in the store. (0078 added the gate's one deliberate
/// impurity — the latch-guarded stale-question clear at the top of `decide`;
/// it writes nothing the decision reads.) See `ReflectBeforeOpeningIntent.perform()`,
/// `DeepLinkRouter.handle`, and `MacActivationObserver` (which has always
/// matched through `TargetStore.tracked(bundleId:)` and so never had the hole).
enum InterceptionGate {
    /// Why a firing is passing through silently — a transient classification of *this
    /// firing*, not a stored field (0045).
    enum Reason: Equatable {
        case cooldown   // inside the window a prior reach left → the same reach's echo
        /// Paused → a silent reach, no interception shown. One case for both
        /// scopes (global and per-app, 0067): `SilentOpen` behaves identically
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
    ///
    /// One deliberate impurity (0078): an open fire, whatever its outcome,
    /// supersedes any pending "how was your time" question for this app — the
    /// user is back in, and last session's homework is stale. It lives here so
    /// every seam clears consistently; it is fire-and-forget, reads nothing,
    /// and is latch-guarded so the common case (no question outstanding)
    /// never touches the notification center on this hot path.
    ///
    /// The close question (0078) is otherwise INVISIBLE to this gate: the
    /// intercept behaves exactly as shipped whether or not the close toggle
    /// is on. (An earlier draft silenced opens in "after-mode"; the coexist
    /// design replaced it — the two reflections are independent, and the
    /// close side's phantom guard is what keeps the pair from feeding back.)
    static func decide(targetId: UUID) -> Decision {
        #if DEBUG && os(iOS)
        CloseReflectNotice.clearPendingIfAny(targetId: targetId)
        #endif
        if !RetriggerGuard.shouldReflect(targetId) { return .silent(.cooldown) }
        if InterceptionPause.isPaused() { return .silent(.paused) }
        if TargetPause.isPaused(targetId) { return .silent(.paused) }
        return .present
    }
}
