# Attention Mirror — First-Run Onboarding Flow

> **Status:** Exploration → build spec. A complete first-run onboarding that takes
> a brand-new user from install to their **first real reflection logged** — through
> understanding the idea, adding an app, creating the Shortcuts automation, opening
> that app for real, answering "why," and landing back on their data. Expands
> 0009's Phase 4 ([`SetupAutomationView`](../../AttentionMirror/Targets/SetupAutomationView.swift))
> into a guided flow and reuses the already-built
> [`AutomationVerification`](../../AttentionMirror/Core/AutomationVerification.swift),
> [`ReflectionRouter`](../../AttentionMirror/Reflection/ReflectionRouter.swift), and
> seeded targets.

## Problem Statement

A new user installs Attention Mirror and… needs to do real work before anything
happens: understand the concept, add a target app, and **manually build a
Shortcuts automation** so opening that app triggers our reflection. Only then do
they experience the product. We want a polished onboarding that:

- Introduces the workflow **right off the bat**, non-judgmentally.
- Walks them through **connecting an app** (Instagram / YouTube / their choice) and
  the **step-by-step Shortcuts setup**.
- Takes them through the **whole loop live**: integrate an app → open it → get the
  "why are you opening this?" prompt → log it → return to the home screen → **see
  their data**.

