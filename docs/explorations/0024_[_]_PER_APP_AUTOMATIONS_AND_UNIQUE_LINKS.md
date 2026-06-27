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
- **Best case (VERIFY ON DEVICE): pre-bound per-app App Shortcuts.** If we model
  built-in apps as an `AppEnum` and emit one parameterized App Shortcut per value,
  iOS surfaces ready-made actions like **"Reflect before opening Instagram"** with
  the app *already baked in*. Per-app setup becomes: pick the trigger app → add that
  one action → done. **No parameter step.** Caveat: Apple caps App Shortcuts at **10**
  per app, so this covers a curated top-10, with the generic action behind it.
- **Worst case still ships:** the proven path is today's generic **"Reflect Before
  Opening"** action with its **App** parameter set to the same app as the trigger.
  One extra tap at setup, zero taps in the moment.
- **Kill the chooser, keep setup cheap with *just-in-time* onboarding.** Onboard
  **one** app end-to-end; every other app gets a tight, **per-app verified** setup
  card you complete when you decide to track it — with a live "✓ working / ⚠ not set
  up" status in the apps list so progress is visible.
- **Built-in list:** ship ~24 high-pull apps grouped by category (social, video,
  messaging, news, shopping, dating) with verified schemes + SF Symbols. **Apps not
  in the list still work** — the iOS trigger picker lists *every* installed app, so
  triggering is universal; our list only pre-fills name/icon/scheme and (for the
  top-10) the pre-bound action. Scheme-less custom apps reflect fine; they just
  can't auto-return (already handled via [`Target.canDeepLink`](../../AttentionMirror/Model/Target.swift)).

## Current State In The Repository

