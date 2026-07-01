# Per-App Automations & Unique Links Per App

> **Status:** Exploration. Reverses the direction of [0013](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md):
> instead of **one** multi-app automation plus an in-the-moment "which app?" chooser,
> move to **one automation per app**, delete the chooser screen, and give each app
> its own unique trigger so we always know which app fired — automatically.
>
> One load-bearing claim is tagged **VERIFY ON DEVICE** (Shortcuts automations don't
> run in the Simulator). It's the only thing that decides between the two
> "automatic which-app" mechanisms; both fallbacks are designed so the feature ships
> either way.

> **On-device resolution (post-implementation).** M1-as-imagined isn't available: a
> parameterized phrase does **not** create distinct "Reflect before opening Instagram"
> actions. The shipped path is **M2** — add the **Reflect Before Opening** action and
> **set its App field** — and getting there took two device-only fixes:
> 1. **`parameterSummary`** — without it the optional `App` parameter is *hidden* in
>    the action editor, so there was nowhere to set the app and it prompted at run
>    time. The summary surfaces "Reflect before opening [App]" as a settable field.
> 2. **Removed the `AppShortcutsProvider`** — it added a *second*, pre-configured
>    suggestion of the action with **no editable field**; users bound that one and got
>    a "which app?" popup. App Intents appear in Shortcuts' *Add Action* by default, so
>    the provider was pure downside. Now there's exactly one action, always settable.
>
> Confirmed on device: a per-app "Is Opened" automation with the action's App set to
> the app fires the reflection correctly. Setup step that matters: **Add Action →
> search "Reflect Before Opening" → set its App**. `suggestedEntities()` (tracked apps)
> fills that field's picker. Everything else in the recommendation stands.

## Problem Statement

Today's interception is a **single multi-app automation** (0013). One Shortcuts
automation is wired to *all* the user's apps; when any of them opens, our
[`ReflectBeforeOpeningIntent`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift)
fires with **no idea which app** it was — so the user has to tap through
[`WhichAppView`](../../AttentionMirror/Reflection/WhichAppView.swift) ("Which app are
you opening?") every single time before they can reflect.

The owner wants to flip this:

1. **One automation per app**, not one automation for many.
2. **Delete the "which app?" screen** — each automation already knows its app, so
   the prompt opens straight into "why are you opening **Instagram**?".
3. **Unique links per app** — each app needs its own distinct trigger/identifier so
   the firing automation tells us exactly which app it is.
4. Make **setting up an app as frictionless as possible**, despite Apple not letting
   us create or share automations.
5. Decide **which apps ship with built-in support**, and **how apps outside that
   list** still work.

The tension to resolve up front: per-app is **better in the moment** (no chooser
tap, personalized prompt, reliable deep-link back) but **more work up front** (N
automations instead of 1). The whole design below is about keeping the in-the-moment
win while crushing the up-front cost.

## Executive Summary

- **Per-app is the right model for *quality*, and the codebase already supports it.**
  The intent's `target` parameter (a [`TargetAppEntity`](../../AttentionMirror/Intents/TargetAppEntity.swift))
  is the per-app mechanism today; the multi-app path was bolted on *around* it in
  0013. We're removing the bolt-on, not building something new.
- **"Unique links" has a sharp edge: a literal URL deep link
  (`attentionmirror://reflect?target=…`) regresses the loop fix.** The Shortcuts
  *Open URL* action **foregrounds us unconditionally** — exactly the
  `openAppWhenRun = true` failure 0013 fought. On the deep-link-back re-fire it would
  yank the user out of their app and (with auto-return) ping-pong. **The App
  Intent's bound `target` runs in the *background* and only foregrounds when it
  decides to reflect — that is what breaks the loop.** So "unique link per app"
  should mean *a per-app pre-bound action*, **not** a per-app URL.
- **The mechanism: one *runtime-generated* action per app the user adds.** App
  Intents generates a **pre-bound App Shortcut per *entity*** returned by an
  `EntityQuery`, refreshed whenever we call `updateAppShortcutParameters()`. We
  already have that entity — [`TargetAppEntity`](../../AttentionMirror/Intents/TargetAppEntity.swift),
  backed by the user's store. So the flow is: **user adds an app → we refresh → iOS
  surfaces a ready-made action "Reflect before opening \<app\>" with the app baked
  in → the user adds that action to their automation.** No fixed `AppEnum`, no
  10-app cap, no compile-time list of blessed apps — **only the apps the user
  actually wants** get an action, generated on demand.
- **This unifies built-in and custom apps under one loop-safe path.** A custom app
  the user types in gets the *same* pre-bound action as Instagram, because both are
  just `TargetAppEntity` rows. The built-in list stops being "which apps get good
  treatment" and becomes only "which apps we pre-fill name/icon/scheme for."
- **The generic action is the automatic fallback.** Any App Intent is already
  addable as a plain action in Shortcuts (with an **App** field to set), even with no
  generated shortcut — so if the device check on generated actions disappoints, users
  degrade to "add *Reflect Before Opening*, set App = X." One extra tap, same
  in-the-moment behavior.
- **The URL scheme's only job is the return trip.** It is *not* how we identify the
  app or generate the action (the entity does that) — it's how the **"Open"** button
  sends the user back afterward. Apps with a scheme auto-return; scheme-less apps
  still reflect and just can't auto-return (today's [`canDeepLink`](../../AttentionMirror/Model/Target.swift)
  path). A scheme-derived *Open-URL action* remains the loop-unsafe path and is never
  the trigger.
