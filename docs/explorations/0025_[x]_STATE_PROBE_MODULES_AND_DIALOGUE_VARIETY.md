# Attention Mirror — Interactive State-Probe Modules & Dialogue Variety

> **Status:** Exploration. Now that the reflection is a pure **choose-your-own-
> adventure** dialogue tree (0024), make it **richer, more playful, and less
> repetitive** by weaving in small **interactive "probe" modules** — custom,
> tap-only inline UIs (a mood meter, an energy "battery", a hydration fill, a
> hunger dial, a social-battery, a body map, this-or-that cards…) that capture a
> *momentary-state* signal (mood / energy / hydration / hunger / socialization /
> body) in the moment you reach for an app. We **don't ask everything every time**:
> a scheduler rotates a *different* small set of modules and dialogue branches each
> visit, so the experience stays fresh while it quietly builds a **corpus** of
> "what's going on for you" — the raw material for later insight into *why* you
> reach for which app, when, and in what state.
>
> This is the natural sequel to **[0024](0024_%5Bx%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md)**
> (the dialogue-tree engine) and a generalization of **[0004](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)**'s
> tap-based check-ins — pulling those "rate how you feel" modules *into* the
> reflection and turning them into a whole vocabulary of momentary-state widgets.
>
> Builds on / cross-references:
> [0024 — Dialogue-Tree Introspection](0024_%5Bx%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md)
> (the `DialogueNode` graph + DSL + director this extends),
> [0004 — Mid-Session Check-Ins](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)
> (`CheckInCatalog` / emoji-yesno-scale / opt-in packs / "skip is data"),
> [0017 — The Science of Reflection](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md)
> (affect labeling, RAIN/somatic, urge-surfing),
> [0005 — Liquid Glass](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md)
> (the inline-card aesthetic),
> [0003 — Custom Question Paths & Marketplace](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)
> (shareable packs), and
> [0008 — Research Blog & Data Journalism](0008_%5B_%5D_RESEARCH_BLOG_AND_DATA_JOURNALISM.md)
> (the corpus → insight payoff).

## Problem Statement

The reflection is now a fully pre-authored, branching dialogue (0024): name a
reason → walk a per-app/per-lens tree of tappable choices → Open / lock the phone.
It's good, but two things are missing relative to what the product could be:

1. **The only input vocabulary is "tap a text chip / type a sentence."** The one
   exception — the **feeling tap** at the close
   ([`FeelingRow`](../../AttentionMirror/Chat/FeelingRow.swift), 5 mood emojis) —
   is genuinely the most *fun, tactile* moment in the flow, and it points at a
   whole class of richer micro-interactions we aren't using: sliders, dials,
   meters, grids, body maps. The user calls this out directly: the check-in module
   ("rate how you're feeling") is a *fun module*, and there could be **many more
   like it** — mood, energy, hydration, hunger, socialization, body — each a small
   custom UI that adds flavor *and* captures real signal.
2. **Every session for a given (app, reason) can feel similar.** The director
   already rotates lenses and shuffles ties, and prompts have variation pools — but
   the *shape* of a session is fixed: stats card → question → choices → close. The
   user wants **each visit to feel different**: a different dialogue branch, a
   different little survey, so it "doesn't become super repetitive" and you
   gradually "answer lots of different questions" — building a rich picture of your
   state over time.

There's a third, quieter goal underneath both: **the corpus**. Each momentary
answer ("low energy", "haven't eaten", "alone", "anxious in my chest") is a data
point that, accumulated and correlated, can eventually explain *why you reach for
the apps you do, at the times you do, in the states you're in* — the long-term
insight engine (0024's analysis vision, 0008's data journalism). The modules
aren't just decoration; they're **structured momentary-state sampling**.

Constraints carried over from the whole product: **anti-engagement** (never trap,
never delay Open, keep it micro), **on-device / private** (mood and body are
intimate), **tap-only / skippable** (skip is first-class data, 0004), and
**no AI generating content** (0024) — a scheduler only *picks* among authored
modules and branches.

## Executive Summary

- **Probe modules = small interactive inline cards.** Generalize
  [`FeelingRow`](../../AttentionMirror/Chat/FeelingRow.swift) and the 0004
  check-in widgets into a vocabulary of tap-only, glassy, haptic **`ProbeKind`**
  views: a **mood meter** (valence × energy grid — the Yale "Mood Meter" / Apple
  *State of Mind* pattern, one tap captures *two* dimensions), an **energy
  battery**, a **hydration fill**, a **hunger dial**, a **social battery**, a
  **body map** (tap where you feel it), **multi-select tags** ("what's going on?"),
  **this-or-that** cards, and the existing **emoji / yes-no / scale**. Each renders
  inline in the transcript (exactly where `FeelingRow` / `BreatherCard` already do)
  and returns a typed value.
- **One flexible corpus: `StateSignal`.** A single `@Model` (key, value, kind,
  `attemptId`, timestamp) records every probe answer — generalizing
  [`CheckInResponse`](../../AttentionMirror/CheckIns/CheckInModels.swift). Skips are
  logged too. This is the analysis substrate that sits alongside `Attempt`'s
  `treeId` / `nodePath` / `feeling`.
- **Probes are first-class dialogue beats.** Extend
  [`DialogueNode`](../../AttentionMirror/Chat/Dialogue/DialogueNode.swift) with an
  optional **probe ref** and add a DSL verb `Probe(...)`. A probe node renders a
  module instead of a text prompt; the captured value **logs a signal and can
  branch the tree** (e.g., *low energy* → a tiredness lens) via a new
  **value-route**. Default behavior is "just log and continue" — branching is
  opt-in per node, so authoring stays simple.
