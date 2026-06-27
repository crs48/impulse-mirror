# Attention Mirror — Dialogue-Tree Introspection (Remove AI, Go Choose-Your-Own-Adventure)

> **Status:** Exploration. **Rip out the on-device LLM** (Apple Intelligence /
> Foundation Models) from every flow and replace the "AI guesses what to say"
> rung with a **choose-your-own-adventure dialogue-tree** system: pre-authored,
> richly-branching introspection trees that are **per-app** (Instagram asks
> Instagram things, YouTube asks YouTube things) and **per-reason**, selected
> **intelligently from your last one or two choices**, lightly **randomized** so
> repeats feel fresh. Answer chips collapse to **only the simple choices baked
> into the current tree node**; a user can always **type their own off-the-cuff
> answer**, which the tree routes on. Everything we say is **written by us, ahead
> of time** — a future *paid* AI rung may only ever **pick among** pre-authored
> trees / recommendations, never generate the words. All of it is logged so a
> later **analysis** layer can mirror back *why you reach, when, and how you
> felt* — and trend it weekly / monthly / yearly.
>
> This is the **deliberate inverse of [0020](0020_%5B_%5D_AI_GUIDED_INTROSPECTION_AND_SCRIPTED_FLOWS.md)**:
> 0020 added the Foundation Models rung *above* the scripted floor; 0024 removes
> that rung and **grows the floor into the whole building** — a real branching
> engine, not the linear `IntrospectionFlows` sequence we have today.
>
> Builds on / supersedes:
> [0020 — AI-Guided Introspection & Scripted Flows](0020_%5B_%5D_AI_GUIDED_INTROSPECTION_AND_SCRIPTED_FLOWS.md)
> (the `ChatEngine`/`DirectorTurn` seam this keeps; the FM rung this deletes),
> [0018 — Conversational Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md)
> (the chat surface, the menu of agency),
> [0017 — The Science of Reflection](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md)
> (CBT downward-arrow, MI/OARS, RAIN, WOOP — the *content* of the trees),
> [0003 — Custom Question Paths & Journey Marketplace](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)
> (data-driven flow graphs / `JourneyPack` — the *serialization* this enables),
> [0019 — Per-App Reason Ranking](0019_%5B_%5D_PER_APP_REASON_RANKING_AND_INLINE_STATS.md)
> (frecency ranking of root choices — kept; it is **not** AI),
> [0006 — Monetization](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md)
> (the *paid* AI selector is a later Pro depth).

## Problem Statement

The reflection chat currently runs on a **two-rung engine ladder** (0020): an
on-device **Apple Intelligence** rung
([`FoundationModelEngine.swift`](../../AttentionMirror/Chat/FoundationModelEngine.swift))
that drives the back-and-forth when the hardware supports it, falling back to a
deterministic **scripted floor**
([`ScriptedEngine.swift`](../../AttentionMirror/Chat/ScriptedEngine.swift) +
[`IntrospectionFlows.swift`](../../AttentionMirror/Chat/IntrospectionFlows.swift)).

Three problems make the AI rung the wrong bet **right now**:

1. **On-device Apple Intelligence isn't good enough yet.** The 3B-parameter
   on-device model is terse, sometimes off-tone, and availability-gated to a
   sliver of devices (A17 Pro / M-series, iOS 26, English-first regions). Most
   users never see it; the ones who do get an inconsistent experience. The
   product wants a *consistent, high-quality* reflection on **every** device.
2. **Generation is the wrong job for an LLM here.** What makes reflection land is
   carefully-worded, psychologically-grounded prompts (0017). A small on-device
   model writing those live is strictly worse than a writer authoring them once.
   The valuable thing an AI *could* do — **decide which question to ask next given
   your history** — is a *selection* problem, not a *generation* problem, and it
   can wait for a capable (paid, cloud) model.
3. **The scripted floor is too shallow to stand alone.** Today's `ScriptedEngine`
   walks a **flat, linear** per-canonical sequence
   ([`IntrospectionFlows.deepenings`](../../AttentionMirror/Chat/IntrospectionFlows.swift):
   ~3 fixed questions per reason, identical regardless of app, no branching, no
   memory of your free-text answer). If the AI rung is gone, *this* becomes the
   whole experience — and it isn't rich enough.

The ask is to replace the LLM with a **genuine branching dialogue-tree system**
that is (a) **per-app** and per-reason, (b) **selected from recent history**,
(c) lightly **randomized**, (d) **annotatable and easy to follow in the
codebase** so the trees can grow nuanced without becoming unmaintainable, (e)
collapses answer chips to **only the tree's own simple choices** while always
allowing a **free-text** answer the tree can route on, and (f) **logs the full
path** so a later analysis layer (and, eventually, a more capable AI reading the
logs) can surface patterns over time.

## Executive Summary

- **Delete the AI rung, keep the seam.** Remove
  [`FoundationModelEngine.swift`](../../AttentionMirror/Chat/FoundationModelEngine.swift),
  the `IntrospectionSettings.aiGuided` toggle, the Settings switch, and the
  `NLEmbedding` tier of
  [`CanonicalTagger`](../../AttentionMirror/Core/CanonicalTagger.swift). **Keep**
  the `ChatEngine` protocol and `DirectorTurn` shape
  ([`ChatEngine.swift`](../../AttentionMirror/Chat/ChatEngine.swift)) — the UI is
  already engine-agnostic, so the chat surface barely changes.
- **One new engine: `DialogueTreeEngine`.** A single `ChatEngine` implementation
  that walks a **`DialogueNode` graph** instead of a linear list. Each node = a
  prompt (with a **variation pool** of phrasings), a few **simple `Choice`
  chips** (the *only* chips, each pointing at the next node), and an optional
  **free-text router** (keyword matchers → next node, plus a default deepen
  branch). It supersedes `ScriptedEngine` + `IntrospectionFlows`.
- **Trees are authored in a Swift DSL, annotated inline.** Author trees with a
  `@resultBuilder` so they *read like a tree* in source (SwiftUI-style), live in
  per-app / per-lens files under `AttentionMirror/Chat/Dialogue/`, compile-checked
  and type-safe, with rich `//` annotations and a **Mermaid exporter** + a
  **reachability validator** (unit test) so you can literally *see* and *verify*
  every tree. The DSL produces a plain `DialogueNode` value graph — the same graph
  a future **JSON `JourneyPack`** (0003) or an imported **Ink/Yarn** script could
  produce, so we never lock the format in.
