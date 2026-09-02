# First-Run Onboarding: The Carousel And The First Mirror

> **Status: all six phases implemented (2026-08-16). Ready to merge, pending
> the device pass.**
>
> **What shipped:** the whole deletion pass (both `Onboarding/` files,
> `Surface.onboardingDemo` and its four branches in `QuickReflectionView`, the
> export and corpus filters, three stale defaults keys); the **four**-signal
> gate — the in-progress signal below was not in the plan — with its override
> and `-previewOnboarding`; `OnboardingProgress`, `OnboardingPresenter`, and the
> root swap; the four-page carousel with dots, the accessibility fallback, and
> four hand-drawn illustrations that follow the appearance; the shared
> `PageDots` adopted by the wrapped review; `Motion.swift` brought over
> byte-identical from 0069's branch; the developer-panel replay; and phase 4's
> picker and `ShortcutSetupGuide`, which ruling 3 deferred and which landed
> after all once the mockups arrived. **477 tests, 0 failures; both schemes
> build.**
>
> **What did not:** the live test ("now open Reddit", polling
> `AutomationVerification.hasFired`). Opening Shortcuts ends the flow for now —
> it is not in the mockups and it is a screen worth designing rather than
> improvising. The filename box stays `[_]` for it.
>
> **The merge debt is paid.** `forceEveryLaunch` is `false` and its test is
> `testForceEveryLaunchIsOff`, unskipped: leave the switch on and the suite
> fails. Two more skips went with it — `rewindIfForced` takes an injectable
> `forced:` now, because both its tests were gated on the ambient override and
> so exactly one of them ever ran.
>
> **Read the sections in this order if you are picking this up cold**: the
> gating policy, then "Built, and what changed on the way" — the plan below is
> the plan, and the art and the copy moved a long way from it.

> **Status:** Exploration → build spec. A new first-run flow: four swipeable
> value screens with page dots, then the guided walk that ends with the user's
> first Mirror configured and its Shortcuts automation tested. Plus the policy
> question 0011 never settled — *when* does this show, and how does a developer
> replay it on demand.
>
> **Replaces [0011](0011_[x]_ONBOARDING_FLOW.md) outright.** 0011's *research*
> stands (the Shortcuts wall is still a wall, and the aha must still land before
> it). Its *implementation* is deleted, not refactored — see Decisions Settled.

## Decisions Settled

Two rulings from Ananta (2026-08-12) that this document is written around
rather than toward. Everywhere the first draft raised a conflict, these resolve
it:

1. **Existing design rules win over anything that conflicts with them** — the
   supplied copy, the animation wish, and the shape of the screens all defer to
   0060's tokens and type scale, 0067's Title Case button rule, and 0069's
   motion vocabulary and its ruled-out list.
2. **Nothing in the existing onboarding is preserved.** `OnboardingFlow.swift`
   and `OnboardingState.swift` are deleted, along with the demo intercept's
   entire footprint. This is a fresh build in an empty directory, not a rewrite
   of five steps into four.
3. **This branch ships the carousel and nothing after it.** "Create Your First
   Mirror" lands on the home screen. The app picker, the guided Shortcuts walk,
   and the live test are the *next* piece of work — designed here, built later.

The consequence worth stating up front: the two `Onboarding/` files, the
`Surface.onboardingDemo` case, the `isDemo` branches in `QuickReflectionView`,
and three stale `UserDefaults` keys all leave together, under the no-remnants
policy. That deletion is a real simplification of the app's most-touched
screen, and it is the first phase of the work rather than a tidy-up after it.

Ruling 3 collapses the state this branch needs. With no Shortcuts round trip to
survive, there is **no step machine and no persisted step** — the carousel's
page is view state, and the only thing that outlives the process is one
completion flag. The step machine arrives with the walk that needs it. Sections
marked **▸ Deferred** below are the design for that later piece; everything
else is this branch.

## Problem Statement

**The onboarding in the tree is orphaned, and unwanted.** `OnboardingFlow` and
`OnboardingState` compile and are reachable from nothing — `grep` for either
symbol outside their own two files returns zero hits. It was switched off in
`c1d640a` ("disable onboarding for now — land on home empty state"), and the
app root still carries the note where the presentation used to be
([`AttentionMirrorApp.swift:261`](../../AttentionMirror/App/AttentionMirrorApp.swift:261)):

```swift
// Onboarding is disabled for now (internal tool) — the app drops
// straight onto the home view (empty state until apps are added).
```

Twenty-odd commits of product have landed since, and the flow describes a
product that has moved on. It goes.

**There is no gating policy, and there never was one.** `OnboardingState`
persists a `completed` bool that nothing reads, because nothing presents the
flow. The requirement now has four clauses that do not reduce to one flag:

- While the flow is being built it must run **every launch**, so it can be
  iterated on without wiping the app between runs. (This became
  `forceEveryLaunch`, which shipped `false` — it is a switch to flick locally,
  not a mode. See the gating section.)
- Shipping, it must run on the **first run only**.
- It must **never** run for someone who already has Mirrors.
- It must **always** be reachable from the developer panel.

**The screens are new.** Four swipeable value screens with dots, then
interactive screens that walk the user through configuring the Shortcuts
automation for their first Mirror. The copy for the four is settled. The
Shortcuts walk is the part with genuine design work left in it, because it is
the wall every app in this category hits.

## Executive Summary

- **Delete first, then build.** Phase 1 is the removal: both `Onboarding/`
  files, `Surface.onboardingDemo`, the four `isDemo` branches in
  `QuickReflectionView`, its pinning assertion in `StoredValueTests`, and the
  three `onboarding.*` `UserDefaults` keys (swept in `LegacyCleanup`). Nothing
  in the new flow depends on anything in the old one, so this lands as its own
  commit and the branch is honest from that point on.
- **Two halves with different natures, and only the first one ships now.** A
  *carousel* (four screens, free swipe, dots, skippable, pure copy and art) and
  a *guided sequence* (pick an app → configure its automation → test it) that is
  forward-only and must survive the app being killed while the user is away in
  Shortcuts. One control model cannot serve both; conflating them is what makes
  onboarding code rot. Per ruling 3 the CTA lands on home, so this branch builds
  the carousel, the gate, and the developer entry — three things, no step
  machine.
- **Gate on three signals, not one**, in this order: a debug override, then
  "does this device already have Mirrors", then a persisted completion flag.
  The data check is the one that actually protects the user — a flag can be
  lost, and a person with four Mirrors being asked to create their first is the
  failure that matters. Once iCloud sync lands (0065) that check stops meaning
  "this device is set up"; the long-term signal is
  `AutomationVerification.hasFired`, which is device-local by construction.
  Write the gate so that swap is one line.
- **Reuse the carousel mechanism this app already ships.** `WrappedReviewView`
  has a paging `ScrollView` with `scrollPosition` and page dots
  ([`WrappedReviewView.swift:124-168`](../../AttentionMirror/Wrapped/WrappedReviewView.swift:124)).
  That is also what current SwiftUI guidance recommends over `TabView(.page)`
  for onboarding specifically. Two carousels in one app should not use two
  mechanisms — extract `PageDots` and let both call it.
