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
>
> **Superseded in part by [0056](0056_%5B_%5D_CATALOG_ONLY_APP_TRACKING.md) (July
> 2026).** Recommendation 5 — the custom-app helpers (scheme discovery, test-return,
> allow no scheme) — is gone with the form that hosted them, and so is this doc's
> central claim that "the list no longer gates capability." It does gate it again:
> `SchemeRegistry.known` is now the only way to track an app, and an app not on it
> cannot be tracked at all. Recommendation 6's `suggestScheme(forName:)` went with
> the form. What survives untouched: per-app automations, the runtime-generated
> actions, per-app verification and the ✓ working status, and the registry itself as
> metadata — which recommendation 6's **VERIFY SCHEMES ON DEVICE** now makes more
> load-bearing, not less, since a drifted scheme has no user-side workaround left.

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
>
> **Final shape: two first-class actions.** The overloaded single action split into:
> - **"Reflect Before Opening (Per App)"** — keeps the App field (+ conditional summary
>   so an untouched field stays `nil`, not "Ask Each Time"). `nil` now unambiguously
>   means **incomplete setup**: a repair screen (fix steps + Open Shortcuts, with an
>   All Apps cross-sell). No app list there.
> - **"Reflect Before Opening (All Apps)"** — parameterless, for one automation that
>   covers many apps: asks **"Which app did you open?"** first, with a "Skip this step"
>   tip card (per-app instructions + Open Shortcuts) below. Picking records per-app
>   verification so the ✓ chip works in both modes.
>
> Per-app remains the taught/recommended path (setup card teaches it; the All Apps
> screen upsells it every visit). Any-window cooldown guards both no-app paths. (If a
> user *explicitly* selects "Ask Each Time" on the Per App action, iOS still shows its
> own picker — that option can't be removed, only avoided as the default.)

## Where We Landed (implemented state)

One place to see the final shape without reconstructing it from the notes above.
The body below is kept as written for the design rationale; where it describes a
superseded mechanism (runtime-generated actions, a single overloaded action, a
"Finish setup" picker with an app list), the notes above and this list win.

- **Two Shortcuts actions** (`Intents/`): **Reflect Before Opening (Per App)** — App
  field with the ⚠️-titled placeholder, One Sec-style sentence summary, conditional
  `hasNoValue` summary so empty stays `nil`; and **Reflect Before Opening (All Apps)**
  — parameterless. Both background-first with the shared `escalateToForeground()`.
  Deliberately **no `AppShortcutsProvider`** (its suggestion has no editable field).
- **Three pending kinds** (`ReflectionRouter.PendingReflection.Kind`): `.app` → the
  reflection; `.askApp` → `AskAppView` ("Which app did you open?" + "Skip this step
  next time" tip card); `.incompleteSetup` → `SetupIncompleteView` (repair copy +
  Open Shortcuts + All Apps cross-sell). `ShortcutsApp.automationsTab` is the shared
  deep link.
- **Attempts log eagerly** (`ReflectionChatView`): the row is inserted when the
  reflection *shows* (outcome "attempted"), and `resolve()` upgrades it — so
  abandoned reflections still count as reaches and the opening headline increments.
  (Found on device: resolution-only logging kept the headline at "first time".)
- **Setup surface** is one minimal card (`Help/AppSetupView.swift`): a one-line
  per-app instruction, Open Shortcuts (primary) and Set up later. The step-by-step
  `SetupGuide` is gone. `TrackedAppsView` routes tracking into it and shows the
  data-driven Test / ✓ working status; picking in `AskAppView` also records ✓.
- **Nothing is seeded and onboarding is disabled** (internal tool): first launch
  lands on the home empty state; `OnboardingFlow`/`OnboardingState` are kept dormant
  for later re-enable. DEBUG preview args cover the main screens.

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
- **The mechanism (as shipped): one `Reflect Before Opening` action with a settable
  App field.** We *explored* runtime-generating a pre-bound "Reflect before opening
  \<app\>" action per entity (via a parameterized `AppShortcut` +
  `updateAppShortcutParameters()`), but **on device that does not surface as distinct
  actions in the automation picker** — it shows one action that *prompts* for the app
  at run time. So the real design is the plain App Intent action, made per-app by the
  user **setting its App field** in each automation. Two things were required for that
  to actually work: a **`parameterSummary`** (so the optional `App` parameter is a
  *visible*, settable field rather than hidden), and **removing the
  `AppShortcutsProvider`** (its pre-configured suggestion had *no* editable field and
  was the one users mistakenly bound). See the top-of-doc resolution note.
