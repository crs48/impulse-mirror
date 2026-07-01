# Attention Mirror — Richer Choose-Your-Own-Adventure: YAML Authoring, More Widgets, More Variety

> **Status:** Exploration. Make the choose-your-own-adventure engine **more fun,
> more varied, and much easier to author**. Three intertwined moves: **(1)** lift
> the dialogue trees out of Swift into a **human-readable data format** (YAML) so
> *all the copy lives in one place* and a non-engineer can read/edit a whole
> journey at a glance; **(2)** grow the **interactive-widget vocabulary** beyond
> today's energy / mood / social / slider cards (emotion wheel, body map,
> this-or-that, breathing pacer, commitment dial, …) behind a **one-line
> authoring reference**; **(3)** add engine **variety mechanisms** (state-aware
> guards, weighted variation pools, reusable sub-tree includes) so repeats feel
> fresh. Keep the repo's best property — **compile-checked, zero-dependency,
> fast-CI trees** — by authoring in YAML but **generating** the compiled graph.
>
> Builds on / extends:
> [0024 — Dialogue-Tree Introspection](0024_%5B_%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md)
> (the `DialogueNode`/`DialogueTree` runtime contract + the DSL this reshapes),
> [0025 — State-Probe Modules](0025_%5B_%5D_STATE_PROBE_MODULES_AND_DIALOGUE_VARIETY.md)
> (the widget vocabulary this grows),
> [0003 — Custom Question Paths & Journey Marketplace](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)
> (the `JourneyPack` serialization this finally realizes),
> [0026 — Chat Rewind](0026_%5B_%5D_CHAT_REWIND_AND_REDO_ANSWERS.md)
> (the deterministic replay a data format must preserve).

## Problem Statement

The dialogue trees are the heart of the product, and today they're **Swift
source**. A single generic-reason file,
[`GenericReasons.swift`](../../AttentionMirror/Chat/Dialogue/Trees/GenericReasons.swift),
is **349 lines** of `Tree { Node { Say(…) Choice(…) } }` for ~13 reasons. It's a
tidy `@resultBuilder` DSL ([`DialogueBuilder.swift`](../../AttentionMirror/Chat/Dialogue/DialogueBuilder.swift)),
but three frictions are now visible:

1. **The copy is buried in code.** To read or tune the *words* — the thing that
   actually makes reflection land (0017) — you scroll past Swift syntax,
   `goTo:` labels, and node ids. There's no single place to see "all the text of
   the bored journey." Editing a line means opening Xcode, and a writer who isn't
   a Swift dev can't touch it safely.
2. **Adding a widget is under-documented, not under-powered.** The `Module("id")`
   seam is clean — a node renders any `ProbeCatalog` widget by id
   ([`DialogueBuilder.swift:62`](../../AttentionMirror/Chat/Dialogue/DialogueBuilder.swift)) —
   but the *set* of widgets is small (energy, mood-meter, social, slider, emoji),
   and there's no crisp "here's how you add a new one" path. The fun, tactile
   part of the experience is capped by widget count.
3. **Variety is shallow.** Repeats can feel same-y: `Say(…)` picks a variant by
   `seed % count` (uniform, no avoid-last-seen,
   [`DialogueTreeEngine.swift:106`](../../AttentionMirror/Chat/DialogueTreeEngine.swift));
   routing can't yet branch on *state* (time of night, the energy you just logged,
   your streak); and every generic tree re-authors near-identical closers instead
   of sharing them.

The ask: make authoring these adventures feel like **writing a screenplay with
props** — all the dialogue readable in one file, interactive widgets dropped in
by name, and enough engine expressiveness that no two visits feel identical.

## Executive Summary

The pivotal fact: **the format is already decoupled from the engine.** The DSL
"is just sugar — it produces the plain `DialogueNode` graph that is the real
runtime contract" ([`DialogueBuilder.swift:5`](../../AttentionMirror/Chat/Dialogue/DialogueBuilder.swift)).
`DialogueNode`/`DialogueTree` are plain value types
([`DialogueNode.swift`](../../AttentionMirror/Chat/Dialogue/DialogueNode.swift)).
So **anything that produces a `DialogueTree` slots in without touching the engine,
the director, the rewind, or the renderer** — a YAML loader, a codegen step, or a
downloaded pack all target the same shape.

Recommendation — a **YAML single-source with build-time codegen**, plus a
**DEBUG hot-reload playground**, plus a **widget registry**:

