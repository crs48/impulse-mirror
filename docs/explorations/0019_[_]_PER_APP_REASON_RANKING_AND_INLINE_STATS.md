# Attention Mirror — Per-App Reason Ranking & Inline Stats

> **Status:** Exploration. Make the chat's suggestion chips (0018) **personal and
> per-app**: order them by how often *you* pick each reason **for that app**, show
> a light inline count ("· 4 this week"), and **promote a custom reason you type a
> lot** into a first-class suggestion. YouTube-when-bored floats to the top for
> YouTube; TikTok-on-a-notification floats to the top for TikTok.
>
> Builds on and cross-references:
> [0018 — Conversational Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md)
> (the chips this reorders), 
> [0003 — Custom Question Paths](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)
> (canonical tagging + the **deferred** "recency/frequency ordering" item this
> finally builds, and the choice-overload cap),
> [0004 — Mid-Session Check-Ins](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)
> + [0017 — The Science of Reflection](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md)
> (reactivity — "that which is measured improves"), and
> [0005 — Visual Design](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md)
> ("trends in the moment").

> **Implemented (v1, this pass):** `ReasonSuggester` ranks the chat's reason chips
> per-app from existing `Attempt` history (on-device, off the main actor, no schema
> change) with an inline "· N this wk" count, custom-reason promotion (≥3 picks +
> a recent one, case/space-insensitive), canonical diversity, and a cold-start
> global prior; `Personalization` adds Settings toggles (default on). Wired into
> `ReflectionChatView` (computed once per conversation — within-session stability).
> Hardened against a 20-finding adversarial review: **the chips rank by the
> this-week count itself (recency as tiebreak), so the displayed number is
> monotonic with order** — the as-built scorer is count-primary rather than the
> frecency-primary + divisive-shrinkage sketch below, and the global prior now acts
> only on the cold-start case. **Deferred:** cross-session hysteresis / a persisted
> stable top zone (only *within-session* stability shipped), and time-of-day /
> exploration-exploitation refinements. Verified in the iOS 26 simulator.

## Problem Statement

The chat (0018) shows reason chips in a **fixed, global order** — the seed list,
sorted by `Reason.sortOrder`, the same for every app and every user
([`ReflectionChatView.swift:129`](../../AttentionMirror/Chat/ReflectionChatView.swift)
— `reasons.prefix(6)`). But people reach for different apps for different
reasons: YouTube when *bored*, TikTok on a *notification*, Instagram out of
*habit*. A static order buries your real top reason behind ones you never pick.

The ask, in three parts:

1. **Per-app ranking.** Order the suggestions by how often you've picked each
   reason **for this specific app**, most-used first.
2. **Inline stats.** Show how many times you've tapped that reason — today, or
   over the last week — right on (or near) the chip.
3. **Promote frequent custom reasons.** If you type a custom reason often, it
   should graduate into a suggested chip, not stay buried in free-text.

The tension that makes this interesting — and slightly dangerous for *this*
product specifically: **ranking optimizes for speed, and this app's whole thesis
is that a little friction + awareness changes the habit.** If we make the
most-tapped reason a faster, more reflexive tap, we risk greasing the autopilot
we're trying to interrupt. The design has to make the *honest* reason easy to
find without making *reflection itself* optional.

## Executive Summary

- **The ranking signal already exists — no schema change required.** Every
  `Attempt` records `target`, `reasonLabel`, `canonicalKey`, and `startedAt`
  ([`Attempt.swift`](../../AttentionMirror/Model/Attempt.swift)). That *is* the
  per-app reason-frequency history, and it already includes **custom typed
  reasons** (the chat logs `reasonLabel` for typed answers too,
  [`ReflectionChatView.swift:313`](../../AttentionMirror/Chat/ReflectionChatView.swift)).
  A `ReasonSuggester` can rank chips by querying `Attempt`, off the main actor,
  exactly like `ChatDirector.todayStats` and `ReflectionStatsView.load` already do.
- **Rank by *frecency*, not raw frequency.** Combine frequency with recency
  (time-decayed counts) so the suggestions track what you're *currently* doing,
  not a stale all-time tally. This is the well-trodden Firefox-awesomebar
  approach. A 2-week half-life is a sensible default.
- **Blend per-app evidence with a global prior (cold start).** A brand-new app —
  or a reason picked once — must not instantly dominate. Use **Bayesian shrinkage
  toward a global prior** (your cross-app reason mix, falling back to the seed
  order) so rankings start sane and sharpen as evidence accrues.
