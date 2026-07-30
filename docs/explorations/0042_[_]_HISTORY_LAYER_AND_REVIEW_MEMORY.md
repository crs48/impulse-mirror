# History Layer And Review Memory

> **Superseded by [0055](0055_%5B_%5D_FINDING_REMNANTS_BY_METHOD.md) (July
> 2026).** All three fields this doc adds — `history`, `trendNotes`, and
> `pastReviews` — are deleted. None ever had a production writer: they were
> set only by the lab's chained saga run and by fixtures, so the "production
> memory loop" described here was never wired. What survives is
> `lastHeadline`, the one crumb of the past the digest still carries. The
> multi-week idea is not rejected on its merits; it was scaffolding sitting in
> the persisted schema for a loop nobody built, and 0055's rule is that a
> field with no live writer does not get to wait there.

## Problem Statement

The digest is a one-week window. The model sees this week's counts, this
week's log, this week's answers, and exactly two crumbs of the past: the
pre-formatted "up from 17 last week" comparisons and one `lastHeadline`.
The user wants two things that window cannot deliver:

1. **Trends** — how things change week to week, month to month, eventually
   year to year. "Third quiet week in a row" and "Reddit has been shrinking
   all month" are currently unsayable.
2. **Non-redundancy** — the review should know what *past reviews already
   said*, so week 40 doesn't rediscover the same late-night Instagram
   observation with the same delighted tone as week 4.

And, as the user put it, it comes down to starting with the data: neither
is a prompt problem. The payload has no history in it.

## Executive Summary

Two different kinds of history are missing, with two different sources, and
one design serves both.

**Numeric history is computable, today, from data we already keep.**
`Attempt` rows persist indefinitely, and the mirror already renders an
84-day heatmap from them — multi-week aggregation is established, cheap,
on-device work. A **history table** (one row per week: reaches, opens, top
app; ~15 tokens each) puts a year of trend substance in ~800 tokens.
Monthly rollups compress further as data ages. Nothing new is collected;
this is `MirrorStats.dailySeries` generalized one level up.

**Thematic history is NOT computable — and the reviews themselves are the
fix.** After the freeform pivot there is no taxonomy, so "tiredness has
been the theme all month" cannot be computed from rows; themes only ever
existed in the model's own past outputs. The move, borrowed from agent
memory design where it is standard practice (rolling summaries as
persistent memory): **store each review, and feed the last few back as the
model's own session notes.** One structure then solves both asks —
past reviews are simultaneously the *theme trend line* and the
*redundancy guard*.

The document (0041) grows a fourth layer:

```markdown
## History
| week of | reaches | opened | top app |
|---|---|---|---|
| Jun 28 | 61 | 48 | Instagram |
| Jul 5  | 55 | 44 | Instagram |
| Jul 12 | 43 | 31 | Reddit |

What your past reviews said:
- Jul 12: "Reddit put up a fight this week." Noticed: the report keeps
  starring in your Reddit answers.
- Jul 5: "A louder week, mostly after 10pm." Noticed: you say just for a
  second on three different apps.
```

**The prompt reframe that makes redundancy a feature:** the failure mode
isn't mentioning the same pattern twice — it's *rediscovering* it. v6 tells
the model: if a past-review thread is still true, **narrate the continuity**
("still", "again", "for the third week running" are earned words now); if
it broke, that reversal is the most interesting thing in the week. A weekly
product's best sentences are exactly these ("the report is gone from your
answers for the first time in a month") and they are impossible without
this layer.

**The one genuinely new piece of infrastructure:** a `StoredReview`
SwiftData model — which 0038 Stage 3 already called for anyway. `lastHeadline`
came from nowhere until now; this is where it comes from.

```mermaid
flowchart LR
  A["Attempt rows<br/>(kept forever)"] -->|"on-device rollup"| H["History table<br/>weeks → months"]
  R["StoredReview rows<br/>(new, 0038 Stage 3)"] -->|"last 3-4"| P["Past-review notes"]
  H & P --> D["## History layer<br/>in the 0041 document"]
  D --> M["Model"]
  M -->|"this week's review"| R
```

