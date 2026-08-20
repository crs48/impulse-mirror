# Observation Windows: When Were We Watching

## Problem Statement

> "There's a difference between no reaches and no data. And maybe we want that
> in the future when doing analysis, or displaying. I know this is an edge case
> but it still feels quite important if we're looking at changes over time."
> — Ananta, Aug 2026

A zero in this app means two completely different things and the store cannot
tell them apart:

- **An observed zero.** We were watching, the automation was armed, and you did
  not reach for Instagram on Tuesday. This is a real finding, and arguably the
  best one the product can deliver.
- **An unobserved zero.** The mirror was removed on Monday. Tuesday has no
  reaches because nobody was looking.

Every chart, caption and comparison in the app treats these identically, because
the only temporal fact we record about tracking is `Target.trackedSince` — a
single `Date` whose own doc comment says it "survives untrack/re-track." After a
removal and a re-add it still points at the original date, and the blind window
in the middle leaves no trace at all.

This was a latent problem while removal was buried four taps deep in Settings.
[0074](0074_[_]_REMOVING_A_MIRROR.md) put it one tap from every mirror, and a
second phase will put bulk removal on the home screen. The gaps are about to
become common.

**It is not an edge case.** It is the missing-versus-zero distinction, and for
an app whose entire claim is "here is how this changed over time," a zero that
means "we were not looking" is a wrong answer rather than an absent one.

## Executive Summary

**Store windows, not flags.** The proposal that prompted this — keep sending a
removed app to reporting with `reaches: 0` and an `inactive` flag — is the right
instinct pointed at the wrong layer. A per-week flag cannot describe a week that
was observed until Wednesday, and to emit the flag honestly you need the very
fact we do not store. Record when we were watching; then *every* consumer,
including a flag on a digest row, is a rendering of that.

**Two bugs already exist, before any new feature.** They are not hypothetical
and they are not caused by 0074:

- [`MirrorStats.weekOverWeek`](../../AttentionMirror/Mirror/MirrorStats.swift)
  computes `hasFullPriorWeek` as "is the earliest reach older than the window" —
  using *first reach* as a stand-in for *when we started watching*. An app
  tracked for months that happened to go quiet reports `false` and silently
  drops its comparison; an app tracked yesterday whose first reach was yesterday
  reports... the same. The concept this doc proposes is already being faked, badly.
- [`RealWeekDigest.appWeeks`](../../AttentionMirror/Review/RealWeekDigest.swift)
  builds each app's comparison from `priorCounts[name] ?? 0`, so an app that was
  not tracked last week is described to the AI writer as **"up from 0 last
  week."** That is a fabricated trend, in the user's weekly review, in prose.

**Pause is not a gap, and that matters.** A paused app still records reaches
with `intercepted == false` (0067) — observed, silent, counted. The only thing
that blinds us is removal, plus the time before tracking ever started. That
keeps the scope small and well defined.

**Reaches are their own evidence.** Any instant with a reach was, by
construction, observed. That gives the backfill a spine: existing stores can be
migrated to something defensible rather than something guessed.

**Recommended shape:** a `TrackingPeriod` child of `Target` — `start`, optional
`end` — opened on track, closed on removal, untouched by pause. Then "was this
app observed on day D" is a point-in-interval test, and the charts, the trend
caption, the digest comparison and any future analysis all read the same source.

**One honest limit to write down:** a window records *that we were asking to be
told*, not that the automation was working. A user who tracked an app and never
finished the Shortcuts setup has a window with no observation in it. That is a
separate axis (`AutomationVerification.hasFired`), and conflating them would
trade one false confidence for another.

## Current State In The Repository

### What we record about time

| Fact | Where | Read by |
|---|---|---|
| When tracking first began | [`Target.trackedSince`](../../AttentionMirror/Model/Target.swift) — one `Date`, survives untrack/re-track | **Nothing**, outside `MigrationTests` |
| When each reach happened | `Reach.at` | Everything |
| Whether a reach was intercepted | `Reach.intercepted` | `MirrorView.pausedNote`, the mirror's honesty line |
| Whether tracking is on **right now** | `Target.isTracked` | Home query, the seams, the digest (0074) |
| When tracking stopped or resumed | **nowhere** | — |

`WebTarget` carries the same `trackedSince` with the same limitation, so a
future web un-park inherits the problem rather than dodging it.

### The consumers that would change

Every statistic on the mirror derives from a reach array with no notion of
coverage:

