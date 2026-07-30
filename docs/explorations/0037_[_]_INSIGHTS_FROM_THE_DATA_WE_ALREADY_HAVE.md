# Insights From The Data We Already Have

> **Superseded by [0055](0055_%5B_%5D_FINDING_REMNANTS_BY_METHOD.md) (July
> 2026).** The `InsightEngine` proposed here was never built, and the field it
> was to fill — `WeeklyDigest.findings` — is now deleted. The app shipped
> `findings: []` unconditionally, which made the review's `steady` always
> empty and its `noticing` always one hardcoded sentence; the eighteen lab
> fixtures meanwhile carried hand-authored findings the app could never
> generate, teaching the writer to invent. Those observations now come from
> the digest facts the cards already quote. The idea — surface trends from
> data we already have — is still a good one; if it returns it returns as
> something the app can actually produce, in the vocabulary of reaches,
> reasons and times rather than reason categories.

## Problem Statement

The user wants to know what **trends and insights** we can surface from the data
Attention Mirror already collects, and whether doing so is cheap or would need
"a cron task or expensive analysis." The motivating examples:

- *"You use Reddit ___ compared to how you use Instagram."* (cross-app contrast)
- *"You tend to open your apps in clusters."* (temporal structure)
- Something about **the words they use in the journal**.

Two distinct questions hide in there, and they have very different answers:

1. **What can we compute?** (a data question)
2. **What does it cost?** (a compute/scheduling question)

## Executive Summary

**Compute is a non-issue. Nothing here needs a cron job, a server, or expensive
analysis.** A heavy user who reaches for a tracked app 20 times a day produces
~7,300 `Attempt` rows a year; five years is ~36,000 rows, a few megabytes. Every
insight described below is a **single O(n) pass over rows already in SwiftData**,
computable in milliseconds when the mirror appears. The app is already doing
strictly harder work today (it renders an 84-day heatmap per target).

The binding constraints are **not computational**. They are:

- **Statistical.** With n = 20 to 50 reaches for an app, "you open Reddit 3x more
  when you're tired" is very often noise. The engineering work is less about
  *computing* a claim than about **refusing to show it until it earns the right**.
- **Editorial.** This is a mirror, not a scoreboard. An insight that reads as a
  verdict ("you wasted 4 hours") betrays the product's whole posture.

**The biggest win is reading data we already write and then ignore.**
[`StateSignal`](../../AttentionMirror/Probes/StateSignal.swift) (mood, energy,
hunger, social, body, plus first-class *skips*) is written by the probe scheduler
and **consumed by no analysis whatsoever** — its own doc comment says it exists
"so a later analysis layer can correlate *state* with *which app / why / when*."
That layer was never built. Same for [`WebVisit.seconds`](../../AttentionMirror/Model/WebVisit.swift)
(real dwell time), and for `Attempt.secondsToDecide`, `feeling`, and `nodePath`.

