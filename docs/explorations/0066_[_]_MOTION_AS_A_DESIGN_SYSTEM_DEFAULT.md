# Motion As A Design System Default

> **Status:** exploration, unimplemented.
> **Ask:** "I want the app to feel fresher, faster, spiffier. Figure out if there
> are animations we should incorporate into our design system as defaults, and
> one-offs we should consider."

## Problem Statement

0060 gave the app a design system: colour is tokens, type is a six-style scale,
space is a five-step ramp, elevation is per-appearance. Every one of those is a
*dimension of the design* that used to be improvised at the call site and is now
named in one file.

Time is the dimension 0060 did not touch. There is no motion token, no shared
transition, no press feedback in any design-system component, and no
`accessibilityReduceMotion` handling outside a single file. The result is an app
that is visually finished and kinetically flat: numbers replace themselves
instantly, charts pop into existence fully formed, buttons do not acknowledge a
finger, and a push to the mirror looks like every stock `NavigationStack` push
in the store.

The ask is "fresher, faster, spiffier". Those are three different things and only
one of them is about frames per second:

- **Fresher** — the surfaces look considered rather than assembled. Motion is
  what makes a static mockup feel like software.
- **Faster** — *perceived* speed. Nothing in the app is slow; the intercept
  writes one SwiftData row and the weekly review reads from disk
  (`ReviewAnnounce.swift:161` already brags about this). But a value that swaps
  instantly with no transition reads as a redraw, not as a response, and a
  button that does not move under a finger reads as a hang for the ~80ms before
  the next screen arrives.
- **Spiffier** — the tension. This product's entire premise is a calm,
  non-judgmental mirror. 0005 wrote the rule down: "No copy **or animation**
  reads as judgmental". Spiffy cannot mean bouncy here, and it definitely cannot
  mean confetti.

So the real question is not "what animations should we add" but **"what belongs
in the system as a default that every screen inherits, versus what earns a
one-off"** — and how to add either without turning a mirror into a toy.

## Executive Summary

**Recommendation: add a `Motion` token family and one modifier to
`DesignSystem/`, wire five defaults into the existing components so every screen
inherits them for free, then spend a short, closed list of one-offs on the three
moments that carry the product.**

The system tier (defaults, no call site opts in):

| Default | Where it lands | Why |
| --- | --- | --- |
| Press response on every action | `PrimaryAction`, `SecondaryAction`, `AppRow` | 19 `.buttonStyle(.plain)` sites currently ship zero press feedback. This is the single largest "feels dead" contributor and the cheapest fix in the document. |
| Numeric roll on counts | `StatHeadline`, `AppRow.detail` | The day's number is *the* datum. `.contentTransition(.numericText())` makes it visibly increment instead of blinking. |
| Symbol effects on state glyphs | mic, close, resume, unviewed dot | Apple's own verbs: `.bounce` confirms, `.replace` toggles. Free nativeness. |
| Sensory feedback, tokenized | save, record start/stop, pause/resume | Replaces two ad-hoc UIKit generators with `.sensoryFeedback`, which compiles on the Mac target too. |
| Content appear on charts | `DotPlot`, the two `Chart`s | Dots and bars arriving is the difference between "a picture of your day" and "a screenshot". |

The moment tier (deliberate one-offs, three of them):

1. **The intercept's save morph** — the prompt-to-confirmation swap is the most
   frequently seen transition in the app and today it is a cross-fade of two
   full screens. It should be a single continuous move.