- **Author in YAML.** `Trees/*.dialogue.yaml` becomes the source of truth — every
  prompt, choice, and route visible in one screen, editable by anyone. A
  generator emits the compiled `DialogueTree`s, so **release builds stay
  zero-dependency and compile-checked**, and the `swiftc`-only CI reachability
  gate ([`dialogue-trees.yml`](../../.github/workflows/dialogue-trees.yml)) is
  unchanged — it just compiles the generated Swift.
- **Hot-reload while writing.** In DEBUG, load the raw YAML from the bundle and
  render any tree in an **interactive in-app playground** (a real upgrade over
  today's "print Mermaid to the console",
  [`SettingsView.swift:64`](../../AttentionMirror/Settings/SettingsView.swift)) —
  edit a line, see the journey (and its widgets) live, no rebuild.
- **Grow widgets behind a registry.** Turn the `ProbeKind` switch
  ([`ProbeCard.swift:45`](../../AttentionMirror/Probes/Views/ProbeCard.swift)) into
  a small registry so a new widget is *"add a `ProbeKind`, add a card, add a
  catalog row"* — then any YAML tree references it by `module: <id>`. Ship a
  first wave: **emotion wheel, body map, this-or-that, breathing pacer,
  commitment dial**.
- **Deepen the engine.** Add **guards** (a choice/route can depend on the last
  probe value, hour, or streak), **weighted / avoid-repeat variation**, and
  **`include`d sub-trees** so shared closers are authored once.

This keeps the deterministic replay that 0026's rewind depends on, and it lays
the exact groundwork the [0003](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)
`JourneyPack` marketplace needs (a runtime pack loader is then a small additive
step on the same schema).

## Current State In The Repository

### The authoring stack today

```mermaid
flowchart LR
    subgraph Author["Authoring (Swift source)"]
        DSL["Tree { Node { Say / Choice / Route / Module } }<br/>DialogueBuilder.swift"]
    end
    DSL --> Node["DialogueNode / DialogueTree<br/>(plain value types)"]
    Node --> Cat["DialogueCatalog.all"]
    Cat --> Dir["DialogueDirector.selectTree"]
    Dir --> Eng["DialogueTreeEngine (walks current/path)"]
    Eng --> Turn["DirectorTurn"] --> UI["ReflectionChatView + ProbeCard"]
    Node --> Issues["issues() — reachability"]
    Issues --> CI["dialogue-trees.yml (swiftc, no Xcode)"]
    Issues --> Assert["DEBUG launch assert (AttentionMirrorApp.swift:27)"]
    Node --> Mermaid["tree.mermaid() → console (SettingsView)"]
```

- **The DSL** ([`DialogueBuilder.swift`](../../AttentionMirror/Chat/Dialogue/DialogueBuilder.swift)):
  `Say(variants…)`, `Choice(label, goTo:)`, `Route(keywords, goTo:)`,
  `Deepen(id)`, `Module(probeId)`, `RouteValue(range, goTo:)`. The **first node is
  the entry**.
- **The trees**: [`GenericReasons.swift`](../../AttentionMirror/Chat/Dialogue/Trees/GenericReasons.swift)
  (13 reason floors, 349 lines), [`Instagram.swift`](../../AttentionMirror/Chat/Dialogue/Trees/Instagram.swift)
  (3), [`YouTube.swift`](../../AttentionMirror/Chat/Dialogue/Trees/YouTube.swift) (2).
- **The runtime contract**: [`DialogueNode.swift`](../../AttentionMirror/Chat/Dialogue/DialogueNode.swift) —
  `prompts`, `choices`, `routes`, `deepen`, `probe`, `valueRoutes`, plus
  `issues()` (dangling edges + orphans) and `reachable`.
- **Validation, three ways, all off one function** (`DialogueCatalog.issues()`):
  the [unit test](../../AttentionMirrorTests/DialogueTreeTests.swift), the DEBUG
  launch `assert` ([`AttentionMirrorApp.swift:27`](../../AttentionMirror/App/AttentionMirrorApp.swift)),
  and the **standalone `swiftc` CI** ([`scripts/dialogue-check/main.swift`](../../scripts/dialogue-check/main.swift)
  + [`dialogue-trees.yml`](../../.github/workflows/dialogue-trees.yml)). The CI is
  fast and Xcode-free *because the dialogue core is Foundation-only* — a property
  any format change must respect or consciously trade away.

### The widgets today

Five `ProbeKind`s ([`Probe.swift:6`](../../AttentionMirror/Probes/Probe.swift)),
each a small inline card switched in [`ProbeCard.swift:45`](../../AttentionMirror/Probes/Views/ProbeCard.swift):

