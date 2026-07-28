# CLAUDE.md

## Data model: Reach only (0045, slimmed by 0054) — read before touching reach or reflection data

The `Attempt` + `JournalEntry` models are gone (July 2026, doc 0045), and so is
the `Open` child model (July 2026, doc 0054). If you are about to write code
that references `Attempt`, `JournalEntry`, `Open`, `opens`, `Outcome`,
`walkedAway`, `resolvesId`, `canonicalKey`, `reasonLabel`, or
`secondsToDecide`, stop — you are working from a stale mental model. The
current shape:

- **`Reach`** — one row per distinct attempt to use an app, bounded by the
  cooldown window (a burst of re-opens inside the window is ONE reach, and the
  re-fires record nothing new). Holds the user's reflection as free text
  (`reflection` — the *reason*, in their own words), its input method, and
  `intercepted` (false = slid through while paused). `surface` is a typed
  vocabulary (the `Surface` enum; stored as its raw string, read via
  `reach.surfaceKind`).

Privacy is FLAT (0054, superseding 0002's per-target `isSensitive`): there is
no sensitive flag on any model. One Settings switch (`AppLock`) puts the
mirror, journal, weekly review, and export behind Face ID. Everything is
on-device regardless; web reaches never enter the corpus.

That is the whole model. **We track reaches, reasons (the user's words), and
times — nothing else.** Whether a reach "opened" is deliberately not a metric
(Ananta, 0054): the `Open` model and every reader of it are gone — the
walked-away wrapped card (deck is five kinds now), the Door Turner archetype,
the digest's opened/outcome vocabulary, the export's `opens` field
(`schemaVersion` 4), and the corpus `opens` column. Time-on-site went the same
way (0054): there is no `WebVisit` model and the Safari extension logs no
duration slices — web targets exist to intercept, not to measure stays.

Counting rule (in `MirrorStats.reaches`): every `Reach` counts except
`manual`-surface ones — a reflection started deliberately from the mirror is
journaling, never a reach. (The old rule "manual counts if it opened" died
with opens.)

### The corpus (0052, slimmed by 0054)

The research payload is wire `schema: 2`: cells are `app × hour × reaches`,
full stop. The 0045-era placeholder dimensions (`reason: "none"`,
`deliberation: "quick"`) and the `opens` count are gone from the client, the
zod schema, and the database (server migration 0002; the placeholder-grouped
publish views are replaced by `publishable_app_by_hour`, same k-anonymity
gate, dating apps still withheld — server-side only, deliberately). The three
consent/privacy copies — `privacy.md` §3, `ResearchDisclosureView`,
`RESEARCH_METHODOLOGY.md` — describe exactly this payload; if you touch the
corpus, keep all three in sync (the disclosure doc-comment says the same).

### Migration

There IS a migration plan now (0054, late addition): `SchemaHistory.swift`
holds `SchemaV1` (the pre-0054 shape, frozen), `SchemaV2` (current), and
`MirrorMigrationPlan`; `AppDatabase` opens with the plan, so a pre-0054 store
migrates in place — reaches, reflections, targets, and Shortcuts-facing
target IDs all survive. The destructive reset survives only as a last resort
for stores the plan cannot open. **Discipline: every future model change
needs a new `VersionedSchema` in SchemaHistory plus a stage in the plan** —
an undeclared change crashes existing stores instead of migrating them.
`MigrationTests` proves the V1 → V2 path against a real on-disk store.
Pre-0054 weekly-review JSONs still decode (retired card slots are inert
strings; removed keys are ignored); a file that truly cannot be read or
decoded is SKIPPED by `ReviewStore` — never deleted, never regenerated over
(`weekExists` guards generation).

Full rationale and design: `docs/explorations/0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md`
(0045 has the reach-session concept; its `Open` half is superseded by 0054.
0044 has the firing-stream concept; its data model section was superseded by
0045.)