The make-or-break tension: onboarding best practice says reach the **"aha moment"
within ~60 seconds** ([webisoft](https://webisoft.com/articles/mobile-onboarding-best-practices/),
[nextnative](https://nextnative.dev/blog/mobile-onboarding-best-practices)), and
**77% of users churn within 3 days** if they don't ([VWO](https://vwo.com/blog/mobile-app-onboarding-guide/)).
But the **Shortcuts automation setup inherently takes longer than 60 seconds** and
**cannot be automated** (iOS has no API to create a personal automation; the user
must build it by hand). If onboarding *is* the automation setup, most users bail
before ever feeling the value.

## Executive Summary

- **Decouple "feel the value" from "make it real."** Give an **instant in-app demo
  reflection** in the first ~30 seconds (a simulated "you opened Instagram" → the
  real reflection UI → pick a reason → "that's the whole idea") so the aha lands
  *before* any setup. **Then** guide the real automation while motivation is high.
  This resolves the 60-second-aha vs. multi-minute-setup tension directly.
- **The automation step is the crux and can't be skipped technically.** iOS lets us
  auto-register the *action* (our `ReflectBeforeOpeningIntent` already appears in
  Shortcuts via `AppShortcutsProvider`), but the **trigger ("When Instagram is
  opened") must be created manually in the Automations tab** — no API, no
  importable automation, no reliable deep link to the new-automation screen
  (`shortcuts://` only opens the app). So onboarding must make the manual steps
  **dead simple**: numbered steps, real screenshots, a "copy app name" helper, and
  a deep link into Shortcuts.
- **Close the loop with a live test + return detection.** After setup, prompt
  *"Now open Instagram from your Home Screen."* The automation fires → our intent
  foregrounds the app and shows the reflection (over onboarding) → they answer →
  on return, onboarding detects the fire (`AutomationVerification`) and
  **celebrates** the first logged reflection, then lands them on their data. This
  is exactly the "whole loop" the user described.
- **Learn by doing, progressive, celebratory, skippable.** Interactive over static
  slideshows; set up **one** app to activate (not all); a progress indicator and a
  small celebration on success ([nextnative](https://nextnative.dev/blog/mobile-onboarding-best-practices)).
  Provide a **manual fallback** ("Reflect Now") so users who can't/won't finish the
  automation still get partial value and aren't dead-ended.
- **It's mostly additive to the built app.** New: an `OnboardingState` + a paged
  `OnboardingFlow` presented on first launch. Reused: seeded targets, the
  reflection UI/router, `SetupAutomationView`'s steps, and `AutomationVerification`.
  The setup + live-test steps need **device** validation (Simulator can't run
  automations); the rest is Simulator-developable.

## Current State In The Repository

The pieces this flow orchestrates already exist (0009):

- [`AttentionMirror/Targets/SetupAutomationView.swift`](../../AttentionMirror/Targets/SetupAutomationView.swift)
  — the 7-step guided Shortcuts setup + `shortcuts://` deep link + "✓ working"
  verification. The onboarding **embeds/expands** this rather than duplicating it.
- [`AttentionMirror/Core/AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift)
  — records per-target "the intent fired" (UserDefaults); the live-test step polls
  this on foreground.
- [`AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift)
  — `AppShortcutsProvider` already surfaces the action in Shortcuts; `perform()`
  calls `AutomationVerification.recordFired` + `ReflectionRouter.begin`.
- [`AttentionMirror/Reflection/ReflectionRouter.swift`](../../AttentionMirror/Reflection/ReflectionRouter.swift)
  + `ReflectionView`/`ReflectionContainer` — the reflection presented as a
  full-screen cover; works during onboarding too. The **demo** step reuses
  `ReflectionView` with a `surface: "onboardingDemo"`.
- [`AttentionMirror/Model/SeedData.swift`](../../AttentionMirror/Model/SeedData.swift)
  — already seeds Instagram + YouTube targets and the reason set, so onboarding has
  something to pick immediately.
- [`AttentionMirror/App/AttentionMirrorApp.swift`](../../AttentionMirror/App/AttentionMirrorApp.swift)
  — where the onboarding `fullScreenCover` is presented on first launch (next to
  the existing reflection cover).

No onboarding flow exists yet. Proposed additions:

```
AttentionMirror/
  Onboarding/
    OnboardingState.swift     # completed? + currentStep + setupTargetId (persisted)
    OnboardingFlow.swift      # paged container, progress, skip
    Steps/
      WelcomeStep.swift       # concept, non-judgmental (1–2 short screens)
      DemoStep.swift          # instant demo reflection (the 60s aha)
      PickAppStep.swift       # choose the first target
      AutomationStep.swift    # guided Shortcuts setup (expands SetupAutomationView)
      LiveTestStep.swift      # "open it now" + return detection + celebrate
      DoneStep.swift          # land on data / add more apps
```

## External Research

### How comparable apps onboard the Shortcuts hurdle

Opal guides first-time automation creation with explicit steps — *open Shortcuts →
"+" or "New Automation" → step by step* — and documents multiple Shortcuts
recipes ([Opal × Shortcuts](https://www.opal.so/help/5-ways-to-use-opal-with-shortcuts),
[Opal onboarding flow on Mobbin](https://mobbin.com/flows/7b6dc8e9-56e3-4db3-a898-cfdddc9b1e8a),
[Opal flows on PageFlows](https://pageflows.com/ios/products/opal/)). The pattern is
universal because the platform forces it: **the trigger is manual**; apps compete
on how clearly they walk you through it. one sec's whole reputation rests on making
this one-time setup feel easy (0001).

### Onboarding best practices (2025)

- **Aha moment in ~60s; interactive over static.** "Static slideshows are
  outdated; use interactive tutorials requiring users to complete small tasks" —
  learn by doing ([nextnative](https://nextnative.dev/blog/mobile-onboarding-best-practices)).
- **Progressive disclosure** — introduce features when relevant, not all upfront
  ([webisoft](https://webisoft.com/articles/mobile-onboarding-best-practices/)).
- **Celebrate + show progress** — progress bars, confetti, motivational copy keep
  users moving ([nextnative](https://nextnative.dev/blog/mobile-onboarding-best-practices)).
- **Activation is existential** — 77% of users churn within 3 days; a
  "survey-plus-lesson" onboarding lifted trial starts 25% ([VWO](https://vwo.com/blog/mobile-app-onboarding-guide/)).

### Platform constraints (carried from 0001/0009)

- **Personal automations can't be created programmatically or imported** — only the
  *action* can be auto-registered (we do, via `AppShortcutsProvider`). The trigger
  is hand-built in the Automations tab.
- **iOS 15+: "Run Immediately" / "Ask Before Running OFF"** means the automation
  fires silently with no banner — essential for a non-blocking feel (0001).
- **`shortcuts://`** opens the Shortcuts app; there is **no reliable public deep
  link** straight to the new-automation screen. So we land them in Shortcuts and
  give crisp on-screen steps to follow.

## Key Findings

1. **Demo-first is the unlock.** Letting users *feel* the reflection in seconds —
   before any setup — converts the painful automation step from "a wall before
   value" into "the way to keep the thing you already liked."
2. **The automation step is irreducible friction; design for it, don't wish it
   away.** Crisp numbered steps + real Shortcuts screenshots + a "copy app name"
   helper + deep link + return-detection are the levers.
3. **Closing the loop live is the activation event.** The first *real* automation
   fire (`AutomationVerification`) is the true "activated" milestone — celebrate it
   and land them on their first data point.
4. **Activate on ONE app.** Don't make users set up everything; one success is
   activation, then "add more."
5. **Always provide a non-dead-end fallback.** "Reflect Now" (manual) gives value
   without the automation, so users who skip aren't lost.
6. **Reuse, don't rebuild.** The reflection UI, router, verification, seeds, and
   step copy already exist — onboarding is orchestration + state, not new
   mechanics.
7. **Setup + live test are device-only.** Build/QA the demo and UI in the
   Simulator; validate the automation + live fire on hardware (0009's caveat).

## Options And Tradeoffs

### Where the "aha" goes relative to setup

| Option | Time-to-aha | Setup completion | Verdict |
|---|---|---|---|
| **Demo-first, then guided setup (recommend)** | ~30s (simulated) | higher (motivated) | **Adopt** |
| Setup-first, value after | minutes (or never) | lower (wall before value) | reject |
| Value claims only (slideshow), setup later | seconds but hollow | lowest | reject |

### Reducing the automation friction

| Lever | Effect | Note |
|---|---|---|
| Demo-first motivation | fewer drop-offs at setup | the big one |
| Real Shortcuts **screenshots / short video** | far clearer than text | asset upkeep as iOS changes |
| **Copy app name** button | avoids mis-set action parameter | tiny, high-value |
| `shortcuts://` deep link | one tap to Shortcuts | no deep link to *new automation* |
| **Return detection** (scenePhase) | auto-advance, feels magic | core to the live test |
| Pre-seeded targets + auto-registered action | less to configure | already done (0009) |
| Manual **"Reflect Now"** fallback | no dead end | partial value if they skip |

### Live-test interruption handling

The live test *requires* the user to leave the app (open Instagram). Options:

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| **Persist onboarding state; detect fire on return (recommend)** | survives the interruption; "magic" auto-advance | a little state plumbing | **Adopt** |
| Keep user in-app, only simulate | simple | never proves the *real* loop | demo only, not the test |
| Require manual "I did it" tap | trivial | unverified; users fib | fallback only |

## Recommendation

**Ship a 6-step, demo-first onboarding that gives the aha in seconds, guides the
one-time Shortcuts setup with crisp steps + screenshots + a copy helper, then runs
a live test with return-detection that celebrates the first real reflection and
lands the user on their data — skippable, with a manual "Reflect Now" fallback.**

### The flow

```mermaid
flowchart TD
    Launch[First launch] --> W["1 · Welcome — the idea, non-judgmental (≤2 screens)"]
    W --> Demo["2 · Demo reflection — instant aha, no setup\n(real reflection UI, simulated open)"]
    Demo --> Pick["3 · Pick your first app (Instagram / YouTube / …)"]
    Pick --> Setup["4 · Guided Shortcuts setup\n(steps + screenshots + copy name + open Shortcuts)"]
    Setup --> Test["5 · Live test — 'Open Instagram now'"]
    Test -->|automation fires → reflection → answer → return| Win["6 · 🎉 You did it — first reflection logged"]
    Win --> Home["Home / mirror with first data point + 'Add more apps'"]

    W -.skip.-> Home
    Setup -.->|can't finish?| Fallback["Use 'Reflect Now' manually (partial value)"]
    Fallback -.-> Home
    Test -.->|didn't fire| Retry["Re-check steps / re-open Shortcuts"]
    Retry -.-> Test
    style Demo fill:#d6f5d6,stroke:#2e7d32
    style Win fill:#d6f5d6,stroke:#2e7d32
    style Setup fill:#fff3cd,stroke:#f9a825
```

### Onboarding state machine (survives leaving the app)

```mermaid
stateDiagram-v2
    [*] --> Welcome
    Welcome --> Demo
    Demo --> PickApp
    PickApp --> Automation: target chosen (setupTargetId saved)
    Automation --> InShortcuts: tap "Open Shortcuts" (app backgrounded)
    InShortcuts --> Automation: return (scenePhase active)
    Automation --> LiveTest: "I created it → test"
    LiveTest --> Reflecting: user opens target → intent fires → reflection cover
    Reflecting --> LiveTest: reflection finished (returns to app)
    LiveTest --> Success: on foreground, AutomationVerification.hasFired == true
    LiveTest --> LiveTest: not fired yet → keep waiting / re-check
    Success --> Done
    Done --> [*]: completed = true
    Welcome --> Done: Skip (fallback to manual)
    note right of LiveTest
      State persists across the
      interruption; return is the
      activation signal.
    end note
```

### Live-test sequence (the whole loop)

```mermaid
sequenceDiagram
    actor User
    participant OB as Onboarding (LiveTest step)
    participant Home as iOS Home Screen
    participant SC as Shortcuts automation
    participant AM as Attention Mirror
    participant DB as SwiftData

    OB->>User: "Open Instagram from your Home Screen."
    User->>Home: taps Instagram
    SC->>AM: ReflectBeforeOpeningIntent(Instagram) — records fired
    AM->>User: reflection cover: "Why are you opening Instagram?"
    User->>AM: pick reason → Open / Never mind
    AM->>DB: log Attempt (first real data point)
    User->>AM: returns to app
    AM->>OB: scenePhase .active → hasFired(setupTargetId)? ✓
    OB->>User: 🎉 celebrate → land on home/mirror with the data point
```

### Activation funnel (what to instrument later)

```mermaid
flowchart LR
    I[Install] --> D[Saw demo reflection]
    D --> P[Picked an app]
    P --> A[Opened Shortcuts]
    A --> F[First REAL automation fire = ACTIVATED]
    F --> R[Returned & saw data]
    style F fill:#d6f5d6,stroke:#2e7d32
```

## Example Code

> Concrete starting points; reuses existing types. Not exhaustively compile-checked.

**Persisted onboarding state:**

```swift
import SwiftUI

@MainActor @Observable
final class OnboardingState {
    static let shared = OnboardingState()
    private init() {
        completed = UserDefaults.standard.bool(forKey: "onboarding.completed")
    }
    var completed: Bool { didSet { UserDefaults.standard.set(completed, forKey: "onboarding.completed") } }
    var step: Step = .welcome
    var setupTargetId: UUID?           // the app being connected, survives interruptions

    enum Step: Int, CaseIterable { case welcome, demo, pickApp, automation, liveTest, done }
    func advance() { if let next = Step(rawValue: step.rawValue + 1) { step = next } }
}
```

**Present onboarding on first launch (alongside the reflection cover):**

```swift
// In AttentionMirrorApp.body
TargetsListView()
  .task { SeedData.installIfNeeded(AppDatabase.shared.context) }
  .fullScreenCover(item: $router.pending) { p in ReflectionContainer(targetId: p.targetId, startedAt: p.startedAt, surface: p.surface) }
  .fullScreenCover(isPresented: .init(
      get: { !onboarding.completed },
      set: { if $0 == false { onboarding.completed = true } })) {
      OnboardingFlow()
  }
```

**Live-test step — detect the real fire on return:**

```swift
struct LiveTestStep: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var onboarding = OnboardingState.shared
    let target: Target
    var onSuccess: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("Now open \(target.displayName)").font(.system(.title2, design: .rounded).weight(.semibold))
            Text("Tap its icon on your Home Screen. Attention Mirror should pop up and ask why.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            ProgressView().padding(.top)
            Text("Waiting for your first reflection…").font(.footnote).foregroundStyle(.secondary)
        }
        .padding()
        .onChange(of: scenePhase) { _, phase in
            // The reflection cover handles the prompt itself; when we come back
            // to the foreground, check whether the automation actually fired.
            if phase == .active, AutomationVerification.hasFired(targetId: target.id) {
                onSuccess()                                   // 🎉 advance to Done
            }
        }
    }
}
```

**Demo step — instant aha, no setup, no real logging:**

```swift
struct DemoStep: View {
    let demoTarget: Target               // e.g. the seeded Instagram
    var onContinue: () -> Void
    var body: some View {
        VStack(spacing: 20) {
            Text("Here's what happens when you open an app.")
                .font(.system(.title3, design: .rounded))
            // Reuse the real reflection UI in a non-logging demo mode.
            ReflectionView(target: demoTarget, startedAt: .now, surface: "onboardingDemo") {
                onContinue()             // any choice continues onboarding
            }
            .allowsHitTesting(true)
        }
    }
}
```

*(`ReflectionView`/its logger should no-op persistence when `surface ==
"onboardingDemo"` so the demo doesn't pollute the mirror — a one-line guard.)*

**Automation step — copy helper + deep link (expands `SetupAutomationView`):**

```swift
Button {
    UIPasteboard.general.string = target.displayName     // paste into the action's App parameter
} label: { Label("Copy “\(target.displayName)”", systemImage: "doc.on.doc") }

Button {
    if let url = URL(string: "shortcuts://") { openURL(url) }   // land in Shortcuts; steps shown on return
} label: { Label("Open Shortcuts", systemImage: "arrow.up.forward.app") }
```

## Risks And Open Questions

- **Automation-setup drop-off (the core risk).** Even demo-first, some users won't
  finish. **Mitigation:** demo-first motivation, crisp steps + real screenshots/
  short video, copy helper, return detection, and the **"Reflect Now" fallback** so
  skipping isn't a dead end.
- **Live-test depends on device + correct setup.** If the automation is mis-built
  (wrong app parameter, "Ask Before Running" left on), nothing fires.
  **Mitigation:** a troubleshooting sub-step ("didn't pop up? check these"),
  re-open Shortcuts, and the verification only flips on a real fire.
- **Screenshot/asset drift.** Apple changes the Shortcuts UI. **Mitigation:** keep
  step images in one place; prefer concise text + a couple of anchor screenshots;
  note a refresh cadence.
- **Interruption-state correctness.** The user leaves for Shortcuts and for the
  target app; onboarding must resume at the right step. **Mitigation:** persist
  `step` + `setupTargetId`; drive advancement off `scenePhase` + verification.
- **Demo polluting data.** **Mitigation:** `surface: "onboardingDemo"` no-ops
  logging.
- **Over-long onboarding.** Too many welcome screens kill momentum. **Mitigation:**
  ≤2 welcome screens, then straight to the demo; everything else is one task each.
- **Open question — capture-and-skip vs. force activation?** Recommend skippable
  with strong nudges + fallback; never hard-gate the app behind setup.
- **Open question — assets: static screenshots vs. a short screen recording** of
  the Shortcuts steps? A 10–15s muted loop is clearest but heavier; decide per
  effort.
- **Open question — re-entry.** Offer "Set up another app" later and a way to
  replay onboarding from Settings for users who skipped.

## Implementation Checklist

> **Implemented.** `BUILD SUCCEEDED` (iOS Simulator); the onboarding presents on
> first launch and the Welcome step is screenshot-verified. Setup + live-test
> need a physical device. Remaining: real Shortcuts screenshots (asset task).

- [x] Add `OnboardingState` (persisted `completed`, `step`, `setupTargetId`).
- [x] Present `OnboardingFlow` as a first-launch `fullScreenCover` in
      `AttentionMirrorApp`; mark completed on finish/skip; add a "replay" entry in
      the home menu (no Settings screen yet → "Replay intro" in the home toolbar).
- [x] Build **Welcome** (short, non-judgmental; progress indicator).
- [x] Build **Demo** reusing `ReflectionView` with `surface: "onboardingDemo"`;
      no-op persistence + no deep-link for that surface.
- [x] Build **PickApp** (choose from seeded targets; save `setupTargetId`).
- [x] Build **Automation** (expands the `SetupAutomationView` steps): numbered
      steps, **Copy app name** button, `shortcuts://` deep link, explainer note.
      *(Real Shortcuts screenshots + a "didn't work?" disclosure still to add.)*
- [x] Build **LiveTest**: "open it now" copy + `scenePhase`-driven
      `AutomationVerification.hasFired` detection → success.
- [x] Build **Done/celebration**: native celebration; dismisses to home/mirror.
- [x] Add the **"Reflect Now" fallback** path for users who skip the automation
      (reuses the home swipe-action from 0009).
- [x] Skip affordance throughout; progress bar; non-judgmental copy (0002/0005).
- [ ] Capture the **Shortcuts step screenshots** (and optional short loop) as
      assets. *(Pending — manual/device asset task.)*

## Validation Checklist

**Simulator-developable:**
- [x] On first launch, onboarding appears; on a second launch it does not
      (`completed` persists). *(Fresh-install presents Welcome; persisted via
      UserDefaults.)*
- [x] The **demo reflection** renders the real two-zone UI and continues on any
      choice **without** writing an `Attempt` (`isDemo` guard no-ops logging +
      deep-link).
- [x] Picking an app stores `setupTargetId`; the automation step shows that app's
      name and the **Copy** button copies it; **Open Shortcuts** launches Shortcuts.
- [x] Onboarding **resumes at the right step** after backgrounding/returning
      (`step` + `setupTargetId` now persisted).
- [x] Skip exits onboarding and the **"Reflect Now"** fallback works (home
      swipe-action).

**Device (the real activation test — ⏳ pending hardware):**
- [ ] Following the steps creates a working automation; **opening the target app
      launches the reflection** (no banner, "Ask Before Running" off).
- [ ] After answering, returning to the app makes the **live-test step auto-advance
      to the celebration** (fire detected), and the home/mirror shows the **first
      real data point**.
- [ ] A mis-configured automation does **not** falsely report success; the
      troubleshooting path helps recover.

## References

- Prior art: [Opal × Shortcuts](https://www.opal.so/help/5-ways-to-use-opal-with-shortcuts) ·
  [Opal onboarding (Mobbin)](https://mobbin.com/flows/7b6dc8e9-56e3-4db3-a898-cfdddc9b1e8a) ·
  [Opal flows (PageFlows)](https://pageflows.com/ios/products/opal/)
- Onboarding best practices: [nextnative — mobile onboarding 2025](https://nextnative.dev/blog/mobile-onboarding-best-practices) ·
  [VWO — app onboarding guide](https://vwo.com/blog/mobile-app-onboarding-guide/) ·
  [webisoft — best practices](https://webisoft.com/articles/mobile-onboarding-best-practices/)
- Internal: [0001 — Interception (onboarding friction = #1 risk)](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0005 — Visual design](0005_%5B_%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md) ·
  [0009 — MVP build spec (Phase 4)](0009_%5Bx%5D_MVP_BUILD_SPEC.md) ·
  built code: [`SetupAutomationView`](../../AttentionMirror/Targets/SetupAutomationView.swift) ·
  [`AutomationVerification`](../../AttentionMirror/Core/AutomationVerification.swift) ·
  [`ReflectionRouter`](../../AttentionMirror/Reflection/ReflectionRouter.swift)
```
