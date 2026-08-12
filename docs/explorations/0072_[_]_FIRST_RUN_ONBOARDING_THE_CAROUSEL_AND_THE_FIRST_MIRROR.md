# First-Run Onboarding: The Carousel And The First Mirror

> **Status:** Exploration → build spec. A new first-run flow: four swipeable
> value screens with page dots, then the interactive walk that ends with the
> user's first Mirror configured and its Shortcuts automation tested. Plus the
> policy question 0011 never settled — *when* does this show, and how does a
> developer replay it on demand.
>
> Supersedes the flow half of
> [0011](0011_[x]_ONBOARDING_FLOW.md). 0011's *strategy* survives intact (see
> Key Findings); its *screens* do not.

## Problem Statement

Three separate problems arrive together.

**1. The onboarding we have is orphaned, not shipped.** `OnboardingFlow` and
`OnboardingState` exist, compile, and are reachable from nothing. `grep` for
either symbol outside their own two files returns zero hits:

```
AttentionMirror/Onboarding/OnboardingFlow.swift:6:struct OnboardingFlow: View {
AttentionMirror/Onboarding/OnboardingFlow.swift:8:    @State private var onboarding = OnboardingState.shared
AttentionMirror/Onboarding/OnboardingState.swift:8:final class OnboardingState {
AttentionMirror/Onboarding/OnboardingState.swift:9:    static let shared = OnboardingState()
```