- **A `DialogueDirector` selects the tree from recent history.** Reads your last
  one or two `Attempt`s (reason, app, recency) and picks an **entry tree** scored
  by `app-specific ∧ reason-specific ∧ lens-not-recently-used`, with light
  randomization so the same reason on the same app doesn't ask the same thing
  twice. This is the *one place* a future paid AI would slot in — as a **ranker
  over pre-authored candidates**, never a generator.
- **Chips collapse to the tree's own choices.** Kill the AI-authored
  `suggestedReplies`. The root turn's chips are the (still frecency-ranked, 0019 —
  not AI) canonical reasons; every turn after that shows only the **2–3 simple
  `Choice`s** the current node declares, plus the persistent **menu of agency**
  (Open / 60-second breather / Put it down / *type your own*).
- **Free text always works and routes on the tree.** A typed answer is matched by
  the node's keyword router to the best next node; no match → a generic "deepen"
  branch. The router is the *second* seam where a future paid AI could pick the
  next node — still choosing among **our** nodes.
- **Log the whole path for analysis.** Stamp each `ChatMessage` with the
  `treeId:nodeId` it came from (the `actionKey` field already exists) and record a
  compact `nodePath` + chosen feeling on the terminal `Attempt`. The analysis /
  insights layer (weekly / monthly / yearly mirrors, and eventually an AI reading
  the logs) is **future scope**, but the **logging that makes it possible ships
  now**.

## Current State In The Repository

The chat is already engine-agnostic, which is exactly why removing the AI rung is
a *refactor*, not a teardown.

```mermaid
flowchart LR
    RV["ReflectionChatView"] -->|"engine = ChatDirector.engine(isDemo:)"| CD["ChatDirector.engine()"]
    CD -->|"aiGuided ON & iOS 26 & available"| FM["FoundationModelEngine<br/>(Apple Intelligence)"]
    CD -->|"else (the floor)"| SE["ScriptedEngine"]
    FM -->|"refusal / error / unavailable"| SE
    SE -->|"IntrospectionFlows<br/>(flat per-canonical list)"| Turn["DirectorTurn<br/>{message, suggestedReplies, canDeepen}"]
    FM -->|"@Generable AssistantTurn"| Turn
    Turn --> RV
    CT["CanonicalTagger<br/>(keyword + NLEmbedding)"] -.->|"free text → canonicalKey"| RV
    style FM fill:#fde2e2,stroke:#c62828
    style SE fill:#d6f5d6,stroke:#2e7d32
```

**What's there today (the seam we keep):**

- [`ChatEngine.swift`](../../AttentionMirror/Chat/ChatEngine.swift) — the
  `ChatEngine` protocol (`turn(userText:canonicalKey:step:target:history:) async
  -> DirectorTurn?`) and `DirectorTurn { message, suggestedReplies, canDeepen }`.
  **Keep both.** It also holds `IntrospectionSettings` (`aiGuided` toggle) —
  **remove that.**
- [`ChatDirector.swift`](../../AttentionMirror/Chat/ChatDirector.swift) — the
  **selector** `engine(isDemo:)` (lines 41–48) that prefers FM, else scripted;
  plus `openingHeadline` / `openingQuestion` / `todayStats`. The selector
  collapses to "always the tree engine"; the opening helpers stay.
- [`ReflectionChatView.swift`](../../AttentionMirror/Chat/ReflectionChatView.swift)
  — holds `@State engine`, calls `runTurn()` → `engine.turn(...)`, renders the
  dock. Mostly unchanged: one engine instead of a chosen one; chips now come from
  the node, not the model.

**What's there today (the AI we remove):**

- [`FoundationModelEngine.swift`](../../AttentionMirror/Chat/FoundationModelEngine.swift)
  — `import FoundationModels`, `SystemLanguageModel.default.availability`,
  `@Generable AssistantTurn`, `LanguageModelSession`. **Delete the file.**
- [`ScriptedEngine.swift`](../../AttentionMirror/Chat/ScriptedEngine.swift) +
  [`IntrospectionFlows.swift`](../../AttentionMirror/Chat/IntrospectionFlows.swift)
  — the linear floor. **Supersede** with `DialogueTreeEngine` + the `Dialogue/`
  tree catalog (the flow *content* is reused as tree nodes).