- **Kill the chooser, keep setup cheap with *just-in-time* onboarding.** Onboard
  **one** app end-to-end; every other app gets a tight, **per-app verified** setup
  card you complete when you decide to track it — with a live "✓ working / ⚠ not set
  up" status in the apps list so progress is visible.
- **Built-in list = a metadata head-start, nothing more.** Ship ~24 high-pull apps
  (social, video, messaging, news, shopping, dating) with verified schemes + SF
  Symbols so common apps are one tap to add with a nice icon and a working return
  scheme. But **every** added app — listed or custom — gets a generated action, so
  the list no longer gates capability. For custom apps we add a **scheme-discovery
  helper** (suggest `barcelona://` when you type "Threads") and a **test-return**
  button, since finding the scheme is the only real friction left.

## Current State In The Repository

| Piece | File | Role today | Change |
|---|---|---|---|
| Intent | [`ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift) | `target` is **optional**; `nil` → `beginUnknown()` (multi-app) | Keep optional for safety, but `nil` becomes a "not set up" hint, not a chooser |
| Entity | [`TargetAppEntity.swift`](../../AttentionMirror/Intents/TargetAppEntity.swift) | bound app param via `TargetAppQuery` | `suggestedEntities()` returns the **tracked** apps → drives runtime shortcut generation |
| App Shortcuts | bottom of `ReflectBeforeOpeningIntent.swift` | one generic `AppShortcut` | **One parameterized** `AppShortcut` over `TargetAppEntity` + `updateAppShortcutParameters()` on every tracked-set change |
| Chooser | [`WhichAppView.swift`](../../AttentionMirror/Reflection/WhichAppView.swift) | the screen to delete | **Remove** |
| Router | [`ReflectionRouter.swift`](../../AttentionMirror/Reflection/ReflectionRouter.swift) | `begin(targetId:)` + `beginUnknown()` | Drop `beginUnknown()` |
| Container | [`ReflectionContainer.swift`](../../AttentionMirror/Reflection/ReflectionContainer.swift) | hosts chooser when `targetId == nil` | Drop the `nil` branch |
| Cooldown | [`ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift) | per-app + `…Any()` variants | Drop `shouldReflectAny`/`stampAny` |
| Verify | [`AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift) | per-target + `…Any` variants | Drop `…Any`; per-app is the only mode |
| Setup guide | [`SetupGuide.swift`](../../AttentionMirror/Help/SetupGuide.swift) | `multiApp` flag toggles two scripts | Remove `multiApp`; per-app only, refreshed steps |
| Onboarding | [`OnboardingFlow.swift`](../../AttentionMirror/Onboarding/OnboardingFlow.swift) | pickApp → automation → liveTest (one app) | Mostly intact; it's already per-app |
| Apps list | [`TrackedAppsView.swift`](../../AttentionMirror/Targets/TrackedAppsView.swift) | toggle tracking | Add per-app **setup status + setup entry**; call `updateAppShortcutParameters()` on add/track/untrack |
| Add custom | [`AddTargetView.swift`](../../AttentionMirror/Targets/AddTargetView.swift) | name + scheme + symbol | Add **scheme-discovery suggestions** + **test-return**; refresh shortcuts on save |
| Registry | [`SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift) | 20 known apps | Expand + categorize (metadata pre-fill only); back a name→scheme suggestion lookup |
| Deep link | [`DeepLinkRouter.swift`](../../AttentionMirror/App/DeepLinkRouter.swift) | `attentionmirror://reflect?target=` route | **Add a cooldown guard** if we keep it; document it is *not* the automation path |

Crucially, the per-app primitives already exist and are battle-tested:
`ReflectCooldown.shouldReflect(id:)` / `.stamp(id:)`,
`AutomationVerification.recordFired(targetId:)` / `.hasFired(targetId:)`, and the
intent's background-first escalation. This is a **subtraction** of the multi-app
layer plus a **setup-UX investment** — not a rebuild.

## External Research

