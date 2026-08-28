# Attention Mirror — Simpler Setup: One Automation for Many Apps

> **Status:** Exploration. Today's setup (0009/0011) asks the user to create a
> Shortcuts automation **per app**. This doc asks: can we collapse that to **one
> automation linked to multiple apps** (and maybe a second for "closed"), to cut
> onboarding friction — the product's #1 risk (0001/0011)?
>
> _Note: web search was unavailable while writing this. Claims about whether a
> multi-app automation passes the triggering app, and about re-trigger loops, are
> marked **VERIFY ON DEVICE** — they're cheap to confirm on hardware and decide
> the recommendation's exact shape._

> **Implemented (this pass):** the optional intent target, the in-app 'which app?' chooser, the cooldown loop-guard, and quick-mode setup/verification. Pending on hardware: the two on-device checks (does a multi-app automation pass the app? does deep-linking re-trigger?).
>
> **Superseded by [0031](0031_%5Bx%5D_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md):** the
> single-action quick mode built here was removed, then the idea returned in final
> form as a separate parameterless **"Reflect Before Opening (All Apps)"** action
> (one automation, in-app "which app?" ask), alongside the per-app action. On-device
> answers to this doc's open questions: iOS does **not** pass the triggering app, and
> deep-linking back **does** re-trigger (the cooldown guard ships).

## Problem Statement

Right now ([`SetupAutomationView`](../../AttentionMirror/Targets/SetupAutomationView.swift),
[`OnboardingFlow`](../../AttentionMirror/Onboarding/OnboardingFlow.swift)) the
instructions are: for **each** app you want covered, create a "When [app] Is
Opened → Reflect Before Opening" automation. Ten apps = ten automations. That's a
lot of fiddly setup, and onboarding friction is exactly where this kind of app
loses people (0001).

The user's question: **can we make one automation cover many apps** — or two
automations (one for opening, one for closing) each linked to several apps — so
setup is once-and-done instead of once-per-app?

## Executive Summary

- **Yes — a single "App" automation can target *multiple* apps.** iOS's
  personal-automation **App trigger uses a multi-select app picker**: you can pick
  many apps in one automation and set it to **Is Opened** (and/or **Is Closed**).
  So users can create **one** "when any of these apps opens → Reflect" automation
  instead of N. The user's instinct is right.
- **The catch is "which app?"** With the current per-app setup, the action's
  **App** parameter tells our intent *which* app you opened, so we can personalize
  the prompt ("why are you opening **Instagram**?") and deep-link you **back** to
  it. A single multi-app automation runs the *same* action for *every* app — so
  unless iOS hands the action the **triggering app** (as a "Shortcut Input"
  variable we can wire into the intent), our app **won't know which app you
  opened**. **VERIFY ON DEVICE** whether the App‑opened automation exposes the
  triggering app.
- **Two clean outcomes, design for both:**
  - **If iOS passes the triggering app** → the dream: **one automation, full
    personalization + deep-link**. Wire Shortcut Input → the intent's app param.
  - **If it doesn't** (the likely case) → **one automation + a one-tap in-app
    "which app?" chooser** as the first reflection step, then deep-link to the
    chosen app. One extra tap, but setup drops from N automations to one.
- **Offer two setup modes:** **Quick** (one multi-app automation — fewest steps,
  default) and **Advanced/Per-app** (today's flow — full auto-personalization, no
  "which app?" tap). Let users trade a tap for fewer automations, or vice-versa.
- **Open + Close = sessions.** A second multi-app automation on **Is Closed**
  lets us log when you *leave* an app — turning 0004's "session duration" from an
  estimate into a real measurement, for free, with one more automation.