| `ProbeKind` | Card | Captures |
| --- | --- | --- |
| `moodMeter` | [`MoodMeterCard`](../../AttentionMirror/Probes/Views/MoodMeterCard.swift) — valence×energy grid | 2 signals (valence + energy) |
| `energyBattery` | [`EnergyBatteryCard`](../../AttentionMirror/Probes/Views/EnergyBatteryCard.swift) — 5-bar tap | 1 |
| `slider` | [`SliderProbeCard`](../../AttentionMirror/Probes/Views/SliderProbeCard.swift) — hydration/hunger | 1 |
| `socialBattery` | [`SocialBatteryCard`](../../AttentionMirror/Probes/Views/SocialBatteryCard.swift) — alone/one/group | 1 |
| `emoji` | `EmojiProbe` (in ProbeCard.swift) — mood scale | 1 |

A tree node uses one with `Module("energy.batt")`; the captured value can
`RouteValue(…)` the branch (see `tired` in
[`GenericReasons.swift:167`](../../AttentionMirror/Chat/Dialogue/Trees/GenericReasons.swift)).
The scheduler ([`ProbeScheduler.swift`](../../AttentionMirror/Probes/ProbeScheduler.swift))
also weaves 0–2 *interlude* widgets per session, opt-in by pack
([`ProbeSettings.swift`](../../AttentionMirror/Probes/ProbeSettings.swift)). The
"body map / multi-select / this-or-that" widgets are already flagged as
fast-follows in 0025.

### What does not exist yet

No runtime resource loading of any kind (`grep` for `Bundle.main` / `JSONDecoder`
finds only the export file and version string). No content packs. No live preview
(only console Mermaid). No SPM dependencies at all — the project is a plain
XcodeGen app target ([`project.yml`](../../project.yml)) with a single source path.

## External Research