That loop — reviews feeding future reviews — is the design. The model gets
a memory without us building retrieval, embeddings, or theme taxonomies:
the compression step is the review itself, which something already writes
carefully every week.

## Current State In The Repository

### What exists

- **The raw material is all there.**
  [`Attempt`](../../AttentionMirror/Model/Attempt.swift) rows are never
  pruned; [`MirrorStats.dailySeries`](../../AttentionMirror/Mirror/MirrorStats.swift)
  already aggregates 84 days for the heatmap, and `weekOverWeek` (line 111)
  already computes the one-week-back comparison with its `hasFullPriorWeek`
  honesty flag. Extending to N weeks is the same O(rows) pass.
- **The document has a place for it.**
  [`DigestDocument`](../../AttentionMirror/Review/DigestDocument.swift)
  renders ordered markdown sections; a `## History` section slots between
  the Numbers block and the reach log (context before detail).
- **The lint mechanism extends mechanically.**
  [`WeeklyDigest.allNumerals`](../../AttentionMirror/Review/WeeklyDigest.swift)
  already unions numerals from every layer; history rows join the same set,
  so "43 reaches, down from 55 the week before, your third decline in a
  row" stays mechanically checkable except the counted "third" — which is
  why the ordinal should be *in the row data*, see below.
- **A slot already anticipates this.** `lastHeadline` (0040) is the
  degenerate single-row version of the past-review layer, and
  `RealWeekDigest` currently hardcodes it `nil` with a comment pointing at
  exactly this gap.

### What does not exist

- **No stored reviews.** There is no `WeeklyReview`/`StoredReview` SwiftData
  model; lab output goes to `LabRating` (scores, not text) and the screen.
  0038 Stage 3 specified the model; it was never built. **Everything
  thematic hangs on this.**
- **No multi-week rollup function.** `MirrorStats` stops at
  `weekOverWeek`.
- **No fixture representation of history**, so the lab cannot yet test any
  of it.

## External Research