2. **Home row → mirror zoom** (`.navigationTransition(.zoom)`, iOS 18+, graceful
   fallback to today's push on 17) — the one navigation in the app where the
   destination *is* the row you tapped.
3. **The weekly review's arrival** — a once-a-week costume screen (0045) is the
   one place in this app where a little theatre is on-brand and on-budget.

Explicit non-goals, written down so a later reviewer does not have to relitigate
them: no `.bouncy`, no looping or ambient motion, no parallax, no confetti, no
animated splash, no "streak" celebration. The mirror does not congratulate.

Cost estimate: one new ~90-line file, edits to five existing components, and a
re-record of the snapshot goldens. The moment tier is three more small diffs.

## Current State In The Repository

### Every animation in the app, in full

There are **16 animation call sites across 3 of ~43 view files**. That is the
whole inventory:

| File | Line | What |
| --- | --- | --- |
| `AttentionMirror/Onboarding/OnboardingFlow.swift` | 17 | `.animation(.snappy, value: onboarding.step)` — the only bare `.snappy` (0.5s default), and it does **not** check Reduce Motion |
| `AttentionMirror/Reflection/QuickReflectionView.swift` | 255, 259 | `.transition(.opacity)` on the wave / spinner |
| | 265, 339 | `.snappy(duration: 0.24)` on `isMain` |
| | 266, 267, 335, 336 | `.snappy(duration: 0.2)` on `isRecording` / `transcribing` |
| | 356 | `.transition(.scale(scale: 0.6).combined(with: .opacity))` on the hero row |
| | 442, 443 | `.transition(.opacity)` + `.snappy(duration: 0.22)` on the action button |
| | 504, 555 | `withAnimation(.snappy(duration: 0.28))` on save / open-failed |
| | 703 | `.linear(duration: 0.06)` on the waveform levels |
| `AttentionMirror/Wrapped/WrappedReviewView.swift` | 131-135 | `.scrollTransition` scale 0.94 + opacity 0.7 on the carousel |
| | 166 | `.easeInOut(duration: 0.2)` on the page dots |

Four observations fall straight out of that table:

1. **The durations are four near-identical magic numbers.** `0.2`, `0.22`,
   `0.24`, `0.28` — a 40% spread that no human can perceive as intentional and
   no reader can justify. This is exactly the state colour was in before 0060.
2. **`reduceMotion ? nil :` is hand-written 9 times, all in one file.**
   `accessibilityReduceMotion` has exactly **one** reader in the entire codebase
   (`QuickReflectionView.swift:20`). The onboarding step transition, the wrapped
   page dots, and the wrapped `.scrollTransition` all ignore the setting.
   0005's validation checklist ("With Reduce Motion on, button morphs become
   cross-fades") is not enforced anywhere.
3. **`DesignSystem/` contains zero animation.** All 706 lines of it are static.
4. **No number in the app animates.** The home headline, `AppRow`'s "14 today",
   the mirror headline, and the confirmation's reach count all swap glyphs
   instantly.

### The press-feedback hole

```
19  .buttonStyle(.plain)
 9  .buttonStyle(.borderedProminent)
 1  .buttonStyle(.bordered)
```

The 19 `.plain` sites span `ActionStack.swift`, `TargetsListView.swift`,
`TrackedAppsView.swift`, `PauseOptionsSheet.swift`, `WebReflectionView.swift`,
`ShareCardView.swift`, `MirrorView.swift`, and `QuickReflectionView.swift` —
i.e. **every primary interaction in the product**. `.plain` was the right call
(it strips the accent tint that would fight the token palette), but it also
strips the press state and nothing replaced it. `PrimaryAction`
(`DesignSystem/ActionStack.swift:27-37`) fills a `Capsule` with
`Tokens.textPrimary` and hands it to `.plain`: pressing it changes nothing at
all until the next screen appears.

This is the finding I would act on first even if nothing else in this document
ships. It is not decoration; a control that does not acknowledge touch is a
control the user presses twice.

### The components that would inherit a default

- `DesignSystem/ActionStack.swift` — `PrimaryAction` / `SecondaryAction`, the
  bottom-of-screen invariant. One `ButtonStyle` fixes every screen at once.
- `DesignSystem/AppRow.swift:25-29` — the trailing `detail` string ("14 today")
  is the home's per-app counter.
- `DesignSystem/StatHeadline.swift` — the sentence-shaped stat, used by the home
  (`TargetsListView.swift:319`) and the mirror (`MirrorView.swift:186`).
- `DesignSystem/DotPlot.swift:68-77` — `dotColumn` renders `Circle()`s in a
  `ForEach` with no transition, so a day's dots appear all at once, fully
  formed.
- `DesignSystem/Card.swift`, `SectionLabel.swift`, `GlassControl.swift` — no
  motion needed; they are surfaces, not events.

### The charts

`MirrorView.swift:209-228` (14-day `BarMark`) and `:244-261` (24h `LineMark`)
have no `.animation` and no appear transition. Swift Charts will animate mark
changes when the data changes inside a `withAnimation`, but these are computed
from an `@Query` and land fully formed. The mirror is a *destination* — 0005
explicitly says the launch path stays fast and "the rich mirror is a
destination" — which makes it the one screen where a content-appear animation
is affordable.

### The constraints anything here has to respect

- **Deployment floors** (`project.yml:4-8`): iOS 17.0, macOS 14.0. This is
  better news than it looks. `Animation.snappy/.smooth`, `.symbolEffect`,
  `.sensoryFeedback`, `.contentTransition(.numericText(value:))`,
  `.scrollTransition`, `.phaseAnimator`, and `.keyframeAnimator` are **all
  iOS 17 / macOS 14**. The entire system tier lands with no availability check.
  Only the zoom navigation transition (iOS 18 / macOS 15) and Liquid Glass
  morphing (26) need gating, and `GlassControl.swift:29` already shows the
  house pattern for that.
- **Snapshot goldens** (`AttentionMirrorTests/ComponentSnapshotTests.swift`).
  Components are rendered through a real `UIHostingController` in a real
  `UIWindow`, laid out with `layoutIfNeeded()`, and captured synchronously in
  both appearances with a tight tolerance (per-channel delta ≤ 4, ≤ 0.05% of
  pixels). **Any motion that starts on `onAppear` and is still running at
  capture time makes a golden nondeterministic.** This is the single hardest
  constraint in the document and it shapes the recommendation: state-driven
  transitions are safe (no state change during a snapshot), appear-driven ones
  are not, unless they are gated.
- **The Mac target.** `AttentionMirrorMac/` shares these views.
  `.sensoryFeedback` compiles on macOS 14 (and no-ops without haptic hardware),
  which is why it is the right replacement for the two `UIFeedbackGenerator`
  call sites — those are `#if os(iOS)`-fenced or UIKit-only today
  (`QuickReflectionView.swift:501-503`, `SectionIndexBar.swift:36`).
- **The intercept is a latency path.** `QuickReflectionView` is presented by a
  `fullScreenCover` at the app root (`AttentionMirrorApp.swift:263`) after a
  Shortcuts automation cold-starts the app. Nothing on that path may wait on an
  animation before the first frame. Motion there must be *reactive* (a response
  to a tap the user already made), never *introductory*.
- **The wrapped review is exempt from the token system by decree** (0060,
  `WrappedCardFace.swift` doc comment). If it gets motion, that motion lives
  with the costume, not in `Tokens`.

### The prior art already in the docs

Motion has been specified in this repo three times and implemented approximately
zero times:

- **0005** (`[x]`, the visual design foundation) — established the
  Reduce Motion / Reduce Transparency litmus tests, a "calm animation + soft
  haptic" timer, and glass morph states with a "Reduce Motion → cross-fade"
  fallback.
- **0021 / 0022 / 0023** — `.bouncy` chip relayout, reduce-motion gating,
  `glassEffectID` morphing. All three were written against a composer/chips UI
  that no longer exists in this codebase.
- **0018** — `.sensoryFeedback` on record start/stop, noting "the repo already
  haptics the mic".

The pattern is clear: motion gets designed inside feature explorations, the
feature gets cut or rebuilt, and the motion thinking goes with it. That is the
argument for putting it in the design system instead of in a screen.

## External Research

### SwiftUI's spring vocabulary (iOS 17+)

SwiftUI ships three named springs that are points on one physical spectrum:

- **`.smooth`** — critically damped. No overshoot at all; arrives and settles.
- **`.snappy`** — slight bounce, quick. Apple's recommendation for responsive UI.
- **`.bouncy`** — visible oscillation, for playful interfaces.

Each takes `duration:` and `extraBounce:` overrides, and `.spring(duration:
bounce:)` exposes the raw parameters (`bounce` ranging -1.0 to 1.0). The WWDC23
guidance is that a smooth or snappy spring is correct most of the time
([Animate with springs](https://wwdcnotes.com/documentation/wwdc23-10158-animate-with-springs/),
[Understanding Spring Animations in SwiftUI](https://www.createwithswift.com/understanding-spring-animations-in-swiftui/)).

For this app the choice is nearly made by the brief: `.smooth` is the calm
default, `.snappy` is the acknowledgment default, `.bouncy` never appears.

### Motion tokens as design-system practice

Every mature design system tokenizes motion as **two orthogonal sets — durations
and easings — combined at the call site**, and scales duration with the size of
the change: larger distance or larger element ⇒ longer duration
([Carbon](https://carbondesignsystem.com/elements/motion/overview/),
[Material 3 easing and duration tokens](https://m3.material.io/styles/motion/easing-and-duration/tokens-specs),
[Hopper core motion tokens](https://hopper.workleap.design/tokens/core/motion),
[Animation/Motion Design Tokens](https://medium.com/@ogonzal87/animation-motion-design-tokens-8cf67ffa36e9)).
Material names its curves standard / decelerate / accelerate / sharp.

Apple deliberately does not ship a token repo; the HIG plus SF Symbols and the
UI kits are the system
([Apple Design System breakdown](https://superdesign.dev/blog/apple-design-system)).
That is a licence, not an obstacle: with springs, duration and curve are not
independent knobs, so a SwiftUI motion token is one `Animation` value with a
name — which is *simpler* than the CSS-era duration × easing matrix, and matches
how `Tokens.swift` already names semantic colours rather than a colour × opacity
grid.

### SF Symbol effects as a shared vocabulary

iOS 17 added `.symbolEffect`. The argument for adopting it is not that it looks
nice but that it is **the platform's shared verb set**: `.bounce` means
confirmation, `.replace` means a state toggle, `.variableColor` means a live
signal, `.pulse` means ongoing. Users read these the same way in every Apple app,
so using them correctly is free nativeness — and using them *incorrectly* is
worse than not using them
([Animate symbols in your app, WWDC23](https://developer.apple.com/videos/play/wwdc2023/10258/),
[Symbol Effects vocabulary](https://blakecrosley.com/blog/symbol-effects-vocabulary),
[Animating SF Symbols in SwiftUI](https://nilcoalescing.com/blog/AnimatingSFSymbolsInSwiftUI/)).
Modifier order matters: the effect must sit on the `Image`, not on a wrapping
`Button` or `HStack`.

### Numeric content transitions

`.contentTransition(.numericText(value:))` wrapped in a `withAnimation` rolls
the digits that changed while grouping separators and units hold still; pairing
it with `.monospacedDigit()` prevents column jitter
([contentTransition guide](https://swiftcrafted.dev/article/swiftui-contenttransition-ios-26-text-numeric-symbol)).
This is the highest ratio of perceived-freshness to lines-of-code available, and
it is the correct treatment for a product whose central UI element is a
sentence with a number in it.

### Sensory feedback

`.sensoryFeedback(_:trigger:)` (iOS 17 / macOS 14) is trigger-based on an
`Equatable` value, replacing manual `UIFeedbackGenerator` lifecycles
([SwiftUI Sensory Feedback](https://useyourloaf.com/blog/swiftui-sensory-feedback/),
[Sensory Feedback and Haptics in SwiftUI](https://bleepingswift.com/blog/sensory-feedback-haptics-swiftui)).
Crucially it is declarative and cross-platform, so it can live inside a design-
system component rather than in a `#if os(iOS)` block in a view.

### Zoom navigation transition (iOS 18+)

`.matchedTransitionSource(id:in:)` on the source plus
`.navigationTransition(.zoom(sourceID:in:))` on the destination gives the system
zoom that Photos uses. It works across pushes *and* sheets, and is markedly less
fragile than `matchedGeometryEffect`. On earlier OSes the modifiers are simply
absent and the default push runs
([Using the zoom navigation transition](https://www.createwithswift.com/using-the-zoom-navigation-transition-in-swiftui/),
[Hacking with Swift](https://www.hackingwithswift.com/quick-start/swiftui/how-to-create-zoom-animations-between-views)).

### Liquid Glass morphing (iOS 26+)

`GlassEffectContainer` + `.glassEffectID(_:in:)` + a shared `@Namespace` lets
glass shapes physically morph into one another inside a `withAnimation`; the
container's `spacing` decides when two elements are close enough to merge
([glassEffectID tutorial](https://serialcoder.dev/text-tutorials/swiftui/transforming-glass-views-with-the-glasseffectid-modifier-in-swiftui/),
[Liquid Glass SwiftUI guide](https://swiftcrafted.dev/article/mastering-liquid-glass-swiftui-complete-guide-ios-26-design-language)).
The app already has exactly two glass surfaces (`GlassControl` at the
intercept's ✕ and the discard button), so this is a small, well-bounded
opportunity, not a re-architecture.

### The performance pitfall to design around

`.transaction` and unscoped implicit `.animation` applied to a **container**
propagate down the whole subtree, with cost proportional to hierarchy depth and
side effects proportional to how much unrelated state happens to change.
The consistent guidance is to attach implicit animation at the **leaf** that
animates, scoped with `value:`
([Transactions and Animations](https://www.objc.io/blog/2021/11/25/transactions-and-animations/),
[Mastering Transaction](https://fatbobman.com/en/posts/mastering-transaction/),
[Optimize SwiftUI performance with Instruments, WWDC25](https://dev.to/arshtechpro/wwdc-2025-optimize-swiftui-performance-with-instruments-4o4j)).

`QuickReflectionView.swift:265-267` and `:335-339` already violate this: six
`.animation(_:value:)` modifiers on two container `Group`/`ActionStack` nodes.
It works today because the tree is shallow, but it is the wrong shape to copy
into a design system.

## Key Findings

1. **Motion is the one design dimension 0060 left untokenized**, and the
   evidence is four indistinguishable magic durations in the 0.2-0.28 band.
2. **Reduce Motion is effectively unimplemented.** One reader, one file, nine
   hand-written ternaries; three animation sites ignore it outright. A shared
   modifier fixes the correctness problem and the duplication in the same
   stroke.
3. **The dead-feeling culprit is press feedback, not missing transitions.**
   19 `.buttonStyle(.plain)` sites with no pressed state. Fixing this is one
   `ButtonStyle` and touches no screen code.
4. **The iOS 17 floor is not a constraint here.** Springs, symbol effects,
   sensory feedback, numeric text, scroll transitions, phase and keyframe
   animators are all available on both floors. Only zoom (18) and glass morph
   (26) need gates, and the house pattern for gating already exists.
5. **Numbers are the product and none of them animate.** Every headline in the
   app is "a sentence with a number in it" by explicit design
   (`StatHeadline.swift` doc comment). `.numericText` is the treatment that
   design is asking for.
6. **The snapshot suite is the real design constraint.** State-driven motion is
   golden-safe; appear-driven motion is not. Any content-appear animation must
   be either gated behind a test-visible flag or confined to screens the
   suite does not render.
7. **The moment tier is genuinely small.** The app has three surfaces worth a
   one-off: the intercept's save, the home→mirror push, and the weekly review.
   Everything else is a settings screen or a list.
8. **The brand caps the ceiling, and that is a feature.** 0005's "no animation
   reads as judgmental" plus 0060's grayscale-except-the-costume rule mean the
   right answer is a *quiet* motion system. That is also the cheap answer, the
   fast answer, and the accessible answer.

## Options And Tradeoffs

### A. Where the motion tokens live

| Option | Pros | Cons |
| --- | --- | --- |
| **A1. `Tokens.Motion` nested in `Tokens.swift`** | One file for "the design system's values"; matches `Tokens.Space` | `Tokens.swift` is a *values* file with a strong doc-comment identity about colour; a modifier and a `ButtonStyle` do not belong in it |
| **A2. New `DesignSystem/Motion.swift`** (recommended) | Matches the one-file-per-concern layout (`Card`, `AppRow`, `DotPlot`, `GlassControl` are each their own file); holds tokens *and* the `.motion()` modifier *and* `PressableButtonStyle` together | One more file |
| **A3. No tokens; use `.smooth`/`.snappy` bare at call sites** | Zero abstraction | Reduce Motion stays hand-rolled at every site, which is the bug we have today |

**A2.** The tokens are inseparable from the modifier that applies them, and
`DesignSystem/` is already a folder of small single-purpose files.

### B. How Reduce Motion is honored

| Option | Pros | Cons |
| --- | --- | --- |
| **B1. Ternary at each call site** (today) | Explicit | 9 copies, 3 misses, no way to enforce |
| **B2. A `.motion(_:value:)` modifier that reads the environment and returns `nil` when reduced** (recommended) | Impossible to forget; one place to change the policy; call sites get shorter than they are today | A view that wants a *substitute* (cross-fade instead of morph) needs the escape hatch too |
| **B3. Override `Animation` resolution globally via a custom environment key** | Invisible to call sites | Fights SwiftUI rather than using it; unreadable at the point of use |

**B2**, plus a `reduceMotion` environment read still available for the two or
three places that need a genuine substitution rather than a removal. 0005's
litmus test ("morph becomes cross-fade") is a substitution case.

### C. How much motion, overall

| Option | Character | Verdict |
| --- | --- | --- |
| **C1. Minimal** — press feedback and nothing else | Safe, cheap | Under-delivers on the ask; the app still looks like a mockup |
| **C2. System-vocabulary defaults + a closed one-off list** (recommended) | Feels native and considered; every effect is one Apple already taught the user to read | Requires the snapshot goldens re-recorded once |
| **C3. Signature motion** — custom springs, staggered entrances, hero morphs everywhere | "Spiffiest" | Fights the brand, fights Reduce Motion, fights the snapshot suite, and adds maintenance to a two-person project |

**C2.** The best version of "spiffy" for *this* app is "indistinguishable from a
first-party Apple app", not "distinctive".

### D. Press feedback implementation

| Option | Pros | Cons |
| --- | --- | --- |
| **D1. Custom `PressableButtonStyle` in the design system** (recommended) | One definition; tunable; applies to `PrimaryAction`, `SecondaryAction`, `AppRow`, and the 19 `.plain` sites by search-and-replace | Must be applied at each site (or wrapped by the DS components, which covers most of them) |
| **D2. Adopt system `.borderless`** | No custom code | Reintroduces accent tinting that 0060 removed on purpose |
| **D3. `.glassEffect(.interactive())` everywhere on 26+** | Native lift | Only on 26+; and 0005's rule is glass wraps *controls* on the functional layer, not every row |

**D1**, with scale and opacity both tokenized so the amount of "give" is a
single number in one file.

### E. iOS 18 / 26 features

| Option | Verdict |
| --- | --- |
| **E1. Wait until the floor is 18** | The floor exists for SwiftData and cooperative activation (`project.yml:5-8`); nobody is raising it soon. Waiting means never. |
| **E2. Gate and adopt** (recommended) | `if #available` around the zoom transition and glass morphing, exactly as `GlassControl.swift:29` does. Users on 17 get today's behaviour, which is fine; users on 18/26 get the better one. |

## Recommendation

### The two-tier model

```mermaid
flowchart TD
    subgraph SYS["System tier — defaults, inherited, no opt-in"]
        S1["PressableButtonStyle<br/>every action acknowledges touch"]
        S2["numericText on counts<br/>StatHeadline · AppRow.detail"]
        S3["symbolEffect verbs<br/>bounce = confirm · replace = toggle"]
        S4["sensoryFeedback tokens<br/>save · record · pause"]
        S5["content appear on charts<br/>DotPlot · MirrorView Charts"]
    end
    subgraph MOM["Moment tier — three deliberate one-offs"]
        M1["Intercept: prompt → confirmation morph"]
        M2["Home row → mirror zoom (iOS 18+)"]
        M3["Weekly review arrival"]
    end
    subgraph NO["Ruled out, on the record"]
        N1["bouncy springs"]
        N2["looping / ambient motion"]
        N3["confetti · streaks · celebration"]
        N4["animated splash · parallax"]
    end
    T["DesignSystem/Motion.swift<br/>Motion tokens + .motion() + PressableButtonStyle"]
    T --> SYS
    T --> MOM
    style SYS fill:#e8f5e9,stroke:#2e7d32
    style MOM fill:#fff8e1,stroke:#f9a825
    style NO fill:#ffebee,stroke:#c62828
```

### The token set

Five names, no more. Each is a *meaning*, not a duration, exactly as
`Tokens.surface` is a meaning and not a hex value:

| Token | Value | Means |
| --- | --- | --- |
| `Motion.instant` | `.smooth(duration: 0.12)` | Press states, focus. Below the threshold where a user reads it as an animation at all. |
| `Motion.response` | `.snappy(duration: 0.22)` | The app answering a tap: a value changing, a control swapping. Replaces the 0.2 / 0.22 / 0.24 cluster. |
| `Motion.transition` | `.smooth(duration: 0.3)` | One state of a screen becoming another. Replaces the 0.28 pair. |
| `Motion.content` | `.smooth(duration: 0.45)` | Data arriving: chart marks, card contents. Deliberately the slowest, because it is the one motion the user *watches* rather than causes. |
| `Motion.live` | `.linear(duration: 0.06)` | Frame-rate-ish tracking of a live signal. Exactly one caller: `RecordingWave`. |

Duration scales with the size of the change, per the design-system literature.
Curve follows meaning: `.snappy` only where the user caused it, `.smooth`
everywhere else, `.bouncy` never.

Haptics get three names on the same principle: `Motion.Feedback.committed`
(`.success`), `.picked` (`.selection`), `.toggled` (`.impact(weight: .light)`).

### What the intercept becomes

The intercept is the most-seen screen in the product and it is where the moment
tier earns its keep. Today, saving cross-fades the entire prompt block out and
the confirmation block in (`QuickReflectionView.swift:69-75`, `:504`). The
prompt and the confirmation are the *same slot* saying two things, and the
`ActionStack` invariant already guarantees the buttons below do not move.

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
    note right of Recording
        Motion.live drives the waveform
        Feedback.toggled on start AND stop
    end note
    note right of Saved
        Motion.transition, ONE morph not two fades
        numericText rolls the reach count in
        Feedback.committed (replaces the UIKit generator)
    end note
```

The rule that survives untouched: **nothing animates before the first frame.**
The cover's presentation is the system's; `start()` logs the reach in `.task`
and no motion may gate it.

### How a value change flows

```mermaid
sequenceDiagram
    participant U as User
    participant Q as QuickReflectionView
    participant DB as SwiftData
    participant H as Home (TargetsListView)
    participant DS as Design system

    U->>Q: taps "Save reflection"
    Q->>DS: Feedback.committed (immediate, before any await)
    Q->>DB: saveContent() + countReachesToday()
    Q->>Q: withAnimation(Motion.transition) { saved = true }
    Note over Q: prompt slot becomes confirmation slot,<br/>ActionStack keeps the capsule on the same pixels
    Q->>DS: StatHeadline rolls "3" → "4" via numericText
    U->>Q: taps "Open Reddit"
    Q->>H: cover dismisses, refreshToday() fires
    H->>DS: AppRow.detail rolls "14 today" → "15 today"
    Note over H: the number the user just caused visibly increments,<br/>which is the whole "faster" perception win
```

### Reduce Motion policy

```mermaid
flowchart LR
    A[".motion(token, value:)"] --> B{accessibilityReduceMotion?}
    B -- no --> C["apply the token"]
    B -- yes --> D{"does the effect<br/>carry meaning?"}
    D -- "no (decorative:<br/>scale, slide, morph)" --> E["nil — state changes instantly"]
    D -- "yes (a → b is<br/>otherwise ambiguous)" --> F["substitute a cross-fade<br/>at Motion.response"]
    G["Feedback.*"] --> H["unaffected — haptics are not motion"]
    style E fill:#e8f5e9,stroke:#2e7d32
    style F fill:#fff8e1,stroke:#f9a825
```

The default is removal, because in this app almost every effect is confirming
something the copy already says. The substitution branch exists for the wrapped
carousel's `.scrollTransition` and the iOS 26 glass morph, which is precisely
0005's stated rule.

### Phasing

**Phase 1 — the floor (no visual risk, largest perceived win).**
`Motion.swift` with tokens, `.motion()`, `PressableButtonStyle`, `Feedback`.
Wire the button style into `PrimaryAction` / `SecondaryAction` / `AppRow`.
Replace the two UIKit feedback generators. Replace all nine `reduceMotion ? nil`
ternaries with `.motion()`, and give the three unguarded sites their gate.

**Phase 2 — the numbers.** `.numericText` on `StatHeadline` and
`AppRow.detail`, with `.monospacedDigit()`. Re-record goldens.

**Phase 3 — the glyphs.** `.symbolEffect(.bounce)` on the mic at record start
and the resume glyph; `.contentTransition(.symbolEffect(.replace))` where a
glyph swaps meaning (mic ↔ waveform, the unviewed dot). Nothing else — the
vocabulary is only useful if it stays honest.

**Phase 4 — the moments.** The intercept morph; the home→mirror zoom on 18+;
the mirror's chart content-appear; the wrapped review's arrival.

**Phase 5 — glass morph on 26+**, if it still looks worth it after 1-4. It
probably does not carry its own weight given only two glass surfaces exist, and
that is a fine outcome to record.

## Example Code

### `DesignSystem/Motion.swift` — the whole new file

```swift
import SwiftUI

/// The app's motion tokens (0066), the time dimension 0060 left out. Views name
/// *meanings* only, exactly as they name semantic colours: `Motion.response`,
/// never `.snappy(duration: 0.22)`. Four indistinguishable durations in the
/// 0.2-0.28 band is what this file exists to end.
///
/// Curve follows meaning. `.snappy` is reserved for motion the user *caused*
/// with a tap this instant; `.smooth` (critically damped, no overshoot) carries
/// everything else. `.bouncy` appears nowhere in this app on purpose: the
/// mirror does not celebrate (0005 — "no copy or animation reads as
/// judgmental").
///
/// Duration scales with the size of the change, per standard motion-token
/// practice: a press is 0.12, a screen state is 0.3, data arriving is 0.45.
enum Motion {
    /// Press states and focus. Below the threshold where it reads as animation.
    static let instant    = Animation.smooth(duration: 0.12)
    /// The app answering a tap: a value changing, a control swapping in place.
    static let response   = Animation.snappy(duration: 0.22)
    /// One state of a screen becoming another.
    static let transition = Animation.smooth(duration: 0.3)
    /// Data arriving: chart marks, card contents. The slowest, because it is
    /// the one motion the user watches rather than causes.
    static let content    = Animation.smooth(duration: 0.45)
    /// Frame-rate tracking of a live signal. One caller: RecordingWave.
    static let live       = Animation.linear(duration: 0.06)

    /// How far a pressed control gives, and how much it dims. One number each,
    /// so the amount of "give" in the whole app is tunable from this line.
    static let pressScale: CGFloat   = 0.97
    static let pressOpacity: Double  = 0.85

    /// Haptics, named for what happened rather than for the waveform. Not
    /// motion: these are deliberately NOT suppressed by Reduce Motion, which is
    /// a setting about visual movement.
    enum Feedback {
        static let committed = SensoryFeedback.success
        static let picked    = SensoryFeedback.selection
        static let toggled   = SensoryFeedback.impact(weight: .light)
    }
}

extension View {
    /// Implicit animation with the Reduce Motion policy folded in, so no call
    /// site can forget it (nine hand-written `reduceMotion ? nil :` ternaries
    /// in one file, and three sites that missed, is what this replaces).
    ///
    /// Attach at the LEAF that animates, never on a container: an implicit
    /// animation on a container propagates through the whole subtree, at a cost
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
/// was the right call in 0060 (it strips the accent tint that would fight the
/// token palette) but it strips the pressed state too, and nothing replaced it:
/// 19 call sites where pressing changes nothing at all until the next screen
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

### `DesignSystem/ActionStack.swift` — the one-line-per-component change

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
+        .buttonStyle(.pressable)   // 0066 — .plain shipped no pressed state
     }
 }
```

`SecondaryAction` takes the identical change. That is 100% of the app's
bottom-of-screen actions covered by two lines.

### `DesignSystem/StatHeadline.swift` — the number rolls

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

Call sites pass the count they already computed:
`StatHeadline(todayHeadline, value: appReaches.count)` in
`TargetsListView.swift:319`, `StatHeadline(todayHeadline, value: reachesToday)`
in `MirrorView.swift:186`. `AppRow` gets the same treatment on `detail`.

### `DesignSystem/DotPlot.swift` — the dots arrive

```swift
 private func dotColumn(_ count: Int, muted: Bool) -> some View {
     VStack(spacing: 5) {
         ForEach(0..<min(count, maxDots), id: \.self) { _ in
             Circle()
                 .fill(muted ? Tokens.chartMuted : Tokens.chartPrimary)
                 .frame(width: dot, height: dot)
+                .transition(.scale(scale: 0.4).combined(with: .opacity))
         }
     }
     .frame(maxWidth: .infinity, alignment: .bottom)
+    // Leaf-scoped, driven by the DATA, not by onAppear: a dot animates in when
+    // a reach is logged, and a snapshot render (no state change) is unaffected.
+    .motion(Motion.content, value: count)
 }
```

This is the pattern that keeps `ComponentSnapshotTests` deterministic: the
animation is keyed to a value that never changes during a golden capture.

### The intercept's save morph

```swift
 var body: some View {
     ZStack {
         Tokens.surface.ignoresSafeArea()
         VStack(alignment: .leading, spacing: 0) {
             header
             if saved { savedConfirmation } else { promptBlock; middle; footer }
         }
+        // One slot saying two things, so it moves once instead of cross-fading
+        // twice. The ActionStack invariant already pins the capsule, so only
+        // the sentence above it travels.
+        .motion(Motion.transition, value: saved)
     }
+    .sensoryFeedback(Motion.Feedback.committed, trigger: saved)
+    .sensoryFeedback(Motion.Feedback.toggled, trigger: isRecording)
 }
```

and the two `UIKit` generators go away:

```swift
     private func save() {
         guard !saved else { return }
         discardLiveRecording()
         saveContent()
         reachCountToday = countReachesToday()
-        #if os(iOS)
-        UINotificationFeedbackGenerator().notificationOccurred(.success)
-        #endif
-        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { saved = true }
+        // Haptic is now declarative (.sensoryFeedback on `saved`), so it fires
+        // on the Mac target's path too and needs no #if.
+        saved = true
     }
```

### Home row → mirror zoom (iOS 18+, invisible on 17)

```swift
// TargetsListView
@Namespace private var mirrorZoom

Card {
    ForEach(...) { index, row in
        NavigationLink(value: row.id) { AppRow(name: row.name, detail: row.count) }
            .buttonStyle(.pressable)
            .zoomSource(row.id, in: mirrorZoom)      // shim, below
    }
}
.navigationDestination(for: UUID.self) { id in
    mirrorDestination(id).zoomDestination(id, in: mirrorZoom)
}
```

with the availability gate kept in `PlatformCompat.swift`, where the house
already puts this kind of shim:

```swift
extension View {
    /// `.matchedTransitionSource` — iOS 18 / macOS 15. Below that the default
    /// push runs, which is exactly today's behaviour.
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

### The mirror's charts, on arrival

```swift
Chart(dailyReaches(lastDays: 14)) { point in
    BarMark(x: .value("Day", point.day, unit: .day),
            y: .value("Reaches", point.count))
        .foregroundStyle(point.isThisWeek ? Tokens.chartPrimary : Tokens.chartMuted)
}
.chartYScale(domain: 0...maxBar)     // pinned, so the grow-in doesn't rescale
.motion(Motion.content, value: reaches.count)
```

The mirror is a destination, not the launch path (0005), so it can afford the
0.45s. The home cannot and does not get this.

## Risks And Open Questions

- **Snapshot goldens.** Phases 2-4 change rendered pixels (monospaced digits
  are wider than proportional ones). Every golden in
  `AttentionMirrorTests/ComponentSnapshots/` must be re-recorded, in both
  appearances, on the pinned runtime. Mitigation: do it once, at the end of
  phase 2, and eyeball the diff rather than accepting it blind.
  **Open:** does `.contentTransition(.numericText(value:))` change the *resting*
  rasterization of a `Text` at all, or only its transition? If it does not, only
  `.monospacedDigit()` moves pixels and the diff is small and predictable.
- **Appear-driven motion is a golden hazard.** The recommendation deliberately
  keys every animation to a data value rather than `onAppear`, so a synchronous
  render captures the settled state. If a future one-off genuinely needs an
  entrance, it needs a test-visible off switch, and that switch needs to be in
  the design system, not in the view.
- **Brand drift.** Five defaults is a small number today and a large number
  after three more explorations add "just one more". Mitigation: the ruled-out
  list in this document is normative, and `Motion.swift`'s doc comment should
  carry it so it is read at the moment someone reaches for `.bouncy`.
- **The intercept's latency budget.** Cold-start → Shortcuts → cover. Adding
  `.sensoryFeedback` modifiers to that view costs nothing at render, but a
  content-appear animation there would cost the one thing that path cannot
  spend. **Nothing in the moment tier touches the intercept's entrance**, only
  its internal state changes, and that boundary should be stated in the code.
- **Haptics as a setting.** Three new haptic triggers on the most-fired screen
  in the app is a meaningful change to how the product feels in a pocket. The
  system Settings toggle covers system haptics, but some users want an app-level
  one. **Open:** does this earn a row in `SettingsView`, or is that a setting
  nobody asks for? Recommendation: ship without it, add it if anyone mentions it.
- **`.sensoryFeedback` on the Mac.** It compiles on macOS 14 and no-ops without
  haptic hardware, which is the desired behaviour, but `AttentionMirrorMac`'s
  `ReflectionPanel` should be checked on real hardware rather than assumed.
- **Reduce Motion vs. the wrapped carousel.** `.scrollTransition`
  (`WrappedReviewView.swift:131-135`) is scale + opacity tied to scroll
  position, not to a state change, so `.motion()` cannot gate it. It needs an
  explicit `reduceMotion` read that flattens the scale to 1 and leaves the
  opacity. This is the substitution branch of the policy diagram and the one
  place it is load-bearing.
- **`PressableButtonStyle` on `NavigationLink`.** A `NavigationLink` wrapping
  `AppRow` with `.buttonStyle(.pressable)` should press correctly, but link
  buttons have historically had quirks with custom styles inside `List` vs.
  `ScrollView`. The home uses a `ScrollView` + `Card` (0060, option D), which is
  the friendlier case. Verify on device before rolling it across all 19 sites.
- **Does the zoom transition survive the `@Query` hang workaround?** The home
  fetches today's reaches by hand specifically because a same-model `@Query` in
  parent and pushed child hangs the app (`TargetsListView.swift:44-48`, and the
  standing memory note about it). A zoom transition holds both views on screen
  simultaneously for longer than a push does. **Open, and worth testing early**
  — this is the one item in phase 4 that could be blocked by something
  structural.

## Implementation Checklist

### Phase 1 — the floor

- [ ] Add `AttentionMirror/DesignSystem/Motion.swift` with `Motion` tokens,
      `Motion.Feedback`, `.motion(_:value:)`, and `PressableButtonStyle`.
- [ ] Add the ruled-out list to `Motion.swift`'s doc comment (no `.bouncy`, no
      looping motion, no celebration), citing 0005 and 0060.
- [ ] `PrimaryAction` and `SecondaryAction`: `.plain` → `.pressable`.
- [ ] `AppRow`: wrap for press response at the row level (via the call sites'
      `NavigationLink`/`Button`, not inside `AppRow` itself).
- [ ] Sweep the remaining `.buttonStyle(.plain)` sites (19 total, 8 files) and
      convert the ones that are real controls; leave any that are layout-only.
- [ ] Replace `QuickReflectionView.swift:501-503`'s
      `UINotificationFeedbackGenerator` with `.sensoryFeedback(...,
      trigger: saved)`.
- [ ] Replace `SectionIndexBar.swift:36`'s `UISelectionFeedbackGenerator` with
      `.sensoryFeedback(Motion.Feedback.picked, trigger:)`.
- [ ] Replace all nine `reduceMotion ? nil : .snappy(...)` sites in
      `QuickReflectionView` with `.motion(Motion.response/.transition, value:)`,
      moving each from its container onto the leaf that actually animates.
- [ ] Gate the three unguarded sites: `OnboardingFlow.swift:17`,
      `WrappedReviewView.swift:166`, and the carousel's `.scrollTransition`
      (the last one via an explicit `reduceMotion` read, per the policy).
- [ ] `RecordingWave.swift`'s `.linear(duration: 0.06)` → `Motion.live`.

### Phase 2 — the numbers

- [ ] `StatHeadline` gains `value: Int?`, `.monospacedDigit()`,
      `.contentTransition(.numericText(value:))`, `.motion(Motion.response,
      value:)`.
- [ ] `AppRow.detail` gains the same treatment, keyed to the count.
- [ ] Update the two `StatHeadline` call sites
      (`TargetsListView.swift:319`, `MirrorView.swift:186`) and the confirmation
      headline in `QuickReflectionView`.
- [ ] Re-record `ComponentSnapshotTests` goldens in both appearances; review the
      diff by eye, not by acceptance.

### Phase 3 — the glyphs

- [ ] `.symbolEffect(.bounce, value:)` on the intercept's mic at record start
      (on the `Image`, not the `Button`).
- [ ] `.contentTransition(.symbolEffect(.replace))` where a glyph changes
      meaning: `PausedBanner`'s zzz ↔ play, the settings gear, the unviewed dot.
- [ ] Nothing else. Resist `.pulse` and `.variableColor`; neither is honest here.

### Phase 4 — the moments

- [ ] Intercept: collapse the prompt→confirmation cross-fade into one
      `.motion(Motion.transition, value: saved)` on the shared slot.
- [ ] `DotPlot.dotColumn`: value-keyed scale+opacity transition at
      `Motion.content`.
- [ ] `MirrorView`'s two `Chart`s: pinned y-domain +
      `.motion(Motion.content, value: reaches.count)`.
- [ ] `PlatformCompat.swift`: add `zoomSource` / `zoomDestination` shims
      (iOS 18 / macOS 15, no-op below).
- [ ] Wire the home row → mirror zoom, and test it against the known
      parent/child `@Query` hazard **before** building on it.
- [ ] Weekly review arrival: a single `Motion.content` entrance on the first
      card, living in `WrappedReviewView`, not in `Tokens` (the costume is
      exempt).

### Phase 5 — glass, only if it earns it

- [ ] Prototype `GlassEffectContainer` + `.glassEffectID` for the intercept's
      ✕ and discard controls on iOS 26.
- [ ] Decide in writing whether two glass surfaces justify it. "No" is a fine
      answer and should be recorded in this document rather than left silent.

## Validation Checklist

- [ ] Every action in the app visibly gives under a finger: the primary capsule,
      the ghost, every home row, the pause sheet's options, the share bar.
- [ ] Logging a reach and returning to the home makes the app's count **roll**
      from N to N+1 rather than blink.
- [ ] The mirror's headline number rolls the same way after a manual reflection.
- [ ] Saving a reflection produces exactly one success haptic, on iOS, and no
      crash or duplicate on the Mac path.
- [ ] Starting and stopping a recording each produce one light haptic; cancelling
      does not produce a success one.
- [ ] **With Reduce Motion on:** no scale, no slide, no morph anywhere; every
      state change is instantaneous or a cross-fade; the wrapped carousel still
      pages (opacity only, scale flat at 1); haptics still fire.
- [ ] **With Reduce Transparency on:** unchanged from today — 0066 adds no new
      glass. (`GlassControl` already handles it.)
- [ ] At accessibility Dynamic Type sizes, `.monospacedDigit()` does not push any
      headline into an extra line it did not need before.
- [ ] `ComponentSnapshotTests` passes twice in a row on a clean run: no golden is
      timing-dependent.
- [ ] `DesignSystemTests` still passes, including the wrapped-costume
      appearance-invariance test.
- [ ] The intercept's time-to-first-frame after a Shortcuts trigger is
      indistinguishable from today's, measured on device, not in the Simulator.
- [ ] Scrolling the home and the mirror stays at 120Hz on device with a full
      history seeded (`DemoSeed.seedMirror`), with no dropped frames introduced
      by the chart or dot-plot transitions.
- [ ] No animation in the app reads as celebratory, congratulatory, or
      judgmental. Re-read every new effect against 0005's rule before merging.
- [ ] On iOS 17, the app behaves exactly as it does today wherever an 18+ or 26+
      feature was gated; verified on a 17 simulator.

## References

### In this repository

- `docs/explorations/0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md` —
  the design system this extends; tokens, components, and the phase structure.
- `docs/explorations/0005_[x]_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md` —
  the Reduce Motion / Reduce Transparency litmus tests, the "no animation reads
  as judgmental" rule, and the launch-path-stays-fast rule.
- `docs/explorations/0045_...` — the wrapped review, and its deliberate
  exemption from the app's neutral palette.
- `AttentionMirror/DesignSystem/` — `Tokens.swift`, `ActionStack.swift`,
  `Card.swift`, `AppRow.swift`, `DotPlot.swift`, `StatHeadline.swift`,
  `GlassControl.swift`, `PlatformCompat.swift`.
- `AttentionMirror/Reflection/QuickReflectionView.swift` — 14 of the app's 16
  animation sites, and both of its haptics.
- `AttentionMirrorTests/ComponentSnapshotTests.swift` — the golden harness that
  constrains what kind of motion is safe.

### External

- [Animate with springs (WWDC23)](https://wwdcnotes.com/documentation/wwdc23-10158-animate-with-springs/)
- [Understanding Spring Animations in SwiftUI](https://www.createwithswift.com/understanding-spring-animations-in-swiftui/)
- [SwiftUI animation timing](https://nilcoalescing.com/blog/AnimationTimingInSwiftUI/)
- [Animate symbols in your app (WWDC23)](https://developer.apple.com/videos/play/wwdc2023/10258/)
- [Symbol Effects: SwiftUI's built-in animation vocabulary](https://blakecrosley.com/blog/symbol-effects-vocabulary)
- [Animating SF Symbols in SwiftUI](https://nilcoalescing.com/blog/AnimatingSFSymbolsInSwiftUI/)
- [SwiftUI Sensory Feedback](https://useyourloaf.com/blog/swiftui-sensory-feedback/)
- [Sensory Feedback and Haptics in SwiftUI](https://bleepingswift.com/blog/sensory-feedback-haptics-swiftui)
- [SwiftUI contentTransition guide](https://swiftcrafted.dev/article/swiftui-contenttransition-ios-26-text-numeric-symbol)
- [Using the zoom navigation transition in SwiftUI](https://www.createwithswift.com/using-the-zoom-navigation-transition-in-swiftui/)
- [How to create zoom animations between views](https://www.hackingwithswift.com/quick-start/swiftui/how-to-create-zoom-animations-between-views)
- [Transforming glass views with glassEffectID](https://serialcoder.dev/text-tutorials/swiftui/transforming-glass-views-with-the-glasseffectid-modifier-in-swiftui/)
- [Mastering Liquid Glass in SwiftUI (iOS 26)](https://swiftcrafted.dev/article/mastering-liquid-glass-swiftui-complete-guide-ios-26-design-language)
- [Transactions and Animations (objc.io)](https://www.objc.io/blog/2021/11/25/transactions-and-animations/)
- [Mastering Transaction (fatbobman)](https://fatbobman.com/en/posts/mastering-transaction/)
- [Optimize SwiftUI performance with Instruments (WWDC25)](https://dev.to/arshtechpro/wwdc-2025-optimize-swiftui-performance-with-instruments-4o4j)
- [Carbon Design System — Motion](https://carbondesignsystem.com/elements/motion/overview/)
- [Material 3 — easing and duration tokens](https://m3.material.io/styles/motion/easing-and-duration/tokens-specs)
- [Hopper — core motion tokens](https://hopper.workleap.design/tokens/core/motion)
- [Animation/Motion Design Tokens](https://medium.com/@ogonzal87/animation-motion-design-tokens-8cf67ffa36e9)
- [5 steps for including motion design in your system](https://www.designsystems.com/5-steps-for-including-motion-design-in-your-system/)
- [Apple Design System breakdown](https://superdesign.dev/blog/apple-design-system)
