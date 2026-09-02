# V2 Execution Plan: Studies, Surveys, Scrolling Report

> **REVERTED (2026-08-28).** Built in waves 1–4 (PRs #116–#121), then the
> whole v2 study program was reverted to `120a808f` by 0085. The code
> exists only in git history; this document is preserved as the planning
> record.

> **Implemented (2026-08-26).** Built by the v2 program's agent waves
> (PRs #116–#120), sequenced by 0083 — whose Program Status section
> lists the small set of items still open for humans.
>
> **Status (2026-08-25, after 0081/0082).** The phase *rationale* here
> stands; the phase *contents* are amended by the two design integrations,
> and **0083 is now the sequencing source of truth** (work packages,
> dependency graph, agent delegation). Deltas to carry when reading this
> doc:
>
> - Phase 2 additionally owns `StudyStore` + the study-only seam predicate
>   (0082 finding 1); the sort UI in Phase 4 is a **list with buttons and
>   undo, not swipe cards** (0081); the baseline survey is free-text and
>   moves *before* purchase in the funnel (0081/0082).
> - Phase 3 sells **two** consumables ($14.99 first / $9.99 repeat, 0082
>   finding 4).
> - Phase 6 splits into 6a (funnel + study-only home/journal/pause rework
>   + old-home deletion) and 6b (wording/prompts) (0082).
> - Every "free path intact" validation item is replaced by browse-mode +
>   silent-pass-through checks (0082) — outside a study, nothing logs.

## Problem Statement

0078 specified the study-pack system (families, frozen taxonomy, detectors,
deterministic renderer). 0079 specified the business pivot (one-off $9.99
week studies replacing the subscription, the onboarding funnel, the softer
intercept question). Chris has now made the calls both docs left open, and
asked for one execution plan that sequences the whole thing into the next
version of the app:

- **One app, one week, one purchase.** Studies replace the subscription.
- **Surveys bracket the week**: entry survey before day 0; a closing survey
  that reads the week back and has the user **rank their reasons** —
  bucketed into groups (wanting to share / avoiding something / thoughtless
  reach), rated more / less / same.
- **The report is a long scrolling page, not cards.** Sections in a frozen
  order; each templated; filled mostly from raw data. Where AI is needed, it
  is asked a *specific question about specific data per section* ("extract
  the top 3 most meaningful quotes"), never "write the report."
- **All reasons appear in the report**, as a timeline or grouped by cluster.
- **No backwards compatibility.** No real users; the data model can shift
  dramatically and the database can be deleted.
- **AI agents author the content**: the family packs and per-family question
  banks (LLM-app questions vs dating-app questions vs …) are too much copy
  to hand-write; plan an agent-assisted authoring pipeline with validation.

This document is the plan: what the new decisions change in 0078/0079, the
phase graph, what gets deleted, and the checklists per phase.

## Executive Summary

Seven phases, strictly ordered where the dependencies are real and parallel
where they are not. The critical path is **schemas → gold pack → data layer
→ report renderer → report UI**; purchase plumbing and onboarding hang off
the side and can proceed in parallel once the `Study` model exists.

The two new decisions simplify both prior docs considerably:

1. **"Not backwards compatible" dissolves the migration project.** V2 gets a
   **fresh store lineage**: a new schema (still written under the 0065
   sync-readiness rules, which are about CloudKit's future, not the past),
   a new store URL, and a [LegacyCleanup.swift](../../ImpulseMirror/Core/LegacyCleanup.swift)-style
   deletion of the old store and old `ReviewStore` JSONs on first launch.
   No V3→V4 stage, no dual-era `MigrationTests` chain — the old
   `SchemaHistory` file is kept as frozen history and a new one starts.
2. **"Long scrolling page" resolves 0078's second-spine question: the card
   deck loses.** `CardDeck`, the archetype enum, the five-card
   `WrappedReviewView`, and the whole-review prose generation get
   **deleted** (not parked — 0066's parking is for features awaiting
   un-parking; this is a superseded product). The wake/receipt/breaker/desk
   machinery underneath survives intact; the prompts `v1–v11` stay in the
   repo as frozen history per standing policy. The desk's generate call
   changes shape from "one prose review" to "N section-scoped questions,"
   which is a contract change (`DeskContractTests`, server).

The AI's runtime role lands exactly where 0078 put it, with one addition
from Chris: classification into the frozen taxonomy, per-cluster quote
picks, and a **week-level top-3 quote pick** — each a separate,
schema-constrained question in one desk call. The AI's *authoring* role is
new and bigger: agents draft all seven family packs, ~15 overlays, question
banks, and sentence templates — inside a pipeline where the schema
validator and the banned-token lint gate every draft and Chris freezes each
pack by hand. Agents fill copy; they never invent structure (taxonomy ids,
section keys, and question counts are frozen inputs to the agents, not
outputs).

## Current State In The Repository

The full inventories live in 0078 and 0079; what matters for sequencing:

- **Stays untouched**: the intercept and reflection flow
  ([Reach.swift](../../ImpulseMirror/Model/Reach.swift) minus additions,
  [GuidedReflection.swift](../../ImpulseMirror/Reflection/GuidedReflection.swift),
  `RetriggerGuard`, pause, journal), the wake sequence's skeleton
  ([WeeklyReviewWake.swift](../../ImpulseMirror/Review/WeeklyReviewWake.swift)),
  `ProvisionedKey`/breaker/receipt, `ProBeta` (0075), the parked web/corpus
  features (0066 — still parked, still not deleted).
- **Changes shape**: [Entitlement.swift](../../ImpulseMirror/Review/Entitlement.swift)
  (subscription → consumable purchase-time provisioning, per 0079),
  [server/src/env.ts](../../server/src/env.ts) + desk `issueKey`
  (transaction ledger), the desk generate endpoint (section questions),
  [SubscriptionSettings.swift](../../ImpulseMirror/Review/SubscriptionSettings.swift)
  (→ Studies), onboarding
  ([OnboardingGate.swift](../../ImpulseMirror/Onboarding/OnboardingGate.swift)
  + funnel, per 0079), the intercept's default question wording.
- **Gets deleted**: [CardDeck.swift](../../ImpulseMirror/Review/CardDeck.swift)
  (all five kinds + eleven archetypes),
  [WrappedCardFace.swift](../../ImpulseMirror/Wrapped/WrappedCardFace.swift) /
  [WrappedReviewView.swift](../../ImpulseMirror/Wrapped/WrappedReviewView.swift),
  card-copy generation and its slice of
  [ReviewPrompt.swift](../../ImpulseMirror/Review/ReviewPrompt.swift),
  the subscription products and paywall copy, `CardDeckTests` /
  `WrappedReviewTests` / `SubscriptionStatusTests` (replaced, not orphaned).
  [ShareCardView.swift](../../ImpulseMirror/Wrapped/ShareCardView.swift) is
  the one survivor candidate — the report's `share_footer` still wants a
  shareable image; it gets re-pointed at report sections.
- **Old data**: old `ReviewStore` JSONs are a dead era — the structural
  no-remnants purge (the 0054 precedent in `ReviewStore.load`) extends to
  the card-era shape; the old SwiftData store is deleted wholesale with the
  lineage change.

## Key Findings

### 1. The fresh-lineage reset is the right call, and it has one rule

Deleting the database is fine (Chris: no real users — dev devices and
TestFlight only). The rule that survives the reset is **0065's
sync-readiness discipline applies to the new schema from day one**: no
`@Attribute(.unique)`, everything optional/defaulted, relationships with
inverses, `Reach.reflection` and survey prose cloud-encrypted, no new
per-device latches (study state lives in the `Study` row). The reset buys
freedom from the *past*, not from the *future*. Concretely: new
`StudySchemaV1` + new `MirrorMigrationPlan` lineage; `LegacyCleanup` grows
one more job (old store file + old review JSONs); `MigrationTests` restarts
against the new lineage; the old `SchemaHistory.swift` is renamed frozen
history, not edited.

### 2. The v2 data model is five things

```mermaid
erDiagram
    Study ||--o{ Reach : "scopes (one target, one week)"
    Study {
        uuid id
        uuid targetId
        string packId "resolved family+overlay"
        string purchaseTxnId
        date startsAt
        date endsAt
        string state "purchased..archived"
        int weekIndex "for delta, week 2+"
    }
    Study ||--o| EntrySurvey : "one, 3 enum answers"
    EntrySurvey {
        string intentId
        string bodyStateId
        string costId
    }
    Study ||--o| ClosingSurvey : "one"
    ClosingSurvey {
        json sortOutcomes "clusterId -> more|less|fine"
        json anomalyAnswers "verbatim, max 2"
        string intention "free text, encrypted"
    }
    Reach {
        date at
        string reflection "encrypted, the reason"
        string inputMethod
        string clusterId "nil until classified; unclassified allowed"
        bool intercepted
    }
    Study ||--o| Report : "rendered JSON on disk (ReviewStore successor)"
```

`Reach.clusterId` is written once, at classification time, by the desk
call's validated output — storing it on the row is what makes "all reasons
in the report, grouped or as a timeline" a pure local query, and it is
enum-checked on write (unknown id → the whole classification batch is
rejected, per 0078).

### 3. The desk call becomes a question set, and that is the contract change

One call per study, still inside the single wake sequence, but the payload
is now `[{section_id, question_id, data_slice}]` and the response is
schema-validated per question:

| question | input slice | constrained output |
|---|---|---|
| classify | all reflections (id, text) | `[{id, clusterId}]`, enum-only |
| quotes_per_cluster | reflections by cluster (quotable only — `buttons` excluded) | ≤2 ids per cluster |
| top_quotes | quotable reflections | exactly ≤3 ids, ranked |
| anomaly_phrasing | *none* — detectors are pure predicates on-device | *(not an AI question; listed to say so)* |

Everything else in the report — counts, rhythm, bands, detectors, doors,
tension line — is computed on device with no model involvement. The desk
returns **ids into data the device already holds**, never text, which is
the strongest possible form of "AI never writes the report": a malformed or
malicious response can misrank quotes but cannot inject a sentence.
`DeskContractTests` and the server's zod schemas pin this per question.

### 4. The scrolling report is a rendering of 0078's skeleton, one section per scroll block

Frozen order (0078, unchanged): header, counts, rhythm, **reasons** (the
full log — timeline view with a grouped-by-cluster toggle, satisfying
"probably just put all the reasons in"), turnbacks (hidden — inert per
0054), answers_echo, anomalies, intention, share_footer, delta (week 2+),
archive. Plus the top-3 quotes rendered inside `reasons` or `answers_echo`
as chips — verbatim, `buttons`-method excluded. The view is one
`ScrollView` of section blocks driven entirely by the rendered report JSON;
hidden sections collapse to the single quiet line. `DigestDocument`'s
successor renders to a `Report` JSON on disk first, view second — the JSON
is the golden-testable artifact.

### 5. Agent-assisted pack authoring needs a pipeline, not a prompt

Seven families × (pack + question banks + templates) + ~15 overlays is
hundreds of strings, every one subject to the voice lint. The pipeline:

```mermaid
flowchart LR
    SPEC[0078 tables: families,\ntaxonomy ids, question counts\nFROZEN INPUT] --> A[agent drafts one\nfamily pack + banks]
    A --> V[validate-packs.ts\nschema + enum ids]
    V -->|fail| A
    V --> L[copy lint: banned tokens,\nem dash, ' | ', length]
    L -->|fail| A
    L --> P[lab preview page:\npack rendered against\nthe dense fixture]
    P --> C{Chris reviews}
    C -->|edits| A
    C -->|freeze| F[committed to Packs/\nid list append-only]
```

Guardrails that make agent authoring safe here: agents receive the taxonomy
ids, section keys, question slots, and option counts as **fixed structure**
and fill only labels, prompts, option copy, and noun sets; the validator
rejects any new id; the lint rejects any banned token before a human ever
reads the draft; and every pack lands with a rendered preview so review is
"read a report," not "read YAML." One family (social_feed + instagram) is
authored *by hand first* as the gold standard the agents imitate — 0078's
implementation order already demanded this for the renderer's sake.

## Options And Tradeoffs

Most option-weighing already happened in 0078/0079 (product type, gate
placement, pack format, classifier placement — all adopted here as
decided). The genuinely open sequencing choices:

### Old review spine: delete now vs delete after the new report ships

| | Delete in the same phase the report UI lands (recommended) | Delete first, build on the stump | Park like the web feature |
|---|---|---|---|
| Repo state mid-build | old spine keeps tests green until its replacement passes | weeks of a broken/reviewless app on `main` | dead product code held indefinitely |
| Risk | brief period of two report paths in-tree | no fallback while the new path stabilizes | violates no-remnants for no future payoff |
| Verdict | yes — swap is one PR that deletes and replaces together | no | no — parking is for features with a comeback plan (0066) |

### One mega-branch vs phase-per-PR to main

The app has no users, but it has CI, two developers, and the ProBeta-locked
launch build. Phase-per-PR wins: each phase below is independently green
(the old spine keeps working until Phase 5's swap), which keeps `main`
shippable and lets the self-hosted-runner CI (0070) catch drift weekly via
`clean-build.yml`. The fresh-lineage store reset lands early (Phase 2) so
every later phase builds against the real schema.

### Where survey UI effort goes first: entry vs closing

The closing survey (sort, anomalies, intention) is worth more — it feeds
the report's doors and tension line — but the entry survey is 3 tap-screens
reusing onboarding's screen furniture and unblocks *starting* real studies
on dev devices, which generates the real-week data every later phase wants.
Entry first, closing immediately after, both in Phase 4.

## Recommendation

Execute in seven phases. Phase boundaries are merge points; arrows are hard
dependencies.

```mermaid
flowchart TD
    P0[Phase 0 — Contracts\nSchemas, validator, templates file,\nhand-authored gold pack social_feed+instagram] --> P1
    P0 --> P2
    P1[Phase 1 — Agent pack authoring\n6 families, ~14 overlays,\nquestion banks, via pipeline] --> P5
    P2[Phase 2 — Data layer reset\nStudySchemaV1 fresh lineage, Study model,\nLegacyCleanup, metrics, detectors, fixtures] --> P3
    P2 --> P4
    P3[Phase 3 — Purchase + desk\nconsumable, purchase-time provisioning,\ntxn ledger, section-question contract] --> P5
    P4[Phase 4 — Study lifecycle + surveys\nstate machine, entry survey UI,\nclosing sort swipe, anomaly Qs, intention] --> P5
    P5[Phase 5 — The scrolling report\nrenderer + lint + report JSON,\nScrollView UI, delete card spine] --> P6
    P6[Phase 6 — Onboarding funnel + wording\ndemo, offer, resume matrix,\nnew intercept question, prompt v12 retired to\nclassify/pick prompts] --> P7
    P7[Phase 7 — Launch surface\nlegal pages, runbook, App Review notes,\nCI pruning, delete subscription remnants]
```

Rough effort weighting (relative, not calendar): P0 and P2 are the heavy
engineering; P1 runs concurrently and is mostly review bandwidth for Chris;
P5 is the visible one; P3/P4 are medium; P6/P7 are small but gate launch.

Per-phase definitions of done are the Implementation Checklist below. The
plan deliberately front-loads everything falsifiable (schemas, fixtures,
golden reports) and back-loads everything visual, because the repo's whole
review discipline — lint as floor, goldens as truth, fixtures as recordings
— only works if the artifact exists before the UI does.

## Example Code

The section-question desk contract, the one new wire shape everything
hinges on:

```typescript
// server: each question independently validated; the response carries ids
// into device-held data, never prose. Adding a question kind is a contract
// version bump, mirrored in DeskContractTests.
const ClassifyResponse = z.object({
  kind: z.literal("classify"),
  assignments: z.array(z.object({
    reflectionId: z.string().uuid(),
    clusterId: z.enum(TAXONOMY_IDS),      // frozen union incl. "unclassified"
  })),
});
const TopQuotesResponse = z.object({
  kind: z.literal("top_quotes"),
  reflectionIds: z.array(z.string().uuid()).max(3),  // ids, not text
});
```

```swift
/// Device side: a desk answer is applied only through validation that the
/// ids exist and the enums decode; a single unknown id rejects the batch.
func apply(_ answer: ClassifyAnswer, to study: Study) throws {
    for a in answer.assignments {
        guard let reach = study.reach(id: a.reflectionId) else { throw DeskAnswer.unknownId }
        reach.clusterId = a.clusterId.rawValue   // ClusterID enum decode already gated it
    }
}
```

## Risks And Open Questions

- **Two-developer review bandwidth on pack copy.** Phase 1 produces
  hundreds of user-facing strings; the pipeline's lint catches banned
  tokens, not blandness. Budget real review time per family; freezing a
  mediocre question bank is worse than shipping fewer families (launch
  could ship 3 families — social_feed, llm, video — and add the rest in
  point releases; packs are data, not builds).
- **Ananta's stake.** The opens purge (0054) and the archetype deck carry
  her decisions; deleting the deck and pivoting the business model warrant
  her sign-off before Phase 5's deletion PR, not after.
- **Sandbox/StoreKit testing on the self-hosted runner** — `PaidLoopTests`
  exists for the subscription; its consumable successor needs
  StoreKitTest coverage of the provision-before-finish crash windows, and
  those are exactly the tests that behave differently on a warm dev Mac
  (0070) — mark them for `clean-build.yml` too.
- **The `reasons` timeline with 100+ reaches** — a dense week renders a
  long list inside one scroll page; needs lazy rendering and a collapsed
  default (top clusters expanded, tail behind "show all") without
  violating "all reasons are in the report."
- **Delta (week 2+) and compare stay stubs** (0078). The `Study.weekIndex`
  field and the intention→door seed are the only v2 obligations.
- **The demo study for App Review** (0079 open question) — decide whether
  the ProBeta code opens a pre-seeded demo study; the runbook note depends
  on it.

## Implementation Checklist

### Phase 0 — Contracts
- [ ] `Packs/Schemas/{pack,week_instance,report}.schema.json`;
      `Packs/Templates/templates.json`; `lab/tools/validate-packs.ts`
      (zod mirrors) wired into a ubuntu CI job
- [ ] Hand-author `Families/social_feed.json` + `Apps/instagram.json` +
      dense fixture; sparse `claude` fixture (0078 order)
- [ ] Copy lint extended: banned tokens ∪ `ReviewLint.bannedPhrases`,
      em dash, ` | `, `{`-leak, length caps — runs on packs AND rendered
      reports
- [ ] `Packs/README.md` (add an overlay in <20 lines)

### Phase 1 — Agent pack authoring (parallel with 2–4)
- [ ] Authoring pipeline per finding 5: agent brief template (frozen
      structure in, copy out), validator+lint gates, lab preview page
      rendering a pack against the dense fixture
- [ ] Six remaining families + overlays for the 0078 launch-app table,
      each frozen by Chris individually; games pack ships overlay-less
- [ ] Decide launch family set (all 7 vs first 3) — packs are data;
      shipping fewer is a cut, not a redesign

### Phase 2 — Data layer reset
- [ ] `StudySchemaV1` fresh lineage (Study, EntrySurvey, ClosingSurvey,
      Reach + `clusterId`), 0065 rules enforced by new `MigrationTests`
- [ ] `LegacyCleanup` deletes old store + old ReviewStore JSONs;
      old `SchemaHistory.swift` frozen as history
- [ ] `StudyMetrics` (0078 list, minus turnback collectors; band-gap and
      σ=0 rules pinned), `StudyDetectors` (7 predicates, top 2),
      `StudyClassifier` protocol + stub
- [ ] Renderer core: skeleton, slot-fill (unfilled slot kills the
      sentence), hide-on-empty, doors; golden report JSONs for both
      fixtures; skeleton-diff test

### Phase 3 — Purchase + desk
- [ ] Consumable product (txn history enabled); `StudyPurchase.swift`
      (provision before `finish()`); delete subscription products from
      the app side
- [ ] Desk: `/provision` txn ledger (idempotent re-issue), section-question
      generate contract + zod schemas; `PRODUCT_IDS` update;
      `DeskContractTests` + `PaidLoopTests` successors
- [ ] ProBeta override keys on owned-study; test-host `-proBetaLocked`
      interplay re-verified

### Phase 4 — Study lifecycle + surveys
- [ ] Study state machine with resume-from-death tests per transition;
      wake trigger on study end date inside `WeeklyReviewWake.run`
- [ ] Entry survey UI (3 tap screens); closing flow UI: cluster-sort
      swipe cards (label, count, 2 quotes, +n more → more/less/fine),
      ≤2 anomaly questions (skippable), intention field
- [ ] Free mirror unaffected throughout: non-study apps keep logging,
      unclassified, free (0079 recommendation — confirm with Chris)

### Phase 5 — The scrolling report
- [ ] `ScrollView` report from report JSON; reasons section timeline +
      group-by-cluster toggle, lazy, collapsed tail; top-3 quote chips;
      quiet collapsed line for hidden sections
- [ ] Wire the real desk answers through classify/quote validation into
      the renderer; receipt + archive (ReviewStore successor, purge rule
      extended to the card era)
- [ ] **The swap PR**: delete `CardDeck`, archetypes, `WrappedCardFace`,
      `WrappedReviewView`, card-copy prompt path and their tests; re-point
      `ShareCardView` at report sections; prompts v1–v11 remain frozen
      history (Ananta sign-off first)

### Phase 6 — Onboarding + wording
- [ ] Funnel per 0079: demo on `DemoSeed`, offer step, decline→free
      mirror, resume matrix; `OnboardingGate` signals extended
- [ ] Intercept default → "What brought you to {app} right now?"; overlay
      `prompt:` plumbed; somatic chip row in guided drawer; classify/pick
      prompt files added to `Prompts/` and frozen (v12-era)

### Phase 7 — Launch surface
- [ ] Terms/privacy (site + in-app) rewritten for one-off purchases and
      survey data; `docs/LAUNCH_READINESS_RUNBOOK.md` + Notes for Review
      (study lifecycle, ProBeta demo-study decision)
- [ ] Settings: Studies section replaces Subscription; Diagnostics
      wording; CI: prune dead test jobs, keep pack validation on ubuntu
- [ ] Final sweep: `grep -rn currentEntitlements ImpulseMirror` empty;
      no subscription vocabulary outside frozen docs

## Validation Checklist

- [ ] Both fixture reports render byte-identical against committed goldens
      (skeleton diff: identical section keys + template ids across weeks)
- [ ] Full dry-run on a dev device: purchase (sandbox) → entry survey →
      7-day simulated week → closing sort → report renders, receipt
      recorded, archive readable
- [ ] Kill-and-relaunch at every lifecycle transition resumes correctly;
      unfinished-transaction re-delivery self-heals provisioning
- [ ] Desk fed a hostile classify answer (unknown id, out-of-enum cluster,
      4 top quotes) → batch rejected, report renders without AI sections
- [ ] Old-store device upgrades: legacy store + JSONs deleted, app lands
      in onboarding cleanly (no crash, no orphan latches)
- [ ] Voice lint green over every pack and both golden reports; no
      rendered sentence lacks a metric numeral or verbatim quote
- [ ] Free path intact end-to-end with zero purchases: intercept, journal,
      pause, export(-debug) all green; no review-shaped UI appears
- [ ] `clean-build.yml` (cold hosted) green after the swap PR — proves the
      deletion left no dangling references only the warm runner tolerated
- [ ] App Review dry-run of the runbook: reviewer path from install to
      report using the documented code/sandbox study

## References

- [0078 — Study Packs: A Deterministic Weekly Report](0078_%5B_%5D_STUDY_PACKS_A_DETERMINISTIC_WEEKLY_REPORT.md) — packs, taxonomy, metrics, detectors, renderer, lint
- [0079 — Paid Week Studies Replacing The Subscription](0079_%5B_%5D_PAID_WEEK_STUDIES_REPLACING_THE_SUBSCRIPTION.md) — consumable + provisioning handshake, funnel, question wording, ESM findings
- Standing decisions honored: 0054 (no opens — turnbacks stay inert), 0065 (sync-readiness rules survive the reset), 0066 (web/corpus stay parked), 0070 (CI cost — validation on ubuntu), 0071 (buttons excluded from quotes), 0075 (ProBeta), frozen-prompts policy (CLAUDE.md)
- Code anchors: [Entitlement.swift](../../ImpulseMirror/Review/Entitlement.swift), [WeeklyReviewWake.swift](../../ImpulseMirror/Review/WeeklyReviewWake.swift), [CardDeck.swift](../../ImpulseMirror/Review/CardDeck.swift), [WrappedReviewView.swift](../../ImpulseMirror/Wrapped/WrappedReviewView.swift), [ReviewStore.swift](../../ImpulseMirror/Wrapped/ReviewStore.swift), [SchemaHistory.swift](../../ImpulseMirror/Model/SchemaHistory.swift), [LegacyCleanup.swift](../../ImpulseMirror/Core/LegacyCleanup.swift), [OnboardingGate.swift](../../ImpulseMirror/Onboarding/OnboardingGate.swift), [server/src/env.ts](../../server/src/env.ts)
