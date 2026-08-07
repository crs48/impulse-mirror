# The Polish Pass: Motion And Craft

> **Renumbered twice — 0066 → 0067 → 0068** (2026-08-07). `main` landed
> `0066_[x]_LAUNCH_SCOPE_SIMPLIFICATION.md` and then
> `0067_[_]_PER_APP_PAUSE.md` while this branch was open, taking each number in
> turn. Every in-code `0068` comment refers to this document; `0066` and `0067`
> comments in the same files belong to those two.
>
> **What the merge changed here.** Launch scope parked the Safari extension and
> the site mirrors, scoped the journal per mirror, and ran a copy/title pass of
> its own. None of it contradicts this document — the two passes are
> complementary, and the overlapping files were reconciled onto main's newer
> structure. Two consequences worth knowing: `SafariSetupView` is a parked
> screen, so its de-spinnered state is not on any shipping path today; and the
> `TrackedAppsView` plus-glyph this document's Tier 0 would have restyled was
> deleted outright by 0066, which is the better answer.

> **Status:** phases 1-5 implemented (2026-08-07); phases 6-7 deferred, so the
> filename box stays `[_]`.
>
> **What shipped:** the whole of Tier 0 (one button vocabulary, one typeface,
> the sand decision, `EmptyState`, both spinners), the whole motion floor
> (`Motion.swift`, press response, real Reduce Motion, declarative haptics), the
> numeric rolls, the one honest symbol effect, and the content-appear on the dot
> plot and both mirror charts.
>
> **What did not, and why:** phase 6's moments and phase 7's glass. Phase 6
> carries a structural risk the doc flags — the home→mirror zoom holds both
> views on screen longer than a push, and the home already dodges a parent/child
> `@Query` hang by fetching by hand — which wants a device spike before it is
> built on. Phase 7 was always conditional. The eleven unchecked validation
> items are the ones that need a device in a hand; the eight checked ones were
> provable from the suite.
> **Ask:** "I want the app to feel fresher, faster, spiffier." Clarified:
> *"modern and fast and thoughtful, kind of like Claude. Not necessarily
> confetti. Just a polished app rather than a basement hack."*

## Problem Statement

The first version of this exploration read "spiffier" as a motion problem and
proposed a motion system. That was half an answer. The clarified bar —
**polished, not assembled** — is only partly about animation. It is mostly about
whether every surface looks like it came from the same hand.

Here is the frame that reframed the whole document. This is what a brand-new
user sees the first time they open Attention Mirror, on the home screen
(`TargetsListView.swift:256-264`):

- The **ground** is `Tokens.surface` — a warm off-white paper, chosen and
  defended in 0060 with three paragraphs of reasoning.
- On it sits a stock `ContentUnavailableView` with a stock SF Symbol.
- Its call to action is `Button("Add an app") { }.buttonStyle(.borderedProminent)`
  — a **system blue filled capsule**, in SF Pro, on a screen whose entire
  typeface is SF Rounded and whose entire palette is ink and sand.

Three design languages in one frame, and the user's very first tap lands on the
one that came free with the SDK. Twelve feet away it looks fine. Up close it is
exactly the tell the ask is naming: the app *was* designed, and then the parts
nobody stopped to look at were assembled.

No amount of animation fixes that frame. Animating a stock blue button on a
custom paper ground makes the mismatch *more* legible, not less. So the work
splits, and the order matters:

1. **Consistency** — one button vocabulary, one typeface, no stray accent,
   no stock control ever standing next to a designed one. This is the bulk of
   the "basement hack" feeling and it involves almost no new code, only
   deletion and substitution.
2. **Motion** — the design system tokenizes colour, type, space, and elevation,
   but not time. Sixteen animation call sites in three of ~43 view files, four
   indistinguishable magic durations, and press feedback nowhere.
3. **Moments** — the small number of places that earn a deliberate one-off.

Tier 1 is where the "modern and thoughtful" lives. Tier 2 is where "fast"
lives — not real speed (nothing here is slow) but *perceived* speed: a value
that swaps with no transition reads as a redraw, and a button that does not move
under a finger reads as a hang.

## Executive Summary

**Recommendation: run the polish pass in three tiers, in dependency order.
Consistency first, because motion applied to an inconsistent base amplifies the
inconsistency.**

**Tier 0 — Consistency (biggest perceived win, least new code)**

| Gap | Scale | Fix |
| --- | --- | --- |
| Two primary-button vocabularies | 10 `.borderedProminent` / `.bordered` sites, including the first-run empty state, both lock screens, and the setup flow | Route every one through `PrimaryAction` / `SecondaryAction` |
| Two typefaces | 90 non-token `.font()` sites; **22 in shipping screens render SF Pro beside the app's SF Rounded** | Extend the `.am*` scale by 2-3 styles, then sweep |
| Undecided accent | 9 `Color.accentColor` sites = system blue, while the intercept explicitly sets `.tint(Tokens.textPrimary)` with the comment "no accent" | **Decided:** no accent hue at all. Ink for emphasis, sand for the one standing alert. |
| Stock empty/lock states | 7 `ContentUnavailableView` | One `EmptyState` design-system component |
| Spinners | 2 | Replace the transcription spinner with progressive text |

**Tier 1 — Motion defaults** (a `Motion` token family + one modifier, wired into
the existing components so every screen inherits them): press response on every
action, numeric roll on every count, SF Symbol effect verbs, tokenized haptics,
content-appear on charts.

**Tier 2 — Moments** (three, closed list): the intercept's save morph, the home
row → mirror zoom on iOS 18+, and the weekly review's arrival.

Ruled out on taste, not on principle: `.bouncy` springs, looping or ambient
motion, parallax, animated splash, streak celebrations, confetti. Restraint here
is not austerity — it is the same choice that makes a well-made app feel
confident rather than eager.

## What "Polished Like Claude" Decomposes Into

The reference is useful precisely because it is not a flashy app. Naming the
properties makes them checkable rather than a vibe:

1. **One vocabulary, used everywhere.** A stock control never appears beside a
   designed one. Every button in the product is recognisably the same family.
2. **Instant acknowledgment of touch.** Nothing waits for the next screen to
   tell you the tap registered.
3. **Content arrives; it does not pop.** Progressive disclosure over spinners.
   A spinner is an admission that the app has nothing better to say.
4. **Type is a system, not a per-view choice.** One typeface, a small closed
   set of sizes, applied without exception.
5. **Motion confirms causality.** You see the thing you caused change into what
   it became. You do not see decoration.
6. **Restraint reads as confidence.** The polish is in what is consistent, not
   in what is impressive.

Measured against that list, this app currently passes on (6), partially passes
on (5), and fails on (1), (2), (3), and (4). Notably, four of the six are Tier 0
consistency items and only one is the motion system I originally proposed.

## Current State In The Repository

### The craft gap

#### Two primary buttons

`DesignSystem/ActionStack.swift` defines the app's primary action: a solid ink
capsule, `Tokens.primaryHeight` tall, in `.amAction`. It is beautiful and it is
used on the intercept and nowhere else that matters. Alongside it, ten sites
still render the system's:

| File | Line | What it is |
| --- | --- | --- |
| `Targets/TargetsListView.swift` | 262 | **"Add an app"** — the first-run empty state, the first button a new user ever sees |
| `Mirror/MirrorView.swift` | 165 | "Unlock" on the app-lock screen |
| `Wrapped/WrappedReviewView.swift` | 98 | "Unlock" on the review's lock screen |
| `Help/AppSetupView.swift` | 48 | "Open Shortcuts" — the core setup action |
| `Onboarding/OnboardingFlow.swift` | 79, 131, 244 | Three of the five onboarding steps |
| `Journal/JournalsListView.swift` | 46 | The journal's empty state |
| `Reflection/ReflectionContainer.swift` | 64 | "Close" on the missing-target fallback |
| `Targets/PausedBanner.swift` | 23 | "Resume reflections" (`.bordered`) |

