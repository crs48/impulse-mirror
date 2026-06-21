# Attention Mirror — Visual Design: Liquid Glass & the Data Aesthetic

> **Status:** Exploration. The visual/interaction layer for everything in
> [0001](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)–[0004](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md).
> Defines the look, the layout, the data visualizations (the "git‑open‑log"
> heatmap, sparkline buttons), and the playful "sit with it" micro‑interactions.
> iOS 26 introduces Liquid Glass; see the fallback note for the 17/18 floor the
> prior docs assumed.

> **Implemented:** the two-zone layout, `GlassControl` (glass↔material), the git-open-log heatmap, sparklines, and the 'sit with it' timer flow. The bivariate-precision toggle and exhaustive accessibility passes are partial.

## Problem Statement

The app should feel **neutral, native, and self‑effacing** — Apple's own UI
vocabulary, SF Symbols, system materials, and **a lot of Liquid Glass** — so the
*data* is the star and the app "fades into the background." Concretely the user
wants:

- **Liquid Glass everywhere it belongs**, with buttons that feel like tactile,
  interactable glass when tapped (light, refraction, a little give).
- **A two‑zone layout: data on the top half, buttons on the bottom half.**
- **Rich, neutral data renderings** up top — "you usually open this at this time
  of day," "rare for you to be here now," and a **GitHub‑contribution‑style
  heatmap** ("git‑open‑log") where each day is a dot: **dot size ∝ number of
  opens, dot darkness/opacity ∝ time spent**. Grayscale, white→gray→black.
