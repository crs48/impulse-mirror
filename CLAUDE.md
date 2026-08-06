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
the digest's opened/outcome vocabulary, the export's `opens` field (the export
is `schemaVersion` 5 — 4 dropped opens, 5 dropped the sensitivity flag), and
the corpus `opens` column. Time-on-site went the same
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
holds `SchemaV1` (the pre-0054 shape, frozen), `SchemaV2` (the 0054 shape,
frozen by 0065), `SchemaV3` (current), and `MirrorMigrationPlan`;
`AppDatabase` opens with the plan, so an older store migrates in place —
reaches, reflections, targets, and Shortcuts-facing target IDs all survive.
The destructive reset survives only as a last resort for stores the plan
cannot open. **Discipline: every future model change needs a new
`VersionedSchema` in SchemaHistory plus a stage in the plan** — an undeclared
change crashes existing stores instead of migrating them. `MigrationTests`
proves both the V1 → V3 chain and the V2 → V3 step against real on-disk
stores.

### Sync-readiness rules (0065) — read before changing a model

The store is **CloudKit-legal but not synced**. Sync is not on: there is no
iCloud container, no entitlement, no `cloudKitDatabase:` argument, and no
deployed CloudKit schema. What SchemaV3 bought is that turning sync on later
is a configuration change rather than a schema project. Keeping it that way
costs nothing if you follow these; breaking one is only discovered at
sync-enablement time, long after the change lands, so `MigrationTests`
asserts the structural ones on every run:

- **No `@Attribute(.unique)`, ever.** CloudKit cannot enforce uniqueness
  across devices and refuses the whole schema. Dedupe by natural key in app
  code — which `WebIngest`, `TrackedSitesView`, and `TrackedAppsView` already
  do, and which is the same key a future sync dedup pass would use:
  `Target` → `bundleIdentifier` / `urlScheme`; `WebTarget` →
  `host` + `matchScope` + `path`. **`Reach` never dedupes** — reaches are
  append-only events, and two devices cannot create "the same" one.
- **Every attribute optional or defaulted, every relationship optional with
  an inverse, no `.deny` delete rules.** Same CloudKit requirement. Schema
  defaults are not a licence to skip setting the value in `init`.
- **UUIDs are forever.** Shortcuts automations pin `Target.id`
  (`TargetAppEntity`), so a target's UUID is a permanent public identifier:
  never recycle one, and never delete a row whose id an automation might
  hold without leaving something that still resolves it.
- **No new per-device latches.** Anything answering "did X already happen
  this week?" must live where it can someday sync. The existing offenders
  are known and deliberate: the weekly-review latch (`weekExists` over
  `ReviewStore`'s JSON files) and the corpus latch
  (`research.contributedWeeks` in UserDefaults) both mean *per device*
  today and would each produce N reviews and N corpus rows for one
  user-week once devices converge. Adding a third is not free.
  Cooldown stamps (`RetriggerGuard`, `StampWindow`) are the deliberate
  counterexample: those SHOULD stay device-local — a reach on the phone must
  not suppress the reflection screen on the Mac.
- **`Reach.reflection` stays cloud-encrypted.** Encryption status is part of
  the deployed CloudKit schema; a field that ever reaches production
  unencrypted can never be flipped afterwards.
- **The container ID, when it is finally created, is
  `iCloud.app.attentionmirror`** — decided in 0065 so `scripts/gen.sh` and
  the entitlement templates have one source of truth. Do not create it, and
  do not add the entitlement, before the sync milestone: an unused
  entitlement is App Review bait (see the HealthKit note in
  `AttentionMirror.entitlements.template`), and a CloudKit production schema
  is append-only forever.
- **Post-sync, the migration ceiling drops**: only lightweight stages remain
  possible, and CloudKit's deployed schema allows no deletes, renames, or
  retypes. A re-think as aggressive as 0054's purge is a pre-sync luxury.

Full rationale, phasing, and the corpus consequence:
`docs/explorations/0065_[_]_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md`.

Weekly-review JSONs follow the no-remnants policy, NOT the store's migrate-in-
place one: `ReviewStore.load` DELETES any pre-0054 file (detected structurally
— an `opens` key, or a `walkedAway` card kind — never by scanning user text)
and unlatches that week so an honest 0054-era review regenerates in its place.
A file that merely cannot be read or decoded is SKIPPED, never deleted and
never regenerated over (`weekExists` guards generation). The distinction: old
*eras* are purged, unreadable *files* are left alone.

Full rationale and design: `docs/explorations/0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md`
(0045 has the reach-session concept; its `Open` half is superseded by 0054.
0044 has the firing-stream concept; its data model section was superseded by
0045.)
