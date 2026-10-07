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
- [x] Docs: `privacy.md` describes the reach log; CLAUDE.md records schema 7
      and the sum-`counted` rule; `lab/README.md` names the current schema

## Validation Checklist

- [x] Full iOS suite (625 tests), Mac build, lab conformance + 65 tests +
      typecheck + build + 9 Playwright tests, site build — all green locally
- [x] Two review passes; three findings fixed (lab importer, row-vs-reach
      count in the drawer, UTC-vs-local span tests)
- [ ] **Device (Ananta)**: a skipped reach exports with `"text": null`,
      `"inputMethod": "none"`, `"counted": true`; the drawer's reach count
      matches the mirror; the row latches without a double Face ID prompt
- [ ] Merge to `main`

## References

- 0054 — the purge that removed `Open` and flattened privacy; the export's
  schema 5
- 0086 — promoted the export out of the Developer section
- 0087 — schema 6's `event` axis, and `closeIntent`
- 0091 — the frozen catalog keys `appKey` carries