- **App-opened automations are real and per-app-selectable.** The *App* trigger
  with **Is Opened** + **Run Immediately** (Ask Before Running OFF) fires silently;
  you can pick a single app or several ([Apple — setting triggers](https://support.apple.com/guide/shortcuts/setting-triggers-apde31e9638b/ios),
  [HomeKitUK — trigger when an app is opened/closed](https://homekituk.framer.website/articles/trigger-when-an-app-is-opened-or-closed)).
- **App Intent parameters pass straight into `perform()`.** A per-app automation
  that sets the action's **App** parameter hands us the app deterministically — no
  guessing ([App Intents overview](https://developer.apple.com/documentation/appintents/app-shortcuts)).
- **App Shortcuts can be generated at *runtime* from live app data — not just a
  fixed `AppEnum`.** When a shortcut's phrase is parameterized over an **`AppEntity`**,
  "the system creates a variation of our App Shortcut for each of the suggested
  entities provided in our `EntityQuery`," and you re-sync by calling
  **`updateAppShortcutParameters()`** every time that list changes
  ([createwithswift — App Shortcuts Provider](https://www.createwithswift.com/performing-your-app-actions-with-siri-through-app-shortcuts-provider/),
  [WWDC23 — Explore enhancements to App Intents](https://developer.apple.com/videos/play/wwdc2023/10103/)).
  → We parameterize over `TargetAppEntity` (already store-backed) and generate one
  action **per app the user adds**, listed or custom — no fixed list, no 10-app cap on
  *which apps qualify*. (Static `AppEnum` shortcuts remain the fixed-set alternative;
  the ~10-shortcut / ~1000-phrase budgets still bound *total generated variations* —
  a VERIFY item for very heavy users, not a per-app gate.)
- **Does the App-opened trigger expose *which* app to the actions (Shortcut Input)?**
  Still the decisive unknown from 0013 — **VERIFY ON DEVICE**. For *per-app*
  automations it barely matters (the trigger app is the only app), but if it's
  exposed it's a third way to auto-fill the app.
- **No app can create or share an automation.** Apple allows sharing *shortcuts*,
  not *automations*; our action is already a single step. So the one-time per-app
  setup is unavoidable — the lever is making each one a ~30-second guided task
  ([0014](0014_%5B_%5D_SETUP_HELP_AND_TROUBLESHOOTING.md), `OneTapSetupNote`).
- **Family Controls remains the only zero-Shortcuts multi-app path** but trades away
  the rich reflection (fixed 2-button shield, can't host our UI) — roadmap, not a
  drop-in (0001/0013).

## Key Findings

1. **Per-app is a subtraction.** The intent already keys on a bound `target`; we are
   removing the multi-app chooser, not adding machinery.
2. **"Unique link" must mean a pre-bound *action*, not a *URL*.** Open-URL deep
   links foreground us unconditionally and reintroduce the 0013 loop. The bound App
   Intent (background-first) is the only loop-safe per-app mechanism.
3. **Actions are generated at runtime, per app the user adds** — not from a fixed
   `AppEnum`. One parameterized `AppShortcut` over `TargetAppEntity` +
   `updateAppShortcutParameters()` means the set of pre-bound actions is exactly the
   user's tracked apps, listed *and* custom. The generic action (any App Intent is
   addable in Shortcuts) is the automatic fallback.
4. **This dissolves the built-in/custom divide.** Built-in apps are just rows with
   pre-filled metadata; a custom app the user types in gets the identical generated
   action. The list gates *convenience*, never *capability*.
5. **The real cost of per-app is N automations.** Mitigate with just-in-time setup,
   per-app verified status, and a polished 30-second card — not by reviving the
   chooser.
6. **Triggering is already universal.** iOS lists every installed app in the trigger
   picker; our list is about *pre-fill + return scheme*, not about *what can be tracked*.
7. **The scheme is for the return trip only.** Identification comes from the entity;
   scheme-less apps reflect fine and just skip auto-return (`canDeepLink`). Finding
   the scheme is the sole remaining friction → scheme-discovery + test-return helpers.

## Options And Tradeoffs

### A. The per-app "which app do we know it's you?" mechanism

```mermaid
flowchart TD
    Q{"How does a per-app automation tell us the app?"}
    Q --> M1["M1 · Runtime-generated per-app action<br/>(parameterized over TargetAppEntity)"]
    Q --> M2["M2 · Generic action + App param<br/>(any App Intent, set the field)"]
    Q --> M3["M3 · Open URL: unique deep link<br/>(attentionmirror://…target=)"]

    M1 --> M1a["Add app in our app → updateAppShortcutParameters()<br/>→ 'Reflect before opening X' appears, baked in.<br/>Zero param step. Any app, no cap."]
    M2 --> M2a["Add action, set App = trigger app.<br/>One extra tap. Always available fallback."]
    M3 --> M3a["Paste a link into Open URL.<br/>Easiest setup…"]
    M3a --> M3b["💥 Foregrounds us unconditionally →<br/>0013 loop returns. Reject as primary."]

    style M1a fill:#d6f5d6,stroke:#2e7d32
    style M2a fill:#e2f0d9,stroke:#2e7d32
    style M3b fill:#f8d7da,stroke:#c62828
```

| Mechanism | Setup taps | In-moment taps | Loop-safe? | Coverage | Verdict |
|---|---|---|---|---|---|
| **M1 · Runtime-generated per-app action** | trigger + add action | 0 | ✅ (App Intent, background-first) | **every added app** (listed + custom) | **Primary — VERIFY ON DEVICE** |
| **M2 · Generic action + App param** | trigger + add action + set app | 0 | ✅ | unlimited | **Automatic fallback** |
| M3 · Unique Open-URL link | trigger + add Open URL + paste | 0 | ❌ **foregrounds unconditionally** | unlimited | **Reject** as primary; doc-only fallback w/ cooldown |

The honest headline for the owner: **the "unique link" instinct is right about
*identity* (each app needs its own action) but wrong about *transport* (a URL).**
The "link" is a **runtime-generated per-app action** — one parameterized shortcut
that iOS expands into "Reflect before opening \<app\>" for each app the user adds.
M2 is the same App Intent with the field set by hand, always available if the
generated actions don't surface in the automation picker.

#### Why M3 (Open URL) is a trap — the loop, concretely

```mermaid
sequenceDiagram
    actor U as User
    participant IG as Instagram
    participant SC as "When IG opens" automation
    participant AM as Attention Mirror

    U->>IG: tap icon
    SC->>AM: Open URL attentionmirror://…  (FOREGROUNDS AM)
    AM->>U: reflect → "Open"
    AM->>IG: openURL("instagram://")
    IG->>SC: re-fires "When IG opens"
    SC->>AM: Open URL …  (FOREGROUNDS AM AGAIN ❌)
    Note over AM,IG: cooldown stops the *reflection*, not the *foregrounding*.<br/>With auto-return → infinite ping-pong.
```

With the **App Intent** instead, the re-fire runs in the **background**, hits the
cooldown, and returns silently — the user stays in Instagram. That is the whole
point of 0013's design and the reason M1/M2 win.

### B. Onboarding shape — paying for N automations

| Option | Description | Trade |
|---|---|---|
| **B1 · One-app onboarding + just-in-time** ✅ | Onboard a single app fully (as today); add each further app's automation when you start tracking it | Fast first run; cost spread over time, only for apps you want |
| B2 · Batch wizard | "Set up all N now" carousel after picking apps | Front-loads all friction; high drop-off risk (the 0013 worry) |
| B3 · Keep a hidden multi-app "quick" mode | Per-app default, multi-app as an advanced escape hatch | Contradicts "delete the screen"; keeps dead code paths |

**Recommend B1.** It matches the existing `OnboardingFlow` (pickApp → automation →
liveTest already operates on one app) and the just-in-time hook is natural:
tracking an app in `TrackedAppsView` is exactly when you'd set up its automation.

## Recommendation

**Go per-app. Delete the chooser. Make each app's identity a *runtime-generated
action*, not a URL: one parameterized `AppShortcut` over `TargetAppEntity`, refreshed
via `updateAppShortcutParameters()` whenever the user adds/tracks an app — so only the
apps the user wants get an action, listed or custom. Keep the generic action + App
param as the automatic fallback. Onboard one app, set up the rest just-in-time with
per-app verified status. The URL scheme powers the return trip only; keep the Open-URL
deep link solely as a documented website/Safari seam, cooldown-guarded.**

### Target end-to-end flow

```mermaid
flowchart LR
    subgraph Setup["One-time, per app (~30s)"]
        T1["Add app in our app (list or custom)"] --> T2["We call updateAppShortcutParameters()<br/>→ 'Reflect before opening X' now exists"]
        T2 --> T3{"Generated action in<br/>automation picker? (VERIFY)"}
        T3 -->|yes| T3a["Add that action — app baked in"]
        T3 -->|no| T4["Add 'Reflect Before Opening', set App = X"]
        T3a --> T5["Verify: open X once → ✓ working"]
        T4 --> T5
    end
    subgraph Runtime["Every open, forever"]
        R1["Open X"] --> R2["Intent fires (background)<br/>target = X, known"]
        R2 --> R3{"cooldown?"}
        R3 -->|fresh| R4["Foreground → 'Why X?' (no chooser)"]
        R3 -->|recent| R5["Silent no-op (loop broken)"]
        R4 --> R6["Open → deep-link back to X"]
    end
    T5 -.-> R1
```

### Concrete steps

1. **Remove the multi-app layer.** Delete `WhichAppView`, `beginUnknown()`,
   `ReflectionContainer`'s `targetId == nil` branch, `shouldReflectAny`/`stampAny`,
   `recordAnyFired`/`hasAnyFired`, and `SetupGuide.multiApp`. Keep the intent's
   `target` optional but treat `nil` as a graceful "this automation isn't linked to
   an app yet — re-check setup" message, not a chooser.
2. **Refresh the per-app setup script** in `SetupGuide` to the M1 path (preferred)
   with the M2 path as the labeled alternative, with copy-app-name + open-Shortcuts
   buttons (already in `AutomationStep`).
3. **Generate per-app actions at runtime.** Make the single `AppShortcut`
   parameterized over `TargetAppEntity` ("Reflect before opening \(app)"), have
   `TargetAppQuery.suggestedEntities()` return the **tracked** targets, and call
   `AttentionMirrorShortcuts.updateAppShortcutParameters()` whenever the tracked set
   changes (add custom, toggle tracking, delete). **VERIFY ON DEVICE** that each
   generated variation surfaces as an addable action in the Automation action picker;
   if it only shows as one action with an app picker, that *is* M2 with a nicer
   picker — still fine, the setup card just keeps the "set App = X" step.
4. **Per-app status in `TrackedAppsView`.** For each tracked app show ✓ working /
   ⚠ not set up (from `AutomationVerification.hasFired(targetId:)`), with a row tap
   into its setup card. This is the just-in-time surface (B1).
5. **Custom-app helpers in `AddTargetView`.** (a) **Scheme discovery** — suggest a
   scheme from a name lookup as the user types ("Threads" → `barcelona://`); (b)
   **test-return** — a button that `openURL`s the scheme so the user can confirm their
   app launches (we can't silently validate — `canOpenURL` needs the scheme
   pre-declared in `LSApplicationQueriesSchemes`, capped at 50); (c) allow **no
   scheme** — the generated action still works, only auto-return is skipped.
6. **Expand + categorize `SchemeRegistry`** (below) as metadata-only pre-fill, and
   back a `suggestScheme(forName:)` lookup for (5a); **VERIFY schemes ON DEVICE**.
7. **Harden the deep-link route.** Add a `ReflectCooldown` check to `DeepLinkRouter`
   and a comment that it is a website/Safari-extension seam (0002), **not** the
   automation transport (because Open-URL foregrounds).
8. **Onboarding copy** stays one-app; `LiveTestStep` already verifies per-target —
   drop its `hasAnyFired()` fallback.

### Built-in apps (recommend shipping)

Curate for *attention pull*, grouped so the picker scans fast. This is **metadata
pre-fill only** — every one of these (and any custom app) gets the same generated
per-app action; the list just makes common apps one tap to add with a right icon and
a working return scheme. Verify every scheme on device (Apple doesn't publish these;
they drift — see `SchemeRegistry` comments).

| Category | Apps |
|---|---|
| Social / feed | Instagram, TikTok, X (twitter://), Reddit, Facebook (fb://), Threads (barcelona://), Snapchat, Pinterest, LinkedIn, Tumblr, BeReal |
| Video | YouTube, Netflix (nflx://), Twitch, Disney+, Hulu |
| Messaging | WhatsApp, Messenger (fb-messenger://), Telegram, Discord, Messages (sms://), Slack |
| News / read | Apple News, Substack, Medium |
| Shopping | Amazon, eBay, Temu, Shein |
| Dating | Tinder, Hinge, Bumble |
| Games / misc | Roblox, Candy Crush, Spotify, Chrome/Safari (browsing) |

Existing 20 in `SchemeRegistry` are a solid base; add Amazon, Tinder/Hinge/Bumble,
BeReal, Temu/Shein, Disney+/Hulu, Apple News/Substack to cover the modern
attention-pull set.

### Apps not in our list

Because actions are generated from `TargetAppEntity` rows, a custom app is a
**first-class citizen** — adding it generates "Reflect before opening \<app\>" just
like a built-in. The scheme only affects the return trip.

```mermaid
flowchart TD
    A["User wants app not in list"] --> C["Add custom Target (name + symbol,<br/>scheme optional)"]
    C --> C2["updateAppShortcutParameters()<br/>→ generates its per-app action ✅"]
    C2 --> D{"Has a URL scheme?"}
    D -->|yes| E["Full: reflect + auto-return"]
    D -->|no| F["Reflect only; 'Open' dismisses,<br/>user re-taps app (canDeepLink=false)"]
    subgraph Help["Ease the scheme (the only friction)"]
        H1["Suggest scheme from name lookup"]
        H2["Test-return button (openURL + confirm)"]
        H3["'How to find your app's link' tip"]
    end
    C -.-> Help
```

- **Custom apps get a generated action too** — they aren't second-class. The only
  thing the built-in list buys is pre-filled name/icon/scheme.
- **Triggering is never blocked** — the iOS trigger picker lists every installed app;
  our list is convenience, not gating.
- **Scheme discovery is the only real friction.** Mitigate with: (a) a name→scheme
  suggestion as they type, (b) a **test-return** button (`openURL` + user confirms),
  (c) accepting **no scheme** — reflection still works, only auto-return is lost
  (already the `canDeepLink == false` path). `canOpenURL` can't silently validate
  arbitrary schemes (needs `LSApplicationQueriesSchemes`, capped at 50), hence the
  open-and-confirm test.

### Onboarding & add-app-later flow

The runtime-generation model changes *when* things must happen: an app's action
only exists **after** its `Target` is inserted **and** `updateAppShortcutParameters()`
runs. Both flows have to respect that ordering, and "add an app" now implies "set up
its automation" — a step neither flow does today.

```mermaid
stateDiagram-v2
    [*] --> Added
    Added --> Working: first fire / any data (hasFired)
    Added --> Added: no data yet → show "Test" button
    Working --> Added: untrack (soft; action removed, history kept)
    note right of Added
        Insert Target + refreshAppShortcuts() →
        "Reflect before opening X" exists in Shortcuts.
        Same guided setup card for every app.
    end note
    note right of Tracked
        Action "Reflect before opening X" now
        exists in Shortcuts. Guided setup card
        + verify is offered right here.
    end note
```

**Nothing is set up from the get-go — every app runs the identical flow.** No seeded
targets, no default tracked apps. Onboarding's "connect your first app" is *literally*
the same add-app path a user takes for their tenth app: **pick from the known list (or
add custom) → we insert the `Target` + `refreshAppShortcuts()` → guided setup card →
Test.** One code path, one mental model, no special-casing the first app.

```mermaid
flowchart LR
    subgraph One["The one add-app flow (onboarding == add-later)"]
        P["Pick from known list / add custom"] --> G["Insert Target +<br/>refreshAppShortcuts()"]
        G --> S["AppSetupView: guided steps<br/>+ Open Shortcuts"]
        S --> T["Test → open app → ✓ working"]
    end
```

- **`SeedData` seeds no targets.** Keep the reasons seed; drop `starterTargets`
  entirely. First launch → empty apps list → onboarding drives the first add through
  the shared flow. "Tracked" therefore always means "the user chose it and it has a
  generated action."
- **Extract a reusable `AppSetupView(target:)`** = `SetupGuide` steps + "Open
  Shortcuts" + the Test/verify affordance. `OnboardingFlow` (its automation+liveTest
  steps) and the add-later flow both embed it — one surface, no drift.
- **`PickAppStep` shows the known-apps list** (from `SchemeRegistry`) + "add custom",
  not a query of existing targets (there are none). Selecting inserts the `Target` and
  refreshes shortcuts, so the generated action exists before the setup card teaches it.
- **Generate before teaching.** `AutomationStep` copy shifts from "set the action's
  App to X" (M2) to "add the action **already named for X**" (M1) — which only appears
  once generated. Keep an M2 line ("or add *Reflect Before Opening* and set the app")
  in case indexing lags. Match the *actual* generated label once verified on device.
- **Tracking must lead into setup, not just flip a checkmark.** Today
  `TrackedAppsView.toggle()` inserts a `Target` and stops — in this model that's a
  tracked app with **no automation**, invisible breakage. Route into `AppSetupView`
  after tracking and refresh shortcuts.
- **Status = data-driven, with a "Test" button as the empty state.** Instead of a
  passive "⚠ not verified" label (ambiguous — we can detect *firing*, not *automation
  existence*), a per-app row with **no attempts yet shows a "Test" button**; once any
  data exists it reads **✓ working** (and shows its stats). Test just runs the same
  live-verify: "open the app now, we'll confirm it fires." Actionable, not a warning.
- **`DoneStep` sets expectations:** "Add more apps anytime — each takes ~30 seconds to
  connect." The honest trade for killing the in-the-moment chooser.

## Example Code

> Illustrative; not compile-checked.

**Runtime-generated per-app actions (M1) — one parameterized shortcut, expanded per
tracked app the user adds:**

```swift
// suggestedEntities drives which per-app actions iOS generates — return exactly
// the apps the user tracks, so the generated set == the user's chosen apps.
struct TargetAppQuery: EntityQuery {
    @MainActor func suggestedEntities() async throws -> [TargetAppEntity] {
        TargetStore.shared.tracked()   // only what the user wants
            .map { TargetAppEntity(id: $0.id, displayName: $0.displayName) }
    }
    // entities(for:) unchanged
}

struct AttentionMirrorShortcuts: AppShortcutsProvider {
    // ONE parameterized shortcut. iOS generates a variation per suggested entity:
    // "Reflect before opening Instagram", "…Letterboxd", etc. No AppEnum, no top-10.
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ReflectBeforeOpeningIntent(),
            phrases: ["Reflect before opening \(\.$target) with \(.applicationName)"],
            shortTitle: "Reflect before opening",
            systemImageName: "sparkles"
        )
    }
}

// Call this whenever the tracked set changes so the generated actions stay in sync:
@MainActor func refreshAppShortcuts() {
    AttentionMirrorShortcuts.updateAppShortcutParameters()
}
// → on add-custom (AddTargetView.save), track/untrack (TrackedAppsView.toggle),
//   and delete. (SeedData seeds no targets, so nothing to refresh there.)
```

> **VERIFY ON DEVICE:** whether each generated variation is individually addable in
> the *Automation action picker* (ideal), or shows as one action with an app picker
> (that's M2 with a nicer picker — still fine). Also confirm the generated-variation
> count isn't clamped by the ~10-App-Shortcut / ~1000-phrase budgets for a heavy user.

**Loop-safe deep-link guard (if we keep the URL route at all):**

```swift
enum DeepLinkRouter {
    @MainActor static func handle(_ url: URL) {
        guard /* parse target as today */ let targetId = parsed(url),
              ReflectCooldown.shouldReflect(targetId)   // ← was missing; prevents re-fire churn
        else { return }
        ReflectCooldown.stamp(targetId)
        ReflectionRouter.shared.begin(targetId: targetId, surface: "deepLink")
    }
}
// NOTE: this route still FOREGROUNDS on entry — fine for the website/Safari seam,
// unsuitable as the automation transport. Automations use the App Intent.
```

## Risks And Open Questions

- **VERIFY ON DEVICE — do runtime-generated variations appear as distinct actions in
  the Automation action picker (M1)?** If they only show as one action with an app
  picker, that's M2 with a nicer picker — still fine. Ship M2-ready copy so nothing
  breaks either way.
- **Phrase-budget clamp for very heavy users.** The generation is per-entity but the
  ~10-shortcut / ~1000-phrase budgets bound *total* variations. With one parameterized
  shortcut and a couple phrases, that's ~hundreds of apps of headroom — but confirm the
  ceiling and, if hit, cap generation to the most-recently-tracked N (the rest use M2)
  and `log`/surface the cut so it isn't mistaken for "unsupported."
- **Keep `updateAppShortcutParameters()` calls in sync** with the tracked set (add,
  toggle, delete). A missed call = a stale or missing generated action.
  Mitigation: one `refreshAppShortcuts()` helper called from every mutation site.
- **N-automations friction is the headline regression vs 0013.** Mitigation: B1
  just-in-time + per-app status + 30-second card. Open question: do we keep *any*
  multi-app escape hatch for power users, or fully delete it? (Recommend delete — the
  owner asked to remove the screen, and dead paths rot.)
- **Open-URL temptation.** Users (or our own docs) might wire an Open-URL automation
  because it's "easier." Mitigation: don't teach it; add the cooldown guard so even
  if someone does, it's less catastrophic; keep the App Intent as the only taught path.
- **Scheme drift / scheme discovery for custom apps.** Mitigation: accept no-scheme,
  crowd-source/refresh schemes, periodic re-verification (already noted in registry).
- **No migration needed — assume a fresh install for everyone.** The multi-app path
  and its data can be deleted outright; no compatibility shims, no "fired with no
  target" history to reconcile. This is why the removals below are hard deletions.
- **iMessage / Messages and browsers** have weak or no open schemes (`sms://`);
  deep-link-back is best-effort there. Acceptable (`canDeepLink` handles it).

## Implementation Checklist

- [x] **VERIFIED ON DEVICE (negative):** parameterized variations do **not** surface
      as distinct actions in the Automation picker — they prompt for the app at run
      time. Shipped path is **M2** (set the action's App field); phrase reverted to
      generic.
- [x] **VERIFIED ON DEVICE:** a per-app "Is Opened" automation with the action's App
      field set fires the reflection with the correct app. (Tap-Open → return-without-
      loop: worth one more eyeball, but the mechanism/cooldown is unchanged.)
- [x] Remove multi-app layer: `WhichAppView`, `beginUnknown()`, container `nil`
      branch, `shouldReflectAny`/`stampAny`, `recordAnyFired`/`hasAnyFired`,
      `SetupGuide.multiApp`.
- [x] Treat intent `target == nil` as a graceful "not linked yet" message (no chooser).
- [x] Make the single `AppShortcut` **parameterized over `TargetAppEntity`**; point
      `suggestedEntities()` at the **tracked** targets.
- [x] Add a `refreshAppShortcuts()` helper (`updateAppShortcutParameters()`) and call
      it from every tracked-set mutation: add-custom, track/untrack, delete.
- [x] Rewrite `SetupGuide` to per-app M1-first steps, M2 alternative, with
      copy-name + open-Shortcuts buttons.
- [x] **`SeedData` seeds no targets** (keep reasons); drop `starterTargets`. Empty
      apps list on first launch → onboarding adds the first app via the shared flow.
- [x] Extract a reusable **`AppSetupView(target:)`** (`SetupGuide` + open-Shortcuts +
      Test/verify); onboarding *and* the add-later flow embed the same view.
- [x] `OnboardingFlow`: `PickAppStep` shows the **known-apps list + add-custom** (no
      target query); selecting inserts a `Target` + `refreshAppShortcuts()`;
      `AutomationStep` copy → M1-first; `DoneStep` sets the "~30s per app" expectation.
- [x] `TrackedAppsView`: tracking an app **routes into `AppSetupView`** (not just a
      checkmark) and refreshes shortcuts; per-app **status is data-driven** — a
      **"Test" button** when the app has no attempts, **✓ working** once it does.
- [x] `AddTargetView`: scheme-discovery suggestion + **test-return** button + allow
      no-scheme; refresh shortcuts on save then route into `AppSetupView`.
- [x] Expand & categorize `SchemeRegistry` (metadata only); add `suggestScheme(forName:)`;
      verify schemes on device.
- [x] Add cooldown guard + clarifying comment to `DeepLinkRouter`.
- [x] Onboarding: drop `LiveTestStep`'s `hasAnyFired()` fallback (per-target only).
- [x] (No migration — fresh install assumed; delete multi-app code/data outright.)

## Validation Checklist

- [x] Opening any set-up app launches its reflection **with the right app name and
      no "which app?" tap**.
- [ ] Choosing **Open** deep-links back and **does not loop** (verified on device).
- [ ] Adding an app (listed **or** custom) makes a **"Reflect before opening \<app\>"**
      action appear in Shortcuts — no param step — *or* M2 gracefully if the device
      check fails.
- [ ] Untracking an app removes its generated action; re-tracking restores it.
- [ ] A **custom** app set up this way behaves identically in the moment to a built-in;
      with a scheme it auto-returns, without one it degrades cleanly (`canDeepLink`).
- [ ] The scheme-discovery suggestion and test-return button work in `AddTargetView`.
- [x] **First launch has zero tracked apps** (nothing seeded); onboarding adds the
      first app through the same flow as any later app.
- [ ] Tracking an app **routes into the setup card** (not just a checkmark); an app
      with no attempts shows a **"Test" button**, which flips to **✓ working** after
      its first fire.
- [ ] Onboarding lets the user pick a **real app** (full known list + custom), and its
      generated action is present in Shortcuts by the automation step.
- [ ] Per-app **status** in the apps list flips to "✓ working" on first fire.
- [x] No references remain to the removed multi-app symbols (build clean).

## References

- Apple — [Setting triggers in Shortcuts](https://support.apple.com/guide/shortcuts/setting-triggers-apde31e9638b/ios) ·
  [App Shortcuts](https://developer.apple.com/documentation/appintents/app-shortcuts) ·
  [WWDC22 — Implement App Shortcuts](https://developer.apple.com/videos/play/wwdc2022/10170/) ·
  [WWDC23 — Explore enhancements to App Intents](https://developer.apple.com/videos/play/wwdc2023/10103/)
- [createwithswift — App Shortcuts Provider (runtime generation via `updateAppShortcutParameters`)](https://www.createwithswift.com/performing-your-app-actions-with-siri-through-app-shortcuts-provider/)
- Apple Developer Forums — [App Shortcuts with parameterized phrases](https://developer.apple.com/forums/thread/713178)
- HomeKitUK — [Trigger when an app is opened or closed](https://homekituk.framer.website/articles/trigger-when-an-app-is-opened-or-closed) ·
  community app URL-scheme lists ([gist](https://gist.github.com/roachhd/c5d9c9dee45c73568daff94b343f5170))
- Internal: [0001 — Interception & shield limits](0001_%5Bx%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0013 — Multi-app automation (the path this reverses)](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md) ·
  [0014 — Setup help & troubleshooting](0014_%5B_%5D_SETUP_HELP_AND_TROUBLESHOOTING.md) ·
  [0016 — Configurable tracked apps](0016_%5B_%5D_CONFIGURABLE_TRACKED_APPS_AND_STATISTICS.md)
- Built code: [`ReflectBeforeOpeningIntent`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift) ·
  [`WhichAppView`](../../AttentionMirror/Reflection/WhichAppView.swift) ·
  [`SchemeRegistry`](../../AttentionMirror/Core/SchemeRegistry.swift) ·
  [`TrackedAppsView`](../../AttentionMirror/Targets/TrackedAppsView.swift)
