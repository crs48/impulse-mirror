# Saga Fixtures And Multi-Week Context

> **Partly superseded by [0055](0055_%5B_%5D_FINDING_REMNANTS_BY_METHOD.md)
> (July 2026).** The four saga fixtures survive and are still the multi-week
> arc. What is gone is the memory chain they fed: the lab's `memoryOff`
> ablation, the accumulated past-review notes, and `pastReviewNote`, which had
> zero callers outside the lab. All eighteen fixtures were also regenerated as
> *recordings* — produced by `scripts/regen-fixtures.py` from a week of
> reaches, so every derived number falls out of the log — which is why the
> "chip-only week" named here is now `short-answers-week`, and why every reach
> log is complete rather than sampled.

## Problem Statement

The review lab's fixtures were built to test *edge cases* — the thin week,
the hostile labels, the chip-only week. They were never built to test the
*ceiling*: what the best possible weekly review looks like when the model
has everything it could want. Meanwhile two sibling explorations raised
that ceiling. 0045 (on `claude/weekly-review-shareable-cards-79dbb9`)
redesigns the review as a Spotify-Wrapped-style deck — a hero essay card
plus highlight cards — which only works if the week's material is rich
enough to earn 4–6 distinct cards. 0042 designed the history layer and
past-review memory — which no fixture exercises, because no fixture has a
past.

Three concrete gaps:

1. **The sample data is too small for a coherent week.** The richest
   fixture (`freeform-week`) claims 58 reaches in its Numbers block but
   renders only 18 reach-log rows and 8 reflections. The model is asked to
   find "the threads that run through the week" in a week it mostly cannot
   see.
2. **No fixture has a memory.** `lastHeadline` is the only crumb of the
   past. The 0042 layers (`history`, `pastReviews`, `trendNotes`) exist
   only on paper; the lab cannot test continuity, non-redundancy, or
   "third week in a row" narration because no fixture carries prior weeks.
   The user's ask: send the last two or three weeks' *review cards* —
   headline plus themes — alongside the current week's stats and the
   user's actual spoken answers.
3. **Reasoning is off by default.** `OpenRouterClient.generate` disables
   reasoning unless the lab's toggle overrides it, and `max_tokens: 900`
   leaves no budget for thinking even when it is allowed. Thematic
   aggregation across ~8K tokens of logs, transcripts, and history is
   exactly the kind of synthesis that benefits from a thinking budget.
4. **The lab can only judge one week at a time.** A run is one digest ×
   N models; ratings are per-card. But the property the saga exists to
   test — does the review *progress*, narrating continuity instead of
   rediscovering week 1's observation in week 4 — is only visible when
   you read a model's four weeks in sequence. The lab needs a mode that
   runs the whole saga per model and presents each model's four reviews
   as one swipeable arc.

## Executive Summary

- **Build a four-week "saga": one persona, four connected hand-authored
  weeks** (`saga-week-1` … `saga-week-4`), each a complete
  `WeeklyDigest` fixture. Recurring threads (a dreaded work deliverable,
  the Sunday-night "one last scroll", a sleep spiral, a friend's replies)
  are seeded in week 1 and *evolve* — one resolves, one escalates, one
  reverses. Week 4 is the showcase: it carries three weeks of history
  rows, trend notes, a complete 70-row reach log, and eight full-length
  reflections — and at run time inherits three past-review notes
  generated live from the earlier weeks. This is the fixture 0045's
  card deck and 0042's continuity prompt both need.
- **Make fixtures internally consistent, and prove it with a test.**
  "One row per counted reach" becomes true: log rows sum to the Numbers
  block's totals, per app; the hour histogram matches the log's
  timestamps; opens match outcomes. A new `DigestFixtureConsistencyTests`
  enforces this for every fixture, so 70-row hand-authored files stay
  honest under edits.
- **Past weeks ride as review cards, not raw data — and the cards are
  always real model output, never authored.** Each past week contributes
  its *review* — headline (the summary card), noticing (the theme), and
  one or two changed/steady bullets — at ~80 tokens per week, not its
  full document at ~6K. Crucially, **fixtures never store past reviews**:
  a saga fixture carries only its own week's data (numbers, log,
  reflections, numeric history). The past-review layer is injected at
  run time from what the model actually generated for the earlier weeks
  — which is exactly how production works, where a `StoredReview` only
  exists after a generation and week 1 starts cold.
- **Default reasoning on, with a budget.** Flip the lab default to on,
  switch from "don't disable" to an explicit
  `reasoning: {"effort": "medium"}`, and raise `max_tokens` to 4,000 —
  OpenRouter derives the thinking budget *from* `max_tokens` (medium ≈
  50%), so 900 starves it. The existing relaxation ladder already handles
  models that reject the parameter; it needs one extra rung. Cost stays
  in fractions of a cent per run because reasoning tokens are billed as
  completion tokens and `usage.cost` is already accounted.