- **This still unifies built-in and custom apps.** The App field's picker is driven by
  `TargetAppEntity.suggestedEntities()` (the tracked apps), so a custom app the user
  typed in is a first-class choice there. The built-in list only pre-fills
  name/icon/scheme; it never gates capability.
- **The app is named in two places, unavoidably.** iOS does **not** pass the
  *triggering* app to the action, so each per-app automation specifies its app twice:
  once in the trigger ("When Instagram is opened") and once on the action (App =
  Instagram). Redundant, but there's no API to read "which app just opened."
- **The URL scheme's only job is the return trip.** It is *not* how we identify the
  app or generate the action (the entity does that) — it's how the **"Open"** button
  sends the user back afterward. Apps with a scheme auto-return; scheme-less apps
  still reflect and just can't auto-return (today's [`canDeepLink`](../../AttentionMirror/Model/Target.swift)
  path). A scheme-derived *Open-URL action* remains the loop-unsafe path and is never
  the trigger.
- **Kill the chooser, keep setup cheap with *just-in-time* onboarding.** Onboard
  **one** app end-to-end; every other app gets a tight, **per-app verified** setup
  card you complete when you decide to track it — with a per-app **"Test" button**
  (no data yet) that flips to **✓ working** on first fire, so progress is visible.
- **Built-in list = a metadata head-start, nothing more.** Ship ~24 high-pull apps
  (social, video, messaging, news, shopping, dating) with verified schemes + SF
  Symbols so common apps are one tap to add with a nice icon and a working return
  scheme. But **every** added app — listed or custom — is a choice in the action's
  App-field picker, so the list no longer gates capability. For custom apps we add a
  **scheme-discovery helper** (suggest `barcelona://` when you type "Threads") and a
  **test-return** button, since finding the scheme is the only real friction left.

## Current State In The Repository