- **Sparkline buttons** in the bottom cluster, each carrying its own trend ("you
  often open this because you're bored").
- **Playful, curious, never‑judgmental micro‑interactions**: "want to sit in the
  boredom for a minute?" → a calm one‑minute countdown → "how was that? another
  minute? stretch? water? sun? walk? call a friend? just open the app already —
  tired of these messages?" Always dismissible; every choice tracked; the goal is
  awareness, never shame.

The design question: how do we render all of this so it's beautiful, legible,
accessible, *fast on the critical path*, and on‑brand with Apple — without the
glass and the playfulness fighting the data?

## Executive Summary

- **The user's instinct maps 1:1 onto Apple's own rule.** Apple's HIG says
  **Liquid Glass belongs in the functional layer (controls, navigation, transient
  UI) and *never* in the content layer** ([Apple HIG via Liquid Glass references](https://github.com/conorluddy/LiquidGlassReference)).
  So **data‑top / buttons‑bottom is literally Apple's content‑vs‑controls split**:
  the **top half is the content layer (opaque, neutral, the data — no glass)**;
  the **bottom half is the functional layer (Liquid Glass controls)**. The same
  split is *also* the **thumb‑zone optimum** — Hoober's research (1,300+ users,
  49% one‑handed, 75% thumb‑driven) puts the reachable "Easy" zone at the
  bottom‑center and the painful "Ow" zone at the top ([Smashing: the Thumb Zone](https://www.smashingmagazine.com/2016/09/the-thumb-zone-designing-for-mobile-users/)).
  And it's **Tufte‑aligned**: maximal data‑ink up top, glass chrome kept out of
  the data ([Tufte: sparkline theory](https://www.edwardtufte.com/notebook/sparkline-theory-and-practice-edward-tufte/)).
  Three independent rationales, one layout.
- **One hard rule falls out of this: data never sits *on* glass.** A sparkline or
  heatmap must render on a **legible, opaque/material surface**; glass *frames*
  controls, it doesn't *back* data. This is the single most important guardrail
  for "lots of glass" + "data takes precedence" to coexist.
- **The "git‑open‑log" heatmap is a beautiful, deliberately *impressionistic*
  mirror.** Encoding two variables on one dot (size ∝ opens, opacity ∝ duration)
  is **perceptually imprecise** — lightness/opacity is nonlinear and weak for
  exact comparison. That's *fine and on‑brand*: it's a **reflective texture of
  your month, not a dashboard to optimize**. Make it glanceable, grayscale
  (colorblind‑safe by construction), tap‑for‑exact‑numbers, with a single‑variable
  toggle for clarity.
- **Liquid Glass is iOS 26+.** Prior docs assumed an iOS 17/18 floor (Shortcuts,
  Foundation Models at 18.2). Recommendation: **progressive enhancement** — a
  `GlassControl` abstraction that resolves to real `.glassEffect` on iOS 26 and
  `.regularMaterial`/`.ultraThinMaterial` below — so the core flow runs broadly
  while iOS 26 gets the full liquid feel. Always test with **Reduce Transparency**
  on: *"if your app breaks with that setting, it's not Liquid Glass, it's just
  decoration"* ([Liquid Glass reference](https://github.com/conorluddy/LiquidGlassReference)).
- **The "sit with it" flows are an *offer, not a gate*.** They must honor 0001's
  non‑blocking covenant (Proceed/Dismiss always one tap away) and 0002's
  ACT/urge‑surfing, non‑shaming framing. Build them with `TimelineView` +
  Liquid Glass morphing (`glassEffectID`) + `.symbolEffect` + `.sensoryFeedback`,
  and **track every branch** (started / completed / bailed / "just open it" /
  "tired of these messages"), feeding the same mirror.

## Current State In The Repository

Still pre‑code; this defines the view layer over prior seams:

- **`Mirror/` (Swift Charts)** from 0001/0003 is where the heatmap + sparklines
  live; this doc specifies *how they look*.
- **0001's reflection screen** and **0003's reason buttons** are the bottom‑half
  glass controls; **0003's fast‑path cap (≤6 buttons)** governs how many glass
  buttons appear at once.
- **0004's check‑ins** reuse the same two‑zone aesthetic and the "sit with it"
  pattern is a sibling of the mid‑session check‑in.
- **iOS floor:** 0001 (Shortcuts/App Intents) works on 17+; 0003's Foundation
  Models path is 18.2+; **Liquid Glass is 26+** — reconciled via the progressive
  enhancement abstraction below.
- [`README.md`](../../README.md)'s "neutral, native, local‑first" framing is the
  north star.

Proposed view‑layer additions:

```
AttentionMirror/
  DesignSystem/      # NEW: GlassControl, tokens (spacing, type, grayscale ramp),
                     #      ReduceTransparency/Motion-aware wrappers
  Mirror/
    Heatmap/         # NEW: bivariate "git-open-log" calendar grid
    Sparkline/       # NEW: word-sized trend marks for buttons
  Reflection/        # two-zone scaffold: ContentLayer (top) + ControlLayer (bottom)
  SitWith/           # NEW: the playful timer + embodied-alternatives flow
```

## External Research

### Liquid Glass — the API and the one rule that matters

- **APIs (iOS 26):** `.glassEffect(_:in:)` renders depth‑aware glass;
  `GlassEffectContainer` blends overlapping glass shapes into one, applies
  consistent lighting/blur, enables morphing, and **improves rendering
  performance** (batch the glass); `.glassEffectID(_:in:)` shares identity for
  fluid morph transitions; `.buttonStyle(.glass)` / `.glassProminent` style
  buttons; `.glassEffect(.regular.interactive())` makes glass that **responds to
  touch** — the "feels interactable" tap the user wants
  ([glassEffectContainer explainer](https://dev.to/arshtechpro/understanding-glasseffectcontainer-in-ios-26-2n8p),
  [Liquid Glass SwiftUI patterns](https://blakecrosley.com/blog/liquid-glass-swiftui-patterns),
  [Liquid Glass cheatsheet](https://github.com/GonzaloFuentes28/LiquidGlassCheatsheet)).
- **The rule:** **Liquid Glass is for the functional layer, not the content
  layer.** Glass on data is an anti‑pattern; glass‑on‑glass is an anti‑pattern.
- **Accessibility:** honor **Reduce Transparency**, **Increase Contrast**,
  **Reduce Motion**; the litmus test — *break with Reduce Transparency on = it
  was decoration, not Liquid Glass* ([reference](https://github.com/conorluddy/LiquidGlassReference)).

### The heatmap: GitHub‑contribution grid + bivariate encoding

- A GitHub‑style contribution calendar is a **week‑of‑year × weekday grid**;
  it's directly reproducible in **Swift Charts** with `RectangleMark`/`PointMark`,
  `foregroundStyle` for the value, and `clipShape` for the dot
  ([GitHub contribution graph with Swift Charts](https://artemnovichkov.com/blog/github-contribution-graph-swift-charts)).
- **Bivariate (dual) encoding caution:** size is a decent magnitude channel;
  **lightness/opacity is perceptually nonlinear and weak for precise reading**,
  and combining two channels on one mark raises cognitive load. Use it for
  *gestalt texture*, not exact lookups; offer tap‑to‑reveal exact numbers and a
  single‑variable toggle. Grayscale is inherently **colorblind‑safe**.

### Layout ergonomics: the thumb zone

- Hoober: ~**49% one‑handed**, **75% thumb‑driven**; **Easy** zone =
  bottom‑center, **Ow** zone = top corners ([Smashing](https://www.smashingmagazine.com/2016/09/the-thumb-zone-designing-for-mobile-users/),
  [Parachute: thumb zone guide](https://parachutedesign.ca/blog/thumb-zone-ux/)).
  Frequently‑tapped controls belong at the bottom — which is also where Apple
  floats Liquid Glass tab bars/toolbars. Buttons‑bottom is reachable *and*
  idiomatic.

### Visualization philosophy: Tufte

- **Sparklines** — "data‑intense, design‑simple, word‑sized graphics" (Tufte
  coined the term) — exactly the button trend marks. **Maximize data‑ink, cut
  chartjunk**; **small multiples** for comparison (the heatmap's days, the
  per‑reason sparklines) ([Tufte sparklines](https://www.edwardtufte.com/notebook/sparkline-theory-and-practice-edward-tufte/),
  [Tufte data‑ink principles](https://jtr13.github.io/cc19/tuftes-principles-of-data-ink.html)).
  A neutral grayscale, low‑chrome aesthetic *is* the Tufte prescription — and the
  user's stated goal.

## Key Findings

1. **Data‑top / controls‑bottom is over‑determined** — Apple's glass rule,
   thumb‑zone ergonomics, and Tufte all point to the same split. Adopt it as the
   app's structural invariant.
2. **Data never sits on glass.** Glass frames controls; data renders on opaque/
   material surfaces. This resolves the only real tension between "lots of glass"
   and "data takes precedence."
3. **The heatmap is a mirror, not a meter.** Bivariate size+opacity is gorgeous
   and gestalt but imprecise — and that *fits* the non‑judgmental ethos. Don't
   pretend it's exact; let tapping reveal the numbers.
4. **Liquid Glass needs a fallback.** It's 26+; progressive‑enhance so the core
   intervention still ships to the 17/18 base the prior docs assumed.
5. **Glass must survive Reduce Transparency / Motion / Contrast** or it's
   decoration. Accessibility is a build requirement, not a polish pass.
6. **Playfulness must stay non‑blocking.** "Sit with it" is an *offer* with a
   permanent one‑tap out; every branch (including "tired of these messages") is
   tracked and feeds the mirror; cadence is adaptive (0004) so it never nags.
7. **Keep the launch screen fast.** The full heatmap lives in the dashboard; the
   *launch* top‑half shows one glanceable trend, so Proceed/Dismiss stay instant
   (0001/0003 friction caps).

## Options And Tradeoffs

### The two‑zone scaffold (content vs. controls)

```mermaid
flowchart TB
    subgraph SCREEN["A reflection / mirror screen"]
      direction TB
      subgraph TOP["CONTENT LAYER — top half (opaque, neutral, NO glass)"]
        direction TB
        T1["Glanceable trend: 'You usually open Instagram around now'"]
        T2["git-open-log heatmap (dashboard) — grayscale dots"]
        T3["Tufte sparklines / small multiples"]
      end
      subgraph BOT["FUNCTIONAL LAYER — bottom half (Liquid Glass, thumb zone)"]
        direction LR
        B1["Glass reason button + inline sparkline (on a material chip)"]
        B2["Glass button"]
        B3["Proceed / Dismiss (always reachable)"]
      end
    end
    TOP -. "data renders on material, never on glass" .- BOT
    style TOP fill:#f5f5f5,stroke:#333
    style BOT fill:#e8eef5,stroke:#2e7d32
```

| Layout | Reach | Glass‑correctness | Data legibility | Verdict |
|---|---|---|---|---|
| **Data top / controls bottom (glass)** | ✅ thumb zone | ✅ HIG content/control split | ✅ data on opaque top | **Adopt** |
| Controls top / data bottom | ❌ "Ow" zone taps | ✅ | ✅ | rejected (reach) |
| Glass over full‑screen data | ✅ | ❌ glass‑on‑content | ❌ | rejected (anti‑pattern) |

### Heatmap encoding (the "git‑open‑log")

| Channel | Mapped to | Strength | Caveat |
|---|---|---|---|
| **Dot size** | # of opens that day | good for magnitude | tiny dots hard to compare |
| **Dot opacity/darkness** | time spent that day | nonlinear, weak precision | duration is *estimated* (0004) |
| Alt: single‑var darkness | opens **or** duration | clearer | loses the second variable |

**Recommendation:** ship the bivariate dot as the *default beautiful texture*,
grayscale; **tap a day → exact numbers**; add a **toggle** ("size: opens · shade:
time" ↔ single‑variable) for users who want precision; obey **Increase Contrast**
(thicken outlines, widen the shade ramp).

### Sparkline‑in‑button legibility

| Approach | Pros | Cons |
|---|---|---|
| Sparkline directly on glass | most "liquid" | ❌ data illegible over varying bg |
| **Sparkline on a material chip inside the glass button (recommend)** | legible + still glassy chrome | slightly more layering |
| Sparkline only in dashboard, plain label on button | simplest | loses the at‑a‑glance trend the user wants |

### Liquid Glass availability

| Strategy | Pro | Con |
|---|---|---|
| **Progressive enhancement (recommend)** | core ships to 17/18; 26 gets full glass | a small abstraction to maintain |
| Raise floor to iOS 26 | simplest code, purest look | cuts off the install base in 2026 |
| No glass, materials only | works everywhere | misses the requested aesthetic |

## Recommendation

**Adopt data‑top / controls‑bottom as a structural invariant; put Liquid Glass
only on the bottom control layer; render all data on opaque/material surfaces;
ship the bivariate heatmap as an impressionistic grayscale mirror with
tap‑for‑exact; and build the "sit with it" flows as non‑blocking, fully‑tracked,
ACT‑playful offers.**

1. **Design system (`DesignSystem/`):** a `GlassControl` wrapper (real glass on
   26, material fallback below, Reduce‑Transparency/Motion aware), a **neutral
   grayscale ramp**, SF Pro / **SF Rounded** for the friendly‑but‑calm voice,
   SF Symbols throughout, semantic colors, full Dynamic Type + dark mode.
2. **Two‑zone scaffold:** every reflection/check‑in/dashboard screen = an opaque
   **ContentLayer** (top) + a **ControlLayer** (bottom, `GlassEffectContainer`
   for batched perf + morphing). **Data never rendered on glass.**
3. **git‑open‑log heatmap:** Swift Charts grid, dot **size ∝ opens**, **opacity ∝
   duration**, grayscale; tap‑to‑reveal exacts; bivariate↔single toggle; honor
   Increase Contrast. Frame it as "the texture of your month," not a score.
4. **Sparkline buttons:** word‑sized Swift Charts trend on a **material chip
   inside** each glass button; on the *launch* screen keep it minimal so the path
   stays fast; full small‑multiples live in the dashboard.
5. **Interactive glass feel:** `.glassEffect(.regular.interactive())` +
   `.sensoryFeedback` + `.symbolEffect`; buttons morph via `glassEffectID` (e.g.
   "Sit 1 min" morphs into the timer ring, then into the follow‑up menu).
6. **"Sit with it" flows:** `TimelineView` calm countdown (a contracting ring /
   breathing bloom), **always dismissible**, **"just open it" always present**;
   an **embodied‑alternatives menu** (stretch / water / sun / walk / call a
   friend / pee) implemented as a 0003‑style **"alternatives pack"**; **adaptive
   cadence** (0004) so it backs off when skipped; **track every branch**.
7. **Keep the launch path fast; the rich mirror is a destination,** not a toll.

### The "sit with it" micro‑interaction (offer, never a gate)

```mermaid
stateDiagram-v2
    [*] --> Reason: user picks "Bored" (0003)
    Reason --> Offer: "Want to sit in the boredom for 1 min?"
    Offer --> JustOpen: "Just open it" (always present) --> LogOpen
    Offer --> Timer: "Okay, 1 minute"
    Timer --> Bailed: dismiss anytime --> LogBail
    Timer --> Done: ring completes (calm animation + soft haptic)
    Done --> Followup: "How was that?"
    Followup --> Again: "Another minute" --> Timer
    Followup --> Alternatives: "Try something else"
    Alternatives --> Embodied: stretch · water · sun · walk · call a friend · pee
    Embodied --> LogAlt
    Followup --> JustOpen
    Followup --> Tired: "Tired of these messages?" (rare, adaptive) --> LogOpen
    LogOpen --> [*]
    LogBail --> [*]
    LogAlt --> [*]
    note right of Offer
      Non-blocking (0001), ACT/urge-surfing (0002),
      never shaming. Every branch is data for the mirror.
    end note
```

### Glass button interaction states

```mermaid
stateDiagram-v2
    [*] --> Rest: .glassEffect(.regular.interactive())
    Rest --> Pressed: touch — light bends, subtle scale, .sensoryFeedback
    Pressed --> Morph: glassEffectID match (button -> timer -> menu)
    Pressed --> Rest: release without commit
    Morph --> Acted: run action (Proceed / start timer / pick alt)
    Acted --> [*]
    note right of Pressed
      Reduce Motion -> cross-fade instead of morph.
      Reduce Transparency -> solid material, same shape.
    end note
```

### Where each rendering lives

```mermaid
flowchart LR
    subgraph Launch["Launch reflection (FAST)"]
      L1[one glanceable trend line]
      L2[≤6 glass reason buttons + tiny sparkline]
    end
    subgraph Dash["Mirror dashboard (RICH)"]
      D1[full git-open-log heatmap]
      D2[per-reason small multiples]
      D3[skip-rate / session trends (0004)]
    end
    Launch -->|tap 'see my mirror'| Dash
    style Launch fill:#e8f5e9,stroke:#2e7d32
    style Dash fill:#f5f5f5,stroke:#333
```

## Example Code

> Illustrative, not compile‑checked. iOS 26 paths guarded for 17/18 fallback.

**`GlassControl` — progressive enhancement + accessibility:**

```swift
struct GlassControl<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var shape: AnyShape = AnyShape(Capsule())
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26, *), !reduceTransparency {
            content().glassEffect(.regular.interactive(), in: shape)   // real Liquid Glass
        } else {
            content().background(.regularMaterial, in: shape)          // legible fallback
        }
    }
}
```

**Two‑zone scaffold — data on top (opaque), glass controls on the bottom:**

```swift
struct ReflectionScreen: View {
    var body: some View {
        VStack(spacing: 0) {
            ContentLayer()                       // TOP: trend + (dashboard) heatmap — NO glass
                .frame(maxHeight: .infinity, alignment: .top)
                .background(.background)          // opaque; data renders here

            GlassEffectContainer(spacing: 12) {  // BOTTOM: batched glass, morphing, thumb zone
                ControlLayer()                   // reason buttons, Proceed/Dismiss
            }
            .padding(.horizontal).padding(.bottom, 8)
        }
    }
}
```

**Bivariate "git‑open‑log" heatmap (size ∝ opens, opacity ∝ duration):**

```swift
struct OpenLogHeatmap: View {
    let days: [DayStat]                          // opens:Int, minutes:Double (estimated, 0004)
    var body: some View {
        Chart(days) { d in
            PointMark(x: .value("Week", d.weekOfYear), y: .value("Weekday", d.weekday))
                .symbolSize(by: .value("Opens", d.opens))                 // SIZE = opens
                .foregroundStyle(.black.opacity(shade(d.minutes)))        // OPACITY = duration
        }
        .chartLegend(.hidden).chartXAxis(.hidden).chartYAxis(.hidden)     // Tufte: minimal chrome
        .accessibilityLabel("Open log; tap a day for exact counts")
    }
    func shade(_ minutes: Double) -> Double { min(1, 0.12 + minutes / 120) } // nonlinear-aware ramp
}
```

**Calm one‑minute "sit with it" ring with an always‑present out:**

```swift
struct SitWithItTimer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let seconds = 60
    @State private var start = Date.now
    var onDone: () -> Void; var onBail: () -> Void
    var body: some View {
        TimelineView(.animation) { ctx in
            let p = min(1, ctx.date.timeIntervalSince(start) / Double(seconds))
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 8)
                Circle().trim(from: 0, to: reduceMotion ? 1 : 1 - p)      // contracting ring
                    .stroke(.primary, style: .init(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(Double(seconds) * (1 - p)))").font(.system(.largeTitle, design: .rounded))
            }
            .sensoryFeedback(.success, trigger: p >= 1)
            .onChange(of: p >= 1) { if $1 { onDone() } }
            .overlay(alignment: .bottom) {
                Button("Just open it") { onBail() }                       // never blocking (0001)
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
    }
}
```

## Risks And Open Questions

- **Glass vs. data legibility.** Over‑glassing or data‑on‑glass kills readability.
  **Mitigation:** the "data never on glass" rule; material chips behind any data
  inside a control; audit every screen against the content/control split.
- **Bivariate heatmap is imprecise.** Users may misread size/opacity.
  **Mitigation:** frame as texture not score; tap‑for‑exact; single‑variable
  toggle; remember **duration is estimated** (0004) — don't imply false precision.
- **Accessibility regressions.** Reduce Transparency/Motion/Contrast, Dynamic Type
  at XXL, VoiceOver on charts. **Mitigation:** the Reduce‑Transparency litmus
  test in CI; `.accessibilityChartDescriptor` for the heatmap/sparklines; test at
  largest type sizes.
- **iOS 26 only.** Glass features absent on the install base. **Mitigation:**
  progressive enhancement; never gate core function on glass.
- **Performance.** Real‑time refraction/blur is GPU‑heavy. **Mitigation:**
  `GlassEffectContainer` to batch; cap simultaneous glass shapes; avoid glass in
  scrolling lists of data.
- **Playfulness fatigue.** "Tired of these messages?" and repeated prompts can
  annoy. **Mitigation:** adaptive backoff (0004), rare meta‑prompts, always an
  instant out, user‑tunable cadence.
- **Tone drift toward judgment.** Animations/copy could imply "you failed."
  **Mitigation:** neutral grayscale, no red/alarm, ACT‑framed copy (0002),
  celebrate noticing not abstinence.
- **Open question — accent color or pure monochrome?** Pure grayscale is most
  neutral and Tufte‑pure; a single restrained accent could aid affordance/
  wayfinding. Lean monochrome + system tint for interactive affordances; test.
- **Open question — SF Pro vs SF Rounded?** Rounded reads friendlier/playful;
  Pro reads more neutral/native. Possibly Rounded for prompts, Pro for data.
- **Open question — heatmap as dots vs. squares?** Dots feel softer/on‑brand;
  squares pack denser and read more "git." Prototype both.

## Implementation Checklist

- [ ] Build the **`DesignSystem/`**: `GlassControl` (glass↔material, a11y‑aware),
      grayscale ramp, type scale (SF Pro / SF Rounded), spacing tokens, dark mode.
- [ ] Implement the **two‑zone scaffold** (opaque `ContentLayer` + glass
      `ControlLayer` in a `GlassEffectContainer`) as the base for reflection,
      check‑in, and dashboard screens.
- [ ] Enforce **"data never on glass"**: material chips behind any in‑control data.
- [ ] Build the **git‑open‑log heatmap** (Swift Charts, size∝opens, opacity∝
      duration, grayscale) with tap‑for‑exact and a bivariate↔single toggle.
- [ ] Build **sparkline buttons** (word‑sized trend on a material chip inside the
      glass button); minimal on launch, full small‑multiples in the dashboard.
- [ ] Add **interactive glass** (`.interactive()`), `.sensoryFeedback`,
      `.symbolEffect`, and `glassEffectID` morphing for button→timer→menu.
- [ ] Build the **"sit with it"** flow: `TimelineView` countdown ring, always‑
      dismissible, "just open it" persistent, embodied‑alternatives pack, every
      branch logged to the mirror.
- [ ] Wire **adaptive cadence** (0004) so the playful prompts back off when
      skipped.
- [ ] Add **accessibility**: Reduce Transparency/Motion/Contrast fallbacks,
      `.accessibilityChartDescriptor`, Dynamic Type, VoiceOver labels.
- [ ] Keep the **launch path fast**: one glanceable trend up top; full mirror is a
      separate destination.

## Validation Checklist

- [ ] On every screen, the **top half renders data on an opaque surface** and the
      **bottom half is the only place glass appears**; no data sits on glass.
- [ ] With **Reduce Transparency on**, the app is fully legible and functional
      (glass → material), and nothing disappears.
- [ ] With **Reduce Motion on**, button morphs become cross‑fades and the timer
      ring doesn't animate distractingly.
- [ ] The **heatmap** renders grayscale dots whose size tracks opens and shade
      tracks duration; tapping a day shows exact counts; the single‑variable
      toggle works; Increase Contrast widens the ramp.
- [ ] **Sparkline buttons** are legible over light and dark backgrounds and at
      XXL Dynamic Type.
- [ ] Tapping a glass button gives interactive feedback (light/scale + haptic) and
      morphs to the next state on iOS 26; on ≤18 it's a clean material button.
- [ ] The **"sit with it"** timer is dismissible at every step; "just open it" is
      always reachable in one tap; bail/done/alternative/"tired of messages" each
      produce a distinct logged event visible in the mirror.
- [ ] VoiceOver describes the heatmap and sparklines via chart descriptors.
- [ ] No copy or animation reads as judgmental; palette stays neutral (no
      alarm/red on the critical path).

## References

- Liquid Glass:
  [Liquid Glass SwiftUI reference (HIG content/control rule, a11y litmus)](https://github.com/conorluddy/LiquidGlassReference) ·
  [GlassEffectContainer explainer](https://dev.to/arshtechpro/understanding-glasseffectcontainer-in-ios-26-2n8p) ·
  [Three Liquid Glass patterns from shipping](https://blakecrosley.com/blog/liquid-glass-swiftui-patterns) ·
  [Liquid Glass cheatsheet](https://github.com/GonzaloFuentes28/LiquidGlassCheatsheet)
- Heatmap / Swift Charts:
  [GitHub contribution graph with Swift Charts](https://artemnovichkov.com/blog/github-contribution-graph-swift-charts) ·
  [react-calendar-heatmap (design reference)](https://github.com/kevinsqi/react-calendar-heatmap)
- Thumb zone:
  [Smashing — The Thumb Zone](https://www.smashingmagazine.com/2016/09/the-thumb-zone-designing-for-mobile-users/) ·
  [Parachute — thumb zone guide](https://parachutedesign.ca/blog/thumb-zone-ux/)
- Tufte / data‑ink:
  [Tufte — sparkline theory & practice](https://www.edwardtufte.com/notebook/sparkline-theory-and-practice-edward-tufte/) ·
  [Tufte's data‑ink principles](https://jtr13.github.io/cc19/tuftes-principles-of-data-ink.html)
- Internal: [0001](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0002](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md) ·
  [0003](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md) ·
  [0004](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)
```