Every one of these is system blue with a system corner radius, sitting on
`Tokens.surface`. The two lock screens are the sharpest case: the app-lock
feature is a *privacy promise*, and the screen that makes it looks like an
unfinished dialog.

#### Two typefaces

`Tokens.swift:134-147` defines the type scale as six `.rounded` styles. Against
that, **90 `.font()` call sites in `AttentionMirror/` name something other than
an `.am*` token.** Many are legitimate (pinned hero glyph sizes, the wrapped
costume's pinned display type, monospaced debug output). The problem subset is
the one that renders a *different typeface*:

| File | Non-rounded system text styles |
| --- | --- |
| `Review/ModelLabView.swift` | 22 |
| `Help/DiagnosticsView.swift` | 20 |
| `Targets/TrackedSitesView.swift` | 3 |
| `Targets/TrackedAppsView.swift` | 3 |
| `Review/PaywallView.swift` | 3 |
| `Settings/SettingsView.swift` | 2 |
| `Onboarding/OnboardingFlow.swift` | 2 |
| `Journal/JournalsListView.swift` | 2 |
| 7 more shipping views | 1 each |

The first two are internal tools (the model lab and diagnostics) and can be
deprioritised honestly. That leaves **22 sites across 13 shipping screens**
rendering SF Pro directly beside SF Rounded. `PaywallView` having three of them
is the one that costs money.

The gap is partly the scale's fault: `.am*` has no `footnote` and no `caption2`,
so a developer needing small secondary text has nowhere to land and reaches for
`.footnote`. Two more tokens would close most of it.

#### The accent question, still open

0060 has a section titled *"The accent question (must be decided before dark
mode)"*. Dark mode shipped. The question did not get decided. Current state:

- The intercept sets `.tint(Tokens.textPrimary)` with the explicit comment
  `// no accent — ink + sand carry everything`
  (`QuickReflectionView.swift:78`).
- Nine other sites use `Color.accentColor`, which with no asset override is
  **system blue**: `PausedBanner.swift:15,29`, `TrackedAppsView.swift:200-201`,
  `TrackedSitesView.swift:34,64`, `SafariSetupView.swift:92-93`,
  `WebReflectionView.swift:38`, `MirrorView.swift:302`.
- `TargetsListView.swift:411` fills the unviewed-review dot with `.tint`.

So the app is deliberately grayscale on the screen its designer looked at, and
accidentally system blue everywhere else. Blue is the one hue that fights a warm
paper-and-sand palette hardest.

#### Stock empty and lock states

Seven `ContentUnavailableView` sites. It is a good API and on a `List`-based
utility screen it is the right call. On the canvas screens — the home's empty
state, both lock screens — it lands as a grey system illustration on designed
paper, with no token typography and no token spacing.

#### Two spinners

`QuickReflectionView.swift:257` shows a bare `ProgressView()` while transcribing,
on the most-seen screen in the product. `SafariSetupView.swift:80` shows another.
The transcription one is the costly one: the user has just spoken, and the app
answers with an indeterminate spinner and the word "Transcribing…".

### The motion gap

There are **16 animation call sites across 3 of ~43 view files**. That is the
whole inventory:

| File | Line | What |
| --- | --- | --- |
| `Onboarding/OnboardingFlow.swift` | 17 | `.animation(.snappy, value:)` — the only bare `.snappy` (0.5s), and it ignores Reduce Motion |
| `Reflection/QuickReflectionView.swift` | 255, 259, 442 | `.transition(.opacity)` |
| | 265, 339 | `.snappy(duration: 0.24)` |
| | 266, 267, 335, 336 | `.snappy(duration: 0.2)` |
| | 356 | `.transition(.scale(scale: 0.6).combined(with: .opacity))` |
| | 443 | `.snappy(duration: 0.22)` |
| | 504, 555 | `withAnimation(.snappy(duration: 0.28))` |
| | 703 | `.linear(duration: 0.06)` on the waveform |
| `Wrapped/WrappedReviewView.swift` | 131-135 | `.scrollTransition` scale 0.94 + opacity 0.7 |
| | 166 | `.easeInOut(duration: 0.2)` on the page dots |

Four things fall out:

1. **Four near-identical magic durations** — `0.2`, `0.22`, `0.24`, `0.28`. A
   40% spread no one can perceive as intentional. Exactly the state colour was
   in before 0060.
2. **Reduce Motion is effectively unimplemented.** `accessibilityReduceMotion`
   has **one** reader in the entire codebase (`QuickReflectionView.swift:20`),
   the ternary is hand-written nine times in that file, and three sites ignore
   the setting outright. 0005's checklist item ("With Reduce Motion on, button
   morphs become cross-fades") is enforced nowhere.
3. **`DesignSystem/` contains zero animation.** All 706 lines are static.
4. **No number in the app animates**, in a product whose central UI element is
   by explicit design "a sentence with a number in it"
   (`StatHeadline.swift` doc comment).

#### The press-feedback hole

```
19  .buttonStyle(.plain)
10  .buttonStyle(.borderedProminent) / .bordered
```

The 19 `.plain` sites span eight files and cover every custom interaction in the
product. `.plain` was correct in 0060 (it strips the accent tint that would
fight the token palette) but it strips the pressed state too, and nothing
replaced it. `PrimaryAction` fills a `Capsule` with `Tokens.textPrimary` and
hands it to `.plain`: **pressing it changes nothing at all** until the next
screen appears.

Of everything in this document, this is the item I would ship first even if
nothing else lands. It is not decoration; a control that does not acknowledge
touch is a control people press twice.

### The constraints anything here must respect

- **Deployment floors** (`project.yml:4-8`): iOS 17.0, macOS 14.0. Better news
  than it looks: `Animation.snappy/.smooth`, `.symbolEffect`,
  `.sensoryFeedback`, `.contentTransition(.numericText(value:))`,
  `.scrollTransition`, `.phaseAnimator`, and `.keyframeAnimator` are **all
  iOS 17 / macOS 14**. The entire motion tier lands with no availability check.
  Only the zoom transition (iOS 18 / macOS 15) and Liquid Glass morphing (26)
  need gating, and `GlassControl.swift:29` already shows the house pattern.
- **Snapshot goldens** (`AttentionMirrorTests/ComponentSnapshotTests.swift`).
  Components render through a real `UIHostingController` in a real `UIWindow`,
  laid out with `layoutIfNeeded()`, captured synchronously in both appearances
  at ≤4 per-channel delta and ≤0.05% of pixels. **Motion that starts on
  `onAppear` and is still running at capture time makes a golden
  nondeterministic.** This is the hardest constraint in the document and it
  shapes the design: state-driven transitions are safe (no state changes during
  a snapshot), appear-driven ones are not.
- **Tier 0 will move a lot of pixels.** Replacing stock buttons and fonts
  changes rendered output on nearly every screen the suite covers. Goldens get
  re-recorded once, deliberately, with the diff reviewed by eye.
- **The Mac target** shares these views. `.sensoryFeedback` compiles on
  macOS 14 and no-ops without haptic hardware, which is why it is the right
  replacement for the two UIKit generators (`QuickReflectionView.swift:501-503`,
  `SectionIndexBar.swift:36`).