It was switched off in `c1d640a` ("disable onboarding for now — land on home
empty state"), and the app root still carries the note where the presentation
used to be ([`AttentionMirrorApp.swift:261`](../../AttentionMirror/App/AttentionMirrorApp.swift:261)):

```swift
// Onboarding is disabled for now (internal tool) — the app drops
// straight onto the home view (empty state until apps are added).
```

Twenty-odd commits of product have landed since. `OnboardingState.restart()`
still says "Replay from the home menu" about a menu that no longer exists.
This is exactly the situation the no-remnants policy exists for, except the
right answer here is not deletion but replacement.

**2. There is no gating policy, and there never was one.** `OnboardingState`
persists a `completed` bool and a `step` in `UserDefaults`, but nothing reads
`completed` — because nothing presents the flow. The requirement now has three
clauses that do not reduce to one flag:

- On this branch, it must run **every launch**, so the flow can be iterated on
  without wiping the app between runs.
- Shipping, it must run on the **first run only**.
- It must **never** run for someone who already has Mirrors.
- It must **always** be reachable from the developer panel.

**3. The screens themselves are new.** Four swipeable value screens with dots,
then the interactive first-Mirror configuration. The copy is settled; the
motion is not.

## Executive Summary

- **Split the flow in two halves with different natures.** A *carousel* (four
  screens, swipeable, dots, skippable, pure copy and art) and a *guided
  sequence* (pick an app → set up its automation → test it → done) that is
  step-driven, forward-only, and resumable across an app switch. Trying to make
  one control model serve both is what makes onboarding code rot. The existing
  `OnboardingState.Step` machine is exactly right for the second half and wrong
  for the first.
- **Gate on three signals, not one**, in this order: a debug override, then
  "does this device already have Mirrors", then the persisted `completed`
  flag. The data check is the one that actually protects the user — a flag can
  be lost, and a person with four Mirrors being asked to create their first is
  the failure that matters. Once iCloud sync lands (0065) the data check stops
  meaning "this device is set up", so the long-term signal is
  `AutomationVerification.hasFired` for any target, which is device-local by
  construction. Write the gate so that swap is one line.
- **Reuse the carousel this app already ships.** `WrappedReviewView` has a
  paging `ScrollView` with `scrollPosition` and page dots
  ([`WrappedReviewView.swift:124-168`](../../AttentionMirror/Wrapped/WrappedReviewView.swift:124)).
  That is also what the 2026 SwiftUI guidance recommends over
  `TabView(.page)` for onboarding specifically, because a `TabView` cannot
  express forward-only progression or per-page logic. Two carousels in one app
  should not use two mechanisms.
- **Reuse the interactive half wholesale.** `TrackedAppsView` already creates a
  `Target`, sends `firstTargetAdded`, and routes into `AppSetupView`;
  `AppSetupView` is documented as the *one* per-app setup surface, shared by
  onboarding and the add-app-later flow "so they can't drift". Onboarding
  should embed them, not reimplement them.
- **The always-on behaviour is one named constant with a loud comment**, listed
  in the implementation checklist as the thing to flip before merge. Deleting
  the gate for the branch and re-deriving it later is how a temporary state
  becomes permanent.
- **Motion is blocked on 0069.** The motion vocabulary (`Motion.instant`,
  `.response`, `.transition`, `.content`, plus a real Reduce Motion policy)
  lives on the unmerged `claude/animation-design-system-9bf260` branch. Building
  onboarding animations against hand-written durations now means writing the
  fifth set of magic numbers that 0069 exists to delete. Worse, 0069 explicitly
  rules out "animated splash screens" and celebrations — so the animation brief
  for this flow needs settling against that document, not around it.

## Current State In The Repository

### The orphaned flow

[`AttentionMirror/Onboarding/OnboardingFlow.swift`](../../AttentionMirror/Onboarding/OnboardingFlow.swift)
— a progress bar, a Skip button, and five steps switched on
`OnboardingState.step`: `welcome`, `demo`, `pickApp`, `setup`, `done`.

What survives the rewrite:

- `OnboardingScaffold` (lines 87-116) — centered hero glyph, title, subtitle,
  actions. Already on the type scale (`.amDisplay`, `.amBody`) and the token
  palette. The carousel screens are close relatives of this.
- `PickAppStep` (lines 161-217) — but only as a **duplicate to delete**. It
  re-implements catalog selection, target creation, and the `firstTargetAdded`
  event that `TrackedAppsView.open()` already does
  ([`TrackedAppsView.swift:281-303`](../../AttentionMirror/Targets/TrackedAppsView.swift:281)).
  Two copies of a conversion event is how one of them silently stops firing.
- The `.compatFullScreenCover(item: $router.pending)` at lines 22-26, with its
  comment: the live-test reflection is fired by the *real* automation and must
  appear **above** onboarding, so onboarding presents it rather than the app
  root. That constraint is still true and is the single most load-bearing line
  in the file.

What does not survive: `WelcomeStep` and `DemoStep` (the new carousel replaces
both), and the `DoneStep` copy, which describes streams 1–2 in a paragraph and
is due a rewrite regardless.

[`AttentionMirror/Onboarding/OnboardingState.swift`](../../AttentionMirror/Onboarding/OnboardingState.swift)
— `@MainActor @Observable`, three `UserDefaults` keys
(`onboarding.completed`, `onboarding.step`, `onboarding.setupTargetId`). The
step and target id are persisted *on purpose*: the user leaves for Shortcuts
and for the target app during the live test, and iOS may kill the app while
they are gone.

### The seams it plugs into

| File | What it gives onboarding |
| --- | --- |
| [`AttentionMirrorApp.swift:47-292`](../../AttentionMirror/App/AttentionMirrorApp.swift:47) | The root `WindowGroup`, the reflection cover, and ~20 `#if DEBUG` `-previewX` launch arguments — the established convention for a headless affordance |
| [`SettingsView.swift:145-182`](../../AttentionMirror/Settings/SettingsView.swift:145) | The **developer panel**: a `#if DEBUG` `Section("Developer")` holding Build, Review Lab, Pilot Desk, Export |
| [`AppSetupView.swift`](../../AttentionMirror/Help/AppSetupView.swift) | The one per-app setup surface: the instruction sentence, "Open Shortcuts", "Set up later", optional untrack row. `onDone` is the host's continue |
| [`TrackedAppsView.swift`](../../AttentionMirror/Targets/TrackedAppsView.swift) | The searchable 220-app catalog, target creation, `firstTargetAdded`, and the route into `AppSetupView`. Its doc says "Reusable from Settings and onboarding — embed it; the host provides navigation" |
| [`AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift) | `recordFired` / `hasFired` / `forget`, keyed by target id in `UserDefaults`. The live test's success condition, and the "✓ Working" chip in the catalog |
| [`WrappedReviewView.swift:124-168`](../../AttentionMirror/Wrapped/WrappedReviewView.swift:124) | The paging carousel + page dots pattern, including the accessibility-size fallback to a plain list |
| [`Tokens.swift`](../../AttentionMirror/DesignSystem/Tokens.swift) | `surface`, `textPrimary/Secondary`, `Space.*`, `gutter`, and the `.amDisplay/.amHeadline/.amBody/.amAction` type scale |
| [`ActionStack.swift`](../../AttentionMirror/DesignSystem/ActionStack.swift) | `PrimaryAction` (the ink capsule, **Title Case titles**), `SecondaryAction` (the ghost, sentence-shaped) |
| [`UsageAnalytics.swift`](../../AttentionMirror/Core/UsageAnalytics.swift) | `AnalyticsEvent.onboardingCompleted` and `.firstTargetAdded` already exist. The enum is closed with no associated values on purpose |
| [`Reach.swift:75-87`](../../AttentionMirror/Model/Reach.swift:75) | `Surface.onboardingDemo`, used by the old demo step. `QuickReflectionView.isDemo` (line 89) short-circuits every write, so **no stored row has ever carried this surface** |

### Constraints the new code inherits

- **The Mac compiles all of `AttentionMirror/`.** `AttentionMirrorMac` has no
  source exclusion, and `MacApp.swift` roots on the same `TargetsListView`.
  Onboarding is meaningless there (macOS interception is `NSWorkspace`, not
  Shortcuts automations), so the *presentation* must be `#if os(iOS)` while the
  *code* must still compile under macOS. This is the same trap 0066 documented
  for the parked web extension, where the Mac edge shipped a broken screen
  precisely because that target compiles everything.
- **Sources are folder-based.** `project.yml` declares `- path: AttentionMirror`
  with one exclude, so new files under `Onboarding/` need only a
  `scripts/gen.sh` run — no manifest edit.
- **Deployment floor is iOS 17.** `.scrollTargetBehavior(.paging)` and
  `.scrollPosition(id:)` are iOS 17, and already used unconditionally in
  `WrappedReviewView`.
- **`Surface.onboardingDemo` is pinned by `StoredValueTests`.** Removing the
  demo step does not license removing the case without touching that test and
  arguing the point.
- **Snapshot goldens are runtime-pinned.** `ComponentSnapshotTests` skips off
  the recorded runtime and compares at delta ≤ 4 / 0.05% of pixels. New
  goldens need the iOS 26 simulator, and per the worktree note, recording them
  from a worktree is unreliable.

## External Research

**Carousels convert when they are short and honest, and are skipped when they
are long.** Chameleon's 2025 benchmark (550M+ user actions) finds roughly 70%
of users skip linear onboarding, most within two seconds per screen. Completion
by length is stark: **3 steps → 72% completion, 7 steps → 16%**
([GenDesigns](https://gendesigns.ai/blog/app-onboarding-design-examples),
[Snoopr](https://www.snoopr.co/blog/why-do-users-skip-mobile-app-onboarding)).
Four screens sits at the good end of that curve, and the guidance is unanimous
that a Skip affordance must exist. The proposed screens are benefits-led rather
than feature-led, which is the pattern that converts
([UserGuiding](https://userguiding.com/blog/onboarding-screens)).

**`ScrollView` paging beats `TabView(.page)` for onboarding.** The 2026 SwiftUI
guidance is explicit that while `TabView` is tempting for free pagination, it
makes forward-only progression, skip logic, and per-page validation awkward,
and recommends a horizontal `ScrollView` with `.scrollTargetBehavior(.paging)`
plus a `scrollPosition` binding
([Rivera Labs](https://www.riveralabs.com/blog/swiftui-onboarding/),
[Swift Crafted](https://swiftcrafted.dev/article/swiftui-scrollview-ios-26-scrollposition-scrolltransition-scrolltargetbehavior)).
That is already the mechanism in `WrappedReviewView`.

**The Shortcuts step is the wall, and every competitor hits it.** `one sec`
ships a documentation site whose largest section is initial Shortcuts setup,
with a **separate automation required per app**, and its help centre has three
distinct setup articles by iOS version
([one sec setup](https://one-sec.app/setup/),
[tutorials](https://tutorials.one-sec.app/en/articles/3034626)). iOS still
offers no API to create a personal automation and no reliable deep link to the
new-automation screen — `shortcuts://` opens the app, and
`ShortcutsApp.automationsTab` (what `AppSetupView` uses) is the safe stable
path. Nothing has changed here since 0011 researched it; the conclusion that
*the aha must land before the setup* still holds.

**First-launch detection: don't trust a single flag.** The recurring failure
mode in the Apple developer forums is treating a `UserDefaults` bool as
authoritative — it is lost on reinstall, can be written before a crash, and
interacts badly with prewarming
([forums](https://developer.apple.com/forums/thread/766969)). The recommended
shape is to isolate the decision behind one type whose backing store is an
implementation detail
([Dreyman](https://medium.com/anysuggestion/detecting-the-first-launch-of-the-ios-application-the-wrong-and-the-right-way-78b0605bd8b2)),
which is what makes the sync-era signal swap cheap.

## Key Findings

1. **The strategy in 0011 was right and should be kept.** Decouple "feel the
   value" from "make it real": something meaningful must land before the
   multi-minute Shortcuts setup begins. The new carousel is that something —
   it plays the same role the demo intercept played, in less time and with no
   fake reflection to explain.
2. **The demo intercept can go.** It cost a `Surface` case, an `isDemo`
   branch threaded through `QuickReflectionView` (lines 89, 693, 703, 749), and
   a transient `Target` constructed in a view. Four copy screens carry the idea
   without any of that. The `Surface` case itself stays (stored vocabulary), but
   the branch in the reflection view becomes deletable — a real simplification
   in the app's most-touched screen.
3. **Two halves, two control models.** Carousel: free swipe both ways, dots,
   skip. Sequence: forward-only, resumable across app death, no dots. The
   persisted `step` machine is for the second half only.
4. **The gate has three inputs and one of them is a lie after sync.** "Has
   Mirrors" is a `Target` count today and therefore device-local. Post-0065 it
   syncs, so a second device would inherit Mirrors it has no automations for
   and skip the only screen that would have told it to make them.
   `AutomationVerification.hasFired` is the honest device-local proof, and
   CLAUDE.md's sync rules already bless device-local latches of exactly this
   kind (the cooldown stamps).
5. **Onboarding completion is a legitimate per-device latch.** CLAUDE.md warns
   against new latches that should someday sync. This is not one of them: iOS
   personal automations do not sync between devices, so every new iPhone needs
   its own setup walk. Say so in the code, next to the flag, or someone will
   later "fix" it into a synced value.
6. **The developer panel already exists and is `#if DEBUG`.** "Always
   accessible" means always in a debug build. If the flow ever needs replaying
   on a TestFlight build, that is a different and larger question (there is no
   release-visible debug surface in this app today).
7. **Copy versus vocabulary: one real conflict.** `PrimaryAction` titles are
   Title Case by a decision recorded in 0067 ("Save Reflection", "Continue to
   Reddit"). The supplied CTA is "Create your first Mirror". Same for line 3 of
   screen 3, where "Attention Mirror" is a wordmark, not a sentence.
8. **Screen 3 is a three-line typographic composition, not a title/subtitle.**
   "Embrace the magic. / Cut the crap. / Attention Mirror" does not fit
   `OnboardingScaffold`'s shape. It wants its own layout, and it is the screen
   most likely to want motion (the two lines landing, then the wordmark).

## Options And Tradeoffs

### A. When does onboarding present?

```mermaid
flowchart TD
    L[App launch] --> D{DEBUG force flag?}
    D -- "forceEveryLaunch" --> ON[Present onboarding]
    D -- no --> M{Device has Mirrors?}
    M -- yes --> HOME[Home]
    M -- no --> C{completed flag set?}
    C -- yes --> HOME
    C -- no --> ON
    ON --> FIN[finish → completed = true] --> HOME
    DEV[Settings › Developer › Replay Onboarding] --> RESET[restart: clear flag + step] --> ON
```

| Option | How it decides | Cost |
| --- | --- | --- |
| **A1. Flag only** | `UserDefaults` `completed` | Simplest. Fails the explicit requirement: a user who has Mirrors but whose flag was lost gets asked to make their first one |
| **A2. Data only** | `Target` count > 0 | No flag to lose, and correct today. Breaks under sync (finding 4), and cannot represent "walked the flow and skipped setup" — a user who skipped would be re-onboarded forever |
| **A3. Both, flag OR data** ✅ | either satisfies | Covers both failure directions. One extra fetch at launch, which the app already does (`TargetStore.shared.all()` in the preview path) |
| **A4. Both + device proof** | flag OR `hasFired(any)` | The post-sync shape. Not needed until sync ships, but A3 written behind one type becomes this in one line |

**Recommend A3, structured so A4 is a one-line change.** Put the whole decision
in `OnboardingGate.shouldPresent` and let nothing else read the flag.

### B. Carousel mechanism

| Option | Verdict |
| --- | --- |
| **`TabView` + `.tabViewStyle(.page)`** | Free dots and swipe. Poor fit for forward-only rules and per-page side effects; a second carousel mechanism in an app that already has one; the page-indicator styling API is UIKit-appearance-flavoured |
| **`ScrollView` + `.scrollTargetBehavior(.paging)` + `scrollPosition(id:)`** ✅ | Exactly `WrappedReviewView`'s carousel. Gives `scrollTransition` for per-page motion (the scale/opacity there is the same tool screen 3's animation wants), an explicit current-page binding, and one mechanism across the app |
| **Custom `DragGesture` + offset** | Total control, and total responsibility for rubber-banding, velocity, and accessibility. Nothing here needs it |

**Recommend the `ScrollView`**, with the dots lifted into a shared
`PageDots` component so this flow and the wrapped review stop drawing their own
circles. The accessibility-size fallback in `WrappedReviewView` (a plain
scrolling list at accessibility type sizes) is worth copying too.

### C. Where onboarding lives in the view tree

| Option | Trade |
| --- | --- |
| **`fullScreenCover` over `TargetsListView`** | Minimal diff at the root. The home renders for a frame underneath before the cover animates in, which on a first launch is the empty state flashing past. The reflection cover and the onboarding cover are then two `fullScreenCover`s on one view, which SwiftUI is unreliable about stacking (a comment at `AttentionMirrorApp.swift:284` already records this, which is why the debug diagnostics screen is a `.sheet`) |
| **Root swap: `if gate.isPresenting { OnboardingFlow() } else { TargetsListView() }`** ✅ | No flash, no cover stacking, and onboarding keeps presenting the live-test reflection itself exactly as it does today. Costs a `Group` at the root and care that the root's `.task` bootstrap still runs |

**Recommend the root swap**, `#if os(iOS)` only, with the gate resolved
synchronously in `init` so the very first rendered frame is already correct.

### D. The interactive half

| Option | Trade |
| --- | --- |
| **Bespoke onboarding-only picker + setup** | Design freedom on the highest-intent screen of the app. Duplicates target creation and the `firstTargetAdded` event, and re-opens the drift that `AppSetupView`'s doc comment was written to close |
| **Embed `TrackedAppsView` + `AppSetupView`** ✅ | One code path, one conversion event, one setup story. The catalog carries its own search and A-Z rail, which is the right screen for 220 apps |
| **Curated shortlist, then "see all"** | Fastest path for the common case (Instagram, TikTok, YouTube, X, Reddit). Genuinely better onboarding UX — but it is a *third* catalog surface unless the shortlist is built from `SchemeRegistry` and routes into the same `open()` |

**Recommend D2 for the first cut**, with D3 noted as the obvious follow-up once
the flow is real: a shortlist is a change to one screen, not to the
architecture, and it should not block the flow landing.

### E. Making it always-on for this branch

| Option | Trade |
| --- | --- |
| **Delete the gate; add it back later** | Zero code now. The "later" is a rewrite, and the branch cannot test the shipping behaviour at all |
| **`OnboardingGate.forceEveryLaunch = true` constant** ✅ | One line to flip, both behaviours testable on the branch, and the flag is a grep-able name that shows up in review |
| **Launch argument `-previewOnboarding`** | Matches the existing convention and is right for CI/headless runs. But it is *not* "on by default", which is what the branch asked for |

**Recommend E2 as the branch switch, and add E3 as well** — they answer
different questions, and `-previewOnboarding` is what a snapshot test or a
`simctl` run will need permanently.

## Recommendation

Build it as three files plus two small edits.

```mermaid
flowchart LR
    subgraph New["AttentionMirror/Onboarding/"]
        G[OnboardingGate.swift<br/>the three-signal decision]
        C[OnboardingCarousel.swift<br/>4 pages + dots + skip]
        F[OnboardingFlow.swift<br/>rewritten host]
    end
    subgraph Reused["already shipped"]
        S[OnboardingState<br/>step machine]
        T[TrackedAppsView]
        A[AppSetupView]
        V[AutomationVerification]
    end
    subgraph Edits["two edits"]
        R[AttentionMirrorApp root swap]
        D["SettingsView › Developer<br/>Replay Onboarding"]
    end
    G --> R
    F --> C
    F --> T --> A --> V
    F --> S
    D --> G
```

**The flow, end to end:**

```mermaid
stateDiagram-v2
    [*] --> Carousel
    Carousel: 4 pages, swipe both ways, dots, Skip
    Carousel --> PickApp: "Create Your First Mirror" (page 4)
    Carousel --> Done: Skip
    PickApp: TrackedAppsView, embedded
    PickApp --> Setup: target created, firstTargetAdded
    Setup: AppSetupView — Open Shortcuts
    Setup --> LiveTest: user leaves for Shortcuts
    LiveTest: "Now open <App>" — waits for the automation
    LiveTest --> Reflection: automation fires
    Reflection: the real intercept, over onboarding
    Reflection --> Done: reflection saved
    LiveTest --> Done: "Set up later"
    Done: completed = true
    Done --> [*]
```

Notes on the shape:

- The carousel is **one step** in `OnboardingState.Step`, not four. Its internal
  page is view state, because a user killed mid-carousel should resume at page
  one, not page three. Steps become: `carousel`, `pickApp`, `setup`, `done` —
  `welcome` and `demo` are deleted. `Step` is `Int`-backed and persisted, so
  **renumbering the cases invalidates a stored step**; the migration is trivial
  (clamp an out-of-range raw value to `.carousel`) but must be written.
- The **live test is where the value lands**, and it is worth keeping as its own
  beat rather than folding into `setup`. It is the only moment the user sees the
  product work on their own phone. `AutomationVerification.hasFired(targetId:)`
  polled on foreground is the existing mechanism.
- **Screens 1-3 carry no button.** Swipe advances. Page 4 carries the CTA. The
  Skip affordance lives in a header, quiet, on every carousel page — the
  research is unambiguous that it must exist, and the app's voice does not
  bully.
- **Motion, deliberately deferred.** Ship the flow with `scrollTransition`
  opacity/scale on the pages (which comes free with the mechanism) and nothing
  else. Anything more is authored against `Motion.*` after 0069 lands.

### The copy, as it will render

| # | Content | Notes |
| --- | --- | --- |
| 1 | Your apps unlock a lot of magic. | `.amDisplay`, centered |
| 2 | But also a lot of crap. | Same treatment; the turn works only if the type matches page 1 exactly |
| 3 | Embrace the magic.<br>Cut the crap.<br>**Attention Mirror** | Three lines, own layout. Line 3 is the wordmark |
| 4 | **How it works** + three icon steps + *Create Your First Mirror* | The only page with a `PrimaryAction` |

Page 4's three steps are not yet specified. The honest content, given what the
product does, is: **1.** Pick the apps you keep reaching for. **2.** They ask
why, before they open. **3.** Your week comes back to you. That is a proposal,
not a decision — it needs Ananta's copy pass, along with the three icons.

## Example Code

### `OnboardingGate.swift` — the whole decision, in one place

```swift
import Foundation
import SwiftData

/// Whether first-run onboarding presents, and nothing else. Every caller asks
/// this type; nothing outside it reads `OnboardingState.completed`, so the
/// policy is one function to argue with rather than a condition copied to
/// three call sites.
///
/// Three signals, in priority order:
///   1. `forceEveryLaunch` — the branch switch (see below).
///   2. Does this device already have Mirrors? A person with Mirrors must
///      never be asked to create their first one, whatever the flag says.
///   3. The persisted completion flag.
///
/// **The flag is deliberately per-device** (CLAUDE.md's sync rules ask that new
/// latches justify themselves). iOS personal automations do not sync between
/// devices, so a second iPhone genuinely does need its own setup walk. Do not
/// "fix" this into a synced value.
///
/// **Signal 2 expires at sync.** `Target` rows sync under 0065, so a second
/// device would inherit Mirrors it has no automations for and skip the one
/// screen that would have told it to make them. When sync lands, swap
/// `hasMirrors` for `AutomationVerification.hasFired(anyOf:)`, which is
/// device-local by construction. That is the only line that changes.
@MainActor
enum OnboardingGate {

    /// TEMPORARY, THIS BRANCH ONLY: present onboarding on every launch so the
    /// flow can be iterated without wiping the app between runs.
    ///
    /// FLIP THIS TO `false` BEFORE MERGE. It is listed in the implementation
    /// checklist of docs/explorations/0072 for exactly that reason.
    static let forceEveryLaunch = true

    /// The DEBUG launch argument, for headless runs and snapshot tests. Unlike
    /// the constant above this one survives the merge.
    static var forcedByLaunchArgument: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-previewOnboarding")
        #else
        false
        #endif
    }

    static func shouldPresent(ctx: ModelContext) -> Bool {
        if forceEveryLaunch || forcedByLaunchArgument { return true }
        if hasMirrors(ctx: ctx) { return false }
        return !OnboardingState.shared.completed
    }

    /// Any target at all, tracked or not: an untracked target is still someone
    /// who has been here before.
    private static func hasMirrors(ctx: ModelContext) -> Bool {
        var d = FetchDescriptor<Target>()
        d.fetchLimit = 1
        return ((try? ctx.fetchCount(d)) ?? 0) > 0
    }
}
```

### The root swap

```swift
// AttentionMirrorApp.swift — replacing the "Onboarding is disabled" comment.
WindowGroup {
    Group {
        #if os(iOS)
        // Resolved once per launch, not per body evaluation: this must not
        // flip under the user when the first Target is inserted mid-flow.
        if showOnboarding {
            OnboardingFlow { showOnboarding = false }
        } else {
            TargetsListView()
        }
        #else
        // macOS never onboards: interception there is NSWorkspace, not
        // Shortcuts automations, so the flow's whole subject is absent.
        TargetsListView()
        #endif
    }
    .task { /* the existing bootstrap, unchanged */ }
    // … existing modifiers
}
```

### The carousel

```swift
/// The value carousel (0072): four pages, swipe either way, dots, a quiet
/// Skip. Same mechanism as WrappedReviewView's deck — one carousel idiom in
/// the app, not two.
struct OnboardingCarousel: View {
    var onStart: () -> Void
    var onSkip: () -> Void

    @State private var page: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let pages: [OnboardingPage] = [
        .line("Your apps unlock a lot of magic."),
        .line("But also a lot of crap."),
        .wordmark(["Embrace the magic.", "Cut the crap."], mark: "Attention Mirror"),
        .howItWorks,
    ]

    var body: some View {
        VStack(spacing: Tokens.Space.m) {
            header                       // Skip, trailing, quiet
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(Self.pages.enumerated()), id: \.offset) { i, p in
                        OnboardingPageView(page: p)
                            .containerRelativeFrame(.horizontal)
                            .id(i)
                            .scrollTransition { content, phase in
                                content
                                    .opacity(phase.isIdentity ? 1 : 0)
                                    .scaleEffect(phase.isIdentity ? 1 : 0.96)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)

            PageDots(count: Self.pages.count, current: page ?? 0)

            // Only the last page carries the capsule. Title Case per 0067.
            if page == Self.pages.count - 1 {
                ActionStack { PrimaryAction("Create Your First Mirror", action: onStart) }
            }
        }
        .background(Tokens.surface.ignoresSafeArea())
        .onAppear { page = page ?? 0 }
    }
}
```

### The developer-panel entry

```swift
// SettingsView.swift, inside the existing #if DEBUG Section("Developer").
// Placed after Pilot Desk and before the export, which is last by convention
// because it is the only row that leaves the app.
Button("Replay Onboarding") {
    OnboardingState.shared.restart()   // clears the flag, rewinds to .carousel
    dismiss()                          // close Settings so the root can swap
    OnboardingPresenter.shared.present()
}
```

The root swap reads a `@State` resolved at launch, so a runtime replay needs a
tiny observable (`OnboardingPresenter`) the root also watches. That is three
lines and keeps the launch path free of an extra observation.

## Risks And Open Questions

1. **`forceEveryLaunch` ships.** The whole risk of option E2. Mitigation: it is
   the first item in the implementation checklist, its comment says so, and a
   test can assert it is `false` — a one-line `XCTAssertFalse` that fails loudly
   on the branch and passes forever after. **Recommend writing that test**, and
   marking it `XCTSkip` on the branch rather than deleting it.
2. **Button copy conflicts with the button vocabulary.** Supplied: "Create your
   first Mirror". The `PrimaryAction` rule (0067) is Title Case: "Create Your
   First Mirror". Recommend the Title Case form for consistency with every other
   capsule in the app. **Needs Ananta's confirmation** — it is his copy and his
   rule, and they disagree.
3. **Page 4's three steps and their icons are unspecified.** Proposed above.
   Blocking for the visual design, not for the plumbing.
4. **Motion is specified as "probably want animations" and 0069 says no to most
   of them.** 0069 rules out animated splash screens, celebrations, looping and
   ambient motion, by name, on the grounds that "restraint is what reads as
   confidence". An onboarding carousel is the single most tempting place in an
   app to violate that. This needs settling **before** the animation work, not
   after: either 0069's list gains a documented exception for first-run, or the
   motion brief here shrinks to page transitions and the screen-3 line reveal.
5. **"Crap" in the copy.** Mild, and the App Store's objectionable-content rule
   is nowhere near it. Worth noting only because it is the app's first
   impression and the first string a future localizer will ask about.
6. **The step machine's raw values change.** `Step` is `Int`-backed and
   persisted. Deleting `welcome` and `demo` renumbers everything. An installed
   build mid-onboarding would resume at the wrong step. Clamp unknown/stale raw
   values to `.carousel` in `OnboardingState.init` and note why.
7. **Two `fullScreenCover`s, if the root swap is not taken.** Already
   documented in the codebase as unreliable. This is the concrete reason option
   C2 wins, and it will bite whoever tries C1 as "the smaller diff".
8. **Snapshot goldens need the iOS 26 simulator and the main checkout.** Four
   carousel pages × two appearances = eight PNGs, and the type-size variants
   the suite records for other components would double that. Decide the golden
   scope deliberately; goldens for pure-copy screens have a lower value-to-churn
   ratio than for components.
9. **VoiceOver on the carousel.** `WrappedReviewView` hides its dots from
   accessibility and falls back to a plain list at accessibility type sizes.
   The same two moves are needed here, and the fallback must still expose the
   CTA — a screen-reader user who cannot reach "Create Your First Mirror" is
   dead-ended at install.
10. **Should skipping count as completed?** If yes, a skipper never sees the
    flow again and lands on an empty home whose only affordance is "Add an
    app". If no, they are re-onboarded every launch, which the research says is
    the fastest way to be uninstalled. **Recommend yes** — skip sets
    `completed`, and the empty home plus the developer replay are the recovery
    paths.
11. **The old `PickAppStep` sends `firstTargetAdded` too.** Deleting it is part
    of this work; leaving it is a second emitter of a conversion event. Grep for
    the event after the rewrite.

## Implementation Checklist

**Gate and plumbing**

- [ ] Add `AttentionMirror/Onboarding/OnboardingGate.swift` with the three-signal
      decision and the `forceEveryLaunch` constant set to `true`
- [ ] Add the `-previewOnboarding` DEBUG launch argument to the gate
- [ ] Swap the app root (`AttentionMirrorApp.swift`) from the "disabled" comment
      to the `#if os(iOS)` conditional root, resolving the gate once at launch
- [ ] Add `OnboardingPresenter` (or equivalent) so a runtime replay can re-enter
      the flow without a relaunch
- [ ] Confirm the root `.task` bootstrap still runs when onboarding is showing
      (`LegacyCleanup`, `WebIngest`, crash/analytics start)

**State**

- [ ] Reduce `OnboardingState.Step` to `carousel`, `pickApp`, `setup`, `done`
- [ ] Clamp out-of-range persisted raw values to `.carousel` in `init`, with a
      comment naming the 0072 renumbering
- [ ] Keep `setupTargetId` persisted (the Shortcuts round trip still needs it)

**Carousel**

- [ ] Add `OnboardingCarousel` using `ScrollView` + `.scrollTargetBehavior(.paging)`
      + `.scrollPosition(id:)`
- [ ] Extract `PageDots` into `DesignSystem/` and adopt it in `WrappedReviewView`
      so the app has one dots component
- [ ] Build pages 1 and 2 on the shared single-line layout (`.amDisplay`, token
      palette, centered)
- [ ] Build page 3's three-line composition with the wordmark line
- [ ] Build page 4: "How it works", three icon steps, `PrimaryAction`
- [ ] Add the quiet Skip in the carousel header; skipping calls `finish()`
- [ ] Add the accessibility-size fallback (plain scrolling page, CTA reachable)
- [ ] Hide the dots from VoiceOver; verify page-by-page announcement

**Interactive half**

- [ ] Delete `WelcomeStep`, `DemoStep`, and `PickAppStep` from `OnboardingFlow`
- [ ] Embed `TrackedAppsView` for the pick step; capture the created `Target`
      into `setupTargetId`
- [ ] Keep `AppSetupView` for the setup step, unchanged
- [ ] Keep the live-test step polling `AutomationVerification.hasFired`
- [ ] Keep `OnboardingFlow`'s own `.compatFullScreenCover(item: $router.pending)`
      so the live-test reflection stacks above onboarding
- [ ] Rewrite `DoneStep` copy (the streams 1–2 paragraph predates 0066)
- [ ] Verify `firstTargetAdded` now has exactly one emitter

**Developer panel**

- [ ] Add "Replay Onboarding" to the `#if DEBUG` `Section("Developer")` in
      `SettingsView`, after Pilot Desk
- [ ] Wire it to `OnboardingState.restart()` + present

**Cleanup and hygiene**

- [ ] Remove the `isDemo` branches from `QuickReflectionView` (lines 89, 693,
      703, 749) now that nothing constructs a demo reflection
- [ ] Decide on `Surface.onboardingDemo`: keep the case (stored vocabulary,
      pinned by `StoredValueTests`) with a comment saying nothing writes it, or
      argue the purge. Do not silently delete it
- [ ] Run `scripts/gen.sh` after adding files
- [ ] Confirm the Mac scheme still builds (it compiles all of `AttentionMirror/`)
- [ ] **Flip `forceEveryLaunch` to `false` before merge**

## Validation Checklist

- [ ] Fresh install, no Mirrors, flag unset → onboarding presents on the first
      frame, with no flash of the home empty state
- [ ] Complete the flow → relaunch → home, no onboarding
- [ ] Skip from page 1 → relaunch → home, no onboarding
- [ ] Wipe `onboarding.completed` only, with Mirrors present → home, no
      onboarding (the data signal wins)
- [ ] Wipe everything, with Mirrors present → home, no onboarding
- [ ] Settings › Developer › Replay Onboarding → the flow re-enters immediately,
      without a relaunch, and Settings dismisses behind it
- [ ] `-previewOnboarding` presents the flow with `forceEveryLaunch = false`
- [ ] With `forceEveryLaunch = true`, every launch presents regardless of state
- [ ] Swipe forward and back across all four pages; dots track; only page 4
      shows the capsule
- [ ] **On device:** page 4 CTA → catalog → pick an app → `AppSetupView` →
      Open Shortcuts → build the automation → open the app → the real intercept
      appears **over** onboarding → save → return lands on the done step
- [ ] Kill the app while in Shortcuts, relaunch → onboarding resumes at `setup`
      with the right app
- [ ] Kill the app mid-carousel, relaunch → resumes at page 1 of the carousel
- [ ] "Set up later" from the setup step → reaches done, sets `completed`
- [ ] Dark mode: all four pages on the night palette, no colour literals
- [ ] Dynamic Type at XXL and at an accessibility size → no clipping; the
      accessibility fallback exposes the CTA
- [ ] VoiceOver: each page announces its copy; dots are silent; Skip and the CTA
      are reachable and labelled
- [ ] Reduce Motion on → no page-transition animation beyond the system's own
      scroll
- [ ] macOS build: onboarding never presents, and the target still compiles
- [ ] `AnalyticsEvent.onboardingCompleted` fires once per completed flow;
      `firstTargetAdded` fires once, from `TrackedAppsView.open` only
- [ ] Full suite green, including `StoredValueTests` and `MigrationTests`
- [ ] `forceEveryLaunch` is `false` on the merge commit

## References

**In this repository**

- [0011 — Onboarding Flow](0011_[x]_ONBOARDING_FLOW.md) — the strategy this
  keeps and the screens it replaces
- [0031 — Per-App Automations And Unique Links](0031_[x]_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md)
  — why `AppSetupView` is one shared surface
- [0059 — Catalog-Only App Tracking](0059_[_]_CATALOG_ONLY_APP_TRACKING.md) —
  where the `firstTargetAdded` funnel event lives now
- [0060 — One Surface, A Design System And Dark Mode](0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md)
  — tokens, type scale, `ActionStack`
- [0065 — iCloud Sync](0065_[_]_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md) — the
  per-device-latch rules the gate is written against
- [0066 — Launch Scope Simplification](0066_[x]_LAUNCH_SCOPE_SIMPLIFICATION.md)
  — the Developer section, and the Mac-compiles-everything trap
- 0069 — The Polish Pass: Motion And Craft (on
  `claude/animation-design-system-9bf260`, unmerged) — the motion vocabulary
  this flow's animations must be written against

**External**

- [App Onboarding Design Examples: 15 Patterns That Convert (2026)](https://gendesigns.ai/blog/app-onboarding-design-examples)
  — the 3-step 72% / 7-step 16% completion data
- [Why Do Users Skip Mobile App Onboarding? — Snoopr](https://www.snoopr.co/blog/why-do-users-skip-mobile-app-onboarding)
  — Chameleon's 2025 benchmark, ~70% skip rate
- [Onboarding Screens: Best Practices — UserGuiding](https://userguiding.com/blog/onboarding-screens)
  — benefits-led over feature-led
- [Building a Better Onboarding Flow in SwiftUI — Rivera Labs](https://www.riveralabs.com/blog/swiftui-onboarding/)
  — why `TabView(.page)` fights onboarding logic
- [SwiftUI ScrollView iOS 26 Guide — Swift Crafted](https://swiftcrafted.dev/article/swiftui-scrollview-ios-26-scrollposition-scrolltransition-scrolltargetbehavior)
  — `scrollPosition`, `scrollTransition`, `scrollTargetBehavior`
- [one sec — Initial Shortcuts Setup](https://one-sec.app/setup/) and its
  [help centre article](https://tutorials.one-sec.app/en/articles/3034626) —
  the closest competitor's answer to the same unavoidable setup wall
- [Detecting the first launch of an iOS app, the wrong and the right way — Oleg Dreyman](https://medium.com/anysuggestion/detecting-the-first-launch-of-the-ios-application-the-wrong-and-the-right-way-78b0605bd8b2)
  — isolate the decision, treat the backing store as an implementation detail
- [UserDefaults, UIApplicationDelegate, and prewarming — Apple Developer Forums](https://developer.apple.com/forums/thread/766969)
  — why a single launch flag is not authoritative