| Piece | File | Role today | Change |
|---|---|---|---|
| Intent | [`ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift) | `target` is **optional**; `nil` → `beginUnknown()` (multi-app) | Keep optional for safety, but `nil` becomes a "not set up" hint, not a chooser |
| Entity | [`TargetAppEntity.swift`](../../AttentionMirror/Intents/TargetAppEntity.swift) | bound app param via `TargetAppQuery` | Unchanged; optionally add an `AppEnum` for pre-bound shortcuts |
| App Shortcuts | bottom of `ReflectBeforeOpeningIntent.swift` | one generic `AppShortcut` | Add per-app parameterized shortcuts (top-10) |
| Chooser | [`WhichAppView.swift`](../../AttentionMirror/Reflection/WhichAppView.swift) | the screen to delete | **Remove** |
| Router | [`ReflectionRouter.swift`](../../AttentionMirror/Reflection/ReflectionRouter.swift) | `begin(targetId:)` + `beginUnknown()` | Drop `beginUnknown()` |
| Container | [`ReflectionContainer.swift`](../../AttentionMirror/Reflection/ReflectionContainer.swift) | hosts chooser when `targetId == nil` | Drop the `nil` branch |
| Cooldown | [`ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift) | per-app + `…Any()` variants | Drop `shouldReflectAny`/`stampAny` |
| Verify | [`AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift) | per-target + `…Any` variants | Drop `…Any`; per-app is the only mode |
| Setup guide | [`SetupGuide.swift`](../../AttentionMirror/Help/SetupGuide.swift) | `multiApp` flag toggles two scripts | Remove `multiApp`; per-app only, refreshed steps |
| Onboarding | [`OnboardingFlow.swift`](../../AttentionMirror/Onboarding/OnboardingFlow.swift) | pickApp → automation → liveTest (one app) | Mostly intact; it's already per-app |
| Apps list | [`TrackedAppsView.swift`](../../AttentionMirror/Targets/TrackedAppsView.swift) | toggle tracking | Add per-app **setup status + setup entry** |
| Registry | [`SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift) | 20 known apps | Expand + categorize; mark top-10 |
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
- **Parameterized App Shortcuts can pre-bake values — within limits.** An `AppEnum`
  parameter lets you emit one preconfigured shortcut **per value** (add multiple
  single-phrase `AppShortcut`s rather than one multi-phrase shortcut). But values
  must be a **fixed, well-known set** (no open-ended String), and Apple caps it at
  **10 App Shortcuts per app** ([WWDC22 — Implement App Shortcuts](https://developer.apple.com/videos/play/wwdc2022/10170/),
  [Apple Developer Forums — parameterized phrases](https://developer.apple.com/forums/thread/713178)).
  → A pre-bound action per app works for a curated **top-10**; everything else uses
  the generic action.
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
3. **Pre-bound per-app App Shortcuts are the ideal setup**, capped at a top-10 by
   Apple. Generic-action-with-param is the universal fallback.
4. **The real cost of per-app is N automations.** Mitigate with just-in-time setup,
   per-app verified status, and a polished 30-second card — not by reviving the
   chooser.
5. **Triggering is already universal.** iOS lists every installed app in the trigger
   picker; our built-in list is about *pre-fill + deep-link-back + pre-bound action*,
   not about *what can be tracked*.
6. **Scheme-less apps already degrade gracefully** (`canDeepLink`), so "apps not in
   our list" is a solved problem for reflection; only auto-return needs a scheme.

## Options And Tradeoffs

### A. The per-app "which app do we know it's you?" mechanism

```mermaid
flowchart TD
    Q{"How does a per-app automation tell us the app?"}
    Q --> M1["M1 · Pre-bound App Shortcut<br/>(AppEnum, top-10)"]
    Q --> M2["M2 · Generic action + App param<br/>(today's per-app path)"]
    Q --> M3["M3 · Open URL: unique deep link<br/>(attentionmirror://…target=)"]

    M1 --> M1a["Add one ready-made action.<br/>App baked in. Zero param step."]
    M2 --> M2a["Add action, set App = trigger app.<br/>One extra tap at setup."]
    M3 --> M3a["Paste a link into Open URL.<br/>Easiest setup…"]
    M3a --> M3b["💥 Foregrounds us unconditionally →<br/>0013 loop returns. Reject as primary."]

    style M1a fill:#d6f5d6,stroke:#2e7d32
    style M2a fill:#d6f5d6,stroke:#2e7d32
    style M3b fill:#f8d7da,stroke:#c62828
```

| Mechanism | Setup taps | In-moment taps | Loop-safe? | Coverage | Verdict |
|---|---|---|---|---|---|
| **M1 · Pre-bound App Shortcut** | trigger + add action | 0 | ✅ (App Intent, background-first) | top-10 (Apple cap) | **Best — VERIFY ON DEVICE** |
| **M2 · Generic action + App param** | trigger + add action + set app | 0 | ✅ | unlimited | **Universal fallback** |
| M3 · Unique Open-URL link | trigger + add Open URL + paste | 0 | ❌ **foregrounds unconditionally** | unlimited | **Reject** as primary; doc-only fallback w/ cooldown |

The honest headline for the owner: **the "unique link" instinct is right about
*identity* (each app needs its own trigger) but wrong about *transport* (a URL).**
Use a per-app **pre-bound action** as the "link." M1 where Apple lets us (top-10),
M2 everywhere else.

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

**Go per-app. Delete the chooser. Make each app's identity a *pre-bound action*, not
a URL. Use M1 (pre-bound App Shortcut) for a curated top-10 and M2 (generic action +
App param) for everything else. Onboard one app, set up the rest just-in-time with
per-app verified status. Keep the Open-URL deep link only as a documented power-user
fallback, and add a cooldown guard to it.**

### Target end-to-end flow

```mermaid
flowchart LR
    subgraph Setup["One-time, per app (~30s)"]
        T1["Pick app in app list / onboarding"] --> T2{"In top-10?"}
        T2 -->|yes| T3["Add pre-bound action<br/>'Reflect before opening X'"]
        T2 -->|no| T4["Add 'Reflect Before Opening'<br/>set App = X"]
        T3 --> T5["Verify: open X once → ✓ working"]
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
3. **Add per-app App Shortcuts (M1).** Introduce a `BuiltInApp` `AppEnum` for the
   top-10 and emit one parameterized `AppShortcut` each ("Reflect before opening
   \(app)"). **VERIFY ON DEVICE** that each surfaces as a distinct, pre-bound action
   in the Automation action picker. If it doesn't, fall back to M2 silently — no UX
   change for the user, the setup card just keeps the "set App = X" step.
4. **Per-app status in `TrackedAppsView`.** For each tracked app show ✓ working /
   ⚠ not set up (from `AutomationVerification.hasFired(targetId:)`), with a row tap
   into its setup card. This is the just-in-time surface (B1).
5. **Expand + categorize `SchemeRegistry`** (below), flagging the top-10 that get
   pre-bound shortcuts; **VERIFY schemes ON DEVICE**.
6. **Harden the deep-link route.** Add a `ReflectCooldown` check to `DeepLinkRouter`
   and a comment that it is a website/Safari-extension seam (0002), **not** the
   automation transport (because Open-URL foregrounds).
7. **Onboarding copy** stays one-app; `LiveTestStep` already verifies per-target —
   drop its `hasAnyFired()` fallback.

### Built-in apps (recommend shipping)

Curate for *attention pull*, grouped so the picker scans fast. **★ = top-10 pre-bound
(M1)**; the rest use M2. Verify every scheme on device (Apple doesn't publish these;
they drift — see `SchemeRegistry` comments).

| Category | Apps |
|---|---|
| Social / feed | ★Instagram, ★TikTok, ★X (twitter://), ★Reddit, Facebook (fb://), Threads (barcelona://), Snapchat, Pinterest, LinkedIn, Tumblr, BeReal |
| Video | ★YouTube, Netflix (nflx://), Twitch, Disney+, Hulu |
| Messaging | ★WhatsApp, Messenger (fb-messenger://), Telegram, Discord, Messages (sms://), Slack |
| News / read | Apple News, Substack, Medium |
| Shopping | ★Amazon, eBay, Temu, Shein |
| Dating | ★Tinder, Hinge, Bumble |
| Games / misc | Roblox, Candy Crush, Spotify, Chrome/Safari (browsing) |

Existing 20 in `SchemeRegistry` are a solid base; add Amazon, Tinder/Hinge/Bumble,
BeReal, Temu/Shein, Disney+/Hulu, Apple News/Substack to cover the modern
attention-pull set. Top-10 chosen by likely usage × loop-iness.

### Apps not in our list

```mermaid
flowchart TD
    A["User wants app not in list"] --> B["Trigger: iOS picker lists ALL installed apps ✅"]
    B --> C["Identity: add custom Target (name + optional scheme + symbol)"]
    C --> D{"Knows URL scheme?"}
    D -->|yes| E["Full: reflect + deep-link back"]
    D -->|no| F["Reflect only; 'Open' dismisses,<br/>user re-taps app (canDeepLink=false)"]
    F --> G["Optional: crowd-sourced scheme list<br/>+ 'help me find my scheme' tips"]
```

- **Triggering is never blocked** — the iOS trigger picker is the source of truth for
  *what can fire*; our list only pre-fills metadata.
- **`AddTargetView` already** captures name + scheme + symbol; custom apps use the
  **M2** generic action (they can't be in the `AppEnum`).
- **Scheme discovery is the only real friction.** Mitigate with: (a) a short
  "how to find your app's link" tip, (b) optionally a bundled/remote
  community scheme list keyed by app name, (c) accepting **no scheme** — reflection
  still works; only auto-return is lost (already the `canDeepLink == false` path).

## Example Code

> Illustrative; not compile-checked.

**Per-app pre-bound App Shortcuts (M1), with the generic action as fallback:**

```swift
// A fixed, well-known set — required for parameterized App Shortcuts (AppEnum).
enum BuiltInApp: String, AppEnum {
    case instagram, tiktok, youtube, x, reddit, whatsapp, amazon, tinder, netflix, snapchat
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "App"
    static var caseDisplayRepresentations: [BuiltInApp: DisplayRepresentation] = [
        .instagram: "Instagram", .tiktok: "TikTok", .youtube: "YouTube", .x: "X",
        .reddit: "Reddit", .whatsapp: "WhatsApp", .amazon: "Amazon",
        .tinder: "Tinder", .netflix: "Netflix", .snapchat: "Snapchat",
    ]
}

struct AttentionMirrorShortcuts: AppShortcutsProvider {
    // Apple caps this at 10 App Shortcuts — one pre-bound action per top app,
    // each carrying its app so the automation needs no parameter step.
    static var appShortcuts: [AppShortcut] {
        for app in BuiltInApp.allCases {   // @AppShortcutsBuilder
            AppShortcut(
                intent: ReflectBeforeOpeningIntent(builtIn: app),
                phrases: ["Reflect before opening \(app.rawValue) with \(.applicationName)"],
                shortTitle: "Reflect before opening",
                systemImageName: "sparkles"
            )
        }
    }
}
```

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

- **VERIFY ON DEVICE — do parameterized App Shortcuts appear as distinct pre-bound
  *actions* in the Automation action picker (M1)?** If not, M1 silently degrades to
  M2; ship M2-ready copy so nothing breaks.
- **Apple's 10-App-Shortcut cap** bounds M1 to a top-10. Mitigation: pick the 10
  loopiest apps; everyone else gets M2. `log`/document the cut so it isn't mistaken
  for "unsupported."
- **N-automations friction is the headline regression vs 0013.** Mitigation: B1
  just-in-time + per-app status + 30-second card. Open question: do we keep *any*
  multi-app escape hatch for power users, or fully delete it? (Recommend delete — the
  owner asked to remove the screen, and dead paths rot.)
- **Open-URL temptation.** Users (or our own docs) might wire an Open-URL automation
  because it's "easier." Mitigation: don't teach it; add the cooldown guard so even
  if someone does, it's less catastrophic; keep the App Intent as the only taught path.
- **Scheme drift / scheme discovery for custom apps.** Mitigation: accept no-scheme,
  crowd-source/refresh schemes, periodic re-verification (already noted in registry).
- **Migration.** Existing users may have one multi-app automation. On update,
  detect "fired with no target" history and prompt: "We now set up apps
  individually — here's how." Don't silently break them.
- **iMessage / Messages and browsers** have weak or no open schemes (`sms://`);
  deep-link-back is best-effort there. Acceptable (`canDeepLink` handles it).

## Implementation Checklist

- [ ] **VERIFY ON DEVICE:** parameterized per-app App Shortcuts surface as pre-bound
      actions in the Automation action picker (decides M1 vs M2).
- [ ] **VERIFY ON DEVICE:** per-app "Is Opened" + Reflect action fires with the
      correct `target`, and deep-link-back does **not** loop (cooldown holds).
- [ ] Remove multi-app layer: `WhichAppView`, `beginUnknown()`, container `nil`
      branch, `shouldReflectAny`/`stampAny`, `recordAnyFired`/`hasAnyFired`,
      `SetupGuide.multiApp`.
- [ ] Treat intent `target == nil` as a graceful "not linked yet" message (no chooser).
- [ ] Add `BuiltInApp` `AppEnum` + per-app `AppShortcut`s (M1) for the top-10;
      keep the generic action for M2.
- [ ] Rewrite `SetupGuide` to per-app M1-first steps, M2 alternative, with
      copy-name + open-Shortcuts buttons.
- [ ] `TrackedAppsView`: per-app setup **status** (✓/⚠) + tap-to-set-up (B1).
- [ ] Expand & categorize `SchemeRegistry`; flag the top-10; verify schemes.
- [ ] Add cooldown guard + clarifying comment to `DeepLinkRouter`.
- [ ] Onboarding: drop `LiveTestStep`'s `hasAnyFired()` fallback (per-target only).
- [ ] Migration prompt for users with an existing multi-app automation.

## Validation Checklist

- [ ] Opening any set-up app launches its reflection **with the right app name and
      no "which app?" tap**.
- [ ] Choosing **Open** deep-links back and **does not loop** (verified on device).
- [ ] A top-10 app sets up via a **single pre-bound action** (M1) — no param step —
      *or* M2 gracefully if the device check fails.
- [ ] A non-top-10 app sets up via the generic action + App param (M2) and works
      identically in the moment.
- [ ] An app **not in our list** can be triggered (iOS picker) and reflected on;
      with a scheme it auto-returns, without one it degrades cleanly.
- [ ] Per-app **status** in the apps list flips to "✓ working" on first fire.
- [ ] No references remain to the removed multi-app symbols (build clean).

## References

- Apple — [Setting triggers in Shortcuts](https://support.apple.com/guide/shortcuts/setting-triggers-apde31e9638b/ios) ·
  [App Shortcuts](https://developer.apple.com/documentation/appintents/app-shortcuts) ·
  [WWDC22 — Implement App Shortcuts with App Intents](https://developer.apple.com/videos/play/wwdc2022/10170/)
- Apple Developer Forums — [App Shortcuts with parameterized phrases](https://developer.apple.com/forums/thread/713178)
- HomeKitUK — [Trigger when an app is opened or closed](https://homekituk.framer.website/articles/trigger-when-an-app-is-opened-or-closed)
- Internal: [0001 — Interception & shield limits](0001_%5Bx%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0013 — Multi-app automation (the path this reverses)](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md) ·
  [0014 — Setup help & troubleshooting](0014_%5B_%5D_SETUP_HELP_AND_TROUBLESHOOTING.md) ·
  [0016 — Configurable tracked apps](0016_%5B_%5D_CONFIGURABLE_TRACKED_APPS_AND_STATISTICS.md)
- Built code: [`ReflectBeforeOpeningIntent`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift) ·
  [`WhichAppView`](../../AttentionMirror/Reflection/WhichAppView.swift) ·
  [`SchemeRegistry`](../../AttentionMirror/Core/SchemeRegistry.swift) ·
  [`TrackedAppsView`](../../AttentionMirror/Targets/TrackedAppsView.swift)