- **Rolling summaries as memory are the standard pattern** in agent design:
  compress older context into a summary that rides along with new input
  ([LangMem conceptual guide](https://langchain-ai.github.io/langmem/concepts/conceptual_guide/),
  [survey of context engineering](https://arxiv.org/pdf/2507.13334)). Our
  variant is stronger than the generic one because the "summary" is a
  document a human already curates for quality weekly — the review *is* the
  compression.
- **Episodic memory** (what happened + what was concluded, timestamped) is
  argued to be the missing piece for long-horizon agents
  ([position paper](https://arxiv.org/pdf/2502.06975)); a dated list of
  past headline+noticing pairs is precisely an episodic store, minus any
  retrieval machinery we don't need at N=52 rows.
- **A caution from the same literature:** experience-following behavior —
  agents over-imitating their own past outputs
  ([empirical study](https://arxiv.org/pdf/2505.16067)). Fed its own last
  four reviews, a model will drift toward writing the same review. This is
  the real risk of the whole design and the reason past reviews must be
  framed as *what is already known* (do not restate) rather than as style
  examples. The freshness rules and the steady-pair fixtures exist to
  catch exactly this.
- 0037's statistics warnings still bind: week-over-week noise is not a
  trend. Three points make a line worth mentioning; two make small talk.

## Key Findings

1. **Two histories, two sources.** Numeric history: recompute from
   `Attempt` rows at build time, store nothing. Thematic history: cannot be
   recomputed, must be stored — and the review itself is the natural unit
   of storage.
2. **The review loop is the memory architecture.** Store review → feed
   back last 3–4 → model narrates continuity and change → store that. No
   embeddings, no retrieval, no theme taxonomy. At one row a week, even
   five years is trivial context.
3. **Trend claims need their evidence in-row.** "Your third decline in a
   row" involves counting across rows — arithmetic we forbid. Fix: the
   builder pre-computes streaks and records ("third straight decline",
   "quietest week since March") as **trend notes**, pre-formatted strings
   like the comparisons, so the model quotes rather than counts. Same
   pattern that already works.
4. **Months are a rollup, not a new system.** Weeks 1–12 ride as weekly
   rows; older history compresses to monthly rows ("May: 210 reaches over
   31 days, top app Reddit"). Year view is the same move again later. The
   *shape* of the table never changes, only the granularity of old rows.
5. **Redundancy inverts into continuity.** With past reviews visible,
   repeating a theme stops being a bug and becomes trackable narrative —
   *if* the prompt demands the delta ("still", "no longer", "for the third
   week") instead of a restatement.
6. **The lab can test all of it with fixtures alone**: history + past
   reviews are just two more optional pre-rendered arrays, and the steady
   pair becomes a genuine longitudinal test (run week 1, store its output,
   hand-roll it into week 2's fixture).

## Options And Tradeoffs

### What carries numeric history

| Option | Tokens (1 yr) | Verdict |
|---|---|---|
| **Weekly rows ≤12 weeks + monthly rollups beyond** | ~400 | **Yes** — recency in detail, age in outline |
| All weekly rows forever | ~800/yr | Fine for years 1–2, needless by year 3 |
| Only pre-formatted trend sentences, no table | ~100 | Too pre-chewed; kills the model's ability to notice unanticipated shapes |
| Full daily series | ~5K/yr | The reach log already covers "recent detail"; days beyond a week are noise |

### What carries thematic history

| Option | Verdict |
|---|---|
| **Stored reviews, last 3–4 fed back (headline + noticing + changed/steady)** | **Yes** — cheap, curated, doubles as the redundancy guard |
| Re-send prior weeks' reflections | 4× token growth, re-derives what a past review already concluded, still no memory of what was *said* |
| On-device theme extraction (NLP keywords over answers) | Rebuilding the taxonomy we just deleted, worse |
| A second model call to summarize the archive | Cost + a new failure mode to produce what stored reviews already are |

### How far back do past reviews go

Last 3–4 in full (headline + noticing, ~40 tokens each). Beyond that,
nothing — deliberately. Old observations that still matter will have been
re-observed since; old ones that stopped mattering shouldn't steer week 40.
If a "greatest hits" memory proves needed later (a thread that returns
after months), that is a *records* row in the history table, not more
review text.

### Where the trend notes live

In the Numbers block (`trendNotes: [String]`), not the History section —
they are digest-grade quantitative claims ("quietest week since March"),
pre-verified by the builder, and belong under the same authority as the
comparisons.

## Recommendation

Build in this order — each step is independently shippable to the lab:

1. **`StoredReview` SwiftData model** (0038 Stage 3, finally): weekEnding,
   headline, changed, steady, noticing, promptVersion, model/tier,
   createdAt. The lab writes one on every real-week run (DEBUG); production
   writes one per generated review. `lastHeadline` starts reading from it.
2. **Digest fields:** `history: [String]?` (pre-rendered table rows),
   `pastReviews: [String]?` (pre-rendered note lines), `trendNotes:
   [String]?` inside the Numbers block. All optional; all feed
   `allNumerals`.
3. **`HistoryRollup`** in the Review module: weekly totals for the last 12
   weeks, monthly rollups beyond, streak/record detection producing the
   pre-formatted trend notes. Pure function over `[Attempt]`, tested like
   `MirrorStats`.
4. **`DigestDocument`**: render `## History` (table + past-review notes)
   between Numbers and the reach log.
5. **Prompt v6** on v5: the continuity rules.
6. **Fixtures:** history + past reviews for the freeform family; a new
   `trend-week` fixture (12 weeks of decline, a broken streak, a stale
   past-review thread the week contradicts); the steady pair gains real
   past-review notes so redundancy testing becomes longitudinal.

```mermaid
sequenceDiagram
  participant B as Builder (Sunday)
  participant S as StoredReview (SwiftData)
  participant D as Document
  participant M as Model
  B->>B: HistoryRollup(attempts) → rows + trend notes
  B->>S: fetch last 4 reviews
  S-->>B: headlines + noticings
  B->>D: digest + history + pastReviews
  D->>M: five-layer document
  M-->>B: this week's review
  B->>S: store it (next week's memory)
```

### The v6 continuity rules (the deliverable)

```text
The past, and how to use it.
- The History table is real data; quote its numbers verbatim, like the
  Numbers block. The trend notes are already verified; use them as
  written. Never count across rows yourself.
- "What your past reviews said" is what this person has already been told.
  Do not rediscover it. If a thread from there is still true this week,
  say it is still true, in new words; "still", "again", and "for the
  third week" are earned. If a thread broke, that reversal is likely the
  most interesting thing you have.
- Past reviews are notes, not a style guide. Do not reuse their phrasing
  or their jokes. Write this week's review, informed by them, not a
  remix of them.
```

## Example Code

**The rollup** — pure, testable, the only new computation:

```swift
/// Multi-week history for the digest (0042): weekly rows for the recent
/// past, monthly rollups beyond, and pre-formatted trend notes so the model
/// quotes streaks and records instead of counting across rows. Pure over
/// [Attempt]; the counting boundary is the caller's job (MirrorStats.reaches).
enum HistoryRollup {
    struct Week { let start: Date; let reaches: Int; let opens: Int; let topApp: String? }

    static let weeklyRowLimit = 12

    static func weeks(_ reaches: [Attempt], now: Date, cal: Calendar) -> [Week] { ... }

    /// "week of Jul 12 | 43 | 31 | Reddit" — table rows, oldest first.
    static func historyRows(_ weeks: [Week], monthlyBeyond: Int = weeklyRowLimit) -> [String] { ... }

    /// The claims that involve counting across rows, pre-verified here so the
    /// model never does the counting: streaks, records, firsts.
    /// "Your reaches have fallen three weeks in a row."
    /// "Your quietest week since March."
    static func trendNotes(_ weeks: [Week], cal: Calendar) -> [String] { ... }
}
```

**The stored review and its note line:**

```swift
/// One generated review, kept (0042, finally doing 0038 Stage 3). Next
/// week's memory: the last few become the "what your past reviews said"
/// notes, which is both the theme trend line and the redundancy guard.
@Model
final class StoredReview {
    @Attribute(.unique) var id: UUID
    var weekEnding: String
    var headline: String
    var changed: [String]
    var steady: [String]
    var noticing: String
    var promptVersion: String
    var writer: String          // model id / "template" / later "pcc"
    var createdAt: Date
    // init omitted

    /// "Jul 12: \"Reddit put up a fight this week.\" Noticed: the report
    /// keeps starring in your Reddit answers."
    var noteLine: String { ... }
}
```

**Document layer** (unchanged pattern):

```swift
if let history = digest.history, !history.isEmpty {
    doc += "\n## History\n| week of | reaches | opened | top app |\n|---|---|---|---|\n"
    doc += history.map { "| \($0) |" }.joined(separator: "\n") + "\n"
    if let past = digest.pastReviews, !past.isEmpty {
        doc += "\nWhat your past reviews said:\n"
        doc += past.map { "- \($0)" }.joined(separator: "\n") + "\n"
    }
}
```

## Risks And Open Questions

- **Self-imitation is the big one.** Fed its own last four outputs, a model
  drifts toward writing them again (documented experience-following
  behavior). Mitigations: the "notes, not a style guide" rule, feeding
  headline+noticing only (not full prose), and the longitudinal steady-pair
  fixtures where week 2's rating explicitly scores Fresh against week 1's
  actual output. If drift persists, drop past reviews to 2.
- **Trend honesty at small n.** Week-over-week wiggle is not a trend
  (0037). The trend-note generator is the gate: no streak note under 3
  weeks, no record note without ≥8 weeks of history. The model can only
  quote notes that cleared the bar.
- **Cold start.** Weeks 1–3 have little history and no past reviews; the
  layers simply render empty, and `firstWeek` already covers week 1. The
  builder must not fabricate a table from partial weeks (`hasFullPriorWeek`
  discipline extends to every row).
- **Stored reviews are user data too.** They summarize the user's own
  patterns and quote their words; they live in SwiftData like everything
  else and ride the same consent: they only ever *leave* the device inside
  a digest the user opted into. Sensitive-app content never entered them
  (upstream exclusions).
- **A revoked/regretted review.** If the user deletes their data, stored
  reviews must delete with it (they are derived data). Wire into the same
  wipe path as attempts.
- **Open: does the model use the history table, or just the trend notes?**
  If lab A/Bs show the table itself never earns a sentence beyond the
  notes, drop the table and keep notes + past reviews — ~300 tokens saved
  and one less thing to render. The `trend-week` fixture exists to answer
  this.
- **Open: month/year review products.** Monthly rollups in the weekly
  digest are not a monthly *review*. A dedicated "your month" or "year in
  review" generation is a different prompt over the same layers — natural
  later work, out of scope here.

## Implementation Checklist

**Storage (the prerequisite)**
- [ ] `StoredReview` SwiftData model; register in `AppDatabase` schema
- [ ] Lab writes a `StoredReview` after every real-week run (DEBUG); reveal screen marks which card was stored (the rated winner or the only success)
- [ ] Wire deletion into the existing data-wipe path
- [ ] `RealWeekDigest.lastHeadline` reads the most recent `StoredReview`

**Rollup and digest**
- [ ] `HistoryRollup.weeks` / `historyRows` (12 weekly + monthly beyond) / `trendNotes` (streaks ≥3, records ≥8 weeks)
- [ ] Unit tests: rollup math, month compression, streak gates, empty/cold-start behavior
- [ ] `WeeklyDigest` gains `history`, `pastReviews`, `trendNotes` (all optional, all in `allNumerals`)
- [ ] `DigestDocument` renders `## History` + past-review notes between Numbers and the reach log
- [ ] `RealWeekDigest` populates all three from attempts + stored reviews

**Prompt and fixtures**
- [ ] `review-prompt-v6.txt`: v5 + the past-and-how-to-use-it rules; tests pin "still true", "notes, not a style guide", never-count-across-rows
- [ ] Freeform fixtures gain `history` + `pastReviews`
- [ ] New `trend-week` fixture: 12-week decline, one broken streak, one stale past-review thread the week contradicts
- [ ] Steady pair: week 2's `pastReviews` carries week 1's actual lab output (hand-rolled once)
- [ ] Lab: layer toggle for history (extends the 0041 A/B set)

## Validation Checklist

- [ ] Rollup produces correct weekly totals against a seeded fixture of attempts (test)
- [ ] No streak note below 3 weeks; no record note below 8 weeks of history (test)
- [ ] Cold start: weeks 1–3 render valid documents with empty/absent history layers (test)
- [ ] Every numeral in history rows, trend notes, and past-review lines is in `allNumerals` (test)
- [ ] `trend-week`: generated review mentions the streak using the note's numbers, no invented counts (lab, lint + manual)
- [ ] `trend-week`: the contradicted past-review thread is called out as changed, not restated (lab)
- [ ] Steady pair with real past reviews: week 2's review does not reuse week 1's phrasing (blind Fresh rating)
- [ ] A `StoredReview` row appears after a real-week lab run and its headline shows up in the next run's document
- [ ] Data wipe removes stored reviews (test)
- [ ] History layer costs ≤600 input tokens on a 1-year synthetic history (measured)

## References

- [0041 — Reflection Log In The Digest](0041_%5B_%5D_REFLECTION_LOG_IN_THE_DIGEST.md) — the document this adds a layer to
- [0040 — OpenRouter Review Quality Lab](0040_%5B_%5D_OPENROUTER_REVIEW_QUALITY_LAB.md) — `lastHeadline`, the repetition failure mode
- [0038 — AI Weekly Reviews](0038_%5B_%5D_AI_WEEKLY_REVIEWS.md) — Stage 3's stored-review model, now load-bearing
- [0037 — Insights From The Data We Already Have](0037_%5B_%5D_INSIGHTS_FROM_THE_DATA_WE_ALREADY_HAVE.md) — trend-honesty discipline
- [LangMem — long-term memory concepts](https://langchain-ai.github.io/langmem/concepts/conceptual_guide/) · [context engineering survey](https://arxiv.org/pdf/2507.13334) · [episodic memory position paper](https://arxiv.org/pdf/2502.06975) · [experience-following behavior](https://arxiv.org/pdf/2505.16067)
