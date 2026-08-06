# App-Open Interception Architectures — A Complete Investigation

> Status: exploration. Investigates **every** viable iOS mechanism for the
> core mechanic — *intercept the moment a distracting app is opened and host a
> "reflect before opening" experience* — and rules each in or out with a
> definitive verdict. Companion to
> [0024](0024_[_]_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md) (the current
> Shortcuts path) and [0013](0013_[_]_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md).

## Problem Statement

The whole product hinges on one moment: the user reaches for Instagram, and
*before* the feed loads, Attention Mirror asks "why are you opening this?" The
recurring frustration — the "wild goose chase" — is the sense that we keep
half-adopting a transport, hitting a wall, and pivoting to the next without ever
settling the question of **what is actually possible on iOS**.

This document ends that. It enumerates every mechanism that could plausibly
detect or intercept an app open, investigates each to a verdict (with Apple docs
and shipping-app evidence), and lands on a clear recommendation plus migration
implications from today's code.

The single most important fact to internalize up front:

> **iOS has no public API for a third-party app to (a) create a Shortcuts
> automation, (b) read the foreground app, or (c) be notified when another app
> launches.** This is Apple's deliberate sandbox/privacy design, not a gap we
> can engineer around. Every "detect the open" path therefore reduces to exactly
> two OS-sanctioned seams: **Shortcuts automations** (user wires the trigger) and
> the **Screen Time / Family Controls shield** (OS intercepts on our behalf).
> Everything else is a dead end, and this doc proves why.

## Executive Summary

There are **two** production-viable architectures, and only two:

