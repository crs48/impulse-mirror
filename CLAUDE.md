# CLAUDE.md

## The name (0074) — read before grepping for the old one

The app is **Impulse Mirror** (`com.impulsemirror`, App Group
`group.com.impulsemirror`, scheme `impulsemirror://`, site
`impulsemirror.com`). It was **Attention Mirror** (`app.attentionmirror.app`)
until August 2026, and its bundle id was `com.impulsemirror.app` from the
rename until 2026-09-16, when the `.app` tail was dropped — the extensions
now hang off the bare id (`com.impulsemirror.Share`, `.WebExtension`).
Explorations 0001–0073, `docs/NAME_IDEAS.md`, the frozen
prompts `review-prompt-v1…v10.txt`, and commit history say the old name
because that was its name when they were written — do not "fix" them. The
old string may legitimately appear in existing per-developer signing overrides
and in the Railway-generated desk/corpus hostnames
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
  `intercepted` (was the question shown, on screen or as a notification; false
  when paused or only counting. It never means blocked, 0094). `surface` is a
  typed vocabulary (the `Surface` enum; stored as its raw string, read via
  `reach.surfaceKind`).

Privacy is FLAT (0054, superseding 0002's per-target `isSensitive`): there is
no sensitive flag on any model. One Settings switch (`AppLock`) puts the
mirror, Overview, journal, weekly review, and export behind Face ID. Everything is
on-device regardless; web reaches never enter the corpus.

That is the whole model. **We track reaches, reasons (the user's words), and
times — nothing else.** Whether a reach "opened" is deliberately not a metric
(Ananta, 0054): the `Open` model and every reader of it are gone — the
walked-away wrapped card (deck is five kinds now), the Door Turner archetype,
the digest's opened/outcome vocabulary, the export's `opens` field, and the
corpus `opens` column. Time-on-site went the same way (0054): there is no
`WebVisit` model and the Safari extension logs no duration slices — web targets
exist to intercept, not to measure stays.

One caveat to "the user's own words" (0071): a reflection is **usually** their
prose, but not always. The intercept's guided drawer composes a sentence out of
button answers and writes it to the same field, tagged
`InputMethod.buttons` — and `mixed` the moment they type or speak into it. The
consequence that matters: **only `buttons` is excluded from the weekly review's
verbatim `ownWords` quote card** (via `WeeklyDigest.quotableAnswers`, supplied
by `RealWeekDigest` because a digest cannot see how a reflection was entered).
Guided sentences stay in the reach log, where they belong — they are real
reasons. Adding a new `InputMethod` case is **not** a schema change;
`inputMethod` has always been a `String?`. A tapped notification opens the same
drawer with questions of its own (0094). `GuidedScript.script(for:tapped:isCustom:)`
is the one place that decides what is asked, and a new script joins the list at the
top of `GuidedReflectionTests`, which checks its wording and the drawer's height.

Counting rule (in `MirrorStats.reaches`): every `Reach` counts except the two
non-reach surfaces in `MirrorStats.uncounted` — `manual` (a reflection started
deliberately from the mirror is journaling, never a reach) and `closeIntent`
(0087: a session note answered after the app closed; the session's reach was
already counted at the open). (The old rule "manual counts if it opened" died
with opens.) `byHand` (0094, "I'm Reaching for It" on a mirror the person named)
starts from the mirror too and DOES count. To ask whether a reflection came from
outside the app, use `Surface.startsInApp`, never a comparison with `manual`.

**Mirrors a person names themself (0094)**: a console game, a book, an app the
catalog does not know. An ordinary `Target` with no scheme, no bundle id and no
catalog key; `Target.isCustom` tests all three, because a Mac target has no scheme
either. `MirrorCreation.track(named:)` is the only way to make one. Nothing about
it is unfinished when no automation has ever fired, so ask
`AutomationVerification.setupPending(for:)`, not the version that takes an id. The
typed name reaches no server: the weekly digest leaves these mirrors out, the
research tally never looks the name up, and no analytics event carries it. Shortcuts
is shown it, and the person's own export has it. A removed one is gone from the home
and the add screen, and only the Overview and the export still list it; typing its
name brings it back, at Minimal.

**Two things are called cooldown.** `RetriggerGuard`'s 20 seconds break the loop
and decide what one reach is: fixed, never a setting. `ScreenCooldown` (0094) is
the setting: how often the reflection screen may open for one app, an hour unless
somebody chooses otherwise. In between a Standard mirror asks like a Minimal one.
It changes how loudly an open is asked about, never whether it counts. Whatever
raises the screen over another app calls `ReflectionRouter.beginIntercept`, the only
thing that starts one; links, tapped notifications, and reflections started in the
app use `begin`.

**The Overview (0094)** is the one page that looks back further than a mirror's two
weeks, and the only one that still shows a removed mirror's history. `OverviewPage`
works all of it out from a period, the chosen apps and their rows, and knows neither
the store nor the clock, so every rule on it can be tested. Three to keep. No
`@Query`: the home and a mirror have live ones underneath, and two on one model across
a push hang the app. A stretch nobody watched is absent, never zero (0077). And two
stretches are compared only when both are over and were watched from start to end.

## Screens: three rules no ordinary test run shows broken (0094)

iOS 17 is the floor, while CI and most simulators run something newer.

- **The database goes on the root view, never only on the window.** When Shortcuts
  starts the app, iOS 17 builds the first screen before it hands down what a
  `WindowGroup` was given. Broken, the app ends itself and the question never appears.
- **A screen that pushes a page with `navigationDestination(item:)` or `(isPresented:)`
  does not read `dismiss` or `openURL` itself.** Broken, iOS 17 freezes on the tap.
  `EnvironmentReader` and `.dismissed(when:)` are the way around it.
- **A cover that holds state is the last modifier around its screen**, outside every
  `ScrollViewReader` and `navigationDestination`. iOS photographs an app in light and in
  dark whenever it leaves the screen, and SwiftUI may then build the cover again with
  its state lost. The setup guide vanished that way while somebody was in Shortcuts.
  iOS 18 and later do it, iOS 17 does not.

`IOS17RulesTests` reads the first two off the code, and `GuideCoverTests` turns the
lights off and on for the third. An iOS 17.5 simulator shows the first two happen.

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

One call into the StoreKit framework came back with 0094, and it has nothing
to do with money: `Core/AppStoreReview.swift` imports it for `requestReview`,
Apple's own App Store review prompt. It is a review request, with no products
and no purchases. Keep that the only file that imports StoreKit. It asks only
somebody who opened the app themselves (`Core/Visit.swift`), so anything new
that brings the app to the front, or sends people on to another app, has to say
so there. That an automation, a notification or a link brought them in outlives
the background on purpose: a background may be the lock button, and unlocking
the phone is not opening the app. Apple's prompt comes down before a question of
ours can show, because iOS would leave it up. What both files remember is device
state, like the cooldown stamps in the sync rules below.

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
  (`PRO_BETA_CODE_HASH` → `ProBetaCodeHash`). Keep the code outside git and
  put only its hash in `Signing.local.xcconfig`. The old shared code was
  removed for open-source preparation; it remains in history and must not
  be reused. The committed hash value stays blank, so a clean Release build
  accepts no code and shows no code-entry row. A local hash overrides that
  default. The hash-generation command is documented in `Signing.xcconfig`.
- **`isActive` and `isUnlocked` are the same value now**, and both names
  stay on purpose: `isActive` is what the product surfaces and the wake
  guard read, `isUnlocked` is what the Developer section reads. (Until
  2026-09-16 a live subscription outranked the latch in `isActive`.) Review
  Lab and Pilot Desk stay `#if DEBUG` inside the Developer section.
- **Fresh Debug and Release builds start locked.** Debug launch overrides
  `-proBetaUnlocked` and `-proBetaLocked` do not change the stored latch; the
  locked override wins. Existing saved unlocks are preserved by default.
  The unit-test host explicitly launches locked to prevent background review
  work from coalescing with stubbed requests. The test plan also supplies a
  loopback desk URL; live canary tests require their own explicit HTTPS URL.
- **No upstream endpoint is a build default.** Set `DESK_BASE_URL` and, only
  when developing research submission, `CORPUS_BASE_URL` in the ignored local
  signing file. HTTPS origins are required; Debug additionally allows HTTP on
  localhost/loopback. Missing or invalid configuration makes no request, even
  when an old beta latch or cached provider key exists.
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
  `corpusBaseURL` has no default. A configured endpoint plus explicit consent
  is required before a Debug build can submit.

Also 0066: the Journal section is gone from Settings, and `JournalsListView`
takes an optional `Target` — a mirror shows only its own entries and is the
only door. (0066 also made the JSON export developer-only with "users get no
bulk export"; **superseded by 0086** — the export is a plain user feature in
Settings' Privacy section now, and privacy.md offers it. Since 0093 it is
labelled "Export your data" and the file is the whole reach log, wordless
reaches included; the only rows withheld are `demoSeed`, `preview`, and journal
entries without words.)

**The export explains itself (0094, schema 9)**, because AI assistants are who
reads it, and one took schema 8's `intercepted` for "blocked". Its notes come
first, then the sums, then the rows. Three things to know before touching it:

- **Every word used as a value lives in `ExportWords` and is explained in its
  notes.** The notes describe the file and never tell the reader what to do.
  `ExportWords.origin(of:)` is a switch without a default: a new `Surface` does
  not build until someone has chosen its word.
- **`reaches` holds what `MirrorStats.uncounted` lets through**, so its length is
  the mirror's number; journaling and session notes are in `otherNotes`. The
  sums (`totals`, `apps`, `months`, `days`) are redundant by construction, and
  `assertAddsUp` in `ReflectionsExportTests` keeps them honest on every file a
  test writes. A 0 on a tracked day is not proof of a quiet one: a window records
  intent (0077), so an app whose automation was never set up reads all zeros, and
  the `days` note says so. An app without observation windows (added on the Mac,
  a parked web target, or a 0077 backfill that came up empty) has month lines but
  no day lines, and null `daysTracked`: nothing invents coverage for it.
- **The lab reads every `schemaVersion`** (`lab/src/core/schemas.ts`). A new one
  has to be added there too, or the importer only says "unrecognised".

**`AskText` is the same log as one message to an AI app (0094)**, made from the
rows `ReflectionsExport.write` has just written. Text, because no documented way
reliably hands Claude or ChatGPT a file together with a question from an iPhone,
and about `AskText.limit` bytes, because a free assistant reads only so much at
once. The totals cover everything. The tables go back 26 weeks and 36 months
(the hours month by month: 12), the 25 most common answers are listed, a very
long sentence is cut, and the oldest sentences are left out first. The text says
so each time. It ends with a line the question asks for, so an assistant that was
given only part of it can tell. It speaks in the first person, because it is sent
as the person's own message. The app never sends it: it leaves through the share
sheet or the clipboard, after a tap, under a sentence that says who gets it. When
a word in the export is added or changed, change it in `AskText` by hand too.

Build coverage caveat (0066): CI builds only the `ImpulseMirror` and
`ImpulseMirrorMac` schemes, in two separate `app-ci.yml` jobs since 0068 (`test`
and `build-mac`). Only the iOS app is also built in Release, for the simulator and
after its tests have passed, so the Mac app's `#if DEBUG` gates are unverified by
CI, and nothing compiles `ImpulseMirrorShare` at all. `app-ci.yml` no longer *triggers* on its
path either (0068): the trigger without the build was twelve macOS minutes
spent on a change nothing could observe.

CI runs on disposable GitHub-hosted machines, including all macOS PR jobs.
Do not restore the old self-hosted developer-Mac configuration when the repo
is public. `clean-build.yml` checks the current hosted toolchain weekly;
`review-canary.yml` is restricted to the upstream repository because it uses
production services. Weekly Review E2E remains label-gated on PRs (`run-e2e`)
and runs on relevant pushes to `main`.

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
V5 → V6 stage. UUID strings also name the mirrors a person named themself (0094),
and those bindings do not survive a reinstall.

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
  `Target` → `bundleIdentifier` / `urlScheme`, or `MirrorName.key(displayName)`
  for one the person named (0094), never the empty scheme those all share;
  `WebTarget` → `host` + `matchScope` + `path`. **`Reach` never dedupes** —
  reaches are append-only events, and two devices cannot create "the same" one.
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
  Cooldown stamps (`RetriggerGuard`, `ScreenCooldown`, `StampWindow`) are the deliberate
  counterexample: those SHOULD stay device-local — a reach on the phone must
  not suppress the reflection screen on the Mac.
- **`Reach.reflection` stays cloud-encrypted.** Encryption status is part of
  the deployed CloudKit schema; a field that ever reaches production
  unencrypted can never be flipped afterwards.
- **The container ID, when it is finally created, is
  `iCloud.com.impulsemirror`** — decided in 0065 (as `iCloud.app.attentionmirror`,
  renamed with the app in 0074) so `scripts/gen.sh` and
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
