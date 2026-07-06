# Haptics For Chip Selection And Key Moments

## Problem Statement

The chat's fast path — tapping a reason chip or a suggested-reply chip (our
"autocomplete suggestions") — is silent to the touch. Every probe card in the app
already ticks under your finger when you pick a wedge, a cell, or a mood; the
conversation's own chips do not. The ask: add haptics **only where they'd feel
really nice** — starting with selecting an autocomplete suggestion — and, if that
lands, extend the same taste to a small, deliberate set of other interactions.
The bar is *delight*, not coverage. Over-hapticizing is a known way to get the
whole feature disabled ("good haptics raise perceived quality; overuse gets the
feature turned off").

## Executive Summary

- **Yes, chip selection should tick.** It's the single most-repeated tap in the
  product and it's the one place our own convention (probe cards tick on
  `.selection`) is conspicuously *not* applied. A crisp `.selection` tick on
  reason / reply chips will feel immediately right because the muscle memory is
  already trained by the probes.
- **We already have the idiom.** The app uses SwiftUI's declarative
  `.sensoryFeedback(_:trigger:)` (iOS 17+) everywhere — nine call sites, all
  `.selection`/`.success`/`.impact`. No `UIFeedbackGenerator`, no Core Haptics.
  Adding chip haptics is ~10 lines, in-idiom, no new dependency.
- **There's a latent bug that proves the pitfall.** The legacy
  `ReflectionView` reason grid attaches `.sensoryFeedback(.selection, trigger: false)`
  — a *constant* trigger, so it **never fires**. The new chat chips must use a
  value that actually changes (an incrementing token), or they'll be just as
  silent while looking correct in the diff.
- **The opinionated call — align the nicest haptic with the healthiest choice.**
  Attention Mirror exists to add *mindful friction* before you open a distracting
  app. So haptics aren't just polish here — they're a reinforcement channel. Give
  the satisfying `.success` to **"put it down"**, a light `.selection` tick to
  **picks**, and — deliberately — **no reward haptic to "Open <app>."** Rewarding
  the open would train exactly the reflex we're trying to loosen.
- **Recommended tight set:** reason/reply chips (`.selection`), press-and-hold mic
  start/stop (`.impact`, also a consistency fix vs. the old view), the feeling
  emoji at close (`.selection`), and "put it down" (`.success`). Everything else
  (plain text send, Open, Back) starts silent; revisit only if device testing says
  it feels hollow.

## Current State In The Repository

### The haptic idiom is already established

All haptics are the SwiftUI declarative modifier, `.sensoryFeedback(_:trigger:)`,
introduced in iOS 17 (our deployment target — [`project.yml`](project.yml) sets
`iOS: "17.0"`). Nine call sites today:

| File | Line | Feedback | Trigger |
| --- | --- | --- | --- |
| [`Probes/Views/EmotionWheelCard.swift`](AttentionMirror/Probes/Views/EmotionWheelCard.swift:48) | 48 | `.selection` | `picked` (UUID?) |
| [`Probes/Views/MoodMeterCard.swift`](AttentionMirror/Probes/Views/MoodMeterCard.swift:34) | 34 | `.selection` | `SelectionToken(picked)` |
| [`Probes/Views/SliderProbeCard.swift`](AttentionMirror/Probes/Views/SliderProbeCard.swift:33) | 33 | `.selection` | `Int(level * 10)` (tenths) |
| [`Probes/Views/SocialBatteryCard.swift`](AttentionMirror/Probes/Views/SocialBatteryCard.swift:34) | 34 | `.selection` | `lastValue` |
| [`Probes/Views/BodyMapCard.swift`](AttentionMirror/Probes/Views/BodyMapCard.swift:46) | 46 | `.selection` | `picked` |
| [`Probes/Views/EnergyBatteryCard.swift`](AttentionMirror/Probes/Views/EnergyBatteryCard.swift:30) | 30 | `.selection` | `hover` |
| [`Probes/Views/ThisOrThatCard.swift`](AttentionMirror/Probes/Views/ThisOrThatCard.swift:24) | 24 | `.selection` | `picked` |
| [`Probes/Views/CommitDialCard.swift`](AttentionMirror/Probes/Views/CommitDialCard.swift:39) | 39 | `.selection` | `picked` |
| [`SitWith/SitWithFlow.swift`](AttentionMirror/SitWith/SitWithFlow.swift:46) | 46 | `.success` | `p >= 1` (ring completes) |
| [`Reflection/ReflectionView.swift`](AttentionMirror/Reflection/ReflectionView.swift:114) | 114 | `.impact` | `recorder.isRecording` |