**Dialogue formats (Ink / Yarn / Twine).** The prior art splits by philosophy.
**Ink** and **Yarn Spinner** are *text-first scripting languages* writers work in
directly; Yarn's syntax is explicitly "inspired by film/theater scripts … plain
text with flow control." The consistent recommendation: choose text-based scripting
when "writers are comfortable with markup **and you want clean Git diffs**" — which
is exactly our case (the copy is the product, and we diff it constantly).
Full node-graph GUIs (articy, arcweave, Twine's map) are overkill for short
introspection trees. ([Twine vs Yarn vs Ink comparison](https://narrativeflow.dev/blog/twine-vs-yarn-spinner-vs-ink-vs-narrativeflow-which-branching-dialogue-tool-is-right-for-your-game/), [Neil — authoring in Twine/Ink/Yarn](https://medium.com/@haikus_by_KN/authoring-interactive-narrative-in-twine-2-vs-ink-a-quick-and-dirty-comparison-using-examples-e695eb4dfc3e))

**Data formats + schema validation.** Games "rely on structured formats like JSON,
HJSON, TOML, or YAML," and the modern practice is **schema-validated** content with
tooling that "validates connections and detects missing links to reduce errors" —
i.e. our `issues()` check, but for a data file. YAML has first-class **JSON-Schema**
validation ([JSON Schema for YAML](https://json-schema-everywhere.github.io/yaml)),
which gives editor autocomplete + red squiggles for free. ([Drafft — branching dialogue tooling](https://drafft.dev/blog/branching-dialogue-tool))

**Swift parsers.** If we load at runtime: **Yams** is the standard Swift YAML
parser (Codable-native, mature) ([Yams](https://github.com/jpsim/Yams)); for TOML,
**TOMLKit** / **TOMLDecoder** ([TOMLKit](https://github.com/LebJe/TOMLKit)). YAML
wins for our shape — nested prompt lists and choice arrays read cleanly; TOML is
happier for flat config than for deep trees.

**iOS content loading.** Bundled resources are trivial to read; *dynamic* code
loading is where startup cost lives (dyld image loading can add seconds) — which
argues for **data packs, not code plugins**, and for **compiling the default
content in** rather than parsing it at every launch. ([Apple — accessing a bundle's contents](https://developer.apple.com/library/archive/documentation/CoreFoundation/Conceptual/CFBundles/AccessingaBundlesContents/AccessingaBundlesContents.html))

**Widget design (μEMA).** The momentary-assessment literature is unusually
prescriptive and validates our instinct: **microinteractions** — "a single
question answered in a glance and a tap … 3–5 seconds" — reduce burden without
losing signal density. Every new widget should stay a **one-tap μEMA**, not a
form. Common validated instruments to draw widgets from: Likert/slider VAS,
emotion wheels, and body maps. ([μEMA pilot, PMC](https://pmc.ncbi.nlm.nih.gov/articles/PMC8867293/), [μEMA smartwatch feasibility, Frontiers](https://www.frontiersin.org/journals/neurology/articles/10.3389/fneur.2025.1564657/full))

## Key Findings

1. **Format is already a pluggable seam.** The engine consumes `DialogueTree`
   values; how they're produced is free to change. This de-risks the whole effort.
2. **The zero-dep, compile-checked, `swiftc`-CI property is the crown jewel.** A
   naive "load YAML at runtime with Yams" trades all three away (new dep, runtime
   validation, CI needs Yams). **Codegen keeps them.**
3. **Widgets are already referenced by id** — the authoring cost of a new widget is
   *building the SwiftUI card*, not wiring it into dialogue. A registry + a recipe
   makes it a documented 3-step task.
4. **Determinism is load-bearing.** 0026's rewind and the seeded variation both
   assume same-input→same-output. A data format must preserve stable ordering and
   seeded selection (no dictionary-iteration nondeterminism).
5. **Most "variety" wins are engine features, not content volume** — guards,
   weighted variation, and includes multiply the existing content.
6. **Validation must move with the format.** Whatever authoring format wins, keep a
   single `issues()`-style gate that runs in CI and blocks a dangling edge — now
   extended to "unknown `module:` id" and "guard references unknown signal."

## Options And Tradeoffs

Three semi-independent decisions. Pick one from each; the recommendation combines
them.

### Decision A — the authoring format

| Option | What | Pros | Cons |
| --- | --- | --- | --- |
| **A1. Keep the Swift DSL, sugar it up** | Add `Probe`/`Scene`/weighted `Say`; leave trees in `.swift` | Zero migration; compile-safe; jump-to-def | Copy still lives in code; non-devs still locked out; the core ask ("all text in one place") unmet |
| **A2. YAML + build-time codegen** ★ | `*.dialogue.yaml` is source; a generator emits compiled `DialogueTree`s | **All copy in one readable file**; keeps zero-dep runtime, compile-safety, `swiftc` CI; clean diffs | A codegen step to build & maintain; generated Swift is an artifact |
| **A3. YAML loaded at runtime (Yams)** | Parse `.yaml` from the bundle at launch | Simplest mental model; enables hot-reload + downloadable packs directly | New SPM dep; validation & failures move to runtime; CI leaves pure `swiftc`; launch parse cost |
| **A4. TOML** | Same as A2/A3 but TOML | Great for flat config | Deep branching trees read worse than YAML; smaller Swift ecosystem |

### Decision B — the widget system

| Option | What | Pros | Cons |
| --- | --- | --- | --- |
| **B1. Keep the `switch`, add cases** | New `ProbeKind` + a `case` in `ProbeCard` | Minimal | The switch grows unbounded; no "how to add" contract; easy to forget the answered-bubble mapping |
| **B2. A widget registry** ★ | `ProbeKind → (card, answered-bubble label/icon)` table; a documented 3-step recipe | Adding a widget is mechanical & discoverable; one place wires card + bubble + catalog | A small refactor of `ProbeCard` / `AnsweredProbeBubble` |
| **B3. Fully data-driven widgets** | Describe widgets themselves in data (a generic "N-segment picker" schema) | New simple widgets need no Swift | Over-abstract for bespoke cards (mood grid, body map); fights SwiftUI |

### Decision C — variety mechanisms (engine)

| Option | What | Pros | Cons |
| --- | --- | --- | --- |
| **C1. Weighted / avoid-repeat `Say`** | Variation pool gains weights + "don't repeat last shown" | Cheap; immediate freshness | Needs a tiny per-tree recent-phrasing memory |
| **C2. Guards on choices/routes** ★ | A choice/route can require a condition (last probe value band, hour, streak, prior answer) | Generalizes the existing `valueRoutes`; unlocks state-aware, time-aware journeys | New (small) condition type + evaluator; more to validate |
| **C3. `include` sub-trees** | Shared closers/scenes authored once, referenced by id | DRY; kills the duplicated `hoped/pass/want` closers | Namespacing of node ids across includes |
| **C4. Just write more content** | More trees, apps, lenses | No engine risk | Linear effort; doesn't fix same-y repeats |

## Recommendation

Adopt **A2 + B2 + (C1, C2, C3)** — *YAML single-source with codegen, a widget
registry, and the three engine variety features* — sequenced so each phase ships
value alone.

**Why A2 over A3 (the crux).** The user wants readable, one-place copy — both A2
and A3 deliver that. A2 *additionally* preserves everything that makes this
codebase pleasant: no runtime dependency, compile-time safety, and the
Xcode-free `swiftc` CI gate. A3's real prize is **hot-reload + downloadable
packs** — so we get hot-reload the cheap way (a **DEBUG-only** bundle loader that
never ships in release) and defer runtime packs to when
[0003](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)'s marketplace
is actually being built, reusing the exact same schema and validator. Best of
both: writers hot-reload; users run compiled, verified content.

### The authoring pipeline

```mermaid
flowchart TD
    Y["Trees/*.dialogue.yaml<br/>(single source — all copy visible)"]
    Y -->|scripts/dialogue-gen| G["GeneratedTrees.swift<br/>(DialogueTree literals)"]
    G --> App["Compiled into the app<br/>(zero-dep, type-safe)"]
    Y -->|JSON-Schema| Lint["editor squiggles + CI validate"]
    G --> Issues["DialogueCatalog.issues()<br/>+ unknown-module + guard checks"]
    Issues --> CI["dialogue-trees.yml (swiftc)"]
    subgraph DEBUG["DEBUG only"]
      Y -.bundle.-> HR["Hot-reload loader (Yams, #if DEBUG)"]
      HR --> Play["In-app Dialogue Playground<br/>renders any tree + live widgets"]
    end
```

### What a tree looks like in YAML (the readability win)

```mermaid
erDiagram
    TREE ||--o{ NODE : has
    NODE ||--o{ CHOICE : offers
    NODE ||--o{ ROUTE : "routes typed text"
    NODE ||--o{ VALUEROUTE : "routes widget value"
    NODE ||--o| MODULE : "renders widget"
    CHOICE ||--o| GUARD : "shown only if"
    ROUTE  ||--o| GUARD : "taken only if"
    TREE {
      string id
      string app
      string reason
      string lens
    }
    NODE {
      string id
      list prompts
      string deepen
      string module
    }
    GUARD {
      string signal
      string band
      string when
    }
```

### A state-aware journey (guards + widget), rendered

```mermaid
stateDiagram-v2
    [*] --> energyCheck
    energyCheck --> lowEnergy: value 0.0–0.4
    energyCheck --> okEnergy: value 0.4–1.0
    lowEnergy --> restIdea: (any)
    okEnergy --> nightCheck
    nightCheck --> windDown: guard hour ≥ 22
    nightCheck --> screenSwap: guard hour < 22
    note right of energyCheck
        module: energy.batt
        (widget renders inline)
    end note
    note right of nightCheck
        choice guarded by time —
        the same node asks a
        different next thing at night
    end note
```

### Concrete next steps

1. **Phase 1 — widgets & variety on the current DSL** (no format change, ships
   fun immediately): the widget registry (B2) + first new widgets (emotion wheel,
   body map, this-or-that, breathing pacer, commitment dial); weighted/avoid-repeat
   `Say` (C1). All backward-compatible.
2. **Phase 2 — YAML single-source** (A2): define the schema, port the catalog,
   build `scripts/dialogue-gen`, extend `issues()`, wire the DEBUG hot-reload
   playground. The generated Swift keeps CI/tests identical.
3. **Phase 3 — guards & includes** (C2, C3): add the small condition type + shared
   scene library, expressed in YAML.
4. **Later — runtime packs** (A3 path) only when 0003's marketplace is built.

## Example Code

### YAML schema — the whole `tired` journey in one readable place

```yaml
# Trees/generic.tired.dialogue.yaml   — reads top-to-bottom like a script
id: generic.tired
reason: tired
lens: body
entry: energyCheck
nodes:
  energyCheck:
    say: "Winding down makes sense — a scroll can quietly wake the brain back up. First, a quick read:"
    module: energy.batt          # ← drops the interactive widget in by name
    value_routes:
      - { range: [0.0, 0.4], goTo: lowEnergy }
      - { range: [0.4, 1.0], goTo: okEnergy }
    deepen: okEnergy

  lowEnergy:
    say:                         # a variation pool — the engine picks one (weighted)
      - "Running low — a feed can fake a second wind that costs you later. Rest, or a gentle wind-down?"
      - { text: "Low battery. Real rest, or just a softer landing?", weight: 0.5 }
    choices:
      - { label: "Rest",      goTo: rest }
      - { label: "Wind-down", goTo: wind }
    deepen: wind

  okEnergy:
    say: "Something left in the tank. Is this the screen you want, or just the nearest one?"
    choices:
      - { label: "The one I want", goTo: null }          # null = leaf → agency menu
      - { label: "Nearest one",    goTo: screen, when: { hour: "<22" } }   # guard (Phase 3)
    deepen: wind

  # …rest, screen, wind…
  _include: [closers.windDown]   # shared scene, authored once (Phase 3)
```

### The generator target — it just emits today's value types

```swift
// GeneratedTrees.swift (produced by scripts/dialogue-gen; compiled in — zero-dep)
enum GeneratedTrees {
    static let all: [DialogueTree] = [generic_tired, /* … */]

    static let generic_tired = DialogueTree(
        id: "generic.tired", appKey: nil, canonicalKey: "tired", lens: .body,
        entry: "energyCheck",
        nodes: [
            "energyCheck": DialogueNode(
                id: "energyCheck",
                prompts: ["Winding down makes sense — …"],
                choices: [], routes: [], deepen: "okEnergy",
                probe: "energy.batt",
                valueRoutes: [.init(lo: 0.0, hi: 0.4, next: "lowEnergy"),
                              .init(lo: 0.4, hi: 1.0, next: "okEnergy")]),
            // …
        ])
}
// DialogueCatalog.all switches from GenericReasonTrees + … to GeneratedTrees.all
```

### Adding a new widget — the documented 3-step recipe (registry)

```swift
// 1) A new kind (Probe.swift)
enum ProbeKind: String, CaseIterable, Hashable {
    case moodMeter, emoji, energyBattery, slider, socialBattery
    case emotionWheel     // ← new
}

// 2) A card (Probes/Views/EmotionWheelCard.swift) — a one-tap μEMA, like its siblings
struct EmotionWheelCard: View {
    var onAnswer: (ProbeAnswer) -> Void
    // tap a wedge → onAnswer(ProbeAnswer(value: valence, text: "anxious",
    //                                    extras: [("mood.energy", arousal)]))
}

// 3) Register it once — card + answered-bubble label/icon in ONE table
enum ProbeWidgetRegistry {
    static func card(_ probe: Probe, _ onAnswer: @escaping (ProbeAnswer) -> Void,
                     _ onSkip: @escaping () -> Void) -> AnyView {
        switch probe.kind {
        case .emotionWheel: return AnyView(EmotionWheelCard(onAnswer: onAnswer))
        // …existing cases…
        }
    }
    static func bubble(for signalKey: String) -> (name: String, symbol: String) { /* … */ }
}
```

Then any YAML tree uses it with a single line: `module: emotion.wheel`.

### A candidate first wave of widgets

| Widget | `ProbeKind` | One-tap capture | Woven where |
| --- | --- | --- | --- |
| **Emotion wheel** (Plutchik-lite) | `emotionWheel` | valence + arousal + a *named* feeling | "anxious"/"lonely" trees; richer than the emoji scale |
| **Body map** | `bodyMap` | where you feel it (tag) | the `body`-lens anxious/tired trees (0025 fast-follow) |
| **This-or-that** | `thisOrThat` | A/B tap (e.g. "wired ↔ tired") | any fork; playful, fast |
| **Breathing pacer** | `breathPacer` | completed a 3-breath ring (a mini [`BreatherCard`](../../AttentionMirror/Chat/BreatherCard.swift)) | closers; urge-surfing nodes |
| **Commitment dial** | `commitDial` | how sure are you (0–1) | at the close, before Open/Put-it-down |
| **Time-estimate** | `timeGuess` | "how long will you be?" (min) | seeking/checking trees — sets an intention |

## Risks And Open Questions

- **Codegen is real machinery.** A `scripts/dialogue-gen` (Swift or a tiny Node
  script) must run in the build and in CI, and stay debuggable. *Mitigation:* keep
  it dumb (YAML→Swift literals, no logic), commit the generated file, and have CI
  fail if it's stale (regenerate + `git diff --exit-code`). **Open:** SwiftPM
  build-tool plugin vs. a checked-in generated file vs. a pre-build Run Script
  phase — the checked-in file is simplest and keeps the `swiftc` CI trivial.
- **Determinism.** YAML maps are unordered; the generator must **sort nodes/edges
  deterministically** so `seed`-based variation and 0026 replay stay stable.
  *Mitigation:* canonical ordering in the generator + a golden test.
- **Two sources of truth during migration.** While porting, some trees are Swift,
  some YAML. *Mitigation:* migrate reason-by-reason; `DialogueCatalog.all` unions
  both until done; the reachability gate covers both.
- **Validation parity.** The `swiftc` CI validates the *generated* Swift — good —
  but a YAML typo should fail *early*, at authoring. *Mitigation:* ship a
  JSON-Schema for editor squiggles + a `dialogue-gen --check` that runs in CI
  before codegen.
- **DEBUG-only Yams.** A hot-reload loader adds Yams, but only behind `#if DEBUG`
  so release builds keep zero dependencies. **Open:** confirm SPM can scope a dep
  to a debug configuration cleanly (or vendor a minimal YAML reader for the
  playground).
- **Widget sprawl vs. focus.** More widgets is fun but can dilute the calm tone
  and fragment the signal corpus (every widget writes a `StateSignal` key). *Keep
  each a true one-tap μEMA*, and reuse `signalKey`s where the meaning matches so
  analysis stays coherent (0025).
- **Guards add surface to test.** A time/streak/last-value guard must never
  dead-end a node. *Mitigation:* extend `issues()` so a node whose every edge is
  guarded still has an unguarded fallback (`deepen`).
- **Localization.** Copy-in-YAML is a natural i18n seam (per-locale files) — worth
  designing the schema with that in mind now, even if unused.

## Implementation Checklist

**Phase 1 — widgets & variety (current DSL, ships fun first)**
- [x] Extract a `ProbeWidgetRegistry` from the `ProbeCard` switch and the
      `AnsweredProbeBubble` display map (one table: kind → card + bubble label/icon).
- [x] Add `EmotionWheelCard` (+ `ProbeKind.emotionWheel`, `ProbeCatalog` row) —
      captures valence + arousal + a named feeling.
- [x] Add `BodyMapCard`, `ThisOrThatCard`, `BreathPacerCard`, `CommitDialCard`
      (each a one-tap μEMA; register each; add catalog rows + packs).
- [ ] Weighted + avoid-last-seen `Say` variation in `DialogueTreeEngine.phrasing`
      (per-session recent-phrasing memory; keep it seeded/deterministic).
- [ ] Author 3–5 new trees / app-specific trees (TikTok, Reddit, X) using the new
      widgets, to prove the vocabulary.

**Phase 2 — YAML single-source + codegen**
- [ ] Define the `*.dialogue.yaml` schema (tree/node/choice/route/valueRoute/module)
      + a JSON-Schema for editor validation.
- [ ] Write `scripts/dialogue-gen` (YAML → `GeneratedTrees.swift`, canonical
      ordering) with a `--check` mode.
- [ ] Port `GenericReasons` / `Instagram` / `YouTube` trees to `.dialogue.yaml`
      (verify byte-identical `DialogueTree`s via a golden test).
- [ ] Point `DialogueCatalog.all` at `GeneratedTrees.all`; delete the ported Swift.
- [ ] Extend `DialogueCatalog.issues()` (already checks unknown `probe` id) with
      guard-references-known-signal and every-node-has-an-unguarded-exit.
- [ ] Update `dialogue-trees.yml` to (a) run `dialogue-gen --check` (stale-gen
      guard) and (b) compile `GeneratedTrees.swift` in the existing `swiftc` step.
- [ ] Add the **DEBUG Dialogue Playground**: load bundled YAML via Yams (`#if
      DEBUG`), list trees, tap to walk one interactively with live widgets;
      hot-reload on file change. Replaces the console-Mermaid button.

**Phase 3 — guards & includes**
- [ ] Add a `Guard` condition type (last-probe-value band | hour range | streak |
      prior-answer) + evaluator in the engine; extend `Choice`/`Route`.
- [ ] Add `include`/`Scene` shared sub-trees with node-id namespacing; de-duplicate
      the generic closers into a shared scene library.
- [ ] Author a flagship state-aware journey (e.g. a late-night tree that branches on
      hour + energy) end-to-end in YAML as the showcase.

## Validation Checklist

- [ ] Every ported YAML tree produces a `DialogueTree` byte-identical to the old
      Swift one (golden test over `DialogueCatalog.all`).
- [ ] `DialogueCatalog.issues()` is empty for the full catalog; a deliberately
      dangling YAML edge / unknown `module:` id makes CI **fail**.
- [ ] The `swiftc` `dialogue-check` CI still runs Xcode-free and green; a stale
      `GeneratedTrees.swift` (YAML edited, not regenerated) fails the `--check` gate.
- [ ] Determinism: same seed + same tree yields the same turn sequence before and
      after the format change (covers 0026 rewind replay).
- [ ] Each new widget is a **one-tap** capture (≤5s), writes the expected
      `StateSignal`(s), renders as an `AnsweredProbeBubble`, and re-pops correctly on
      a 0026 rewind.
- [ ] A guarded node never dead-ends: with the guard false, the fallback (`deepen`)
      still advances — asserted by an `issues()` rule and a unit test.
- [ ] Weighted `Say` never repeats the last-shown variant when >1 exists; output
      stays deterministic for a fixed seed.
- [ ] The DEBUG playground renders every tree, walks branches, shows live widgets,
      and hot-reloads on a YAML edit without a rebuild — and is absent from release
      builds (no Yams linked in Release).
- [ ] `DialogueDirector.selectTree` still resolves a tree for every canonical reason
      (existing `testEveryReasonResolvesToATree`).
- [ ] Copy review: a non-engineer can open one `.dialogue.yaml` and read/edit an
      entire journey's text without touching Swift.

## References

- Repo — authoring & engine:
  [`DialogueBuilder.swift`](../../AttentionMirror/Chat/Dialogue/DialogueBuilder.swift),
  [`DialogueNode.swift`](../../AttentionMirror/Chat/Dialogue/DialogueNode.swift),
  [`DialogueTreeEngine.swift`](../../AttentionMirror/Chat/DialogueTreeEngine.swift),
  [`DialogueCatalog.swift`](../../AttentionMirror/Chat/Dialogue/DialogueCatalog.swift),
  [`DialogueMermaid.swift`](../../AttentionMirror/Chat/Dialogue/DialogueMermaid.swift)
- Repo — trees:
  [`GenericReasons.swift`](../../AttentionMirror/Chat/Dialogue/Trees/GenericReasons.swift),
  [`Instagram.swift`](../../AttentionMirror/Chat/Dialogue/Trees/Instagram.swift),
  [`YouTube.swift`](../../AttentionMirror/Chat/Dialogue/Trees/YouTube.swift)
- Repo — widgets & scheduling:
  [`Probe.swift`](../../AttentionMirror/Probes/Probe.swift),
  [`ProbeCard.swift`](../../AttentionMirror/Probes/Views/ProbeCard.swift),
  [`MoodMeterCard.swift`](../../AttentionMirror/Probes/Views/MoodMeterCard.swift),
  [`EnergyBatteryCard.swift`](../../AttentionMirror/Probes/Views/EnergyBatteryCard.swift),
  [`SocialBatteryCard.swift`](../../AttentionMirror/Probes/Views/SocialBatteryCard.swift),
  [`SliderProbeCard.swift`](../../AttentionMirror/Probes/Views/SliderProbeCard.swift),
  [`ProbeScheduler.swift`](../../AttentionMirror/Probes/ProbeScheduler.swift),
  [`ProbeSettings.swift`](../../AttentionMirror/Probes/ProbeSettings.swift)
- Repo — validation & DX:
  [`scripts/dialogue-check/main.swift`](../../scripts/dialogue-check/main.swift),
  [`.github/workflows/dialogue-trees.yml`](../../.github/workflows/dialogue-trees.yml),
  [`DialogueTreeTests.swift`](../../AttentionMirrorTests/DialogueTreeTests.swift),
  [`SettingsView.swift`](../../AttentionMirror/Settings/SettingsView.swift),
  [`AttentionMirrorApp.swift`](../../AttentionMirror/App/AttentionMirrorApp.swift)
- Prior explorations:
  [0024 — Dialogue-Tree Introspection](0024_%5B_%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md),
  [0025 — State-Probe Modules](0025_%5B_%5D_STATE_PROBE_MODULES_AND_DIALOGUE_VARIETY.md),
  [0003 — Custom Question Paths & Journey Marketplace](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md),
  [0026 — Chat Rewind](0026_%5B_%5D_CHAT_REWIND_AND_REDO_ANSWERS.md)
- External — formats & prior art:
  [Twine vs Yarn vs Ink comparison](https://narrativeflow.dev/blog/twine-vs-yarn-spinner-vs-ink-vs-narrativeflow-which-branching-dialogue-tool-is-right-for-your-game/),
  [Authoring in Twine/Ink/Yarn (Neil)](https://medium.com/@haikus_by_KN/authoring-interactive-narrative-in-twine-2-vs-ink-a-quick-and-dirty-comparison-using-examples-e695eb4dfc3e),
  [Drafft — branching dialogue tooling](https://drafft.dev/blog/branching-dialogue-tool),
  [JSON Schema for YAML](https://json-schema-everywhere.github.io/yaml),
  [Yams (Swift YAML)](https://github.com/jpsim/Yams),
  [TOMLKit](https://github.com/LebJe/TOMLKit)
- External — widget / μEMA research:
  [μEMA pilot (PMC)](https://pmc.ncbi.nlm.nih.gov/articles/PMC8867293/),
  [μEMA smartwatch feasibility (Frontiers)](https://www.frontiersin.org/journals/neurology/articles/10.3389/fneur.2025.1564657/full),
  [Apple — accessing a bundle's contents](https://developer.apple.com/library/archive/documentation/CoreFoundation/Conceptual/CFBundles/AccessingaBundlesContents/AccessingaBundlesContents.html)
