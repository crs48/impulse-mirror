# CLAUDE.md

## The name (0074) — read before grepping for the old one

The app is **Impulse Mirror** (`com.impulsemirror.mirror`, App Group
`group.com.impulsemirror.mirror`, scheme `impulsemirror://`, site
`impulsemirror.com`). It was **Attention Mirror** (`app.attentionmirror.app`)
until August 2026, and its bundle id was `com.impulsemirror.app` from the
rename until 2026-09-16, when the `.app` tail was dropped — the extensions
hang off the base id (`$(BUNDLE_ID_BASE).Share`, `.WebExtension`, so
`com.impulsemirror.mirror.Share` for the ship identity).
On 2026-10-08 the ship identity moved from Chris's team to Ananta's
(`3FKX973QVA`), and with it to `com.impulsemirror.mirror` /
`group.com.impulsemirror.mirror`: Chris's `com.impulsemirror` had been used by
an App Store Connect record, so it can never be registered on another team.
Chris now builds from `Signing.local.xcconfig` on his old ids, so
`com.impulsemirror`, `group.com.impulsemirror`, and team `K35FK5NBZB` are
his per-developer values, not the ship identity.
Explorations 0001–0073, `docs/NAME_IDEAS.md`, the frozen
prompts `review-prompt-v1…v10.txt`, and commit history say the old name
because that was its name when they were written — do not "fix" them. The
only live places the old string may legitimately appear: Ananta's
old per-developer ids (`com.attentionmirror.app`,
`group.com.attentionmirror.app` — registered under her team, unused since
she became the ship identity) and the Railway-generated desk/corpus hostnames
(`attention-mirror-*.up.railway.app`), which are service names that survive
a service rename and move only when custom domains are attached (0074).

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
is `schemaVersion` 8 — 4 dropped opens, 5 dropped the sensitivity flag, 6
added the `event` axis: "open" | "close" | "journal", 0087, 7 made the file
the whole reach log and 8 added the coverage to analyse it, both 0093), and
the corpus `opens` column. Time-on-site
went the same way (0054): there is no `WebVisit` model and the Safari
extension logs no duration slices — web targets exist to intercept, not to
measure stays.

One caveat to "the user's own words" (0071): a reflection is **usually** their
prose, but not always. The intercept's guided drawer composes a sentence out of
button answers and writes it to the same field, tagged
`InputMethod.buttons` — and `mixed` the moment they type or speak into it. The
consequence that matters: **only `buttons` is excluded from the weekly review's
verbatim `ownWords` quote card** (via `WeeklyDigest.quotableAnswers`, supplied
by `RealWeekDigest` because a digest cannot see how a reflection was entered).
Guided sentences stay in the reach log, where they belong — they are real
reasons. Adding a new `InputMethod` case is **not** a schema change;
`inputMethod` has always been a `String?`.

Counting rule (in `MirrorStats.reaches`): every `Reach` counts except the two
non-reach surfaces in `MirrorStats.uncounted` — `manual` (a reflection started
deliberately from the mirror is journaling, never a reach) and `closeIntent`
(0087: a session note answered after the app closed; the session's reach was
already counted at the open). (The old rule "manual counts if it opened" died
with opens.)

## The Pro beta gate (0075, hidden by 0086, latch-only since 2026-09-16)

**There are no payments in the app.** StoreKit, `Entitlement`, `PaywallView`,
the Settings subscription section, `Products.storekit`, the product ids, the
app's calls to the desk's `/v1/key`, `PaidLoopTests`, and
`scripts/verify-paid-loop.sh` were all removed on 2026-09-16 so the free app
cannot be mistaken for a paid one. If you find `Entitlement`, `isSubscribed`,
`obtainEntitled`, `ReceiptCredential`, or `com.impulsemirror.app.pro.*` in
history, explorations, or `docs/LAUNCH_READINESS_RUNBOOK.md` (banner'd, kept
as the record), that is the removed era, not a convention. `server/` was
deliberately NOT touched: its `/v1/key` and Apple-notification routes,
`apple.ts`, and `BUNDLE_ID` / `PRODUCT_IDS` env stay deployed and uncalled,
and `scripts/lib/harness.sh` still passes them because the desk's `loadEnv`
requires them to boot. `Target.isPro` (the 0006 schema seam) also stays —
removing it is a `VersionedSchema` change, not a cleanup.

`ProBeta` (Core/ProBeta.swift) is a runtime latch: a locked device sees no
"Last weekly review" in Diagnostics and — the part that is not cosmetic —
**its wake sources never run the review pipeline**, so it makes no desk
call and records no failed week. Every wake goes through
`WeeklyReviewWake.run`, which is the ONLY place the sequence (provision →
generate → receipt → arm) exists; do not add a fourth copy. Provisioning is
pilot-only: `ReviewWriterResolver.ensureProvisioned` calls
`ProvisionedKey.obtainPilot` (`POST /v1/pilot-key`) and nothing else, and the
finish ping (`ReviewReceiptOutbox.flushOwed`) always carries the pilot id.