- [`MirrorView.dailyReaches(lastDays:)`](../../AttentionMirror/Mirror/MirrorView.swift)
  → `MirrorStats.dailySeries`, which explicitly includes empty days "so the bars
  show the gaps rather than silently compressing them." Correct for observed
  zeros, actively misleading across a removal gap.
- `MirrorView.trendNote` → `MirrorStats.weekOverWeek` (the faked coverage test
  above).
- `MirrorStats.byHour` / `peakWindowStart` — the trigger window is described as
  "a trait, not a trend," drawn from all time. A long unobserved stretch skews
  it silently.
- `MirrorView.pausedNote` — **the precedent to copy.** It already says the
  honest thing about a different kind of blindness: "One of these slid by while
  reflections were paused." An unobserved-days note is the same move.
- `RealWeekDigest.appWeeks` — the fabricated comparison above.
- `HomeScroll` counts and the dot plot — today only, so mostly immune.

### The schema position

[`SchemaHistory.swift`](../../AttentionMirror/Model/SchemaHistory.swift) holds
`SchemaV1`, `V2` and `V3` on this branch, with `MirrorMigrationPlan` staging
them. CLAUDE.md's discipline is absolute: every model change needs a new
`VersionedSchema` plus a stage, or existing stores crash instead of migrating.

**Sequencing, decided (Ananta, Aug 2026): this is `SchemaV4`.** A `SchemaV4`
also exists on the catalog-key re-key branch
(`claude/icloud-shortcut-links-0de581`, device test pending); that one gets
renumbered when it lands. Recorded here because the losing branch will not
discover the collision on its own — nothing in Swift or the tests catches two
`VersionedSchema`s claiming one version until a store tries to migrate.

The sync-readiness rules from 0065 constrain the model itself: no
`@Attribute(.unique)`, every attribute optional or defaulted, every relationship
optional with an inverse, no `.deny` delete rules. A `TrackingPeriod` satisfies
all four naturally.

## External Research

