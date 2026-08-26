import AppIntents
import Foundation

/// The interception entry point (0001). A user wires this action into a
/// Shortcuts "Open App" automation; when they open the target, the automation
/// runs this intent, which (conditionally) foregrounds Impulse Mirror and
/// starts a reflection.
///
/// **Background-first to break the loop (0013).** This intent does *not* set
/// `openAppWhenRun` — instead it runs in the background, checks the pause and
/// re-trigger guards, and only escalates to the foreground when it actually wants
/// to reflect. When the user taps "Open" we deep-link back to the target app, which
/// re-fires the automation; that re-fire lands in the guard branch below and is
/// logged as the `cooldown` open resolving this reach (0044), and the app never
/// comes forward — so the user stays in the app they opened.
/// (The old `openAppWhenRun = true` foregrounded the app *unconditionally*, before
/// any check could run, which made the loop impossible to break from inside the app.)
///
/// The **per-app** action (0031, the only action since 0064 retired the all-apps
/// flavor): each automation sets the action's App field, so the reflection knows the
/// app with no in-the-moment question.
/// If this action's App is left unconfigured (`nil`), that's an incomplete setup — we
/// foreground a screen that says so and how to fix it. The conditional summary below
/// keeps an empty field `nil` rather than defaulting to iOS's "Ask Each Time".
/// ⚠️ **DO NOT RENAME THIS TYPE OR ITS `target` PROPERTY** (0055 audit). App
/// Intents has no separate identifier: the Swift type name IS the action's
/// persistent id, and a `@Parameter`'s property name IS its stored key. Every
/// automation a user has already built in Shortcuts refers to both. Renaming
/// the type gives them "action no longer available"; renaming `target` silently
/// blanks the App field in every existing automation, so each one falls into
/// the incomplete-setup branch below. Nothing in Swift, in the tests, or in the
/// build can detect either — the title and description are safe to reword, the
/// names are not.
struct ReflectBeforeOpeningIntent: AppIntent, PlatformContinuableIntent {
    // "(Per App)" was this title's disambiguator against the all-apps action; with
    // that action retired (0064), the suffix went with it. Retitling is safe — the
    // TYPE name is the action's identity, not this string.
    static var title: LocalizedStringResource = "Reflect Before Opening"
    static var description = IntentDescription(
        "Pause and reflect before opening an app, then continue or back out."
    )

