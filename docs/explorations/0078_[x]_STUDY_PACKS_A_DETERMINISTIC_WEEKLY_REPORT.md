# Study Packs: A Deterministic Weekly Report

> **REVERTED (2026-08-28).** Built in waves 1–4 (PRs #116–#121), then the
> whole v2 study program was reverted to `120a808f` by 0085. The code
> exists only in git history; this document is preserved as the planning
> record.

> **Implemented (2026-08-26).** Built by the v2 program's agent waves
> (PRs #116–#120), sequenced by 0083 — whose Program Status section
> lists the small set of items still open for humans.
>
> **Status (2026-08-25, after 0079–0082).** This doc was written first and
> is amended by later decisions — read it for the architecture (packs,
> taxonomy, metrics, detectors, lint, diff invariant), which stands, but
> take these deltas from the later docs:
>
> - **Entry survey**: three free-text baseline questions per pack, not the
>   intent/state/cost option taps specced here (0081 finding 4; designed in
>   0082's screens 1f/1g).
> - **Report skeleton**: gains `sort_summary`, `quotes`, `share_card`,
>   `full_record`; closing-question cap is **3**, anomaly observations up
>   to 4 (0081 finding 1).
> - **Turn-backs**: no longer schema-stub-only — the design uses them in
>   five places and a scoped re-add is recommended pending decision **D2**
>   (0081 finding 3, 0083 gate table).
> - **The "second spine" question is resolved**: the card deck is replaced
>   by the scrolling report (0080), and the app itself is study-only —
>   no logging outside a study (0082).
> - **Catalog**: overlays grow toward the 42-app picker promise (0082
>   finding 6); packs ship as JSON per this doc's own recommendation.
>
> Sequencing and agent delegation for all of this: **0083**.

## Problem Statement

A spec has arrived proposing a **study pack system**: per-family YAML packs
(social_feed, video, dating, llm, messaging, email, games), per-app overlays
(noun swaps, a picker subtitle, ≤3 question swaps), a frozen reason taxonomy,
pure-predicate anomaly detectors, and a report renderer that **never invents
structure** — every shipped sentence is a frozen template filled with week
data or verbatim user text. The pipeline is:

```
family pack → app overlay → week instance → renderer
```

Two Instagram weeks must differ only in slot values. The model's role shrinks
to three verbs: assign each reason an existing taxonomy id, pick ≤2 unmodified
quotes per cluster, fill slots in existing templates. Confidence below
threshold → `unclassified`, which counts toward totals and never appears in a
sentence.

The spec says "match the repo." This exploration does the matching: what the
spec assumes that the repo has deliberately deleted, what the repo already has
that the spec re-invents, where the code should live, and in what order to
build it.

## Executive Summary

The spec is implementable, and most of its scaffolding — voice lint, numeral
discipline, verbatim-quote rules, a frozen intercept question, a weekly
single-sequence pipeline — already exists in this repo in some form. But it
collides with four deliberate decisions, and the collisions must be resolved
*before* implementation, not discovered during it:

1. **Turnbacks and visit lengths are dead data.** 0054 removed the `Open`
   model and time-on-site on principle ("whether a reach opened is not a
   metric"). `turnbacks_total`, `turnbacks_by_cluster`, the `turnback_cluster`
   detector, and `visit_len_bucket_by_cluster` cannot be computed from a
   `Reach`. Ship the schema slots (the renderer already hides empty sections)
   but accept they render nothing until 0054 is re-litigated — or cut them.
2. **The spec inverts the current review philosophy.** `review-prompt-v11.txt`
   exists to have the model *find the threads* in a week of freeform answers.
   The spec's voice lint bans exactly that ("do not ask a model to find an
   insight") and bans archetypes, which are a live card kind
   ([CardDeck.swift:13](ImpulseMirror/Review/CardDeck.swift)). This is a
   product fork, not a refactor: the study report is a **second spine**, not a
   drop-in replacement for the prose review. Build it beside the existing
   deck; deciding which one ships is Chris's call, later.
3. **One-app-per-study is a new mode.** The mirror tracks many apps; the
   digest is `apps: [AppWeek]`. A study is scoped to one `Target` for one
   week. That scoping is cheap (filter by target) but it is a product concept
   (`Study` = target + week index + pack id) that needs a home.
4. **The entry/closing surveys are UI the spec elsewhere forbids adding.**
   Resolve by scope: the data + renderer layer treats entry answers and
   `sort_outcomes` as *inputs* supplied by fixtures; the screens are a later
   PR. A week instance with no sort outcomes renders no doors — the
   hide-on-empty rule already covers it.

Recommended shape: packs and templates as **JSON resources at `Packs/`**
validated by a zod/JSON-Schema harness in the existing TypeScript toolchain
(cheap ubuntu CI, per 0070's macOS-cost rule), a **Swift renderer** in
`ImpulseMirror/Review/Study/` (the shipping surface is the app), fixtures
beside the existing ones in `ImpulseMirror/Review/Fixtures/`, and the
classifier as a constrained-output step inside the existing weekly desk call —
never a fourth copy of the wake sequence
([WeeklyReviewWake.swift](ImpulseMirror/Review/WeeklyReviewWake.swift)).

## Current State In The Repository

### What a week of data actually is

- [Reach.swift](ImpulseMirror/Model/Reach.swift) — one row per
  cooldown-bounded attempt: `at`, `surface`, `intercepted`, `reflection`
  (free text, the reason), `inputMethod` (`typed | spoken | buttons | mixed`).
  That is the whole record. **No opens, no outcomes, no durations** (0045,
  slimmed by 0054).
- Skips are derivable exactly as the spec wants: an intercepted reach with
  `reflection == nil` is a skip; `logged_total`, `skip_total`, `skip_rate`
  fall out of a fetch. `opens_by_day` / `opens_by_hour` come from `at`.
  (Naming note: the spec's "opens" are this repo's *reaches* — the metric
  names should say `reaches_*` here, per 0054's honest-names rule.)
- [SchemaHistory.swift](ImpulseMirror/Model/SchemaHistory.swift) — SchemaV3 is
  current; **any new persisted field needs a new `VersionedSchema` plus a
  migration stage**, and the 0065 sync-readiness rules apply (no `.unique`,
  everything optional/defaulted, no new per-device latches).

### The existing weekly review, which this spec half-replaces

- [WeeklyDigest.swift](ImpulseMirror/Review/WeeklyDigest.swift) — the
  send-to-model payload: aggregates only, pre-formatted comparisons, a
  rendered reach log, and `quotableAnswers` (0071 — guided-button sentences
  are excluded from verbatim quoting). Its `allNumerals` set is the
  mechanical half of the "no invented numbers" rule the spec's lint
  generalizes.
- [RealWeekDigest.swift](ImpulseMirror/Review/RealWeekDigest.swift) builds it;
  [ReviewLint.swift](ImpulseMirror/Review/ReviewLint.swift) already holds
  `bannedPhrases`, `shameVocabulary`, the em-dash rule, and stray-numeral
  detection — the spec's banned-token list (`addicted`, `toxic`, `should`)
  extends an existing structure rather than inventing one.
- [CardDeck.swift](ImpulseMirror/Review/CardDeck.swift) — five card kinds
  including `archetype` (eleven closed-enum labels). The spec bans archetypes
  outright.
- [Prompts/](ImpulseMirror/Review/Prompts) v1–v11 — v11's whole contract is
  "find the threads that run through the week's answers and name them." The
  spec's renderer forbids the model from having that job.
- [WeeklyReviewWake.swift](ImpulseMirror/Review/WeeklyReviewWake.swift) — the
  ONLY copy of provision → generate → receipt → arm, gated by `ProBeta`
  (0075). Any classify/generate step for studies must run inside this
  sequence.
- `ReviewStore`'s JSON files + the no-remnants policy (structural detection of
  dead eras, skip unreadable files) is the existing precedent for the spec's
  on-device `archive` section.

### The intercept and the question machinery

- The intercept already asks exactly the spec's one free-text line, unclassified
  at open time — that part of the spec describes the shipped product.
- [GuidedReflection.swift](ImpulseMirror/Reflection/GuidedReflection.swift)
  (0071) — a fixed script of button questions with `label`/`clause` pairs,
  deliberately "one script, a compile-time constant a test can walk," with an
  explicit note that per-app branching (0024) was built once and deleted. The
  spec's per-family entry banks are precisely a return of per-app scripts —
  this time as *data* (packs), which is the 0024 lesson applied rather than
  ignored, but the tension deserves naming.

### Families, categories, and the compare stub

- [SchemeRegistry.swift:40](ImpulseMirror/Core/SchemeRegistry.swift) — a
  16-value `Category` enum already classifies every known app. The spec's 7
  families map onto it directly (`social → social_feed`, `ai → llm`,
  `mail → email`, `video`, `messaging`, `dating`, `games` — identity), with
  the other nine categories falling to the spec's "unknown app: family
  defaults + noun swaps" rule.
- [ResearchPayload.swift](ImpulseMirror/Core/ResearchPayload.swift) — the
  parked corpus (wire schema 4, bucketed cells, k-anonymity, on-device
  category bucketing for dating/news). The spec's anonymous-compare payload
  (bucketed counts, no quotes, n ≥ 500) is a sibling of this design and
  should reuse its consent + gating machinery, not grow a parallel one.

### Toolchains available

- The app is Swift with **zero third-party dependencies** (no YAML parser).
- `lab/` and `server/` are TypeScript with vitest, zod, and a goldens
  convention — the natural home for schema validation and renderer goldens
  that must run on cheap hosted CI (0068/0070: macOS minutes are the
  expensive resource; a node job is not).

## External Research

- **Declarative study definitions** — Apple's
  [ResearchKit](https://github.com/ResearchKit/ResearchKit) models a study as
  a hierarchy of ordered task/step objects
  ([docs](https://researchkit.org/docs/index.html)); surveys are data-driven
  (`ORKOrderedTask`), which is the same instinct as packs: the study is a
  value, the engine is generic. ResearchKit's steps are code-constructed
  rather than schema-validated files — the packs-as-validated-JSON approach
  here is stricter, which suits a system whose invariant is "the renderer
  never invents structure."
- **Constrained classification** — recent practice converges on constrained
  decoding / structured output so an LLM cannot emit a label outside the
  taxonomy ([Towards AI on trie-based logit masking](https://pub.towardsai.net/constrained-decoding-forcing-llms-to-respect-your-taxonomy-3aaaf13329f9),
  [structured output in production](https://tianpan.co/blog/2025-11-10-structured-output-production-llms)).
  The load-bearing caveat: when the correct answer is not among the allowed
  values, a constrained model **picks the closest one instead of signaling
  uncertainty** ([grammar-constrained generation](https://tianpan.co/blog/2026-04-16-grammar-constrained-generation-output-reliability)).
  Consequence for this design: `unclassified` must be a *first-class enum
  member the model can choose*, not only a post-hoc confidence threshold —
  and single-model instability on sparse taxonomies argues for keeping the
  taxonomy small, which the spec's ~6 core + ≤4 family ids already do
  ([ensemble categorization findings](https://arxiv.org/html/2511.15714v1),
  [adaptable text classification](https://arxiv.org/pdf/2405.10523)).
- **Templated reports** — the "frozen skeleton, slot fill, hide-on-empty"
  pattern is the same discipline the repo already runs for card copy
  (`ReviewLint.verify` over per-slot text); no external templating engine is
  needed for `{slot}` substitution, and pulling one in (Stencil, mustache)
  would be the repo's first dependency for a job `String.replacingOccurrences`
  does.

## Key Findings

### 1. Two spec metrics and one detector are uncomputable by design

`turnbacks_total`, `turnbacks_by_cluster`, and `visit_len_bucket_by_cluster`
require knowing whether a reach proceeded into the app and how long the visit
lasted. The `Open` model and time-on-site were **deliberately removed**
(0054, Ananta: whether a reach "opened" is not a metric this product tracks),
and the export, corpus, digest vocabulary, and wrapped deck were all purged of
them. The `turnback_cluster` detector and the `turnbacks` report section can
never fire on real data.

Resolution options, in order of preference:

- **Keep the schema slots, cut the collectors.** `week_instance.schema.json`
  keeps optional `turnbacks` fields (the spec's own hide-on-empty rule means
  a nil value costs nothing), fixtures may populate them for renderer tests,
  and no live code computes them. If 0054 is ever revisited, the renderer is
  already able to say the sentence.
- **Cut them from the schema entirely.** Cleaner, but makes the schema
  diverge from the spec and forecloses the fixture-driven renderer test.
- **Re-litigate 0054.** Not worth it for v1; the spec's own "sort `fine` vs
  high turnbacks" tension has an alternative pair (entry intent vs
  top_cluster) that works without turnbacks.

Same logic applies to `visit_len_bucket_by_cluster` — the spec itself says
"if measurable; else omit," and here it is not measurable.

### 2. This is a second spine, not a rewrite

The existing review (LLM prose, five cards, archetypes, "find the threads")
and the spec's report (frozen skeleton, enum clusters, no model prose) are
opposite answers to the same question. Both are defensible; the spec's answer
is v11's lint taken to its logical end. But the spec also says "do not
redesign the product," so v1 must not delete `CardDeck`, the archetype enum,
or prompt v11 — they are the shipping product. Build the study renderer as a
parallel output (`StudyReport` beside `WeeklyReview`), share the lint and the
digest plumbing, and let a later exploration decide whether the study report
replaces, precedes, or coexists with the prose review. The frozen prompts
rule in CLAUDE.md applies: v11 is not edited to serve the classifier; the
classifier gets its own prompt file (`classify-prompt-v1.txt`), frozen the
same way.

### 3. The model's three verbs map onto the existing desk call

Classification (weekly, over the week's reflections) and quote-picking belong
in the same generate step `WeeklyReviewWake.run` already makes — one network
call, one receipt, the ProBeta gate honored for free. Slot-filling needs **no
model at all**: every template slot in the spec (weekday names, counts,
ratios, cluster labels, band names) is computed by the metrics layer. The
only model outputs are `[(reflection_id, taxonomy_id)]` and
`[cluster_id: [quote_id]]` — both verifiable mechanically (ids must exist;
quotes must be verbatim substrings; `buttons`-method reflections excluded
from quotes exactly as `quotableAnswers` already does).

### 4. The repo's lint is already most of the spec's lint

The spec's voice tests decompose into: banned tokens (extend
`ReviewLint.bannedPhrases` / `shameVocabulary`), "every sentence contains a
week number or a verbatim quote" (a new check, but `allNumerals` +
`quotable` are the two sets it needs), second-person voice (template
authoring discipline, pinned by golden tests rather than a parser), and
"anomaly answers verbatim" (structural: the renderer has no paraphrase path).

### 5. Hour bands and z-scores have edge cases worth pinning in tests

The `late` band (22–02) **spans midnight** — it is `hour >= 22 || hour < 2`,
and the four bands do not cover 02–05 (a 2–5 am reach belongs to no band;
the schema should say so rather than let two implementations disagree).
`day_zscores` over n=7 with a zero-variance week divides by zero — define
σ=0 → all z-scores 0 (no spike detector fires on a perfectly flat week).
`half_week_trend` and `reason_len_trend` need a declared split (days 1–3 vs
5–7, day 4 excluded, or 1–3.5/3.5–7?) — pick one, write it in the schema
description, test it.

## Options And Tradeoffs

### Where the renderer lives

| | A: TypeScript in `lab/` first | B: Swift-only in the app | C: JSON contract, Swift renderer, TS validator (recommended) |
|---|---|---|---|
| Ships on device | needs a later Swift port (twice the code, drift risk) | yes | yes |
| Iteration speed | vitest watch, goldens — fast | xcodebuild on the self-hosted runner | schema/pack/fixture loop in TS (fast); renderer loop in Swift |
| CI cost (0070) | ubuntu | macOS | packs/schemas on ubuntu; renderer tests ride the existing macOS `test` job |
| Fixture reuse | TS-only | Swift-only | JSON fixtures readable by both; goldens diffable by both |
| Risk | the prototype becomes the product and never ports | slow feedback while the schema is still moving | two toolchains touch the same files — schema is the single source of truth, enforced by CI |

### Pack file format

| | YAML + codegen to JSON | JSON authored directly (recommended) | Swift constants (packs as code) |
|---|---|---|---|
| Spec fidelity | exact | near (same shape, different syntax) | far |
| App-side parsing | `JSONDecoder` (after gen step) | `JSONDecoder`, zero deps | none needed |
| Build complexity | a gen step in `scripts/` + a staleness check in CI | none — bundle `Packs/` as resources in `project.yml` | none |
| Validation | JSON Schema in the TS harness | same | the Swift type system, but no cross-language contract |
| Who edits packs | anyone | anyone (JSON is noisier for prose strings, tolerable at this size) | Swift-writers only |

YAML's readability is real but not worth the repo's first codegen step or
first dependency; if pack-authoring volume ever grows, the gen step can be
added later without changing the renderer.

### Classifier placement

| | In the weekly desk call (recommended) | Separate endpoint | On-device (FoundationModels) |
|---|---|---|---|
| Wake sequence copies | zero — extends the one in `WeeklyReviewWake` | a fourth copy of provision/receipt/arm — forbidden by 0075's rule | zero |
| Privacy | reflections already go to the desk for the review | same data, second exposure | best — nothing leaves |
| Reliability | one breaker, one receipt | new failure surface | model availability varies by device/OS |
| Verdict | do this for v1 | no | the right *eventual* home; revisit when the taxonomy is stable |

## Recommendation

Build it as **option C + JSON packs + desk-call classifier**, in the spec's
own order, with the four collisions resolved as follows: turnback/visit-length
metrics are schema-only (finding 1); the study report is a second spine that
deletes nothing (finding 2); entry/closing surveys are fixture-supplied inputs
in v1, screens later; and metric names say *reaches*, not opens, everywhere
the repo's vocabulary governs (the wire schema may keep the spec's names).

```mermaid
flowchart LR
    subgraph Packs [Packs/ — JSON, schema-validated]
        F[family pack\nsocial_feed.json] --> M[merge]
        O[app overlay\ninstagram.json] --> M
    end
    M --> RP[ResolvedPack\nnouns, questions,\ntaxonomy, sections]
    subgraph Device [on device, Swift]
        R[(Reach rows\nfor one Target,\none week)] --> MET[StudyMetrics]
        CL[cluster assignments\nfrom desk call] --> MET
        MET --> DET[detectors\npure predicates,\ntop 2]
        RP --> REN[StudyRenderer]
        MET --> REN
        DET --> REN
        SO[sort_outcomes +\nanomaly answers\nfixture or UI] --> REN
    end
    REN --> REP[StudyReport JSON\nfrozen skeleton,\nslots filled]
    REP --> LINT[StudyLint\nnumber-or-quote,\nbanned tokens]
```

The schema relationships:

```mermaid
erDiagram
    FAMILY_PACK ||--o{ APP_OVERLAY : "specializes"
    FAMILY_PACK {
        string id "social_feed | video | ..."
        string picker_subtitle_pattern
        string[] taxonomy_extra "family cluster ids"
        string[] entry_question_ids "exactly 3"
    }
    APP_OVERLAY {
        string id "instagram"
        string family
        json noun "app open session feed"
        string prompt "Why are you opening Instagram?"
        string[] taxonomy_extra "<= overlay adds"
    }
    APP_OVERLAY ||--o{ WEEK_INSTANCE : "governs"
    WEEK_INSTANCE {
        string pack_id
        int week_index
        json entry_answers "3 ids, optional"
        json reflections "text, at, input_method"
        json sort_outcomes "cluster -> more|less|fine, optional"
        json anomaly_answers "verbatim, optional"
    }
    WEEK_INSTANCE ||--|| STUDY_REPORT : "renders to"
    STUDY_REPORT {
        string[] section_keys "frozen order"
        json sentences "template_id + slots"
        json quote_chips "verbatim only"
        json doors "one per less-cluster"
    }
```

And the week's lifecycle against the existing pipeline:

```mermaid
sequenceDiagram
    participant U as User
    participant I as Intercept
    participant DB as Reach store
    participant W as WeeklyReviewWake.run
    participant D as Desk (one call)
    participant S as StudyRenderer
    U->>I: opens the studied app
    I->>U: "Why are you opening {app}?" (unchanged, unclassified)
    I->>DB: Reach(reflection, at, inputMethod)
    Note over W: week ends — ProBeta gate,<br/>provision → generate → receipt → arm
    W->>D: digest + week's reflections (existing)<br/>+ classify request (new, same call)
    D-->>W: cluster ids + quote picks<br/>(enum-constrained; unclassified allowed)
    W->>S: metrics + detectors + resolved pack
    S->>S: fill slots, hide empty sections,<br/>run StudyLint
    S-->>U: report (closing sort answered in-app,<br/>fixture-supplied in v1)
```

Concrete tree (repo-fitted version of the spec's):

```
Packs/                              # repo root, beside server/ and site/
  README.md                         # "add an overlay in <20 lines"
  Schemas/  pack.schema.json  week_instance.schema.json  report.schema.json
  Families/ social_feed.json  video.json  dating.json  llm.json
            messaging.json  email.json  games.json
  Apps/     instagram.json  reddit.json  x.json  tiktok.json  facebook.json
            youtube.json  hinge.json  tinder.json  bumble.json
            claude.json  chatgpt.json  grok.json
            imessage.json  whatsapp.json  gmail.json
  Templates/templates.json          # sentence templates with {slots}
lab/tools/validate-packs.ts         # zod mirror of the schemas; CI on ubuntu
ImpulseMirror/Review/Study/
  StudyPack.swift                   # Codable types + merge (family ⊕ overlay)
  StudyMetrics.swift                # reaches_by_day/hour, bands, z-scores, trends
  StudyDetectors.swift              # 7 predicates, curiosity_rank, top 2
  StudyClassifier.swift             # enum-only interface; desk-backed impl
  StudyRenderer.swift               # skeleton, slot fill, hide-on-empty, doors
  StudyLint.swift                   # number-or-quote, banned tokens
ImpulseMirror/Review/Fixtures/
  study-instagram-dense.json  study-claude-sparse.json
ImpulseMirrorTests/Study*Tests.swift
```

## Example Code

The renderer's core invariant — a sentence either fills completely or does
not exist:

```swift
/// A frozen sentence template. `render` returns nil when any slot is
/// unfilled: the spec's "empty slot → omit, never pad" as a type-level rule.
struct SentenceTemplate: Codable {
    let id: String            // "spike_day", "mirror_line", ...
    let text: String          // "{weekday} was {ratio}× your other days."

    func render(slots: [String: String]) -> String? {
        var out = text
        for (k, v) in slots { out = out.replacingOccurrences(of: "{\(k)}", with: v) }
        return out.contains("{") ? nil : out   // any unfilled slot kills the sentence
    }
}

/// Enum-only classification: unknown ids are a decoding failure, not a new
/// cluster; `unclassified` is a member the model may *choose*, because a
/// constrained model given only wrong options picks the least-wrong one.
enum ClusterID: String, Codable {
    case gap, avoid, share, alone, check, blank          // core
    case status, close_friends, create                    // social_feed
    // ... family extras ...
    case unclassified   // counts toward totals; never enters a sentence
}
```

The section-visibility rules as data, not branches:

```swift
struct SectionRule { let key: String; let visible: (StudyMetrics) -> Bool }
let skeleton: [SectionRule] = [
    .init(key: "header")   { _ in true },
    .init(key: "counts")   { _ in true },
    .init(key: "rhythm")   { $0.reachesTotal >= 40 },
    .init(key: "reasons")  { _ in true },
    .init(key: "turnbacks"){ $0.turnbacksTotal > 0 },   // always 0 today (0054)
    // ... frozen order continues; hidden sections collapse to one quiet line
]
```

## Risks And Open Questions

- **Does the study report eventually replace the prose review, or sell beside
  it?** This exploration deliberately does not decide; building both spines
  is cheap because they share the digest, the wake, and the lint — but two
  weekly outputs cannot both be "the weekly review" forever. Needs Chris.
- **The entry survey stores structured answers — where?** Three option-tap
  ids per study is new persisted state. A new model (or fields on a `Study`
  record) means a SchemaV4 + migration stage (0065 discipline). Storing them
  in `ReviewStore`-style JSON sidesteps the schema but creates the per-device
  latch problem 0065 warns about. Lean: a small `Study` model in SchemaV4,
  every field optional/defaulted, no uniques.
- **Cluster labels in sentences vs `blank`.** The spec bans dumping
  low-confidence into `blank`, but the model will be tempted: `blank`'s
  label ("No reason / autopilot") is the closest-fit for anything vague. The
  classify prompt must define `blank` as *explicitly stated* no-reason
  ("idk", "no reason", habit admissions), and tests need adversarial
  fixtures pinning vague-but-real reasons to `unclassified`.
- **The 22–02 late band and the uncovered 02–05 gap** — decide and document
  before two implementations disagree (see finding 5).
- **`{app}` noun substitution vs 0071's object-replacement-character
  trick** — packs are data files, so they use `{app}`-style slots, but the
  same leak risk exists; the lint should fail any rendered sentence still
  containing `{`.
- **Compare payload** — schema stub only, and it must be reviewed against
  `ResearchPayload`'s privacy decisions (category bucketing for dating,
  k-anonymity) before anything transmits. The corpus is parked; the compare
  stub must not become a second, less-scrutinized sender path.
- **Games family has no launch apps** — the shared `games` pack ships with
  no overlay; the "unknown app → family defaults + noun swaps" path is its
  only consumer, so that path needs a fixture too.

## Implementation Checklist

- [ ] `Packs/Schemas/` — `pack.schema.json` (family + overlay),
      `week_instance.schema.json` (turnback fields optional, band gap
      documented), `report.schema.json`
- [ ] `lab/tools/validate-packs.ts` — zod mirrors + JSON-Schema validation of
      every file under `Packs/`; wire into a ubuntu CI job (not the macOS
      runner — 0070)
- [ ] `Packs/Families/social_feed.json` + `Packs/Apps/instagram.json` +
      `Packs/Templates/templates.json` (all seven detectors' templates, the
      mirror-line, tension, and door sentences)
- [ ] `ImpulseMirror/Review/Study/StudyPack.swift` — Codable types, family ⊕
      overlay merge, bundle loading (add `Packs/` to `project.yml` resources)
- [ ] `StudyMetrics.swift` — reaches by day/hour, skip rate, hour bands
      (late spans midnight; σ=0 → z=0), half-week + reason-length trends,
      cluster counts/shares; unit tests for every edge in finding 5
- [ ] `StudyDetectors.swift` — seven predicates, curiosity_rank ordering,
      top-2 cap (`turnback_cluster` implemented but inert on live data)
- [ ] `StudyClassifier.swift` — protocol taking `[reflection]` →
      `[(id, ClusterID)]` + quote picks; desk-backed implementation extends
      the single wake sequence in `WeeklyReviewWake.run` (no fourth copy);
      `classify-prompt-v1.txt` added to `Prompts/` and frozen; `buttons`
      reflections excluded from quote picks (reuse the `quotableAnswers`
      rule)
- [ ] `StudyRenderer.swift` + `StudyLint.swift` — frozen skeleton, slot fill,
      hide-on-empty with the quiet "N sections not shown" line, doors from
      sort outcomes (`less` → one door, `more` → protection, `fine` → none),
      lint: banned tokens (superset of `ReviewLint.bannedPhrases`), every
      sentence has a numeral from the metrics set or a verbatim quote
- [ ] Fixtures: `study-instagram-dense.json` (renders every default
      section), `study-claude-sparse.json` (hides rhythm/turnbacks/anomalies)
- [ ] Tests: skeleton diff (two instances → identical section keys +
      template ids), hide-on-empty, banned-token lint, max-2 anomalies,
      unclassified-never-in-sentences, classifier rejects unknown ids,
      unfilled-slot kills the sentence
- [ ] Remaining six family packs + thirteen app overlays + a
      games-family/unknown-app fixture
- [ ] Stubs: `compare` payload type (buckets only, reviewed against
      `ResearchPayload`) and `delta` section key (week 2+, hidden in v1)
- [ ] `Packs/README.md` — add an overlay in <20 lines
- [ ] If entry answers persist on device: `Study` model, SchemaV4 +
      migration stage + `MigrationTests` update (0065 rules)

## Validation Checklist

- [ ] `pnpm` pack validation passes on every file in `Packs/` and fails on a
      deliberately broken pack (unknown taxonomy id, missing noun)
- [ ] Dense Instagram fixture renders all default sections; sparse fixture
      renders exactly counts / reasons / answers_echo / intention plus the
      quiet collapsed line
- [ ] Diff test proves two Instagram weeks share section keys and template
      ids and differ only in slot text
- [ ] Lint test proves no rendered sentence lacks a metric numeral or a
      verbatim quote, and none contains `{`, an em dash, or a banned token
- [ ] Classifier round-trip: unknown id → decode failure; `unclassified`
      counts in `cluster_counts` and appears in zero sentences
- [ ] `turnbacks` section verified hidden on every live-shaped fixture
      (turnback data absent), visible only on the synthetic fixture
- [ ] Existing suites untouched: `ReviewLint`, card deck, digest, and
      migration tests all still green (second spine deleted nothing)
- [ ] CI: pack validation runs on ubuntu; Swift study tests ride the
      existing `test` job with no new macOS job (0068/0070)

## References

- Spec: the study-pack prompt this exploration grounds (conversation, 2026-08-24)
- [ImpulseMirror/Model/Reach.swift](../../ImpulseMirror/Model/Reach.swift) — the whole data model
- [ImpulseMirror/Review/WeeklyDigest.swift](../../ImpulseMirror/Review/WeeklyDigest.swift), [RealWeekDigest.swift](../../ImpulseMirror/Review/RealWeekDigest.swift) — aggregates-only payload, `allNumerals`, `quotableAnswers`
- [ImpulseMirror/Review/ReviewLint.swift](../../ImpulseMirror/Review/ReviewLint.swift), [CardDeck.swift](../../ImpulseMirror/Review/CardDeck.swift), [Prompts/review-prompt-v11.txt](../../ImpulseMirror/Review/Prompts/review-prompt-v11.txt)
- [ImpulseMirror/Reflection/GuidedReflection.swift](../../ImpulseMirror/Reflection/GuidedReflection.swift) — 0071 button scripts and their copy rules
- [ImpulseMirror/Core/SchemeRegistry.swift](../../ImpulseMirror/Core/SchemeRegistry.swift), [ResearchPayload.swift](../../ImpulseMirror/Core/ResearchPayload.swift)
- Explorations: 0024 (branching scripts, deleted), 0040/0041 (grounded review, numeral lint), 0045/0054 (reach model; opens purge), 0055 (fixtures as recordings), 0065 (sync-readiness), 0066 (parked corpus), 0068/0070 (CI cost), 0071 (guided buttons), 0075 (ProBeta gate)
- [ResearchKit](https://github.com/ResearchKit/ResearchKit) · [ResearchKit docs](https://researchkit.org/docs/index.html)
- [Constrained decoding for taxonomies](https://pub.towardsai.net/constrained-decoding-forcing-llms-to-respect-your-taxonomy-3aaaf13329f9) · [Grammar-constrained generation](https://tianpan.co/blog/2026-04-16-grammar-constrained-generation-output-reliability) · [Structured output in production](https://tianpan.co/blog/2025-11-10-structured-output-production-llms)
- [LLM ensemble categorization](https://arxiv.org/html/2511.15714v1) · [Adaptable and reliable text classification with LLMs](https://arxiv.org/pdf/2405.10523)