- **▸ Deferred: the guided Shortcuts walk is built into `AppSetupView`, not
  beside it.** This is decision 1 applied to the sharpest conflict in the brief.
  The ask is for richer interactive setup screens; 0031's rule is that there is
  exactly one per-app setup surface, shared by onboarding and the add-a-mirror
  flow "so they can't drift". Building a second, better one for onboarding
  breaks that rule; upgrading the shared one satisfies both, and Settings → Add
  a Mirror inherits the improvement for free. Recorded now so the later piece
  starts from a decision rather than from scratch.
- **Motion is the floor and nothing above it.** 0069's Tier 2 "moments" is a
  **closed list of three**, and onboarding is not on it. Its ruled-out list
  names animated splash screens and celebrations explicitly. So: page
  transitions via `scrollTransition`, step changes on `Motion.transition`,
  press response on the capsules, and no celebration on the done step. Nothing
  here needs an exception, and asking for one is the conversation to have
  before the work, not during it.
- **The always-on behaviour is one named constant with a loud comment**, listed
  first in the implementation checklist and asserted `false` by a test.
  Deleting the gate for the branch and re-deriving it later is how a temporary
  state becomes permanent.

## Current State In The Repository

### What is deleted

| File / symbol | Why it goes |
| --- | --- |
| [`Onboarding/OnboardingFlow.swift`](../../AttentionMirror/Onboarding/OnboardingFlow.swift) | The whole 0011 flow: `OnboardingScaffold`, `WelcomeStep`, `DemoStep`, `PickAppStep`, `DoneStep`. Unreachable, and its copy predates 0066 |
| [`Onboarding/OnboardingState.swift`](../../AttentionMirror/Onboarding/OnboardingState.swift) | The five-case step machine and its three `UserDefaults` keys |
| `Surface.onboardingDemo` ([`Reach.swift:84`](../../AttentionMirror/Model/Reach.swift:84)) | Its only writer was `DemoStep`. **No stored row has ever carried it**: `QuickReflectionView.isDemo` guards `logInterception` (line 693), `saveContent` (703), and `openTarget` (749), which are the only three `Reach` writes on that screen. So this is a true purge, not a rename of live data |
| `isDemo` in [`QuickReflectionView.swift:89`](../../AttentionMirror/Reflection/QuickReflectionView.swift:89) and its three guards | Dead once nothing constructs a demo reflection. This is the win: four conditional branches out of the app's most-touched screen |
| The assertion in [`StoredValueTests.swift`](../../AttentionMirrorTests/StoredValueTests.swift) pinning `onboardingDemo` | Follows the case. The suite's `allCases` count assertion updates with it |
| `onboarding.completed`, `onboarding.step`, `onboarding.setupTargetId` | Stale keys on any device that ever ran the pre-`c1d640a` build. Swept in [`LegacyCleanup.run()`](../../AttentionMirror/Core/LegacyCleanup.swift), which is exactly the list it exists for. **No carry-forward**: unlike 0055's keys, these record no work worth preserving |

`PickAppStep` deserves a specific note, because deleting it fixes a live bug:
it re-implements target creation *and* sends `AnalyticsEvent.firstTargetAdded`,
which [`TrackedAppsView.open()`](../../AttentionMirror/Targets/TrackedAppsView.swift:281)
also sends. Two emitters of one conversion event is how one of them silently
stops firing. After this work there is exactly one.

### What the new flow builds on

