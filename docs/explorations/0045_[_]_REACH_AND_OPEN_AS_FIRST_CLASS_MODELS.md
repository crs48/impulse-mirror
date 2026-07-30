# Reach And Open As First Class Models

> **Superseded in part by 0054 (July 2026).** The `Open` half of this design
> was removed: whether a reach "opened" is not a metric the product tracks any
> more, so the `Open` model, the opens counts, and every consumer of them are
> gone. The `Reach`-as-cooldown-bounded-session concept below still stands.
> See `0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md`.

## Problem Statement

Three things about the current data model are confusing or duplicative, and one of
them already cost us data:

1. **Reflection text lives in two places.** The words are written to *both*
   `Attempt.reasonLabel` and `JournalEntry.transcript` — the same string, no single
   source of truth. Worse, features read different copies: the mirror's "In your
   words" reads `JournalEntry.transcript` (`MirrorView`), the weekly review reads
   `Attempt.reasonLabel` (`RealWeekDigest`). When the reach data was reset but the
   journals survived, the two diverged and the review went silently empty.

2. **`outcome` conflates three orthogonal axes.** `interception | cooldown | paused`
   is really a packed encoding of *(is it a reach?, is it an open?, did we
   intercept?)*. Reasoning about it means unpacking that in your head every time, and
   the reaches-vs-opens partitioning (`resolvesId`, `MirrorStats` filtering cooldown
   rows out) falls out of that packing rather than being stated plainly.

3. **Dead weight.** `JournalEntry` carries audio metadata (`fileRelPath`,
   `durationSec`) we've decided we don't need — once transcribed, the audio can go.
   `Attempt.canonicalKey` denormalizes an on-device tag onto every row for a mirror
   feature (reason buckets) we don't currently use and may never. Both exist only to
   optimize things that aren't features yet.

This supersedes the data-model half of [[0044-reaches-and-opens-from-the-firing-stream]]:
0044 got the *firing stream* insight right (opens are their own OS-grounded events,
not a verdict we stamp), but kept the packed `Attempt`+`outcome`+`resolvesId` shape
and left the `JournalEntry` duplication untouched. This is the consolidation pass.

## Executive Summary

Collapse to **two clean models with a 1:N relationship**:

- **`Reach`** — one per distinct attempt to use the app (a cooldown-bounded session).
  Holds the reflection text directly, as its single home.
- **`Open`** — one per actual app-foreground event. A child of the reach it belongs
  to. Opens can be multiple per reach (repeated foregrounds inside one cooldown).

Deleted entirely: the `JournalEntry` table, `canonicalKey`, all audio metadata, the
`Outcome` enum, and `resolvesId`. Reflection text has exactly one home; opens are
first-class and countable in multiples; the three firing cases each have one
representation.

## The ontology (the load-bearing distinction)

Separate the **signal you observe** from the **events you persist**:

- **Firing** — the raw automation event. Fires every time the user tries to open the
  app. *Transient* — the input to the gate, not (necessarily) stored.
- **Reach** — a distinct attempt. Persisted.
- **Open** — the app foregrounding. Persisted.

Reach and open are **orthogonal**, and "intercepted" is a third independent axis. A
firing resolves into exactly one of these:

| Firing lands as | New reach? | Open? | Intercepted? |
|---|---|---|---|
| **Interception** | yes | no | yes |
| **Cooldown** | no | yes (on the prior reach) | no |
| **Paused** | yes | yes (on itself) | no |

Invariant: **every `Open` has a parent `Reach`.** There is no open without a reach —
to open the app you had to attempt it. "An open without a reach" (the cooldown case)
means *this firing is not a new reach*; the open still belongs to the reach that
started the session.

### The one definition to nail down

**A reach is a cooldown-bounded session, not a raw tap.** The cooldown window is what
decides "new reach" vs. "another open of the same reach." This is what stops a burst
of re-opens from inflating the reach count while still capturing each open. If this
ever changed to "every tap is a reach," cooldown opens would become reaches and the
model collapses. This assumption is load-bearing and belongs on the tin.

## The model

```swift
@Model
final class Reach {                 // one per distinct attempt (a cooldown-bounded session)
    @Attribute(.unique) var id: UUID
    var target: Target?
    var webTarget: WebTarget?       // set instead of target for surface == "safariExt"
    var at: Date
    var surface: String             // appIntent | safariExt | manual | ...
    var intercepted: Bool           // did we show the reflection screen? false = slid through while paused
    var reflection: String?         // their words; only possible when intercepted; nil = skipped
    var inputMethod: String?        // typed | spoken | mixed; nil when no words
    var isSensitive: Bool           // from the target; gates sharing/export of `reflection`
    @Relationship(deleteRule: .cascade, inverse: \Open.reach) var opens: [Open] = []
}

@Model
final class Open {                  // one per actual foreground event
    @Attribute(.unique) var id: UUID
    var at: Date
    var reach: Reach?
}
```

Decision — **`Open` as a full model, not `var opens: [Date]` on `Reach`.** We want to
capture opens as data: first-class rows are trivially queryable/aggregatable (e.g. an
opens-per-hour histogram) and leave room for per-open metadata later (dwell time,
foreground vs. widget tap). The array is simpler but can't do those; not worth it
here.

## The recording rule (firing → rows)

One rule, applied to every firing for target T at time `now`, replaces the
`SilentOpen.log(outcome:)` seam:

1. **Is there a live reach for T within the cooldown window?**
   - **Yes** → create an `Open(at: now)` on it. *(cooldown; this is where multiple
     in-window opens accumulate)*
   - **No** → create a new `Reach(at: now, ...)`, then:
     - **not paused** → `intercepted = true`; show the screen; no open yet. The
       eventual "proceed" is a *later* firing that lands as a cooldown open on this
       reach.
     - **paused** → `intercepted = false`; attach one `Open(at: now)` immediately.

`InterceptionGate.decide` is unchanged in spirit (present vs. silent); only what the
silent branch *records* changes. The interception `Reach` is still logged eagerly by
the reflection screen the moment it appears. The macOS / web paths that open directly
create the `Open` themselves rather than waiting on an automation echo.

## Counting (reads straight off the rows, no partitioning)

- **Reaches** = `Reach` rows. (A `manual` reach — started from the mirror, not by
  reaching — counts only if `!opens.isEmpty`; the existing rule, now a one-liner.)
- **Opens** = `Open` rows (multiples included).
- **Interceptions** = `Reach` where `intercepted`.
- **Converted** = `Reach` where `!opens.isEmpty`.
- **"In your words" / journal / review reflections** = `Reach` where `reflection != nil`
  (and `!isSensitive` for anything shared) — one source, no more table-mismatch.

"Some reaches are opens" reads, precisely, as "a paused reach *has* a coincident
open" — keeping reach and open as separate rows (rather than one row that *is* both)
is what keeps the paused case from being a special shape.

## Migration

The `Attempt` → `Reach` change is **not lightweight-migratable** (renamed entity, new
required fields, dropped fields), same class of change that silently dropped the
historical reaches. There is no migration plan in the project. Two parts:

1. **Accept the reset.** The local store's existing `Attempt`/`JournalEntry` rows are
   discarded. Data is not precious on this prototype; no back-migration is written.
2. **Fix the underlying landmine.** `AppDatabase` currently `fatalError`s if the
   container can't open. Add a **destructive-reset fallback**: on init failure,
   delete the store file(s) and recreate. This turns every future breaking schema
   change into a clean reset instead of a crash — the real defect behind the data
   loss (there was never any guardrail, lightweight or otherwise).

If data preservation ever *does* matter, the robust answer is a `VersionedSchema` +
`SchemaMigrationPlan`; explicitly out of scope here.

## Change list (~16 Swift files + infra)

- **Models** — add `Reach.swift`, `Open.swift`; delete `Attempt.swift`,
  `JournalEntry.swift`.
- **Store** — `AppDatabase` schema → `{Target, Reach, Open, WebTarget, WebVisit,
  CheckInResponse}`; add destructive-reset fallback.
- **Recording seam** — rewrite `SilentOpen.log` into the firing→rows rule; update its
  callers: `DeepLinkRouter`, `ReflectAllAppsIntent`, `ReflectBeforeOpeningIntent`,
  `MacActivationObserver`, `QuickReflectionView` (macOS direct open).
- **Reflection writers** — `QuickReflectionView`, `WebReflectionView`: create `Reach`,
  write `reflection`, record `Open`. Drop `JournalEntry`, `canonicalKey`, the tagger
  prewarm.
- **Readers** — `MirrorStats` (reaches/opens over `Reach`/`Open`), `MirrorView`
  ("in your words" from `Reach.reflection`), `JournalsListView` + `JournalStore`
  (reaches with `reflection != nil`), `TaggerTestView` (repoint to `Reach.reflection`
  or retire), `AttemptsExport`, `RealWeekDigest`, `DemoSeed`.
- **Infra** — `project.yml` regen (`./scripts/gen.sh`), `PauseTests` rewrite.
- **Untouched** — `scripts/dialogue-*` reference a *different* `canonicalKey` on the
  old dialogue trees; unrelated.

## Open questions / deferred

- **`intercepted` flag** — kept so we can tell "we showed the screen" from "slid
  through while paused" (pause-effectiveness analytics). Drop it if that's never a
  question and treat every non-manual row as a reach.
- **`target` + `webTarget`** — still two optional refs with an "exactly one is set"
  invariant every reader respects. A single polymorphic target reference would remove
  it. Deferred; not part of this pass.
- **Raw firing log** — `Reach` + `Open` capture everything meaningful; a persisted
  `Firing` audit table (every firing, including swallowed self-opens) is an
  analytics-debugging want, not a modeling need. Left out.

## Checklist

- [x] `Reach` + `Open` models added; `Attempt` + `JournalEntry` deleted
- [x] `AppDatabase` schema updated + destructive-reset fallback
- [x] `SilentOpen` rewritten to the firing→rows rule; all 5 callers updated
- [x] `QuickReflectionView` / `WebReflectionView` create `Reach`/`Open`, drop journal + tag
- [x] `MirrorStats` reaches/opens over the new rows
- [x] `MirrorView`, `JournalsListView`, `JournalStore`, `TaggerTestView` repointed
- [x] `AttemptsExport`, `RealWeekDigest`, `DemoSeed` migrated
- [x] `project.yml` regenerated; `PauseTests` rewritten (+ `WebTrackingTests` schema, `Target.reaches` relationship)
- [x] Builds (`build-for-testing`, iPhone Air sim)
- [x] Unit tests executed (2026-07-26): full iOS suite green, 161 tests, 0 failures (`PauseTests` covers reaches/opens incl. multi-open)
- [x] Device-verified (2026-07-25): reach/open counts correct across interception, cooldown (incl. multi-open), and paused; clean first-launch store reset; wrapped review flow works on a real week