- **Add a re-trigger cooldown guard regardless.** Opening an app, bouncing to our
  reflection, then deep-linking *back* can **re-fire** the automation → a loop.
  **VERIFY ON DEVICE**; ship a short per-app cooldown ("already reflected for X in
  the last N seconds → skip") so neither single- nor multi-app setups loop. Our
  current code has **no such guard** — a real latent bug.
- **The true zero-Shortcuts path is Family Controls (0001 "Firm Mode").** Its
  `FamilyActivityPicker` selects *many* apps in **one system picker, no Shortcuts
  at all** — the easiest possible multi-app setup. The price is the dead-end shield
  UI (2 buttons, can't host the reflection, can't open our app — 0001). It's the
  right answer *if* easy setup outranks the rich prompt; keep it roadmapped.

## Current State In The Repository

- [`AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift)
  — the intent has a required `@Parameter var target: TargetAppEntity`. A per-app
  automation sets it; a multi-app automation can't set it per-trigger, so this
  parameter must become **optional** (and resolved in-app) for Quick mode.
- [`AttentionMirror/Targets/SetupAutomationView.swift`](../../AttentionMirror/Targets/SetupAutomationView.swift)
  + [`OnboardingFlow.swift`](../../AttentionMirror/Onboarding/OnboardingFlow.swift)
  — both teach **per-app** automation steps; Quick mode needs a multi-app variant
  ("select all your apps in one automation").
- [`AttentionMirror/Reflection/ReflectionRouter.swift`](../../AttentionMirror/Reflection/ReflectionRouter.swift)
  — `begin(targetId:)` assumes we know the target. Quick mode needs a
  `beginUnknown()` path that shows a "which app?" chooser first.
- [`AttentionMirror/Core/AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift)
  — verification keys on a target id; with a multi-app automation, verify "any
  fire happened" instead of per-target.
- **No loop-guard / cooldown anywhere** — needs adding (see Risks).

## External Research

> Web search was unavailable; the following reflects established iOS Shortcuts
> behavior (iOS 16.4–18) plus the constraints documented in 0001. The two items
> tagged **VERIFY ON DEVICE** are the load-bearing unknowns.

- **App trigger is multi-select.** Creating a personal automation with the **App**
  trigger lets you tap **Choose** and select **multiple apps**; the automation then
  fires for any of them. Condition options include **Is Opened** and **Is Closed**
  ([Apple — intro to personal automation](https://support.apple.com/guide/shortcuts/intro-to-personal-automation-apd690170742/ios)).
- **Run Immediately** (turn off *Ask Before Running*) fires app automations with no
  banner (iOS 15+), which Quick mode needs to stay non-blocking (0001).
- **Does the App-opened automation pass *which* app triggered it** to the actions
  (e.g. as **Shortcut Input** you can feed to our intent's parameter)? This is the
  decisive question and is **VERIFY ON DEVICE**. If yes → one automation with full
  personalization. If no → in-app disambiguation.
- **Re-trigger loop.** Deep-linking back to the app you just opened may re-fire the
  open automation. **VERIFY ON DEVICE**; mitigated by a cooldown (below). (Apps in
  this space ship such guards.)
- **Family Controls (0001 Path B)** — `FamilyActivityPicker` selects many apps at
  once with no Shortcuts; `ManagedSettings` shields them; but the shield UI is
  fixed (title + 2 buttons), can't render the reflection, and **can't open our
  app** ([0001 §shield limits](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)).
  Plus the 50-item cap and the entitlement (0002). The easiest setup, the weakest
  prompt.

## Key Findings

1. **One automation for many apps is real** (multi-select App trigger). Setup can
   drop from N automations to **1** (opens) or **2** (opens + closes).
2. **The only thing we lose is automatic "which app" knowledge** — which powers
   the personalized prompt and the deep-link-back. Whether we lose it depends on a
   single device-verifiable fact.
3. **A one-tap in-app "which app?" chooser fully recovers** the multi-app path if
   iOS doesn't pass the triggering app — trading N automations for one tap.
4. **Open + Close automations unlock real session durations** (0004) cheaply.
5. **A cooldown guard is needed anyway** to prevent deep-link re-trigger loops —
   currently missing.
6. **Family Controls is the genuinely-zero-Shortcuts option** but sacrifices the
   reflection UI; it's a different product tradeoff, not a drop-in.
7. **Best UX: offer both modes** — Quick (one automation) by default, Per-app
   (Advanced) for users who want zero in-the-moment taps.

## Options And Tradeoffs

```mermaid
flowchart TD
    Q{How to cover many apps?}
    Q --> A["A · One multi-app 'Is Opened' automation"]
    Q --> B["B · Per-app automations (today)"]
    Q --> C["C · One 'Opened' + one 'Closed' (multi-app)"]
    Q --> D["D · Family Controls (no Shortcuts)"]

    A --> A1{"iOS passes triggering app? (VERIFY)"}
    A1 -->|yes| A2["One automation, full personalization + deep-link 🎉"]
    A1 -->|no| A3["One automation + in-app 'which app?' tap"]

    B --> B1["Knows the app automatically; N automations to create"]
    C --> C1["A + real session durations (0004)"]
    D --> D1["One picker, no Shortcuts — but 2-button shield, no rich prompt"]

    style A2 fill:#d6f5d6,stroke:#2e7d32
    style A3 fill:#d6f5d6,stroke:#2e7d32
    style D1 fill:#fff3cd,stroke:#f9a825
```

| Approach | # automations | Knows which app? | Rich reflection? | Deep-link back? | Setup friction |
|---|---|---|---|---|---|
| **A · Multi-app (Quick) — recommend default** | **1** | via Shortcut Input *or* one in-app tap | ✅ full | ✅ (after we know app) | **lowest (Shortcuts)** |
| B · Per-app (Advanced — today) | N | ✅ automatic | ✅ full | ✅ automatic | high (N automations) |
| C · Open + Close (multi-app) | 2 | same as A | ✅ full | ✅ | low + sessions |
| D · Family Controls (Firm Mode) | 0 | ✅ (tokens) | ❌ 2-button shield | ❌ can't open app | **lowest overall** |

## Recommendation

**Make Quick setup the default: one multi-app "Is Opened" automation, with a
graceful "which app?" fallback if iOS doesn't pass the triggering app; keep
Per-app as an Advanced option; offer an optional second "Is Closed" automation for
session tracking; and add a cooldown loop-guard everywhere. Keep Family Controls
"Firm Mode" on the roadmap as the true zero-Shortcuts path for users who'll accept
the limited prompt.**

1. **Make the intent's app parameter optional.** `ReflectBeforeOpeningIntent`
   gains an optional `target`; if iOS provides the triggering app (Shortcut Input),
   wire it in; otherwise `target == nil`.
2. **Quick-setup flow:** teach one automation — "App → **select all your apps** →
   Is Opened → Run Immediately → add **Reflect Before Opening**." One automation,
   any number of apps.
3. **In-app disambiguation:** if the intent fires with no target, show a fast
   **"Which app are you opening?"** chooser (the user's target list) as step one of
   the reflection, then proceed/deep-link to that app. One extra tap, only in Quick
   mode, only when iOS doesn't pass the app.
4. **Device check first:** **VERIFY ON DEVICE** whether the multi-app automation
   passes the triggering app via Shortcut Input. If it does, wire it and skip the
   chooser entirely (one automation, zero extra taps — the ideal).
5. **Sessions (optional):** offer a second multi-app **Is Closed** automation →
   `LogCloseIntent` that records session end (0004).
   *(2026-08: the Is Closed idea is picked up by 0078 — Reflect After Closing —
   as a per-app `ReflectAfterClosingIntent` that asks a question rather than
   recording a duration; 0004's session measurement stays cancelled.)*
6. **Cooldown guard:** before presenting a reflection, skip if we reflected for
   that app within the last ~N seconds (prevents deep-link re-trigger loops).
7. **Verification:** in Quick mode, flip onboarding's "✓ working" when **any**
   reflection fires (not per-target).
8. **Roadmap Family Controls** "Firm Mode" (0001) for the absolute-easiest setup,
   documenting the shield-UI tradeoff.

### Resolving "which app" (the core flow)

```mermaid
sequenceDiagram
    actor User
    participant SC as One multi-app automation
    participant AM as Attention Mirror
    participant App as The opened app

    User->>App: opens (say) Instagram
    SC->>AM: ReflectBeforeOpeningIntent (target = ? )
    alt iOS passes triggering app (VERIFY)
        AM->>AM: target = Instagram → personalized prompt
    else no triggering app
        AM->>User: "Which app are you opening?" (one tap)
        User->>AM: Instagram
    end
    AM->>User: "Why are you opening Instagram?"
    User->>AM: reason → Open / Never mind
    AM->>App: openURL("instagram://") (cooldown set to avoid re-trigger)
```

### Cooldown loop-guard

```mermaid
stateDiagram-v2
    [*] --> Fired: automation triggers intent
    Fired --> Check: reflected for this app < N s ago?
    Check --> Skip: yes → no-op (avoid loop)
    Check --> Reflect: no → show reflection
    Reflect --> Deeplink: Open → openURL + stamp cooldown
    Deeplink --> [*]
    Skip --> [*]
```

## Example Code

> Illustrative; not compile-checked.

**Optional target + Shortcut-Input wiring:**

```swift
struct ReflectBeforeOpeningIntent: AppIntent {
    static var title: LocalizedStringResource = "Reflect Before Opening"
    static var openAppWhenRun = true

    // Optional now: a per-app automation sets it; a multi-app automation may pass
    // the triggering app (VERIFY ON DEVICE) or leave it nil.
    @Parameter(title: "App")
    var target: TargetAppEntity?

    @MainActor func perform() async throws -> some IntentResult {
        if let target {
            ReflectionRouter.shared.begin(targetId: target.id, surface: "appIntent")
        } else {
            ReflectionRouter.shared.beginUnknown(surface: "appIntentMulti") // in-app "which app?"
        }
        return .result()
    }
}
```

**Cooldown guard (prevents deep-link re-trigger loops):**

```swift
enum ReflectCooldown {
    static var lastByApp: [UUID: Date] = [:]
    static let window: TimeInterval = 20

    @MainActor static func shouldReflect(_ targetId: UUID, now: Date = .now) -> Bool {
        if let t = lastByApp[targetId], now.timeIntervalSince(t) < window { return false }
        lastByApp[targetId] = now
        return true
    }
}
```

**In-app "which app?" chooser (Quick-mode fallback) — one tap, then proceed:**

```swift
struct WhichAppStep: View {
    @Query(sort: \Target.sortOrder) private var targets: [Target]
    var onPick: (Target) -> Void
    var body: some View {
        VStack(spacing: 8) {
            Text("Which app are you opening?").font(.headline)
            ForEach(targets) { t in
                Button { onPick(t) } label: {
                    Label(t.displayName, systemImage: t.sfSymbol).frame(maxWidth: .infinity)
                }.buttonStyle(.bordered)
            }
        }.padding()
    }
}
```

**Quick-setup instructions (one automation, many apps):**

```
1. Shortcuts → Automation → + → New Automation
2. App → Choose → SELECT ALL the apps you want → Is Opened → Next
3. Run Immediately (Ask Before Running OFF)
4. Add Action → "Reflect Before Opening" → Done
   (Optional) Repeat with "Is Closed" to track when you leave apps.
```

## Risks And Open Questions

- **Does the multi-app automation pass the triggering app? (VERIFY ON DEVICE)** —
  the whole "one automation, zero extra taps" ideal hinges on this. **Mitigation:**
  ship the in-app "which app?" chooser so Quick mode works either way; light it up
  to skip the chooser if the app *is* passed.
- **Deep-link re-trigger loop (VERIFY ON DEVICE).** Opening the app from our
  reflection may re-fire the automation. **Mitigation:** the cooldown guard, for
  both single- and multi-app setups (currently missing — fix regardless).
- **"Is Closed" reliability.** The close trigger can be flakier than open.
  **Mitigation:** treat session-end as best-effort; keep 0004's inferred-duration
  fallback.
- **Wrong/over-selection of apps.** Users might select apps they didn't mean to.
  **Mitigation:** the in-app target list stays the source of truth for *what we
  reflect on*; an automation firing for an unknown app can show a generic prompt or
  a "manage apps" hint.
- **Verification semantics change.** With one automation, per-target "✓ working"
  doesn't apply. **Mitigation:** verify "any fire" in Quick mode.
- **Family Controls tradeoff.** Easiest setup, but no rich prompt + entitlement +
  50-app cap (0001/0002). **Mitigation:** roadmap as opt-in Firm Mode, clearly
  labeled.
- **Open question — default to Quick or Per-app?** Lean **Quick** (fewest
  automations) with Per-app as Advanced; revisit after the device check (if the app
  *is* passed, Quick is strictly better and Per-app can be retired).
- **Open question — is one extra "which app?" tap acceptable** given 0001's
  fast-path ethos? It's one tap, only in Quick mode — likely worth it for N→1
  setup; A/B it.

## Implementation Checklist

- [ ] **Device check:** create one multi-app "Is Opened" automation; confirm
      whether the triggering app is exposed to the action (Shortcut Input).
- [ ] **Device check:** confirm whether deep-linking back re-fires the automation
      (loop), and that the cooldown prevents it.
- [ ] Make `ReflectBeforeOpeningIntent.target` **optional**; add
      `ReflectionRouter.beginUnknown()`.
- [ ] Build the in-app **"Which app?" chooser** as the first reflection step when
      target is unknown; then deep-link to the chosen app.
- [ ] If the triggering app *is* passed, wire **Shortcut Input → target** and skip
      the chooser.
- [ ] Add the **cooldown loop-guard** to the reflection entry path.
- [ ] Add **Quick-setup** instructions (one multi-app automation) to
      `SetupAutomationView` + onboarding; keep **Per-app** as Advanced.
- [ ] Quick-mode **verification** = "any reflection fired".
- [ ] (Optional) `LogCloseIntent` + a second "Is Closed" multi-app automation for
      **session durations** (0004).
- [ ] (Roadmap) Family Controls "Firm Mode" multi-app picker (0001), with the
      shield-UI tradeoff documented.

## Validation Checklist

- [ ] A user can cover **many apps with one automation**; opening any selected app
      launches the reflection.
- [ ] If iOS passes the app, the prompt is **auto-personalized** with no extra tap;
      if not, the **"which app?" chooser** appears and then proceeds/deep-links
      correctly.
- [ ] Choosing **Open** deep-links to the right app and **does not loop** (cooldown
      verified on device).
- [ ] Per-app (Advanced) mode still works unchanged for users who prefer it.
- [ ] (If built) the **Is Closed** automation logs session end; durations in the
      mirror become real, not inferred.
- [ ] Onboarding's "✓ working" flips on the first reflection in Quick mode.

## References

- [Apple — Intro to personal automation (Shortcuts)](https://support.apple.com/guide/shortcuts/intro-to-personal-automation-apd690170742/ios) ·
  [How-To Geek — launch a shortcut when you open an app](https://www.howtogeek.com/676204/how-to-automatically-launch-shortcuts-when-you-open-an-app-on-iphone-or-ipad/)
- Internal: [0001 — Interception & shield limits](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0004 — Sessions / durations](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md) ·
  [0009 — MVP build spec](0009_%5Bx%5D_MVP_BUILD_SPEC.md) ·
  [0011 — Onboarding flow](0011_%5Bx%5D_ONBOARDING_FLOW.md) ·
  built code: [`ReflectBeforeOpeningIntent`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift) ·
  [`SetupAutomationView`](../../AttentionMirror/Targets/SetupAutomationView.swift)
```
