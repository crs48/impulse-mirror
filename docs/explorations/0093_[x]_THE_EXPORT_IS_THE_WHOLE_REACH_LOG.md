# The Export Is The Whole Reach Log: Every Reach, Not Only The Worded Ones

## Problem Statement

Ananta exported her data and found the JSON held reflections only. That was
literally true: `ReflectionsExport.write` fetched with

```swift
predicate: #Predicate { $0.reflection != nil && $0.reflection != "" }
```

so the file carried one row per reach **that carried words** and silently
dropped the rest — every skipped intercept, every reach that slid through
while paused (`intercepted == false`), every after-closing question tapped and
abandoned. On a real log those are the majority: `ReachRow.words` in the lab
has always documented `""` as "the reach was a skip, which is most of a real
week".

The consequence that makes it a defect rather than a scope choice: **the file
could not reproduce the number the app itself shows.** `MirrorStats.reaches`
counts every reach except `manual` and `closeIntent`, worded or not. So the
export could be read but not analysed — no rate, no denominator, no agreement
with the mirror. The flag `intercepted`, the only record of the paused
slide-through, had no way out of the device at all.

Ananta's framing, 2026-10-05: "I want the data to be really useful for
analysis. It should have all of that. The user needs to be able to crunch that
data." Plus two constraints: don't include rows that double count one open,
and stop censoring anything that was being withheld.

## Executive Summary

Five moves, all shipped.

1. **The predicate goes.** Every stored reach exports. Schema bumps to **7**,
   and the payload's array is `reaches`, not `reflections`, because the old
   name described the old contents.
2. **A wordless row says so**: `inputMethod` is total now, never null —
   `"none"` for a reach with no words, `"unknown"` for words whose provenance
   a pre-`inputMethod` store never recorded. Ananta's suggestion, and it means
   an analysis groups on a column instead of special-casing null.
3. **Three new columns.** `intercepted` (did a surface appear, or did the app
   slide open silently), `counted` (the app's own counting boundary), and
   `appKey` (the frozen catalog key from 0091, so a rename does not split one
   target in two).
4. **`counted` is the answer to double counting**, rather than dropping rows.
   See the decision below.
5. **The share drawer became a manifest**, because a file this complete
   deserves a sentence about what is in it before it leaves the device.

Nothing is redacted. There was nothing left to un-censor: the per-target
`isSensitive` flag died in 0054 and full text already exported. The only rows
withheld are `demoSeed` and `preview`, which are DEBUG fabrications rather
than the user's data.

## The Double-Counting Decision

Ananta asked for rows that double count an open to be left out. Two findings
from reading the firing paths:

**The echo she had in mind does not exist as a row.** Intercept → "Open" calls
`QuickReflectionView.openTarget()`, which saves the words and stamps
`RetriggerGuard` *before* launching. The launch re-fires the automation, which
hits `InterceptionGate.decide` → `shouldReflect` false → `.silent(.cooldown)`
→ `SilentOpen.record` returns without inserting. Intercept → back / ✕ stamps
the same way in `closeToMirror()`. **One row either way.** The stamp is armed
at the hand-off moment rather than when the screen appeared, so a long
reflection cannot let the 20s window expire before the echo lands. The 0090
Minimal path is the same shape by a different route: the notification's reach
is minted once by `SilentOpen.recordAsked` and a tap-through *adopts* it.

**What does exist is two kinds of row that are not reaches**: `manual`
(journaling, started from the mirror) and `closeIntent` (a note about a session
whose reach was already counted at the open). Those are the pair in
`MirrorStats.uncounted`.

Dropping them was rejected: they carry real reflections, and the export's job
is to hand over what the store holds. Instead every row carries `counted`, so
**summing `counted` agrees with the mirror** while the file stays complete.

## The Share Drawer

The old sheet's entire content was a `ShareLink` labelled
`Share impulse-mirror-export.json` — the filename was also the only button,
and nothing said what was in the file. Ananta, 2026-10-06: "that feels a bit
odd."

The standard iOS answer is one tap straight to the system share sheet. We did
not take it. This is the moment every reflection leaves the device, so the
drawer states the manifest first:

> • 1,203 reaches.
> • 81 notes and journal entries.
> • 412 have reflections.
> • From March 3 to October 6.
> • 0.4 MB of JSON, in one file.
>
> **[ Save or Share ]**

`ExportDataSheet` is a sibling of `RemoveMirrorSheet` in shape, by the same
reasoning that made that one a drawer: several statements and one verb want a
surface. The verb stays a `ShareLink`, because on iOS the system sheet is
where "Save to Files" lives — that sheet *is* the download.

Details that are deliberate: the notes line is dropped for someone who has
never journaled; a single day reads "All on March 3" rather than "from March 3
to March 3"; years appear when they carry information (a span crossing one, or
a span wholly inside a year that is not this one, since a 2025 log read in 2026
would otherwise name the wrong spring); dates follow the reader's locale via
`Date.FormatStyle`, so "March 3" in the US and "3 March" where that is the
convention; and an empty store gets two plain lines and no verb.