- **Add a saga run to the lab: 4 jobs per model, one arc per model.**
  Selecting "Saga" in the fixture picker runs weeks 1–4 for every
  selected model and presents the results as swipeable four-week
  carousels — one arc per (still-anonymous) model — so progression is
  judged the way users will experience it: week over week, not week by
  week. Memory is **chained**: each model's own week-N review is
  rendered into note lines and fed into week N+1's context (week 2
  sees week 1's; week 4 sees weeks 1–3's) — the production memory loop
  running live in the lab, self-imitation drift included. A "memory
  off" toggle runs the same four weeks with no past-review layer, as
  the ablation control. Rating gains one per-arc question on top of
  the per-card flow.
- **Everything lands in the lab first.** No production code path changes;
  `RealWeekDigest` grows nothing here (that is 0042's implementation).
  This exploration is the *fixture and default* side: give the model the
  context, turn its brain on, and let the lab measure whether the review
  gets better.

## Current State In The Repository

- **Fixtures** — 13 hand-authored JSON files in
  [`AttentionMirror/Review/Fixtures/`](../../AttentionMirror/Review/Fixtures/),
  indexed by [`DigestFixtures.swift`](../../AttentionMirror/Review/DigestFixtures.swift),
  whose doc comment states the doctrine: *hand-authored beats
  seeded-random; edge cases must be designed, not sampled.* All are
  single-week. The freeform family (`freeform-week`,
  `freeform-terse-week`, `freeform-essay-week`) is the current
  content-quality test set.
- **The digest shape** —
  [`WeeklyDigest.swift`](../../AttentionMirror/Review/WeeklyDigest.swift):
  Numbers (apps, findings, histogram), plus the 0041 qualitative layers
  `reachLog: [String]?` and `reflections: [String]?`. The comment on
  `reachLog` promises "one row per counted reach"; the fixtures do not
  keep that promise (58 claimed, 18 rendered in `freeform-week`).
  `allNumerals` already unions numerals from every layer, so new layers
  extend the lint mechanically.
- **The document** —
  [`DigestDocument.swift`](../../AttentionMirror/Review/DigestDocument.swift)
  renders Numbers → reach log table → reflections, capped at 250 log
  rows. 0042 specifies a `## History` section between Numbers and the
  log; not yet built.
- **The client** —
  [`OpenRouterClient.swift`](../../AttentionMirror/Review/OpenRouterClient.swift):
  `generate(... allowReasoning: Bool = false ...)` sends
  `reasoning: {enabled: false}` unless allowed, caps output at
  `max_tokens: 900`, and walks a relaxation ladder on 400/404 (drop the
  reasoning field, then drop `provider.require_parameters`).
- **The lab** —
  [`ModelLabView.swift`](../../AttentionMirror/Review/ModelLabView.swift):
  `@State private var allowReasoning = false` (line 46), a fixture
  picker over `DigestFixtures.names`, layer toggles for the 0041 A/B
  (digest-only vs +log vs +reflections), blind rating, ratings export.
- **Selection caps** —
  [`ReflectionSelector.swift`](../../AttentionMirror/Review/ReflectionSelector.swift):
  8 sessions max, 3 per app, 2,000 chars per answer. Fixtures should
  stay inside these caps so the lab tests what production would send.
- **The prompt** —
  [`review-prompt-v5.txt`](../../AttentionMirror/Review/Prompts/review-prompt-v5.txt):
  the freeform pivot; thematic aggregation is the model's job. 0042's v6
  (continuity rules) is designed but unwritten.
- **Siblings** — [0042](0042_%5B_%5D_HISTORY_LAYER_AND_REVIEW_MEMORY.md)
  owns the digest fields and production builder for history;
  0045 (`claude/weekly-review-shareable-cards-79dbb9`) owns the
  Wrapped-style consumer surface that consumes a rich week.

```mermaid
flowchart LR
  subgraph fixture ["saga-week-4.json (new)"]
    N["Numbers<br/>apps · findings · histogram<br/>+ trendNotes"]
    H["history rows<br/>3 weekly lines"]
    L["reachLog<br/>70 rows, complete"]
    R["reflections<br/>8 full transcripts"]
  end
  P["pastReviews<br/>3 notes, generated live<br/>from weeks 1–3 (never stored)"]
  fixture --> DD["DigestDocument.render<br/>Numbers → History → Log → Reflections"]
  P --> DD
  DD --> M["Model<br/>reasoning: effort medium (new default)"]
  M --> W["WeeklyReview<br/>→ lint → lab rating"]
  W -.->|"pastReviewNote → next week"| P
```

## External Research

- **Reasoning budgets on OpenRouter.** The unified `reasoning` parameter
  takes `effort` (`low`/`medium`/`high`…) or `max_tokens`; with
  `effort`, the thinking budget is derived from the request's
  `max_tokens` (~20% / ~50% / ~80% for low/medium/high), with a floor of
  1,024 and reasoning tokens billed as completion tokens
  ([OpenRouter reasoning-tokens docs](https://openrouter.ai/docs/guides/best-practices/reasoning-tokens)).
  Practical consequence: our current `max_tokens: 900` cannot fund a
  meaningful thinking budget even when reasoning is allowed — raising it
  is part of turning reasoning on. `exclude: true` keeps the thinking
  out of the response body if transfer size ever matters.
- **Reasoning helps synthesis-shaped tasks, with caveats.** Long-context
  work that must "retrieve essential details and integrate dispersed
  information" is where explicit reasoning earns its tokens
  ([self-improvement in long-context reasoning](https://arxiv.org/pdf/2411.08147)),
  and chain-of-thought materially improves LLM thematic analysis
  ([thematic analysis with LLMs](https://www.diva-portal.org/smash/get/diva2:1939104/FULLTEXT02)).
  But reasoning does not uniformly improve summarization
  ([reasoning for abstractive summarization](https://arxiv.org/pdf/2512.03503)) —
  which is an argument for *defaulting* it on in the lab while keeping
  the toggle and the blind ratings, not for hardcoding it.
- **The memory pattern is settled.** 0042 already surveyed rolling
  summaries as agent memory and the experience-following risk (a model
  fed its own outputs drifts toward re-writing them). The saga gives
  that literature a test bed: week 4's rating can score Fresh against
  weeks 1–3's actual text.
- **Wrapped needs earned cards.** 0045's research: the deck design wants
  4–6 highlight cards per week, each evidence-gated. A fixture that
  cannot earn a walk-away card or a funniest-quote card cannot exercise
  the deck. The saga's current week is deliberately authored so every
  card type has material.

## Key Findings

1. **The fixtures under-deliver their own Numbers.** `freeform-week`
   claims 58 reaches and shows 18 log rows — the model is told the log
   is "one row per counted reach" (the `WeeklyDigest.reachLog` comment)
   and can see that it isn't. Any incoherence the model notices is
   incoherence it may write about. Complete logs are not a
   nice-to-have; they are the difference between "here is your week"
   and "here is a sample of your week".
2. **Volume lives in the log, depth lives in the reflections.**
   `ReflectionSelector` caps production at 8 sessions / 3 per app /
   2,000 chars per answer. Fixtures should exploit those caps (more
   long answers, full 8 sessions, varied lengths), not exceed them —
   the lab must test what production would actually send. If 8 sessions
   proves too few for a rich week, that is a *selector* change to A/B,
   not a fixture liberty.
3. **The user's "past weeks as counterpoints" is 0042's `pastReviews`,
   with one addition.** 0042 chose headline + noticing (~40 tokens per
   week). The user asks for the summary card *and the themes* — so the
   note format grows to headline + noticing + up to two changed/steady
   bullets (~80 tokens per week). Three weeks costs ~240 tokens.
   Sending full past documents instead would cost ~18K tokens and
   re-derive what past reviews already concluded — rejected in 0042 and
   still wrong.
4. **Past reviews must BE model output, so fixtures must not store
   them.** Hand-writing idealized past reviews would test the model
   against prose no model produces, and would freeze one imagined
   history into the fixture. Instead the fixture carries only the
   week's own data, and the lab pipes each generated review forward
   into the next week's context. The saga's memory is then real
   generated prose by construction, the redundancy test is genuinely
   longitudinal, and the fixtures have production's exact cold-start
   property: week 1 has no past because nothing has been generated
   yet. (Numeric `history` rows are different: they are *data*, not
   model output, so weeks 2–4 carry the earlier weeks' totals as
   hand-authored rows the consistency test can cross-check against
   the sibling fixtures.)
5. **Reasoning on requires two changes, not one.** Flipping the flag
   without raising `max_tokens` gives effort-based budgets nothing to
   allocate (medium ≈ 50% of `max_tokens`; 900 → ~450 thinking tokens,
   below many providers' 1,024 floor). The pair is:
   `reasoning: {"effort": "medium"}` + `max_tokens: 4000`. The
   structured-output schema is unaffected — reasoning happens before
   the JSON, and the relaxation ladder already catches providers that
   reject the parameter.
6. **A consistency test is what makes big fixtures sustainable.** At 18
   rows, eyeballs catch drift; at 70 rows × 4 weeks, they will not.
   Every invariant is mechanical: Σ per-app log rows = `apps[i].reaches`,
   Σ histogram = total reaches, log outcomes ↔ `opens`, log timestamps ↔
   histogram buckets, every `history` numeral ∈ `allNumerals`,
   `pastReviews` nil in every fixture, and saga history rows matching
   the sibling weeks they summarize. One test file keeps all 17
   fixtures honest forever.
7. **Cost is a non-issue.** Week 4's full document is ~7–9K input
   tokens. At Gemini Flash prices that is well under a tenth of a cent;
   at Claude Sonnet prices ~$0.03 per generation including a 2K
   thinking budget. The lab's per-card cost display already reports it.

## Options And Tradeoffs

### What carries the past into the current week's payload

| Option | Tokens (3 weeks) | Verdict |
|---|---|---|
| **Review cards: headline + noticing + ≤2 bullets** | ~240 | **Yes** — the user's "summary card + themes", realistic prose, redundancy guard included |
| Headline only (status quo `lastHeadline`, ×3) | ~60 | Too thin; themes are the counterpoint the user wants |
| Full past reviews (all five fields, verbatim) | ~600 | More style-imitation surface (0042's experience-following risk) for little added signal |
| Full past documents (logs + reflections) | ~18K | Re-derives what past reviews concluded; rejected in 0042 |

### How to author the volume

| Option | Verdict |
|---|---|
| **Hand-author everything; add a consistency test** | **Yes** — voice is the product; the test replaces eyeballs for arithmetic |
| Script-generate logs from a "beat sheet", hand-author reflections | Tempting at 280 rows, but generated filler rows read flat, and the log's texture (the 38s hesitations, the "no answer" rows) *is* content |
| Seeded-random generation | Explicitly against the repo's fixture doctrine (`DigestFixtures.swift` header) |

Hand-authoring 70 rows is an hour with a rhythm: anchor the day's 2–4
"moment" rows (the ones reflections reference), then fill routine rows
in each day's character. The consistency test catches every arithmetic
slip.

### Saga length

| Option | Verdict |
|---|---|
| **4 weeks (3 past + 1 showcase)** | **Yes** — matches the user's "last two or three weeks", lets threads arc (rise, persist, resolve), and week 4 inherits a full three-note memory by the time the chain reaches it |
| 2 weeks | Enough for the redundancy test (the steady pair already does this) but no trend narration |
| 8+ weeks | Authoring cost doubles for material the model would never see (0042 caps `pastReviews` at 3–4) |

### Reasoning default

| Option | Verdict |
|---|---|
| **On, `effort: "medium"`, `max_tokens: 4000`, lab toggle kept** | **Yes** — synthesis-shaped task, trivial cost, and the blind ratings will show if it flattens the voice |
| On at high effort | 80% of budget on thinking risks longer latency for a 200-word output; nothing in the ratings yet argues for it |
| Keep off (status quo) | Leaves the model summarizing an 8K-token week reflexively; contradicts the whole "give it room to think" premise |

A caution worth keeping visible: reasoning does not uniformly improve
summary quality (see External Research), and a review is closer to an
essay than a proof. The default flips; the A/B stays. If reasoning-on
cards rate *worse* on voice, the lab will say so within one session.

### Where week N+1's past reviews come from in a saga run

| Option | Verdict |
|---|---|
| **Chained: each model's own week-N output, rendered as note lines at run time** | **The mode** — this *is* the production loop (0042's diagram, run live); tests continuity and self-imitation drift for real; weeks run sequentially per model, models in parallel |
| **Memory off: no past-review layer at all** | **Kept as a toggle** — the ablation control; answers "does memory help?" and doubles as a fast path (weeks can parallelize) |
| Hand-baked `pastReviews` stored in the fixtures | Rejected — tests against prose no model wrote, freezes one imagined history, and diverges from production, where a `StoredReview` only exists after a generation |
| Chained across models (model A's output feeds model B) | Meaningless — no production analog, poisons every comparison |

Chained is the honest answer to "how will this look week over week":
after week 1 each model is living with its own past, exactly as it
would in production. The price is cross-model comparability — from
week 2 onward, models diverge in input — but that divergence is the
finding, not a confound: it shows how each model's memory loop
compounds. For controlled prompt A/Bs, run memory-off, or pin a
previously recorded arc (see open questions). The chained mode needs
one new pure function, `pastReviewNote(from: WeeklyReview, weekEnding:
String) -> String` — headline + noticing + up to two bullets, the
format 0042's `StoredReview.noteLine` must later match.

### How a saga arc gets rated

| Option | Verdict |
|---|---|
| **Per-card flow as today, ordered week 1→4 within each model, plus one per-arc rating at the end of each arc** | **Yes** — the rater *experiences* the progression, then answers the arc question while it is fresh |
| Only per-arc ratings (skip per-card) | Loses the per-week axes (Grounded, Voice) that catch regressions the arc view hides |
| Interleave weeks across models (all week 1s, then all week 2s) | Destroys the progression experience the mode exists to create |

The per-arc rating is one 1–5 score, **Arc**: *"Read in order, do the
four reviews progress — continuity narrated, reversals called out, no
rediscoveries?"* — plus the existing free-text note. Ratings export
gains `weekName` and `arcScore` columns.

### Where the saga sits in the fixture list

Keep the existing 13 fixtures untouched — they test edge cases the saga
does not. The saga appends four names, and the lab picker gains display
sections ("Freeform", "Saga", "Structured", "Adversarial") so 17 names
stay navigable.

## Recommendation

Build in four steps, each independently landable:

1. **Digest fields + document layer** (pull forward from 0042, fixture
   side only): `history: [String]?`, `pastReviews: [String]?`,
   `trendNotes: [String]?` on `WeeklyDigest`, all optional, all feeding
   `allNumerals`; `DigestDocument` renders `## History` (table + "What
   your past reviews said") between Numbers and the log. `RealWeekDigest`
   keeps passing `nil` — production population is 0042's work.
2. **The consistency test**, before the big fixtures exist, so they are
   born checked. Run it over all current fixtures too; fix or annotate
   the ones that fail (the freeform family's partial logs get completed
   to their Numbers, or their Numbers reduced to their logs — completing
   is better, see finding 1).
3. **The saga**, authored oldest-first with the lab in the loop:
   - `saga-week-1` (ending Jun 28): the setup. The deliverable ("the
     hendricks report" is taken; give this persona their own — say a
     grant application) first appears in Reddit answers; sleep is fine;
     Sunday-night ritual established. `firstWeek: false`, thin history.
   - `saga-week-2` (Jul 5): escalation. Deadline answers spread to a
     second app; first after-midnight cluster; one history row
     (week 1's totals).
   - `saga-week-3` (Jul 12): the turn. Deadline passes mid-week — the
     excuse vanishes from answers Thursday onward but the reaches do
     not fall; the model has never seen that shape.
   - `saga-week-4` (Jul 19): the showcase. Complete 70-row log, 8
     reflections spanning one-liners to a 1,500-char essay, 3 history
     rows + trend notes ("your reaches have risen three weeks in a
     row"), a week whose data *contradicts* the thread any competent
     week-3 review will have noticed (so continuity narration gets
     tested against live memory), and material for every 0045 card
     type (peak hour, walk-away wins, a quotable line, an
     archetype-worthy pattern). No `pastReviews` in the file — those
     arrive chained, at run time.
4. **Reasoning defaults**: `allowReasoning` → `true` in `ModelLabView`;
   `generate` sends `reasoning: {"effort": "medium"}` when allowed
   (instead of merely omitting the disable), `max_tokens` → 4,000; the
   relaxation ladder gains the "drop reasoning" rung it already has,
   now exercised from the other direction.
5. **The saga run in the lab.** The fixture picker gains a "Saga — all
   four weeks" entry. Selecting it changes the run shape from
   `models × 1 digest` to `models × 4 weeks`:

   - **Run.** For each selected model, weeks execute in order 1→4
     (sequential because chained memory depends on the prior week's
     output); different models run concurrently, as today. The
     template floor rides along as a fifth anonymous arc. Progress
     reads "Asking 3 models × 4 weeks…" with a per-job tick. A failed
     week does not sink the arc: the card shows the error (as lab
     cards already do) and the `TemplateWriter`'s review for that week
     stands in as the memory slot, marked as such — deterministic,
     lint-clean, and the arc keeps its length.
   - **Memory.** Chained, always: before week N+1 runs, the model's
     week-N review is rendered by `pastReviewNote` and prepended to
     that model's accumulated notes (week 2 sees [own W1]; week 3
     [own W2, W1]; week 4 [own W3, W2, W1]). The fixtures carry no
     past reviews to fall back on — a "Memory off" toggle instead
     omits the layer entirely, as the ablation control.
   - **Rate.** Cards present blind, grouped by anonymous model, weeks
     in order — swipe through Model A's week 1→4, answer the one Arc
     question, continue to Model B. Per-card axes unchanged.
   - **Reveal.** The revealed screen becomes a vertical list of named
     models, each row a horizontally paged carousel of its four weeks
     (reusing `ReviewCardBody`), with the week strip above each page —
     the stitched feed: the whole saga, every model, one screen.

   ```mermaid
   sequenceDiagram
     participant Lab as ModelLabView (saga run)
     participant M as Model (one of N, concurrent)
     Note over Lab: chained memory — fixtures store no past reviews
     Lab->>M: week 1 doc (no pastReviews: nothing generated yet)
     M-->>Lab: review W1
     Lab->>Lab: pastReviewNote(W1)
     Lab->>M: week 2 doc (past: own W1)
     M-->>Lab: review W2
     Lab->>M: week 3 doc (past: own W2, W1)
     M-->>Lab: review W3
     Lab->>M: week 4 doc (past: own W3, W2, W1)
     M-->>Lab: review W4
     Note over Lab: 4 cards → one swipeable arc,<br/>rated per-card + one Arc score
   ```

```mermaid
sequenceDiagram
  participant A as Author
  participant F as saga-week-N.json
  participant Lab as Review Lab (saga run)
  A->>F: write log + reflections + history rows only
  Note over F: no pastReviews field — ever
  Note over F: DigestFixtureConsistencyTests must pass
  A->>Lab: chained run, weeks 1→N
  Lab-->>A: arcs — memory was generated live
  A->>F: tune the week if its reviews fall flat
```

The saga's threads, across the four weeks:

```mermaid
flowchart LR
  subgraph W1 [week 1 · Jun 28]
    a1["grant app:<br/>first mentions"] ~~~ b1["sleep: fine"] ~~~ c1["sunday ritual:<br/>established"]
  end
  subgraph W2 [week 2 · Jul 5]
    a2["spreads to<br/>second app"] ~~~ b2["first midnight<br/>cluster"] ~~~ c2["ritual holds"]
  end
  subgraph W3 [week 3 · Jul 12]
    a3["deadline passes;<br/>excuse vanishes,<br/>reaches don't"] ~~~ b3["spiral deepens"] ~~~ c3["ritual holds"]
  end
  subgraph W4 [week 4 · Jul 19]
    a4["aimless reaches<br/>seek a new reason"] ~~~ b4["one early night,<br/>self-noticed"] ~~~ c4["ritual questioned<br/>in their own words"]
  end
  W1 --> W2 --> W3 --> W4
```

## Example Code

The consistency test — the piece that makes everything else safe to
author at volume:

```swift
/// Every fixture must be internally coherent (0046): the qualitative
/// layers are presented to the model as complete, so their arithmetic
/// must agree with the Numbers block exactly.
final class DigestFixtureConsistencyTests: XCTestCase {
    func testAllFixturesAreCoherent() throws {
        for (name, digest) in try DigestFixtures.all() {
            guard let log = digest.reachLog else { continue }
            let rows = log.map(LogRow.parse)   // "Mon | 8:12am | Reddit | … | opened"

            // One row per counted reach, per app and in total.
            XCTAssertEqual(rows.count, digest.totalReaches, name)
            for app in digest.apps {
                XCTAssertEqual(rows.filter { $0.app == app.app }.count,
                               app.reaches, "\(name): \(app.app)")
                XCTAssertEqual(rows.filter { $0.app == app.app && $0.opened }.count,
                               app.opens, "\(name): \(app.app) opens")
            }
            // The histogram is the log, bucketed.
            XCTAssertEqual(rows.histogram24, digest.hourHistogram, name)
            // Fixtures never carry past reviews — that layer is always
            // generated at run time (0046).
            XCTAssertNil(digest.pastReviews, name)
            // History rows stay inside the lint's numeral set, and saga
            // history rows must match the sibling week they summarize.
            let allowed = digest.allNumerals
            for line in digest.history ?? [] {
                XCTAssertTrue(Set(line.numerals).isSubset(of: allowed), name)
            }
        }
        // Cross-fixture: saga-week-N's history rows quote the exact totals
        // of saga-week-(N-1)...(1).
        try assertSagaHistoryMatchesSiblings()
    }
}
```

The reasoning change in `OpenRouterClient.generate`:

```swift
// 0046 — reasoning defaults on: the review is a synthesis over ~8K
// tokens of logs, transcripts and history, which is what a thinking
// budget is for. Effort derives its budget from max_tokens (medium
// ≈ half), so the output cap rises with it; the JSON answer itself
// is unchanged and still schema-bound.
"max_tokens": 4000,
...
body["reasoning"] = allowReasoning ? ["effort": "medium"]
                                   : ["enabled": false]
```

The chained-memory injection in the lab's saga run — fixtures stay
pure; the past-review layer exists only in memory, per model:

```swift
/// One model's saga arc (0046). Weeks run in order; each generated
/// review becomes the next week's memory, exactly as production's
/// StoredReview loop will work. Fixtures carry no pastReviews — the
/// notes below are the only source, and they are always model output.
var notes: [String] = []
for (weekEnding, fixture) in sagaWeeks {
    var digest = fixture
    digest.pastReviews = notes.isEmpty || memoryOff ? nil : notes
    let gen = try await client.generate(digest: digest, ...)
    notes.insert(pastReviewNote(from: gen.review, weekEnding: weekEnding),
                 at: 0)   // newest first, capped at 3 (0042)
}
```

with `pastReviewNote` rendering the note format 0042's
`StoredReview.noteLine` must later match — for example, from a real
week-3 card:

```text
Jul 12: "The application went out Thursday. The reaches stayed."
Noticed: once the deadline passed, your answers stopped naming a
reason at all. Changed: Reddit fell to 12 reaches, down from 19
last week.
```

## Risks And Open Questions

- **Self-imitation, now testable.** Feeding three real generated cards
  back is exactly the experience-following risk 0042 flagged. The saga
  makes it measurable per model: rate week 4's Fresh axis against that
  model's own weeks 1–3. If drift shows, cap the chained notes at 2 —
  a one-constant change in the lab, not a fixture edit.
- **Does reasoning flatten the voice?** The strongest external caveat:
  reasoning does not uniformly improve summarization, and deadpan is
  fragile. The blind ratings decide; the toggle stays either way.
- **Fixture drift from production shape.** The saga bakes in assumptions
  (8-session cap, note format) that 0042's builder must later match.
  Mitigation: the note format is defined once in this doc and 0042's
  `StoredReview.noteLine` should render exactly it.
- **Authoring cost.** Four coherent weeks with 280 log rows and 32
  reflections is real writing time (~a day). The lab-in-the-loop
  ordering amortizes it: each week is useful the moment it exists.
- **Open: should `ReflectionSelector.maxSessions` rise?** With reasoning
  on and tokens cheap, 8 sessions may be the binding constraint on
  richness. A lab A/B (8 vs 12) on `saga-week-4` would answer it; if 12
  wins, that is a one-constant change plus a fixture edit.
- **Open: do the past reviews need dates or ordinals in-row?** "For the
  third week running" requires either a trend note (0042's answer,
  adopted here) or ordinal-free phrasing. The consistency test enforces
  that whatever numerals appear are quotable.
- **Saga runs are slower and chattier.** Four sequential calls per
  model (chained memory forbids intra-model parallelism) puts a
  reasoning-on saga at roughly 2–4 minutes wall clock for three models,
  and 16 generations per session instead of 4. Cost stays under ~$0.60
  even on the priciest lab model; the progress ticker and per-week
  failure containment keep it tolerable. If it drags, memory-off mode
  can parallelize weeks as a fast path.
- **Rating fatigue.** 16 blind cards + 4 arc questions is a longer
  session than today's 4 cards. Mitigation: the existing Skip control
  works per card, and skipping straight to an arc's last week before
  the Arc question is legitimate skimming.
- **Chained divergence complicates attribution.** A weak week 4 may be
  downstream of the model's own weak week 2, not of the prompt. That
  is realistic (production has the same property), but it means prompt
  A/Bs want controlled inputs. Memory-off is the clean control; if a
  memory-*on* controlled comparison proves necessary, the natural
  extension is **pinning a recorded arc** — persist one saga run's
  generated notes and replay them as frozen inputs for every candidate
  prompt. Open question below; not built until needed.
- **Open: does 0045's card manifest change what a "showcase" week needs?**
  If the card composer gates cards on thresholds (e.g. ≥3 walk-aways for
  a resistance card), week 4's numbers should be tuned to clear them.
  Coordinate when 0045 lands its `CardComposer` constants.
- **Open: pinned arcs for reproducible memory-on A/Bs.** Chained runs
  are non-deterministic by nature. If prompt iteration needs a frozen
  memory, add "save this arc's notes" to the reveal screen and a
  "replay pinned arc" source in setup. Deferred until the need is felt
  in practice.

## Implementation Checklist

**Digest and document (fixture-side pull-forward of 0042)**
- [x] `WeeklyDigest` gains `history: [String]?`, `pastReviews: [String]?`, `trendNotes: [String]?`; all optional, all unioned into `allNumerals`; `numbersOnly` strips `history`/`pastReviews` but keeps `trendNotes` in the Numbers block
- [x] `DigestDocument` renders `## History` (table + "What your past reviews said:" list) between Numbers and the reach log
- [x] `PayloadPreview` in the lab shows the new layer (free via `DigestDocument`)

**Consistency test**
- [x] `DigestFixtureConsistencyTests`: log-count/app-count/opens/histogram invariants; numeral-subset checks for history rows; `pastReviews` asserted nil in every fixture; saga history rows cross-checked against sibling fixtures' totals
- [x] Bring the existing freeform family up to coherence (complete their logs to their Numbers)

**The saga** (fixtures carry only their own week — never `pastReviews`)
- [x] `saga-week-1.json` — setup week (ending 2026-06-28), full log, 8 reflections, coherent
- [x] `saga-week-2.json` — escalation (Jul 5), first history row (week 1's totals)
- [x] `saga-week-3.json` — the turn (Jul 12), 2 history rows
- [x] `saga-week-4.json` — showcase (Jul 19), ~70-row log, 3 history rows, trend notes, data that contradicts the thread week 3's review will have noticed, material for every 0045 card type
- [ ] Chained lab runs after each week is authored, to tune weeks whose reviews fall flat
- [x] `DigestFixtures.names` gains the four; lab picker gains section grouping

**Lab: the saga run**
- [x] `pastReviewNote(from: WeeklyReview, weekEnding: String) -> String` — pure, tested, the format 0042's future `StoredReview.noteLine` must match
- [x] Fixture picker gains "Saga — all four weeks"; run shape becomes models × 4 weeks, weeks sequential per model, models concurrent, template floor included
- [x] Chained memory: each model's generated reviews accumulate as notes (newest first, capped at 3) and inject into the next week's digest; "Memory off" toggle omits the layer; failed week's memory slot filled by the `TemplateWriter` review, marked as such
- [x] Progress UI: per-job ticker ("model 2 of 3 · week 3 of 4")
- [x] Rating flow: cards grouped by anonymous model in week order; one Arc score (1–5) per model after its week 4
- [x] Reveal: per-model horizontal carousel of the four weeks (reuse `ReviewCardBody` + week strip), models stacked vertically
- [x] Ratings export gains `weekName`, `memoryMode`, and `arcScore` columns

**Reasoning defaults**
- [x] `ModelLabView.allowReasoning` defaults `true`
- [x] `OpenRouterClient.generate`: `reasoning: {"effort": "medium"}` when allowed, `max_tokens: 4000`; relaxation ladder unchanged
- [x] Lab cards surface reasoning-token counts where OpenRouter reports them (cost display already handles `usage.cost`)

**Prompt**
- [x] `review-prompt-v6.txt` lands per 0042 (continuity rules) so the saga's past-review layer is actually used; the saga is its test bed

## Validation Checklist

- [x] `DigestFixtureConsistencyTests` passes for all 17 fixtures (test)
- [x] `saga-week-4`'s rendered document stays under ~10K input tokens (measured in the lab's payload preview)
- [ ] Week 4 generation quotes a trend note verbatim, no invented counts (lint + manual)
- [ ] Week 4 calls out the reversal of the thread its own week-3 review noticed, as changed rather than restated (lab, manual)
- [ ] Week 4's review does not reuse phrasing from the same model's weeks 1–3 output (blind Fresh rating)
- [ ] Reasoning on-vs-off A/B on `saga-week-4` across ≥3 models: reasoning-on cards rate ≥ reasoning-off on Grounded and Noticing without losing Voice (lab session)
- [ ] Reasoning-on runs succeed across providers that reject reasoning control (relaxation ladder observed working)
- [ ] Per-generation cost with reasoning stays under $0.05 on the priciest lab model (lab cost display)
- [ ] A 0045-style card manifest (when it lands) finds material for every card type in `saga-week-4`
- [ ] A chained saga run completes for 3 models with one deliberately failing week; the arc renders 3 good cards + 1 error card and the next week's memory slot used the marked template stand-in (lab, manual)
- [ ] Chained week 4 documents contain the model's own week-3 headline, verified in the payload preview / request log (lab, manual)
- [ ] Memory-on vs memory-off A/B on one model: memory-on arcs score higher on Arc without losing per-card Fresh (lab session)
- [x] `pastReviewNote` output round-trips: a note it renders passes the fixture numeral-subset check against the digest it will ride in (test)

## References

- [0042 — History Layer And Review Memory](0042_%5B_%5D_HISTORY_LAYER_AND_REVIEW_MEMORY.md) — the digest fields and continuity prompt this pulls forward
- 0045 — Wrapped Weekly Review Cards (`claude/weekly-review-shareable-cards-79dbb9`) — the consumer deck the showcase week feeds
- [0041 — Reflection Log In The Digest](0041_%5B_%5D_REFLECTION_LOG_IN_THE_DIGEST.md) — the layered document and selector caps
- [0040 — OpenRouter Review Quality Lab](0040_%5B_%5D_OPENROUTER_REVIEW_QUALITY_LAB.md) — fixture doctrine, lab, relaxation ladder
- [0038 — AI Weekly Reviews](0038_%5B_%5D_AI_WEEKLY_REVIEWS.md) — grounding doctrine, evidence floor
- [OpenRouter — reasoning tokens](https://openrouter.ai/docs/guides/best-practices/reasoning-tokens) · [long-context reasoning self-improvement](https://arxiv.org/pdf/2411.08147) · [LLM thematic analysis](https://www.diva-portal.org/smash/get/diva2:1939104/FULLTEXT02) · [reasoning for abstractive summarization (mixed results)](https://arxiv.org/pdf/2512.03503)
