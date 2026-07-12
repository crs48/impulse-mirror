import AppIntents
import Foundation

/// The interception entry point (0001). A user wires this action into a
/// Shortcuts "Open App" automation; when they open the target, the automation
/// runs this intent, which (conditionally) foregrounds Attention Mirror and
/// starts a reflection.
///
/// **Background-first to break the loop (0013).** This intent does *not* set
/// `openAppWhenRun` — instead it runs in the background, checks the pause and
/// re-trigger guards, and only escalates to the foreground when it actually wants
/// to reflect. When the user taps "Open" we deep-link back to the target app, which
/// re-fires the automation; that re-fire lands in the guard branch below, logs
/// nothing (it's the echo of our own deep-link, see `DeepLinkEcho`), and the app
/// never comes forward — so the user stays in the app they opened.
/// (The old `openAppWhenRun = true` foregrounded the app *unconditionally*, before
/// any check could run, which made the loop impossible to break from inside the app.)
///
/// The **per-app** action (0031): each automation sets the action's App field, so the
/// reflection knows the app with no in-the-moment question. Its sibling,
/// `ReflectAllAppsIntent`, is the parameterless all-apps flavor that asks instead.
/// If this action's App is left unconfigured (`nil`), that's an incomplete setup — we
/// foreground a screen that says so and how to fix it (the all-apps action is the
/// right tool for a no-configuration automation). The conditional summary below keeps
/// an empty field `nil` rather than defaulting to iOS's "Ask Each Time".
struct ReflectBeforeOpeningIntent: AppIntent, ForegroundContinuableIntent {
    static var title: LocalizedStringResource = "Reflect Before Opening (Per App)"
    static var description = IntentDescription(
        "Pause and reflect before opening an app, then continue or back out."
    )

    /// iOS 26 lets us declare background-first with on-demand foreground escalation,
    /// so the cooldown skip path never foregrounds. Earlier versions get the same
    /// background-first behavior from `ForegroundContinuableIntent` itself.
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }

    /// The title doubles as the unset-field placeholder in the Shortcuts editor, so it
    /// carries the warning (the One Sec pattern): the user sees
    /// "…reaching for [App (must be selected ⚠️)]…" until they set it.
    @Parameter(title: "App (must be selected ⚠️)")
    var target: TargetAppEntity?

    /// The action's body in the Shortcuts editor: says what it does, and makes the
    /// unset App field impossible to miss. The `hasNoValue` branch also declares the
    /// action **valid with no app**, so an empty field is left `nil` rather than
    /// defaulting to Shortcuts' "Ask Each Time" — `perform()` then shows the
    /// setup-incomplete screen instead of iOS prompting.
    static var parameterSummary: some ParameterSummary {
        When(\.$target, .hasNoValue) {
            Summary("Starts a reflection in Attention Mirror before \(\.$target) opens. Select the same app as this automation's trigger.")
        } otherwise: {
            Summary("Starts a reflection in Attention Mirror before \(\.$target) opens. Continue to the app when you're done, or put it down.")
        }
    }

    func perform() async throws -> some IntentResult {
        // Paused (0033): count the open, never foreground. This guard sits before
        // everything else so a screen share stays clean — the skip path is
        // background-only. A paused fire IS a confirmed open: nothing interposed,
        // the app simply opened. Verification still counts it as proof the
        // automation works. (The unconfigured no-target case stays unlogged, like
        // its shown-screen path — it never logged an Attempt to begin with.)
        if InterceptionPause.isPaused() {
            if let target {
                AutomationVerification.recordFired(targetId: target.id)
                await SilentOpen.log(Outcome.paused, targetId: target.id, surface: "appIntent")
            }
            return .result()
        }
        // No app configured on the per-app action → incomplete setup. Foreground the
        // screen that says so (guarded by the any-window so a re-fire doesn't loop).
        guard let target else {
            guard RetriggerGuard.shouldReflectAny() else { return .result() }
            try await escalateToForeground()
            RetriggerGuard.stampAny()
            await MainActor.run { ReflectionRouter.shared.beginIncompleteSetup() }
            return .result()
        }
        // Just reflected for this app (deep-link re-trigger loop, 0013): the guard
        // gates the UI, not the counting (0033) — log the pass-through open unless
        // it's the echo of our own deep-link-out, and stay in the background so the
        // user remains in the app they opened. This is the loop-breaker.
        guard RetriggerGuard.shouldReflect(target.id) else {
            await SilentOpen.log(Outcome.cooldown, targetId: target.id, surface: "appIntent")
            return .result()
        }
        // Record the fire BEFORE escalating: the automation fired regardless of
        // whether foregrounding succeeds, so verification must not hinge on it
        // (else the troubleshooter reports "never fired" after a declined prompt).
        AutomationVerification.recordFired(targetId: target.id)
        try await escalateToForeground()
        // Stamp ONLY after escalation succeeds. If it throws (e.g. a declined
        // continue-confirmation on iOS 17–25), arming the cooldown here would
        // silently swallow opens for the window with no reflection ever shown.
        RetriggerGuard.stamp(target.id)
        await MainActor.run {
            // Present the reflection first; scheduleNext (a small SwiftData fetch)
            // is deferred to its own hop so the UI isn't waiting on it.
            ReflectionRouter.shared.begin(targetId: target.id, startedAt: Date(), surface: "appIntent")
        }
        await MainActor.run {
            CheckInScheduler.scheduleNext()   // event-contingent mid-session check-in (0004)
        }
        return .result()
    }

}

/// Bring Attention Mirror forward to host the reflection — shared by the per-app and
/// all-apps actions. iOS 26 can do this seamlessly (no confirmation tap); earlier
/// versions require the user to confirm.
///
/// ⚠️ TEST ON DEVICE — BOTH BRANCHES BEHAVE DIFFERENTLY PER iOS VERSION.
/// Shortcuts automations don't run in the simulator, so neither path can be
/// verified here. Confirm separately:
///   • iOS 26+: `continueInForeground(alwaysConfirm: false)` should foreground
///     with NO extra tap when the automation fires (verify it's truly seamless).
///   • iOS 17–25: `requestToContinueInForeground()` — verify the reflection still
///     appears (it may require a one-tap "continue" confirmation) and that the
///     cooldown skip path stays in the background (loop stays broken).
extension ForegroundContinuableIntent {
    func escalateToForeground() async throws {
        if #available(iOS 26.0, *) {
            try await continueInForeground(alwaysConfirm: false)
        } else {
            try await requestToContinueInForeground()
        }
    }
}

// NOTE (0031): intentionally **no** `AppShortcutsProvider`. An App Intent already
// appears in the Shortcuts "Add Action" list by default, where our `parameterSummary`
// gives it a settable **App** field. An AppShortcutsProvider would add a *second*,
// pre-configured "Reflect Before Opening" suggestion with **no editable field** — the
// exact thing that made users bind the wrong one and get a run-time "which app?"
// popup. So we omit it: one action, always settable. (We lose the Siri phrase, which
// the per-app automation flow doesn't need.) `TargetAppQuery.suggestedEntities()`
// still populates the App field's picker with the user's tracked apps.