- **A `ProbeScheduler` makes each visit different.** Beyond the trees' own probe
  nodes, the scheduler weaves **0–2 rotated optional probes** per session into a
  natural "interlude" slot, chosen by **recency rotation** (don't repeat what you
  just asked), **time-of-day / context relevance** (late night → tiredness /
  hydration; a long-gap reach → hunger), **opt-in packs**, and a **seeded
  shuffle**. This is grounded in **microinteraction EMA (μEMA)** — single-question,
  low-burden, rotated — which empirically *raises* compliance and *lowers* fatigue.
- **Variety is combinatorial.** A session = entry tree (lens-rotated) × prompt
  variation pool × woven probes × order. A dozen trees × a few lenses × a handful
  of probes × phrasings ⇒ **hundreds of distinct sessions** before anything
  repeats — the "different path every time" the user wants, with no AI.
- **Customizable.** Opt-in **probe packs** (mood / body / energy / social / hunger
  / hydration — mirrors `CheckInSettings.optedPackIds`) and a **"how much spice"**
  dial (more/fewer probes per session); later, user-authored / shareable packs
  (0003). The data type is the contract, so JSON packs can ship new modules.
- **Optional HealthKit bridge (iOS 18+).** The mood meter can *also* write an
  **`HKStateOfMind`** sample (opt-in), so the signal flows to Apple Health — useful
  but strictly optional and gated.
- **The payoff is the corpus → insight.** With per-attempt state signals, the
  mirror can eventually say *"you reach for Instagram most when energy is low and
  you're alone,"* or *"doomscrolling clusters with late-night + low mood."* The
  modules are the sensors; this doc ships the sensors and the log, and leaves the
  insight UI as the next rung.

## Current State In The Repository

Everything this needs already has a precedent — inline cards, a tap-based widget
switch, an opt-in pack system, a per-session record, and a director with rotation.

```mermaid
flowchart TD
    subgraph Chat["Reflection chat (0018/0024)"]
      RV["ReflectionChatView"] -->|inline cards in the transcript| Cards["BreatherCard · FeelingRow"]
      RV -->|engine| Eng["DialogueTreeEngine → DirectorTurn"]
      Eng --> Node["DialogueNode (prompt + choices + routes)"]
      RV -->|selects tree| Dir["DialogueDirector (lens rotation + shuffle)"]
    end
    subgraph CheckIns["Check-ins (0004) — separate, scheduled"]
      CIV["CheckInView (emoji / yes-no / scale)"] --> CIR["CheckInResponse"]
      CIC["CheckInCatalog (body/hunger/doomscroll/mood packs)"]
      CIS["CheckInSettings (opt-in packs, cadence)"]
    end
    Attempt["Attempt (treeId · nodePath · feeling)"]
    RV --> Attempt
    Cards -. "the seam this doc grows" .-> Mods["(probe modules live here)"]
    CIV -. "widgets to generalize" .-> Mods
    style Mods fill:#fff3cd,stroke:#f9a825
    style Cards fill:#d6f5d6,stroke:#2e7d32
```

**Inline cards already render in the transcript** — the exact mechanism a probe
module uses. In
[`ReflectionChatView`](../../AttentionMirror/Chat/ReflectionChatView.swift) the
`LazyVStack` conditionally shows `BreatherCard` and `FeelingRow` between message
bubbles (gated by `breatherActive` / `feelingPromptActive`), each a self-contained
SwiftUI card with an `onPick` / `onEnd` callback.
[`FeelingRow`](../../AttentionMirror/Chat/FeelingRow.swift) **is already a probe**:
5 mood emojis (`CheckInCatalog.moodEmojis`) → `pickFeeling(_:)` → stored on
`Attempt.feeling`. This doc says: there should be *many* `FeelingRow`s.

**The tap-widget switch already exists.**
[`CheckInView`](../../AttentionMirror/CheckIns/CheckInView.swift) switches over
`item.kind` to render `.emoji` / `.yesno` / `.scale` responses (lines 38–59) and
logs a `CheckInResponse` with an always-present skip. This is the seed for a richer
`ProbeKind` switch.

**The data + pack scaffolding exists.**
[`CheckInModels`](../../AttentionMirror/CheckIns/CheckInModels.swift):
`CheckInResponseKind { emoji, yesno, scale }`, `CheckInItem`, `CheckInPack`,
`CheckInCatalog` (body / hunger / doomscroll / mood packs), `CheckInResponse`
(`value`, `status` incl. `"skipped"`), and `CheckInSettings.optedPackIds`
(opt-in). `CheckInScheduler` is a cadence precedent for `ProbeScheduler`.

**The dialogue system to extend.**
[`DialogueNode`](../../AttentionMirror/Chat/Dialogue/DialogueNode.swift)
(`prompts` / `choices` / `routes` / `deepen`),
[`DialogueBuilder`](../../AttentionMirror/Chat/Dialogue/DialogueBuilder.swift)
(`Node`/`Say`/`Choice`/`Route`/`Deepen`/`Tree`),
[`DialogueTreeEngine`](../../AttentionMirror/Chat/DialogueTreeEngine.swift)
(walks the graph → `DirectorTurn`; `advance` already routes inputs),
[`DialogueDirector`](../../AttentionMirror/Chat/DialogueDirector.swift)
(lens rotation + seeded shuffle), and the reachability validator + Mermaid export
in [`DialogueCatalog`](../../AttentionMirror/Chat/Dialogue/DialogueCatalog.swift).

**The per-session record + transcript.**
[`Attempt`](../../AttentionMirror/Model/Attempt.swift) (`treeId`, `nodePath`,
`feeling`, `canonicalKey`, `outcome`, timing) and
[`ChatMessage`](../../AttentionMirror/Chat/ChatMessage.swift) — whose
`ChatKind` enum already reserves an **`action`** kind and an `actionKey` field,
ready for module turns.