**0086 — the free launch is not OFFERED the beta.** The committed
`PRO_BETA_CODE_HASH` is blank, and blank means two things: no code opens
the build (as always), and no code-entry row renders (`ProBeta.isOffered`,
the visibility half). A shipped build therefore has no visible trace of the
weekly review at all — not even the door. Internal beta builds set the hash
in `Signing.local.xcconfig` (the local file wins); re-offering publicly =
restoring the committed line. The data export is NOT part of the gate: 0086
moved it to Settings' Privacy section as an always-visible user feature
(`ExportReflectionsRow`, labelled "Export your data" since 0093), still
behind the flat app lock, and privacy.md offers it.

Things that will bite if forgotten:

- **The unlock is an access code hashed into Info.plist**
  (`PRO_BETA_CODE_HASH` → `ProBetaCodeHash`). The code is committed in
  PLAIN TEXT in a comment in `Signing.xcconfig`, beside its hash — a
  deliberate decision from 2026-08-22 (private repo, developer convenience,
  only the hash ships), so do not "fix" it by scrubbing the code. Since
  0086 the committed hash VALUE is blank (see above), so a build from a
  clean clone accepts no code and shows no code-entry row; a
  `PRO_BETA_CODE_HASH` in `Signing.local.xcconfig` wins over the committed
  one (which is how internal beta builds are made — and how a forgotten
  local hash ships the row by accident). The salt lives in `ProBeta.salt`;
  the shasum one-liner is documented in `Signing.xcconfig`.
- **`isActive` and `isUnlocked` are the same value now**, and both names
  stay on purpose: `isActive` is what the product surfaces and the wake
  guard read, `isUnlocked` is what the Developer section reads. (Until
  2026-09-16 a live subscription outranked the latch in `isActive`.) Review
  Lab and Pilot Desk stay `#if DEBUG` inside the Developer section.
