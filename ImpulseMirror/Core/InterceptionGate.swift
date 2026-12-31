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
///  2. **Pause outranks the style (0090)** — otherwise, a paused fire is silent but still a reach
///     (`intercepted == false`), so a screen-share stays clean and honest.
///     Two scopes arm this same condition: the global pause (0035) and this
///     app's own pause (0067). They are disjunctive and never write each
///     other's state — an app is silent iff it is globally paused OR
///     app-paused, and each resume affordance clears only the scope it names.
///     The two checks are indistinguishable in outcome, so their order inside
///     this rule is prose, not policy.
///  3. **The mirror's style (0090)** — otherwise this is a fire we intend to
///     act on, and the style says how loudly: `.screen` presents,
///     `.notification` posts a push notification, `.count` records and says
///     nothing. Pause sitting above this is the whole mental model of the
///     feature: a style is standing policy, a pause is a temporary override
///     of it, and resuming restores whatever the mirror was already set to.
///     **A `.screen` mirror inside its screen cooldown steps down one notch
///     (0094)**: it is read as `.notification` for this fire, so it posts the
///     question where notifications are allowed and only counts where they are
///     not. Nothing is stored, and the other two styles never look at it. Not
///     to be confused with rule 1, which is about the same reach firing twice;
///     this one is about a new reach that need not take over the screen.
///
/// In this file "cooldown" alone is always rule 1's 20-second window. The
/// length the user sets is `ScreenCooldown`.
///
/// **A paused fire deliberately does NOT arm the cooldown window** (Ananta, 0054
/// review). The window belongs to an interception: it exists so the re-open that
/// follows a reflection isn't counted twice. Pausing is a separate mechanism, and
/// the two coexist — a pause begun inside a live window still defers to rule 1.
/// So a run of opens while paused records a reach each; that is the intended
/// reading, not a missing stamp.
///
/// **Every other live decision DOES arm it (0090), including the silent one.**
/// `.notify` and `.silent(.countingOnly)` stamp exactly as `.present` does,
/// because a mirror's numbers have to mean the same thing in all three styles
/// and across a change between them: one burst is one reach whatever the
/// style. Pause remains the single documented exception, and it is an
/// exception about pause rather than about silence.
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
/// at all. It is not folded into `decide` because this gate is deliberately pure
/// over UserDefaults and synchronous on all three seams' actors, and the tracked
/// flag lives in the store. See `ReflectBeforeOpeningIntent.perform()`,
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
        /// 0090 — this mirror counts without asking (`MirrorStyle.count`).
        /// Distinct from `.paused` because it is standing rather than
        /// temporary, and because it stamps the cooldown where pause does
        /// not. Also where a `.notification` mirror lands on a device that
        /// has not allowed notifications: the stored style is NOT rewritten,
        /// so granting permission later restores the question with no user
        /// action. And, on such a device, a `.screen` mirror inside its
        /// screen cooldown (0094).
        case countingOnly
    }

    enum Decision: Equatable {
        case present            // show the reflection surface (an interception)
        /// 0090 — post the quiet question instead of foregrounding. The seam
        /// records the reach itself (before delivery, so counting never
        /// depends on an answer) and never escalates.
        case notify
        case silent(Reason)     // no UI (see SilentOpen for what, if anything, is recorded)

        /// Whether this fire arms the cooldown window.
        ///
        /// The rule this file's header states, made answerable rather than
        /// restated by every seam: a live decision stamps, so one burst is one
        /// reach whatever the style. Pause is the single exception (0054), and
        /// the cooldown echo obviously arms nothing new.
        ///
        /// Three seams re-encoded this as `if reason == .countingOnly` before
        /// it lived here, which is precisely the drift this gate was extracted
        /// (0035) to prevent — a fourth seam, or a fourth reason, would have
        /// got it wrong in silence.
        var armsCooldown: Bool {
            switch self {
            case .present, .notify:      return true
            case .silent(.countingOnly): return true
            case .silent(.cooldown), .silent(.paused): return false
            }
        }

        /// Whether the reflection screen was due and its cooldown sent this
        /// instead (0094). Read off the style rather than given a `Reason` of
        /// its own: a `.screen` mirror has no other way to get either answer,
        /// and no reader of a decision has to act differently because of it.
        func standsInForScreen(of style: MirrorStyle) -> Bool {
            style == .screen && (self == .notify || self == .silent(.countingOnly))
        }
    }

    /// For a seam that knows which app fired (per-app intent, deep link, macOS).
    ///
    /// The close question (0087) is INVISIBLE to this gate, by design: the
    /// feature is an appendage, and the intercept behaves exactly as shipped
    /// whether or not the close toggle is on. (Earlier drafts silenced opens
    /// in "after-mode" and cleared pending questions from here; both were
    /// removed — the close side leans on the cooldown stamps this gate's
    /// callers already leave, and touches nothing of theirs.)
    /// `style` and `notificationsAllowed` are handed in rather than read.
    /// Every seam already holds the `Target` before it calls this (the 0076
    /// `isTracked` check), and the authorization answer is async — so passing
    /// both keeps this function pure over its arguments plus UserDefaults,
    /// which is what lets `PauseTests` and `MirrorStyleTests` drive it with no
    /// store and no notification centre.
    ///
    /// **Neither has a default, deliberately** (review, 2026-09-07). A
    /// defaulted `style` would let a seam that forgot to pass one compile
    /// clean and silently intercept a mirror the user set to Silent, which is
    /// the loudest regression this feature can produce; a defaulted
    /// `notificationsAllowed` would let one silently count a mirror set to
    /// Minimal. Required parameters make both a build error instead, and the
    /// three seams are the whole call graph — the cost is one argument each.
    static func decide(targetId: UUID,
                       style: MirrorStyle,
                       notificationsAllowed: Bool) -> Decision {
        if !RetriggerGuard.shouldReflect(targetId) { return .silent(.cooldown) }
        if InterceptionPause.isPaused() { return .silent(.paused) }
        if TargetPause.isPaused(targetId) { return .silent(.paused) }
        // `effective` is where "Minimal without permission behaves as Silent"
        // is defined, once, for the gate and the four screens that used to
        // restate it. The stored style is never rewritten: the mirror stays
        // Minimal and simply behaves like Silent until permission comes back.
        // The screen cooldown leans on it (0094): held back, a Standard mirror
        // does whatever a Minimal one would do on this device.
        let heldBack = style == .screen && ScreenCooldown.isCooling(targetId)
        let asked: MirrorStyle = heldBack ? .notification : style
        switch asked.effective(notificationsAllowed: notificationsAllowed) {
        case .screen:       return .present
        case .count:        return .silent(.countingOnly)
        case .notification: return .notify
        }
    }
}