```
AttentionMirror/
  Probes/                         # NEW module (mirrors CheckIns/)
    StateSignal.swift             # NEW: @Model — the momentary-state corpus
    Probe.swift                   # NEW: Probe spec + ProbeKind + ProbeCatalog (packs)
    ProbeScheduler.swift          # NEW: which probes to weave this session (rotation)
    Views/
      MoodMeterCard.swift         # NEW: valence × energy grid (one tap, two dims)
      EnergyBatteryCard.swift     # NEW: tap/drag a battery meter
      SliderProbeCard.swift       # NEW: hydration / hunger / generic 0–100
      SocialBatteryCard.swift     # NEW: alone ↔ surrounded
      BodyMapCard.swift           # NEW: tap where you feel it (RAIN/somatic)
      MultiSelectCard.swift       # NEW: "what's going on?" tag grid
      ProbeCard.swift             # NEW: the switch over ProbeKind (à la CheckInView)
  Chat/Dialogue/
    DialogueNode.swift            # CHANGED: + optional ProbeRef + value-routes
    DialogueBuilder.swift         # CHANGED: + `Probe(...)` DSL verb
  Chat/
    DialogueTreeEngine.swift      # CHANGED: emit module turns; value-route after a probe
    ReflectionChatView.swift      # CHANGED: render the active probe card inline; log signals
  HealthKit/
    StateOfMindBridge.swift       # NEW (optional, iOS 18+): write HKStateOfMind
```

## External Research

### Momentary-state sampling is a real, validated method — and we're sitting on the perfect trigger