- **The intercept is a latency path.** `QuickReflectionView` is presented by a
  `fullScreenCover` at the app root (`AttentionMirrorApp.swift:263`) after a
  Shortcuts automation cold-starts the app. Motion there must be *reactive* — a
  response to a tap already made — never *introductory*. Nothing may gate the
  first frame.
- **The wrapped review is exempt from the token system by decree** (0060,
  `WrappedCardFace.swift`). Motion it gets lives with the costume.

### The prior art already in the docs

Motion has been specified in this repo three times and implemented approximately
zero times: **0005** (`[x]`) established the Reduce Motion litmus tests and the
"no copy or animation reads as judgmental" rule; **0021 / 0022 / 0023** designed
`.bouncy` relayout and `glassEffectID` morphing for a composer UI that no longer
exists; **0018** specified `.sensoryFeedback` on record start/stop. The pattern:
motion gets designed inside a feature exploration, the feature gets rebuilt, and
the motion thinking goes with it. That is the argument for the design system
rather than a screen.

## External Research

### The consistency half

Apple deliberately does not ship a token repo; the HIG plus SF Symbols and the
UI kits are the system
([Apple Design System breakdown](https://superdesign.dev/blog/apple-design-system)).
That cuts both ways: adopting stock controls *is* a legitimate design choice and
costs nothing when a screen is wholly system-shaped. It becomes a defect only
when a stock control shares a frame with a custom one — which is precisely the
failure mode catalogued above, and precisely why the fix is "route them through
the existing components" rather than "design more components".

### Spinners versus progressive content

The research is consistent and directly relevant to the transcription spinner:
users perceive skeleton- or content-loaded screens as faster than
spinner-loaded ones **even when actual load time is identical**, because a
spinner conveys no advancement — every second looks like the last — while
progressive content gives a sense of movement
([LogRocket on skeleton screens](https://blog.logrocket.com/ux-design/skeleton-loading-screen-design/),
[Skeleton screens vs loading spinners](https://www.onething.design/post/skeleton-screens-vs-loading-spinners),
[The effect of skeleton screens (study)](https://www.researchgate.net/publication/326858669_The_effect_of_skeleton_screens_Users'_perception_of_speed_and_ease_of_navigation)).
The stated exception is short blocking actions — saving, authenticating — where
a spinner is fine. Transcription is not that: it is content arriving.

### SwiftUI's spring vocabulary (iOS 17+)

Three named springs on one physical spectrum: **`.smooth`** (critically damped,
no overshoot), **`.snappy`** (slight bounce, quick — Apple's recommendation for
responsive UI), **`.bouncy`** (visible oscillation, playful). Each takes
`duration:` and `extraBounce:`; `.spring(duration:bounce:)` exposes the raw
parameters. WWDC23's guidance is that smooth or snappy is right most of the time
([Animate with springs](https://wwdcnotes.com/documentation/wwdc23-10158-animate-with-springs/),
[Understanding Spring Animations](https://www.createwithswift.com/understanding-spring-animations-in-swiftui/)).

### Motion tokens as design-system practice

Mature systems tokenize motion as **durations and easings**, scaling duration
with the size of the change: larger distance ⇒ longer duration
([Carbon](https://carbondesignsystem.com/elements/motion/overview/),
[Material 3 easing and duration tokens](https://m3.material.io/styles/motion/easing-and-duration/tokens-specs),
[Hopper core motion tokens](https://hopper.workleap.design/tokens/core/motion)).
With springs, duration and curve are not independent, so a SwiftUI motion token
is one named `Animation` — simpler than the CSS-era matrix, and the same shape
as `Tokens.swift` naming semantic colours rather than a colour × opacity grid.

### SF Symbol effects as shared vocabulary

The argument for `.symbolEffect` is not that it looks nice but that it is **the
platform's verb set**: `.bounce` = confirmation, `.replace` = state toggle,
`.variableColor` = live signal, `.pulse` = ongoing. Users read these identically
across every Apple app, so correct use is free nativeness and incorrect use is
worse than none
([WWDC23](https://developer.apple.com/videos/play/wwdc2023/10258/),
[Symbol Effects vocabulary](https://blakecrosley.com/blog/symbol-effects-vocabulary)).
The effect must sit on the `Image`, not a wrapping `Button` or `HStack`.

### Numeric content transitions

`.contentTransition(.numericText(value:))` inside a `withAnimation` rolls only
the digits that changed while separators and units hold still; pair with
`.monospacedDigit()` to stop column jitter
([contentTransition guide](https://swiftcrafted.dev/article/swiftui-contenttransition-ios-26-text-numeric-symbol)).
Highest perceived-freshness per line of code available, and the correct
treatment for a product whose headline is a sentence with a number in it.

### Sensory feedback, zoom, and glass

`.sensoryFeedback(_:trigger:)` (iOS 17 / macOS 14) is declarative and
cross-platform, so it can live in a component rather than a `#if os(iOS)` block
([Use Your Loaf](https://useyourloaf.com/blog/swiftui-sensory-feedback/)).
`.matchedTransitionSource` + `.navigationTransition(.zoom)` (iOS 18) gives the
Photos-style zoom across pushes and sheets, far less fragile than
`matchedGeometryEffect`; below 18 the modifiers are simply absent and the
default push runs
([createwithswift](https://www.createwithswift.com/using-the-zoom-navigation-transition-in-swiftui/)).
`GlassEffectContainer` + `.glassEffectID` (26) morphs glass shapes inside a
`withAnimation`
([glassEffectID](https://serialcoder.dev/text-tutorials/swiftui/transforming-glass-views-with-the-glasseffectid-modifier-in-swiftui/)).

### The performance pitfall to design around

`.transaction` and unscoped implicit `.animation` on a **container** propagate
through the whole subtree at a cost proportional to depth. Guidance is to attach
implicit animation at the **leaf**, scoped with `value:`
([Transactions and Animations](https://www.objc.io/blog/2021/11/25/transactions-and-animations/),
[Mastering Transaction](https://fatbobman.com/en/posts/mastering-transaction/),
[Optimize SwiftUI performance, WWDC25](https://dev.to/arshtechpro/wwdc-2025-optimize-swiftui-performance-with-instruments-4o4j)).
`QuickReflectionView.swift:265-267` and `:335-339` already violate this with six
`.animation(_:value:)` on two container nodes. Shallow enough to work today,
wrong shape to copy into a design system.

## Key Findings

1. **The "basement hack" feeling is mostly a consistency problem, not a motion
   problem.** Four of the six properties that make an app read as polished are
   consistency properties, and this app fails all four.
2. **The first button a new user presses is a stock blue system capsule inside
   a stock empty state, on a bespoke paper ground.** Ten such sites, including
   both lock screens and the core setup action.
3. **The app ships two typefaces.** 22 shipping-view sites render SF Pro beside
   the SF Rounded that `Tokens.swift` declares as the app typeface. The type
   scale's own gaps (no footnote, no caption2) are part of the cause.
4. **The accent question 0060 called blocking was never answered**, leaving
   system blue in nine places and a deliberate no-accent policy in one.
5. **Motion is the one design dimension 0060 left untokenized**, evidenced by
   four indistinguishable durations in the 0.2-0.28 band.
6. **Reduce Motion is effectively unimplemented** — one reader, nine hand-rolled
   ternaries, three sites that miss entirely.
7. **Press feedback is the single highest-leverage motion fix**: 19 `.plain`
   sites with no pressed state, fixed by one `ButtonStyle` that touches no
   screen logic.
8. **The iOS 17 floor is not a constraint.** Everything in the motion tier is
   available on both floors; only zoom and glass morph need gates.
9. **Numbers are the product and none of them animate.**
10. **The snapshot suite is the real engineering constraint**, and it argues for
    value-keyed motion over appear-keyed motion regardless of taste.
11. **Order matters.** Motion on an inconsistent base makes the inconsistency
    more visible. Tier 0 is a prerequisite, not a parallel track.

## Options And Tradeoffs

### A. How far Tier 0 goes

| Option | Pros | Cons |
| --- | --- | --- |
| **A1. Buttons and fonts only** | Smallest diff; fixes the loudest tells | Leaves stock empty/lock states and the accent question |
| **A2. Buttons, fonts, accent, and an `EmptyState` component** (recommended) | Closes every "two languages in one frame" case on canvas screens | Re-records most goldens; needs one visual-identity decision from Ananta |
| **A3. Full re-skin including the utility `Form`/`List` screens** | Total consistency | Directly contradicts 0060 phase 4, which decided on purpose that utility screens *should* look like system screens and inherit only the ground |

**A2.** A3 is not a tradeoff, it is a regression — 0060 already argued this and
`utilityGround()` exists to encode the answer.

### B. The accent decision

| Option | What it means | Verdict |
| --- | --- | --- |
| **B1. Ink is the accent** | `Tokens.textPrimary` everywhere `.accentColor` is used today; the app is fully grayscale outside the wrapped costume | Most consistent with the intercept's stated policy; but the paused banner needs to read as *loud*, and ink cannot do loud |
| **B2. A new warm hue** | An amber in the paper/sand family carries the alerting affordances | Rejected on identity grounds: amber is Claude's, and the point is to look like ourselves |
| **B3. Sand carries it** (**DECIDED**, Ananta, 2026-08-07) | `Tokens.chip` (`#ECE5D8`) fills the paused banner in both appearances, exactly as it fills the mic disc; ink carries every other emphasis | No new colour anywhere in the app. Sand is already the "lit object" token and already ships an on-colour (`onChip`). |
| **B4. Keep system blue** | Zero work | Blue is the hue that fights a warm palette hardest, and it is the reason the app currently reads as two apps |

**B3, with one measured caveat recorded rather than argued.** Sand against the
light ground (`paper50` `#FBFAF7`) is a **1.2:1** luminance contrast — the
banner is a soft presence by day rather than a loud one. Against the night
ground it is **14.4:1** and unmissable. Ananta reviewed both renderings and
chose sand as-is on the strength of how it looks; deepening the daytime value
later is a one-line change to a single token, which is why "try it and see" is
a cheap bet here.

Two consequences follow and are not optional:

- **A hairline gives sand its edge back without touching the fill.** A 1px
  `Tokens.divider` border on the banner defines the shape in daylight while the
  colour stays exactly `#ECE5D8`. This is the cheapest way to buy back the
  contrast the measurement gives up.
- **The unviewed-review dot cannot be sand.** At 9pt a 1.2:1 mark is not a
  quiet signal, it is an absent one, and the dot's entire job is to be noticed.
  It takes `Tokens.textPrimary` (ink by day, bone by night). The rule that
  falls out is worth keeping: **sand for large filled areas, ink for small
  marks.**

If the daytime banner turns out to read as too quiet on device, the fix is
`sand400 = #D2C098` for the light side only, keeping `#ECE5D8` at night. That
value is measured at 1.7:1 against the ground with 9.4:1 for ink text on it,
so it is known-good and pre-approved as the fallback.

### C. Where the motion tokens live

**Recommended: a new `DesignSystem/Motion.swift`.** `Tokens.swift` is a values
file with a strong identity about colour; the motion tokens are inseparable from
the modifier and the `ButtonStyle` that apply them, and `DesignSystem/` is
already a folder of small single-purpose files (`Card`, `AppRow`, `DotPlot`,
`GlassControl` are each their own).

### D. How Reduce Motion is honored

| Option | Verdict |
| --- | --- |
| **D1. Ternary at each call site** (today) | 9 copies, 3 misses, unenforceable |
| **D2. A `.motion(_:value:)` modifier that folds the check in** (recommended) | Impossible to forget; one place to change policy; call sites get *shorter* than today's |
| **D3. Global environment override** | Fights SwiftUI; unreadable at the point of use |

**D2**, keeping a direct `reduceMotion` read available for the two places that
need a genuine *substitution* rather than removal (the wrapped carousel's
scroll transition, and glass morphing on 26+) — which is 0005's stated rule.

### E. How much motion overall

| Option | Verdict |
| --- | --- |
| **E1. Press feedback only** | Under-delivers; the app still looks like a mockup |
| **E2. System-vocabulary defaults + a closed one-off list** (recommended) | Every effect is one Apple already taught the user to read. Feels native and considered without a maintenance burden. |
| **E3. Signature motion — custom springs, staggered entrances, hero morphs everywhere** | Fights the brand, fights Reduce Motion, fights the snapshot suite, and adds ongoing cost to a two-person project |

**E2.** The best "polished" for this app is *indistinguishable from a
first-party Apple app*, not *distinctive*.

## Recommendation

### The dependency order

```mermaid
flowchart TD
    subgraph T0["Tier 0 — Consistency (prerequisite)"]
        C1["One button vocabulary<br/>10 stock sites → PrimaryAction / SecondaryAction"]
        C2["One typeface<br/>+2 type tokens, sweep 22 shipping sites"]
        C3["No accent hue<br/>ink for emphasis, sand for the alert"]
        C4["EmptyState component<br/>replaces stock ContentUnavailableView on canvas"]
        C5["Kill the spinners<br/>transcription becomes progressive"]
    end
    subgraph T1["Tier 1 — Motion defaults (inherited, no opt-in)"]
        M1["PressableButtonStyle"]
        M2["numericText on every count"]
        M3["symbolEffect verbs"]
        M4["sensoryFeedback tokens"]
        M5["content-appear on charts"]
    end
    subgraph T2["Tier 2 — Moments (three, closed)"]
        O1["Intercept save morph"]
        O2["Home row → mirror zoom (18+)"]
        O3["Weekly review arrival"]
    end
    NO["Ruled out: bouncy · looping/ambient · parallax<br/>animated splash · streaks · confetti"]

    T0 -->|"motion on an inconsistent base<br/>amplifies the inconsistency"| T1
    T1 --> T2
    style T0 fill:#e3f2fd,stroke:#1565c0
    style T1 fill:#e8f5e9,stroke:#2e7d32
    style T2 fill:#fff8e1,stroke:#f9a825
    style NO fill:#ffebee,stroke:#c62828
```

### The frame that has to change first

```mermaid
flowchart LR
    subgraph BEFORE["Today — first run"]
        B1["Tokens.surface paper ground"]
        B2["stock ContentUnavailableView<br/>grey SF Symbol, SF Pro"]
        B3["system blue .borderedProminent"]
        B1 --- B2 --- B3
    end
    subgraph AFTER["After Tier 0"]
        A1["Tokens.surface paper ground"]
        A2["EmptyState<br/>.amHeadline + .amBody, token spacing"]
        A3["PrimaryAction ink capsule<br/>same pixels as every other screen"]
        A1 --- A2 --- A3
    end
    BEFORE ==>|"3 design languages → 1"| AFTER
    style BEFORE fill:#ffebee,stroke:#c62828
    style AFTER fill:#e8f5e9,stroke:#2e7d32
```

### The motion token set

Five names. Each is a *meaning*, exactly as `Tokens.surface` is a meaning and
not a hex value:

| Token | Value | Means |
| --- | --- | --- |
| `Motion.instant` | `.smooth(duration: 0.12)` | Press states, focus. Below the threshold where it reads as animation. |
| `Motion.response` | `.snappy(duration: 0.22)` | The app answering a tap. Replaces the 0.2 / 0.22 / 0.24 cluster. |
| `Motion.transition` | `.smooth(duration: 0.3)` | One state of a screen becoming another. Replaces the 0.28 pair. |
| `Motion.content` | `.smooth(duration: 0.45)` | Data arriving. The slowest, because it is the one motion the user *watches* rather than causes. |
| `Motion.live` | `.linear(duration: 0.06)` | Frame-rate tracking of a live signal. One caller: `RecordingWave`. |

Duration scales with the size of the change, per the design-system literature.
Curve follows meaning: `.snappy` only where the user caused it this instant,
`.smooth` everywhere else, `.bouncy` nowhere. Haptics get three names on the
same principle: `Feedback.committed`, `.picked`, `.toggled`.

### What the intercept becomes

The most-seen screen in the product, and where Tier 2 earns its keep. Today,
saving cross-fades the entire prompt block out and the confirmation block in
(`QuickReflectionView.swift:69-75`, `:504`). But they are the *same slot* saying
two things, and `ActionStack` already guarantees the buttons below do not move.

```mermaid
stateDiagram-v2
    [*] --> Main: cover presents (NO entrance animation — latency path)
    Main --> Typing: keyboard toggle / tap
    Typing --> Main: keyboard down, no words
    Main --> Recording: mic tap
    Recording --> Transcribing: ✓ confirm
    Recording --> Main: ✕ discard
    Transcribing --> Typing: text lands in the field
    Typing --> Saved: Save reflection
    Main --> Saved: Skip → open fails
    Saved --> [*]: Open app / See mirror / ✕

    note right of Main
        Motion.response on isMain
        symbolEffect .bounce on the mic at record start
        Feedback.toggled
    end note
    note right of Transcribing
        NO spinner: words arrive into the field
        Feedback.toggled on stop
    end note
    note right of Saved
        Motion.transition, ONE morph not two fades
        numericText rolls the reach count in
        Feedback.committed (replaces the UIKit generator)
    end note
```

### How a value change flows

```mermaid
sequenceDiagram
    participant U as User
    participant Q as QuickReflectionView
    participant DB as SwiftData
    participant H as Home (TargetsListView)
    participant DS as Design system

    U->>Q: taps "Save reflection"
    Q->>DS: PressableButtonStyle — capsule gives, 0.12s
    Q->>DS: Feedback.committed (immediate, before any await)
    Q->>DB: saveContent() + countReachesToday()
    Q->>Q: withAnimation(Motion.transition) { saved = true }
    Note over Q: prompt slot becomes confirmation slot;<br/>ActionStack keeps the capsule on the same pixels
    Q->>DS: StatHeadline rolls "3" → "4" via numericText
    U->>Q: taps "Open Reddit"
    Q->>H: cover dismisses, refreshToday() fires
    H->>DS: AppRow.detail rolls "14 today" → "15 today"
    Note over H: the number the user just caused visibly increments —<br/>the whole "faster" perception win, with zero real speedup
```

### Reduce Motion policy

```mermaid
flowchart LR
    A[".motion(token, value:)"] --> B{accessibilityReduceMotion?}
    B -- no --> C["apply the token"]
    B -- yes --> D{"does the effect<br/>carry meaning?"}
    D -- "no (decorative:<br/>scale, slide, morph)" --> E["nil — state changes instantly"]
    D -- "yes (a → b otherwise<br/>ambiguous)" --> F["substitute a cross-fade<br/>at Motion.response"]
    G["Feedback.*"] --> H["unaffected — haptics are not motion"]
    style E fill:#e8f5e9,stroke:#2e7d32
    style F fill:#fff8e1,stroke:#f9a825
```

Default is removal, because nearly every effect here confirms something the copy
already says. The substitution branch is load-bearing in exactly two places: the
wrapped carousel's `.scrollTransition` (tied to scroll position, not state, so
`.motion()` cannot gate it) and glass morphing on 26+.

### Phasing

**Phase 1 — the button vocabulary.** Route all 10 stock-button sites through
`PrimaryAction` / `SecondaryAction`. Add `EmptyState`. Highest ratio of
perceived polish to diff size in the document.

**Phase 2 — type and accent.** Add `.amFootnote` and `.amCaption2`, sweep the 22
shipping-view sites, decide the accent and replace the 9 `.accentColor` uses.
Re-record goldens once, at the end of this phase.

**Phase 3 — the motion floor.** `Motion.swift`; `PressableButtonStyle` into the
components; replace both UIKit haptic generators; convert all nine
`reduceMotion ? nil` ternaries to `.motion()`, moving each from its container
onto the leaf; gate the three unguarded sites.

**Phase 4 — the numbers and the glyphs.** `.numericText` on `StatHeadline` and
`AppRow.detail`; `.symbolEffect(.bounce)` on the mic; `.replace` where a glyph
changes meaning. Re-record goldens.

**Phase 5 — content arriving.** Transcription becomes progressive text instead
of a spinner; `DotPlot` dots and the mirror's chart marks animate in.

**Phase 6 — the moments.** Intercept morph; home → mirror zoom on 18+; the
review's arrival.

**Phase 7 — glass morph on 26+, only if it still looks worth it.** With two
glass surfaces in the whole app it probably does not, and recording "no" is a
fine outcome.

## Example Code

### `DesignSystem/EmptyState.swift` — the component Tier 0 needs

```swift
import SwiftUI

/// A canvas-screen empty state (0068). `ContentUnavailableView` is the right
/// call on a utility List (0060 phase 4 decided those SHOULD look like system
/// screens), but on the paper ground it lands as a grey system illustration in
/// SF Pro beside the app's SF Rounded, with a system-blue button underneath.
/// The first thing a new user ever sees was that frame.
struct EmptyState<Actions: View>: View {
    let title: String
    let message: String
    var systemImage: String? = nil
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: Tokens.Space.m) {
            Spacer()
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 40, weight: .regular))   // pinned: art, not text
                    .foregroundStyle(Tokens.textTertiary)
            }
            Text(title)
                .font(.amHeadline)
                .foregroundStyle(Tokens.textPrimary)
            Text(message)
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            ActionStack { actions() }   // the same capsule, on the same pixels
        }
        .padding(.horizontal, Tokens.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
```

and the first-run frame becomes:

```swift
 private var emptyState: some View {
-    ContentUnavailableView {
-        Label("No apps yet", systemImage: "square.grid.2x2")
-    } description: {
-        Text("Add the apps you want to pause and reflect on before opening.")
-    } actions: {
-        Button("Add an app") { showingAdd = true }
-            .buttonStyle(.borderedProminent)
-    }
+    EmptyState(title: "No apps yet",
+               message: "Add the apps you want to pause and reflect on before opening.",
+               systemImage: "square.grid.2x2") {
+        PrimaryAction("Add an app") { showingAdd = true }
+    }
 }
```

### `Tokens.swift` — closing the type-scale gap and the accent question

```swift
 extension Font {
     static let amDisplay  = Font.system(.largeTitle, design: .rounded).weight(.bold)
     static let amHeadline = Font.system(.title2, design: .rounded).weight(.semibold)
     static let amBody     = Font.system(.body, design: .rounded)
     static let amAction   = Font.system(.callout, design: .rounded).weight(.semibold)
     static let amLabel    = Font.system(.subheadline, design: .rounded).weight(.semibold)
     static let amCaption  = Font.system(.caption, design: .rounded)
+    /// 0068 — the scale's two missing rungs. Their absence is why 22 shipping
+    /// sites reach for `.footnote` / `.caption2` and render SF Pro beside the
+    /// app's SF Rounded. A gap in a type scale is a defect generator.
+    static let amFootnote = Font.system(.footnote, design: .rounded)
+    static let amMicro    = Font.system(.caption2, design: .rounded)
 }
```

```swift
 enum Tokens {
+    // MARK: Emphasis (0068)
+    //
+    // The accent question 0060 called blocking, answered (Ananta, 2026-08-07):
+    // there is no accent hue. `Color.accentColor` — system blue with no asset
+    // override — was the loudest thing fighting the warm palette, in nine
+    // places, and nothing new replaces it. Ink carries ordinary emphasis; sand
+    // carries the one standing alert.
+    //
+    // `noticeFill` is deliberately just `chip`. The paused banner is the same
+    // kind of object as the mic disc — a lit sand shape on the ground, dark ink
+    // on top — so it takes the same token and the same `onChip` rule, and it
+    // does not darken at night for the same reason nothing else sand does.
+    //
+    // Measured: sand on `paper50` is 1.2:1, so by day this reads as a soft
+    // presence rather than a shout, and the hairline below is what gives the
+    // shape its edge. On `night900` it is 14.4:1. If the daytime side proves
+    // too quiet on device, the pre-approved fallback is a `sand400` (#D2C098,
+    // 1.7:1 on the ground, 9.4:1 for ink on it) for the LIGHT side only.
+    static let emphasis   = Color(light: ink900, dark: bone100)
+    static let noticeFill = chip
+    static let onNotice   = onChip
+    /// The banner's edge. Sand alone is 1.2:1 against the light ground; this
+    /// buys the shape back without touching the fill.
+    static let noticeEdge = divider
 }
```

### `DesignSystem/Motion.swift` — the whole new file

```swift
import SwiftUI

/// The app's motion tokens (0068), the time dimension 0060 left out. Views name
/// *meanings* only, exactly as they name semantic colours: `Motion.response`,
/// never `.snappy(duration: 0.22)`. Four indistinguishable durations in the
/// 0.2-0.28 band is what this file exists to end.
///
/// Curve follows meaning. `.snappy` is reserved for motion the user *caused*
/// with a tap this instant; `.smooth` (critically damped, no overshoot) carries
/// everything else.
///
/// Ruled out here on purpose, so the list is read at the moment someone reaches
/// for one: `.bouncy` springs, looping or ambient motion, parallax, animated
/// splash screens, streak celebrations, confetti. Not austerity — the app this
/// wants to feel like is polished, not eager, and restraint is what reads as
/// confidence. See also 0005: no copy or animation reads as judgmental.
enum Motion {
    /// Press states and focus. Below the threshold where it reads as animation.
    static let instant    = Animation.smooth(duration: 0.12)
    /// The app answering a tap: a value changing, a control swapping in place.
    static let response   = Animation.snappy(duration: 0.22)
    /// One state of a screen becoming another.
    static let transition = Animation.smooth(duration: 0.3)
    /// Data arriving. The slowest, because it is the one motion the user
    /// watches rather than causes.
    static let content    = Animation.smooth(duration: 0.45)
    /// Frame-rate tracking of a live signal. One caller: RecordingWave.
    static let live       = Animation.linear(duration: 0.06)

    /// How far a pressed control gives, and how much it dims. One number each,
    /// so the amount of "give" in the whole app is tunable from this line.
    static let pressScale: CGFloat  = 0.97
    static let pressOpacity: Double = 0.85

    /// Haptics, named for what happened rather than for the waveform.
    /// Deliberately NOT suppressed by Reduce Motion, which is a setting about
    /// visual movement.
    enum Feedback {
        static let committed = SensoryFeedback.success
        static let picked    = SensoryFeedback.selection
        static let toggled   = SensoryFeedback.impact(weight: .light)
    }
}

extension View {
    /// Implicit animation with the Reduce Motion policy folded in, so no call
    /// site can forget it (nine hand-written ternaries in one file, and three
    /// sites that missed, is what this replaces).
    ///
    /// Attach at the LEAF that animates, never on a container: an implicit
    /// animation on a container propagates through the whole subtree at a cost
    /// proportional to its depth.
    func motion<V: Equatable>(_ animation: Animation?, value: V) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    let animation: Animation?
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

/// The press response every action in the app was missing. `.buttonStyle(.plain)`
/// was right in 0060 (it strips the accent tint that would fight the token
/// palette) but it strips the pressed state too, and nothing replaced it: 19
/// call sites where pressing changes nothing at all until the next screen
/// arrives.
///
/// Scale AND opacity, because scale alone is invisible on a full-width capsule
/// and opacity alone is invisible on a bare glyph.
struct PressableButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? Motion.pressScale : 1)
            .opacity(configuration.isPressed ? Motion.pressOpacity : 1)
            .animation(reduceMotion ? nil : Motion.instant, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    /// Drop-in for `.plain` across the app: same flat rendering, plus a press.
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}
```

### `StatHeadline.swift` — the number rolls

```swift
struct StatHeadline: View {
    let text: String
    /// The figure the sentence is about, when there is one. Supplied separately
    /// because the sentence is prose: `.numericText` needs the *value* to know
    /// which way the digits travel, and the string cannot tell it.
    var value: Int? = nil

    var body: some View {
        Text(text)
            .font(.amHeadline)
            .monospacedDigit()                      // no column jitter mid-roll
            .contentTransition(.numericText(value: Double(value ?? 0)))
            .foregroundStyle(Tokens.textPrimary.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .motion(Motion.response, value: value ?? 0)
    }
}
```

Call sites pass the count they already compute:
`StatHeadline(todayHeadline, value: appReaches.count)`
(`TargetsListView.swift:319`) and
`StatHeadline(todayHeadline, value: reachesToday)` (`MirrorView.swift:186`).
`AppRow.detail` gets the same treatment.

### Transcription without a spinner

```swift
 } else if transcribing {
-    ProgressView()
-        .tint(Tokens.textPrimary)
-        .transition(.opacity)
+    // 0068 — no spinner. A spinner conveys no advancement: every second looks
+    // like the last, which is why users read spinner-loaded screens as slower
+    // than content-loaded ones at identical real latency. The user just spoke;
+    // the honest answer is their words arriving, not a wheel.
+    TranscribingPlaceholder()
+        .transition(.opacity)
 }
```

`TranscribingPlaceholder` renders two or three token-coloured bars at
`Tokens.textTertiary` in the shape the transcript will occupy, so the field's
layout is already correct when the text lands. If `Transcriber` can be made to
emit partial results, they replace the bars progressively; if not, the
placeholder alone still beats a spinner.

### `ActionStack.swift` — one line per component

```swift
 struct PrimaryAction: View {
     var body: some View {
         Button(action: action) {
             Text(title)
                 .font(.amAction)
                 .foregroundStyle(Tokens.onInk)
                 .frame(maxWidth: .infinity)
                 .frame(height: Tokens.primaryHeight)
                 .background(Capsule().fill(Tokens.textPrimary))
         }
-        .buttonStyle(.plain)
+        .buttonStyle(.pressable)   // 0068 — .plain shipped no pressed state
     }
 }
```

`SecondaryAction` takes the identical change. Two lines cover 100% of the app's
bottom-of-screen actions.

### Home row → mirror zoom (iOS 18+, invisible on 17)

```swift
// PlatformCompat.swift — the house pattern for an availability shim
extension View {
    func zoomSource(_ id: UUID, in ns: Namespace.ID) -> some View {
        if #available(iOS 18, macOS 15, *) {
            return AnyView(matchedTransitionSource(id: id, in: ns))
        }
        return AnyView(self)
    }

    func zoomDestination(_ id: UUID, in ns: Namespace.ID) -> some View {
        if #available(iOS 18, macOS 15, *) {
            return AnyView(navigationTransition(.zoom(sourceID: id, in: ns)))
        }
        return AnyView(self)
    }
}
```

## Risks And Open Questions

- **Tier 0 moves a lot of pixels.** Every golden in
  `AttentionMirrorTests/ComponentSnapshots/` covering a screen with a stock
  button or a non-rounded font changes. Mitigation: re-record once at the end of
  phase 2 and once at the end of phase 4, and review both diffs by eye rather
  than accepting them blind.
- **The daytime sand banner may read as too quiet on device.** Decided with the
  measurement on the table (1.2:1 against the light ground); the hairline and
  the pre-approved `sand400` are the two levers if it does. **The item in this
  document most likely to need a second look after the first device build** —
  and check it in daylight rather than the Simulator, since a bright screen in
  a dim room flatters exactly this kind of low contrast.
- **`ContentUnavailableView` is not wrong everywhere.** 0060 phase 4 decided
  utility `Form`/`List` screens *should* look like system screens. `EmptyState`
  replaces it on canvas screens only. Getting this boundary wrong in either
  direction is a regression; the rule should go in `EmptyState`'s doc comment.
- **Appear-driven motion is a golden hazard.** Every animation here is keyed to
  a data value rather than `onAppear`, so a synchronous render captures the
  settled state. A future one-off that genuinely needs an entrance needs a
  test-visible off switch, and that switch belongs in the design system.
- **The intercept's latency budget.** Cold start → Shortcuts → cover.
  `.sensoryFeedback` modifiers cost nothing at render, but a content-appear
  animation there would spend the one thing that path cannot. **Nothing in
  Tier 2 touches the intercept's entrance**, only its internal state changes,
  and that boundary should be stated in the code.
- **Progressive transcription may not be available.** `Transcriber` wraps
  Speech framework; whether partial results are exposed on the current path is
  unverified. If not, the placeholder-bars fallback still applies and still
  beats the spinner. **Open, cheap to check.**
- **Haptics as a setting.** Three new haptic triggers on the most-fired screen
  is a real change to how the app feels in a pocket. Recommendation: ship
  without an app-level toggle, add one if anyone asks.
- **`PressableButtonStyle` on `NavigationLink`.** Link buttons have historically
  had quirks with custom styles inside `List` versus `ScrollView`. The home uses
  `ScrollView` + `Card` (0060 option D), which is the friendlier case. Verify on
  device before rolling it across all 19 sites.
- **Does the zoom transition survive the `@Query` hazard?** The home fetches
  today's reaches by hand specifically because a same-model `@Query` in parent
  and pushed child hangs the app (`TargetsListView.swift:44-48`). A zoom holds
  both views on screen longer than a push does. **Open, worth testing early** —
  the one Tier 2 item that could be blocked by something structural.
- **Scope creep is the real risk.** This document now spans four subsystems.
  Phases 1-2 alone would deliver most of the perceived change; treat 3-7 as
  independently shippable rather than as one project.

## Implementation Checklist

### Phase 1 — the button vocabulary

- [x] Add `AttentionMirror/DesignSystem/EmptyState.swift`, with the
      canvas-versus-utility boundary stated in its doc comment.
- [x] `TargetsListView.swift:256-264` — the first-run empty state → `EmptyState`
      + `PrimaryAction`.
- [x] `MirrorView.swift:156-172` and `WrappedReviewView.swift:89-101` — both
      lock screens → `EmptyState` + `PrimaryAction`.
- [x] `JournalsListView.swift:38-46` — journal empty state.
- [x] `AppSetupView.swift:48` — "Open Shortcuts" → `PrimaryAction`;
      "Set up later" → `SecondaryAction`.
- [x] `OnboardingFlow.swift:79, 131, 244` — three steps → `PrimaryAction`.
- [x] `ReflectionContainer.swift:64` — "Close" → `SecondaryAction`.
- [x] `PausedBanner.swift:23` — "Resume reflections" → `SecondaryAction`.
- [x] Grep for `borderedProminent` / `bordered` and confirm zero remain outside
      `Review/ModelLabView.swift` and `Help/DiagnosticsView.swift`.

### Phase 2 — type and accent

- [x] Add `.amFootnote` and `.amMicro` to the type scale.
- [x] Sweep the 22 non-rounded sites in shipping screens (`TrackedSitesView`,
      `TrackedAppsView`, `PaywallView`, `SettingsView`, `OnboardingFlow`,
      `JournalsListView`, `WrappedReviewView`, `TargetsListView`,
      `PausedBanner`, `PauseOptionsSheet`, `PilotDeskView`,
      `ReflectionContainer`, `AppSetupView`).
- [x] Leave `ModelLabView` and `DiagnosticsView` alone, and say so in a comment
      so the omission reads as a decision.
- [x] Add `Tokens.emphasis`, `noticeFill` (= `chip`), `onNotice` (= `onChip`),
      `noticeEdge` (= `divider`). No new colour value enters the file.
- [x] `PausedBanner`: sand fill in both appearances, dark ink content per the
      `onChip` rule, plus the 1px hairline that gives it an edge by day.
- [x] The unviewed-review dot takes `Tokens.textPrimary`, NOT sand: at 9pt a
      1.2:1 mark is invisible, and being noticed is the dot's whole job.
- [x] Replace the remaining `Color.accentColor` uses with `emphasis`.
- [x] Re-record `ComponentSnapshotTests` goldens, both appearances; review the
      diff by eye.

### Phase 3 — the motion floor

- [x] Add `AttentionMirror/DesignSystem/Motion.swift` (tokens, `Feedback`,
      `.motion(_:value:)`, `PressableButtonStyle`), ruled-out list in the doc
      comment.
- [x] `PrimaryAction` and `SecondaryAction`: `.plain` → `.pressable`.
- [x] Sweep the remaining `.buttonStyle(.plain)` sites (19 total, 8 files);
      convert real controls, leave layout-only ones.
- [x] Replace `QuickReflectionView.swift:501-503`'s
      `UINotificationFeedbackGenerator` with
      `.sensoryFeedback(Motion.Feedback.committed, trigger: saved)`.
- [x] Replace `SectionIndexBar.swift:36`'s `UISelectionFeedbackGenerator` with
      `.sensoryFeedback(Motion.Feedback.picked, trigger:)`.
- [x] Convert all nine `reduceMotion ? nil : .snappy(...)` sites to `.motion()`,
      moving each from its container onto the leaf that animates.
- [x] Gate the three unguarded sites: `OnboardingFlow.swift:17`,
      `WrappedReviewView.swift:166`, and the carousel's `.scrollTransition`
      (the last via an explicit `reduceMotion` read, per the policy).
- [x] `RecordingWave`'s `.linear(duration: 0.06)` → `Motion.live`.

### Phase 4 — the numbers and the glyphs

- [x] `StatHeadline` gains `value: Int?`, `.monospacedDigit()`,
      `.contentTransition(.numericText(value:))`, `.motion(Motion.response,
      value:)`.
- [x] `AppRow.detail` gains the same, keyed to the count.
- [x] Update the `StatHeadline` call sites and the intercept's confirmation
      headline.
- [x] `.symbolEffect(.bounce, value:)` on the intercept's mic at record start
      (on the `Image`, not the `Button`).
- [x] `.contentTransition(.symbolEffect(.replace))` where a glyph changes
      meaning: `PausedBanner`'s zzz ↔ play, the unviewed dot.
- [x] Nothing else — resist `.pulse` and `.variableColor`; neither is honest
      here.
- [x] Re-record goldens.

### Phase 5 — content arriving

- [x] Check whether `Transcriber` can emit partial results; if so, stream them
      into the field.
- [x] Replace `QuickReflectionView.swift:257`'s `ProgressView()` with
      `TranscribingPlaceholder`.
- [x] Replace `SafariSetupView.swift:80`'s spinner with a determinate or
      content-shaped state.
- [x] `DotPlot.dotColumn`: value-keyed scale + opacity transition at
      `Motion.content`.
- [x] `MirrorView`'s two `Chart`s: pinned y-domain +
      `.motion(Motion.content, value: reaches.count)`.

### Phase 6 — the moments

- [ ] Intercept: collapse the prompt → confirmation cross-fade into one
      `.motion(Motion.transition, value: saved)` on the shared slot.
- [ ] `PlatformCompat.swift`: add `zoomSource` / `zoomDestination` shims.
- [ ] Wire home row → mirror zoom, testing against the `@Query` hazard
      **before** building on it.
- [ ] Weekly review arrival: one `Motion.content` entrance on the first card,
      living in `WrappedReviewView`, not in `Tokens`.

### Phase 7 — glass, only if it earns it

- [ ] Prototype `GlassEffectContainer` + `.glassEffectID` for the intercept's ✕
      and discard controls on iOS 26.
- [ ] Decide in writing whether two glass surfaces justify it. "No" is a fine
      answer and should be recorded here rather than left silent.

## Validation Checklist

### Consistency

- [ ] **Screenshot every screen in the app, light and dark, and lay them out on
      one sheet.** No stock system button appears anywhere outside the two
      internal tools. This is the check the whole document exists for.
- [x] Every button in the product is the ink capsule or the ghost, at the same
      height, in the same typeface.
- [x] No shipping screen renders SF Pro. (Spot-check by screenshotting at 3x and
      looking at the letterforms of any secondary text.)
- [x] System blue appears nowhere outside `ModelLabView` / `DiagnosticsView`.
- [ ] A first-run install shows an empty state on the paper ground with an ink
      capsule, and nothing in that frame came free with the SDK.
- [ ] Both lock screens look like the app, not like a dialog.

### Motion and feel

- [ ] Every action visibly gives under a finger: the primary capsule, the ghost,
      every home row, the pause sheet's options, the share bar.
- [ ] Logging a reach and returning home makes the count **roll** from N to N+1
      rather than blink; the mirror's headline does the same.
- [ ] Saving produces exactly one success haptic on iOS, and no crash or
      duplicate on the Mac path. Record start and stop each produce one light
      haptic; cancelling does not produce a success one.
- [x] Speaking a reflection never shows a spinner.
- [ ] **With Reduce Motion on:** no scale, slide, or morph anywhere; every state
      change is instant or a cross-fade; the wrapped carousel still pages
      (opacity only, scale flat at 1); haptics still fire.
- [x] **With Reduce Transparency on:** unchanged from today — this adds no glass.
- [x] At accessibility Dynamic Type sizes, `.monospacedDigit()` pushes no
      headline into a line it did not previously need.

### Engineering

- [x] `ComponentSnapshotTests` passes twice in a row on a clean run: no golden is
      timing-dependent.
- [x] `DesignSystemTests` passes, including the wrapped-costume
      appearance-invariance test.
- [ ] The intercept's time-to-first-frame after a Shortcuts trigger is
      indistinguishable from today's, measured **on device**, not in the
      Simulator.
- [ ] Home and mirror scrolling stays at 120Hz on device with a full history
      seeded (`DemoSeed.seedMirror`), with no frames dropped by the new
      transitions.
- [ ] On iOS 17, behaviour is exactly today's wherever an 18+ or 26+ feature was
      gated; verified on a 17 simulator.
- [ ] No animation reads as celebratory or congratulatory. Re-read every new
      effect against 0005's rule before merging.

## References

### In this repository

- `docs/explorations/0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md` —
  the design system this extends; the accent question it left open; the
  canvas-versus-utility boundary (phase 4) this must not violate.
- `docs/explorations/0005_[x]_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md` —
  the Reduce Motion / Reduce Transparency litmus tests, "no animation reads as
  judgmental", and the launch-path-stays-fast rule.
- `AttentionMirror/DesignSystem/` — `Tokens.swift`, `ActionStack.swift`,
  `Card.swift`, `AppRow.swift`, `DotPlot.swift`, `StatHeadline.swift`,
  `GlassControl.swift`, `PlatformCompat.swift`.
- `AttentionMirror/Targets/TargetsListView.swift:256-264` — the first-run frame
  this document opens with.
- `AttentionMirror/Reflection/QuickReflectionView.swift` — 14 of the app's 16
  animation sites, both of its haptics, and one of its two spinners.
- `AttentionMirrorTests/ComponentSnapshotTests.swift` — the golden harness that
  constrains what motion is safe and prices every Tier 0 change.

### External

- [Skeleton loading screen design (LogRocket)](https://blog.logrocket.com/ux-design/skeleton-loading-screen-design/)
- [Skeleton screens vs loading spinners](https://www.onething.design/post/skeleton-screens-vs-loading-spinners)
- [The effect of skeleton screens: users' perception of speed (study)](https://www.researchgate.net/publication/326858669_The_effect_of_skeleton_screens_Users'_perception_of_speed_and_ease_of_navigation)
- [Animate with springs (WWDC23)](https://wwdcnotes.com/documentation/wwdc23-10158-animate-with-springs/)
- [Understanding Spring Animations in SwiftUI](https://www.createwithswift.com/understanding-spring-animations-in-swiftui/)
- [Animate symbols in your app (WWDC23)](https://developer.apple.com/videos/play/wwdc2023/10258/)
- [Symbol Effects: SwiftUI's built-in animation vocabulary](https://blakecrosley.com/blog/symbol-effects-vocabulary)
- [Animating SF Symbols in SwiftUI](https://nilcoalescing.com/blog/AnimatingSFSymbolsInSwiftUI/)
- [SwiftUI Sensory Feedback](https://useyourloaf.com/blog/swiftui-sensory-feedback/)
- [SwiftUI contentTransition guide](https://swiftcrafted.dev/article/swiftui-contenttransition-ios-26-text-numeric-symbol)
- [Using the zoom navigation transition in SwiftUI](https://www.createwithswift.com/using-the-zoom-navigation-transition-in-swiftui/)
- [Transforming glass views with glassEffectID](https://serialcoder.dev/text-tutorials/swiftui/transforming-glass-views-with-the-glasseffectid-modifier-in-swiftui/)
- [Transactions and Animations (objc.io)](https://www.objc.io/blog/2021/11/25/transactions-and-animations/)
- [Mastering Transaction (fatbobman)](https://fatbobman.com/en/posts/mastering-transaction/)
- [Optimize SwiftUI performance with Instruments (WWDC25)](https://dev.to/arshtechpro/wwdc-2025-optimize-swiftui-performance-with-instruments-4o4j)
- [Carbon Design System — Motion](https://carbondesignsystem.com/elements/motion/overview/)
- [Material 3 — easing and duration tokens](https://m3.material.io/styles/motion/easing-and-duration/tokens-specs)
- [Hopper — core motion tokens](https://hopper.workleap.design/tokens/core/motion)
- [Apple Design System breakdown](https://superdesign.dev/blog/apple-design-system)
