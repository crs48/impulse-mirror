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
        "Pause and reflect before opening an app. Answer, or skip straight through."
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
        #if os(iOS)
        // 0094: they opened another app, so whatever brought them to this one
        // the last time is over. Not inside the window, where this run may be
        // no more than an echo of our own question.
        if RetriggerGuard.shouldReflectAny() { await Visit.shared.anotherAppOpened() }
        #endif
        // No app configured on the per-app action → incomplete setup (0031): foreground
        // the screen that says so (any-window guarded so a re-fire doesn't loop).
        //
        // Deliberately NOT behind the pause (0078, Ananta): pause silences
        // reflection asks, and this is not one — it is the only signal that
        // the setup is broken. A paused nil-app fire used to do nothing at
        // all: no reach, no record, no screen, so a paused user could never
        // learn why their mirror stayed silent after the pause ended.
        guard let target else {
            try await presentIncompleteSetup()
            return .result()
        }
        // 0091 — the entity's id is a wire token (catalog key, or a UUID string from a
        // pre-0091 binding / a mirror the catalog does not list), not the row's UUID. Map it
        // to the store in ONE hop; a known catalog key with no row yet is created on
        // this first fire, through `MirrorCreation.track` so it opens its observation
        // window (0077) like every other creation path. Everything below keys on the
        // row UUID, exactly as before. A nil here means the binding names nothing in
        // this install (a foreign UUID after a reinstall, a deleted custom target):
        // the same repair screen as an unset field, whose steps — find the automation,
        // re-pick the App — fix both.
        // One hop for everything downstream needs (0090/0091): the row id and
        // tracked flag from resolution, plus the mirror's style and display
        // name — this fetch is already on the hot path, which is what made the
        // model the right home for the style in the first place.
        guard let resolved: (id: UUID, tracked: Bool, style: MirrorStyle, name: String)
            = await MainActor.run(body: {
                guard let r = TargetStore.shared.resolveOrCreate(entityId: target.id) else { return nil }
                let row = TargetStore.shared.target(id: r.id)
                return (r.id, r.isTracked, row?.mirrorStyle ?? .default, row?.displayName ?? "")
            }) else {
            try await presentIncompleteSetup()
            return .result()
        }
        let targetId = resolved.id
        // 0076 — a removed mirror does not intercept, and does not count. The
        // automation the user built during setup goes on firing after they
        // remove the app, because deleting it is not something an app can do
        // for them; this is what makes that firing inert.
        //
        // A PRE-gate check, not a fourth `InterceptionGate.Reason`: `.silent(_)`
        // hands off to `SilentOpen`, which mints a reach for the paused case on
        // purpose, and a removed app must record nothing at all. Nor can it live
        // in the gate itself, which is deliberately pure over UserDefaults and
        // synchronous on every seam's actor; reading the store needed a hop, so
        // `isTracked` rides back with the id from the resolve above.
        //
        // Note this is the tombstone paying off: resolution keeps returning the
        // row (it reads `all()`, not `tracked()`), precisely so it is still here
        // to be found and read as "removed". A target `resolveOrCreate` just
        // created on first fire is tracked by construction and passes.
        guard resolved.tracked else { return .result() }

        // 0035 — the shared decision (pause, then the re-trigger guard, else present).
        // The guard gates the UI, never the counting: a paused fire keeps the screen
        // clean during a share, and a cooldown-window fire stays in the background so
        // the user remains in the app they opened (the 0013 loop-breaker). A paused
        // fire still records its reach, silently; a re-fire inside the cooldown window
        // records nothing, because it is the same reach.
        let decision = InterceptionGate.decide(targetId: targetId,
                                               style: resolved.style,
                                               notificationsAllowed: NotificationAccess.allowed)
        // The decision knows whether this fire arms the window (0090); no seam
        // re-derives it. `.present` is the one exception and stamps inside its
        // own branch instead, because it must not arm until its escalation has
        // actually succeeded — see there.
        if decision.armsCooldown, decision != .present {
            RetriggerGuard.stamp(targetId)
        }
        // 0094 — the screen was due and its cooldown held it back. The first
        // time that happens the home owes an explanation.
        if decision.standsInForScreen(of: resolved.style) {
            await ScreenCooldownState.shared.openedQuietly(targetId)
        }
        switch decision {
        case .silent(let reason):
            AutomationVerification.recordFired(targetId: targetId)
            await SilentOpen.record(reason, targetId: targetId, surface: Surface.appIntent.rawValue)
            return .result()
        case .notify:
            // The Minimal style, or a Standard mirror inside its screen
            // cooldown (0094). Deliberately no escalation on this branch:
            // the user stays in the app they opened, and the question comes
            // to them. The reach is minted BEFORE delivery, so counting never
            // depends on an answer, and its id rides in the notification so a
            // reply writes onto that row rather than minting a second one.
            AutomationVerification.recordFired(targetId: targetId)
            let reachId = await MainActor.run {
                SilentOpen.recordAsked(targetId: targetId, surface: Surface.appIntent.rawValue)
            }
            #if os(iOS)
            // The sweep lives on this branch, not above the gate (efficiency
            // pass): a question can only exist for a mirror that posts one, so
            // running it on every fire made every Standard and Silent open pay
            // an XPC round trip to walk an empty list. The close side already
            // makes this argument for itself in the app root.
            OpenReflectNotice.expireStaleQuestions()
            // The cooldown is stamped either way: the app was opened, and one
            // burst is one reach whether or not the question reached them.
            // What the outcome decides is whether the row keeps claiming a
            // surface (review, 2026-09-07).
            let delivered = await OpenReflectNotice.post(targetId: targetId,
                                                         targetName: resolved.name,
                                                         reachId: reachId)
            if !delivered {
                // Only reachable through a stale permission cache. Correct
                // both halves: the row, so it stops claiming a surface that
                // never appeared, and the cache, so the next fire routes to
                // counting instead of repeating this.
                await MainActor.run {
                    if let reachId { SilentOpen.markUnasked(reachId) }
                }
                NotificationAccess.set(false)
                Log.interception.notice("open question undelivered; mirror counts until permission returns")
            }
            #endif
            return .result()
        case .present:
            // Record the fire BEFORE escalating: the automation fired regardless of
            // whether foregrounding succeeds, so verification must not hinge on it
            // (else the troubleshooter reports "never fired" after a declined prompt).
            AutomationVerification.recordFired(targetId: targetId)
            let decided = Date()
            try await Self.comeForward(self)
            // On iOS 17 to 25 each of two automations for one app waits for its
            // own yes, and the second may get it when they have answered the
            // first. Armed since we decided: this open has been asked about.
            if let armed = RetriggerGuard.lastStamp(targetId), armed >= decided { return .result() }
            // Stamp ONLY after escalation succeeds. If it throws (e.g. a declined
            // continue-confirmation on iOS 17–25), arming the guard here would
            // silently swallow opens for the window with no reflection ever shown.
            // The cooldown that `beginIntercept` starts waits for it too (0094).
            RetriggerGuard.stamp(targetId)
            await MainActor.run {
                ReflectionRouter.shared.beginIntercept(targetId: targetId,
                                                       surface: Surface.appIntent.rawValue)
            }
            return .result()
        }
    }

    /// Coming forward is iOS's to grant and it never grants a test, so the
    /// tests put their own answer here (0094).
    static var comeForward: (Self) async throws -> Void = { try await $0.escalateToForeground() }

    /// The shared repair path for "this automation can't name its app": the App field
    /// is unset, or (0091) its stored binding resolves to nothing in this install.
    /// Deliberately NOT behind the pause (0078) — this is a broken-setup signal,
    /// not a reflection ask, and pause must not hide it.
    private func presentIncompleteSetup() async throws {
        guard RetriggerGuard.shouldReflectAny() else { return }
        try await escalateToForeground()
        RetriggerGuard.stampAny()
        await MainActor.run { ReflectionRouter.shared.beginIncompleteSetup() }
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