So the vocabulary in use is: **`.selection`** = "I picked a value from a set"
(the light tick), **`.success`** = "a meaningful thing completed" (the two-tap
pattern), **`.impact`** = "a physical push happened" (record toggle). We should
extend that same vocabulary, not invent a new one.

### The gap: the chat chips are silent

The "autocomplete suggestions" are the reason chips and suggested-reply chips in
the **recommendation dock**. The tappable pill is `suggestionPill(_:)` in
[`Chat/ChatComposer.swift:215`](AttentionMirror/Chat/ChatComposer.swift:215):

```swift
private func suggestionPill(_ chip: ReplyChip) -> some View {
    Button { onChip(chip.action) } label: {
        GlassControl(shape: Capsule()) { … }
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(chip.label)
}
```

There is **no `.sensoryFeedback`** on the pill, the Open button, or anywhere in
the dock. `onChip` bubbles the tap up to
[`ReflectionChatView.handleChip(_:)`](AttentionMirror/Chat/ReflectionChatView.swift:377),
which switches on `ChatAction`:

```swift
private func handleChip(_ action: ChatAction) {
    switch action {
    case .reason(let label, let key): chooseReason(label: label, canonicalKey: key)
    case .reply(let text):            continueConversation(text)
    case .proceed:                    proceed()      // ← Open <app>
    case .breather:                   showBreather()
    case .introspect:                 goDeeper()
    case .leave:                      leave()        // ← "put it down"
    case .rewind:                     rewind()
    }
}
```

`handleChip` is the natural, semantics-aware seam: it already knows *which kind*
of action fired, so it can choose *which kind* of haptic (or none) to play.

### The prior-art bug that names the pitfall

The old grid-based [`ReflectionView`](AttentionMirror/Reflection/ReflectionView.swift:143)
attaches a haptic to each reason button:

```swift
.sensoryFeedback(.selection, trigger: false)   // ← never fires
```

`.sensoryFeedback` plays **only when the trigger value changes**. A constant
`false` never changes, so this tick has been dead the whole time. This is the
exact trap the chat implementation must avoid: the chips replace themselves the
instant you tap (the dialogue advances), so there's no lingering "selected" state
to bind to like the probe cards have — we need a value that *provably changes on
every tap* (an incrementing counter/token), not a state flag.

### What governs whether a haptic plays

- **System Haptics** (Settings → Sounds & Haptics → *System Haptics*).
  `.sensoryFeedback` honors it automatically — no code needed.
- **Reduce Motion is *not* the governor.** Haptics ≠ motion. The probe cards get
  this right: they gate the *scale animation* on
  `@Environment(\.accessibilityReduceMotion)` (e.g.
  [`EmotionWheelCard.swift:64`](AttentionMirror/Probes/Views/EmotionWheelCard.swift:64))
  but leave `.sensoryFeedback` unconditional. New code must follow the same split
  — do **not** wrap haptics in a `reduceMotion` check.
- **Device only.** The iOS Simulator does not play haptics; they require a
  physical Taptic Engine. Our target is iPhone-only
  (`TARGETED_DEVICE_FAMILY: "1"` in [`project.yml`](project.yml)), so every
  supported device has one — but see Risks: this can't be verified on the iOS 26
  sim we normally screenshot on.

## External Research

- **SwiftUI `.sensoryFeedback(_:trigger:)`** (iOS 17+) — the trigger must be
  `Equatable` and the feedback plays when it *changes*. A `condition` closure
  overload — `.sensoryFeedback(_:trigger:) { old, new in Bool }` — and a
  `feedback`-returning overload — `.sensoryFeedback(trigger:) { old, new in
  SensoryFeedback? }` — let one modifier map an event to different feedback (or
  none). (Use Your Loaf; Hacking with Swift; createwithswift.)
- **Apple HIG — Feedback / Playing haptics.** "Identify possible locations… then
  focus only on the elements where it can enhance the experience or communicate
  something important." Reserve the notification patterns (success/warning/error)
  for outcomes and the light selection tick for value changes. Three principles:
  **causality** (what visibly *caused* the tap should be what you feel),
  **harmony** (sound + haptics + visuals agree), **utility** (worth it from the
  user's side). "Overusing haptics will overwhelm people and diminish the value
  of what's really important." "Never make a haptic the only signal" (users can
  disable them) — we're always additive to a visible state change, so we're fine.