    #if os(iOS)
    /// iOS 26 lets us declare background-first with on-demand foreground escalation,
    /// so the cooldown skip path never foregrounds. Earlier versions get the same
    /// background-first behavior from `ForegroundContinuableIntent` itself.
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }
    #endif

    /// The title doubles as the unset-field placeholder in the Shortcuts editor, so it
    /// carries the warning (the One Sec pattern; the ⚠️ itself is just the universal
    /// misconfigured sign): the user sees "…opening [App (required ⚠️)]…" until they
    /// set it.
    @Parameter(title: "App (required ⚠️)")
    var target: TargetAppEntity?

    /// The action's body in the Shortcuts editor: says what it does, and makes the
    /// unset App field impossible to miss. The `hasNoValue` branch also declares the
    /// action **valid with no app**, so an empty field is left `nil` rather than
    /// defaulting to Shortcuts' "Ask Each Time" — `perform()` then shows the
    /// setup-incomplete screen instead of iOS prompting.
    static var parameterSummary: some ParameterSummary {
        When(\.$target, .hasNoValue) {
            Summary("Reflect in Impulse Mirror before opening \(\.$target). Select the same app as this automation's trigger.")
        } otherwise: {
            Summary("Reflect in Impulse Mirror before opening \(\.$target).")
        }
    }

    func perform() async throws -> some IntentResult {
        // No app configured on the per-app action → incomplete setup (0031): foreground
        // the screen that says so (any-window guarded so a re-fire doesn't loop).
        //
        // Deliberately NOT behind the pause (0084, Ananta): pause silences
        // reflection asks, and this is not one — it is the only signal that
        // the setup is broken. A paused nil-app fire used to do nothing at
        // all: no reach, no record, no screen, so a paused user could never
        // learn why their mirror stayed silent after the pause ended.
        guard let target else {
            guard RetriggerGuard.shouldReflectAny() else { return .result() }
            try await escalateToForeground()
            RetriggerGuard.stampAny()
            await MainActor.run { ReflectionRouter.shared.beginIncompleteSetup() }
            return .result()
        }
        // 0083 WP2 (TRANSITIONAL) — the study-scope consult, BEFORE the 0076
        // tracked check: while the store has never held a Study row this
        // admits everything (legacy behavior unchanged); once any study
        // exists, only the active study's app intercepts, and every other
        // fire returns here having shown and recorded nothing — 0076's
        // removed-app shape, not a `SilentOpen` case. The full rule, and the
        // Wave 3 plan to delete the fallthrough, live on
        // `StudyStore.seamAdmits`.
        let targetId = target.id
        // 0083 WP8 — step 5's completion signal, BEFORE the seam consult. A
        // purchased (or configured-but-killed) study for this target is
        // waiting on exactly this fire: the automation working IS the
        // verification, and day 0 begins at verification (0082 finding 3's
        // edge — no state may exist in which a paid week waits on a tap).
        // It has to run before `seamAdmits`, because a pre-day-0 study has
        // no window, the scope answers `.ended`, and the guard below would
        // silently eat the one fire the funnel needs to observe — leaving
        // the connect guide's test reporting "didn't run" over a working
        // automation, forever.
        //
        // Scoped to a study awaiting its automation, so every other fire
        // keeps its existing shape: legacy (no studies) records the firing
        // after the gate exactly as before, and a removed app's fire still
        // records nothing (`forget()` on untrack keeps its meaning). After
        // the begin, the seam consult below answers `.active` and THIS fire
        // becomes day 0's first intercept — `StudyStore.begin` day-aligns
        // the window precisely so the triggering reach counts.
        await MainActor.run {
            if StudyStore.shared.studyAwaitingAutomation(targetId: targetId) {
                AutomationVerification.recordFired(targetId: targetId)
                StudyStore.shared.beginStudyForVerifiedAutomation(targetId: targetId)
            }
        }
        let admitted = await MainActor.run {
            StudyStore.shared.seamAdmits(targetId: targetId)
        }
        guard admitted else { return .result() }

        // 0076 — a removed mirror does not intercept, and does not count. The
        // automation the user built during setup goes on firing after they
        // remove the app, because deleting it is not something an app can do
        // for them; this is what makes that firing inert.
        //
        // A PRE-gate check, not a fourth `InterceptionGate.Reason`: `.silent(_)`
        // hands off to `SilentOpen`, which mints a reach for the paused case on
        // purpose, and a removed app must record nothing at all. Nor can it live
        // in the gate itself, which is deliberately pure over UserDefaults and
        // synchronous on every seam's actor; reading the store needs this hop.
        //
        // Note this is the tombstone paying off: `TargetAppQuery.entities(for:)`
        // resolves from `all()`, not `tracked()`, precisely so the row is still
        // here to be found and read as "removed" — a nil target means "the App
        // field was never set", which is a different screen (above).
        let stillTracked = await MainActor.run {
            TargetStore.shared.target(id: targetId)?.isTracked ?? false
        }
        guard stillTracked else { return .result() }

        // 0035 — the shared decision (pause, then the re-trigger guard, else present).
        // The guard gates the UI, never the counting: a paused fire keeps the screen
        // clean during a share, and a cooldown-window fire stays in the background so
        // the user remains in the app they opened (the 0013 loop-breaker). A paused
        // fire still records its reach, silently; a re-fire inside the cooldown window
        // records nothing, because it is the same reach.
        switch InterceptionGate.decide(targetId: target.id) {
        case .silent(let reason):
            AutomationVerification.recordFired(targetId: target.id)
            await SilentOpen.record(reason, targetId: target.id, surface: Surface.appIntent.rawValue)
            return .result()
        case .present:
            // Record the fire BEFORE escalating: the automation fired regardless of
            // whether foregrounding succeeds, so verification must not hinge on it
            // (else the troubleshooter reports "never fired" after a declined prompt).
            AutomationVerification.recordFired(targetId: target.id)
            try await escalateToForeground()
            // Stamp ONLY after escalation succeeds. If it throws (e.g. a declined
            // continue-confirmation on iOS 17–25), arming the guard here would
            // silently swallow opens for the window with no reflection ever shown.
            RetriggerGuard.stamp(target.id)
            await MainActor.run {
                ReflectionRouter.shared.begin(targetId: target.id, startedAt: Date(), surface: Surface.appIntent.rawValue)
            }
            return .result()
        }
    }

}

// `escalateToForeground()` lives in `PlatformContinuableIntent.swift` (0034):
// the real ForegroundContinuableIntent escalation on iOS, a best-effort
// activation next to the non-activating ReflectionPanel on macOS.

// NOTE (0031): intentionally **no** `AppShortcutsProvider`. An App Intent already
// appears in the Shortcuts "Add Action" list by default, where our `parameterSummary`
// gives it a settable **App** field. An AppShortcutsProvider would add a *second*,
// pre-configured "Reflect Before Opening" suggestion with **no editable field** — the
// exact thing that made users bind the wrong one and get a run-time "which app?"
// popup. So we omit it: one action, always settable. (We lose the Siri phrase, which
// the per-app automation flow doesn't need.) `TargetAppQuery.suggestedEntities()`
// still populates the App field's picker with the user's tracked apps.