- **Stability beats raw adaptivity.** The canonical HCI finding (Mickey's
  "adaptive menus", Sears & Shneiderman's *split menus*, Findlater & McGrenere) is
  that **menus that reorder unpredictably hurt users** — they break spatial
  memory. So: recompute **once per conversation** (never mid-keystroke), keep a
  **stable top zone**, and apply **hysteresis** (a reason must beat the one above
  it by a margin to swap) so the order doesn't flip-flop day to day.
- **Promote custom reasons by threshold, dedup by canonical.** A custom label
  becomes a chip after it's been used **≥3 times** for this app; collapse
  near-duplicates by `canonicalKey` so the six slots don't fill with three
  flavors of "bored."
- **The inline stat is not UI sugar — it's the mirror, in the moment.** Showing
  "you've reached for YouTube while *bored* 12× this week" *is* the
  self-monitoring intervention (0004/0017 reactivity; 0005 "trends in the
  moment"). This reframes the whole feature: personalized ranking + a count turns
  a convenience into a reflection surface — which is also the answer to the
  entrenchment risk.
- **Guard the autopilot.** Keep typing always one tap; cap how dominant ranking
  gets; keep the count visible (awareness); offer a "don't rank / shuffle" setting
  for users who'd rather stay deliberate. Personalized ranking should surface your
  *honest* top reasons, not build a fast lane to a mindless tap.
- **Purely additive, on-device, Pro-friendly.** No new entitlement, no network,
  reads existing data; a natural **Pro** depth (0006) alongside custom reasons.

## Current State In The Repository

The chips, the signal, and the aggregation helpers all exist — they're just not
wired together per-app.

```mermaid
flowchart LR
    Q["@Query(sort: Reason.sortOrder)\n(global, static)"] --> Chips["ReflectionChatView.chips\nreasons.prefix(6)"]
    Chips --> Tap["user taps a chip"]
    Tap --> A["Attempt(target, reasonLabel,\ncanonicalKey, startedAt)"]
    A -. "today's count only" .-> Stats["ChatDirector.todayStats\nReflectionStatsView.load"]
    A -. "NOT fed back into ordering (gap)" .-> Chips
    style Chips fill:#fff3cd,stroke:#f9a825
    style A fill:#d6f5d6,stroke:#2e7d32
```

- **The chips are static & global** — [`ReflectionChatView.swift:127-135`](../../AttentionMirror/Chat/ReflectionChatView.swift):
  `reasons.prefix(6)` over `@Query(sort: \Reason.sortOrder)`. Same order for
  every target. This is the single integration point to change.
- **The signal is already logged** — [`Attempt.swift`](../../AttentionMirror/Model/Attempt.swift)
  carries `target`, `reasonLabel`, `canonicalKey`, `startedAt`, `outcome`. Custom
  typed reasons are logged here too (chat sets `pendingReasonLabel` from free text,
  [`ReflectionChatView.swift:236-246`](../../AttentionMirror/Chat/ReflectionChatView.swift)),
  so the history is the complete per-app reason record — seed *and* custom.
- **Aggregation helpers exist** — [`MirrorStats.swift`](../../AttentionMirror/Mirror/MirrorStats.swift)
  already computes `byReason(for:in:)`, `byCanonical(for:in:)`, and
  `dailyOpens(for:reasonLabel:)` per target. The suggester is the same shape with
  a recency weight and a prior.
- **Off-main-actor stat queries are an established pattern** —
  [`ChatDirector.todayStats`](../../AttentionMirror/Chat/ChatDirector.swift) and
  [`ReflectionStatsView.load`](../../AttentionMirror/Reflection/ReflectionStatsView.swift)
  both fetch on a detached `ModelContext`. `ReasonSuggester` follows suit.
- **Canonical tagging** — [`CanonicalTagger.swift`](../../AttentionMirror/Core/CanonicalTagger.swift)
  + [`CanonicalReason.swift`](../../AttentionMirror/Core/CanonicalReason.swift)
  give the dedup/diversity key for custom-reason promotion.
- **0003 already scoped this and deferred it** — its implementation checklist has
  an unchecked *"Enforce the fast-path cap (≈3–6 visible) + recency/frequency
  ordering"*. This doc is that item, specialized per-app and to the chat surface.
- **Seed reasons** — [`SeedData.swift`](../../AttentionMirror/Model/SeedData.swift)
  ("Got a notification", "Taking a break", "Haven't checked in a while", "Looking
  for something specific", "Bored", "Idk") supply the cold-start order and the
  global prior's baseline.

No per-app reason association, no usage counts, and no recency/frequency ordering
exist yet. Proposed additions (small, additive):

```
AttentionMirror/
  Chat/
    ReasonSuggester.swift   # NEW: per-app frecency ranking over Attempt history → [ReasonSuggestion]
    ReflectionChatView.swift# CHANGED: awaitingReason chips come from ReasonSuggester (was reasons.prefix(6))
    ChatComposer.swift      # CHANGED: a chip can render a light trailing count
  Settings/
    SettingsView.swift      # + a "personalize suggestions" / "show counts" toggle
```

## External Research

> Some citations are pending a background research pass and will be enriched; the
> patterns below are the established prior art for this exact problem.

### Frecency (frequency + recency)

- **Mozilla "frecency"** — Firefox ranks the awesomebar by a score that multiplies
  a visit's value by a **recency-bucket weight** (a visit today counts far more
  than one a month ago) and sums across visits. The lesson: *recent-and-frequent*
  beats *all-time-frequent*; decay keeps suggestions current
  ([MDN/Mozilla frecency](https://developer.mozilla.org/en-US/docs/Mozilla/Tech/Places/Frecency_algorithm)).
- **Exponential time-decay** — a clean, explainable variant: a reason's score is
  `Σ 0.5^(age_days / halfLife)` over its picks. With `halfLife = 14d`, a pick
  two weeks ago is worth half a pick today. On-device, O(history), trivial.

### Adaptive UI and the **predictability** problem (the key constraint)

- **Adaptive menus that reorder by usage are a classic cautionary tale.**
  Microsoft's Office 2000 "personalized/adaptive menus" (hiding/reordering rarely
  used items) were widely disliked because **unpredictable reordering destroys
  spatial memory**, making frequent items *harder* to find.
- **Split menus** ([Sears & Shneiderman 1991/1994](https://doi.org/10.1080/01449299108924273))
  — put a small set of high-frequency items in a **stable** top zone above a static
  remainder; measurably faster because the hot items are both promoted *and*
  positionally stable (users build independent spatial memory for each zone).
- **Static vs. adaptive vs. adaptable** ([Findlater & McGrenere, CHI 2004](https://doi.org/10.1145/985692.985705))
  — the canonical comparison: **adaptable > static > adaptive**. Naive auto-reorder
  is *slower* than a static menu because the constant uncertainty about where
  things are forces slow scanning over fast motor memory; a [2008 follow-up](https://doi.org/10.1145/1357054.1357251)
  finds this holds even on small screens. Takeaway for us: **recompute rarely
  (we do: once per conversation), keep a stable zone, add hysteresis, and prefer
  user control** — don't reshuffle on every open.

### Cold-start / blending evidence with a prior

- **Bayesian average / shrinkage** — the IMDb-style fix for "ranked by tiny
  samples": pull each item's score toward a global prior with a pseudo-count `C`:
  `weighted = (C·m + n·x) / (C + n)`, where `m` is the global mean rate, `x` the
  per-app observed rate, `n` the per-app observations, and `C` ≈ the typical number
  of interceptions before behavior shifts. When `n ≪ C` → the global default; when
  `n ≫ C` → personal data dominates. Additive (Laplace) smoothing and the
  [Wilson lower bound](http://www.evanmiller.org/how-not-to-sort-by-average-rating.html)
  are siblings. _As built, v1 uses a simpler equivalent: the prior orders only the
  zero-history (cold-start) chips and is dominated the moment real picks exist._

### On-device, personally-ranked suggestion precedent (Apple)

- **Siri Suggestions / QuickType / Share-sheet suggested contacts / Shortcuts
  suggestions** — Apple ranks these by personal usage, **entirely on-device**, and
  notably keeps them *fairly stable* rather than reshuffling every keystroke. Good
  precedent for "personalized but calm."

### The self-fulfilling / entrenchment risk

- Suggestion systems that always surface the most-used option create a **feedback
  loop** — easier to pick → picked more → ranked higher — amplified by the
  **position/primacy bias** (the first/leftmost item is over-selected regardless
  of relevance; [Joachims et al. 2005](https://doi.org/10.1145/1076034.1076063),
  [Craswell et al. 2008](https://doi.org/10.1145/1341531.1341545)). For a
  recommender that's fine; for a **mindfulness** app it's a hazard: we could be
  automating the very reflex we want to interrupt.
- **"Being accurate is not enough"** ([McNee, Riedl & Konstan, CHI 2006](https://doi.org/10.1145/1125451.1125659))
  — optimizing purely for "what will they tap" sacrifices the thing we actually
  want: the chip that's *accurate to the real reason*, which may not be the
  habitual one. **Reflective design** ([Sengers et al. 2005](https://doi.org/10.1145/1094562.1094569))
  argues for positive friction that engages deliberate (System 2) thought —
  exactly what a frictionless "tap chip #1 without reading" would neutralize.
- The mitigation isn't to drop ranking — it's to (a) keep the **count visible**
  (awareness/reactivity is the product), (b) keep typing one tap, (c) cap
  ranking's dominance (diversity + a prior that can't be steamrolled) and offer an
  **opt-out** (the research is clear that *adaptable* beats *adaptive*). A future
  refinement is explicit **exploration** (ε-greedy / UCB) to occasionally surface a
  non-dominant reason and break entrenchment — deferred, since it trades against
  the stability the same literature demands.

## Key Findings

1. **Zero new data needed.** `Attempt` already encodes per-app reason frequency
   over time, including custom labels. Ranking is a *read*, not a migration.
2. **Frecency, not frequency.** Time-decay keeps suggestions tracking the present;
   raw all-time counts entrench stale habits and feel unresponsive.
3. **Stability is a feature.** The HCI record is clear that churny reordering hurts
   more than it helps. Recompute per conversation, stable top zone, hysteresis.
4. **Cold start needs a prior.** Blend per-app evidence with your cross-app mix
   (then the seed order) via shrinkage, so new apps and one-off picks behave.
5. **Custom promotion is a thresholded, deduped read** of `Attempt.reasonLabel`,
   not a new store. ≥3 uses, collapse by `canonicalKey`.
6. **The inline count is on-thesis.** It's the mirror in the moment (reactivity),
   not decoration — which is exactly what defuses the entrenchment worry.
7. **It's the deferred 0003 item**, now per-app and on the chat surface.

## Options And Tradeoffs

### A. Ranking signal

```mermaid
flowchart TD
    H["Attempt history for this target"] --> F{Scoring}
    F --> Freq["Raw frequency\n(all-time count)"]
    F --> Rec["Recency only\n(last picked)"]
    F --> Fre["Frecency\n(time-decayed count)"]
    F --> ML["On-device ML\n(NaturalLanguage / FM)"]
    Freq --> Freq1["+ simple<br/>- stale, entrenches"]
    Rec --> Rec1["+ adaptive<br/>- jumpy, 1 pick flips it"]
    Fre --> Fre1["+ current AND stable-ish<br/>+ explainable, on-device"]
    ML --> ML1["+ context-aware (time of day)<br/>- opaque, overkill, FM-gated"]
    Fre -. recommend .-> R[Recommended]
    style R fill:#d6f5d6,stroke:#2e7d32
```

| Signal | Adapts | Stable | Explainable | Verdict |
|---|---|---|---|---|
| Raw frequency | ❌ | ✅ | ✅ | entrenches |
| Recency only | ✅✅ | ❌ | ✅ | too jumpy |
| **Frecency (decay)** | ✅ | ✅ (with hysteresis) | ✅ | **recommend** |
| On-device ML | ✅✅ | ? | ❌ | later, maybe (time-of-day) |

### B. Per-app only vs. blended with a global prior

| Option | Cold start | Sharpness | Verdict |
|---|---|---|---|
| Per-app only | ❌ new app = empty/seed | ✅ | bad first run |
| Global only | ✅ | ❌ not per-app | misses the ask |
| **Per-app + global prior (shrinkage)** | ✅ | ✅ sharpens with data | **recommend** |

### C. Where ranking is computed

| Option | Cost | Complexity | Verdict |
|---|---|---|---|
| **On-the-fly per conversation (detached ctx)** | one query/open | low | **recommend (v1)** |
| Materialized `ReasonStat` cache | write per attempt | medium | if history grows large |
| Recompute every render/keystroke | high, churny | — | **never** (instability) |

### D. The inline stat

| Option | Signal | Clutter | Shaming risk | Verdict |
|---|---|---|---|---|
| None | — | none | none | misses the ask |
| **Subtle count ("· 4 this wk")** | strong | low | low (neutral framing) | **recommend, toggleable** |
| Mini sparkline on chip | rich | medium | low | nice later |
| Full breakdown | rich | high | medium | belongs in the stats card, not the chip |

### E. Custom-reason promotion

| Option | Clutter | Verdict |
|---|---|---|
| Never (stay free-text) | none | misses the ask |
| Always (1 use → chip) | high (one-offs stick) | noisy |
| **Threshold (≥3 uses) + canonical dedup** | low | **recommend** |

### F. Reorder cadence (stability)

| Option | Predictable | Verdict |
|---|---|---|
| Every render | ❌ | never |
| **Session start + hysteresis + stable top zone** | ✅ | **recommend** |
| Daily snapshot | ✅✅ | also fine; simplest stability |

## Recommendation

**Add a `ReasonSuggester` that ranks the chat's reason chips per-app by frecency
over existing `Attempt` history, blended with a global prior for cold start,
recomputed once per conversation with a stable top zone + hysteresis. Render a
subtle, toggleable "this week" count on each suggestion (the mirror in the
moment). Promote custom labels to chips at ≥3 uses, deduped by canonical. Keep
typing one tap and offer a "don't rank" opt-out so ranking aids honesty without
greasing autopilot.**

Concretely:

1. **`ReasonSuggester.rank(targetId:limit:)`** (off the main actor): gather this
   target's attempts over a window (e.g. 60 days), score each distinct
   `reasonLabel` by **time-decayed frecency**, **shrink toward a global prior**
   (cross-app reason rate → seed order), **dedup/diversify by `canonicalKey`**
   (≤2 per canonical in the visible set), and return the top `limit`
   `ReasonSuggestion`s with their **this-week count**.
2. **Cold start:** no per-app history → fall back to the global prior, then the
   seed order. The chip set is never empty.
3. **Custom promotion:** a `reasonLabel` not in the seed set becomes a suggestion
   once its count for this app **≥3**, collapsing near-duplicates by canonical.
4. **Stability:** compute in `startConversation()` (0018), hold the order for the
   session; across sessions require a **margin** to overtake (hysteresis) and keep
   a **stable top zone** (split-menu); a small "more reasons…" disclosure holds the
   long tail and the full seed list.
5. **Inline stat:** `ReplyChip` gains an optional `detail` ("· 4 this wk");
   `ChatComposer` renders it small and secondary. Framing is neutral (0017). A
   **Settings toggle** ("Show how often you pick each reason" / "Personalize
   suggestions") governs both the count and ranking; default **on**.
6. **Autopilot guard:** typing stays one tap; ranking dominance is capped (prior +
   diversity prevent a single reason monopolizing); the count keeps it *aware*; an
   opt-out (static seed order) exists for the deliberately-minimal.
7. **Pro depth (0006):** personalization pairs naturally with custom reasons as a
   Pro feature; on lapse, fall back to static order (never delete history).

### Building the ranked list

```mermaid
flowchart TD
    Start["conversation opens for Target T"] --> Fetch["fetch Attempts(T, last 60d)\n(detached ModelContext)"]
    Fetch --> Group["group by reasonLabel\n(+ canonicalKey)"]
    Group --> Score["frecency score = Σ 0.5^(age/14d)"]
    Score --> Prior["shrink toward global prior\n(cross-app rate → seed order)"]
    Prior --> Promote["include custom labels with count ≥ 3"]
    Promote --> Dedup["dedup/diversify by canonicalKey (≤2 each)"]
    Dedup --> Cap["take top 6, stable top zone + hysteresis"]
    Cap --> Out["[ReasonSuggestion] (label, canonical, weekCount, score)"]
    Out --> Render["chips, most-used first, with '· N this wk'"]
    style Out fill:#d6f5d6,stroke:#2e7d32
```

### How it feeds itself (and stays the mirror, not a fast lane)

```mermaid
sequenceDiagram
    actor User
    participant Chat as ReflectionChatView
    participant Sug as ReasonSuggester
    participant DB as SwiftData (Attempt)

    Chat->>Sug: rank(targetId: YouTube)
    Sug->>DB: fetch attempts(YouTube, 60d) [detached]
    DB-->>Sug: picks (incl. custom labels)
    Sug-->>Chat: [Bored ·12, Habit ·5, "after work" ·3, …]
    Note over Chat: stable for this session
    User->>Chat: taps "Bored" (one tap) OR types a new reason
    Chat->>DB: log Attempt(reasonLabel, canonicalKey) at terminal
    Note over User,DB: the visible count IS the intervention (reactivity, 0017)
    DB-->>Sug: next open ranks from the richer history
```

### Data model — no new schema required (optional cache shown dotted)

```mermaid
erDiagram
    TARGET ||--o{ ATTEMPT : "per-app reason history"
    ATTEMPT }o--|| CANONICAL_REASON : "canonicalKey (dedup/diversify)"
    ATTEMPT {
        UUID    target_id
        string  reasonLabel   "seed OR custom — the rankable key"
        string  canonicalKey  "rolls custom into the taxonomy"
        date    startedAt     "drives recency decay"
        string  outcome
    }
    TARGET ||..o{ REASON_STAT : "OPTIONAL materialized cache (later)"
    REASON_STAT {
        UUID    targetId
        string  reasonLabel
        string  canonicalKey
        double  frecency
        int     weekCount
        date    lastUsedAt
    }
```

## Example Code

> Illustrative, not compile-checked. iOS 17+. Mirrors the repo's detached-context
> stat pattern (`ChatDirector.todayStats`, `ReflectionStatsView.load`).
>
> **As-built note:** the shipped [`ReasonSuggester.swift`](../../AttentionMirror/Chat/ReasonSuggester.swift)
> diverges from the sketch below after the adversarial review: it ranks by the
> *this-week count itself* (recency-decay as tiebreak) so the inline number is
> **monotonic with chip order**, and the global prior orders only the cold-start
> case. The sketch's additive `score * confidence + prior` blend was dropped
> because the personal frecency and the prior lived on mismatched scales.

**A ranked suggestion + the suggester (frecency + prior + dedup), off-main-actor:**

```swift
struct ReasonSuggestion: Identifiable, Hashable {
    let label: String
    let canonicalKey: String
    let weekCount: Int       // for the inline "· N this wk"
    let score: Double        // frecency, for ordering
    var id: String { label }
}

enum ReasonSuggester {
    static let halfLifeDays = 14.0
    static let promoteThreshold = 3      // custom label → chip
    static let priorPseudoCount = 4.0    // shrinkage strength (cold start)

    /// Per-app ranked reasons. `seedOrder` is the cold-start fallback; `globalRate`
    /// is the user's cross-app reason mix (the prior). Runs on a detached context.
    static func rank(targetId: UUID, limit: Int,
                     seed: [(label: String, canonical: String)],
                     container: ModelContainer) async -> [ReasonSuggestion] {
        let now = Date()
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: now)!
        let windowStart = Calendar.current.date(byAdding: .day, value: -60, to: now)!

        return await Task.detached(priority: .userInitiated) {
            let ctx = ModelContext(container)
            let picks = (try? ctx.fetch(FetchDescriptor<Attempt>(
                predicate: #Predicate {
                    $0.target?.id == targetId && $0.startedAt >= windowStart
                }))) ?? []

            // frecency + this-week count, grouped by exact label
            struct Acc { var score = 0.0; var week = 0; var canonical = "" }
            var acc: [String: Acc] = [:]
            for p in picks {
                guard let label = p.reasonLabel else { continue }
                let age = now.timeIntervalSince(p.startedAt) / 86_400
                var a = acc[label] ?? Acc()
                a.score += pow(0.5, age / halfLifeDays)
                if p.startedAt >= weekAgo { a.week += 1 }
                a.canonical = p.canonicalKey ?? CanonicalTagger.tag(label)
                acc[label] = a
            }

            // candidate set: seed reasons (always eligible) + custom labels ≥ threshold
            let seedLabels = Set(seed.map(\.label))
            var candidates: [ReasonSuggestion] = []
            for (label, a) in acc where seedLabels.contains(label) || a.week >= 0 {
                let used = picks.filter { $0.reasonLabel == label }.count
                if !seedLabels.contains(label), used < promoteThreshold { continue } // gate customs
                // shrink toward the prior so 1 pick on a new app doesn't dominate
                let shrunk = a.score / (a.score + priorPseudoCount) * a.score
                candidates.append(.init(label: label, canonicalKey: a.canonical,
                                        weekCount: a.week, score: shrunk))
            }
            // seed reasons with no history yet still appear (prior/seed order)
            for (i, s) in seed.enumerated() where acc[s.label] == nil {
                candidates.append(.init(label: s.label, canonicalKey: s.canonical,
                                        weekCount: 0, score: -Double(i) * 0.001))
            }

            // diversify: at most 2 per canonical, then take the top `limit`
            var perCanonical: [String: Int] = [:]
            return candidates
                .sorted { $0.score > $1.score }
                .filter { perCanonical[$0.canonicalKey, default: 0] < 2
                          && { perCanonical[$0.canonicalKey, default: 0] += 1; return true }() }
                .prefix(limit).map { $0 }
        }.value
    }
}
```

**Integration — replace the static chip slice (0018) with ranked suggestions:**

```swift
// ReflectionChatView: computed once in startConversation(), held for the session.
@State private var suggestions: [ReasonSuggestion] = []

private func startConversation() async {
    // …existing opening turn…
    if Personalization.isEnabled {
        suggestions = await ReasonSuggester.rank(
            targetId: target.id, limit: 6, seed: SeedData.reasons,
            container: AppDatabase.shared.container)
    }
}

private var chips: [ReplyChip] {
    switch phase {
    case .awaitingReason:
        let source: [ReplyChip] = Personalization.isEnabled
            ? suggestions.map { s in
                ReplyChip(label: s.label,
                          action: .reason(label: s.label, canonicalKey: s.canonicalKey),
                          detail: s.weekCount > 0 ? "· \(s.weekCount) this wk" : nil) }
            : reasons.prefix(6).map { r in
                ReplyChip(label: r.label, action: .reason(label: r.label, canonicalKey: r.canonicalKey)) }
        return source + [ReplyChip(label: "Continue to \(target.displayName)",
                                   action: .proceed, symbol: "arrow.right", prominent: true)]
    case .deciding:
        return ChatDirector.decisionChips(target: target,
            canIntrospect: ChatDirector.followUp(canonicalKey: pendingCanonicalKey ?? "other",
                                                 round: introspectRound) != nil)
    }
}
```

**`ReplyChip` gains an optional inline detail; `ChatComposer` renders it small:**

```swift
struct ReplyChip: Identifiable, Hashable {
    let label: String
    let action: ChatAction
    var symbol: String? = nil
    var detail: String? = nil        // e.g. "· 4 this wk" (the in-the-moment mirror)
    var prominent: Bool = false
    var id: String { "\(label)#\(action)" }
}

// in the chip label HStack:
if let detail = chip.detail {
    Text(detail).font(.system(.caption2, design: .rounded)).foregroundStyle(.secondary)
}
```

## Risks And Open Questions

- **Entrenchment / greasing the autopilot (top risk).** Faster access to your
  most-tapped reason can deepen the reflex this app exists to interrupt.
  **Mitigation:** keep the **count visible** (awareness is the intervention,
  0017), cap ranking dominance (prior + ≤2-per-canonical diversity), typing stays
  one tap, and ship a **"don't rank / static order"** opt-out.
- **Instability / spatial-memory churn.** Reordering every open disorients.
  **Mitigation:** recompute per conversation only, stable top zone, hysteresis
  margin to swap, optional daily-snapshot mode.
- **Cold start.** A new app or a single pick mustn't dominate. **Mitigation:**
  Bayesian shrinkage toward a global prior, then seed order; customs gated at ≥3.
- **The count reads as shaming.** "You've said *bored* 14×" can sting (0017).
  **Mitigation:** neutral, lower-case, secondary styling; "this week" not
  "all-time"; a toggle to hide counts while keeping ranking (or vice-versa).
- **Custom-label fragmentation.** "bored", "so bored", "bored again" splitting the
  count. **Mitigation:** canonical dedup/diversify for *display*; consider ranking
  partly on canonical while still showing the exact label.
- **Privacy of custom labels.** Promoted customs can be intimate; sensitive-app
  (0002) threads must keep their gate. **Mitigation:** suggestions are on-device;
  honor `isSensitive`; never surface a sensitive-app custom label elsewhere.
- **Performance at scale.** Heavy users accrue many attempts. **Mitigation:**
  60-day window + one query per open; materialize a `ReasonStat` cache only if
  profiling demands.
- **Open — rank on label or canonical?** Lean label for display (exact words
  resurface) with canonical for dedup; revisit if fragmentation bites.
- **Open — should the prominent "Continue" chip ever carry a stat** ("opened 9/12
  times")? Possibly powerful, possibly discouraging — test framing first.
- **Open — time-of-day context?** "Bored" by day, "tired" at night could be
  context-ranked (on-device ML / FM) — a later, opt-in refinement.

## Implementation Checklist

- [x] `ReasonSuggestion` model (label, canonicalKey, weekCount, score).
- [x] `ReasonSuggester.rank(targetId:limit:seed:container:)` — detached-context;
      ranks by this-week count with a 14-day-half-life recency tiebreak.
- [x] Blend with a **global prior** (cross-app reason mix → seed order) for cold
      start; cold start never returns an empty set.
- [x] **Custom promotion** at ≥3 uses for the app (+ a recent pick), grouped
      case/space-insensitively; **diversify** by `canonicalKey` (≤2 each, "other"
      exempt).
- [~] **Stability:** computed in `startConversation()`, held for the session
      (within-session stability shipped). _Deferred: cross-session hysteresis, a
      persisted stable top zone, and a "more reasons…" disclosure._
- [x] `ReplyChip.detail` + `ChatComposer` renders a small secondary count; the
      number is **monotonic with chip order**.
- [x] Swap `ReflectionChatView` awaitingReason chips to `suggestions` (keep the
      static path when personalization is off or in the demo).
- [x] **Settings:** "Personalize suggestions" + "Show counts" toggles (default on),
      via `Personalization`.
- [~] Respect `isSensitive` (0002): per-target labels + canonical-only prior mean a
      sensitive app's custom phrase can't leak elsewhere. _Pro gating/lapse (0006)
      deferred — personalization is ungated in v1, matching the repo's posture._

## Validation Checklist

- [x] For a target you open mostly "bored", "Bored" ranks first; for one you open
      mostly on a notification, "Got a notification" ranks first — **same user,
      different per-app order**. _Verified in-sim: Instagram → "Bored"; YouTube →
      "Got a notification · 11 this wk"._
- [x] A target with no history for a reason shows the seed/prior order last, with
      no count (cold-start chips never dominate). _Verified: seed reasons with no
      app history sit last, count-less._
- [x] A custom reason picked **≥3×** (recently) for an app appears as a chip;
      below threshold it does **not**. _Verified: "Just a habit" / "Avoiding
      something" promoted; threshold + recency gate in code._
- [x] Near-duplicate customs don't crowd the slots — case/space-insensitive
      grouping + the canonical diversity cap.
- [x] The inline count is the this-week pick count, **monotonic with order**, and
      neutrally framed (lower-case, secondary, suppressed at 0 — 0017).
- [~] Order is **stable within a session** (verified — computed once per
      conversation). _Cross-session hysteresis deferred; a single pick can still
      swap adjacent chips between sessions._
- [x] Turning **"Personalize suggestions" off** restores the static seed order and
      hides counts; **"Show counts" off** keeps ranking but hides numbers
      (Settings branches + the `chips` computed property).
- [x] Ranking runs **on-device** (no network), off the main actor, and reads only
      existing `Attempt` data (no migration). _Verified: detached `ModelContext`,
      no schema change._
- [x] Sensitive-app custom labels never surface outside that app — per-target label
      loop + canonical-only prior. _Confirmed in the review's privacy pass._
- [ ] Pro lapse falls back to static order without deleting history. _Deferred with
      Pro gating._

## References

- Frecency / recency-weighted ranking: [Mozilla "Places Frecency"](https://wiki.mozilla.org/User:Jesse/NewFrecency)
  (recency-bucket weights × transition bonuses) · [`z`/frecency dir-jumper](https://github.com/rupa/z)
- Adaptive vs. static menus (predictability): [Sears & Shneiderman 1991 — *Split Menus*](https://doi.org/10.1080/01449299108924273) ·
  [Findlater & McGrenere 2004 — *Static, Adaptive, and Adaptable Menus* (CHI)](https://doi.org/10.1145/985692.985705) ·
  [Findlater & McGrenere 2008 — screen size & adaptive UIs (CHI)](https://doi.org/10.1145/1357054.1357251) ·
  the Office 2000 "smart menus" cautionary tale
- Cold-start blending: Bayesian average / shrinkage (IMDb weighted rating);
  additive (Laplace) smoothing; [Wilson score — Evan Miller](http://www.evanmiller.org/how-not-to-sort-by-average-rating.html)
- Entrenchment / position bias / exploration: [McNee et al. 2006 — *Being Accurate Is Not Enough* (CHI)](https://doi.org/10.1145/1125451.1125659) ·
  [Joachims et al. 2005 — clickthrough as implicit feedback (SIGIR)](https://doi.org/10.1145/1076034.1076063) ·
  [Craswell et al. 2008 — position-bias models (WSDM)](https://doi.org/10.1145/1341531.1341545) ·
  [Sengers et al. 2005 — *Reflective Design*](https://doi.org/10.1145/1094562.1094569) ·
  [Li et al. 2010 — contextual bandits (WWW)](https://doi.org/10.1145/1772690.1772758)
- On-device personalized suggestions: Apple Siri Suggestions / QuickType /
  Shortcuts (on-device; `INInteraction` donations) · [Apple — *Learning with Privacy at Scale* (2017)](https://arxiv.org/abs/1610.05755)
- Internal: [0018 — Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md) ·
  [0003 — Custom Question Paths / canonical tagging](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md) ·
  [0004 — Mid-Session Check-Ins (reactivity)](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md) ·
  [0005 — Visual Design (trends in the moment)](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md) ·
  [0017 — The Science of Reflection](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md)
</content>