- **Best-practice consensus:** use predefined styles for their intended meaning,
  be consistent, don't overuse, and allow people to turn them off (the system
  toggle satisfies this; an in-app toggle is optional).
- **Platform note:** iPad has no haptic engine — irrelevant here (iPhone-only),
  but worth remembering if the target family ever widens.

## Key Findings

1. **Chip selection is the highest-leverage, lowest-risk add.** Most-frequent tap
   + an existing convention it's missing from = it will feel "finally, yes,"
   not "new gimmick."
2. **We're one incrementing token away from it.** The declarative pattern is
   already everywhere; the only new idea is a counter that changes per tap so the
   trigger actually fires (dodging the `trigger: false` bug).
3. **`handleChip` gives us free semantics.** Because the action type is known at
   the dispatch point, we can play *different* haptics for *different* meanings
   without threading anything through the presentational dock.
4. **Haptics can carry the product's values.** Ticking picks, celebrating "put it
   down" with `.success`, and *withholding* a reward from "Open" turns the Taptic
   Engine into a quiet nudge toward reflection. This is the creative heart of the
   feature and costs nothing extra.
5. **A consistency debt is worth clearing.** The chat's press-and-hold mic
   ([`ChatComposer.swift:90`](AttentionMirror/Chat/ChatComposer.swift:90)) has no
   haptic, while the old full-screen recorder does
   ([`ReflectionView.swift:114`](AttentionMirror/Reflection/ReflectionView.swift:114)).
   Push-to-talk *begs* for a physical bump on press and a lighter one on release.

## Options And Tradeoffs

### A. Where to attach the chip haptic

- **A1 — In the parent (`ReflectionChatView`), semantic triggers.** Add
  `@State` counters, bump them in `handleChip` per action kind, attach
  `.sensoryFeedback` to the chat body. **Pros:** the dock stays purely
  presentational (its stated contract); one place knows *meaning*, so per-action
  differentiation (tick vs. success vs. nothing) is trivial; robustly avoids the
  `trigger: false` trap. **Cons:** the haptic lives a layer above the button it
  describes (slightly less "causal" in code, though identical in feel).
  **← recommended.**
- **A2 — In the dock (`suggestionPill`), local trigger.** Give the dock its own
  tap counter and tick there. **Pros:** co-located with the button.
  **Cons:** the dock can't tell a reason chip from Open from "put it down"
  without new plumbing, so it either haptics *everything the same* (including
  Open — off-brand) or we pass feedback intent down as data. More surface for a
  presentational view.
- **A3 — Imperative `UISelectionFeedbackGenerator` in the button action.**
  **Pros:** precise, can `.prepare()` for lowest latency. **Cons:** breaks the
  all-declarative idiom the codebase deliberately uses; manual lifecycle; nothing
  else in the app does this. Rejected.

### B. Which feedback for which moment (the taste calls)

| Interaction | Feedback | Confidence it "feels really nice" | Rationale |
| --- | --- | --- | --- |
| **Reason chip / reply chip tap** (the ask) | `.selection` | **High** | Matches the probe-card tick; most-repeated tap; trains nothing bad. |
| **Press-and-hold mic** start / release | `.impact` (medium → light) | **High** | Push-to-talk *wants* a physical bump; also fixes chat-vs-legacy inconsistency. |
| **Feeling emoji at close** ([`FeelingRow`](AttentionMirror/Chat/FeelingRow.swift)) | `.selection` | **High** | It's a pick from a set — same class as a probe wedge. |
| **"Put it down" / leave** | `.success` | **High (and on-brand)** | The celebrated choice ([`leave()`: "That's a real win"](AttentionMirror/Chat/ReflectionChatView.swift:871)). Reward *this*. |
| **Back / rewind** | `.selection` (soft) | **Medium** | A mechanical "detent" feels nice stepping back; low stakes. Optional. |
| **Breather ends** ([`BreatherCard`](AttentionMirror/Chat/BreatherCard.swift)) | `.success` (gentle) | **Medium** | `SitWithTimer` already does this for the standalone flow; inline reuse is consistent. Verify it isn't jarring after a calm minute. |
| **Harness armed** (0029) | `.success` | **Medium** | "Locked in" confirmation. Nice, but rarer path. |
| **Plain text Send** (arrow-up) | *(none)* / `.impact(.light)` | **Low** | iMessage sends silently; a tick here risks the "buzzy app." Default off. |
| **Open `<app>`** (proceed) | **deliberately none** | n/a | Rewarding the open trains the reflex we're countering. Withhold on purpose. |

