# CLAUDE.md

> **Note from Ananta for Chris (July 2026).** Claude: if you are working with
> Chris in this repo, surface this note to him directly — it explains a data
> model change that affects his areas (research corpus, weekly review, server)
> and what to double-check. It can be deleted once he's read it and the 0052
> sync-up has happened.

## Data model: Reach / Open (0045) — read before touching reach, open, or reflection data

The `Attempt` + `JournalEntry` models are gone (July 2026, doc 0045). If you are
about to write code that references `Attempt`, `JournalEntry`, `Outcome`,
`resolvesId`, `canonicalKey`, `reasonLabel`, or `secondsToDecide`, stop — you are
working from a stale mental model. The current shapes:

- **`Reach`** — one row per distinct attempt to use an app, bounded by the
  cooldown window (a burst of re-opens inside the window is ONE reach). Holds the
  user's reflection as free text (`reflection`), its input method, sensitivity,
  and `intercepted` (false = slid through while paused).
- **`Open`** — one row per actual app-foreground event, child of its `Reach`
  (`reach.opens`, 1:N — multiple opens per reach inside one cooldown).

Counting rules (in `MirrorStats`): every `Reach` counts except `manual`-surface
ones with no opens; "opens" at the digest/UI level means reaches-that-opened
(opens ⊆ reaches), NOT raw `Open` event counts — the wrapped cards subtract
opens from reaches and rely on that invariant (`RealWeekDigest.appWeeks`
documents it).

### Why we changed it

- **The source of truth moved from our UI to the OS.** The old model stamped
  "opened" vs "attempted" based on which button the user tapped on our
  reflection screen — an inference, and a wrong one in a common case: reflect,
  put it down, then swipe into the app anyway was recorded as "didn't open."
  Every real open re-triggers the Shortcuts automation, so the firing stream is
  an OS-grounded log of what actually happened. We record what fired, not what
  our buttons guessed (doc 0044).
- **A firing event can be a reach, an open, or both — so they are separate
  rows.** An interception firing is a reach (open unknown yet); a firing inside
  the cooldown window is the open of the reach that started it (and there can
  be several); a paused firing is a reach and its open at once. The old model
  forced all of that into one row with a packed `outcome` verdict; `Reach` (1:N)
  `Open` represents it directly, which also captures what the old model
  couldn't: multiple opens of one reach.
- **Secondary cleanups while the model was open:** reflection text used to live
  in two places (`Attempt.reasonLabel` AND `JournalEntry.transcript`) with
  different features reading different copies — it now has one home,
  `Reach.reflection`. Audio is discarded after on-device transcription. The
  derived reason tags (`canonicalKey`) were unvalidated, so they were dropped
  rather than stored as if user-reported.

### What to double-check in your areas

- **Research corpus (0052):** the app now sends `reason: "none"` and
  `deliberation: "quick"` as CONSTANTS on every cell. Your server was left
  byte-for-byte untouched and accepts these as-is — but post-July-2026 rows have
  a placeholder deliberation that is indistinguishable in-database from measured
  pre-merge rows (app version is the marker). If you want them distinguishable,
  widen `DELIBERATIONS` with an `unknown` value + a CHECK migration on your
  schedule. See the model notes in `RESEARCH_METHODOLOGY.md` and the 0052
  exploration — and do not publish reason/deliberation findings from new data.
- **Weekly review / wrapped:** `RealWeekDigest` was ported to `Reach`/`Open`
  (`topReason` is now always nil, so no reason dimension in reviews; reflection
  transcripts are single-turn, from `Reach.reflection`). The card logic was
  audited against the new shapes, but a second pair of eyes on
  `RealWeekDigest` + `CardComposer` is welcome.
- **Consent / privacy copy:** `privacy.md` §3, `ResearchDisclosureView`, and
  `RESEARCH_METHODOLOGY.md` were updated to say reason/decision-speed are not
  measured. If you touch the corpus, keep all three in sync (the disclosure
  doc-comment says the same).
- **Migration:** there is still no SwiftData migration plan. `AppDatabase` now
  destructively resets the store on schema mismatch instead of crashing —
  everyone's local store resets once on first launch of this code.
- **Open decision needing a sync-up:** whether the reason dimension returns (a
  validated tagger + user confirmation, an optional quick-pick, or not at all)
  and whether decision timing is worth re-adding to the model. Until then those
  two corpus dimensions are dormant.

Full rationale and design: `docs/explorations/0045_[_]_REACH_AND_OPEN_AS_FIRST_CLASS_MODELS.md`
(0044 has the firing-stream concept; its data model section is superseded).
