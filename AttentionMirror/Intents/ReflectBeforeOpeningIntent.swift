import AppIntents
import Foundation

/// The interception entry point (0001). A user wires this action into a
/// Shortcuts "Open App" automation; when they open the target, the automation
/// runs this intent, which (conditionally) foregrounds Attention Mirror and
/// starts a reflection.
///
/// **Background-first to break the loop (0013).** This intent does *not* set
/// `openAppWhenRun` — instead it runs in the background, checks the cooldown, and
/// only escalates to the foreground when it actually wants to reflect. When the
/// user taps "Open" we deep-link back to the target app, which re-fires the
/// automation; that re-fire lands in the cooldown branch below, returns silently,
/// and the app never comes forward — so the user stays in the app they opened.
/// (The old `openAppWhenRun = true` foregrounded the app *unconditionally*, before
/// any check could run, which made the loop impossible to break from inside the app.)
///
/// The app parameter is **optional** (0024): a per-app automation always sets it —
/// either via the runtime-generated per-app action ("Reflect before opening X") or
/// by setting the generic action's App field. `nil` only happens when someone wires
/// the generic action without picking an app; we surface a graceful "not linked yet"
/// message rather than a chooser.
struct ReflectBeforeOpeningIntent: AppIntent, ForegroundContinuableIntent {
    static var title: LocalizedStringResource = "Reflect Before Opening"
    static var description = IntentDescription(
        "Pause and reflect before opening an app, then continue or back out."
    )

    /// iOS 26 lets us declare background-first with on-demand foreground escalation,
    /// so the cooldown skip path never foregrounds. Earlier versions get the same
    /// background-first behavior from `ForegroundContinuableIntent` itself.
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }

    @Parameter(title: "App")
    var target: TargetAppEntity?

    /// A **conditional** summary (0024). The `otherwise` branch surfaces the App as an
    /// inline, settable field ("Reflect before opening [App]") for the per-app case.
    /// The `hasNoValue` branch tells Shortcuts the action is valid with **no app** — so
    /// an empty field is left `nil` (not defaulted to "Ask Each Time"), and iOS does NOT
    /// show its own picker. `perform()` then gets `target == nil` and we disambiguate
    /// inside our own chat instead.
    static var parameterSummary: some ParameterSummary {
        When(\.$target, .hasNoValue) {
            Summary("Reflect before opening an app")
        } otherwise: {
            Summary("Reflect before opening \(\.$target)")
        }
    }

    func perform() async throws -> some IntentResult {
        if let target {
            // Skip if we just reflected for this app (deep-link re-trigger loop, 0013).
            // Returning here in the background means the app is NOT foregrounded — the
            // user stays in the app they opened. This is the loop-breaker.
            guard ReflectCooldown.shouldReflect(target.id) else { return .result() }
            // Record the fire BEFORE escalating: the automation fired regardless of
            // whether foregrounding succeeds, so verification must not hinge on it
            // (else the troubleshooter reports "never fired" after a declined prompt).
            AutomationVerification.recordFired(targetId: target.id)
            try await escalateToForeground()
            // Stamp ONLY after escalation succeeds. If it throws (e.g. a declined
            // continue-confirmation on iOS 17–25), arming the cooldown here would
            // silently swallow opens for the window with no reflection ever shown.
            ReflectCooldown.stamp(target.id)
            await MainActor.run {
                // Present the reflection first; scheduleNext (a small SwiftData fetch)
                // is deferred to its own hop so the UI isn't waiting on it.
                ReflectionRouter.shared.begin(targetId: target.id, startedAt: Date(), surface: "appIntent")
            }
            await MainActor.run {
                CheckInScheduler.scheduleNext()   // event-contingent mid-session check-in (0004)
            }
        } else {
            // No app on the action (someone wired the generic action without picking
            // an app). There's nothing to reflect on or deep-link back to, so we don't
            // present a chooser (0024) — just surface a graceful "not linked yet" hint.
            try await escalateToForeground()
            await MainActor.run {
                ReflectionRouter.shared.beginUnlinked()
            }
        }
        return .result()
    }

    /// Bring Attention Mirror forward to host the reflection. iOS 26 can do this
    /// seamlessly (no confirmation tap); earlier versions require the user to confirm.
    ///
    /// ⚠️ TEST ON DEVICE — BOTH BRANCHES BEHAVE DIFFERENTLY PER iOS VERSION.
    /// Shortcuts automations don't run in the simulator, so neither path can be
    /// verified here. Confirm separately:
    ///   • iOS 26+: `continueInForeground(alwaysConfirm: false)` should foreground
    ///     with NO extra tap when the automation fires (verify it's truly seamless).
    ///   • iOS 17–25: `requestToContinueInForeground()` — verify the reflection still
    ///     appears (it may require a one-tap "continue" confirmation) and that the
    ///     cooldown skip path stays in the background (loop stays broken).
    private func escalateToForeground() async throws {
        if #available(iOS 26.0, *) {
            try await continueInForeground(alwaysConfirm: false)
        } else {
            try await requestToContinueInForeground()
        }
    }
}

// NOTE (0024): intentionally **no** `AppShortcutsProvider`. An App Intent already
// appears in the Shortcuts "Add Action" list by default, where our `parameterSummary`
// gives it a settable **App** field. An AppShortcutsProvider would add a *second*,
// pre-configured "Reflect Before Opening" suggestion with **no editable field** — the
// exact thing that made users bind the wrong one and get a run-time "which app?"
// popup. So we omit it: one action, always settable. (We lose the Siri phrase, which
// the per-app automation flow doesn't need.) `TargetAppQuery.suggestedEntities()`
// still populates the App field's picker with the user's tracked apps.