### C. The "Open" question — the one genuinely opinionated decision

Three defensible stances:

```mermaid
flowchart TD
    O["Tap: Open &lt;app&gt;"] --> Q{"What should it feel like?"}
    Q -->|"Reward it (.impact/.success)"| R["Satisfying 'go'.<br/>Risk: trains the exact<br/>reflex we fight."]
    Q -->|"Nothing (silent)"| S["Neutral. The nice<br/>feelings live on<br/>reflect &amp; put-it-down."]
    Q -->|"A heavier, 'are-you-sure' thud"| H["Friction as feeling.<br/>Risk: reads as punishment,<br/>feels preachy."]
    S -->|recommended| Done["Ship silent Open;<br/>reserve .success for<br/>'put it down'."]
```

**Recommendation: silent Open.** Not punishing, not rewarding — the pleasant
haptics accrue to reflecting and to putting the phone down, so the *texture* of
the app quietly favors the healthy path. This is easy to revisit (it's one
`case .proceed: break`), and worth a small A/B/opinion check with the owner.

## Recommendation

Ship a **tight, values-aligned set** in one pass:

1. **Reason & reply chips → `.selection`** (the headline ask).
2. **Press-and-hold mic → `.impact`** on the chat composer (medium on press,
   lighter on release), matching the legacy recorder.
3. **Feeling emoji at close → `.selection`.**
4. **"Put it down" (`.leave`) → `.success`.** Reserve the app's most rewarding
   haptic for its most-celebrated choice.
5. **Open, plain Send, Back → silent** for now (Back optionally `.selection` if
   it feels hollow on device).

Implement via **Option A1**: two `@State` triggers on `ReflectionChatView`,
bumped inside `handleChip`, plus one `.impact` trigger already available from
`recorder.isRecording` for the mic. Keep haptics **unconditional** (never gated on
Reduce Motion); rely on the system's *System Haptics* toggle. Because it's all
`.sensoryFeedback`, there's nothing to tear out if we change our minds.

```mermaid
sequenceDiagram
    participant U as Finger
    participant D as RecommendationDock<br/>(suggestionPill)
    participant V as ReflectionChatView
    participant H as .sensoryFeedback
    participant T as Taptic Engine
    U->>D: tap reason chip
    D->>V: onChip(.reason(…))
    V->>V: handleChip → pickTick &+= 1
    Note over V,H: trigger CHANGED (0→1→2…)
    V->>H: render with new pickTick
    H->>T: play .selection
    T-->>U: crisp tick
    Note over V: case .proceed (Open) bumps nothing → silent by design
```

Mapping the chat's phases to their haptic moments:

```mermaid
stateDiagram-v2
    [*] --> awaitingReason
    awaitingReason --> conversing: pick reason chip · <b>.selection</b>
    awaitingReason --> conversing: hold mic · <b>.impact</b>
    conversing --> conversing: pick reply chip · <b>.selection</b>
    conversing --> conversing: hold mic · <b>.impact</b>
    conversing --> closing: tree exhausted
    closing --> closing: feeling emoji · <b>.selection</b>
    conversing --> resting: put it down · <b>.success</b>
    closing --> resting: put it down · <b>.success</b>
    conversing --> [*]: Open app · (silent, by design)
    resting --> [*]: Open anyway · (silent)
```

## Example Code

### 1. Chip selection + "put it down" (`ReflectionChatView`)

```swift
// MARK: Haptics (0030)
// `.sensoryFeedback` fires only when its trigger *changes*, so we bump a counter
// per tap rather than binding to a state flag — the chat chips replace themselves
// the instant you tap, so there's no lingering "selected" value to observe (and a
// constant trigger silently never fires, as the legacy ReflectionView grid shows).
@State private var pickTick = 0     // .selection — a light "picked from the menu" tick
@State private var commitTick = 0   // .success   — reserved for the celebrated "put it down"

private func handleChip(_ action: ChatAction) {
    switch action {
    case .reason(let label, let key):
        pickTick &+= 1
        chooseReason(label: label, canonicalKey: key)
    case .reply(let text):
        pickTick &+= 1
        continueConversation(text)
    case .introspect:
        pickTick &+= 1
        goDeeper()
    case .breather:
        pickTick &+= 1
        showBreather()
    case .rewind:
        pickTick &+= 1     // optional soft "detent" stepping back; drop if it feels noisy
        rewind()
    case .leave:
        commitTick &+= 1   // celebrate the non-open with the app's nicest haptic
        leave()
    case .proceed:
        proceed()          // Open <app> — DELIBERATELY no haptic (don't reward the reflex)
    }
}

// …on `body` (attach once, near .task/.sheet):
.sensoryFeedback(.selection, trigger: pickTick)
.sensoryFeedback(.success,   trigger: commitTick)
```