| File | What it gives onboarding |
| --- | --- |
| [`AttentionMirrorApp.swift:47-292`](../../AttentionMirror/App/AttentionMirrorApp.swift:47) | The root `WindowGroup`, the reflection cover, and ~20 `#if DEBUG` `-previewX` launch arguments — the established convention for a headless affordance |
| [`SettingsView.swift:145-182`](../../AttentionMirror/Settings/SettingsView.swift:145) | The **developer panel**: a `#if DEBUG` `Section("Developer")` holding Build, Review Lab, Pilot Desk, Export |
| [`AppSetupView.swift`](../../AttentionMirror/Help/AppSetupView.swift) | The one per-app setup surface, and the screen this work upgrades. Today: one instruction sentence, "Open Shortcuts" (via `ShortcutsApp.automationsTab`), "Set up later", optional untrack row |
| [`TrackedAppsView.swift`](../../AttentionMirror/Targets/TrackedAppsView.swift) | The searchable 220-app catalog, target creation, `firstTargetAdded`, and the route into `AppSetupView`. Its doc already says "Reusable from Settings and onboarding — embed it; the host provides navigation" |
| [`AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift) | `recordFired` / `hasFired` / `forget`, keyed by target id in `UserDefaults`. The live test's success condition, and the "✓ Working" chip in the catalog |
| [`WrappedReviewView.swift:124-168`](../../AttentionMirror/Wrapped/WrappedReviewView.swift:124) | The paging carousel, its page dots, and its accessibility-size fallback to a plain list |
| [`Tokens.swift`](../../AttentionMirror/DesignSystem/Tokens.swift) | `surface`, `textPrimary/Secondary`, `Space.*`, `gutter`, and the `.amDisplay/.amHeadline/.amBody/.amAction` scale |
| [`ActionStack.swift`](../../AttentionMirror/DesignSystem/ActionStack.swift) | `PrimaryAction` (the ink capsule, **Title Case titles**), `SecondaryAction` (the ghost, sentence-shaped) |
| [`UsageAnalytics.swift`](../../AttentionMirror/Core/UsageAnalytics.swift) | `AnalyticsEvent.onboardingCompleted` and `.firstTargetAdded` already exist. The enum is closed with no associated values on purpose |

### Constraints the new code inherits

- **The Mac compiles all of `AttentionMirror/`.** `AttentionMirrorMac` has no
  source exclusion, and `MacApp.swift` roots on the same `TargetsListView`.
  Onboarding is meaningless there (macOS interception is `NSWorkspace`, not
  Shortcuts automations), so the *presentation* must be `#if os(iOS)` while the
  *code* must still compile under macOS. 0066 documented this exact trap for
  the parked web extension, where the Mac edge shipped a broken screen
  precisely because that target compiles everything.
- **Sources are folder-based.** `project.yml` declares `- path: AttentionMirror`
  with one exclude, so new files under `Onboarding/` need only a
  `scripts/gen.sh` run — no manifest edit.
- **Deployment floor is iOS 17.** `.scrollTargetBehavior(.paging)` and
  `.scrollPosition(id:)` are iOS 17, and already used unconditionally in
  `WrappedReviewView`.
- **Snapshot goldens are runtime-pinned.** `ComponentSnapshotTests` skips off
  the recorded runtime and compares at delta ≤ 4 / 0.05% of pixels. New goldens
  need the iOS 26 simulator, and recording them from a worktree is unreliable.
- **The animation branch touches `OnboardingFlow.swift`.**
  `git diff main...claude/animation-design-system-9bf260` shows 27 lines changed
  in that file (0069's typeface and button sweep). Deleting it here produces a
  delete/modify conflict at merge. The resolution is "take the delete", and
  0069's Tier 0 loses three call sites it no longer has to fix — but whoever
  merges second needs to know that before they see the conflict.

## External Research

**Carousels convert when they are short, and are skipped when they are long.**
Chameleon's 2025 benchmark (550M+ user actions) finds roughly 70% of users skip
linear onboarding, most within two seconds per screen. Completion by length is
stark: **3 steps → 72% completion, 7 steps → 16%**
([GenDesigns](https://gendesigns.ai/blog/app-onboarding-design-examples),
[Snoopr](https://www.snoopr.co/blog/why-do-users-skip-mobile-app-onboarding)).
Four screens sits at the good end of that curve, and the guidance is unanimous
that a Skip affordance must exist. The proposed screens are benefits-led rather
than feature-led, which is the pattern that converts
([UserGuiding](https://userguiding.com/blog/onboarding-screens)).

**`ScrollView` paging beats `TabView(.page)` for onboarding.** Current SwiftUI
guidance is explicit that while `TabView` is tempting for free pagination, it
makes forward-only progression, skip logic, and per-page side effects awkward,
and recommends a horizontal `ScrollView` with `.scrollTargetBehavior(.paging)`
plus a `scrollPosition` binding
([Rivera Labs](https://www.riveralabs.com/blog/swiftui-onboarding/),
[Swift Crafted](https://swiftcrafted.dev/article/swiftui-scrollview-ios-26-scrollposition-scrolltransition-scrolltargetbehavior)).
That is already the mechanism in `WrappedReviewView`.

**The Shortcuts step is the wall, and every competitor hits it.** `one sec`
ships a documentation site whose largest section is initial Shortcuts setup,
with a **separate automation required per app**, and a help centre carrying
three distinct setup articles by iOS version
([one sec setup](https://one-sec.app/setup/),
[tutorials](https://tutorials.one-sec.app/en/articles/3034626)). iOS still
offers no API to create a personal automation and no reliable deep link to the
new-automation screen — `shortcuts://` opens the app, and
`ShortcutsApp.automationsTab` (what `AppSetupView` uses) is the safe stable
path. Nothing has changed here since 0011 researched it, which is why the
guided-walk upgrade is where the design effort belongs.

**First-launch detection: don't trust a single flag.** The recurring failure
mode in the Apple developer forums is treating a `UserDefaults` bool as
authoritative — it is lost on reinstall, can be written before a crash, and
interacts badly with prewarming
([forums](https://developer.apple.com/forums/thread/766969)). The recommended
shape is to isolate the decision behind one type whose backing store is an
implementation detail
([Dreyman](https://medium.com/anysuggestion/detecting-the-first-launch-of-the-ios-application-the-wrong-and-the-right-way-78b0605bd8b2)),
which is also what makes the sync-era signal swap cheap.

## Key Findings

1. **0011's strategy survives its implementation.** Decouple "feel the value"
   from "make it real": something meaningful must land before the multi-minute
   Shortcuts setup begins. The carousel is that something — it plays the role
   the demo intercept played, in less time, with no fake reflection to build or
   explain.
2. **Deleting the demo is a net simplification, not a loss.** It cost a
   `Surface` case, four branches in `QuickReflectionView`, a transient `Target`
   constructed inside a view body, and a pinned test assertion. Four copy
   screens carry the idea for none of that.
3. **Two halves, two control models.** Carousel: free swipe both ways, dots,
   skip, no persistence (a user killed mid-carousel resumes at page one, which
   is correct — the pages take eight seconds). Sequence: forward-only,
   persisted, resumable across app death, no dots.
4. **The gate has three inputs and one of them expires.** "Has Mirrors" is a
   `Target` count and therefore device-local today. Post-0065 it syncs, so a
   second device would inherit Mirrors it has no automations for and skip the
   only screen that would have told it to make them.
   `AutomationVerification.hasFired` is the honest device-local proof.
5. **Onboarding completion is a legitimate per-device latch.** CLAUDE.md warns
   against new latches that should someday sync. This is not one of them: iOS
   personal automations do not sync between devices, so every new iPhone
   genuinely needs its own setup walk. Say so in the code, next to the flag, or
   someone will later "fix" it into a synced value.
6. **The developer panel is `#if DEBUG` and that is sufficient.** "Always
   accessible" means always in a debug build. There is no release-visible debug
   surface in this app, and adding one for this is out of scope.
7. **Under decision 1, every copy and motion conflict has an answer already.**
   The CTA is Title Case (0067). The buttons are `PrimaryAction` /
   `SecondaryAction`, never `.borderedProminent` (0069 Tier 0). The type is the
   `.am*` scale, never a bare `.font(.system(…))`. The colours are tokens,
   never literals (0060). The motion is the floor, because 0069's moments list
   is closed and onboarding is not on it. None of this needs adjudicating; it
   needs following.
8. **Screen 3 is a typographic composition, not a title/subtitle pair.**
   "Embrace the magic. / Cut the crap. / Attention Mirror" is three lines where
   the third is a wordmark. It wants its own layout, and it is the one screen
   with a legitimate claim on motion beyond the page transition — the two lines
   landing before the mark. Even that is `Motion.transition` on an opacity, not
   a moment.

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
    DEV[Settings › Developer › Replay Onboarding] --> RESET[clear flag, rewind] --> ON
```

| Option | How it decides | Cost |
| --- | --- | --- |
| **A1. Flag only** | `UserDefaults` `completed` | Simplest. Fails the explicit requirement: a user with Mirrors whose flag was lost gets asked to make their first one |
| **A2. Data only** | `Target` count > 0 | No flag to lose, correct today. Breaks under sync (finding 4), and cannot represent "walked the flow and skipped setup" — a skipper would be re-onboarded forever |
| **A3. Both, flag OR data** ✅ | either satisfies | Covers both failure directions. One extra fetch at launch, which the app already does in the preview path |
| **A4. Both + device proof** | flag OR `hasFired(any)` | The post-sync shape. Not needed until sync ships; A3 behind one type becomes this in one line |

**Recommend A3, structured so A4 is a one-line change.** The whole decision
lives in `OnboardingGate.shouldPresent` and nothing else reads the flag.

### B. Carousel mechanism

| Option | Verdict |
| --- | --- |
| **`TabView` + `.tabViewStyle(.page)`** | Free dots and swipe. Poor fit for per-page side effects; a second carousel mechanism in an app that already has one; the page-indicator styling API is UIKit-appearance-flavoured, which fights 0060's token palette |
| **`ScrollView` + `.scrollTargetBehavior(.paging)` + `.scrollPosition(id:)`** ✅ | Exactly `WrappedReviewView`'s carousel. Gives `scrollTransition` for the page motion, an explicit current-page binding for the dots, and one idiom across the app |
| **Custom `DragGesture` + offset** | Total control, and total responsibility for rubber-banding, velocity, and accessibility. Nothing here needs it |

**Recommend the `ScrollView`**, with the dots lifted into a shared `PageDots`
component so this flow and the wrapped review stop drawing their own circles.
The accessibility-size fallback in `WrappedReviewView` is worth copying too.

### C. Where onboarding lives in the view tree

| Option | Trade |
| --- | --- |
| **`fullScreenCover` over `TargetsListView`** | Minimal diff at the root. The home renders for a frame underneath before the cover animates in — on a first launch, the empty state flashing past. And it puts two `fullScreenCover`s on one view, which SwiftUI is unreliable about stacking; a comment at [`AttentionMirrorApp.swift:284`](../../AttentionMirror/App/AttentionMirrorApp.swift:284) already records this, which is why debug diagnostics is a `.sheet` |
| **Root swap: `if showOnboarding { … } else { TargetsListView() }`** ✅ | No flash, no cover stacking, and onboarding presents the live-test reflection itself so it stacks above. Costs a `Group` at the root and care that the bootstrap `.task` still runs |

**Recommend the root swap**, `#if os(iOS)` only, with the gate resolved
synchronously in `init` so the first rendered frame is already correct.

### D. The guided Shortcuts walk — the real design question

The brief asks for "interactive screens for configuring the shortcut". Today
that is one sentence and a button. The conflict, and its resolution under
decision 1:

| Option | Trade |
| --- | --- |
| **Bespoke onboarding-only guided screens** | Design freedom on the highest-intent screen in the app. Breaks 0031's one-surface rule, leaves Settings → Add a Mirror on the old minimal card forever, and re-opens the drift that `AppSetupView`'s doc comment exists to close |
| **Upgrade `AppSetupView` into the guided walk; onboarding hosts it** ✅ | Satisfies the ask *and* the rule. The add-a-mirror flow inherits every improvement, and there stays exactly one answer to "how do I set up an app". Costs a slightly more careful component — it must work both as an onboarding step and as a pushed sheet from the catalog |
| **Guided screens now, fold back into `AppSetupView` later** | The usual compromise, and the usual outcome: "later" does not arrive, and the app ships two setup stories |

**Recommend D2.** Concretely: extract the walk into a `ShortcutSetupGuide` that
takes a `Target` and an `onDone`, and have both `AppSetupView` and the
onboarding host render it. `AppSetupView` keeps its untrack row and its "Set up
later"; onboarding keeps its own chrome. The teaching content is written once.

What the walk should contain is a design task, not an architecture one, but the
shape the research supports is: numbered steps, the automation's exact
ingredients named ("when **Instagram** is opened, run **Reflect Before
Opening**, select **Instagram**"), a deep link into the Automations tab, and
then the live test as its own beat — "now open Instagram from your Home
Screen", waiting on `AutomationVerification.hasFired`. That last step is the
only moment the user sees the product work on their own phone, and it is worth
its own screen.

### E. App selection during onboarding

| Option | Trade |
| --- | --- |
| **Embed `TrackedAppsView`** ✅ | One code path, one conversion event, one setup story. Its search and A-Z rail are the right controls for 220 apps |
| **Curated shortlist, then "see all"** | Faster for the common case (Instagram, TikTok, YouTube, X, Reddit) and genuinely better onboarding UX. But it is a third catalog surface unless the shortlist is built from `SchemeRegistry` and routes through the same `open()` |

**Recommend E1 for the first cut**, with E2 noted as the obvious follow-up: a
shortlist is a change to one screen, not to the architecture, and it should not
block the flow landing.

### F. Making it always-on for this branch

| Option | Trade |
| --- | --- |
| **Delete the gate; add it back later** | Zero code now. The "later" is a rewrite, and the branch cannot test the shipping behaviour at all |
| **`OnboardingGate.forceEveryLaunch = true` constant** ✅ | One line to flip, both behaviours testable on the branch, and a grep-able name that shows up in review |
| **Launch argument `-previewOnboarding`** ✅ | Matches the existing convention and is what CI, snapshot tests, and `simctl` runs will need permanently. Not "on by default", so it does not answer the branch's ask on its own |

**Recommend both F2 and F3** — they answer different questions, and only F2 is
temporary.

## Recommendation

Four new files, two edits, and a deletion pass.

```mermaid
flowchart LR
    subgraph P1["Phase 1 — delete"]
        D1[OnboardingFlow.swift]
        D2[OnboardingState.swift]
        D3["Surface.onboardingDemo<br/>+ isDemo branches"]
        D4["onboarding.* defaults keys"]
    end
    subgraph New["Phase 2 — AttentionMirror/Onboarding/"]
        G[OnboardingGate.swift<br/>the three-signal decision]
        H[OnboardingHost.swift<br/>step machine + host view]
        C[OnboardingCarousel.swift<br/>4 pages]
    end
    subgraph Shared["Phase 3 — shared"]
        PD[PageDots<br/>DesignSystem]
    end
    subgraph Edits["Phase 4 — two edits"]
        R[AttentionMirrorApp root swap]
        SET["SettingsView › Developer<br/>Replay Onboarding"]
    end
    subgraph Later["▸ Deferred"]
        S[ShortcutSetupGuide<br/>shared with AppSetupView]
    end
    P1 --> New
    G --> R
    H --> C
    H -.-> S
    C --> PD
    PD --> WR[WrappedReviewView adopts it]
    SET --> G
```

**The flow this branch ships**, and where the deferred half attaches:

```mermaid
stateDiagram-v2
    [*] --> Carousel
    Carousel: 4 pages · free swipe · dots · Skip
    Carousel --> Finish: "Create Your First Mirror" (page 4)
    Carousel --> Finish: Skip
    Finish: completed = true
    Finish --> Home
    Home: TargetsListView
    Home --> [*]

    state "▸ Deferred — the guided walk" as Later {
        PickApp: TrackedAppsView, embedded
        PickApp --> Setup: target created · firstTargetAdded
        Setup: ShortcutSetupGuide — the numbered walk
        Setup --> LiveTest: user leaves for Shortcuts
        LiveTest: "Now open <App>" — waits on hasFired
        LiveTest --> Reflection: automation fires
        Reflection: the real intercept, over onboarding
    }
    Finish --> Later: later, the CTA routes here instead
```

Notes on the shape:

- **No step machine on this branch.** The carousel's page index is view state —
  a user killed mid-carousel resumes at page one, which is right for eight
  seconds of reading. The only persisted value is `firstRun.completed`. When
  the walk lands it brings its own `Step` (`pickApp`, `setup`, `liveTest`),
  `String`-backed rather than `Int`-backed so a later insertion cannot silently
  renumber a stored value.
- **Both exits are the same exit.** CTA and Skip each set `completed` and land
  on home. They differ later, when the CTA routes into the walk — so keep them
  as two distinct call sites from the start, even though today they do the same
  thing.
- **Screens 1-3 carry no button.** Swipe advances. Page 4 carries the CTA. Skip
  lives quietly in a header on every carousel page — the research is
  unambiguous that it must exist, and the app's voice does not bully.
- **Nothing celebrates.** 0069 rules out streak celebrations and confetti by
  name, and 0005 already says no copy *or animation* reads as judgmental —
  which cuts both ways.
- **▸ Deferred: the live test is its own beat.** It is the only moment the user
  sees the product work on their own phone, and folding it into the setup
  screen wastes it.

### The copy, as it will render

| # | Content | Treatment |
| --- | --- | --- |
| 1 | Your apps unlock a lot of magic. | `.amDisplay`, `Tokens.textPrimary`, centered |
| 2 | But also a lot of crap. | Identical treatment — the turn works only if the type matches page 1 exactly |
| 3 | Embrace the magic.<br>Cut the crap.<br>**Attention Mirror** | Three lines, own layout. Lines 1-2 `.amDisplay`; line 3 is the wordmark |
| 4 | **How it works** + three icon steps + *Create Your First Mirror* | The only page with a `PrimaryAction` |

**Two copy rulings applied**, per decision 1:

- The CTA renders **"Create Your First Mirror"**, not "Create your first
  Mirror". `PrimaryAction` titles are Title Case (0067), and its doc comment
  spells the rule out. Short articles and prepositions would stay lowercase;
  there are none here.
- The Skip affordance is a `SecondaryAction`-flavoured ghost and stays
  sentence-shaped, because `SecondaryAction` is deliberately excluded from the
  Title Case rule.

### Page 4's three steps

Step 1 is Ananta's and final. Steps 2 and 3 are **placeholders written to his
stated intent**, to be replaced before this ships:

| | Copy | Status |
| --- | --- | --- |
| 1 | **Put a Mirror on any app.** | Final |
| 2 | *It asks why, every time you reach for it.* | Placeholder |
| 3 | *Your words become patterns you can act on.* | Placeholder |

The intent behind 2 and 3, recorded so a rewrite does not lose it: (2) the
asking happens on **every** reach for a mirrored app, not once and not on a
schedule; (3) Attention Mirror turns a stream of consciousness into real
patterns the user can then act on. The thought underneath both is *your
technology, your apps, on your terms* — worth considering as a closing line on
the page rather than trying to compress into step 3.

Icons are unassigned. 0061 recorded that iconography is design's call, so this
document does not pick three SF Symbols; the page should be built with the
step-row component taking a symbol name and the names filled in later.

### Motion, settled

| Where | What | Token |
| --- | --- | --- |
| Carousel pages | opacity + slight scale off-identity, via `scrollTransition` | comes with the mechanism |
| Step changes (carousel → pick → setup → test → done) | one state of a screen becoming another | `Motion.transition` |
| Screen 3's line reveal | the two lines, then the mark | `Motion.transition` on opacity |
| Capsule presses | give and dim | `Motion.pressScale` / `.pressOpacity` |
| Live test succeeding | the state change only | `Motion.transition` |
| Anything else | — | not without amending 0069 |

`Motion` lives on the unmerged `claude/animation-design-system-9bf260` branch.
Two ways to sequence this, and it is worth deciding before the carousel is
written: rebase this branch after 0069 merges, or write against a local
`Motion` shim with the same case names so the eventual diff is a file deletion.
Do not hand-write durations — that is the fifth set of magic numbers 0069
exists to delete.

## Example Code

> **These are the sketches, not the source.** They are kept as written so the
> reasoning that produced them stays legible, and every one of them has moved
> since. Read the files for what shipped; the differences that matter are
> listed in "Built, and what changed on the way". The largest: the gate has a
> **fourth** signal, and `forceEveryLaunch` is `false`.

### `OnboardingGate.swift` — the whole decision, in one place

```swift
import Foundation
import SwiftData

/// Whether first-run onboarding presents, and nothing else. Every caller asks
/// this type; nothing outside it reads the completion flag, so the policy is
/// one function to argue with rather than a condition copied to three sites.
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
    /// FLIP THIS TO `false` BEFORE MERGE. `OnboardingGateTests` asserts it, and
    /// it is the first item in the checklist of docs/explorations/0072.
    static let forceEveryLaunch = true

    /// The DEBUG launch argument, for headless runs and snapshot tests. Unlike
    /// the constant above, this one survives the merge.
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
        return !OnboardingProgress.shared.completed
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

### The persisted state, in full

```swift
/// Everything about first-run onboarding that outlives the process. One flag,
/// because the flow this branch ships has one thing to remember.
///
/// **No step, deliberately** (ruling 3). A step only earns persistence when
/// the flow leaves the app and might not survive the trip — which is the
/// guided Shortcuts walk, and that is not this branch. The carousel's page is
/// view state: killed mid-carousel, resuming at page one is correct.
///
/// New key namespace (`firstRun.*`), not the pre-0072 `onboarding.*` one:
/// those keys belonged to a different flow with a different vocabulary, and
/// `LegacyCleanup` removes them outright rather than carrying them across.
@MainActor
@Observable
final class OnboardingProgress {
    static let shared = OnboardingProgress()

    private static let completedKey = "firstRun.completed"

    var completed: Bool {
        didSet { UserDefaults.standard.set(completed, forKey: Self.completedKey) }
    }

    private init() {
        completed = UserDefaults.standard.bool(forKey: Self.completedKey)
    }

    /// The developer-panel replay.
    func restart() { completed = false }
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
            OnboardingHost { showOnboarding = false }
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
            header                       // Skip, trailing, SecondaryAction voice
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
// After Pilot Desk and before the export, which stays last by convention
// because it is the only row that leaves the app.
Button("Replay Onboarding") {
    OnboardingProgress.shared.restart()   // clears the flag, rewinds to .carousel
    dismiss()                             // close Settings so the root can swap
    OnboardingPresenter.shared.present()
}
```

The root swap reads a `@State` resolved at launch, so a runtime replay needs a
small observable (`OnboardingPresenter`) the root also watches. Three lines,
and it keeps the launch path free of an extra observation.

## Extracting Geometry From The Mockups

The mockups are PNGs (`docs/design/onboarding-mocks/`, 804×1748 = 402×874 at
2×), and the illustrations are rebuilt in SwiftUI rather than shipped as
images, so every position had to come from somewhere. Two rounds of eyeballing
the patterns page produced a flat band of evenly-spread dots with a circle
floating over it — the arrangement is a lattice, and *which* dots the lens
catches is the whole point of the drawing. Neither is something you can
estimate.

So it is measured. A connected-component pass over the PNG finds every dot of
each ink colour and returns its centroid and radius; a least-squares circle fit
recovers the lens's centre, radius, and the angular gap in its stroke. That
settled several things guessing had got wrong: the dots are 7.5pt, not 9; the
lens is 80pt, not 86; there are six gold dots, not seven; and the gap is at the
top, not the upper right.

```python
# Dots: connected components of one colour, as unit fractions of the art box.
from PIL import Image
im = Image.open("03-onboarding-patterns.png").convert("RGB")
def close(p, c, tol): return all(abs(p[i] - c[i]) <= tol for i in range(3))
# flood-fill each region, keep components under ~26px across, take centroids,
# then divide by the art box: x = (cx - 37) / 327, y = (cy - 326.9) / 126
```

```python
# Lens: algebraic circle fit over the ring's pixels (the six dots excluded by
# distance), then a sweep for which 3° steps have no gold on the stroke.
cx = (D*C - B*E) / (A*C - B*B); cy = (A*E - B*D) / (A*C - B*B)
r  = mean(hypot(x - cx, y - cy))
```

Text is the other half of the same problem, and it does not extract — it has to
be *measured in the font the app actually sets*. The mockups are typeset in a
tight grotesque; the app is SF Rounded, which is about 16% wider at the same
size. Trusting a mockup's box width shipped a quote truncated to "gotta check
on my work neme…". `OnboardingFlowTests` now measures each string with CoreText
against the box it has to fit, so the two cannot drift apart again — including
on a copy edit.

**Superseded for the patterns page, and this is the pattern to follow.** Design
exported the graph as SVG, and it now ships as an asset
(`Assets.xcassets/PatternGraph.imageset`) rather than being rebuilt in code.
The trace was close but not right — it reported 27 ink dots and 6 gold where
the SVG has **26 and 7** — which is the argument for the source file over any
amount of measuring.

The asset carries a **dark variant** rather than being a template, because the
drawing is two-coloured and a template is a single-colour mask. The two files
differ by two substitutions: the ink, `#1d1d1f` → `#f4f1ea`, exactly the pair
`Tokens.chartPrimary` resolves to; and the gold, which lifts at night so it
still reads as the same yellow the first two pages carry. On a redraw:

```sh
sed -e 's/#1d1d1f/#f4f1ea/g' -e 's/#c9a227/#edd79a/g' \
    pattern-graph.svg > pattern-graph-dark.svg
```

`DesignSystemTests` asserts the two appearances render differently, because
forgetting that step fails silently: the catalog serves the light file in both,
and ink-on-night is invisible only at night.

The other three illustrations stay in code. They are a grid of rounded
rectangles, three text capsules, and a disc — shapes that want tokens and live
text, not traced paths. The extraction method above stands for anything else
that has to come off a PNG.

## Risks And Open Questions

1. **`forceEveryLaunch` ships.** The whole risk of option F2. Mitigation: it is
   the first checklist item, its comment says so, and `OnboardingGateTests`
   asserts it is `false`. On the branch that test is the one deliberate
   `XCTSkip` — skipped, not deleted, so it comes back to life at merge.
2. **Page 4 ships with placeholder copy in steps 2 and 3.** Deliberate, and the
   one place this branch knowingly ships unfinished words. The risk is that a
   placeholder reads as finished and never gets replaced — so the step rows
   carry a `// PLACEHOLDER (0072)` comment naming the intent, and the
   replacement is the first item of the deferred phase.
3. **▸ Deferred: the guided walk's content is a design task this document does
   not do.** D2 settles *where* it lives and *that* it is shared. What the
   numbered steps say, whether they carry screenshots, and how the live test is
   staged still need a pass. That is the highest-value remaining design work,
   because it is the step users actually fail at.
4. **▸ Deferred: `AppSetupView` will serve two hosts with different chrome.** It is a pushed
   sheet from the catalog (with Close, untrack, and "Set up later") and a step
   inside onboarding (with the flow's own progress and no untrack). Getting the
   split wrong produces either a duplicated walk or an untrack button in
   onboarding. The guide component takes a `Target` and an `onDone` and owns
   nothing else; both hosts supply their own chrome.
5. **Delete/modify conflict with the animation branch.** `OnboardingFlow.swift`
   is modified there and deleted here. Resolution is "take the delete", and
   0069's Tier 0 sheds three call sites. Flag it to whoever merges second.
6. **"Crap" in the copy.** Mild, and nowhere near the App Store's
   objectionable-content rule. Noted only because it is the app's first
   impression and the first string a future localizer will ask about.
7. **Snapshot goldens need the iOS 26 simulator and the main checkout.** Four
   carousel pages × two appearances = eight PNGs before any type-size variants.
   Goldens for pure-copy screens have a lower value-to-churn ratio than for
   components; recommend goldens for page 3 (the composition) and page 4 (the
   only one with a control), and skip pages 1-2, which are one line of text
   each.
8. **VoiceOver on the carousel.** `WrappedReviewView` hides its dots from
   accessibility and falls back to a plain list at accessibility type sizes.
   Both moves are needed here, and the fallback must still expose the CTA — a
   screen-reader user who cannot reach "Create Your First Mirror" is dead-ended
   at install.
9. **Everyone lands on the home empty state, and it is still stock.**
   `TargetsListView.emptyState` is a `ContentUnavailableView` with a
   `.borderedProminent` button — the exact frame 0069 opens with as its
   evidence of "assembled, not designed". Under ruling 3 that screen is now the
   destination of *every* exit from onboarding, not just a skipper's, which
   raises its priority: the flow's polished last page hands straight to the
   app's least polished one. Fixing it is 0069's `EmptyState` and out of scope
   here, but the branch should not pretend the seam is invisible.

## Implementation Checklist

**Phase 1 — delete**

- [x] Delete `AttentionMirror/Onboarding/OnboardingFlow.swift`
- [x] Delete `AttentionMirror/Onboarding/OnboardingState.swift`
- [x] Remove `Surface.onboardingDemo` from `Reach.swift`
- [x] Remove `isDemo` and its three guards from `QuickReflectionView`
      (lines 89, 693, 703, 749)
- [x] Update `StoredValueTests`: drop the `onboardingDemo` assertion, keep the
      distinct-raw-values and `allCases` count checks honest
- [x] Add `onboarding.completed`, `onboarding.step`, `onboarding.setupTargetId`
      to `LegacyCleanup.run()`'s removal list, with a 0072 comment. No
      carry-forward — these record no work worth preserving
- [x] Confirm `firstTargetAdded` now has exactly one emitter
      (`TrackedAppsView.open`)
- [x] Suite green with onboarding entirely absent, before anything new is added

**Phase 2 — gate and plumbing**

- [x] Add `Onboarding/OnboardingGate.swift` with the three-signal decision and
      `forceEveryLaunch = true`
- [x] Add the `-previewOnboarding` DEBUG launch argument to the gate
- [x] Add `OnboardingProgress` — one `firstRun.completed` flag, no step
- [x] Add `OnboardingPresenter` so a runtime replay re-enters without a relaunch
- [x] Swap the app root to the `#if os(iOS)` conditional, resolving the gate
      once at launch
- [x] Confirm the root `.task` bootstrap still runs when onboarding is showing
      (`LegacyCleanup`, `WebIngest`, crash/analytics start)
- [x] Add `OnboardingGateTests`, including the `forceEveryLaunch == false`
      assertion (skipped on this branch, not deleted)

**Phase 3 — the carousel**

- [x] Extract `PageDots` into `DesignSystem/` and adopt it in `WrappedReviewView`
- [x] Add `OnboardingCarousel` using `ScrollView` + `.scrollTargetBehavior(.paging)`
      + `.scrollPosition(id:)`
- [x] ~~Pages 1 and 2 on a shared single-line layout: `.amDisplay`~~ — **all
      four pages share one layout**, and it is art-above-headline at
      `.amHeadline`. The single-line `.amDisplay` treatment died with the
      original copy; see "Built, and what changed on the way"
- [x] ~~Page 3's three-line composition with the wordmark line~~ — cut with
      that copy. No page carries the wordmark
- [x] ~~Page 4: "How it works", a step-row component, steps 2-3
      placeholder~~ — cut. Page 4 is "Your apps. On your terms." with the
      closing illustration; the `PrimaryAction("Create Your First Mirror")` is
      the one part that survived, and it now leads into phase 4's picker rather
      than to home
- [x] ~~Quiet Skip in the carousel header~~ — **removed on purpose** (Ananta,
      2026-08-13). The app does nothing until a Mirror exists and its
      automation is built, so Skip delivered someone to an empty home screen.
      The escape that earns its place is "Set up later", one step further in
- [x] One CTA, into the picker
- [x] Accessibility-size fallback (plain scrolling page, CTA reachable)
- [x] Dots hidden from VoiceOver; page-by-page announcement verified

**Phase 4 — the guided walk ▸ deferred by ruling 3, then built anyway**

Ruling 3 deferred this before a line was written. It came back when the mockups
arrived with a picker screen and a Shortcuts screen in them, so the deferral
held for about a day. Everything here landed except the live test.

- [x] ~~Replace steps 2 and 3 of page 4 with final copy~~ — moot, that page is
      gone
- [x] Extract `ShortcutSetupGuide` from `AppSetupView`, with a `Chrome` enum:
      the two hosts differ (bare full-screen step vs. a sheet that already has
      a navigation bar), and drawn identically the sheet got two stacked titles
- [x] Build out the guided content: three steps naming the automation's exact
      ingredients, and the Automations-tab deep link
- [x] Render it from `AppSetupView` (keeping untrack and "Set up later") and
      from the onboarding setup step
- [ ] Add the live-test step, polling `AutomationVerification.hasFired` — the
      one deferral that stuck, and the reason the filename box is still `[_]`
- [ ] Present the live-test reflection **from the onboarding host**, so it
      stacks above the flow. The root is already built for this: the reflection
      cover lives outside the onboarding/home branch precisely so a real
      intercept can appear above the flow
- [x] ~~Embed `TrackedAppsView` for the pick step~~ — **`OnboardingPickerView`
      instead**, a five-app shortlist read out of `SchemeRegistry`. The
      220-app catalog with its search field and A-Z rail is the screen for
      *managing* mirrors and the wrong one for a first choice
- [x] Add the persisted `String`-backed `Step` machine plus `setupTargetId`,
      and route the CTA into it
- [x] Extract `MirrorCreation` — two screens creating targets meant two
      emitters of `firstTargetAdded`, which is exactly how the deleted 0011
      flow lost half its funnel

**Phase 5 — developer panel and motion**

- [x] Add "Replay Onboarding" to the `#if DEBUG` `Section("Developer")` after
      Pilot Desk
- [x] Decide the 0069 sequencing (rebase after merge, or a local `Motion` shim
      with matching case names) and apply the motion table above
- [x] No hand-written durations anywhere in `Onboarding/`

**Phase 6 — hygiene**

- [x] Run `scripts/gen.sh` after adding files
- [x] Confirm the Mac scheme builds (it compiles all of `AttentionMirror/`)
- [x] No `.borderedProminent`, no bare `.font(.system(…))` outside the pinned
      art fonts. **Colour literals: `OnboardingArt` is now the third file
      allowed to name one**, after `Tokens` and `WrappedPalette` — these are
      illustration colours ("a pretend app tile"), and folding them into the
      semantic palette would invite a real screen to reach for one.
      `Tokens.swift`'s own rule comment says so
- [x] **`forceEveryLaunch` is `false`, and its test is unskipped**

## Built, And What Changed On The Way

The plan above is the plan. Mockups arrived on 2026-08-13 and the screens moved
a long way from it; this is the record of where, and why, so none of it has to
be re-argued from the source.

### The copy

> **Three of these four lines were replaced on 2026-09-02**, along with the
> patterns page's insight pill. This section is the August record and is left
> as written; the live strings are in `OnboardingPage.headline` and
> `PatternsArt.insight`, each carrying its own rationale. What changed and why:
>
> | | August 2026 | Now |
> |---|---|---|
> | 1 | Put a mirror / in front of any app. | *unchanged* |
> | 2 | Reflect for a moment / each time you open it. | Reflect on your impulse / each time you open it. |
> | 3 | Find your patterns. / Even the sneaky ones ;) | Find your / unconscious patterns. |
> | 4 | Your apps. / On your terms. | Keep your apps. / Break your loops. |
>
> The through-line is that the app was simplified to observation only, and the
> deck was still selling the version that reported to you. Page 3's pill said
> "you check the chat 10× more since muting it" — a computed insight this
> product does not produce, since the mirror hands back your own words and
> *you* find the pattern. Page 4's "On your terms" implied control the app
> never offers: nothing is blocked, which a user discovers at their first
> intercept. And four screens introducing Impulse Mirror never said *impulse*,
> so page 2 now names the act the intercept actually asks about.
>
> Page 4's illustration keeps its mechanic and two of its three words:
> `doomscroll` and `dopamine addiction` stay, and `brain rot` became
> `brain fog` — same slot in the escalation, same "brain ___" shape, a phrase
> people use rather than one that dates. The new headline is what repairs the
> drawing's promise: pills bursting on the mirror read as *the app repels threats* under "On
> your terms" and as *your loops breaking* under "Break your loops", so the
> drawing needed a different caption rather than different words. Those three
> also escalate (behavior, mechanism, consequence), which is why they read as
> a set and why replacing them with tidier synonyms made them worse.

Four headlines, two lines each, breaking on the phrase rather than where the
line ran out, all ending in a full stop:

| | |
|---|---|
| 1 | Put a mirror / in front of any app. |
| 2 | Reflect for a moment / each time you open it. |
| 3 | Find your patterns. / Even the sneaky ones ;) |
| 4 | Your apps. / On your terms. |

The original copy ("Your apps unlock a lot of magic", "Embrace the magic. Cut
the crap.", a wordmark line, a "How it works" page) is gone entirely. Two of
the four already carried a full stop and two did not, which is the sort of
thing nobody names but everybody notices.

They are set in **`.amHeadline`**, the intercept prompt's voice. An `.amTitle`
was briefly added between `amDisplay` and `amHeadline` for them and then
deleted: bold at that size read as shouting beside the rest of the app, on the
screen that introduces a product whose whole manner is quiet. The type scale is
back to three sizes.

### One yellow through three drawings

The chosen app's tile is yellow, its reflections are yellow capsules on the next
page, and its patterns are gold on the third. That thread is the palette's only
real idea, and most of the colour work was keeping it legible at night:

- **The gold lifts in the dark and stops short of the tiles.** By day it is a
  saturated 47% lightness; at night 47% is a muddy smear on an 8% ground while
  everything it echoes is pale. It sits at 77%, not at the tiles' 86%, because
  the field dots it is scattered among are bone — and if the caught dots
  converge with the field, the drawing loses its subject. Butter scores 0.15
  against bone where the test demands 0.25; the shipped value scores 0.33.
- **The insight pill is a surface, not a quote.** It was briefly filled with
  the capsules' butter to make it literally the same object as a reflection. It
  tied the pages together and it was too loud: a solid butter block under the
  drawing takes the page, and the pill is a caption. It went back to a dark
  plate — but a *neutral* one, because at 27% saturation the old amber-tinted
  fill bled into the gold outline antialiasing over it and the whole outline
  read orange. The outline is 2.5pt now, matching the lens arc's own
  `stroke-width`, since a hairline reads dimmer than the solid dots beside it
  whatever colour it is set to.

The general lesson, twice: **when a mark looks like the wrong colour, suspect
its weight and its ground before its hex.** A third yellow on a page built
around having one is the failure mode this branch kept walking toward.

### What makes a mirror look like a mirror

Page 1's pane and page 4's disc are the same claim at two sizes, and they ended
up making it differently:

- The **pane** has no fill — the rim and the sheen are the whole thing, so the
  app underneath stays fully visible. It must never read as the app dimming.
- The **disc** has a fill, and it wears only the light. It briefly had the
  pane's rim too; that came off at night first (a bone hairline was the
  brightest thing on the page, pulling the eye to the edge instead of what is
  inside it) and then everywhere. A ring is a drawn edge; what reads as glass
  is light crossing a surface, and having both meant the edge got looked at.

The sheen is one drawing shared by both, with two **profiles**. The pane's is
`.solid`: a flat band with blurred sides, the sheen that was designed and
approved, not to be quietly improved. The disc's is `.feathered` — clear to
peak to clear — because a blurred solid still has a *body*, and at 232pt the eye
tracks a body as an object passing over the drawing rather than as a surface
being glossy. Everything scales with the span, including the blur; the feathered
profile blurs far less, because a gradient that already falls to zero does not
need its edges hidden and stacking the two made the light disappear entirely.

### Timing against the other animation

The closing page bursts a habit pill every 1.8s, and the sheen had to stop
competing with that. Both ends are now derived from the burst curves rather
than measured with a stopwatch:

- `firstBurst` = lead-in + cycle × (contact − entry phase). Every burst after it
  is one `burstSpacing` later.
- The quiet gap is narrower than it looks, because a burst is not over when the
  pill pops: the *next* pill starts fading in 0.17s later. The sweep is centred
  on what is left of it.
- The period is **seven burst intervals**, deliberately a whole multiple, so
  every sweep lands in the same place forever. An earlier version avoided a
  multiple to prevent lockstep — right while the sheen competed with the
  bursts, wrong once it is placed between them.

And the puff moved to the point of contact. It used to throw from the pill's
centre, which for the widest habit is 50pt back from the rim, so the pill broke
against the mirror and the particles appeared somewhere out in the middle of the
capsule.

### Layout, and the two things that kept breaking

Everything vertical is a **fraction of the page height**, because the mockups
are one screen size and the app runs on several. Fixed points read correctly at
402×874 and awkwardly at 375×812, which is the whole reason `OnboardingLayout`
has numbers in it.

Two failures worth not repeating:

1. **Scaling each drawing to fill its band independently inverted the sizes.**
   The short drawings ballooned — page one's tiles came out a third bigger than
   page four's, which are meant to be smaller. All four scale against one shared
   `artReference`, capped at 1:1.
2. **Hand-written design sizes drift out of step with the drawings and crop
   them.** Three of the four are now asked for rather than restated:
   `AppTileGrid.defaultSpan`, `PatternsArt.designSize`, `OnYourTermsArt.designSize`.
   The one exception is the patterns page's *width*, which is the pill's, and
   the pill is as wide as its sentence renders in SF Rounded — measurable only
   at runtime, so it stays a constant with a test around it.

The recurring root cause across the whole branch was **one value written down
twice**: a stale burst-delay array, a VoiceOver label typed out by hand, a near
miss on the gold, and two tests that validated a copy nothing drew from. Most of
the fixes were deleting the second copy.

## Validation Checklist

Checked = proven by the suite. Unchecked = needs a device or an eye, which is
the device pass this branch is waiting on. The visual items were largely
validated by iteration on hardware (2026-08-13 to 08-16) but are left open:
that was iteration, not a checklist run.

**The gate**

- [ ] Fresh install, no Mirrors, flag unset → onboarding presents on the first
      frame, with no flash of the home empty state
- [ ] Complete the flow → relaunch → home, no onboarding
- [x] Clear `firstRun.completed` only, with Mirrors present → home, no
      onboarding (the data signal wins)
- [x] Clear everything, with Mirrors present → home, no onboarding
- [x] Mid-flow, with the Mirror already created → onboarding **resumes** rather
      than being swallowed by its own Target (signal 2, the one that was not in
      the plan)
- [x] Someone who finished without creating a Mirror is not onboarded again
- [ ] Settings › Developer › Replay Onboarding → the flow re-enters
      immediately, without a relaunch, and Settings dismisses behind it
- [ ] `-previewOnboarding` presents the flow with `forceEveryLaunch = false`
- [x] `forceEveryLaunch` is `false`, its test is unskipped, and turning it on
      fails the suite
- [x] The rewind fires only under an override, so a real user returning from
      Shortcuts keeps their place

**The carousel**

- [ ] Swipe forward and back across all four pages; dots track; only page 4
      shows the capsule, and it rises rather than fades
- [ ] Kill the app mid-carousel, relaunch → resumes at page 1 of the carousel
- [x] Every drawing fits its band at every device size from the mini up, with
      the shared scale capped at 1:1
- [x] Every quote fits its box **including its swing**, and the reflect drawing
      does not overlap itself
- [ ] Dark mode: all four pages on the night palette
- [ ] Dynamic Type at XXL → no clipping; at an accessibility size the fallback
      replaces the carousel and exposes the CTA
- [ ] VoiceOver: each page announces its copy as one sentence (not broken at
      the authored line break); the dots are silent; the CTA is labelled
- [ ] Reduce Motion on → every ambient loop stops, and the pane, the mic and
      the disc all render their resting frames rather than blank
- [ ] Nothing in the flow reads as celebratory (0069's own validation item)

**The motion**

- [x] The pane's sheen repeats and is absent most of the time
- [x] The disc's sheen sweeps through the quiet between two bursts, and its
      period is a whole number of burst intervals so it stays there
- [x] Each habit is tangent to the circle at the instant it bursts, checked by
      walking the capsule's outline rather than re-running the code's own
      formula
- [x] The puff happens at the point of contact, not at the pill's centre
- [x] The gold stays in the tiles' hue family and clear of the field dots, in
      **both** appearances

**The rest**

- [ ] An upgraded device (pre-0072 build installed first) has no `onboarding.*`
      keys left after one launch
- [x] macOS build: onboarding never presents, and the target still compiles
- [ ] `onboardingCompleted` fires once on the one exit, never twice
- [x] `firstTargetAdded` has exactly one emitter, `MirrorCreation.track`, and
      re-tracking an untracked app reuses its row rather than inserting a
      second one beside it
- [x] Full suite green, including `StoredValueTests` and `MigrationTests`

## References

**In this repository**

- [0011 — Onboarding Flow](0011_[x]_ONBOARDING_FLOW.md) — the research this
  keeps and the implementation it deletes
- [0031 — Per-App Automations And Unique Links](0031_[x]_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md)
  — the one-setup-surface rule that decides option D
- [0059 — Catalog-Only App Tracking](0059_[_]_CATALOG_ONLY_APP_TRACKING.md) —
  where the `firstTargetAdded` funnel event lives now
- [0060 — One Surface, A Design System And Dark Mode](0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md)
  — tokens, type scale, `ActionStack`
- [0065 — iCloud Sync](0065_[_]_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md) — the
  per-device-latch rules the gate is written against
- [0066 — Launch Scope Simplification](0066_[x]_LAUNCH_SCOPE_SIMPLIFICATION.md)
  — the Developer section, and the Mac-compiles-everything trap
- [0067 — Per-App Pause](0067_[_]_PER_APP_PAUSE.md) — the Title Case rule for
  `PrimaryAction` titles
- 0069 — The Polish Pass: Motion And Craft (on
  `claude/animation-design-system-9bf260`, unmerged) — `Motion.*`, the closed
  moments list, and the ruled-out list this flow's motion obeys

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