**Recommendation:** build a small `InsightEngine` that emits typed,
**confidence-gated** `Insight` values from a pure aggregation pass (Tier 0), ship
a curated catalog of ~8 insights, then add on-device journal language analysis
(Tier 1, Apple's `NaturalLanguage`, cached at transcription time). Treat an
on-device LLM narrative (Tier 2, Foundation Models) as optional polish. Reject a
server/cron tier outright: nothing needs it.

The one place a background task *is* genuinely required is **pushing** an insight
to the user without them opening the app (a weekly digest notification). That is
a *scheduling* need, not a *compute* need, and the repo already has the pattern
in [`CheckInScheduler`](../../AttentionMirror/CheckIns/CheckInScheduler.swift).

## Current State In The Repository

### What we already store

Far more than the current UI uses. The analysis substrate is unusually rich.

| Model | Fields that are analytically interesting | Used by analysis today? |
|---|---|---|
| [`Attempt`](../../AttentionMirror/Model/Attempt.swift) | `target`, `webTarget`, `reasonLabel`, `canonicalKey`, `outcome`, `startedAt`, **`secondsToDecide`**, `surface`, **`treeId`**, **`nodePath`**, **`feeling`**, `probesShown` | Only `target` / `canonicalKey` / `outcome` / `startedAt` |
| [`Target`](../../AttentionMirror/Model/Target.swift) | `displayName`, `isTracked`, `createdAt` | Yes |
| [`StateSignal`](../../AttentionMirror/Probes/StateSignal.swift) | `attemptId`, `key` (mood/energy/hydration/hunger/social), `value` (normalized), `status` (**skips are data**) | **No. Written, never read.** |
| [`WebVisit`](../../AttentionMirror/Model/WebVisit.swift) | `webTarget`, `startedAt`, **`seconds`** (dwell), `sliceCount` | Only listed in [`TrackedSitesView`](../../AttentionMirror/Targets/TrackedSitesView.swift) |
| [`JournalEntry`](../../AttentionMirror/Model/JournalEntry.swift) | `transcript`, `durationSec`, `isSensitive`, `attemptId` | Shown verbatim only |
| [`Reason`](../../AttentionMirror/Model/Reason.swift) / [`CanonicalReason`](../../AttentionMirror/Core/CanonicalReason.swift) | 13-key fixed taxonomy (bored, habit, avoidance, lonely, anxious, …) | Yes |

`Outcome` is richer than it looks: `opened` / `attempted` / `paused` / `cooldown`,
with `Outcome.allOpens` and the `Attempt.isCountedReach` rule already centralized.
**`attempted` (reached but did not confirm an open) is the product's core win
signal and nothing currently reports it as a rate.**

### What we already compute

[`MirrorStats`](../../AttentionMirror/Mirror/MirrorStats.swift) offers
`byCanonical`, `dailySeries` (84 days), `dailyOpens`, `byReason`.
[`MirrorView`](../../AttentionMirror/Mirror/MirrorView.swift) adds, inline:

- `attemptsToday` / `attemptsAllTime`, `reasonBuckets`
- `weekOverWeek` + `trendNote` ("are you reaching more or less lately?")
- `byHour` + **`peakWindowNote`** (heaviest 3-hour window) — a genuinely good
  insight, and the template for everything below
- `recentWords` — three verbatim journal lines, with **zero analysis**

**The structural gap: every statistic in the app is computed _per target_.**
There is no cross-target view, no temporal-structure analysis, and no text
analysis. That is precisely the shape of what the user is asking for.

```mermaid
flowchart LR
  subgraph stored["Stored today"]
    A["Attempt<br/>outcome, secondsToDecide,<br/>canonicalKey, feeling, nodePath"]
    S["StateSignal<br/>mood / energy / social"]
    W["WebVisit<br/>seconds (dwell)"]
    J["JournalEntry<br/>transcript"]
  end
  subgraph used["Surfaced today"]
    U1["per-target counts"]
    U2["reason buckets"]
    U3["week-over-week trend"]
    U4["peak 3-hour window"]
    U5["3 verbatim journal lines"]
  end
  A --> U1 & U2 & U3 & U4
  J -.verbatim, no analysis.-> U5
  S -.->|NEVER READ| X["(nothing)"]:::dead
  W -.->|not in the mirror| X
  classDef dead fill:#fdd,stroke:#c00;
```

## External Research

**On-device text analysis is free and built in.** Apple's `NaturalLanguage`
framework ships with iOS: `NLTagger` gives a sentiment score (roughly −1.0 to
+1.0) plus tokenization, lemmatization, part-of-speech and named-entity tagging;
`NLEmbedding` gives word vectors for similarity/clustering. It runs entirely
offline, needs no API key, and **adds nothing to app size** because it is part of
the OS. Sentiment is supported for ~7 languages, which is a real limit to note.
([Create with Swift](https://www.createwithswift.com/applying-sentiment-analysis-using-natural-language-framework/),
[Natural Language framework overview](https://artemnovichkov.com/blog/working-with-natural-language-framework),
[NLEmbedding / text catalogs](https://betterprogramming.pub/exploring-word-embeddings-and-text-catalogs-with-apples-natural-language-framework-in-ios-b4d9164f5a3b))

**An on-device LLM is now available, with caveats.** Apple's
[Foundation Models framework](https://developer.apple.com/documentation/foundationmodels)
(iOS 26) exposes the ~3B-parameter on-device Apple Intelligence model to Swift,
with **guided generation** (`@Generable` / `@Guide`) that constrains output to a
typed Swift struct — no network, no key, no cost. That makes it plausible to
generate *narrative* phrasing for an insight we have already computed and
verified. But it is gated on iOS 26 **and** Apple-Intelligence-capable hardware,
so it can only ever be an enhancement layer over deterministic insights, never
the source of them.
([Apple newsroom](https://www.apple.com/newsroom/2025/09/apples-foundation-models-framework-unlocks-new-intelligent-app-experiences/),
[Getting started](https://www.appcoda.com/foundation-models/))

**The statistics literature is a warning, not an encouragement.** Research on
N-of-1 / personal-analytics designs repeatedly finds that (a) analyzing
single-person time series in a way that yields *statistically valid* inference is
"not trivial," (b) **serial correlation** (today's behavior predicts tomorrow's)
badly inflates apparent significance if unmodelled, and (c) failure to start from
the user's actual goal produces tracking that is burdensome or even
counterproductive. Spurious correlation is the default outcome of mining many
variable pairs on a small sample.
([N-of-1 goals](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC7889002/),
[serial correlation in personalized studies](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC10081537/),
[anytime-valid inference in N-of-1 trials](https://arxiv.org/pdf/2309.07353),
[spurious correlation](https://airbyte.com/data-engineering-resources/spurious-correlations))

This is the single most important external finding for this exploration: **our
risk is not that we cannot compute enough, it is that we will happily compute
nonsense and present it with a confident voice.**

## Key Findings

1. **Compute is free.** Realistic worst case ~36k `Attempt` rows. A grouped pass
   is single-digit milliseconds. **No cron, no server, no background compute.**
   The app already renders an 84-day per-target heatmap without complaint.
2. **The data model was designed for exactly this** and then never harvested.
   `StateSignal`'s doc comment explicitly promises "a later analysis layer."
3. **The richest unused columns are already there:** `secondsToDecide`
   (hesitation), `outcome == attempted` (the resist signal), `feeling`,
   `nodePath`, `WebVisit.seconds` (dwell), and the whole `StateSignal` corpus.
4. **Small n is the enemy.** Most interesting claims are cross-tabs (app × reason,
   app × hour, reason × mood). Cross-tabs shred sample size. A confidence gate is
   not optional garnish, it is the core of the feature.
5. **A cron/background task is only needed to _push_,** never to compute. If we
   want a Sunday-evening digest notification, reuse `CheckInScheduler`'s pattern.
6. **Journal NLP is cheap but must be cached.** `NLTagger` sentiment is ~1ms per
   entry; running it over 300 entries on every render is 300ms of jank for no
   reason. Compute once at transcription time and store it (additive migration,
   matching this repo's established `= nil` defaulted-field pattern).
7. **`isSensitive` journal entries must be excluded from every aggregate.** This
   is a correctness *and* trust requirement, not a nicety.

## Options And Tradeoffs

```mermaid
flowchart TD
  T0["Tier 0 — pure aggregation<br/>over Attempt / StateSignal / WebVisit"]:::good
  T1["Tier 1 — on-device NLP<br/>NaturalLanguage, cached"]:::good
  T2["Tier 2 — on-device LLM narrative<br/>Foundation Models (iOS 26)"]:::ok
  T3["Tier 3 — server / cron<br/>batch analysis"]:::bad
  T0 --> T1 --> T2
  T3 -.->|"no insight here needs it"| X["REJECT"]:::bad
  classDef good fill:#dfd,stroke:#0a0;
  classDef ok fill:#ffd,stroke:#aa0;
  classDef bad fill:#fdd,stroke:#c00;
```

| Tier | What it buys | Cost | When it runs | Verdict |
|---|---|---|---|---|
| **0 — aggregation** | Every example the user named: cross-app contrast, clusters, hesitation, resist rate, reason fingerprints, state correlation, dwell | ~ms, O(n) | on mirror appear | **Ship first** |
| **1 — NaturalLanguage** | "The words you use": recurring themes, sentiment drift, words that precede an open vs a resist | ~1ms/entry, **cached** | at transcription | **Ship second** |
| **2 — Foundation Models** | Narrative phrasing of an already-verified insight | free, on-device, but iOS 26 + Apple Intelligence only | on demand | **Optional** |
| **3 — server/cron** | Nothing we need | infra, privacy blast radius, breaks on-device ethos | — | **Reject** |

### The insight catalog (Tier 0), with honest sample-size costs

Ordered by *signal per unit of risk*. `n` is the minimum evidence I would gate on.

| Insight | Data used | Min n | Notes |
|---|---|---|---|
| **Resist rate** — "You put the phone down 2 times out of 5 you reach for Reddit." | `outcome` (`attempted` vs `allOpens`) | 15 per app | **The product's core metric and it is not shown anywhere.** Highest value, lowest risk. |
| **Cross-app contrast** — "You reach for Reddit twice as often as Instagram, but you walk away from it more." | counts + resist rate, 2 apps | 15 each | Exactly the user's example. Compare *rates*, never raw counts, or the more-used app always "wins". |
| **Clustering / bursts** — "Two thirds of your reaches happen within 10 minutes of another one." | `startedAt` gaps | 20 | The user's second example. Simple gap histogram. |
| **Reason fingerprint** — "Instagram is mostly boredom. Reddit is mostly avoidance." | `canonicalKey` × target | 12 per app | Cross-tab; gate per app. Very legible. |
| **Hesitation** — "You decide fastest when you say you're bored, slowest when you're avoiding something." | `secondsToDecide` × `canonicalKey` | 8 per bucket | Use median, not mean. Long tails from backgrounded sessions. |
| **Time-of-day contrast** — "Instagram is a morning app for you. Reddit is a late-night one." | `byHour` × target | 20 per app | Generalizes the existing `peakWindowNote` across apps. |
| **State correlation** — "You reach for Reddit most on days your energy is low." | `StateSignal` ⋈ `attemptId` | **30+** | Highest payoff, **highest spuriousness risk.** Gate hardest. |
| **Web dwell vs intent** — "You meant to look something up. The visits average 18 minutes." | `WebVisit.seconds` | 10 visits | Only meaningful for `seeking` / `checking` reasons. |

### Journal language (Tier 1)

Three genuinely different things, in increasing cost and decreasing certainty:

1. **Recurring words / themes.** Lemmatize (`NLTagger`), drop stopwords, keep
   nouns + adjectives, count. Cheap, robust, and legible: *"The word you reach
   for most is 'tired'."*
2. **Sentiment drift.** `NLTagger` `.sentimentScore` per entry, cached. Plot
   against time or against outcome: *"Your entries have been a little lighter
   this week than last."*
3. **Words that split the outcome.** Compare the lemma distribution of entries on
   `attempted` sessions vs `opened` ones: *"When you write 'just', you usually
   open the app."* Delightful when true, and **the most likely of the three to be
   noise** — needs a real minimum-n and an effect-size floor.

An embedding-based cluster (`NLEmbedding`) is possible but I would not ship it
first: it is harder to explain, and "your themes are X, Y, Z" is not obviously
better than a well-chosen word count.

## Recommendation

**Build a Tier 0 `InsightEngine` with a confidence gate; ship a curated catalog;
add Tier 1 journal language next; leave Tier 2 optional. Never build Tier 3.**

The architecture that keeps this honest:

1. **One `Insight` value type**, carrying its own evidence (`n`, effect size) and
   its own copy. Views render insights; they never compute them (today
   `MirrorView` computes stats inline, which is why nothing is reusable).
2. **A hard confidence gate in the engine, not the view.** An insight that does
   not clear its minimum n and its effect-size floor is **not emitted at all**.
   No "not enough data yet" placeholders cluttering the mirror.
3. **A single `InsightEngine.all(in:)` entry point** that runs every rule over one
   fetch and returns the survivors, ranked. One pass, one fetch, milliseconds.
4. **Copy lives with the rule.** Each rule owns its sentence, so tone is
   reviewable in one place. Per the repo's convention, **no em dashes in
   user-facing strings** (periods and commas only).
5. **Cache NLP at write time.** Add a defaulted `sentiment: Double?` to
   `JournalEntry`, computed when a transcript finishes. Never in a view body.

**Ship order (each is independently valuable):**
1. Resist rate (per app, and overall). It is the metric the product is *about*.
2. Cross-app contrast + reason fingerprint. Directly answers the user's example.
3. Clustering. Directly answers the user's second example.
4. Hesitation + time-of-day contrast.
5. Journal words (Tier 1).
6. State correlation, last, gated hardest.

```mermaid
sequenceDiagram
  participant V as MirrorView / InsightsView
  participant E as InsightEngine
  participant D as SwiftData
  V->>E: all(in: ctx)
  E->>D: one fetch (Attempts, StateSignals, WebVisits)
  D-->>E: ~thousands of rows
  loop each rule
    E->>E: aggregate (O(n)) then CONFIDENCE GATE (n, effect size)
  end
  E-->>V: [Insight] (only those that earned it), ranked
  Note over V,E: total: single-digit ms. No cron. No server.
```

## Example Code

**The `Insight` value and its gate** — the heart of the design:

```swift
/// A finding we are willing to say out loud. An Insight only exists if it
/// cleared its evidence bar (0037): the engine returns nothing rather than
/// hedging, so the mirror never shows a claim it cannot support.
struct Insight: Identifiable {
    enum Kind: String { case resistRate, crossApp, cluster, hesitation,
                             reasonFingerprint, timeOfDay, state, journalWord }
    let id = UUID()
    let kind: Kind
    let sentence: String     // user-facing. Periods and commas, no em dashes.
    let n: Int               // sample size behind it
    let strength: Double     // effect size, 0...1 — used only for ranking
}

/// The gate. Every rule funnels through this, so "how much evidence is enough"
/// is one decision in one place instead of thirteen scattered guesses.
enum Evidence {
    static func gate(n: Int, minN: Int, effect: Double, minEffect: Double) -> Bool {
        n >= minN && effect >= minEffect
    }
}
```

**Resist rate** (the missing core metric) and **cross-app contrast** (the user's
example) — note it compares *rates*, so a heavily used app cannot trivially win:

```swift
extension InsightEngine {
    /// "You put the phone down 2 times out of 5 you reach for Reddit."
    static func resistRate(_ reaches: [Attempt], target: Target) -> Insight? {
        let mine = reaches.filter { $0.target?.id == target.id }
        let resisted = mine.filter { $0.outcome == Outcome.attempted }.count
        guard Evidence.gate(n: mine.count, minN: 15,
                            effect: Double(resisted) / Double(max(mine.count, 1)),
                            minEffect: 0.15) else { return nil }
        let pct = Int((Double(resisted) / Double(mine.count) * 100).rounded())
        return Insight(kind: .resistRate,
                       sentence: "You walk away \(pct)% of the times you reach for \(target.displayName).",
                       n: mine.count,
                       strength: Double(resisted) / Double(mine.count))
    }
}
```

**Clustering** — the user's "you open apps in clusters", as a gap histogram. This
is the whole algorithm; there is no machine learning here and there does not need
to be:

```swift
/// "Two thirds of your reaches come within 10 minutes of another one."
/// Bursts are just short inter-arrival gaps. One sort, one pass.
static func clustering(_ reaches: [Attempt], window: TimeInterval = 600) -> Insight? {
    let times = reaches.map(\.startedAt).sorted()
    guard times.count >= 20 else { return nil }
    let gaps = zip(times.dropFirst(), times).map { $0.timeIntervalSince($1) }
    let clustered = gaps.filter { $0 <= window }.count
    let share = Double(clustered) / Double(gaps.count)
    guard share >= 0.4 else { return nil }   // below this it is not a pattern
    return Insight(kind: .cluster,
                   sentence: "Your reaches come in clusters. \(Int(share * 100))% of them "
                           + "happen within 10 minutes of another one.",
                   n: times.count, strength: share)
}
```

**Journal language (Tier 1)** — cached at write time, never in a view:

```swift
import NaturalLanguage

/// Cached on JournalEntry at transcription time (0037). NLTagger is ~1ms, which
/// is nothing once, and 300ms of jank if we do it per render over a year of entries.
enum JournalNLP {
    static func sentiment(_ text: String) -> Double? {
        let tagger = NLTagger(tagSchemes: [.sentimentScore])
        tagger.string = text
        let (tag, _) = tagger.tag(at: text.startIndex, unit: .paragraph, scheme: .sentimentScore)
        return tag.flatMap { Double($0.rawValue) }   // -1.0 ... 1.0
    }

    /// Lemmatized content words, for "the word you reach for most".
    /// Sensitive entries are excluded by the caller and never reach this.
    static func contentLemmas(_ text: String) -> [String] {
        let tagger = NLTagger(tagSchemes: [.lemma, .lexicalClass])
        tagger.string = text
        var out: [String] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word,
                             scheme: .lexicalClass, options: [.omitPunctuation, .omitWhitespace]) { tag, range in
            guard let tag, tag == .noun || tag == .adjective || tag == .verb else { return true }
            let lemma = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue
            out.append((lemma ?? String(text[range])).lowercased())
            return true
        }
        return out
    }
}
```

## Risks And Open Questions

- **Spurious correlation is the default, not the exception.** Every cross-tab
  (app × reason × mood) multiplies the number of comparisons while dividing the
  sample. The confidence gate mitigates but does not eliminate this. Mitigation:
  keep the catalog **small and hand-chosen**; never data-mine for "the strongest
  correlation" across an open-ended space.
- **Serial correlation.** Reaches are not independent draws (a bad Tuesday
  predicts a bad Wednesday). This inflates apparent effects. For the shipped
  catalog we are describing *observed shares*, not making inferential claims, so
  we should **phrase descriptively** ("2 in 5 of your reaches") and avoid causal
  language ("because you were tired").
- **Tone.** The product is a mirror. "You wasted 4 hours on Reddit" is a
  different app. Every sentence should be reportable back to the user as
  something they could have noticed themselves.
- **Sensitive journal entries** (`JournalEntry.isSensitive`) must be excluded
  from every word count, sentiment average, and quote. Needs a test.
- **The `manual` surface** must be excluded via the existing
  `Attempt.isCountedReach` rule or every insight will be skewed by journaling
  sessions. Reuse the rule, never re-derive it.
- **Language coverage.** `NLTagger` sentiment supports ~7 languages. Non-English
  users should get the aggregation insights and simply not get the sentiment one,
  rather than a wrong one.
- **Open question:** where do these live? A new Insights screen, or woven into
  the existing per-target mirror plus a cross-app section on the home screen?
  Cross-app insights have no natural home today (`MirrorView` is per-target).
- **Open question:** do we want a weekly digest **notification**? That is the only
  thing here that needs a background task, and it is a product decision (an app
  about attention sending attention-grabbing notifications is a real tension).

## Implementation Checklist

- [ ] Add `AttentionMirror/Insights/Insight.swift`: the `Insight` value + `Evidence.gate`.
- [ ] Add `AttentionMirror/Insights/InsightEngine.swift` with a single
      `all(in: ModelContext) -> [Insight]` that fetches once and runs every rule.
- [ ] Rule: **resist rate** (per target and overall), reusing `Outcome.allOpens`
      and `Attempt.isCountedReach`.
- [ ] Rule: **cross-app contrast** (compare rates, not raw counts; top 2 tracked apps).
- [ ] Rule: **clustering / bursts** (inter-arrival gap share).
- [ ] Rule: **reason fingerprint** (dominant `canonicalKey` per app, gated).
- [ ] Rule: **hesitation** (median `secondsToDecide` by `canonicalKey`).
- [ ] Rule: **time-of-day contrast** across apps (generalize `peakWindowNote`).
- [ ] Rule: **web dwell vs intent** (`WebVisit.seconds` for `seeking`/`checking`).
- [ ] Rule: **state correlation** from `StateSignal` (gate hardest, n >= 30).
- [ ] Migration: add defaulted `sentiment: Double?` to `JournalEntry`; compute in
      [`Transcriber`](../../AttentionMirror/Journal/Transcriber.swift) when a
      transcript completes (and for text entries on save).
- [ ] Add `JournalNLP` (lemmas + sentiment) and the **recurring word** rule;
      exclude `isSensitive` entries at the fetch boundary.
- [ ] Surface: decide the home for cross-app insights (new Insights screen vs a
      home-screen section) and render `[Insight]` there. Views must not compute.
- [ ] Copy pass on every `sentence`: descriptive, non-judgmental, **no em dashes**.

## Validation Checklist

- [ ] **Perf:** with a seeded store of 30,000 `Attempt` rows, `InsightEngine.all`
      completes in < 50ms on device and the mirror shows no dropped frames.
      (Confirms the "no cron needed" thesis empirically.)
- [ ] **The gate holds:** a store with 5 attempts for an app emits **zero**
      insights for it, not a hedged one.
- [ ] **Rates, not counts:** an app used 10x more than another does not
      automatically win the cross-app contrast; a unit test pins this.
- [ ] **Sensitive entries excluded:** a test asserts an `isSensitive` journal
      entry contributes to no word count, sentiment average, or quote.
- [ ] **Manual sessions excluded:** insights computed from a store of only
      `Surface.manual` attempts are empty (via `isCountedReach`).
- [ ] **NLP is cached:** transcripts are scored once at transcription; a profile
      of the insights screen shows no `NLTagger` work in the render path.
- [ ] **Non-English store** yields aggregation insights and no sentiment insight,
      rather than a wrong sentiment insight.
- [ ] Read every emitted sentence aloud. If any lands as a verdict rather than an
      observation, rewrite it.

## References

- Apple — [Foundation Models framework](https://developer.apple.com/documentation/foundationmodels) · [newsroom announcement](https://www.apple.com/newsroom/2025/09/apples-foundation-models-framework-unlocks-new-intelligent-app-experiences/) · [Getting started (iOS 26)](https://www.appcoda.com/foundation-models/)
- Apple `NaturalLanguage` — [sentiment analysis](https://www.createwithswift.com/applying-sentiment-analysis-using-natural-language-framework/) · [framework overview](https://artemnovichkov.com/blog/working-with-natural-language-framework) · [word embeddings / NLEmbedding](https://betterprogramming.pub/exploring-word-embeddings-and-text-catalogs-with-apples-natural-language-framework-in-ios-b4d9164f5a3b)
- N-of-1 and personal analytics — [The Importance of Starting With Goals in N-of-1 Studies](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC7889002/) · [Serial correlation in personalized studies](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC10081537/) · [Anytime-valid inference in N-of-1 trials](https://arxiv.org/pdf/2309.07353) · [Spurious correlation](https://airbyte.com/data-engineering-resources/spurious-correlations)
- In-repo — [`Attempt`](../../AttentionMirror/Model/Attempt.swift) · [`StateSignal`](../../AttentionMirror/Probes/StateSignal.swift) · [`WebVisit`](../../AttentionMirror/Model/WebVisit.swift) · [`JournalEntry`](../../AttentionMirror/Model/JournalEntry.swift) · [`MirrorStats`](../../AttentionMirror/Mirror/MirrorStats.swift) · [`MirrorView`](../../AttentionMirror/Mirror/MirrorView.swift) · [`CanonicalReason`](../../AttentionMirror/Core/CanonicalReason.swift) · [`CheckInScheduler`](../../AttentionMirror/CheckIns/CheckInScheduler.swift)
- Related explorations — [0016 Configurable Tracked Apps And Statistics](0016_%5B_%5D_CONFIGURABLE_TRACKED_APPS_AND_STATISTICS.md) · [0019 Per-App Reason Ranking And Inline Stats](0019_%5B_%5D_PER_APP_REASON_RANKING_AND_INLINE_STATS.md) · [0025 State Probe Modules](0025_%5Bx%5D_STATE_PROBE_MODULES_AND_DIALOGUE_VARIETY.md)