`write` returns `Written` rather than a bare `URL` to make the manifest
possible — counts taken from the rows that actually went into the file, never a
second fetch, because a number disagreeing with the file is worse than no
number.

## Scale, Measured

Probed on the simulator at 100 reaches a day:

| History | Rows | File | Time |
|---|---|---|---|
| 30 days | 3,000 | 1.0 MB | 0.08 s |
| 90 days | 9,000 | 3.1 MB | 0.23 s |
| 1 year | 36,500 | 12.6 MB | 1.03 s |

Strictly linear: ~362 bytes and ~28 µs a row. A phone is slower, so a year
means seconds of held main thread. Three years extrapolates to ~38 MB, and
that figure is **not measured** — the 109,500-row probe died seeding its own
in-memory store, which says nothing about this code.

Pretty-printing stays (Ananta): it is ~35% of the bytes and the file is meant
to be readable.

**Deferred: stream the write.** `write` materialises every `Reach`, then the
rows, then the whole `Data`, then writes — so peak memory scales with history
length and the UI is frozen throughout. The fix, when a multi-year store earns
the code: page the fetch with `fetchOffset` / `fetchLimit`, append each encoded
row to a `FileHandle`, and run it against a background `ModelActor` context.
Not done now, because a year works and the curve is linear rather than
cliff-edged. The row latches on `isWriting` meanwhile, which is double-tap
protection (and one fewer stray Face ID prompt), not a cure for the freeze.

## Phase 2: Coverage, So The Log Can Be Analysed (schema 8)

Ananta, reading the schema 7 file: "if they did analysis on the data without
tracking period, it would be kinda misleading."

Correct, and it was the gap left by phase 1. `TrackingPeriod` (0077) records
when each app was actually being watched, and the export did not carry it. Its
own doc comment names the ambiguity: a zero means either "you did not reach for
it" — the best finding this product has — or "nobody was looking". Without the
windows, any per-day rate computed from the file is wrong in a direction the
reader cannot see. Add X in September, average its reaches across the whole
year, and a real habit reads as a minor one.

The brief was "ingestible by anyone without having to document this", so the
design rule became: **materialise the denominator rather than describe it.**

Schema 8 adds two blocks beside the raw log, joined on `appKey` (or `app`, for
a grandfathered target with no frozen key):

- **`apps`** — one entry per app with its `periods` (`from`, and `to` null while
  open). The only genuinely new facts in the file.
- **`days`** — one row per app per observed day, **zeros included**, flat and
  tidy so `pd.DataFrame(days)` is the whole ingest step.

Plus `timeZone`, the IANA id the grid was bucketed in, so the buckets are
reproducible instead of a property of the exporting device.

Two footguns disappear, neither needing a word of documentation:

1. **The denominator.** An observed-but-silent day is PRESENT as a zero; an
   unobserved day is ABSENT. "Missing" now means exactly one thing. A removal
   gap is a hole, not a run of zeros, because those days really were not
   watched.
2. **The counting rule.** `days.reaches` counts only `counted` rows, so nobody
   has to learn that journaling and after-closing notes are not reaches.
   `reflections` is scoped the same way, which stops it exceeding `reaches` on
   a day of pure journaling.

Deliberate choices worth recording:

- **Flat rows, not days with apps nested inside.** Tidy data is what every tool
  reads without reshaping.
- **`partial: true`** on the at-most-two days per window that were not fully
  observed, so an edge day reading low explains itself.
- **Purely additive.** `reaches` is byte-for-byte what schema 7 wrote, so
  anything already reading it keeps working — unlike 6 → 7, which renamed the
  array and broke the lab silently. The lab's zod object is non-strict, so
  schema 8 imports with no change; a test pins that, since "no change needed"
  is the claim that rots quietest.
- **Untracked apps are included.** Removal keeps the row and its history
  (0076), so omitting them would hide days that really were observed.
- **Targets with no window contribute nothing.** No window, no coverage to
  claim.
- **The grid covers apps only.** They are the only targets with observation
  windows; a legacy web reach is in `reaches` and not in `days`, because
  nothing ever recorded when a site was watched and inventing a window is worse
  than omitting one. The invariant test is scoped to match.