- **DEBUG builds start unlocked**; `-proBetaLocked` previews the shipped
  state. The **unit-test host launches `-proBetaLocked`** (in
  `ImpulseMirror.xctestplan`, which is now the plan's only job) and that is
  load-bearing: an unlocked host runs the launch wake mid-suite and
  `ProvisionedKey.inFlightGrant` coalesces a test's stubbed provisioning
  onto the host's production call.
- `proBeta.unlocked` is a deliberate per-device UserDefaults latch (0065
  rules considered: "this device was shown the developer rows" is device
  state).
- App Review must be told if the beta is ever offered: the code goes in
  Notes for Review, because guideline 2.3.1 forbids *undisclosed* dormant
  features — the disclosure is what makes this legal. With a blank hash
  there is nothing to disclose (`docs/APP_STORE_FREE_LAUNCH.md`).

## Parked for launch (0066) — read before "cleaning up" either of these

Two whole features are **parked**: built, tested, and deliberately unreachable
in a shipping build. They are NOT dead code, and the no-remnants policy does
NOT apply to them. Do not delete them in a tidy-up pass.

- **Web / Safari interception, on BOTH platforms.** `project.yml` no longer
  embeds `ImpulseMirrorShare`, `ImpulseMirrorWebExt`, or the Mac's
  `ImpulseMirrorWebExtMac` (the edges are commented out, not removed), the
  Sites and Safari-setup rows are gone from Settings, and `DeepLinkRouter` no
  longer handles `?webTarget=`. The Mac edge is not optional: that target
  compiles all of `ImpulseMirror/`, so it inherits the router and Settings
  changes, and embedding its extension anyway shipped an interstitial whose
  Reflect button opened the app and did nothing. Everything else stays:
  `ImpulseMirror/Web/`, `WebReflectionView`, `TrackedSitesView`,
  `SafariSetupView`, `Surface.safariExt`, `WebTarget`, and their tests. In
  particular **`WebTarget` is still in the live schema** (`SchemaV3`, and every
  version before it) — removing it needs a new `VersionedSchema` plus a
  migration stage, not a deletion. **Un-parking is five edits, and
  `project.yml`'s comment lists them all**: the two edges, the `?webTarget=`
  branch in `DeepLinkRouter`, the two Settings rows, the target filter in
  `RealWeekDigest` plus the tests pinning it, and — the one that is easy to
  miss — a screen that can show and delete a web reflection, since
  `JournalsListView` is keyed on a `Target` and nothing else can. Restore only
  the edges and the extension hands off deep links the app silently drops;
  `WebContractTests` will not catch that, because it pins the JS side only.
  0068 added a **sixth** edit to that list: the `ImpulseMirrorShare/**` and
  `ImpulseMirrorWebExt/**` path globs in `app-ci.yml`, removed because while
  the edges are commented out nothing compiles either target and a commit to
  one spun a twelve-minute macOS job that could not observe it.
- **The research corpus.** Parked at the **sender**:
  `ResearchContribution.submitIfConsented` returns immediately under
  `#if !DEBUG`. The opt-in UI (the Research section and
  `ResearchDisclosureView`) is `#if DEBUG` as well, but that is not what makes
  it safe — consent is a persisted `UserDefaults` value, so a device opted in
  under a debug build would otherwise keep contributing with no switch left to
  withdraw. `WeeklyReviewCoordinator.contributeIfConsented` carries the same
  `#if !DEBUG` return, so release does not even pay for the fetch. Un-parking
  means deleting **all three** gates (sender, caller, UI). `ResearchPayload`
  and every corpus test still run in Debug, and the server is untouched.
  Note the consequence: Debug is now the only build that can POST, and
  `corpusBaseURL` defaults to the **production** corpus, so flipping the debug
  toggle on a real device writes a real row.

Also 0066: the Journal section is gone from Settings, and `JournalsListView`
takes an optional `Target` — a mirror shows only its own entries and is the
only door. (0066 also made the JSON export developer-only with "users get no
bulk export"; **superseded by 0086** — the export is a plain user feature in
Settings' Privacy section now, and privacy.md offers it. Since 0093 it is
labelled "Export your data" and the file is the whole reach log: schema 8,
rows keyed `reaches`, wordless rows included, `intercepted` and `counted`
columns, `inputMethod` never null. Sum `counted`, not rows, to match the
mirror's number. The only rows withheld are `demoSeed` and `preview`.
Schema 8 added two DERIVED blocks beside the log — `apps` (0077's
observation windows) and `days` (one row per app per observed day, zeros
included, counted rows only) — so a reader cannot mistake an unobserved day
for a quiet one. They are redundant by construction, and
`testTheGridTotalsEqualTheRawLog` is what keeps them honest: change how
rows are counted and that assertion is the one that must move with it. Note
the invariant is SCOPED — the grid covers targets that have observation
windows, so a counted reach on a target without one (the parked
`safariExt`, or a row whose 0077 backfill came up empty) is in the log and
not in the grid. Nothing invents coverage for it.)

Build coverage caveat (0066): CI builds only the `ImpulseMirror` and
`ImpulseMirrorMac` schemes, both in Debug — in two separate `app-ci.yml` jobs
since 0068 (`test` and `build-mac`). So no CI job compiles the Release
configuration — every `#if DEBUG` gate above is unverified by CI — and nothing
compiles `ImpulseMirrorShare` at all. `app-ci.yml` no longer *triggers* on its
path either (0068): the trigger without the build was twelve macOS minutes
spent on a change nothing could observe.

CI runner caveat (0070): every macOS job except two runs on a SELF-HOSTED
runner — the dev Mac — with a warm Homebrew, warm SPM packages, persistent
DerivedData, and whatever Xcode the machine has. A green run there does NOT
prove a clean-machine build; `clean-build.yml` (weekly, `macos-latest`, cold
everything, newest hosted Xcode) is the clean-machine truth now, and
`review-canary.yml` is the other deliberate hosted holdout (it must fire when
the dev Mac may be asleep). Two consequences worth knowing before touching CI:
the Weekly Review E2E pair is label-gated on PRs (`run-e2e`) and otherwise
runs only on merge to `main`; and if the runner is offline (lid closed,
machine away) macOS jobs queue rather than run — `gh api
repos/{owner}/{repo}/actions/runners` shows its status.

### The corpus payload, if you un-park it (0052, slimmed by 0054)

The research payload is wire `schema: 4` (the client's `ResearchPayload.schema`
and the server's `z.literal(4)`; older docs saying "schema 2" are stale). Cells
are `app × category × hour × reaches`. The 0045-era placeholder dimensions
(`reason: "none"`, `deliberation: "quick"`) and the `opens` count are gone from
the client, the zod schema, and the database (server migration 0002; the
placeholder-grouped publish views are replaced by `publishable_app_by_hour`,
same k-anonymity gate). Dating and news are bucketed to their category
**on-device** (0061) as far as the client is concerned, though
`RESEARCH_METHODOLOGY.md` still describes a server-side publish exclusion and
contradicts itself about it. Resolve that with Chris before any revival.

The three consent/privacy copies — `privacy.md`, `ResearchDisclosureView`,
`RESEARCH_METHODOLOGY.md` — must go back into lockstep describing the payload
before it ships again. Right now `privacy.md` and `RESEARCH_METHODOLOGY.md` say
it is not running; **`ResearchDisclosureView` does not** — its body still
describes the tally in the present tense, and only its doc comment mentions the
park. That is tolerable while the view is DEBUG-only, but it is the first thing
to fix if it ever ships again.

## Migration

There IS a migration plan now (0054, late addition): `SchemaHistory.swift`
holds `SchemaV1` (the pre-0054 shape, frozen), `SchemaV2` (the 0054 shape,
frozen by 0065), `SchemaV3` (the 0065 CloudKit-legal shape, frozen by 0077),
`SchemaV4` (0077's observation windows, frozen by 0090), `SchemaV5` (0090's
mirror styles, frozen by 0091), `SchemaV6` (current), and
`MirrorMigrationPlan`; `AppDatabase` opens with the plan, so an older store
migrates in place — reaches, reflections, targets, periods, styles, and
Shortcuts-facing identities all survive. Two stages backfill (both
deliberately non-throwing, see their comments): V3 → V4 reconstructs
observation windows, V5 → V6 stamps catalog keys (V4 → V5 is lightweight —
nil style reads as the shipped behaviour). The destructive reset
survives only as a last resort for stores the plan cannot open — and since
0087, unknown-era stores are quarantined BEFORE the first open
(`AppDatabase.quarantineUnknownEraStore`), because a failed open poisons
CoreData's cache and crash-looped the retry. **Discipline: every future
model change needs a new `VersionedSchema` in SchemaHistory plus a stage in
the plan** — an undeclared change crashes existing stores instead of
migrating them. `MigrationTests` proves the V1 → V5 chain and the
per-version steps against real on-disk stores.

**The Shortcuts contract is frozen catalog keys, not UUIDs (0091).** What a
user's automation stores in the action's App field is `TargetAppEntity.id` —
since V6 that is `SchemeRegistry.Entry.key` ("instagram", "x"), a write-once
token independent of display name AND scheme, so bindings survive resets,
reinstalls, and migrations. **Never change a shipped key** — renaming an app
touches `name` only; a stale-looking key ("x") is correct, not a bug.
`SchemeRegistryFreezeTests` hardcodes every shipped key→scheme pair and is
the tripwire. UUID-string identifiers still resolve (pre-0091 bindings,
grandfathered custom targets); `Target.catalogKey` is backfilled by the
V5 → V6 stage.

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
- **Wire identifiers are forever.** Since 0091 the Shortcuts contract pins
  `catalogKey` (`TargetAppEntity.id`), and pre-0091 bindings plus
  grandfathered custom targets still pin `Target.id` as a UUID string: never
  change a shipped catalog key, never recycle a UUID, and never delete a row
  whose identifier an automation might hold without leaving something that
  still resolves it.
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
  `iCloud.com.impulsemirror.mirror`** — decided in 0065 (as `iCloud.app.attentionmirror`,
  renamed with the app in 0074, and moved to the ship bundle id with the
  team move on 2026-10-08; container ids are global and permanent, so it is
  created on Ananta's team `3FKX973QVA`) so `scripts/gen.sh` and
  the entitlement templates have one source of truth. Do not create it, and
  do not add the entitlement, before the sync milestone: an unused
  entitlement is App Review bait (see the HealthKit note in
  `ImpulseMirror.entitlements.template`), and a CloudKit production schema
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

## The v2 study era: built, then reverted (0078–0083, 0085) — do not resurrect it from history

Between 2026-08-26 and 2026-08-28 the repo briefly became a different app:
paid one-week studies (two consumables replacing the subscription), a fresh
`Study.store` lineage, a study-only seam rule, a `Packs/` content system,
and desk routes `/v1/study/provision` + `/v1/study/generate`. All of it was
**reverted to `120a808f` by exploration 0085** — the code exists only in
git history (the range `120a808f..764a0a2`, PRs #116–#121). If you grep
history or old sessions and find `StudyStore`, `StudyPurchase`,
`StudySchemaV1`, `seamAdmits`, `EntrySurvey`, or pack schemas: that is the
reverted era, not a feature to restore or a convention to follow. The
planning record survives on purpose (explorations 0078–0083,
`docs/design/onboarding-study/`, `docs/design/weekly-report-study/`) and
each of those docs carries a reverted-status banner. One physical remnant
is deliberate: `server/drizzle/0007_study_ledger.sql` stays in the journal
because it was applied to the production desk database (append-only);
its table is inert. Re-landing v2 someday means reverting the revert
commit or cherry-picking under new SHAs — the old branches cannot simply
be re-merged.