- [`CanonicalTagger.swift`](../../AttentionMirror/Core/CanonicalTagger.swift) —
  3-tier ladder: exact → keyword → **`NLEmbedding` nearest-neighbor** (lines 36–43).
  Drop the embedding tier (it's the only "AI" in tagging); keep exact + keyword.
  Tagger still runs to stamp `Attempt.canonicalKey` for the mirror.
- [`SettingsView.swift`](../../AttentionMirror/Settings/SettingsView.swift) — the
  "AI-guided reflection" toggle. **Remove.**

**What's there today (the data — the analysis substrate):**

- [`Attempt.swift`](../../AttentionMirror/Model/Attempt.swift) — `@Model` with
  `reasonLabel`, `canonicalKey`, `outcome` (`opened`/`attempted`), `startedAt`,
  `secondsToDecide`, `surface`. The per-session record. **Extend** with the tree
  path + feeling (below).
- [`ChatMessage.swift`](../../AttentionMirror/Chat/ChatMessage.swift) — `@Model`
  per-app transcript with an unused **`actionKey: String?`** field — perfect for
  stamping `treeId:nodeId`.
- [`CanonicalReason.swift`](../../AttentionMirror/Core/CanonicalReason.swift) — the
  13-key taxonomy (`bored`, `anxious`, `habit`, …, `other`) that keys per-reason
  trees and aggregates the mirror.
- [`SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift) +
  [`Target.swift`](../../AttentionMirror/Model/Target.swift) — the 20 known apps
  (Instagram, YouTube, TikTok, …) by `displayName` / `urlScheme` / `sfSymbol`.
  Per-app trees key off a **stable app key** derived from these.
- [`ReasonSuggester.swift`](../../AttentionMirror/Chat/ReasonSuggester.swift) +
  `Personalization` — frecency ranking of root reason chips (0019). **Not AI** —
  keep it to order the root node's choices.
- [`SafetyNet.swift`](../../AttentionMirror/Chat/SafetyNet.swift) — distress
  keyword detection → crisis hand-off, engine-independent. **Keep** (more
  important without an LLM persona to lean on).

**Proposed additions (additive, mirror the `Chat/` module):**

```
AttentionMirror/Chat/
  Dialogue/
    DialogueNode.swift          # NEW: the value-type node graph (the runtime contract)
    DialogueTree.swift          # NEW: a tree = id + lens + app/reason scope + nodes
    DialogueBuilder.swift       # NEW: @resultBuilder DSL — author trees that read like trees
    DialogueCatalog.swift       # NEW: registry of all trees (by app, reason, lens)
    Trees/
      GenericReasons.swift      # NEW: per-canonical trees (bored, anxious, habit, …)
      Instagram.swift           # NEW: Instagram-specific trees (comparison, "just posted?", …)
      YouTube.swift             # NEW: YouTube-specific trees (rabbit-hole, "one video?", …)
      …                         #      (TikTok, Reddit, X … added over time)
    DialogueMermaid.swift       # NEW: export any tree → Mermaid (debug menu + docs)
  DialogueTreeEngine.swift      # NEW: ChatEngine that walks a DialogueNode graph
  DialogueDirector.swift        # NEW: selects the entry tree from recent history
  ChatDirector.swift            # CHANGED: engine() returns the tree engine; opening helpers stay
  ChatEngine.swift              # CHANGED: drop IntrospectionSettings.aiGuided
  ReflectionChatView.swift      # CHANGED: chips from node choices; "type your own" always present
  ScriptedEngine.swift          # DELETE (superseded)
  IntrospectionFlows.swift      # DELETE (content migrates into Trees/)
  FoundationModelEngine.swift   # DELETE (the AI rung)
Core/
  CanonicalTagger.swift         # CHANGED: drop the NLEmbedding tier
Settings/
  SettingsView.swift            # CHANGED: remove "AI-guided reflection" toggle
Model/
  Attempt.swift                 # CHANGED: + treeId, + nodePath, + feeling (analysis substrate)
```

## External Research

The "branching narrative" problem is *solved* in the games / interactive-fiction
world — there's a generation of mature tools for exactly "a writer authors a
nuanced dialogue tree that a runtime walks." We borrow their **concepts** (nodes,
choices, knots, control-flow analysis) while staying Swift-native.

### Prior-art dialogue-tree tools

| Tool | Format | Authoring | Swift/iOS runtime | Killer feature for us |
|---|---|---|---|---|
| **Ink** (inkle) | `.ink` text → compiled JSON | writer-friendly markup; knots/stitches/diverts; weave syntax | **[InkSwift](https://github.com/maartene/InkSwift)** / **[ink-iOS](https://github.com/russellquinn/ink-iOS)** — both wrap **InkJS via JavaScriptCore** (no native Swift, no Linux) | battle-tested branching + variables; visual editor (Inky) |
| **Yarn Spinner** | `.yarn` text | screenplay-like; nodes + `->` options | Unity / Godot / Unreal first-party; **no first-party Swift** | **control-flow-graph analysis finds unreachable lines** — exactly the "is my tree well-formed?" check we want |
| **Twine / Twee** | passages (HTML/`.twee`) | **visual flowchart** of passages + links | none native; export-only | the **passage = node** mental model + drag-to-see-the-graph |
| **Swift result builders** | Swift | `@resultBuilder` DSL (SwiftUI-style) | **native, compile-checked** | type safety, IDE autocomplete, lives *in the codebase* |

Takeaways that shape the recommendation:

- **A dialogue tree is just a node graph: `{ prompt, choices → nextNodeId,
  optional condition/route }`.** Every tool above is a different *authoring skin*
  over that same graph. So the right architecture is to **make the node graph the
  contract** and treat the authoring format as swappable.
- **Ink/Yarn are wonderful but carry a runtime/format tax.** The only iOS Ink
  runtimes shell out to **JavaScriptCore** ([InkSwift](https://github.com/maartene/InkSwift),
  [ink-iOS](https://github.com/russellquinn/ink-iOS)) — a JS bridge, a non-Swift
  authoring file, and content that lives *outside* the type-checker. That fights
  the user's explicit goal: trees **annotated and easy to follow inside the
  codebase**. Great for a *huge* narrative; overkill for "a dozen ~6-node
  reflection trees."
- **Yarn Spinner's reachability analysis is the feature to copy, not the tool.**
  "Generate a control-flow graph and find content that cannot be reached" is a
  one-afternoon unit test against our own node graph — and it's what keeps nuanced
  trees maintainable.
- **Swift `@resultBuilder` gives the authoring ergonomics natively.** Result
  builders exist to "gather values in a DSL and stitch them into a tree-like
  structure" ([Apple — Write a DSL with result builders, WWDC21](https://developer.apple.com/videos/play/wwdc2021/10253/);
  [The.Swift.Dev — Result builders](https://theswiftdev.com/result-builders-in-swift/)),
  and have been used for state machines ([Side Effect — A DSL for state machines](https://sideeffect.io/posts/2021-02-13-statemachinedsl/),
  [Tinder/StateMachine](https://github.com/Tinder/StateMachine)). A dialogue tree
  is a labelled state machine — a perfect fit.

### The science is unchanged (content, not mechanism)

The *words* in the trees keep drawing on 0017's evidence base — this doc changes
*who writes them* (a human, ahead of time), not *what good reflection is*:

- **Rule-based therapy chatbots already prove scripted trees work.** Woebot and
  Wysa run CBT as a **state machine** — each node a line + 2–4 tappable choices —
  with clinical content entirely in the script; free text only routes a topic into
  a branch. Woebot's RCT cut depressive symptoms in two weeks
  ([Fitzpatrick et al. 2017, JMIR](https://doi.org/10.2196/mental.7785);
  [Inkster et al. 2018, JMIR Formative](https://doi.org/10.2196/formative.9703)).
  A scripted-MI chatbot elicited change talk with pure button presses
  ([Kramer et al. 2023, JMIR Human Factors](https://doi.org/10.2196/43599)).
- **Habituation is the real enemy of scripts**, and the reason "randomize a
  little" matters: a reflective prompt loses its "felt heard" value on the
  *second identical* encounter; engagement decays hardest in the first 3–7 days
  ([Baumel et al. 2019, JMIR](https://doi.org/10.2196/14567)). Mitigations baked
  into the design: **variation pools** (3–5 phrasings/node), **lens rotation**
  (don't re-use the same introspection angle), recalling the user's own words, and
  **honest framing** ("a guided reflection," not "an AI that gets you") to avoid
  the ELIZA bond-then-rupture ([Weizenbaum 1966](https://doi.org/10.1145/365153.365168)).
- **Autonomy beats blocking.** Self-Determination Theory says *offering* options
  beats *controlling* ones; threatening a freedom triggers reactance
  ([Ryan & Deci 2000](https://doi.org/10.1037/0003-066X.55.1.68)). Keep the menu of
  agency (open / breather / put it down / type your own) on every node — leaving is
  celebrated, never trapped.

## Key Findings

1. **This is a refactor, because the UI is already engine-agnostic.** `DirectorTurn`
   is a `{message, suggestedReplies, canDeepen}` shape; a tree node maps onto it
   exactly (`message` = node prompt, `suggestedReplies` = node choices,
   `canDeepen` = "node has a deepen branch"). Swap the engine, keep the view.
2. **The node graph — not the authoring format — is the real decision.** Make
   `DialogueNode` the runtime contract and the Swift DSL just one way to build it.
   That keeps the door open to 0003's JSON `JourneyPack` (shareable trees) and even
   an Ink/Yarn import later, with **zero** runtime change.
3. **"Per-app" wants a stable app key, which we already have.** Trees scope by
   `(appKey?, canonicalKey?, lens)`; the director resolves the most specific
   matching tree. Instagram/YouTube get bespoke trees; everything else falls back
   to the generic per-reason tree. No app left without *a* tree.
4. **"Look at your last selection" is a tiny, testable heuristic.** Read the last
   1–2 `Attempt`s; bias selection toward (a) the same reason getting *deeper* if
   it repeats, (b) a *different lens* than last time, (c) app-specific over
   generic. Pure data + a seeded shuffle — no model required.
5. **Removing chips is mostly deletion.** The AI `suggestedReplies` go to zero;
   what remains is the node's own 2–3 `Choice`s + the always-on agency menu. The
   root reason chips stay (ranked by frecency, 0019 — not AI).
6. **Free text must always route, never dead-end.** Per-node keyword routing →
   best next node, with a guaranteed generic deepen fallback. This is also the
   exact seam a future paid AI fills (route a free answer to the best of *our*
   nodes).
7. **Maintainability is a first-class requirement, not a nicety.** Nuanced trees
   rot without tooling. A **Mermaid exporter** (see your tree) + a **reachability
   validator** (every choice/route hits a real node; no orphans) are cheap and
   make the trees safe to grow.
8. **The logging is the point — ship it even though analysis is later.** The
   long-term value ("why you reach, trended over time," "an AI reads your logs")
   depends entirely on capturing the *path*, the *free-text*, and the *feeling*
   now. The analysis UI can come later; the data can't be back-filled.

## Options And Tradeoffs

### A. How to represent the dialogue trees

```mermaid
flowchart TD
    Q{"How do we author nuanced,<br/>per-app dialogue trees?"}
    Q --> DSL["Swift @resultBuilder DSL<br/>→ DialogueNode graph"]
    Q --> Struct["Hardcoded nested Swift structs"]
    Q --> JSON["Data-driven JSON packs (0003)"]
    Q --> Ink["Ink / Yarn external format + runtime"]
    DSL --> DSL1["+ reads like a tree, type-safe, in-codebase<br/>+ Mermaid export + reachability test<br/>+ same graph JSON/Ink could target<br/>- one-time builder to write"]
    Struct --> Struct1["+ simplest, no machinery<br/>- verbose, hard to SEE the shape<br/>- easy to typo a nextNodeId"]
    JSON --> JSON1["+ shareable, no rebuild (0003 marketplace)<br/>- no compile safety, lives outside code<br/>- fights 'easy to follow in codebase'"]
    Ink --> Ink1["+ richest authoring, visual editors<br/>- JavaScriptCore runtime tax<br/>- non-Swift file, content outside type-checker"]
    DSL -. recommend .-> R[Recommended]
    style R fill:#d6f5d6,stroke:#2e7d32
    style Ink fill:#fde2e2,stroke:#c62828
```

| Option | In-codebase & annotatable | Type-safe | "See the tree" | Shareable | Effort | Verdict |
|---|---|---|---|---|---|---|
| **Swift DSL → node graph** | ✅✅ | ✅ | ✅ (Mermaid) | ✅ later (same graph → JSON) | med | **recommend** |
| Hardcoded structs | ✅ | ✅ | ❌ | ❌ | low | fallback if DSL slips |
| JSON `JourneyPack` (0003) | ❌ (outside code) | ❌ | ✅ (tooling) | ✅✅ | med | **v2 serialization, not v1** |
| Ink / Yarn + runtime | ❌ | ❌ | ✅✅ (editors) | ✅ | high | overkill; JS tax |

**The node graph is the contract either way** — DSL for v1, JSON pack as a v2
*serialization of the same graph* (0003), so this isn't a one-way door.

### B. How the next tree is selected

| Option | "Uses last selection" | Freshness | Future-AI seam | Verdict |
|---|---|---|---|---|
| **`DialogueDirector` heuristic (history + lens rotation + seeded shuffle)** | ✅ | ✅ variation pools + lens rotation | ✅ swap ranker for LLM | **recommend** |
| Always the per-reason tree (no app, no history) | ❌ | ❌ stale fast | — | too thin |
| Pure random tree | ❌ | ✅ but incoherent | — | ignores the ask |

### C. What happens to the chips

| Option | Matches the ask | Verdict |
|---|---|---|
| **Only the node's 2–3 `Choice`s + agency menu + "type your own"** | ✅ ("remove all but the tree's built-in, simple ones") | **recommend** |
| Keep AI `suggestedReplies` | ❌ (that's the AI we're removing) | delete |
| No chips, free-text only | ❌ (loses the quick path through) | too sparse |

### D. The free-text router (and the "little AI later")

| Option | Always routes | On-device today | Paid-AI seam | Verdict |
|---|---|---|---|---|
| **Per-node keyword matchers → next node, default deepen branch** | ✅ | ✅ no model | ✅ replace matcher with LLM *ranker over our nodes* | **recommend** |
| Global `CanonicalTagger` only (re-pick a reason tree) | partial | ✅ | ✅ | reuse for the *root* turn |
| LLM picks the next node now | ✅ | ❌ (the AI we're removing) | — | **deferred to paid rung** |

### E. What to do with `CanonicalTagger`'s `NLEmbedding` tier

| Option | "No AI" honesty | Routing quality | Verdict |
|---|---|---|---|
| **Drop embeddings; keep exact + keyword; per-node routing does the work** | ✅ clean | ✅ (node routers are scoped & better) | **recommend** |
| Keep embeddings (it's NL, not Apple Intelligence) | ⚠️ muddy story | marginal | not worth the ambiguity |

## Recommendation

**Delete the Foundation Models rung and the `aiGuided` toggle. Replace the
`ScriptedEngine` + `IntrospectionFlows` floor with a single `DialogueTreeEngine`
that walks a `DialogueNode` value graph, authored in a Swift `@resultBuilder` DSL,
organized into per-app / per-reason / per-lens trees under `Chat/Dialogue/`,
selected by a `DialogueDirector` from your last one or two `Attempt`s with lens
rotation and a seeded shuffle. Collapse chips to the current node's 2–3 simple
`Choice`s plus the always-on menu of agency and a persistent "type your own"
field; route free text on per-node keyword matchers with a guaranteed deepen
fallback. Ship a Mermaid exporter and a reachability validator so the trees stay
legible as they grow. Stamp every message with `treeId:nodeId` and record the
compact path + chosen feeling on the terminal `Attempt` so a later analysis layer
can mirror patterns over time. Keep `SafetyNet`, keep frecency root-ranking
(0019), and leave two clean seams — `DialogueDirector.selectTree` and
`DialogueNode.route(freeText:)` — where a future *paid, cloud* AI can **rank and
route among our pre-authored trees, never generate the words.**"

### Target architecture

```mermaid
flowchart TD
    RV["ReflectionChatView<br/>(unchanged surface)"] -->|"first turn"| Root["root reason chips<br/>(ReasonSuggester frecency — not AI)"]
    Root -->|"reason chosen / typed"| DD["DialogueDirector.selectTree(app, history)"]
    DD -->|"most specific match<br/>app ∧ reason ∧ lens-rotation ∧ shuffle"| Tree["DialogueTree (DialogueNode graph)"]
    Tree --> Eng["DialogueTreeEngine : ChatEngine"]
    Eng -->|"node → DirectorTurn<br/>{prompt variation, choices, canDeepen}"| RV
    RV -->|"tap a Choice"| Eng
    RV -->|"type your own"| Route["DialogueNode.route(freeText:)<br/>keyword matchers → next node"]
    Route -->|"no match"| Deepen["generic deepen branch"]
    Route --> Eng
    RV -->|"Open / breather / put it down"| Out["Attempt(+treeId,+nodePath,+feeling)<br/>+ deep-link"]
    SafetyNet["SafetyNet (kept)"] -.->|"distress → crisis hand-off"| RV
    DD -. "future paid rung: LLM RANKS candidates" .-> AI(("paid AI<br/>selector only"))
    Route -. "future paid rung: LLM ROUTES free text" .-> AI
    style Eng fill:#d6f5d6,stroke:#2e7d32
    style AI fill:#ede7f6,stroke:#5e35b1,stroke-dasharray:5 5
```

### A per-app tree, drawn (Instagram · "bored" · social-comparison lens)

```mermaid
stateDiagram-v2
    [*] --> root: reason = bored, app = Instagram
    root --> ofWhat: "Of something"
    root --> restless: "Just restless"
    root --> route1: (typed answer)
    ofWhat --> compare: mentions people / posts / FOMO
    ofWhat --> seek: mentions a thing to find
    compare --> mirror: "Will the feed make that better, or louder?"
    restless --> surf: "Ride 60s of the restlessness?"
    seek --> oneThing: "Hold the one thing in mind?"
    route1 --> compare: router matches "everyone / posts / missing out"
    route1 --> deepen: no match → generic deepen
    mirror --> [*]: Open / breather / put it down
    surf --> [*]
    oneThing --> [*]
    deepen --> [*]
    note right of route1
      Every node also carries the menu of
      agency (Open / breather / put it down)
      and a persistent "type your own".
    end note
```

### Selection from your last one or two choices

```mermaid
flowchart TD
    Start["intercept → reason chosen"] --> H{"recent Attempts<br/>(last 1–2)"}
    H -->|"same reason repeated"| Deeper["pick a DEEPER tree for that reason<br/>(escalate the lens)"]
    H -->|"different reason"| Fresh["pick app∧reason tree"]
    H -->|"same tree used very recently"| Rotate["rotate to a different LENS<br/>(body / values / time-sink / comparison)"]
    Deeper --> Shuffle["seeded shuffle among ties<br/>+ pick a variation phrasing"]
    Fresh --> Shuffle
    Rotate --> Shuffle
    Shuffle --> Out["entry DialogueTree"]
    style Out fill:#d6f5d6,stroke:#2e7d32
```

### Analysis substrate (what we log now for the mirror later)

```mermaid
erDiagram
    TARGET ||--o{ ATTEMPT : "reached for"
    ATTEMPT ||--o{ CHATMESSAGE : "transcript"
    ATTEMPT {
        uuid id
        string reasonLabel
        string canonicalKey
        string outcome "opened | attempted"
        date   startedAt
        double secondsToDecide
        string treeId      "NEW: which dialogue tree"
        string nodePath    "NEW: compact node-id breadcrumb"
        string feeling     "NEW: chosen emoji/affect, optional"
    }
    CHATMESSAGE {
        uuid id
        uuid targetId
        string role "user | assistant"
        string text
        string actionKey "REUSED: treeId:nodeId stamp"
        date createdAt
    }
    ATTEMPT ||--o{ INSIGHT : "feeds (future)"
    INSIGHT {
        string period "week | month | year"
        string pattern "e.g. 'boredom → Instagram, evenings'"
        date   computedAt
    }
```

## Example Code

> Illustrative, not compile-checked. iOS 17+ (no `iOS 26` guard needed once FM is
> gone). Mirrors the repo's existing `ChatEngine` / detached-context idioms.

**1 — The runtime contract: a plain `DialogueNode` value graph.**

```swift
// Chat/Dialogue/DialogueNode.swift

/// One node in a dialogue tree. A node is a prompt the assistant says, a few
/// simple choices the user can tap, and a router for off-the-cuff free text.
/// This value type is THE runtime contract — the Swift DSL, a future JSON
/// JourneyPack (0003), or an imported Ink/Yarn script all produce this shape.
struct DialogueNode: Identifiable, Hashable {
    let id: String
    /// Variation pool — 1..n phrasings; the engine picks one (seeded) to fight
    /// habituation. The FIRST is the canonical wording for diffs/diagrams.
    let prompts: [String]
    /// The ONLY chips shown for this node (besides the agency menu). Keep simple.
    let choices: [Choice]
    /// Free-text routing: ordered keyword matchers → next node id.
    let routes: [Route]
    /// Where an unmatched free answer (or "go deeper") goes. nil = node is a leaf.
    let deepen: String?

    struct Choice: Hashable {
        let label: String      // short, tappable, e.g. "Just restless"
        let next: String?      // next node id; nil = leaf (→ agency menu)
    }
    struct Route: Hashable {
        let keywords: [String] // any-match, lowercased substring
        let next: String       // next node id
    }
    var isLeaf: Bool { deepen == nil && choices.isEmpty }
}

/// A tree = an entry node + its nodes, scoped so the director can match it.
struct DialogueTree: Identifiable, Hashable {
    let id: String
    let appKey: String?        // e.g. "instagram"; nil = applies to any app
    let canonicalKey: String?  // e.g. "bored"; nil = applies to any reason
    let lens: Lens             // the introspection angle (for rotation)
    let entry: String          // entry node id
    let nodes: [String: DialogueNode]

    enum Lens: String, CaseIterable {       // "introspect in different ways"
        case comparison, body, values, timeSink, autopilot, connection, generic
    }
    func node(_ id: String) -> DialogueNode? { nodes[id] }
}
```

**2 — The authoring DSL: trees that read like trees.**

```swift
// Chat/Dialogue/DialogueBuilder.swift  (the @resultBuilder + helpers)
// Chat/Dialogue/Trees/Instagram.swift  (one authored tree, fully annotated)

let instagramBored = Tree(id: "ig.bored.comparison",
                          app: "instagram", reason: "bored", lens: .comparison) {

    // ── Entry ───────────────────────────────────────────────────────────────
    Node("root") {
        Say("Bored — fair.", "Bored, huh.", "Okay, bored.")        // variation pool
        Say("Bored *of* something on there, or just restless?")    // (joined as the prompt)
        Choice("Of something", goTo: "ofWhat")
        Choice("Just restless", goTo: "restless")
        // off-cuff answers route here:
        Route(["everyone", "posts", "missing out", "fomo", "their"], goTo: "compare")
        Deepen("ofWhat")                                           // unmatched free text → here
    }

    // ── The social-comparison beat (Instagram-specific) ──────────────────────
    Node("compare") {                                             // CBT reframe (0017)
        Say("Comparison is the feed's whole engine — it's built to make 'enough' feel far away.")
        Say("Will scrolling make that lighter, or just louder?")
        Choice("Louder, probably", goTo: nil)                     // leaf → agency menu
        Choice("Worth a look anyway", goTo: nil)
    }

    Node("ofWhat") {
        Say("What were you hoping a scroll would hand you — a spark, a rest, a distraction?")
        // pure free-text node: no choices, router + deepen carry it
        Route(["spark", "fun", "laugh"], goTo: "compare")
        Deepen("compare")
    }

    Node("restless") {                                           // urge-surfing / RAIN (0017)
        Say("Restlessness peaks and passes like a wave. Ride 60 seconds of it?")
        Choice("Okay", goTo: nil)                                 // → inline breather via agency menu
        Choice("Not now", goTo: nil)
    }
}
```

**3 — The engine: walk the graph, emit the existing `DirectorTurn`.**

```swift
// Chat/DialogueTreeEngine.swift

/// The only introspection engine after AI removal. Walks a DialogueNode graph and
/// produces the same DirectorTurn the UI already renders (no view changes). The
/// `step`-based ChatEngine signature is kept; we track the current node id in the
/// engine instance (held for the session by ReflectionChatView).
@MainActor
final class DialogueTreeEngine: ChatEngine {
    private let tree: DialogueTree
    private var current: String
    private let seed: UInt64                       // per-session, stable variation pick

    init(tree: DialogueTree, seed: UInt64) {
        self.tree = tree; self.current = tree.entry; self.seed = seed
    }

    func turn(userText: String?, canonicalKey: String, step: Int,
              target: Target, history: [String]) async -> DirectorTurn? {
        // Advance from the user's last input (chip already set `current` via choose()).
        if let text = userText, !text.isEmpty {
            current = route(text, from: current) ?? tree.node(current)?.deepen ?? current
        }
        guard let node = tree.node(current) else { return nil }

        let message = phrasing(node, step: step)                 // seeded pick from the pool
        let replies = node.choices.map(\.label)                  // the ONLY chips (besides agency)
        return DirectorTurn(message: message,
                            suggestedReplies: replies,
                            canDeepen: node.deepen != nil)
    }

    /// Called by the view when a Choice chip is tapped, so `current` follows it.
    /// A nil `next` (leaf choice) leaves `current` put → the agency menu carries it.
    func choose(_ label: String) {
        if let next = tree.node(current)?.choices.first(where: { $0.label == label })?.next {
            current = next   // unwraps String? once; leaf (nil) is a no-op
        }
    }

    private func route(_ text: String, from id: String) -> String? {
        let lower = text.lowercased()
        return tree.node(id)?.routes.first { $0.keywords.contains { lower.contains($0) } }?.next
        // ← THIS is the seam a future paid AI fills: rank our nodes for `text`.
    }

    private func phrasing(_ node: DialogueNode, step: Int) -> String {
        node.prompts.isEmpty ? "" :
            node.prompts[Int((seed &+ UInt64(step)) % UInt64(node.prompts.count))]
    }
}
```

**4 — The director: pick the entry tree from recent history.**

```swift
// Chat/DialogueDirector.swift

enum DialogueDirector {
    /// Choose the most specific, freshest tree for this reason on this app.
    static func selectTree(appKey: String?, canonicalKey: String,
                           recent: [Attempt], seed: UInt64) -> DialogueTree {
        let lastTreeIds = recent.prefix(2).compactMap(\.treeId)
        let candidates = DialogueCatalog.all.filter {
            ($0.canonicalKey == canonicalKey || $0.canonicalKey == nil)
        }
        func score(_ t: DialogueTree) -> Int {
            var s = 0
            if t.appKey == appKey { s += 4 }                 // app-specific wins
            if t.canonicalKey == canonicalKey { s += 2 }      // reason-specific
            if !lastTreeIds.contains(t.id) { s += 2 }         // not just used
            if recentLens(recent) != t.lens { s += 1 }        // rotate the lens
            return s
        }
        let ranked = candidates.sorted { score($0) > score($1) }
        let topScore = ranked.first.map(score) ?? 0
        let ties = ranked.filter { score($0) == topScore }
        return ties[Int(seed % UInt64(max(ties.count, 1)))]   // seeded shuffle among ties
        // ← THIS is the seam a future paid AI fills: rank candidates, don't generate.
    }
}
```

**5 — The reachability validator (Yarn-style) + Mermaid export.**

```swift
// Tests/DialogueTreeTests.swift — runs in CI; keeps nuanced trees honest.
func test_everyEdgePointsToARealNode_andNoOrphans() {
    for tree in DialogueCatalog.all {
        let ids = Set(tree.nodes.keys)
        for node in tree.nodes.values {
            for c in node.choices where c.next != nil { XCTAssert(ids.contains(c.next!), "\(tree.id)/\(node.id) → missing \(c.next!)") }
            for r in node.routes { XCTAssert(ids.contains(r.next), "\(tree.id)/\(node.id) route → missing \(r.next)") }
            if let d = node.deepen { XCTAssert(ids.contains(d), "\(tree.id)/\(node.id) deepen → missing \(d)") }
        }
        let reachable = DialogueTree.reachable(from: tree.entry, in: tree)   // BFS
        XCTAssertEqual(reachable, ids, "\(tree.id) has unreachable nodes: \(ids.subtracting(reachable))")
    }
}

// Chat/Dialogue/DialogueMermaid.swift — `print(tree.mermaid())` in a debug menu
// emits a stateDiagram you paste anywhere to SEE the tree (like the diagrams above).
```

**6 — Logging the path (the analysis substrate).**

```swift
// Model/Attempt.swift  (+ three fields; all optional, additive migration)
var treeId: String?      // which dialogue tree ran
var nodePath: String?    // compact breadcrumb, e.g. "root>ofWhat>compare"
var feeling: String?     // chosen emoji/affect at close, optional

// Chat/ChatMessage.swift — actionKey already exists; stamp it on every turn:
message.actionKey = "\(tree.id):\(node.id)"   // makes the transcript replayable per-node
```

## Risks And Open Questions

- **Scripted staleness / habituation (top risk).** Fixed trees get old fast
  ([Baumel 2019](https://doi.org/10.2196/14567)). **Mitigation:** variation pools
  (3–5 phrasings/node), **lens rotation** in the director, recalling the user's own
  words via free-text echo, and honest framing ("a guided reflection"). The trees
  must be *authored well*, repeatedly — budget ongoing writing, not a one-shot.
- **Authoring burden scales with apps × reasons × lenses.** A full matrix is large.
  **Mitigation:** **generic per-reason trees are the floor** (every reason has
  one); per-app trees are *additive enrichment* for the top apps (Instagram,
  YouTube, TikTok first). The director always resolves *something*.
- **Free-text routing is brittle vs. an LLM.** Keyword matchers miss paraphrases.
  **Mitigation:** a guaranteed generic deepen fallback means it never dead-ends,
  only sometimes generic; the per-node scope makes matchers far better than a
  global tagger; and this is the *exact* seam the paid AI improves later.
- **"Removing all chips" could feel sparse.** Two choices + agency menu might read
  as thin after the AI's suggested replies. **Mitigation:** keep "type your own"
  visually prominent and persistent; the value is *fewer, better* choices, not a
  bare screen. Validate in-sim.
- **Regression risk in `ReflectionChatView`.** It currently assumes an engine that
  may stream / fall back. **Mitigation:** the tree engine is synchronous and
  instant; remove the typing-delay-for-AI affordances but keep a tiny cadence delay
  so turns don't snap. Re-verify the dock, keyboard, and "Open is always present".
- **Losing the `aiGuided` toggle / FM is user-visible for the few who had it.**
  **Mitigation:** it was gated to a sliver of devices and build-verified only (per
  0020, never ran on real Apple Intelligence in-sim) — net experience *improves*
  for the majority. Note it in release notes; the paid rung returns it later.
- **Mood/feeling capture is new.** Where does it go in the flow without adding
  friction? **Open question:** a single optional emoji tap at close (reusing
  [`CheckInModels`](../../AttentionMirror/CheckIns/CheckInModels.swift)) vs. a tree
  node. Lean: optional, at the terminal turn, skippable.
- **Open — keep `ScriptedEngine`/`IntrospectionFlows` as a thin generic tree, or
  delete outright?** Lean delete: migrate their content into generic per-reason
  `Trees/GenericReasons.swift` so there's one engine, one representation.
- **Open — does the DSL earn its keep vs. hardcoded structs for v1?** If the
  builder slips, ship hardcoded `DialogueNode` literals first (same graph) and add
  the DSL sugar second — the runtime doesn't care.
- **Open — when the paid AI returns, cloud or on-device-next-gen?** Out of scope
  here; the two seams (`selectTree`, `route`) are model-agnostic and content stays
  on-device regardless.

## Implementation Checklist

**Remove the AI**
- [ ] Delete [`FoundationModelEngine.swift`](../../AttentionMirror/Chat/FoundationModelEngine.swift)
      and any `FoundationModels` references / `iOS 26` guards tied to it.
- [ ] Remove `IntrospectionSettings.aiGuided` from
      [`ChatEngine.swift`](../../AttentionMirror/Chat/ChatEngine.swift) and the
      "AI-guided reflection" toggle from
      [`SettingsView.swift`](../../AttentionMirror/Settings/SettingsView.swift).
- [ ] Drop the `NLEmbedding` tier (and `import NaturalLanguage`) from
      [`CanonicalTagger.swift`](../../AttentionMirror/Core/CanonicalTagger.swift);
      keep exact + keyword matching for stamping `Attempt.canonicalKey`.
- [ ] Collapse [`ChatDirector.engine(isDemo:)`](../../AttentionMirror/Chat/ChatDirector.swift)
      to return a `DialogueTreeEngine` (via `DialogueDirector`); keep the opening
      headline / question / `todayStats` helpers.

**The dialogue-tree core**
- [ ] Add `DialogueNode` / `DialogueTree` value types (the runtime contract).
- [ ] Add the `@resultBuilder` DSL (`Node`/`Say`/`Choice`/`Route`/`Deepen`) and
      `DialogueCatalog` registry.
- [ ] Implement `DialogueTreeEngine: ChatEngine` (walk graph → `DirectorTurn`,
      seeded variation pick, `choose(_:)` for chip taps, `route(_:)` for free text).
- [ ] Implement `DialogueDirector.selectTree(appKey:canonicalKey:recent:seed:)`
      (history-aware scoring + lens rotation + seeded shuffle).
- [ ] Derive a stable `appKey` from
      [`Target`](../../AttentionMirror/Model/Target.swift) /
      [`SchemeRegistry`](../../AttentionMirror/Core/SchemeRegistry.swift).

**The trees (content)**
- [ ] `Trees/GenericReasons.swift` — a branching tree per canonical reason (migrate
      + deepen [`IntrospectionFlows`](../../AttentionMirror/Chat/IntrospectionFlows.swift)
      content into real branches), grounded in 0017 (CBT / MI / RAIN / WOOP).
- [ ] `Trees/Instagram.swift`, `Trees/YouTube.swift` — bespoke per-app trees
      (comparison / "just posted?" for IG; rabbit-hole / "one video?" for YT), with
      multiple lenses each.
- [ ] Variation pools (3–5 phrasings) on the high-traffic nodes.

**Chips & free text**
- [ ] In [`ReflectionChatView.swift`](../../AttentionMirror/Chat/ReflectionChatView.swift):
      render chips **only** from the node's `Choice`s; remove AI `suggestedReplies`
      handling; keep the agency menu (Open / breather / put it down) every turn.
- [ ] Make **"type your own"** persistent and prominent; wire it to
      `DialogueTreeEngine.route(_:)`.
- [ ] Keep [`ReasonSuggester`](../../AttentionMirror/Chat/ReasonSuggester.swift)
      frecency ranking for the **root** reason chips (0019).
- [ ] Keep [`SafetyNet`](../../AttentionMirror/Chat/SafetyNet.swift) ahead of the
      engine.

**Tooling & logging**
- [ ] `DialogueMermaid.swift` export + a debug-menu "print tree" action.
- [ ] Reachability + dangling-edge unit test in CI.
- [ ] Add `treeId` / `nodePath` / `feeling` to
      [`Attempt`](../../AttentionMirror/Model/Attempt.swift) (additive SwiftData
      migration); stamp `ChatMessage.actionKey = "treeId:nodeId"` per turn.
- [ ] Optional skippable feeling tap at close (reuse
      [`CheckInModels`](../../AttentionMirror/CheckIns/CheckInModels.swift)).

**Seams for the future paid AI (leave clean, don't build)**
- [ ] `DialogueDirector.selectTree` and `DialogueTreeEngine.route` documented as the
      *only* injection points; both **rank/route among authored trees**, never
      generate.

## Validation Checklist

- [ ] **No `FoundationModels` symbols remain** anywhere (`grep -r FoundationModels`,
      `LanguageModelSession`, `@Generable`, `SystemLanguageModel`, `aiGuided` → 0).
- [ ] On **any device** (no Apple Intelligence required), choosing a reason starts a
      **branching** conversation that differs by app: Instagram and YouTube ask
      visibly different things for the same reason.
- [ ] **Repeating the same reason** soon after gives a **different tree / lens /
      phrasing** (history-aware selection + variation pools observably work).
- [ ] **Chips are only the node's choices** (2–3, simple) plus the agency menu; no
      model-authored replies appear.
- [ ] **Typing a free answer always advances** — a matched keyword routes to the
      intended node; an unmatched answer lands on the generic deepen branch (never a
      dead end).
- [ ] **Open is present on every turn** and instant; **Put it down** logs
      `attempted` and is affirmed; the breather runs inline (0020 behavior intact).
- [ ] A typed **distress phrase** still triggers the `SafetyNet` crisis hand-off
      ahead of the engine.
- [ ] The **reachability test passes** for every tree (no dangling edges, no
      orphans); `tree.mermaid()` renders the shape you authored.
- [ ] A completed session **persists** `treeId`, `nodePath`, and (if given) a
      `feeling`; `ChatMessage.actionKey` carries `treeId:nodeId`; the mirror
      aggregates unchanged.
- [ ] Build is clean on the **iOS 26 simulator** and the glass UI verifies per the
      project's iOS-26 sim note (no software-keyboard automation).

## References

- **Dialogue-tree / branching-narrative tools:**
  [Ink (inkle)](https://github.com/inkle/ink) ·
  [Ink language docs](https://www.inklestudios.com/ink/) ·
  [InkSwift (JavaScriptCore wrapper)](https://github.com/maartene/InkSwift) ·
  [ink-iOS](https://github.com/russellquinn/ink-iOS) ·
  [Yarn Spinner](https://yarnspinner.dev/) ·
  [Yarn Spinner — control-flow graph / unreachable-content analysis](https://www.gamedeveloper.com/programming/deep-dive-yarn-spinner) ·
  [Twine / Twee (passages-as-nodes)](https://twinery.org/)
- **Swift authoring (the recommended path):**
  [Apple — Write a DSL with result builders (WWDC21)](https://developer.apple.com/videos/play/wwdc2021/10253/) ·
  [The.Swift.Dev — Result builders](https://theswiftdev.com/result-builders-in-swift/) ·
  [Side Effect — A DSL for state machines in Swift](https://sideeffect.io/posts/2021-02-13-statemachinedsl/) ·
  [Tinder/StateMachine (Swift FSM DSL)](https://github.com/Tinder/StateMachine)
- **The science (content of the trees):**
  [Fitzpatrick et al. 2017 — Woebot RCT (JMIR)](https://doi.org/10.2196/mental.7785) ·
  [Inkster et al. 2018 — Wysa (JMIR Formative)](https://doi.org/10.2196/formative.9703) ·
  [Kramer et al. 2023 — scripted-MI chatbot (JMIR Human Factors)](https://doi.org/10.2196/43599) ·
  [Baumel et al. 2019 — objective engagement / habituation (JMIR)](https://doi.org/10.2196/14567) ·
  [Weizenbaum 1966 — ELIZA (CACM)](https://doi.org/10.1145/365153.365168) ·
  [Ryan & Deci 2000 — Self-Determination Theory](https://doi.org/10.1037/0003-066X.55.1.68)
- **Internal:**
  [0020 — AI-Guided Introspection & Scripted Flows (this inverts)](0020_%5B_%5D_AI_GUIDED_INTROSPECTION_AND_SCRIPTED_FLOWS.md) ·
  [0018 — Conversational Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md) ·
  [0017 — The Science of Reflection & Habit Change](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md) ·
  [0003 — Custom Question Paths & Journey Marketplace (JSON packs target the same graph)](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md) ·
  [0019 — Per-App Reason Ranking (frecency, kept)](0019_%5B_%5D_PER_APP_REASON_RANKING_AND_INLINE_STATS.md) ·
  [0006 — Monetization (the paid AI selector is a Pro depth)](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md)