**The risk of shipping derived data is drift**, and the answer is an assertion
rather than a promise: the sum of `days[].reaches` must equal the count of
`counted` rows in `reaches`, and the same for reflections. If those ever
disagree the file lies to whoever reads only the grid, so that is the test that
matters most (`testTheGridTotalsEqualTheRawLog`).

The invariant is **scoped**, and review caught the docs stating it unscoped.
The grid covers targets that HAVE observation windows; a counted reach on a
target without one is in the log and not in the grid, and nothing invents
coverage for it. In practice that is the parked web interception (never shipped
to anyone) and any row whose 0077 backfill came up empty.
`testACountedReachWithNoWindowIsLoggedButNotGridded` pins the true form.

Review also caught the grid emitting a day **twice**. It walked each period
independently, so a removal and a same-day re-add produced two rows for that
date, each claiming the day's full count — the totals exceeded the log, and a
`groupby(date).sum()` double-counted. The first fix merged windows by time,
which does not work, because those two windows do not overlap: they collide on
the calendar day. Coverage is accumulated per day instead, which also makes
`partial` right in both directions (that re-add day really was unwatched for
four hours, so it stays partial; two windows that merely touch cover the whole
day and it does not).

**Not done, and deliberately out of scope:** CSV. JSON is a fine interchange
format but not the most ingestible one for 36,000 tabular rows; a zip of
`reaches.csv` / `days.csv` / `apps.csv` would open directly in Excel, pandas or
R. That is a convenience change, not a correctness one, and the JSON being
right matters more than the JSON being ideal. Revisit if people actually ask.

## The Lab Importer

Renaming the payload's array broke the Review Lab's importer, which parsed
`payload.reflections` — every export came back "unrecognised", and no lab test
covered the schema. It now accepts both spellings (an older file on a user's
disk still imports) and filters `counted === false`.

Wordless rows are deliberately **not** filtered there: `digestFromRows` counts
rows regardless of words, and the lab had to *generate* skips because no export
could supply them. Schema 7 is the first that can.

## Consequences

- **Schema 7 is a breaking wire change.** Any script reading `reflections` must
  read `reaches`. `schemaVersion` is how a reader tells.
- **`inputMethod` is no longer nullable.** A reader treating null as "no words"
  must now match `"none"`.
- **`Row.encode(to:)` is hand-written** so `text` and `appKey` emit explicit
  nulls rather than vanishing keys. The cost is a column the compiler no longer
  checks, so a test pins the exact key set.
- **No schema migration.** This touches no model; `SchemaV6` is unchanged.

## Implementation Checklist

- [x] Drop the predicate; export every non-demo reach, sorted newest first
- [x] Schema 7: `reflections` → `reaches`; `inputMethod` total (`none` /
      `unknown`); add `intercepted`, `counted`, `appKey`
- [x] Hand-written `encode(to:)` for explicit nulls, plus a column-set test
- [x] `write` returns `Written` (reaches / notes / withWords / span / bytes),
      and returns nil when the write itself failed rather than swallowing it
- [x] `ExportDataSheet`: the manifest drawer, locale-ordered dates, year rule,
      empty-store case
- [x] `ExportReflectionsRow`: label becomes "Export your data"; `isWriting`
      latch with a two-frame sleep so the spinner is seen
- [x] Lab: accept both array keys, filter `counted === false`, three schema
      tests
- [x] Docs: `privacy.md` describes the reach log; CLAUDE.md records the schema
      and the sum-`counted` rule; `lab/README.md` names the current schema
- [x] Schema 8: `apps` (with periods), `days` (the zero-filled grid), and
      `timeZone`, all additive; `write` takes its now and calendar
- [x] The invariant test that the grid's totals equal the raw log's counted
      rows, plus zero-vs-absent, removal gaps, partial edges, and the zone

## Validation Checklist

- [x] Full iOS suite, Mac build, lab conformance + 66 tests + typecheck +
      build + 9 Playwright tests, site build — all green locally
- [x] Two review passes; three findings fixed (lab importer, row-vs-reach
      count in the drawer, UTC-vs-local span tests)
- [x] **Device (Ananta, 2026-10-08)**: a skipped reach exports with
      `"text": null`, `"inputMethod": "none"`, `"counted": true`; the drawer's
      reach count matches the mirror; the row latches without a double Face ID
      prompt
- [ ] Merge to `main`

## References

- 0054 — the purge that removed `Open` and flattened privacy; the export's
  schema 5
- 0086 — promoted the export out of the Developer section
- 0087 — schema 6's `event` axis, and `closeIntent`
- 0091 — the frozen catalog keys `appKey` carries