| Piece | File | Role today | Change |
|---|---|---|---|
| Intent | [`ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift) | `target` is **optional**; `nil` → `beginUnknown()` (multi-app) | Keep **optional** + conditional summary; `nil` → **Setup incomplete** screen. All-apps flow moves to its own action |
| Entity | [`TargetAppEntity.swift`](../../AttentionMirror/Intents/TargetAppEntity.swift) | bound app param via `TargetAppQuery` | `suggestedEntities()` returns the **tracked** apps → fills the action's **App-field picker** |
| Action visibility | `ReflectBeforeOpeningIntent.swift` | no `parameterSummary` → App field hidden | **Add `parameterSummary`** ("Reflect before opening \[App]") so the field is settable |
| App Shortcuts | bottom of `ReflectBeforeOpeningIntent.swift` | one generic `AppShortcut` provider | **Remove the provider** — its fieldless suggestion was the trap; the raw action already appears in Add Action |
| Chooser | [`WhichAppView.swift`](../../AttentionMirror/Reflection/WhichAppView.swift) | the screen to delete | **Remove** |
| Router | [`ReflectionRouter.swift`](../../AttentionMirror/Reflection/ReflectionRouter.swift) | `begin(targetId:)` + `beginUnknown()` | Drop `beginUnknown()` |
| Container | [`ReflectionContainer.swift`](../../AttentionMirror/Reflection/ReflectionContainer.swift) | hosts chooser when `targetId == nil` | Drop the `nil` branch |
| Cooldown | [`ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift) | per-app + `…Any()` variants | Keep per-app; keep `shouldReflectAny`/`stampAny` for the no-app picker loop-guard |
| Verify | [`AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift) | per-target + `…Any` variants | Drop `…Any`; per-app is the only mode |
| Setup guide | [`SetupGuide.swift`](../../AttentionMirror/Help/SetupGuide.swift) | `multiApp` flag toggles two scripts | Drop `SetupGuide`/`SetupStepCard` entirely; `AppSetupView` shows a **one-line instruction** naming the action |
| Onboarding | [`OnboardingFlow.swift`](../../AttentionMirror/Onboarding/OnboardingFlow.swift) | pickApp → automation → liveTest (one app) | Mostly intact; it's already per-app |
| Apps list | [`TrackedAppsView.swift`](../../AttentionMirror/Targets/TrackedAppsView.swift) | toggle tracking | Add per-app **setup status + setup entry** (tracking routes into the setup card) |
| Add custom | [`AddTargetView.swift`](../../AttentionMirror/Targets/AddTargetView.swift) | name + scheme + symbol | Add **scheme-discovery suggestions** + **test-return**; optional scheme |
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
- **App Shortcuts *can* be generated at runtime from live data** — a phrase
  parameterized over an `AppEntity` makes "the system create a variation per suggested
  entity," re-synced via `updateAppShortcutParameters()`
  ([createwithswift](https://www.createwithswift.com/performing-your-app-actions-with-siri-through-app-shortcuts-provider/),
  [WWDC23](https://developer.apple.com/videos/play/wwdc2023/10103/)). **But on device
  this did NOT surface those variations as distinct, addable actions in the *automation*
  picker** — it produced one action that prompts for the app at run time. So we
  abandoned it. (It may still generate Siri/Spotlight entries; it just doesn't give the
  per-app *automation actions* we wanted.)
- **A plain App Intent already appears in Shortcuts' *Add Action* by default** — no
  `AppShortcutsProvider` needed. The provider only adds Siri phrases / a pre-configured
  suggestion, and that suggestion has **no editable parameter field**, so it's actively
  harmful here (users bind the fieldless one). ([App Intents overview](https://developer.apple.com/documentation/appintents/app-shortcuts).)
- **An optional `@Parameter` is *hidden* in the action editor unless it's in the
  `parameterSummary`.** Putting `\(\.$target)` in a `Summary(...)` is what makes the
  App field visible and settable in the action.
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
3. **Per-app binding is done on the action, not by generating actions.** Runtime-
   generated per-app actions *don't* surface in the automation picker on device (see
   External Research). The working mechanism is one `Reflect Before Opening` action
   whose **App field the user sets** — made possible by a `parameterSummary` (field
   visible) and by **removing the `AppShortcutsProvider`** (its fieldless suggestion
   was the trap).
4. **This still dissolves the built-in/custom divide.** The App field's picker is fed
   by `suggestedEntities()` (tracked apps), so a custom app the user typed in is a
   first-class choice. The built-in list gates *convenience*, never *capability*.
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

    M1 --> M1a["Tried: parameterized shortcut per entity.<br/>❌ On device, no distinct action —<br/>prompts for the app at run time."]
    M2 --> M2a["SHIPPED: add action, set its App field.<br/>parameterSummary makes the field visible;<br/>remove the provider's fieldless twin."]
    M3 --> M3a["Paste a link into Open URL.<br/>Easiest setup…"]
    M3a --> M3b["💥 Foregrounds us unconditionally →<br/>0013 loop returns. Reject."]

    style M1a fill:#f8d7da,stroke:#c62828
    style M2a fill:#d6f5d6,stroke:#2e7d32
    style M3b fill:#f8d7da,stroke:#c62828
```

| Mechanism | Setup taps | In-moment taps | Loop-safe? | Coverage | Verdict |
|---|---|---|---|---|---|
| M1 · Runtime-generated per-app action | trigger + add action | 0 | ✅ | every added app | **Rejected — doesn't surface as a distinct action on device; prompts at run time** |
| **M2 · Action + set App field** | trigger + add action + set app | 0 | ✅ (App Intent, background-first) | unlimited | **SHIPPED** (needs `parameterSummary` + no provider) |
| M3 · Unique Open-URL link | trigger + add Open URL + paste | 0 | ❌ **foregrounds unconditionally** | unlimited | **Reject** — reintroduces the loop |

The honest headline for the owner: **the "unique link" instinct is right about
*identity* (each app needs its own action) but wrong about *transport* (a URL).** We
hoped the "link" could be a *runtime-generated* per-app action (M1); on device that
doesn't produce a distinct automation action, so the shipped answer is **M2** — the
one `Reflect Before Opening` App Intent action with its **App field set** per
automation (background-first, loop-safe).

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
point of 0013's design and the reason the App Intent (M2) wins over Open-URL (M3).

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

**Go per-app. Delete the chooser. Each app's identity lives on the action: the one
`Reflect Before Opening` App Intent, whose **App field the user sets** per automation
(runtime-generated per-app actions were tried and don't surface on device). Make that
field usable with a `parameterSummary`, and **remove the `AppShortcutsProvider`** so
there's no fieldless twin. Onboard one app, set up the rest just-in-time with per-app
status. The URL scheme powers the return trip only; keep the Open-URL deep link solely
as a documented website/Safari seam, cooldown-guarded.**

### Target end-to-end flow

```mermaid
flowchart LR
    subgraph Setup["One-time, per app (~30s)"]
        T1["Add app in our app (list or custom)"] --> T2["Create Target (tracked)"]
        T2 --> T3["Shortcuts: New Automation → When X is opened"]
        T3 --> T4["Add Action → 'Reflect Before Opening'<br/>→ tap App field → choose X"]
        T4 --> T5["Verify: open X once → ✓ working"]
    end
    subgraph Runtime["Every open, forever"]
        R1["Open X"] --> R2["Intent fires (background)<br/>target = X (from the App field)"]
        R2 --> R3{"cooldown?"}
        R3 -->|fresh| R4["Foreground → 'Why X?' (no chooser)"]
        R3 -->|recent| R5["Silent no-op (loop broken)"]
        R4 --> R6["Open → deep-link back to X"]
    end
    T5 -.-> R1
```

### Concrete steps

1. **Remove the multi-app layer.** Delete `WhichAppView`, `recordAnyFired`/
   `hasAnyFired`, and `SetupGuide.multiApp`. Keep the intent's `target` **optional**
   with a conditional summary (so an untouched field stays `nil`, not "Ask Each Time").
   *(Final shape: `nil` shows `SetupIncompleteView`; the pick-an-app flow became the
   separate All Apps action's `AskAppView` — see Where We Landed.)* Both no-app paths
   are guarded by the any-window cooldown so the deep-link-back re-fire doesn't loop.
2. **Keep setup minimal.** No step-by-step guide — `AppSetupView` shows a single line
   ("add an automation for X in Shortcuts, run the **Reflect Before Opening (Per App)**
   action, select X on it"), plus Open Shortcuts (primary) and Set up later.
3. **Make the action's App field settable, and don't publish a fieldless twin.** Add
   a `parameterSummary` (`Summary("Reflect before opening \(\.$target)")`) so the
   optional App parameter shows as an editable field; have
   `TargetAppQuery.suggestedEntities()` return the **tracked** targets to fill that
   field's picker; and **omit the `AppShortcutsProvider`** — the raw App Intent already
   appears in Add Action, and the provider's suggestion has no editable field.
   *(Runtime-generated per-app actions were tried here and abandoned — they prompt at
   run time instead of surfacing as distinct automation actions.)*
4. **Per-app status in `TrackedAppsView`.** A **"Test" button** while the app has no
   attempts, **✓ working** once `AutomationVerification.hasFired(targetId:)` is true,
   with a row tap into its setup card. This is the just-in-time surface (B1).
5. **Custom-app helpers in `AddTargetView`.** (a) **Scheme discovery** — suggest a
   scheme from a name lookup as the user types ("Threads" → `barcelona://`); (b)
   **test-return** — a button that `openURL`s the scheme so the user can confirm their
   app launches (we can't silently validate — `canOpenURL` needs the scheme
   pre-declared in `LSApplicationQueriesSchemes`, capped at 50); (c) allow **no
   scheme** — the reflection still works, only auto-return is skipped.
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
    C --> C2["Now a choice in the action's<br/>App-field picker ✅"]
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

- **Custom apps are first-class** — they aren't second-class. Adding one makes it a
  choice in the action's App-field picker (via `suggestedEntities`), same as a built-in.
  The only thing the built-in list buys is pre-filled name/icon/scheme.
- **Triggering is never blocked** — the iOS trigger picker lists every installed app;
  our list is convenience, not gating.
- **Scheme discovery is the only real friction.** Mitigate with: (a) a name→scheme
  suggestion as they type, (b) a **test-return** button (`openURL` + user confirms),
  (c) accepting **no scheme** — reflection still works, only auto-return is lost
  (already the `canDeepLink == false` path). `canOpenURL` can't silently validate
  arbitrary schemes (needs `LSApplicationQueriesSchemes`, capped at 50), hence the
  open-and-confirm test.

### Onboarding & add-app-later flow

> **Currently disabled (internal tool).** The onboarding flow is not presented for now —
> a fresh launch lands directly on the home "No apps yet" empty state (Add an app →
> `TrackedAppsView` → `AppSetupView`). `OnboardingFlow`/`OnboardingState` are kept in the
> tree so it's easy to re-enable. The design below is retained for that.

Adding an app inserts its `Target` (which makes it a choice in the action's App-field
picker via `suggestedEntities`) and "add an app" now implies "set up its automation" —
a step neither flow does today.

```mermaid
stateDiagram-v2
    [*] --> Added
    Added --> Working: first fire / any data (hasFired)
    Added --> Added: no data yet → show "Test" button
    Working --> Added: untrack (soft; row + history kept)
    note right of Added
        Insert Target → app is a choice in the
        action's App-field picker. Same guided
        setup card for every app.
    end note
```

**Nothing is set up from the get-go — every app runs the identical flow.** No seeded
targets, no default tracked apps. Onboarding's "connect your first app" is *literally*
the same add-app path a user takes for their tenth app: **pick from the known list (or
add custom) → we insert the `Target` → guided setup card → Test.** One code path, one
mental model, no special-casing the first app.

```mermaid
flowchart LR
    subgraph One["The one add-app flow (onboarding == add-later)"]
        P["Pick from known list / add custom"] --> G["Insert Target (tracked)"]
        G --> S["AppSetupView: one-line instruction<br/>+ Open Shortcuts"]
        S --> T["Test → open app → ✓ working"]
    end
```

- **`SeedData` seeds no targets.** Keep the reasons seed; drop `starterTargets`
  entirely. First launch → empty apps list → onboarding drives the first add through
  the shared flow. "Tracked" therefore always means "the user chose it."
- **Extract a reusable `AppSetupView(target:)`** = a one-line instruction + "Open
  Shortcuts" + the Test/verify affordance. `OnboardingFlow` (its automation+liveTest
  steps) and the add-later flow both embed it — one surface, no drift.
- **`PickAppStep` shows the known-apps list** (from `SchemeRegistry`) + "add custom",
  not a query of existing targets (there are none). Selecting inserts the `Target`, so
  the app is a choice in the action's App-field picker.
- **The setup card names the action + App-field step in one line.** `AppSetupView`:
  "add an automation for X, run **Reflect Before Opening**, set its App to X." That
  binding is the whole point (there's no pre-named action, and iOS doesn't pass the
  trigger app).
- **Tracking must lead into setup, not just flip a checkmark.** Today
  `TrackedAppsView.toggle()` inserts a `Target` and stops — in this model that's a
  tracked app with **no automation**, invisible breakage. Route into `AppSetupView`
  after tracking.
- **Status = data-driven, with a "Test" button as the empty state.** Instead of a
  passive "⚠ not verified" label (ambiguous — we can detect *firing*, not *automation
  existence*), a per-app row with **no attempts yet shows a "Test" button**; once any
  data exists it reads **✓ working** (and shows its stats). Test just runs the same
  live-verify: "open the app now, we'll confirm it fires." Actionable, not a warning.
- **`DoneStep` sets expectations:** "Add more apps anytime — each takes ~30 seconds to
  connect." The honest trade for killing the in-the-moment chooser.

## Example Code

> Illustrative; not compile-checked.

**The shipped mechanism — one action with a settable App field, no provider:**

```swift
struct ReflectBeforeOpeningIntent: AppIntent, ForegroundContinuableIntent {
    static var title: LocalizedStringResource = "Reflect Before Opening"

    @Parameter(title: "App")
    var target: TargetAppEntity?

    // WITHOUT this, the optional App parameter is HIDDEN in the Shortcuts action
    // editor — the user has nowhere to set the app, so it prompts at run time.
    // The summary surfaces it as a settable field: "Reflect before opening [App]".
    static var parameterSummary: some ParameterSummary {
        Summary("Reflect before opening \(\.$target)")
    }
    // perform(): guard let target else { foreground SetupIncompleteView }; else reflect.
    // (The pick-an-app flow lives on the separate All Apps action → AskAppView.)
}

// suggestedEntities fills the App-field PICKER (not generation) with tracked apps.
struct TargetAppQuery: EntityQuery {
    @MainActor func suggestedEntities() async throws -> [TargetAppEntity] {
        TargetStore.shared.tracked().map { TargetAppEntity(id: $0.id, displayName: $0.displayName) }
    }
}

// NO AppShortcutsProvider. An App Intent already appears in Shortcuts' "Add Action"
// by default; a provider would add a SECOND, pre-configured suggestion with no
// editable field — the one users mistakenly bind. Omit it entirely.
```

> **Device findings that forced this shape:** (1) a parameterized phrase
> (`\(\.$target)`) does **not** produce distinct per-app actions in the automation
> picker — it prompts at run time; (2) an optional `@Parameter` is hidden without a
> `parameterSummary`; (3) the `AppShortcutsProvider` suggestion has no editable field.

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

- **RESOLVED (device) — runtime-generated per-app actions don't work.** They don't
  appear as distinct actions in the automation picker; they prompt at run time. Shipped
  M2 instead (set the App field), so the phrase-budget / `updateAppShortcutParameters`
  sync concerns are moot — there's nothing to generate or keep in sync.
- **The App field must be *visible* and there must be no fieldless twin.** Two easy-to-
  miss requirements: a `parameterSummary` (else the optional param is hidden), and *no*
  `AppShortcutsProvider` (else its suggestion — with no field — is the one users bind).
  Both are load-bearing; regressing either brings back the run-time "which app?" popup.
- **Setup names the app twice** (trigger + action's App field) because iOS doesn't pass
  the triggering app to the action. Unavoidable; make the App-field step unmissable in
  the guide.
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
- [x] Remove multi-app layer: `WhichAppView`, `recordAnyFired`/`hasAnyFired`,
      `SetupGuide.multiApp`, `beginUnknown`. (`ReflectCooldown`'s `…Any()` kept — reused
      for the no-app picker's loop guard.)
- [x] Keep the intent's `target` **optional** + conditional summary; `nil` → foreground
      **`SetupIncompleteView`** (repair copy + Open Shortcuts + All Apps cross-sell),
      guarded by the any-window cooldown. The pick-an-app flow became the **All Apps
      action's `AskAppView`** (picker + "Skip this step next time" tip card).
- [x] Add a **`parameterSummary`** so the action's App field is a visible, settable
      field; point `suggestedEntities()` at the **tracked** targets to fill its picker.
- [x] **Remove the `AppShortcutsProvider`** (and the `updateAppShortcutParameters`
      refresh calls) — the raw App Intent appears in Add Action; the provider's
      suggestion had no editable field. *(Superseded the parameterized-shortcut plan.)*
- [x] Drop the step-by-step `SetupGuide`; `AppSetupView` shows a **one-line
      instruction** naming the action + the set-App step, with copy-name + open-Shortcuts.
- [x] **`SeedData` seeds no targets** (keep reasons); drop `starterTargets`. Empty
      apps list on first launch → onboarding adds the first app via the shared flow.
- [x] Extract a reusable **`AppSetupView(target:)`** (one-line instruction +
      open-Shortcuts + Test/verify); onboarding *and* the add-later flow embed the same view.
- [x] `OnboardingFlow`: `PickAppStep` shows the **known-apps list + add-custom** (no
      target query); selecting inserts a `Target`; the setup card teaches the App-field
      step; `DoneStep` sets the "~30s per app" expectation.
- [x] `TrackedAppsView`: tracking an app **routes into `AppSetupView`** (not just a
      checkmark); per-app **status is data-driven** — a **"Test" button** when the app
      has no attempts, **✓ working** once it does.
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
- [x] Choosing **Open** deep-links back and **does not loop** (verified on device).
- [x] After adding an app, the **"Reflect Before Opening"** action (via Add Action)
      shows an **App field** whose picker offers that app.
- [x] Untracking an app removes it from the App-field picker; re-tracking restores it.
- [x] A **custom** app set up this way behaves identically in the moment to a built-in;
      with a scheme it auto-returns, without one it degrades cleanly (`canDeepLink`).
- [x] The scheme-discovery suggestion and test-return button work in `AddTargetView`.
- [x] **First launch has zero tracked apps** (nothing seeded); onboarding adds the
      first app through the same flow as any later app.
- [x] Tracking an app **routes into the setup card** (not just a checkmark); an app
      with no attempts shows a **"Test" button**, which flips to **✓ working** after
      its first fire.
- [x] ~~Onboarding lets the user pick a **real app** (full known list + custom), and
      the action's App-field picker offers it.~~ N/A — onboarding is disabled for the
      internal tool (see Where We Landed); the picker code is dormant. Re-validate if
      onboarding is re-enabled.
- [x] Per-app **status** in the apps list flips to "✓ working" on first fire.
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