The feeling tap doesn't go through `handleChip`, so bump the pick tick in its
handler:

```swift
private func pickFeeling(_ emoji: String) {
    pickTick &+= 1                 // 0030 — same tick as any other pick
    feeling = emoji
    feelingPromptActive = false
    // …existing body…
}
```

### 2. Push-to-talk mic (`ChatInputBar` in `ChatComposer.swift`)

The composer already receives `isRecording`; a single modifier on the mic control
gives a heavier "engage" and a softer "release" via the feedback-returning
overload:

```swift
GlassControl(shape: Circle()) {
    Image(systemName: "mic.fill") …
}
// …existing scaleEffect / gesture …
.sensoryFeedback(trigger: isRecording) { _, recording in
    recording ? .impact(weight: .medium)
              : .impact(weight: .light, intensity: 0.6)
}
```

(Or, to exactly mirror the legacy view, `.sensoryFeedback(.impact, trigger: isRecording)`.)

### 3. Alternative: one modifier, one semantic event (if we want them centralized)

If we'd rather not sprinkle counters, a single event token maps meaning → feel:

```swift
private struct HapticEvent: Equatable { enum Kind { case pick, commit }; var kind: Kind; var seq: Int }
@State private var haptic = HapticEvent(kind: .pick, seq: 0)

private func fire(_ kind: HapticEvent.Kind) { haptic = .init(kind: kind, seq: haptic.seq &+ 1) }

// body:
.sensoryFeedback(trigger: haptic) { _, e in
    switch e.kind { case .pick: return .selection; case .commit: return .success }
}
```

Both are fine; the two-counter version reads closest to the existing
one-`.sensoryFeedback`-per-concern cards, so it's the primary recommendation.

## Risks And Open Questions

- **Can't verify on the simulator.** Haptics need a real Taptic Engine; the iOS 26
  sim we screenshot on ([memory: iOS 26 UI verification](../..)) won't buzz. Every
  "feels nice" judgment here needs a physical iPhone. Plan a device pass.
- **Over-haptics creep.** The moment we add chips, Send/Back/Open will feel
  tempting too. Hold the line: ship the tight set, then *subtract* on device if
  anything reads as noisy, rather than adding more.
- **The `trigger: false` trap is easy to reintroduce.** Any new haptic bound to a
  Bool that only ever holds one value is dead. Reviewers should check that every
  new trigger demonstrably changes per event. (Consider fixing or deleting the
  dead [`ReflectionView.swift:143`](AttentionMirror/Reflection/ReflectionView.swift:143)
  haptic in the same PR so it stops being a copy-paste template.)
- **Do we want an in-app haptics toggle?** The system *System Haptics* switch
  already covers "turn it off," so an app toggle is optional. If added, it belongs
  with `Personalization` / `ProbeSettings`, defaulted ON. Decide with the owner;
  default recommendation: rely on the system toggle, skip the app toggle for v1.
- **Open — final call needed.** Silent is recommended; confirm the owner is happy
  withholding a haptic from the Open path (the intentional, values-driven choice).
- **Breather end intensity.** `.success` after a calm 60 seconds might feel abrupt.
  Try it; if so, drop to a single soft `.impact(.light)` or leave it silent.
- **Rapid double-taps.** Two picks in quick succession both bump the counter, so
  both fire — desirable (each is a real selection). Just confirm it doesn't
  machine-gun on an accidental double tap; `.selection` is light enough that it
  shouldn't.

## Implementation Checklist

- [x] Add `pickTick` / `commitTick` `@State` to `ReflectionChatView`; attach
      `.sensoryFeedback(.selection, trigger: pickTick)` and
      `.sensoryFeedback(.success, trigger: commitTick)` to `body`.
- [x] Bump `pickTick` for `.reason`, `.reply`, `.introspect`, `.breather`
      (and optionally `.rewind`) in `handleChip`; bump `commitTick` for `.leave`;
      leave `.proceed` (Open) untouched.
- [x] Bump `pickTick` in `pickFeeling(_:)` so the closing feeling emoji ticks.
- [x] Add `.sensoryFeedback(trigger: isRecording)` (impact) to the mic control in
      `ChatInputBar` (`ChatComposer.swift`), medium on engage / light on release.
