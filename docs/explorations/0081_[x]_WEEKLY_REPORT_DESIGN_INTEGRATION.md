# Weekly Report Design Integration

> **REVERTED (2026-08-28).** Built in waves 1–4 (PRs #116–#121), then the
> whole v2 study program was reverted to `120a808f` by 0085. The code
> exists only in git history; this document is preserved as the planning
> record.

> **Implemented (2026-08-26).** Built by the v2 program's agent waves
> (PRs #116–#120), sequenced by 0083 — whose Program Status section
> lists the small set of items still open for humans.
>
> **Status (2026-08-25, after 0082).** Current, with three additions from
> the onboarding integration: the share-card/archetype decision (**D3**)
> now also gates the paywall's sample-report peek (0082 screen 1h); the
> `DemoSeed` narrative recommended here also feeds the funnel's count
> screen (0082 screen 1e); and the surrounding app is study-only — the
> report and closing flow exist inside a purchased study, with no logging
> outside one (0082). Sequencing and agent delegation: **0083**.

## Problem Statement

A finished visual design for the week-study report now exists —
[Impulse Mirror Weekly Report.dc.html](../design/weekly-report-study/Impulse%20Mirror%20Weekly%20Report.dc.html),
imported into
[docs/design/weekly-report-study/](../design/weekly-report-study/) from the
Claude Design project. Four boards:

- **t1 — Weekly report flow**: baseline questions before the week (1a), the
  Sunday-night closing questions (1b), and the report itself as one long
  scroll (1c).
- **t2 — Sort your week**: the reason sort — intro frame (2a), pile-by-pile
  sorting (2b/2c), and the three-column summary (2d).
- **t3 — Report v2 with sort**: the report re-rendered when a sort exists
  (3a) — sort summary on top, verdict tags on every thread, doors only where
  the user asked.
- **t4 — Same instrument three families**: the frozen skeleton (4a) rendered
  through instagram (4b), hinge (4c), and claude (4d) overlays.

This exploration reads the design against 0078 (pack/renderer spec), 0079
(paid week studies), and 0080 (the execution plan), and records where the
design **confirms** the specs, where it **overrides** them, and where it
**demands a decision** neither doc made.

## Executive Summary

The design is strong confirmation of the core architecture and a targeted
correction of four specifics.

**Confirmed**: the report is a deterministic template. The design literally
uses `{{ appName }}` / `{{ g.name }}` slot syntax; boards 4b–4d render the
*same section skeleton* through three family overlays with only nouns,
clusters, and slot values changing — 0078's central diff invariant, drawn.
Every sentence in the mock carries a number or a verbatim quote; the doors
("The 10 PM handoff", "Name the thing you're avoiding") map cleanly onto
0078's door enum; the `DAY 0 → DAY 7` block is 0078's tension slot; skips
render as "43 more opens went unrecorded."

**Overridden** (design wins, specs amended):

1. **The entry survey is free-text, not option taps.** 1a asks three
   open questions ("How would you describe your {app} use right now?",
   "What are you hoping to learn…", "If anything could be different by
   Sunday…"), speak-or-type, skippable. This replaces 0078's
   intent/state/cost tap-screens — and it is the right call for this
   product's freeform DNA. The baseline answers feed the `DAY 0 → DAY 7`
   echo verbatim.
2. **Sorting is a scrollable list with buttons and undo — explicitly not
   swiping** (2b's own caption: "no swiping… the buttons decide"). Every
   entry in a pile is readable before judging it. 0080's "swipe cards"
   phrasing is dead; the ESM-burden logic of 0079 survives intact.
3. **The closing asks up to three questions, not two** (1b shows three
   detector-generated question cards). 0078's max-2 cap becomes max-3.
4. **The taxonomy grows a display layer.** The report's threads carry the
   frozen labels, but the sort operates on **23 piles** with names like
   "Checking on my sourdough thread" and "Feeling alone, late" — "names
   borrowed from your entries." Frozen ids stay the backbone (logic, doors,
   compare); piles are AI-proposed *sub-groups whose names must be verbatim
   fragments of member reflections*, which keeps the never-invents rule
   lintable: a pile name is a quote.

**Demands a decision**:

- **Turn-backs are all over the design** — a report section (05 · TURNED
  BACK), a closing question, verdict copy in all three family boards, and a
  stat chip on the share card. 0054 deleted the underlying signal on
  principle. Unlike visit length (below), turn-backs are *feasible without
  any OS capability*: the interstitial already knows whether the user
  tapped through to the app or closed the mirror. Recommendation: re-add a
  scoped `Reach.turnedBack` signal for study weeks — with Ananta's explicit
  sign-off, since 0054 is her decision.
- **Visit lengths are not feasible** and should be cut from the design: "in
  and out in under 4 minutes" (1c, noticed-iii) needs a close/duration
  signal no current mechanism provides (Shortcuts fires on open only; the
  app deliberately has no Screen Time entitlement).
- **The share card names an archetype** ("The Midnight Correspondent") —
  free-generated, exactly what 0078's voice lint bans and what 0080
  deletes with `CardDeck`. Three options below; needs Chris.

## Current State In The Repository

- Imported design assets:
  [Impulse Mirror Weekly Report.dc.html](../design/weekly-report-study/Impulse%20Mirror%20Weekly%20Report.dc.html),
  [ios-frame.jsx](../design/weekly-report-study/ios-frame.jsx) (iOS 26
  device frame the boards render in),
  [support.js](../design/weekly-report-study/support.js) (the `.dc.html`
  runtime), with provenance in the folder's
  [README](../design/weekly-report-study/README.md). Precedent for
  design-in-repo: `docs/design/onboarding-mocks/` (0072's PNGs).
- The spec stack this integrates with:
  [0078](0078_%5B_%5D_STUDY_PACKS_A_DETERMINISTIC_WEEKLY_REPORT.md)
  (skeleton, taxonomy, detectors, lint),
  [0079](0079_%5B_%5D_PAID_WEEK_STUDIES_REPLACING_THE_SUBSCRIPTION.md)
  (purchase, funnel, question wording),
  [0080](0080_%5B_%5D_V2_EXECUTION_PLAN_STUDIES_SURVEYS_SCROLLING_REPORT.md)
  (phases; the report UI is Phase 5, surveys Phase 4).
- Code the design's deltas touch:
  [Reach.swift](../../ImpulseMirror/Model/Reach.swift) (a `turnedBack`
  signal would live here — the field 0054 removed),
  [ReviewLint.swift](../../ImpulseMirror/Review/ReviewLint.swift) (pile-name
  verbatim rule, archetype ban),
  [GuidedReflection.swift](../../ImpulseMirror/Reflection/GuidedReflection.swift)
  (the interstitial that knows continue-vs-close),
  [DemoSeed.swift](../../ImpulseMirror/Core/DemoSeed.swift) (the design's
  fixture week — 191 reaches, 148 reasons, hiking Tuesday — is a ready-made
  seed narrative), and the iOS 26 glass conventions the frame mirrors
  (`DesignSystem/`, plus the accent-on-glass trap noted in project memory).

## Key Findings

### 1. The design's report maps one-to-one onto a revised skeleton

| design block (1c / 3a) | skeleton key (0078, revised) | data source | notes |
|---|---|---|---|
| STUDY REPORT header + count sentence | `header` | metrics | "Nothing in here is a verdict. It's a mirror." is template copy |
| 01 · WHERE YOU POINTED YOURSELF (3a only) | `sort_summary` **(new)** | sort outcomes | renders only when a sort exists |
| 01/02 · THE COUNT | `counts` | metrics | day bars + spike callout sentence |
| 02/— · THE RHYTHM | `rhythm` | metrics | hour area chart + late-share sentence; hidden < 40 reaches |
| 03 · WHY YOU REACHED / YOUR THREADS, YOUR VERDICTS | `reasons` | clusters (+ sort tags in 3a) | thread rows with counts; skip line lives here |
| 04 · IN YOUR WORDS | `quotes` **(renamed from part of answers_echo)** | top-3 quote pick | timestamp + cluster tag per quote |
| 05 · TURNED BACK | `turnbacks` | **requires re-added signal** | see finding 3 |
| 06 · WHAT THE MIRROR NOTICED | `anomalies` | detectors (up to 4 observations) | closing *questions* cap at 3; observations may list 4 |
| 07 · IF YOU WANTED | `doors` | sort `less` + detectors | projection sentences are renderer arithmetic ("25% quieter") |
| WEEK 1 · YOUR REFLECTION card | `share_card` | metrics + ??? | the archetype problem — finding 5 |
| WEEK 2 · IF YOU WANT ONE | `intention` | doors → picker | "The mirror will hold you to nothing." |
| DAY 0 → DAY 7 (4b–d) | `answers_echo` | baseline verbatim vs top cluster | the tension slot, exactly one |
| THE FULL RECORD | `full_record` **(new)** | all reflections by thread | 0080's "all reasons in the report", grouped, loop-templated |
| footer | `footer` | — | "Yours to keep, share, or delete." |

The revised order adds `sort_summary`, `quotes`, `share_card`,
`full_record` as first-class keys and keeps every 0078 rule (hide-on-empty,
slot-or-die, one tension). Both variants — sorted (3a) and unsorted (1c) —
are the *same* skeleton: `sort_summary` and verdict tags simply render
empty when no sort happened, which 0078's machinery already handles.

### 2. Two-level clustering: frozen backbone, quoted display names

The sort shows 23 piles for 148 reasons; the report shows six threads.
Reconciliation that keeps every invariant:

```mermaid
flowchart TD
    R[148 reflections] --> C[classifier: frozen taxonomy ids\ngap, alone, avoid, share, blank, +family]
    C --> P[pile proposal: sub-groups within a cluster\nname = verbatim fragment of a member entry\n'checking on my sourdough thread']
    P --> LINT{lint: name is a substring\nof a member reflection?}
    LINT -- no --> DROP[pile collapses into its\nparent cluster, frozen label]
    LINT -- yes --> SORT[sort UI: pile cards,\nmore / less / same]
    SORT --> AGG[aggregate to cluster ids\nfor doors, compare, delta]
    C --> REPORT[report threads:\nfrozen labels + counts]
    SORT --> REPORT
```

The pile layer is presentation: piles never mint taxonomy ids, every pile
has exactly one parent cluster, and a pile name that is not a verbatim
fragment fails lint and falls back to the frozen label. Sorting 23 piles is
heavy (2b says "pile 7 of 23" — minutes of work); cap the sort at the top
~10 piles by count with the tail pre-grouped under their parent clusters,
and let "Pause" (already in the design) persist progress.

### 3. Turn-backs: feasible; visit lengths: not

The design uses turn-backs in five places, so this is no longer a
schema-stub question (0078 finding 1) — the design re-litigates 0054, and
the two halves of that purge now separate:

| signal | mechanism | verdict |
|---|---|---|
| turned back (mirror was as far as you got) | the interstitial already branches on continue-vs-close; recording that branch is one Bool on `Reach` | **re-add, study-scoped**, with Ananta's sign-off — "did saying it out loud suffice?" is arguably the study's most valuable measure, and the user explicitly bought a week of measurement |
| visit length ("in and out in under 4 minutes") | none — no close event, no Screen Time entitlement, Shortcuts fires on open only | **cut from the design**; noticed-iii and the "shortest visits" copy have no data source |

If Ananta holds the 0054 line, the fallback is clean: `turnbacks` hides
(0078's rule), the closing drops to two questions, and the share card chip
swaps for `skip_rate` — the design degrades gracefully because everything
is hide-on-empty.

### 4. The baseline survey change ripples into three specs

Adopting 1a's free-text baseline (replacing 0078's enum taps):

- **0079's `EntrySurvey` model** becomes three optional encrypted text
  fields (plus input method), not three enum ids.
- **The tension slot** (`answers_echo` / DAY 0 → DAY 7) quotes the baseline
  verbatim instead of comparing enum intent to top cluster — stronger, and
  still template-safe because it is a quote: "On day 0 you said you usually
  hope to *feel less alone*. This week the log leaned *measuring up*."
- **The AI gains a fourth question** (0080's desk contract): classify the
  baseline hope against the taxonomy (ids only) so the tension comparison
  stays mechanical. Same constrained-output rules.
- The per-family *flavor* 0078 put in entry taps doesn't vanish — it moves
  into the packs' baseline question wording (hinge asks about meeting
  someone; claude asks about work), which the family boards already show
  downstream (4c: "On day 0 you said you're actually trying to meet
  someone").

### 5. The share card's archetype is the one real fight with the lint

"The Midnight Correspondent" is a generated persona name — banned by
0078's voice lint, and its enum ancestor is deleted by 0080. Options:

| | A: cut the title, keep the stat card | B: closed per-family title set | C: title must be a verbatim quote or thread label |
|---|---|---|---|
| Lint compliance | trivially yes | yes (frozen strings in packs) | yes (quote rule) |
| Shareability (the card is the growth loop) | weakest — stats only | good — curated, safe | strongest — "her trip looks better than my whole year" as a card title is unmistakably *yours* |
| Risk | bland | archetypes by another name; needs the pack authoring pipeline to write ~5 per family | a bad quote picked as identity can sting at 1am (v11's own rule) |
| Verdict | fallback | viable | **recommended**, with the quote chosen by the user (pick-your-title from the top-3 quotes) — user-chosen removes the sting risk entirely |

### 6. The demo week is already written

The design's fixture — 191 reaches, 148 reasons, hiking Tuesday, sourdough
threads, the taxes tab open four days — is a complete, tonally-perfect
demo narrative. Lift it verbatim into `DemoSeed` and the dense fixture of
0078/0080, so the onboarding demo (0079's funnel), the lab preview page
(0080 Phase 1), and the renderer goldens all show *this* week. One
narrative, four consumers.

## Options And Tradeoffs

The genuinely open calls, distilled (details in findings):

1. **Turn-backs**: re-add scoped (recommended) vs hold the 0054 line
   (design degrades gracefully). Ananta's call as much as Chris's.
2. **Share-card title**: user-picked verbatim quote (recommended) vs
   per-family closed set vs stats-only.
3. **Sort surface area**: all 23 piles vs top-10-with-tail (recommended)
   — the design's own "Pause" affordance concedes the length problem.
4. **Where the sort lives in the closing order**: design runs intro → sort
   → closing questions → report build (2a–2d then 1b's questions feed in);
   0078 ran sort → anomalies → intention. The design's order is better —
   the sort is the emotional centerpiece and the questions land harder
   after it — and costs nothing structurally. Adopt design order.

## Recommendation

Adopt the design as the Phase 4/5 blueprint of 0080 with the amendments
above. Concretely, the deltas to carry into the plan:

```mermaid
sequenceDiagram
    participant U as User
    participant App
    participant D as Desk (one call, Sunday)
    Note over U,App: day 0 — baseline: 3 free-text Qs (speak/type, skippable)
    Note over U,App: days 0–7 — intercepts, turnedBack recorded (if approved)
    App->>D: classify reflections + baseline hope,<br/>pile proposals, top-3 quotes
    D-->>App: ids + piles (names = verbatim fragments) — validated
    App->>U: closing: intro → sort piles (list+buttons+undo,<br/>top-10 cap) → ≤3 detector questions → report build
    App->>App: render revised skeleton<br/>(sort_summary … full_record), lint, archive
    U->>U: share card (title = user-picked quote),<br/>Week 2 intention seeded from Less pile
```

Spec amendments to record (checklist below): revised skeleton keys,
baseline survey shape, sort presentation and order, closing cap 3, pile
layer + its lint rule, turn-back decision, visit-length cut, share-card
title rule, demo narrative adoption. 0078/0080's checklists otherwise stand;
this doc does not reopen the purchase, desk-contract, or pack-authoring
plans.

## Example Code

The pile layer's contract — the one new validated shape:

```typescript
// Desk response: piles are presentation-only sub-groups. Every invariant
// is machine-checkable on device before anything renders.
const PileProposal = z.object({
  kind: z.literal("piles"),
  piles: z.array(z.object({
    parentClusterId: z.enum(TAXONOMY_IDS),        // never a new id
    name: z.string().max(48),                      // MUST be verbatim (checked on device)
    reflectionIds: z.array(z.string().uuid()).min(2),
  })).max(24),
});
```

```swift
/// Device-side verbatim check: a pile name must appear inside one of its
/// own member reflections (case- and whitespace-insensitive). Fail → the
/// pile dissolves into its parent cluster under the frozen label.
func validate(_ pile: Pile, in study: Study) -> Bool {
    let needle = pile.name.normalizedForQuoteMatch
    return pile.reflectionIds.contains { id in
        study.reach(id: id)?.reflection?.normalizedForQuoteMatch.contains(needle) == true
    }
}
```

## Risks And Open Questions

- **Ananta on turn-backs.** The strongest version of this report depends on
  partially reversing her 0054 decision. The scoped framing (study weeks
  only, the user paid for measurement, the mirror-was-enough count is the
  point) is the honest pitch; the graceful-degradation fallback means the
  design is not hostage to the answer.
- **Pile quality.** "Checking on my sourdough thread" is a great pile; the
  failure mode is piles that split a thread into fragments too small to
  sort meaningfully (min 2 members enforced above; is that enough?). The
  lab preview page should render pile proposals against the fixture before
  the sort UI is built.
- **Baseline skip rate.** 1a is skippable ("Later"). A skipped baseline
  removes the tension slot and the DAY 0 → DAY 7 block — both hide-on-empty
  safe, but the report is measurably worse; the funnel should place the
  baseline immediately after purchase, when motivation peaks.
- **The 06 noticed-iv line** ("cluster in the 40 minutes after you close
  your laptop") implies cross-signal knowledge the app does not have —
  fixture flavor, not a detector; ensure nobody tries to build it.
- **Report length vs screenshot-ready.** Every block is designed to stand
  alone in a screenshot; the Share action's scope (whole report vs per
  block) is undecided — per-block share is the growth loop and worth the
  extra work.

## Implementation Checklist

- [x] Import the design + runtime into
      [docs/design/weekly-report-study/](../design/weekly-report-study/)
      with provenance README
- [ ] Decide with Ananta + Chris: turn-backs (scoped re-add vs hold 0054);
      record the outcome in this doc and 0078's finding 1
- [ ] Decide with Chris: share-card title rule (recommend user-picked
      verbatim quote)
- [ ] Amend 0078's skeleton in `report.schema.json`: add `sort_summary`,
      `quotes`, `share_card`, `full_record`; closing questions cap 2 → 3;
      anomaly *observations* cap 4
- [ ] Amend 0079's `EntrySurvey` → three optional encrypted free-text
      fields; baseline questions become pack-authored per family
- [ ] Add the pile layer to the desk contract (`PileProposal`), the
      device-side verbatim validator, and the pile→cluster aggregation for
      sort outcomes
- [ ] Cut visit-length copy from templates; add the turn-back Bool to the
      study-week `Reach` path only if approved
- [ ] Sort UI per boards 2a–2d: list + buttons + undo + pause, top-10 pile
      cap with tail pre-grouped, design's closing order (intro → sort →
      questions → build)
- [ ] Lift the design's fixture week into `DemoSeed` + the dense fixture +
      the lab preview goldens (one narrative, four consumers)
- [ ] Port the boards' visual language into `DesignSystem/` tokens when
      Phase 5 starts (glass cards, thread rows, day/hour charts — verify on
      an iOS 26 sim per project memory)

## Validation Checklist

- [ ] Rendered dense-fixture report matches board 1c block-for-block
      (section keys, order, hide states) and board 3a when a sort exists
- [ ] The three family boards (4b–4d) reproduce from the same skeleton +
      three overlays — the diff test extended to instagram/hinge/claude
      fixtures
- [ ] Pile validator: a proposal with an invented name dissolves into its
      parent cluster and the report still renders
- [ ] Sorted vs unsorted weeks: `sort_summary` and verdict tags appear only
      with a sort; doors appear only for `less` verdicts
- [ ] With turn-backs disabled (whatever the decision), the report renders
      with `turnbacks` hidden, two closing questions, and no dangling copy
- [ ] Baseline skipped → `answers_echo`/DAY 0 → DAY 7 hidden, report still
      prints the guaranteed sections
- [ ] Voice lint green over every template string extracted from the design
      (including "It's a mirror", door copy, sort copy)

## References

- Design project: [Impulse Mirror Weekly Report](https://claude.ai/design/p/47ad77af-84cc-45dd-9071-de63db9799eb?file=Impulse+Mirror+Weekly+Report.dc.html) — imported to [docs/design/weekly-report-study/](../design/weekly-report-study/)
- [0078 — Study Packs: A Deterministic Weekly Report](0078_%5B_%5D_STUDY_PACKS_A_DETERMINISTIC_WEEKLY_REPORT.md) · [0079 — Paid Week Studies](0079_%5B_%5D_PAID_WEEK_STUDIES_REPLACING_THE_SUBSCRIPTION.md) · [0080 — V2 Execution Plan](0080_%5B_%5D_V2_EXECUTION_PLAN_STUDIES_SURVEYS_SCROLLING_REPORT.md)
- Standing decisions in play: 0054 (opens purge — partially re-litigated here), 0071 (verbatim-quote rules the pile names extend), 0072 (`docs/design/` precedent)
- Code anchors: [Reach.swift](../../ImpulseMirror/Model/Reach.swift), [ReviewLint.swift](../../ImpulseMirror/Review/ReviewLint.swift), [GuidedReflection.swift](../../ImpulseMirror/Reflection/GuidedReflection.swift), [DemoSeed.swift](../../ImpulseMirror/Core/DemoSeed.swift)