- **Ecological Momentary Assessment (EMA) / Experience Sampling (ESM).** Repeated,
  in-the-moment self-reports in the natural environment minimize recall bias and
  capture real fluctuations in mood/energy/state. Smartphone EMA usually fires
  **brief surveys at random/semi-random intervals** ("signal-contingent") or on an
  **event** ("event-contingent") ([Simply Psychology — EMA](https://www.simplypsychology.org/ecological-momentary-assessment.html);
  [Mendez et al. 2019, JMIR mHealth — systematic review](https://mhealth.jmir.org/2019/4/e11215/)).
  Attention Mirror's **app-launch intercept is an ideal event-contingent EMA
  trigger** — the user is *already* pausing, in a real context, at a behaviorally
  meaningful moment. The probes turn that pause into a momentary sample.
- **Microinteraction EMA (μEMA) beats long surveys.** Single-question,
  glanceable prompts get **higher compliance, lower perceived burden, and faster
  responses** than multi-item EMA over weeks — and studies report **no fatigue
  effects** at good cadence ([Ponnada et al. — μEMA engagement, ACM IMWUT](https://dl.acm.org/doi/abs/10.1145/3749541);
  [Intille et al. — μEMA pilot, JMIR Formative 2022](https://formative.jmir.org/2022/2/e32772)).
  Direct mandate for the design: **ask one tiny thing, not a battery; rotate.**
- **Adapt *which* questions you ask.** "Ask Less, Learn More" models the
  information gain of each question and shortens the survey adaptively
  ([Yang et al. 2024, ACM IMWUT](https://dl.acm.org/doi/10.1145/3699735)) — the
  research basis for a *scheduler* that rotates and prioritizes high-signal probes
  rather than asking everything.

### The mood widget is a solved design — copy the best

- **The Mood Meter (Yale RULER / How We Feel).** A **2-D valence × arousal grid**:
  horizontal = pleasant↔unpleasant, vertical = low↔high **energy**. One placement
  captures **both mood and energy** and grows emotional vocabulary
  ([Yale — How We Feel](https://medicine.yale.edu/news-article/the-how-we-feel-app-helping-emotions-work-for-us-not-against-us/);
  [The Mood Meter / RULER](https://www.themoodmeter.com/the-mood-meter-a-comprehensive-guide-to-understanding-and-enhancing-emotional-intelligence/)).
  This single widget answers two of the user's asks (mood **and** energy) at once.
- **Apple *State of Mind* (iOS 17 Health, `HKStateOfMind` API iOS 18+).** A
  **valence slider** (−1.0…1.0, color-coded purple→blue→orange) plus a **tappable
  label cloud** (~38 emotions), with calm concentric-ripple animation; momentary
  *emotion* vs daily *mood*. Designed with emotion-science experts. We can mirror
  the *interaction* and, on iOS 18+, **write an `HKStateOfMind` sample** so the data
  reaches Apple Health ([Apple — Log your state of mind](https://support.apple.com/guide/iphone/log-your-state-of-mind-iph6a6decb13/ios);
  [HKStateOfMind docs](https://developer.apple.com/documentation/healthkit/hkstateofmind);
  [WWDC24 — Explore wellbeing APIs](https://developer.apple.com/videos/play/wwdc2024/10109/);
  [Riyam — Working with State of Mind](https://rudrank.com/exploring-healthkit-working-with-state-of-mind)).
- **Daylio** — tap-only mood + activity logging with strong visual stats — proves
  the "fast, tap-based, then show me patterns" loop drives retention.

### Affect labeling and somatic check-ins are therapeutic, not just data

- Naming an emotion (**affect labeling**) measurably reduces its intensity; a
  **body scan / "where do you feel it"** (RAIN, urge-surfing) is a core regulation
  move (0017). So the mood/body probes do double duty: they **capture signal** *and*
  **are themselves the intervention** — the same "two-for-one" the dialogue trees
  already exploit. Framing matters: keep it **non-clinical, optional, "just
  information"** (already the 0004 stance).

### Anti-fatigue + variety mechanics

- Variety, rotation, and gentle gamified streaks sustain compliance; over-asking
  kills it (the EMA reviews above). Net design rules: **micro, rotated, capped per
  session, skip = data, never block the exit.**

## Key Findings

1. **It's an extension, not a new subsystem.** Inline cards render today
   (`BreatherCard`/`FeelingRow`), a tap-widget switch exists (`CheckInView`), packs
   + opt-in exist (`CheckInSettings`), and the dialogue node/engine already *route*
   inputs. Probes slot into all four seams.
2. **`FeelingRow` is the prototype probe** — generalizing it to a `ProbeKind`
   vocabulary is the whole UI story; the rest is data + scheduling.
3. **One widget (mood meter) covers two asks** (mood + energy) and has the best
   prior art (RULER / Apple). Make it the flagship module.
4. **The app-launch intercept is a gold-standard EMA trigger** — momentary,
   in-context, behaviorally meaningful. The probes are scientifically well-founded
   *because* of when we ask.
5. **μEMA says: ask one tiny thing, rotate.** 0–2 probes/session, never a battery.
   This is also the anti-repetition mechanism: rotation *is* freshness.
6. **Variety is free and combinatorial** once probes exist — tree × lens × probe ×
   phrasing — no AI required, matching 0024's "pick, don't generate" rule.
7. **The corpus is the point.** A flexible `StateSignal` log (generalizing
   `CheckInResponse`) is what turns "fun modules" into the future insight engine —
   correlating *state* with *which app / why / when*.
8. **Skips are signal** (0004) — "you skip the hydration probe 90% of the time" is
   itself data; never force, never shame.

## Options And Tradeoffs

### A. How modules integrate with the dialogue

```mermaid
flowchart TD
    Q{"How do probe modules enter the flow?"}
    Q --> A1["Probe NODES in the tree (authored placement)"]
    Q --> A2["Scheduler-injected INTERLUDE (rotated, between beats)"]
    Q --> A3["Separate post-reflection survey screen"]
    A1 --> A1d["+ can branch the tree on the value<br/>+ curated, meaningful placement<br/>- authoring effort per tree"]
    A2 --> A2d["+ variety without editing every tree<br/>+ central rotation/cadence<br/>- generic placement"]
    A3 --> A3d["- detached, feels like a chore<br/>- breaks the conversational flow"]
    A1 -. recommend BOTH .-> R[Hybrid: nodes + interludes]
    A2 -. recommend BOTH .-> R
    style R fill:#d6f5d6,stroke:#2e7d32
    style A3 fill:#fde2e2,stroke:#c62828
```

| Option | Variety | Can branch | Authoring cost | Verdict |
|---|---|---|---|---|
| **Probe nodes in trees** | medium | ✅ | per-tree | **recommend** (for signature beats) |
| **Scheduler interludes** | high | ✗ (logs only) | central | **recommend** (for breadth/rotation) |
| Separate survey screen | low | ✗ | low | reject — detached, chore-like |

**Hybrid:** trees author a few high-value probe nodes (that can branch); the
scheduler additionally fills one optional **interlude slot** with a rotated probe
that just logs. Best of both.

### B. The signal data model

| Option | Flexible | Analysis-ready | Reuses 0004 | Verdict |
|---|---|---|---|---|
| **New `StateSignal` (key/value/kind)** | ✅ | ✅ | generalizes it | **recommend** |
| Reuse `CheckInResponse` as-is | partial | partial | ✅ | extend it / alias |
| Typed columns on `Attempt` | ✗ | ✅ | ✗ | reject — rigid, sparse |

### C. The mood/energy widget

| Option | Captures | Prior art | Effort | Verdict |
|---|---|---|---|---|
| **Valence × energy grid (Mood Meter)** | mood **+** energy | RULER / Apple | med | **recommend (flagship)** |
| Emoji scale (existing) | mood (coarse) | 0004 | done | keep as the light option |
| Native `HKStateOfMind` sheet | mood | Apple | low | **bridge only** (iOS 18+, opt-in) |

### D. The variety / scheduling mechanism

| Option | Fresh | Coherent | Verdict |
|---|---|---|---|
| **Recency rotation + context weight + seeded shuffle** | ✅ | ✅ | **recommend** |
| Pure random | ✅ | ✗ | reject — incoherent, can over-ask |
| Fixed sequence | ✗ | ✅ | reject — the repetition we're fixing |

### E. How much to ask per session

| Option | Fatigue | Signal | Verdict |
|---|---|---|---|
| **μEMA: 0–2 micro-probes, rotated** | low | compounding | **recommend** |
| Full battery every time | high | high/session | reject — kills compliance |
| Never (chips only) | none | none | the status quo we're enriching |

## Recommendation

**Generalize the inline feeling tap into a `ProbeKind` vocabulary of tap-only,
glassy, skippable micro-modules; log every answer (and skip) into one flexible
`StateSignal` corpus; make probes first-class dialogue beats (a `Probe(...)` DSL
verb on `DialogueNode`, able to branch the tree on the captured value); and add a
`ProbeScheduler` that weaves 0–2 *rotated* optional probes per session by recency +
context + opt-in, so each visit is a different path. Ship the mood-meter
(valence × energy), energy-battery, hydration, hunger, and social-battery modules
first; keep everything on-device, micro, and never blocking Open. Treat the corpus
as the deliverable — the insight UI that reads it is the next rung.**

Concretely:

1. **`StateSignal` model** (the corpus): `{ id, attemptId?, key, value: Double?,
   text: String?, kind, packId, createdAt }`. `key` is a stable signal id
   (`"mood.valence"`, `"mood.energy"`, `"energy"`, `"hydration"`, `"hunger"`,
   `"social"`, `"body.region"`, …). Skips log with a `skipped` marker. Add to the
   SwiftData schema next to `CheckInResponse`.
2. **`ProbeKind` + `Probe` + `ProbeCatalog`** (mirror `CheckInCatalog`): a probe is
   `{ id, kind, prompt, signalKey, packId, weight, contextHints }`; packs are
   **mood / body / energy / social / hunger / hydration**, opt-in via a
   `ProbeSettings` (clone `CheckInSettings.optedPackIds` + a "spice" level 0–3).
3. **The module views** (inline cards, like `FeelingRow`): `MoodMeterCard`,
   `EnergyBatteryCard`, `SliderProbeCard` (hydration/hunger), `SocialBatteryCard`,
   `BodyMapCard`, `MultiSelectCard`, plus emoji/yes-no/scale carried over. A
   `ProbeCard` switches over `ProbeKind` (the `CheckInView` pattern). Tap-only,
   haptic, reduce-motion aware, VoiceOver-labeled, always a skip.
4. **Dialogue integration**: `DialogueNode` gains `probe: ProbeRef?` and
   `valueRoutes: [ValueRoute]` (range/label → next node). The DSL gets
   `Probe(_ id:, signalKey:)` and `RouteValue(_ range:, goTo:)`. The engine emits a
   **module `DirectorTurn`** (a new `DirectorTurn.module` field or `ChatKind.action`
   turn); `ReflectionChatView` renders the card; on completion it logs the
   `StateSignal` and either value-routes or continues. Default = log + continue.
5. **`ProbeScheduler.weave(...)`**: given the chosen tree, recent signals, time of
   day, opt-in packs, and the spice level, return an ordered list of 0–2 probes to
   inject at the **interlude slot** (after the reason is named, before the close).
   Rotate by recency (don't repeat the last session's probes), weight by context
   (late-night ⇒ tiredness/hydration; long gap ⇒ hunger; doomscroll-prone app ⇒
   mood). Seeded shuffle for the tie-break — same engine as `DialogueDirector`.
6. **Combinatorial variety**: log which probes ran on the `Attempt` (extend
   `nodePath`, or a `probesShown` field) so the scheduler can rotate against
   history and the mirror can show "you've answered N different probes."
7. **Customization**: a Settings section — toggle packs, set the spice dial, and
   (later) author/share packs (0003). The `StateSignal` key/value contract means a
   JSON pack can introduce a new probe without app changes (for kinds already
   supported).
8. **HealthKit bridge (optional, iOS 18+)**: behind a permission + toggle, the mood
   meter also writes `HKStateOfMind(.momentaryEmotion, valence:, labels:)`.
9. **Unchanged invariants**: Open is instant and never waits on a probe; skip is a
   first-class logged outcome; nothing leaves the device except the opt-in HealthKit
   write; no AI generates content — the scheduler only *picks*.

### Target architecture

```mermaid
flowchart TD
    RV["ReflectionChatView"] -->|reason named| Dir["DialogueDirector.selectTree<br/>(lens rotation + shuffle)"]
    Dir --> Tree["DialogueTree"]
    RV -->|weave interlude| Sched["ProbeScheduler.weave<br/>(recency + context + opt-in + seed)"]
    Sched --> Probes["0–2 Probe refs"]
    Tree --> Eng["DialogueTreeEngine"]
    Probes --> Eng
    Eng -->|text turn| Bubble["MessageBubble"]
    Eng -->|module turn| Card["ProbeCard → MoodMeter / Battery / Slider / BodyMap …"]
    Card -->|value| Sig["StateSignal (corpus)"]
    Card -->|value-route?| Eng
    Card -. "opt-in, iOS 18+" .-> HK["HKStateOfMind"]
    Sig --> Mirror["Mirror / Insights (next rung):<br/>'low energy + alone → Instagram'"]
    Attempt["Attempt (+ probesShown)"] --> Mirror
    style Card fill:#d6f5d6,stroke:#2e7d32
    style Sig fill:#dbeafe,stroke:#2563eb
    style Mirror fill:#fff3cd,stroke:#f9a825
```

### A session weaves a different set each time

```mermaid
sequenceDiagram
    actor User
    participant Chat as ReflectionChatView
    participant Dir as DialogueDirector
    participant Sched as ProbeScheduler
    participant Eng as DialogueTreeEngine

    User->>Chat: opens Instagram → "Bored"
    Chat->>Dir: selectTree(ig, bored) → lens rotates vs last time
    Chat->>Sched: weave(recent signals, 9pm, packs, seed)
    Note over Sched: last visit asked mood+hunger → rotate to energy+social
    Sched-->>Chat: [energyBattery, socialBattery]
    Eng-->>Chat: tree turn (a choice)
    Chat-->>User: 🔋 "How's your energy?" (battery card)
    User->>Chat: drags to ~20%
    Chat->>Chat: log StateSignal(energy=0.2); value-route → "tired" branch
    Eng-->>Chat: "Low battery and reaching for a scroll — rest, or a lift?"
    Chat-->>User: 👤 "Around people right now?" (social battery)
    User->>Chat: "alone" → log; close + feeling tap
    Note over Chat: next visit: different tree branch + different two probes
```

### The probe-kind vocabulary

```mermaid
mindmap
  root((Probe modules))
    Mood
      Mood meter — valence x energy grid
      Emoji scale — light option
    Energy
      Battery meter
      Spoons remaining
    Body
      Body map — tap the region
      Tension yes or no
    Hydration
      Glasses-filled tap
      Last-drink buckets
    Hunger
      Hunger dial 1 to 5
      Last-ate buckets
    Social
      Social battery — alone to surrounded
      Talked to anyone today
    Context
      Multi-select what's going on
      This-or-that cards
```

### A probe that branches the tree

```mermaid
stateDiagram-v2
    [*] --> reason: "Bored"
    reason --> energyProbe: scheduler weaves an energy probe
    energyProbe --> lowEnergy: value < 0.33  (RouteValue)
    energyProbe --> okEnergy: value ≥ 0.33
    lowEnergy --> restOrLift: "Low battery — rest, or a quick lift?"
    okEnergy --> normalBored: the usual bored branch
    restOrLift --> close
    normalBored --> close
    close --> [*]: log signals + Open / lock
    note right of energyProbe
      Default if no value-routes:
      log the signal and continue
      to the node's normal next.
    end note
```

### The corpus (ER)

```mermaid
erDiagram
    TARGET ||--o{ ATTEMPT : "reached for"
    ATTEMPT ||--o{ STATESIGNAL : "captured this session"
    ATTEMPT ||--o{ CHATMESSAGE : "transcript"
    ATTEMPT {
      uuid id
      string canonicalKey
      string treeId
      string nodePath
      string feeling
      string probesShown "NEW: ids woven this session"
      string outcome
      date startedAt
    }
    STATESIGNAL {
      uuid id
      uuid attemptId
      string key "mood.valence | energy | hydration | hunger | social | body.region"
      double value "0..1 or -1..1; null if skipped"
      string text "label / region / tag, optional"
      string kind "ProbeKind"
      string status "answered | skipped"
      date createdAt
    }
    STATESIGNAL ||--o{ INSIGHT : "feeds (next rung)"
    INSIGHT { string pattern "e.g. low-energy+alone → Instagram" string period }
```

## Example Code

> Illustrative, not compile-checked. iOS 17 floor (HealthKit bridge `iOS 18`-gated).
> Mirrors the repo's `CheckInView` switch, `FeelingRow` card, and `DialogueBuilder`.

**1 — The corpus model (generalizes `CheckInResponse`):**

```swift
// Probes/StateSignal.swift
@Model
final class StateSignal {
    @Attribute(.unique) var id: UUID
    var attemptId: UUID?
    var key: String          // "mood.valence", "energy", "hydration", "social"…
    var value: Double?       // normalized 0…1 (or −1…1 for valence); nil if skipped
    var text: String?        // label / body region / tag, when not numeric
    var kind: String         // ProbeKind.rawValue
    var packId: String
    var status: String       // "answered" | "skipped"  (skip is data — 0004)
    var createdAt: Date

    init(attemptId: UUID?, key: String, value: Double? = nil, text: String? = nil,
         kind: String, packId: String, status: String = "answered") {
        self.id = UUID(); self.attemptId = attemptId; self.key = key
        self.value = value; self.text = text; self.kind = kind
        self.packId = packId; self.status = status; self.createdAt = Date()
    }
}
```

**2 — The probe vocabulary + catalog (mirror `CheckInCatalog`):**

```swift
// Probes/Probe.swift
enum ProbeKind: String, CaseIterable {
    case moodMeter, emoji, energyBattery, slider, socialBattery, bodyMap, multiSelect, thisOrThat
}

struct Probe: Identifiable, Hashable {
    let id: String
    let kind: ProbeKind
    let prompt: String
    let signalKey: String
    let packId: String
    var weight: Double = 1            // base selection weight
    var contextHints: Set<Context> = []   // .lateNight, .longGap, .mealtime…
    enum Context: Hashable { case lateNight, longGap, mealtime, doomscrollApp }
}

enum ProbeCatalog {
    static let all: [Probe] = [
        .init(id: "mood.meter",   kind: .moodMeter,     prompt: "Where are you right now?",            signalKey: "mood",      packId: "mood"),
        .init(id: "energy.batt",  kind: .energyBattery, prompt: "How's your energy?",                  signalKey: "energy",    packId: "energy", contextHints: [.lateNight]),
        .init(id: "hydration",    kind: .slider,        prompt: "How hydrated do you feel?",           signalKey: "hydration", packId: "hydration", contextHints: [.lateNight]),
        .init(id: "hunger",       kind: .slider,        prompt: "How hungry are you, honestly?",       signalKey: "hunger",    packId: "hunger", contextHints: [.mealtime]),
        .init(id: "social.batt",  kind: .socialBattery, prompt: "Around people right now, or solo?",   signalKey: "social",    packId: "social"),
        .init(id: "body.where",   kind: .bodyMap,       prompt: "Where do you feel the pull?",         signalKey: "body",      packId: "body"),
    ]
    static func pack(_ id: String) -> [Probe] { all.filter { $0.packId == id } }
    static func probe(_ id: String) -> Probe? { all.first { $0.id == id } }
}
```

**3 — A module view (energy battery), in the `FeelingRow` mold:**

```swift
// Probes/Views/EnergyBatteryCard.swift
struct EnergyBatteryCard: View {
    let prompt: String
    var onPick: (Double) -> Void      // 0…1
    var onSkip: () -> Void
    @State private var level: Double = 0.5

    var body: some View {
        VStack(spacing: 14) {
            Text(prompt).font(.system(.subheadline, design: .rounded)).foregroundStyle(.secondary)
            // a tappable/draggable battery; haptics on segment change (Liquid Glass — 0005)
            BatteryMeter(level: $level)
                .frame(height: 56)
                .accessibilityLabel("Energy level")
                .accessibilityValue("\(Int(level * 100)) percent")
            HStack {
                Button("Skip", action: onSkip).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("Set") { onPick(level) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
```

**4 — `DialogueNode` gains a probe + value-routes; the DSL gains `Probe`:**

```swift
// DialogueNode additions
struct ProbeRef: Hashable { let probeId: String }
struct ValueRoute: Hashable { let lo: Double; let hi: Double; let next: String }   // value in [lo,hi) → next
// node.probe: ProbeRef?      node.valueRoutes: [ValueRoute]

// DialogueBuilder additions
func Probe(_ probeId: String) -> DialogueElement { .probe(probeId) }
func RouteValue(_ range: ClosedRange<Double>, goTo next: String) -> DialogueElement {
    .valueRoute(lo: range.lowerBound, hi: range.upperBound, next: next)
}

// Authored usage:
Node("energyCheck") {
    Probe("energy.batt")
    RouteValue(0.0...0.33, goTo: "lowEnergy")    // captured value branches the tree
    Deepen("okEnergy")                            // default when no range matches
}
```

**5 — The scheduler picks a rotated, contextual set:**

```swift
// Probes/ProbeScheduler.swift
enum ProbeScheduler {
    @MainActor
    static func weave(recentSignals: [StateSignal], hour: Int, optedPacks: Set<String>,
                      spice: Int, appKey: String?, seed: UInt64) -> [Probe] {
        guard spice > 0 else { return [] }
        let recentKeys = Set(recentSignals.prefix(6).map(\.key))          // don't repeat
        let ctx: Set<Probe.Context> = (hour >= 22 || hour < 6) ? [.lateNight] : []
        func score(_ p: Probe) -> Double {
            var s = p.weight
            if !optedPacks.contains(p.packId) { return -1 }               // opt-in only
            if recentKeys.contains(p.signalKey) { s -= 1 }                 // rotation
            if !p.contextHints.isDisjoint(with: ctx) { s += 1 }           // context relevance
            return s
        }
        let ranked = ProbeCatalog.all.filter { score($0) >= 0 }.sorted { score($0) > score($1) }
        let n = min(spice, 2)                                             // μEMA: cap at ~2
        // seeded rotation among the top band so it varies session to session
        return Array(ranked.prefix(n + 2)).shuffled(seed: seed).prefix(n).map { $0 }
    }
}
```

**6 — Optional HealthKit `State of Mind` write (iOS 18+, opt-in):**

```swift
// HealthKit/StateOfMindBridge.swift
@available(iOS 18.0, *)
enum StateOfMindBridge {
    static func write(valence: Double, labels: [HKStateOfMind.Label], store: HKHealthStore) async {
        let sample = HKStateOfMind(date: Date(), kind: .momentaryEmotion,
                                   valence: valence, labels: labels, associations: [])
        try? await store.save(sample)   // permission-gated; failures are silent (best-effort)
    }
}
```

## Risks And Open Questions

- **Survey fatigue / "this is a chore" (top risk).** Too many probes and people
  bounce. **Mitigation:** μEMA discipline — **0–2 per session**, rotated, always
  skippable, skip logged as data; a user "spice" dial (incl. *off*); never gate
  Open. (Evidence: μEMA *lowers* burden vs batteries.)
- **Engagement inversion.** Fun modules could *lengthen* the in-app stay — the
  opposite of the product's goal. **Mitigation:** probes are micro and optional,
  Open is always one tap and never waits on a probe, and the trees still steer
  toward "put it down." No streaks that reward *more* phone time.
- **Sensitivity / privacy.** Mood, body, hydration, hunger are intimate and
  health-adjacent. **Mitigation:** on-device by default; HealthKit write is opt-in
  and gated; honor `isSensitive`; never diagnostic; "just information" framing.
- **Authoring + design burden.** Each `ProbeKind` is a real custom view needing
  haptics, reduce-motion, and VoiceOver. **Mitigation:** ship **3–4** high-value
  modules first (mood meter, energy battery, slider for hydration/hunger, social
  battery); reuse emoji/yes-no/scale; grow over time.
- **Repetition can still creep in** with a small pool. **Mitigation:** rotation +
  context weighting + variation pools; the catalog is meant to grow; log
  `probesShown` to rotate against real history.
- **Branching probes complicate trees & the reachability validator.**
  **Mitigation:** value-routes are optional (default = log + continue); extend
  `DialogueCatalog.issues()` to validate `valueRoutes`/`probe` targets too; keep
  most probes as non-branching interludes.
- **Accessibility of rich widgets** (grid, body map, battery). **Mitigation:**
  every probe ships an accessible alternate (the grid exposes valence/energy as
  adjustable values; the body map is a labeled list under VoiceOver); emoji /
  segmented are the always-accessible fallbacks.
- **Open — branch on the value, or just log?** Lean: **default log-only**;
  branch only where it's clearly meaningful (energy → tired, social → lonely).
- **Open — best interlude beat?** After the reason is named (state is most
  relevant to "why") vs at the close (alongside the feeling tap). Lean: **one
  after-reason slot**, plus the existing feeling tap at close.
- **Open — surface a "today's state" recap** to the user (a tiny dashboard of the
  corpus), or keep it silent until the insight rung? Lean: a light recap later.
- **Open — `HKStateOfMind` is iOS 18+**, deployment target is iOS 17. Gate it; it's
  a bonus, not a dependency.

## Implementation Checklist

**Corpus + vocabulary**
- [x] `StateSignal` `@Model` + add to the SwiftData schema in
      [`AppDatabase`](../../AttentionMirror/Core/AppDatabase.swift).
- [x] `ProbeKind`, `Probe`, `ProbeCatalog` (packs: mood / body / energy / social /
      hunger / hydration), mirroring
      [`CheckInCatalog`](../../AttentionMirror/CheckIns/CheckInModels.swift).
- [x] `ProbeSettings` (opt-in `optedPackIds` + `spice` level), mirroring
      `CheckInSettings`; a Settings section to tune them.

**Module views (inline cards)**
- [x] `ProbeCard` switch over `ProbeKind` (the `CheckInView` pattern), with an
      always-present skip and "just information" footer.
- [x] `MoodMeterCard` (valence × energy grid — flagship), `EnergyBatteryCard`,
      `SliderProbeCard` (hydration / hunger), `SocialBatteryCard`. (Body map,
      multi-select, this-or-that as fast-follows.)
- [x] Generalize [`FeelingRow`](../../AttentionMirror/Chat/FeelingRow.swift) to a
      `ProbeKind.emoji` probe (so the close tap logs a `StateSignal` too).
- [x] Haptics, reduce-motion, VoiceOver values for each widget; Liquid-Glass styling
      ([0005](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md)).

**Dialogue integration**
- [x] `DialogueNode` + `probe: ProbeRef?` and `valueRoutes: [ValueRoute]`;
      `DialogueBuilder` + `Probe(...)` / `RouteValue(...)`.
- [x] `DialogueTreeEngine` emits a **module turn** (new `DirectorTurn.module` or a
      `ChatKind.action` turn) and value-routes after a probe (default = log +
      continue to `deepen`/next).
- [x] `ReflectionChatView` renders the active `ProbeCard` inline (like
      `BreatherCard`/`FeelingRow`), logs the `StateSignal` (+ skip), and continues;
      stamp `ChatMessage.actionKey` with `probe:<id>`.
- [x] Extend `DialogueCatalog.issues()` to validate `probe` ids + `valueRoute`
      targets (reachability stays honest).

**Scheduling / variety**
- [x] `ProbeScheduler.weave(...)` (recency rotation + context + opt-in + spice +
      seeded shuffle); inject 0–2 probes at the after-reason interlude slot.
- [x] Record `probesShown` on [`Attempt`](../../AttentionMirror/Model/Attempt.swift)
      so the scheduler rotates against real history.

**Optional**
- [x] `StateOfMindBridge` (iOS 18+, opt-in permission + toggle) — mood meter →
      `HKStateOfMind`.

## Validation Checklist

- [x] Naming a reason can surface a **playful module** (mood meter / energy battery
      / etc.) inline in the transcript; it's tap-only and always skippable.
- [x] **Two different visits** to the same (app, reason) show a **different** probe
      set and/or dialogue branch (rotation + lens + variation observably differ).
- [x] A probe answer writes a **`StateSignal`** (and a **skip** writes a `skipped`
      signal); the value is normalized and queryable.
- [x] A probe with **value-routes** branches the tree (e.g., low energy → tired
      branch); without them it **logs and continues** with no dead end.
- [x] **Open is present and instant** on every turn and **never waits** on a probe;
      skipping or answering both keep the exit one tap away.
- [x] **Opt-in packs + spice dial** work: turning a pack off removes its probes;
      spice = 0 shows none; spice = max still caps at ~2/session.
- [x] Each module is **VoiceOver-operable** and respects reduce-motion; the mood
      grid exposes valence/energy as adjustable values.
- [x] The **reachability test** still passes with probe nodes + value-routes; the
      DEBUG launch assertion catches a bad probe id / route target.
- [x] Nothing leaves the device except the **opt-in** `HKStateOfMind` write; the
      bridge is absent/no-op below iOS 18.
- [x] Build is clean on the **iOS 26 simulator** and the glass cards verify per the
      project's iOS-26 sim note.

## References

- **Momentary-state sampling (EMA / ESM / μEMA):**
  [Simply Psychology — EMA](https://www.simplypsychology.org/ecological-momentary-assessment.html) ·
  [Mendez et al. 2019 — EMA for mood/stress, systematic review (JMIR mHealth)](https://mhealth.jmir.org/2019/4/e11215/) ·
  [Ponnada et al. — μEMA longitudinal engagement (ACM IMWUT)](https://dl.acm.org/doi/abs/10.1145/3749541) ·
  [Intille et al. 2022 — μEMA pilot (JMIR Formative)](https://formative.jmir.org/2022/2/e32772) ·
  [Yang et al. 2024 — "Ask Less, Learn More" adaptive EMA (ACM IMWUT)](https://dl.acm.org/doi/10.1145/3699735)
- **Mood / energy UI prior art:**
  [Yale — How We Feel](https://medicine.yale.edu/news-article/the-how-we-feel-app-helping-emotions-work-for-us-not-against-us/) ·
  [The Mood Meter / RULER (valence × energy)](https://www.themoodmeter.com/the-mood-meter-a-comprehensive-guide-to-understanding-and-enhancing-emotional-intelligence/) ·
  [Apple — Log your State of Mind](https://support.apple.com/guide/iphone/log-your-state-of-mind-iph6a6decb13/ios) ·
  [HKStateOfMind (Apple Developer)](https://developer.apple.com/documentation/healthkit/hkstateofmind) ·
  [WWDC24 — Explore wellbeing APIs in HealthKit](https://developer.apple.com/videos/play/wwdc2024/10109/) ·
  [Riyam — Working with State of Mind APIs](https://rudrank.com/exploring-healthkit-working-with-state-of-mind)
- **Internal:**
  [0024 — Dialogue-Tree Introspection](0024_%5Bx%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md) ·
  [0004 — Mid-Session Check-Ins](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md) ·
  [0017 — The Science of Reflection](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md) ·
  [0005 — Liquid Glass & Data Aesthetic](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md) ·
  [0003 — Custom Question Paths & Marketplace](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md) ·
  [0008 — Research Blog & Data Journalism](0008_%5B_%5D_RESEARCH_BLOG_AND_DATA_JOURNALISM.md)