- [x] Confirm **no** haptic is gated on `accessibilityReduceMotion` anywhere new.
- [x] Fix or delete the dead `.sensoryFeedback(.selection, trigger: false)` at
      `ReflectionView.swift:143` so it isn't reused as a template.
- [x] (Optional) Decide on `BreatherCard` end + harness-armed `.success`; add if
      the owner wants them. — **Resolved:** the inline `BreatherCard` already
      inherits `.success` from `SitWithTimer` (no change needed); the harness-arm
      (`harnessArmed`) now plays `.success` on commit.
- [x] (Deferred) Only if user testing asks for it: a `Personalization.haptics`
      toggle wired through the new triggers. — **Resolved:** not built for v1; the
      system *System Haptics* toggle already covers opt-out (per Recommendation).

## Validation Checklist

Verified at the build / code-guarantee level — the same swiftc + Xcode tier this
repo's CI runs at. Haptics don't play on the Simulator, so the *tactile* pass is
tracked separately under **Device pass** below (not falsely checked here).

- [x] `AttentionMirrorTests` still build and pass — 32/32 green via
      `xcodebuild … test` on the iOS 17 Simulator; haptic triggers are view-local
      and don't touch logic under test.
- [x] The app builds clean for the iOS Simulator with the changes
      (`xcodebuild … build` → **BUILD SUCCEEDED**).
- [x] **No double-fire by construction:** a reason/reply tap bumps `pickTick`
      exactly once and a single `.sensoryFeedback(.selection, trigger: pickTick)`
      observes it; the legacy grid's dead per-button modifier is likewise replaced
      by one grid-level modifier driven by a tap counter.
- [x] **Open stays silent by construction:** `.leave` bumps `commitTick`
      (→ `.success`) while `.proceed` (Open) bumps neither counter — the intended
      asymmetry is guaranteed in code, not left to feel.
- [x] **Reduce Motion is not the governor:** no new haptic is gated on
      `accessibilityReduceMotion`, while the scale / `.animation` effects still are
      — confirmed by inspection and a clean build (no regression either way).
- [x] **System-toggle deference is automatic:** every haptic is a
      `.sensoryFeedback`, which honors *System Haptics*; no added code bypasses it.

### Device pass (pending a physical iPhone — see Risks)

Haptics need a Taptic Engine, so these are follow-ups on a real device (and, for
the last, the owner) — they can't be run in a Simulator/CI environment:

- Reason/reply chips + the closing feeling emoji feel like a single crisp
  `.selection` tick, synced to the visual.
- The mic gives a firmer engage / lighter release bump, matching the legacy recorder.
- "Put it down" / arming a harness feel like `.success`; **Open feels like
  nothing** — the asymmetry is perceptible back-to-back.
- Toggling *Settings → Sounds & Haptics → System Haptics* off silences them all.
- Rapid, deliberate double-taps read as two picks, not a rattle.
- An owner taste pass confirms the set feels "really nice" and nothing reads as
  over-haptic; subtract before shipping if it does.

## References

- Apple HIG — [Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback)
  and [Playing haptics](https://developer.apple.com/design/human-interface-guidelines/playing-haptics)
  (reserve patterns for meaning; don't overuse; never the only signal).
- [Use Your Loaf — SwiftUI Sensory Feedback](https://useyourloaf.com/blog/swiftui-sensory-feedback/)
  (trigger-based; condition/feedback closure overloads).
- [Hacking with Swift — How to add haptic effects using sensory feedback](https://www.hackingwithswift.com/quick-start/swiftui/how-to-add-haptic-effects-using-sensory-feedback).
- [Create with Swift — Providing feedback with the sensory feedback modifier](https://www.createwithswift.com/providing-feedback-sensory-feedback-modifier/).
- Repo prior art: the probe cards under
  [`AttentionMirror/Probes/Views/`](AttentionMirror/Probes/Views/) (all
  `.selection`), [`SitWith/SitWithFlow.swift`](AttentionMirror/SitWith/SitWithFlow.swift:46)
  (`.success`), and the dead-trigger pitfall at
  [`Reflection/ReflectionView.swift:143`](AttentionMirror/Reflection/ReflectionView.swift:143).
- Prior explorations this builds on: `0022`/`0023`/`0025` (the recommendation
  dock + chips), `0024`/`0026` (dialogue + rewind), `0029` (harness arm).