- **This is the standard missing-versus-zero problem, and the standard answer is
  an observation mask.** The distinction is explicit in time-series practice: a
  zero that represents an actual observation should stay zero, while data that
  were never collected are a different thing entirely, and the usual mechanism
  is a binary indicator carried alongside the series so a consumer can tell
  observed-zero from not-collected. Substituting zero for missing "can skew the
  data's distribution and yield biased estimates" and is not recommended without
  a compelling reason — which is precisely what the app does today, and what
  `appWeeks` then renders as prose.
  ([Towards Data Science — handling time series missing data](https://towardsdatascience.com/how-to-handle-time-series-missing-data-d45e9aaae72c/),
  [Data imputation demystified](https://medium.com/@aaabulkhair/data-imputation-demystified-time-series-data-69bc9c798cb7),
  [CoIFNet (mask matrices for observed-vs-missing)](https://arxiv.org/pdf/2506.13064))
- **An interval table is the ordinary shape for "when was this instrumented."**
  Validity intervals / effective-dating are the standard relational answer to
  "was this entity under observation at time T," and they beat a per-row flag
  precisely because the question is asked at arbitrary granularity after the
  fact.
- **The app already contains the pattern twice.** `pausedNote` annotates a
  window we were quiet in, and `hasFullPriorWeek` suppresses a comparison it
  cannot support. Neither needs inventing; both need a real input.

## Key Findings

1. **The flag is an output, the window is the input.** `inactive: true` on a
   digest row cannot express a week that was half-observed, and cannot be
   emitted at all without the record it is standing in for.
2. **Two live bugs, today.** `weekOverWeek` fakes coverage from the first reach;
   `appWeeks` tells the AI writer an app is "up from 0 last week" when the truth
   is that we were not watching. The second one reaches the user as prose.
3. **Only removal blinds us.** Pause counts. Cooldown echoes are the same reach.
   Scope is: before `trackedSince`, and inside removal gaps.
4. **Reaches prove observation.** Any instant with a reach was observed, so a
   migration can reconstruct a defensible floor instead of guessing.
5. **A window is intent, not proof.** Tracking on with a broken Shortcuts setup
   is a window with nothing in it. `AutomationVerification.hasFired` is the
   adjacent fact; keep the two axes separate.
6. **The renderings already have homes.** `pausedNote` shows how to say it;
   `hasFullPriorWeek` shows how to withhold a comparison. This is mostly wiring
   a real input into existing shapes.
7. **It is a schema change with a queue.** New `VersionedSchema` + stage, and
   `SchemaV4` is spoken for on another branch.

## Options And Tradeoffs

### A. Where the fact lives

| Option | For | Against |
|---|---|---|
| **A1 · `TrackingPeriod` child of `Target` (`start`, `end?`)** ✅ | The stored shape matches the question every consumer asks ("was D inside a window"). Handles N removals exactly. Trivially CloudKit-legal: optional attrs, optional relationship with inverse, cascade delete. Small: two fields. | Closing a period mutates a row, so two synced devices could both write an `end`. Benign (both write near-identical timestamps, last-writer-wins), but it is not append-only like `Reach`. |
| A2 · Append-only event log (`TrackingEvent { targetId, kind, at }`) | Matches the house's append-only instinct; can record *why* (removed, re-added, and later: paused, setup completed). Never mutates. | Every consumer folds events into intervals on every read. The fold is easy to get subtly wrong (unpaired events, clock skew), and it would be written once per consumer or once in a helper that then *is* A1 with extra steps. |
| A3 · Two dates on `Target` (`trackedSince`, `untrackedAt`) | Cheapest possible; no new model. | Remembers only the most recent removal. Three removes and the middle windows are gone forever. Solves the demo, not the problem. |
| A4 · A codable `[DateInterval]` attribute on `Target` | One field, no relationship, no inverse to declare. | Opaque to queries and predicates; every read decodes the blob. CloudKit stores it as a byte field, so no server-side reasoning ever. |
| A5 · Flag on the digest only (the original idea) | No schema change at all. | Cannot express partial weeks; needs the missing fact to be emitted honestly; grows a tombstone row per removed app forever, all of it going to the writer. **This is the output of A1, not an alternative to it.** |

### B. What opens and closes a window

| Event | Window | Why |
|---|---|---|
| First tracked | opens | — |
| Re-added after removal | opens a **new** period | The gap is the point; do not extend the old one |
| Removed (0074) | closes | The only thing that stops observation |
| Paused, global or per-app | **no change** | Paused reaches are still recorded (`intercepted == false`); the days are observed |
| Cooldown echo | no change | Same reach, by definition |
| Automation deleted in Shortcuts, or app deleted from the phone | **invisible to us** | The honest limit in Key Finding 5 |

### C. How a gap is rendered

| Option | For | Against |
|---|---|---|
| **C1 · Omit the bar, and add a caption naming the gap** ✅ | Exactly the `pausedNote` pattern the mirror already uses. Flat, no new visual vocabulary, no softness. | A missing bar and a zero bar look similar at a glance; the caption carries the weight. |
| C2 · Draw the day in a muted/hatched treatment | Unambiguous at a glance. | Invents a chart idiom, and hatching is texture — foreign to a design system of flat fills and hard edges. |
| C3 · Compress the axis to observed days only | No gap to explain. | Lies differently: a 14-day chart that silently spans 20 calendar days. |
| C4 · Say nothing, just omit | Simplest. | The user sees a shorter history with no reason given. |

### D. What a partial window does to a comparison

| Option | For | Against |
|---|---|---|
| **D1 · Withhold the comparison when either window is not fully observed** ✅ **decided** | `weekOverWeek` already has this exact escape hatch (`hasFullPriorWeek`) and the caption already handles its absence gracefully. Replaces a fake coverage test with a real one. | A user who removes and re-adds loses trend copy for a fortnight. Accepted (Ananta): silence is the correct answer, and the caption already reads well without a comparison because a young history produces the same shape. |
| D2 · Compare anyway, annotate the coverage | Keeps the number. | "Up 40%, but we only watched four of those days" is a sentence nobody can act on. |
| D3 · Normalise to a per-observed-day rate | Statistically the most defensible. | Rates are a new unit for a product that has stayed in whole countable reaches everywhere. Big voice change for a rare case. |

### The model

```mermaid
erDiagram
    TARGET ||--o{ TRACKING_PERIOD : "was observed during"
    TARGET ||--o{ REACH : "recorded"
    TARGET {
        UUID id PK "permanent, pinned by Shortcuts"
        string displayName
        bool isTracked "the CURRENT state; periods are the history of it"
        date trackedSince "kept: the first-ever start"
    }
    TRACKING_PERIOD {
        UUID id PK
        date start "track or re-add"
        date end "nil while open; set on removal"
    }
    REACH {
        date at "itself evidence that this instant was observed"
        bool intercepted "false = paused, but still observed"
    }
```

```mermaid
stateDiagram-v2
    [*] --> Observed: add a mirror (open a period)
    Observed --> Silenced: pause
    Silenced --> Observed: resume
    note right of Silenced
        STILL OBSERVED. Reaches are recorded with
        intercepted == false. No period boundary.
    end note
    Observed --> Blind: Remove Mirror (close the period)
    Blind --> Observed: add it back (open a NEW period)
    note right of Blind
        The only unobserved state. Days here have
        no reaches because nobody was looking, and
        today nothing in the store says so.
    end note
```

```mermaid
flowchart LR
    subgraph Today["What the bars say today"]
        A["Mon 3"] --- B["Tue 0"] --- C["Wed 0"] --- D["Thu 0"] --- E["Fri 2"]
    end
    subgraph Truth["What actually happened"]
        A2["Mon 3 observed"] --- B2["Tue 0 observed"] --- C2["Wed removed"] --- D2["Thu not watching"] --- E2["Fri re-added, 2"]
    end
    Today -->|"Tue and Thu are the same bar<br/>and mean opposite things"| Truth
```

## Recommendation

**A1 + B + C1 + D1**, in three phases. Phase 1 is the record; nothing else can
be honest without it.

**Phase 1 — record the windows**

1. New `TrackingPeriod` model: `id`, `start`, optional `end`, optional inverse
   relationship to `Target`, cascade from `Target`. All four sync rules
   satisfied by construction.
2. New `VersionedSchema` (V4 or V5 — see the sequencing note) plus a migration
   stage, and a `MigrationTests` case proving a real on-disk store carries over.
3. Backfill, using reaches as evidence rather than guessing:
   - **Tracked target:** one open period `[trackedSince, nil]`. Defensible —
     `trackedSince` survives re-tracking, so this may overstate coverage across
     an old gap we never recorded. Say so in the migration comment; there is no
     honest alternative for history we did not keep.
   - **Untracked target with reaches:** one closed period
     `[trackedSince, lastReach.at]`. The last reach is the last instant we can
     *prove* we were watching. Understates rather than overstates, which is the
     right direction to be wrong in.
   - **Untracked target with no reaches:** no period. We genuinely never
     observed anything.
4. Open and close from the two places that already exist: `TrackedAppsView.open`
   and the mirror's `remove()` / `AppSetupView`'s untrack. One helper on
   `Target`, so a third door cannot forget.
5. `Target.pruneResidue` stays exactly as is — periods are not residue, they are
   the record.

**Phase 2 — stop lying**

6. `MirrorStats.weekOverWeek` takes coverage as an input and `hasFullPriorWeek`
   becomes a real answer instead of a first-reach proxy.
7. `RealWeekDigest.appWeeks` omits the comparison for an app whose prior window
   was not fully observed, instead of saying "up from 0 last week."
8. A `WeeklyDigest` coverage field, so the writer can be told rather than
   inferring. **This is where Ananta's `inactive` flag arrives** — as a
   rendering of the windows, at whatever granularity the digest wants.

**Phase 3 — show it**

9. `dailySeries` marks a day unobserved rather than zero; the mirror omits the
   bar and adds an `unobservedNote` in the `pausedNote` voice, scoped to the
   same 14 days the bars cover.
10. `byHour` / `peakWindowStart` describe the observed span, or say how much of
    the history they cover.

**Deferred deliberately:** normalising to per-observed-day rates (D3), and
recording setup-completeness as a second coverage axis. Both are real; neither
blocks an honest zero.

## Example Code

### The model

```swift
/// When we were actually watching an app (0075).
///
/// A `Reach` proves we saw something; nothing until now recorded the stretches
/// where we saw *nothing because nobody was looking*. Without these, a zero on
/// the mirror's bars means either "you did not reach for it" or "the mirror was
/// removed that week", and every trend built on top inherits the ambiguity.
///
/// **Pause does not bound a period.** A paused app still records its reaches
/// (`intercepted == false`, 0067) — those days are observed and silent, which
/// is a different fact and already has its own line on the mirror. Only removal
/// closes a window.
///
/// A period records that tracking was ON, which is not the same as the
/// Shortcuts automation working. An app tracked but never set up has a window
/// with nothing in it; `AutomationVerification.hasFired` is that separate axis.
@Model
final class TrackingPeriod {
    var id: UUID = UUID()
    /// When tracking started, or restarted after a removal.
    var start: Date = Date()
    /// `nil` while the window is open. Set when the mirror is removed.
    var end: Date?
    var target: Target?

    init(start: Date = Date(), end: Date? = nil, target: Target? = nil) {
        self.id = UUID()
        self.start = start
        self.end = end
        self.target = target
    }

    func covers(_ date: Date) -> Bool {
        date >= start && (end.map { date < $0 } ?? true)
    }
}
```

### Opening and closing in one place

```swift
extension Target {
    /// The open window, if we are watching right now.
    var openPeriod: TrackingPeriod? { periods.first { $0.end == nil } }

    /// Idempotent: re-tracking an app that is somehow already open must not
    /// stack two windows, or every coverage test double-counts.
    func beginObserving(at now: Date = Date(), in ctx: ModelContext) {
        guard openPeriod == nil else { return }
        ctx.insert(TrackingPeriod(start: now, target: self))
    }

    func endObserving(at now: Date = Date()) {
        openPeriod?.end = now
    }

    /// Was this app under observation for the whole of `interval`? The question
    /// `weekOverWeek` has always wanted to ask and has been approximating with
    /// "is the earliest reach old enough".
    func fullyObserved(_ interval: DateInterval) -> Bool {
        periods.contains { p in
            p.start <= interval.start && (p.end.map { $0 >= interval.end } ?? true)
        }
    }
}
```

### The digest's fabricated comparison, fixed

```swift
if !firstWeek, observedLastWeek.contains(name) {
    let before = priorCounts[name] ?? 0
    comparison = ...
}
// else: no comparison at all. An app we were not watching last week is not
// "up from 0" — 0 was never measured. Saying so to the writer is how it ends
// up in the user's review as a sentence.
```

## Risks And Open Questions

- **Schema number collision.** `SchemaV4` is claimed by the catalog re-key on
  `claude/icloud-shortcut-links-0de581`. Decide the order before either merges.
- **The backfill overstates old gaps.** A store that already contains a
  remove/re-add cycle has no record of it, so a tracked target's backfilled
  period claims coverage it may not have had. Unavoidable, and the migration
  comment should say it plainly rather than let a future reader trust it.
- **A window is intent, not proof.** Tracked-but-never-set-up looks identical to
  tracked-and-working. Adding setup state as a second axis is a real follow-on;
  do not quietly fold it into this one.
- **Trend copy will disappear for a fortnight after a re-add**, correctly, and
  will read as a bug to anyone who does not know why. Consider whether the
  absence needs its own sentence rather than silence.
- **Sync semantics of closing a window.** Two devices could each write an `end`.
  Benign under last-writer-wins, but it is the first mutable-on-close row in a
  store whose other event type is strictly append-only. Worth a line in the 0065
  rules when sync is actually enabled.
- **The export.** `ReflectionsExport` is `schemaVersion` 5; adding windows makes
  it 6, and an export without them is exactly the ambiguity this doc is about.
- **The research corpus** (parked) publishes `app × category × hour × reaches`
  with no notion of coverage, so a revived corpus would aggregate unobserved
  zeros across users. Not this doc's problem to fix, but it is this doc's
  problem to have flagged.
- **`trackedSince` and period starts mean different things — keep both**
  (Ananta, Aug 2026). `trackedSince` is the **first-ever** start and never moves
  again; each period carries **its own** start, and a re-added app's newest
  period starts later. So `trackedSince == periods.map(\.start).min()`, which
  makes it derivable but not redundant: it answers "how long has this person
  been paying attention to this app", which survives every removal, while
  periods answer "when were we actually watching". Two questions, two fields.
  The invariant is worth a test, because a backfill that gets it wrong is
  invisible until someone reads a "tracked since" label that moved.

## Implementation Checklist

**Phase 1 — the record**

- [x] Add `TrackingPeriod` (`id`, `start`, `end?`, `target?`) with an inverse
      cascade relationship on `Target`, honouring all four 0065 sync rules.
- [x] `SchemaV4` in `SchemaHistory.swift` plus a `MirrorMigrationPlan` stage
      (number decided; the catalog-key branch renumbers when it lands).
- [x] Backfill in the migration: open period for tracked targets, closed at the
      last reach for untracked targets that have reaches, nothing for untracked
      targets with none. Comment the overstatement honestly.
- [x] `Target.beginObserving` / `endObserving` / `fullyObserved`, with
      `beginObserving` idempotent.
- [x] Call them from the doors. Opening moved to `MirrorCreation.track` and
      `.retrack` — main extracted those after this doc was written, and one
      creation point means a fourth door cannot forget. Closing: the mirror's
      `remove()` and both of `TrackedAppsView`'s untrack paths.
- [x] `MigrationTests`: a real on-disk V(n-1) store gains correct periods.
- [x] Tests: pause opens and closes nothing; remove/re-add yields two disjoint
      periods; `fullyObserved` is false across a gap and true either side.
- [x] Test the invariant `trackedSince == periods.map(\.start).min()`, through a
      remove/re-add cycle and through the backfill.

**Phase 2 — stop lying**

- [x] `MirrorStats.weekOverWeek` takes coverage; `hasFullPriorWeek` stops being
      a first-reach proxy.
- [x] `RealWeekDigest.appWeeks` omits the comparison for an unobserved prior
      week. Test that "up from 0 last week" cannot be produced for one.
- [ ] Coverage on `WeeklyDigest`, and the writer prompt told what it means.
      **Not done** — the comparison is now withheld rather than fabricated,
      which is the correctness half; telling the writer *why* a comparison is
      absent is the next increment.
- [x] Fixture/golden regeneration for the digest change. Not needed: the
      fixtures' apps are all fully observed, so no recorded digest moved.

**Phase 3 — show it**

- [x] `MirrorStats.dailySeries` distinguishes unobserved from zero.
- [x] The mirror omits unobserved bars and adds `unobservedNote`, in the
      `pausedNote` voice, scoped to the charted window.
- [ ] `byHour` / `peakWindowStart` state the span they cover. **Not done** —
      the trigger window is described as all-time and a long gap skews it
      silently. Left deliberately: it needs a copy decision about what an
      all-time chart says when "all time" has holes.

## Validation Checklist

- [ ] Add an app, remove it, re-add it: two periods, disjoint, with the gap
      between them.
- [ ] Pause an app for a day: still one period, unbroken.
- [ ] Upgrade a real pre-migration store: tracked apps get an open period,
      previously-removed apps with history get one ending at their last reach.
- [ ] A re-added app's mirror draws no bars across the gap and says why.
- [ ] A week that was half-observed produces no week-over-week claim, on the
      mirror or in the review.
- [ ] The review never says "up from 0 last week" for an app that was not
      tracked last week.
- [ ] An app tracked but never set up in Shortcuts still reads as observed, and
      that is understood rather than surprising (Key Finding 5).
- [ ] Full suite green from the main checkout.

## References

**In this repository**

- [`Model/Target.swift`](../../AttentionMirror/Model/Target.swift) — `trackedSince`, `isTracked`, and the 0074 tombstone rule.
- [`Model/SchemaHistory.swift`](../../AttentionMirror/Model/SchemaHistory.swift) — V1/V2/V3 and the migration discipline.
- [`Mirror/MirrorStats.swift`](../../AttentionMirror/Mirror/MirrorStats.swift) — `dailySeries`, `weekOverWeek` and its first-reach coverage proxy.
- [`Mirror/MirrorView.swift`](../../AttentionMirror/Mirror/MirrorView.swift) — `dailyReaches`, `trendNote`, and `pausedNote`, the pattern for saying this out loud.
- [`Review/RealWeekDigest.swift`](../../AttentionMirror/Review/RealWeekDigest.swift) — `appWeeks` and the "up from 0 last week" fabrication.
- [`Review/WeeklyDigest.swift`](../../AttentionMirror/Review/WeeklyDigest.swift) — where a coverage field would live.
- [`Core/AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift) — the separate axis.

**Prior explorations**

- [0074 — Removing A Mirror](0074_[_]_REMOVING_A_MIRROR.md) — made removal one tap, which is what turns this from latent to live.
- [0067 — Per-App Pause](0067_[_]_PER_APP_PAUSE.md) — why paused days are observed, not blind.
- [0065 — iCloud Sync](0065_[_]_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md) — the four model rules any new entity must satisfy.
- [0054 — Dead Data Purge And Honest Names](0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md) — where `trackedSince` was restored, and the migration plan it introduced.

**External**

- [Towards Data Science — How to handle time series missing data](https://towardsdatascience.com/how-to-handle-time-series-missing-data-d45e9aaae72c/)
- [Data imputation demystified — time series](https://medium.com/@aaabulkhair/data-imputation-demystified-time-series-data-69bc9c798cb7)
- [CoIFNet — mask matrices to separate observed values from missing ones](https://arxiv.org/pdf/2506.13064)