1. **Shortcuts "App Is Opened" automation → App Intent** (what we ship today,
   0024's "M2"). The user manually wires one automation per app. In exchange we
   get to foreground the *entire* app and host the full, rich reflection
   (chat, reasons, journaling). No special entitlement. **Setup friction is the
   price; it cannot be automated away — Apple provides no API to create the
   automation for the user.**

2. **Screen Time / Family Controls shield** (Opal / Jomo / Clearspace / one sec's
   "Screen Time mode"). The user picks apps *inside our app* once (via Apple's
   opaque picker); the OS then shows **our custom shield on every open, instantly,
   with zero per-app setup**. In exchange, the reflection is confined to the
   **constrained shield UI** (title, subtitle, icon, two buttons, colors — *no*
   arbitrary SwiftUI, no text input) and the shield **cannot directly open our
   main app**. Requires the **Family Controls distribution entitlement** (a
   manual request to Apple, ~days-to-weeks, gated).

Everything else — VPN/DNS content filters, Accessibility, MDM, Focus filters,
notifications, `BGTaskScheduler` polling, private APIs — is **ruled out** for
this mechanic, each for a concrete and cited reason (mostly: they cannot detect a
*specific app* opening, or they don't exist on iOS, or they get rejected).

**Recommendation:** Keep Shortcuts/M2 as the shipping baseline (it is the *only*
path that hosts our full reflection UI, and it is already built). In parallel,
**start the Family Controls distribution-entitlement request now** (it gates
everything and has weeks of lead time) and **prototype a shield-based reflection**
to answer the one open question that decides the future: *is a constrained shield
"reflect" moment good enough, or do we lose the soul of the product outside the
full app?* Decide the long-term transport on that prototype, not on speculation.

## Current State In The Repository

The Shortcuts/App-Intent path is fully built and is the reference we migrate
*from*:

- [`AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift)
  — the intent. Background-first (`supportedModes = [.background, .foreground(.dynamic)]`
  on iOS 26; `ForegroundContinuableIntent` below), checks `ReflectCooldown`, then
  `escalateToForeground()` to host the reflection. `AttentionMirrorShortcuts`
  (`AppShortcutsProvider`) declares the single static action;
  `AppShortcutsRefresher.refresh()` calls `updateAppShortcutParameters()`.
- [`AttentionMirror/Intents/TargetAppEntity.swift`](../../AttentionMirror/Intents/TargetAppEntity.swift)
  — `TargetAppEntity` + `TargetAppQuery.suggestedEntities()` feed the App-field
  picker from the user's tracked apps.
- [`AttentionMirror/Help/SetupGuide.swift`](../../AttentionMirror/Help/SetupGuide.swift)
  — the 6-step manual walkthrough, `AppSetupView` (live "Test" that flips to
  "✓ working"), and `OneTapSetupNote` which already tells the user *"Apple doesn't
  allow apps to create this automation for you."*
- [`AttentionMirror/App/DeepLinkRouter.swift`](../../AttentionMirror/App/DeepLinkRouter.swift)
  — `attentionmirror://reflect?target=…`, explicitly the website/Safari seam and
  **not** the automation transport (it foregrounds unconditionally → would loop).
- [`AttentionMirror/Core/ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift)
  — 20s per-app cooldown, `UserDefaults`-backed so it survives the background
  intent run; the loop-breaker.
- [`AttentionMirror/Core/AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift)
  — records first fire per target for the setup "✓ working" badge.
- [`AttentionMirror/Info.plist`](../../AttentionMirror/Info.plist) — registers the
  `attentionmirror` URL scheme. **There is no `.entitlements` file today** — a
  Screen Time migration adds the first one.

What the reflection actually is (why constrained UI matters): the full experience
lives in [`AttentionMirror/Reflection/`](../../AttentionMirror/Reflection/) and
[`AttentionMirror/Chat/`](../../AttentionMirror/Chat/) — `ReflectionContainer`,
`ReflectionChatView`, scripted/AI engines, reason ranking, journaling. This is a
whole SwiftUI app surface, not a two-button dialog. **No shield can host it.**

## External Research

### The hard platform limits (cited)

- **No programmatic automation creation.** No public API; long-standing
  unanswered forum requests confirm it. `AppShortcutsProvider.appShortcuts` is
  extracted **at compile time** by the Swift compiler — making the array dynamic
  breaks the shortcuts entirely.
  ([forums/713012](https://developer.apple.com/forums/thread/713012),
  [forums/743875](https://developer.apple.com/forums/thread/743875),
  [WWDC23 10103](https://developer.apple.com/videos/play/wwdc2023/10103/))
- **Parameterized phrases don't fan out in the *Automation* picker.** A phrase
  like `Reflect before opening \(.$target)` surfaces per-entity variants in
  Siri/Spotlight, but the Automation action picker shows *one* action that prompts
  for the app at run time. `updateAppShortcutParameters()` refreshes parameter
  *values*, not the Automation picker. (Matches our own on-device finding in 0024;
  [App Shortcuts docs](https://developer.apple.com/documentation/appintents/app-shortcuts).)
- **No foreground-app visibility.** iOS sandbox: an app cannot enumerate installed
  apps, read the foreground app, or observe another app's lifecycle. `BGTask`
  cannot read system state. iOS has **no** Android-`AccessibilityService`
  equivalent — it's an intentional privacy design.
  ([WWDC19 719](https://developer.apple.com/videos/play/wwdc2019/719/),
  [Apple Platform Security](https://manuals.info.apple.com/MANUALS/1000/MA109/en_US/apple-platform-security.pdf),
  [Background Tasks](https://developer.apple.com/documentation/backgroundtasks))

### The Screen Time / Family Controls stack (cited)

- **Individual authorization works for an adult on their own device** —
  `AuthorizationCenter.shared.requestAuthorization(for: .individual)`, biometric
  consent, **no parent/child Family Sharing required**.
  ([AuthorizationCenter](https://developer.apple.com/documentation/familycontrols/authorizationcenter/requestauthorization(for:)))
- **The picker is opaque by design.** `FamilyActivityPicker` → a Codable
  `FamilyActivitySelection` of **opaque tokens**. We can shield/monitor via those
  tokens but **cannot read bundle IDs or app names** (icons/names only render
  inside a `DeviceActivityReport` extension). ([forums/722618](https://developer.apple.com/forums/thread/722618))
- **The shield fires on every open, instantly.** Assigning tokens to
  `ManagedSettingsStore.shield.applications` makes the OS intercept **every**
  launch and present the shield — this is *not* threshold-gated (the 15-min
  minimums and "eventDidReachThreshold" belong to `DeviceActivityMonitor`
  time-limits, a different feature). ([ManagedSettings](https://developer.apple.com/documentation/managedsettings),
  [WWDC21 10123](https://developer.apple.com/videos/play/wwdc2021/10123/))
- **The shield UI is constrained.** `ShieldConfiguration` = background color/blur,
  icon, title, subtitle, primary + optional secondary button. `ShieldActionDelegate`
  returns `.none` / `.close` / `.defer` — **no arbitrary SwiftUI, no text input,
  and no official "open the parent app" response** (workaround: a local
  notification the user taps).
  ([ShieldConfiguration](https://developer.apple.com/documentation/managedsettingsui/shieldconfiguration),
  [forums/719905](https://developer.apple.com/forums/thread/719905))
- **Distribution entitlement is a gated manual request.** `com.apple.developer.family-controls`
  is automatic for *development* but must be **requested from Apple for App Store
  distribution** (Account Holder submits a justification; ~days to 3+ weeks, no
  SLA; each extension target may need its own).
  ([Requesting the entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement))
- **Architecture cost:** main app + `DeviceActivityMonitor` extension + Shield
  Configuration extension + Shield Action extension + a shared **App Group**;
  extensions run under a strict **~6 MB** memory ceiling.

### How the category actually ships

| App | Transport | Reflection surface |
|---|---|---|
| **one sec** | Shortcuts automation **and** a Screen Time mode | Full app (breath) via Shortcuts; shield in ST mode |
| **Clearspace** | Screen Time shield | Constrained shield → breathing/centering before unlock |
| **Opal / Jomo / Freedom** | Screen Time shield (+ VPN for Freedom) | Hard block / minimal shield, not rich reflection |
| **ScreenZen** | Screen Time shield | Per-app delay + minimal prompt |

Takeaway: mature, funded competitors converge on the **same two seams**. The
reflection-first apps (one sec, Clearspace) either accept the constrained shield
or use Shortcuts to reach the full app — exactly our fork.

## Key Findings

1. **The "create automations dynamically" goose does not exist.** Stop hunting
   it. 0024 already reached this; this doc confirms it against Apple docs and the
   whole competitive set.
2. **Only two real transports exist:** Shortcuts (manual setup, full UI) and
   Screen Time shield (zero setup, constrained UI). They trade *setup friction*
   against *reflection richness* — that is the actual decision.
3. **The shield fires on every open reliably and instantly** — the common belief
   that Screen Time can't intercept first-open confuses shields with
   time-limits. Shield-on-open is exactly what Opal/Clearspace do.
4. **The shield cannot host our reflection** as it exists. Our reflection is a
   full SwiftUI app surface; the shield is a 2-button card that can't launch us.
   A Screen Time migration is therefore also a **reflection-UX redesign**, not a
   drop-in transport swap.
5. **Screen Time has real lead time and gates.** The distribution entitlement is
   a human-reviewed request with no SLA — it must start *before* any ship date
   depends on it.
6. **Everything else is ruled out** for detecting a specific app open (see matrix).

## Options And Tradeoffs

```mermaid
flowchart TD
    Goal["Intercept the moment a specific app is opened"]
    Goal --> Q1{"Does iOS let a 3rd-party app<br/>observe another app opening?"}
    Q1 -->|"No public API"| Sandbox["Sandbox blocks:<br/>Accessibility · BGTask polling ·<br/>foreground-app reads · private APIs"]
    Q1 -->|"Only via OS-sanctioned seams"| Seams

    subgraph Seams["The two viable seams"]
      direction LR
      SC["Shortcuts automation<br/>→ App Intent"]
      ST["Screen Time shield<br/>(Family Controls)"]
    end

    SC --> SCw["Full app reflection ✅<br/>Manual per-app setup ❌<br/>No entitlement ✅"]
    ST --> STw["Zero per-app setup ✅<br/>Constrained shield UI ❌<br/>Gated entitlement ❌"]

    Goal -.->|"network, not app-open"| Net["VPN / DNS filter<br/>domain-level only ❌"]
    Goal -.->|"not launch-triggered"| Aux["Focus filters · Notifications<br/>complementary only"]
    Goal -.->|"enterprise-only"| MDM["MDM / config profiles ❌"]
```

### Option 1 — Shortcuts "App Is Opened" automation (current M2) ✅ VIABLE, SHIPPING

- **Mechanism:** User creates a per-app automation in Shortcuts (trigger *App →
  Is Opened → Run Immediately*) whose action is our `ReflectBeforeOpeningIntent`
  with its **App field** set to that app. On open, the intent runs
  **background-first**, checks the cooldown, then foregrounds Attention Mirror to
  host the reflection.
- **Dynamic vs manual:** The *action* and its App-picker suggestions are
  app-provided and refresh dynamically; the **automation itself is 100% manual**
  and unautomatable (proven above).
- **Entitlement/permission:** None. Standard App Intents.
- **Setup friction:** High — ~30–60s per app, six steps, in a different app. The
  central churn risk 0011 designed onboarding around.
- **Reliability:** Good once set; loop already solved via background-first +
  `ReflectCooldown`. Automations don't run in Simulator — device-only testing.
- **App Store:** ✅ Fully compliant; nothing unusual.
- **Reflection surface:** ✅ **The entire app.** This is the decisive advantage —
  chat, reason ranking, journaling all work because we truly foreground.
- **Verdict:** **KEEP.** The only path today that hosts the real reflection.

### Option 2 — Screen Time / Family Controls shield ✅ VIABLE, BIGGEST UPSIDE, REAL COST

```mermaid
sequenceDiagram
    participant U as User
    participant App as Attention Mirror
    participant OS as iOS / ManagedSettings
    participant SE as Shield Extensions

    U->>App: Onboarding: authorize (individual) + FamilyActivityPicker
    App->>OS: store.shield.applications = selectedTokens
    Note over U,OS: Zero per-app Shortcuts setup

    U->>OS: Taps Instagram
    OS->>SE: ShieldConfiguration.configuration(for:)
    SE-->>OS: title/subtitle/icon + "Reflect" / "Not now"
    OS-->>U: Custom shield (instant, every open)
    U->>SE: Taps "Reflect"
    SE->>OS: ShieldActionResponse (.defer while logging / .close to allow)
    Note over SE: Constrained UI · cannot launch main app directly
```

- **Mechanism:** Authorize `.individual` → `FamilyActivityPicker` (opaque tokens)
  → `ManagedSettingsStore.shield.applications = tokens`. OS shows **our shield on
  every open**. `ShieldActionDelegate` handles the buttons; a temporary unshield
  (remove token, re-add after a delay/`DeviceActivitySchedule`) implements
  "reflect then let me in."
- **Dynamic vs manual:** **Fully dynamic, in-app.** User selects apps once inside
  our UI; no Shortcuts, no per-app steps, tracked-set changes apply immediately.
- **Entitlement/permission:** `com.apple.developer.family-controls` (dev
  automatic; **distribution requested from Apple**) + biometric authorization
  consent. First `.entitlements` file in the project.
- **Setup friction:** **Very low** — one authorization + one picker sheet, done.
- **Reliability:** High and instant on every open (OS-level). Extensions are
  memory-constrained (~6 MB) and must stay lean.
- **App Store:** ✅ Legitimate digital-wellbeing use case, but **only after the
  entitlement is granted** — that's the gate.
- **Reflection surface:** ❌ **Constrained.** Shield = color/blur + icon + title +
  subtitle + two buttons. No chat, no text input, no journaling, **and no
  official way to open our main app from the shield** (only a tappable local
  notification). A migration means **redesigning the reflection** for this canvas
  (or a minimal "micro-reflection" on the shield with the deep experience
  available separately in-app).
- **Verdict:** **PURSUE AS A PARALLEL TRACK.** Eliminates the friction that is our
  core adoption problem, but only if a constrained reflection is acceptable —
  which a prototype must answer. Start the entitlement request immediately.

### Option 3 — `shortcuts://import-shortcut` + iCloud shared shortcuts ⚠️ PARTIAL, WRONG TARGET

- **Mechanism:** Host a `.shortcut` at an https URL; `shortcuts://import-shortcut?url=…`
  opens Shortcuts to a user-confirmed install.
- **What it can/can't do:** Installs a **shortcut**, never an **automation**. You
  cannot attach an "App Is Opened" trigger via a link. No silent install.
- **Verdict:** ❌ **Not a transport for our trigger.** Useful only if we ever ship
  a manual "run this shortcut" utility. Doesn't reduce automation setup.
  *(2026-08: 0060 documents the mechanism behind this verdict in full — record
  format, signing, the per-app-link variant — and closes links for good.)*

### Option 4 — Deep link / URL scheme as the trigger ❌ RULED OUT (regresses the loop)

- Our `attentionmirror://` scheme foregrounds **unconditionally**, so using an
  *Open URL* action as the automation transport re-introduces the exact
  ping-pong 0013/0024 fixed (return to app → automation re-fires → yanked out).
  The background-first App Intent is what breaks the loop.
- **Verdict:** ❌ Keep it strictly as the website/Safari seam
  ([`DeepLinkRouter.swift`](../../AttentionMirror/App/DeepLinkRouter.swift)),
  never the automation transport.

### Option 5 — Focus filters / Notifications ⚠️ COMPLEMENTARY ONLY

- **Focus filters** react to a user-activated Focus, not to an app opening; user
  must build the Focus and add apps manually. **Notifications** are time-based,
  never launch-triggered (64 pending max, rate-limited).
- **Verdict:** ❌ as the interceptor. ✅ as *complements* (e.g., a "high-risk
  hour" nudge, or a Focus that pairs with reflection). Not a substitute.

### Option 6 — VPN / DNS content filter (NetworkExtension / NEDNSProxyProvider) ❌ WRONG LAYER

- **Mechanism:** Local VPN / DNS proxy filters **network traffic** by domain.
- **Can it detect a specific app opening?** **No.** It sees domains/IPs, not which
  app initiated them, and DNS caching means a launch often emits no query. It
  blocks `instagram.com` everywhere (including browsers) — a **hard block**, not a
  reflect-on-open moment, and philosophically opposite to our non-blocking stance.
- **Entitlement/App Store:** `com.apple.networking.vpn`; approved for legit
  blockers (Freedom, 1Blocker) with disclosure.
- **Verdict:** ❌ Cannot deliver "reflect when *this app* opens." Off-strategy.

### Option 7 — Accessibility / MDM / private APIs / `BGTask` polling ❌ IMPOSSIBLE or REJECTED

- **Accessibility:** iOS exposes **no** foreground-app-change API (unlike
  Android). Doesn't exist.
- **MDM / configuration profiles:** Can gate apps, but **enterprise/supervised
  only** — not available to a consumer App Store app.
- **Private APIs** (`SBApplicationController`, `FrontMostAppId`, …): App Review
  §2.5.1 auto-rejects.
- **`BGTaskScheduler` polling:** Cannot read the foreground app; sandbox forbids
  process enumeration. Technically impossible.
- **Verdict:** ❌ All ruled out.

## Decision Matrix

| Option | Detects *specific* app open? | Per-app setup friction | Reflection surface | Entitlement | App Store | Verdict |
|---|---|---|---|---|---|---|
| **Shortcuts automation → App Intent** (current) | ✅ (user-wired) | ❌ High (manual, ~30–60s/app) | ✅ **Full app** | None | ✅ | **Keep — baseline** |
| **Screen Time shield** | ✅ (OS, every open) | ✅ Very low (pick once) | ❌ Constrained shield | ⚠️ Gated request | ✅ after grant | **Pursue — parallel track** |
| `shortcuts://` import | ➖ (installs shortcut, not automation) | — | — | None | ✅ | Not our trigger |
| Deep link as trigger | ✅ but loops | — | ✅ | None | ✅ | Rejected (loop) |
| Focus filters | ❌ (focus state) | Manual | ✅ in-app | None | ✅ | Complement only |
| Notifications | ❌ (time-based) | — | ✅ in-app | None | ✅ | Complement only |
| VPN / DNS filter | ❌ (domain only) | Low | ➖ block screen | VPN | ✅ | Wrong layer |
| Accessibility | ❌ (no API) | — | — | — | — | Impossible |
| MDM / profiles | ✅ but enterprise-only | — | — | MDM | ❌ consumer | Impossible |
| Private APIs | ✅ | — | — | — | ❌ rejected | Impossible |
| `BGTask` polling | ❌ (sandbox) | — | — | — | ✅ | Impossible |

## Recommendation

**Run two tracks, decided by one prototype.**

1. **Baseline (now): keep Shortcuts/M2.** It is built, compliant, entitlement-free,
   and the *only* option that hosts the real reflection. Continue the 0024/0011
   work to make the manual setup as painless as possible (demo-first onboarding,
   per-app "Test" card). Do **not** keep searching for a way to auto-create the
   automation — this doc closes that question for good.

2. **Parallel track (start immediately): de-risk Screen Time.** Two actions with
   long lead times, begun in parallel:
   - **Request the Family Controls distribution entitlement today.** It gates any
     ship and has no SLA — it must not be on the critical path later.
   - **Prototype a shield-based reflection** behind the dev entitlement: authorize
     `.individual`, pick apps, shield them, and build the best "reflect" moment the
     `ShieldConfiguration` canvas allows (plus the temporary-unshield "let me in"
     flow). Measure honestly: **does a two-button shield reflection preserve the
     product's soul, or do we need the full app?**

3. **Decide the long-term transport on that prototype**, not on speculation:
   - If the constrained shield is *good enough* → Screen Time becomes the primary
     transport (kills setup friction, our biggest adoption risk); Shortcuts stays
     as a no-entitlement fallback.
   - If it *isn't* → stay on Shortcuts as primary and use Screen Time only where a
     minimal shield adds value (e.g., a lightweight "micro-reflect" for users who
     won't do Shortcuts setup), with the full reflection reserved for in-app.
   - A **hybrid** is legitimate and probably the endgame: Screen Time removes
     setup friction for the *trigger*; a tap routes (via notification) into the
     full in-app reflection for depth.

This replaces the goose chase with a bounded decision: two known-viable options,
everything else definitively closed, and a single prototype that tells us which
to commit to.

## Example Code

Minimal shield-track skeleton to prototype (behind the development entitlement):

```swift
import FamilyControls
import ManagedSettings
import SwiftUI

// 1) One-time authorization (adult, own device — no Family Sharing needed).
func authorize() async {
    do { try await AuthorizationCenter.shared.requestAuthorization(for: .individual) }
    catch { /* surface a graceful "couldn't enable" state */ }
}

// 2) Let the user pick apps — tokens are opaque; we never see bundle IDs.
struct PickShieldedApps: View {
    @State private var selection = FamilyActivitySelection()
    var body: some View {
        FamilyActivityPicker(selection: $selection)
            .onChange(of: selection) { _, new in ShieldService.apply(new) }
    }
}

// 3) Shield the selected apps — OS now intercepts every open.
enum ShieldService {
    static let store = ManagedSettingsStore()
    static func apply(_ sel: FamilyActivitySelection) {
        store.shield.applications = sel.applicationTokens          // fires on every open
        // persist `sel` (Codable) so it survives relaunch
    }
    static func allowThrough(_ token: ApplicationToken) {
        var apps = store.shield.applications ?? []
        apps.remove(token)                                          // temporary unshield…
        store.shield.applications = apps
        // …re-add after a delay / DeviceActivitySchedule to restore the shield
    }
}
```

```swift
// Shield Configuration extension — the constrained "reflect" canvas.
import ManagedSettingsUI
import ManagedSettings

class ReflectShield: ShieldConfigurationDataSource {
    override func configuration(shielding app: Application) -> ShieldConfiguration {
        ShieldConfiguration(
            backgroundBlurStyle: .systemThinMaterial,
            icon: UIImage(named: "MirrorGlyph"),
            title: .init(text: "Why are you opening this?", color: .label),
            subtitle: .init(text: "Take a breath before you go in.", color: .secondaryLabel),
            primaryButtonLabel: .init(text: "Reflect", color: .white),
            secondaryButtonLabel: .init(text: "Not now", color: .label)
        )
        // NOTE: no arbitrary SwiftUI, no text input, and no direct "open our app"
        // button — a tappable local notification is the only bridge to the full app.
    }
}
```

## Risks And Open Questions

- **Does a constrained shield preserve the reflection's value?** The decisive
  unknown. The whole recommendation hinges on the prototype's answer.
- **Entitlement approval risk/timeline.** Human-reviewed, no SLA, could be slow or
  (rarely) refused. Mitigation: start now; Shortcuts remains a shippable fallback.
- **Opening the full app from a shield is unsupported.** Only a local-notification
  bridge exists — an extra tap and Focus-mode fragility. Affects any "shield →
  deep reflection" hybrid.
- **Extension memory ceiling (~6 MB).** Shield/monitor extensions can't load our
  SwiftData stack; they must write minimal state to the App Group and let the main
  app reconcile.
- **Opaque tokens complicate our data model.** Our stats/reasons are keyed by
  `Target`/app identity ([`Model/Target.swift`](../../AttentionMirror/Model/Target.swift));
  Screen Time gives per-app *tokens* with no bundle ID. We'd need a token↔Target
  reconciliation (icons/names only visible inside a `DeviceActivityReport`
  extension). Non-trivial; scope before committing.
- **Two transports = double the surface.** Supporting both Shortcuts and Screen
  Time long-term is real maintenance cost; the prototype should also inform
  whether we can eventually retire one.

## Implementation Checklist

Baseline (Shortcuts / already shipping):
- [ ] Confirm no code changes are needed to keep M2 as the supported baseline.
- [ ] Ensure onboarding copy reflects "manual setup is unavoidable" honestly
      (already true in `OneTapSetupNote`).

Screen Time de-risking track:
- [ ] Submit the `com.apple.developer.family-controls` **distribution** entitlement
      request (Account Holder) with a digital-wellbeing justification.
- [ ] Add the **development** Family Controls capability + first `.entitlements`
      file; add an App Group shared container.
- [ ] Build a throwaway prototype target: `.individual` authorization →
      `FamilyActivityPicker` → shield selected apps.
- [ ] Implement Shield Configuration + Shield Action extensions with the best
      possible "reflect" moment and a temporary-unshield "let me in" flow.
- [ ] Wire a local-notification bridge from the shield into the full in-app
      reflection; measure how clunky the extra hop feels.
- [ ] Sketch token↔`Target` reconciliation for stats continuity.
- [ ] Write up the prototype verdict and choose the long-term transport.

## Validation Checklist

- [ ] **Shield fires on every open, instantly** for a shielded app (device test;
      Screen Time can't be validated in Simulator).
- [ ] **Individual authorization** succeeds for an adult with no Family Sharing.
- [ ] **"Reflect then continue"** works: shield → button → temporary unshield →
      app opens → shield restored (no loop, mirrors `ReflectCooldown`'s intent).
- [ ] **Constrained-UX judgment** recorded: is the shield reflection acceptable, or
      is the notification-bridged full reflection required?
- [ ] **Entitlement granted** for distribution (or a clear timeline logged).
- [ ] **Both transports coexist** without conflicting on the same app (if hybrid).
- [ ] **Stats continuity**: a reflection triggered via shield lands against the
      right `Target` in the Mirror.

## References

Apple documentation & sessions
- App Shortcuts — https://developer.apple.com/documentation/appintents/app-shortcuts
- AppShortcutsProvider — https://developer.apple.com/documentation/appintents/appshortcutsprovider
- FamilyControls / AuthorizationCenter — https://developer.apple.com/documentation/familycontrols/authorizationcenter/requestauthorization(for:)
- Requesting the Family Controls entitlement — https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement
- ManagedSettings — https://developer.apple.com/documentation/managedsettings
- ShieldConfiguration — https://developer.apple.com/documentation/managedsettingsui/shieldconfiguration
- DeviceActivity — https://developer.apple.com/documentation/deviceactivity
- NetworkExtension — https://developer.apple.com/documentation/networkextension
- NEDNSProxyProvider — https://developer.apple.com/documentation/networkextension/nednsproxyprovider
- Background Tasks — https://developer.apple.com/documentation/backgroundtasks
- Meet the Screen Time API (WWDC21 10123) — https://developer.apple.com/videos/play/wwdc2021/10123/
- Explore enhancements to App Intents (WWDC23 10103) — https://developer.apple.com/videos/play/wwdc2023/10103/
- What's New in Privacy (WWDC19 719) — https://developer.apple.com/videos/play/wwdc2019/719/
- Apple Platform Security — https://manuals.info.apple.com/MANUALS/1000/MA109/en_US/apple-platform-security.pdf
- App Store Review Guidelines — https://developer.apple.com/app-store/review/guidelines/

Developer-forum evidence
- Create automation programmatically (no API) — https://developer.apple.com/forums/thread/713012
- Dynamic AppShortcuts unsupported — https://developer.apple.com/forums/thread/743875
- Opaque FamilyActivitySelection tokens — https://developer.apple.com/forums/thread/722618
- Opening parent app from a shield — https://developer.apple.com/forums/thread/719905
- Import a shortcut via deep link — https://developer.apple.com/forums/thread/726203

Prior internal explorations
- [0024 — Per-app automations and unique links](0024_[_]_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md)
- [0013 — Simpler multi-app automation setup](0013_[_]_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md)
- [0011 — Onboarding flow](0011_[x]_ONBOARDING_FLOW.md)
- [0001 — Interception and data architecture](0001_[x]_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)
