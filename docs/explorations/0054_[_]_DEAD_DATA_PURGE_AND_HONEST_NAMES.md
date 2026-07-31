# Dead Data Purge And Honest Names

> Numbered 0054 because 0053 (ink-and-sand design tokens) lives on the
> `visual-update` branch, not yet merged.
>
> **Revision 2.** The first draft proposed collapsing `Open` rows into a
> `Reach.openCount`. Ananta's call: no — opens are not a metric we care
> about, they are a distraction; eliminate the concept everywhere, including
> every reader. The 0052 sync-up with Chris has happened, so the corpus wire
> format and server schema slim down in the same pass. At the end of this
> branch every schema — SwiftData, export JSON, wire payload, server DB —
> holds only what we care about: **reaches, the user's words, and times.**

## Problem Statement

The July 2026 data-model audit (this branch, session of 2026-07-28) confirmed
what several redesigns and the 0045 migration left behind: fields we write and
never read, a child table (`Open`) recording an axis the product does not
actually care about, wire placeholders pretending to be measurements, and
names still speaking the deleted `Attempt`/`JournalEntry` vocabulary.

Directive: get rid of all dead data; get rid of `Open` and the "opened"
metric entirely — model, counts, and every consumer; drop the unmeasured wire
dimensions (reason codes, deliberation) now that the server change is agreed;
rename properties so they say what they are.

## Executive Summary

Purge in five phases. (1) Delete the nine write-only fields, including the
stored check-in answers nothing reads. (2) **Eliminate `Open` and every
reader of it**: the model, `MirrorStats.opens`, the walked-away wrapped card
(it is `reaches − opens`), the digest's opened/walked-away vocabulary, the
export's `opens` field, and the corpus cell's `opens` column. The manual
counting rule that leaned on opens is replaced: `manual`-surface sessions are
journaling, never reaches. (3) Slim the corpus wire format to
`[app, hour, reaches]` with `schema: 2`, and migrate the server (zod + SQL +
publish views) in the same PR — agreed with Chris at the 0052 sync-up. Keep
the three consent/privacy copies in lockstep. (4) Rename the stale
attempt-era names and type the freeform `surface`/`inputMethod` strings
behind real enums. (5) Hygiene: prune per-target UserDefaults leftovers, fix
the export's surface mapping, update `CLAUDE.md` and the superseded docs.
Store migration: ride the standing destructive reset (as 0045 did).

## Current State In The Repository

### The dead fields (written, never read)

| Field | Where | Note |
|---|---|---|
| `Target.isPro` | `AttentionMirror/Model/Target.swift` | "0006 seam", never came |
| `Target.createdAt` | `Target.swift` | set in init, no reader |
| `WebTarget.createdAt` | `Model/WebTarget.swift` | same |
| `WebVisit.sliceCount` | `Model/WebVisit.swift` | carried through the whole outbox pipeline, then ignored |
| `WebVisit.endedReason` | `WebVisit.swift` | ditto; three docs disagree about its vocabulary |
| `CheckInResponse.value` | `CheckIns/CheckInModels.swift` | **the actual answers**, persisted forever, read by nothing |
| `CheckInResponse.itemId` | `CheckInModels.swift` | ditto |
| `CheckInResponse.packId` | `CheckInModels.swift` | ditto |
| `Open.at` | `Model/Reach.swift:64` | every open stores a timestamp; no reader anywhere |

Only `CheckInResponse.status` + `createdAt` are consumed (skip-rate backoff in
`CheckInScheduler.swift:43-47`).

### Everything that currently reads opens (the elimination surface)

- `MirrorStats.reaches` (`Mirror/MirrorStats.swift:15`): manual-surface
  reaches count only if `!opens.isEmpty`.
- `MirrorStats.opens` (`:21`): flat-mapped, only ever counted.
- `RealWeekDigest` (`Review/RealWeekDigest.swift:61,77`): per-reach
  `outcome` ("walked away"/"opened") in the reach log; per-app `opens`
  count; the documented `opens ⊆ reaches` invariant.
- `WeeklyDigest.AppWeek.opens` and the **walked-away wrapped card**
  (`Wrapped/CardDeck.swift`, `WrappedCardFace.swift`, `CardComposer.swift`):
  the card's number is `reaches − opens`.
- `ReflectionsExport.swift:44`: `opens: reach.opens.count` in the JSON.
- `ResearchPayload.swift`: corpus cell `opens`; server constraint
  `opens <= reaches` (`server/drizzle/0001_corpus.sql`).
- Writers: `SilentOpen` (cooldown re-fire → `Open` row; paused firing →
  `Reach` + `Open`), `WebReflectionView` (proceed → `Open`), `DemoSeed`.

Nothing reads `Open.at` or per-open ordering anywhere.

### The unmeasured wire dimensions

Client-side decision-timing storage died in 0045. What remains is wire
theater: every corpus cell sends `reason: "none"` and `deliberation: "quick"`
as constants (`ResearchPayload.swift:174,176`) because the server's strict
zod schema requires them (`server/src/corpus.ts`). Server-side, two of three
publish views group by these placeholder columns, and `publishable_deliberation`
has no SQL exclusion for the constant — the "must be excluded from analysis"
rule exists only in `RESEARCH_METHODOLOGY.md` prose. The consent toggle's
subtitle still advertises sending "which reason" (`TelemetryConsent.swift:41`).
**The 0052 sync-up with Chris has happened; the agreed direction is to remove
these dimensions rather than widen them.**

### The stale names

- `MirrorView.swift`: `attemptsAllTime`, `attemptsToday`, `dailyAttempts` —
  all count *reaches*.
- `WeeklyReviewCoordinator.swift:8-12`: an unrelated enum literally named
  `Attempt`, plus `attempts` locals and a `ReachRow` typealias papering over
  the old name.
- `Journal/JournalStore.swift`: contains only `JournalRecorder` (audio); the
  `JournalStore` type and `JournalEntry` model died in 0045. Filename fossil.
- Stale comments: `ReflectionsExport.swift:61` ("stand-in for
  `Attempt.surface`"), `FailureLog.swift:130`, `InterceptionPause.swift:4`,
  `TelemetryConsent.swift:13-14` (claims HealthKit writes that do not exist).
- `DigestDocument.swift:40` / `RealWeekDigest.swift:53-62`: reach-log table
  headers `reason`/`outcome` — attempt-era vocabulary.

### The freeform strings

`Reach.surface` is an unvalidated `String` with nine values written across
the codebase (`appIntent`, `appIntentAllApps`, `safariExt`, `deepLink`,
`macAppOpen`, `manual`, `onboardingDemo`, `preview`, `demoSeed`).
`ReflectionsExport.triggerName` doesn't know two of them, and only
`onboardingDemo` is excluded from export — DEBUG `demoSeed` reflections
export as genuine entries. `Reach.inputMethod` is the same pattern.

## External Research

- **SwiftData handles removals lightly.** Removing attributes and entire
  entities is lightweight-migration-eligible; no `VersionedSchema` ladder is
  required when the remaining model classes are otherwise unchanged
  ([Blake Crosley's migration guide](https://blakecrosley.com/blog/swiftdata-migrations-guide),
  [Hacking with Swift](https://www.hackingwithswift.com/quick-start/swiftdata/lightweight-vs-complex-migrations)).
  With no backfill needed (nothing derived survives), the standing
  destructive-reset behavior in `AppDatabase` is a safety net, not a
  requirement — but we treat a reset as expected anyway.
- **Type changes are not renames.** Changing a stored `String` to a Codable
  enum changes the attribute's storage; `@Attribute(originalName:)` covers
  renames, not retypes ([Donny Wals](https://www.donnywals.com/a-deep-dive-into-swiftdata-migrations/)).
  Keeping the stored type and exposing a typed accessor avoids migration
  questions entirely.
- **Data minimization as design.** Dropping the unread check-in answers and
  the placeholder wire dimensions is the textbook GDPR data-minimization
  move: collect nothing you do not use, so disclosure, consent copy, and
  reality stay trivially aligned.

## Key Findings

1. **Opens are structurally removable.** No consumer uses anything but
   counts, and every count feeds a metric we are deleting anyway (walked-away
   card, corpus `opens`, export field). The one *behavioral* dependency is
   the manual counting rule, which has a cleaner opens-free replacement:
   manual-surface sessions are journaling, never reaches (0045's intent —
   don't let self-started reflection inflate reach numbers — preserved
   without the opens crutch).
2. **`SilentOpen` mostly dissolves.** Its three verbs become: `paused`
   firing → insert a `Reach` (still a reach; `intercepted: false`);
   `cooldown` re-fire → consume the window and record nothing (it is the
   same reach); `selfOpen` → consume the guard stamp. `RetriggerGuard`
   stays — the cooldown window still prevents re-prompting; it just no
   longer mints rows.
3. **The wrapped deck drops to five cards.** `walkedAway` is `reaches −
   opens` and dies with the metric. Old `StoredReview` JSONs on disk contain
   walked-away cards; decode-and-drop (delete undecodable week files) keeps
   `ReviewStore` self-healing.
4. **The corpus slims to what is measured.** Wire `schema: 2` with cells
   `[app, hour, reaches]`; server drops `reason_code`, `deliberation`,
   `opens` columns, their constraints, and the two placeholder-grouped
   publish views. This also retires audit findings #2 (placeholder-publishing
   view) and #3 (stale "which reason" consent blurb) at the root.
5. **Check-in answers are the biggest true deletion.** User content,
   persisted indefinitely, consumed by nothing. Delete the storage, keep
   `status` for backoff. Reconcile the false HealthKit comment and the
   unbuilt Health usage strings in `project.yml` at the same time.

## Options And Tradeoffs

### A. What happens to `Open`? (decided)

| Option | Notes |
|---|---|
| A1. Keep the model | rejected — dead table, distraction metric |
| A2. Collapse to `Reach.openCount` | rev-1 recommendation; **rejected by Ananta** — keeps the metric alive |
| **A3. Eliminate the concept everywhere** | **chosen.** Costs accepted: walked-away card removed, manual rule replaced, corpus schema bump (agreed with Chris) |

### B. Migration strategy for the schema change

**Ride the standing destructive reset** (as 0045 did) — *revised at the end
of the branch (Ananta: "I don't want to lose my data")*: the purge produced
exactly the schema worth keeping, so `VersionedSchema` was adopted here after
all. `SchemaHistory.swift` freezes the pre-0054 shape as `SchemaV1`, the
current shape is `SchemaV2`, and `MirrorMigrationPlan` carries a lightweight
V1 → V2 stage (removals only). Upgrading preserves targets, reaches,
reflections, and web targets — and Shortcuts automations keep working, since
target IDs survive. The destructive reset in `AppDatabase` remains only as a
last resort. From here on, every model change requires a new schema version
plus a stage.

### C. The manual counting rule without opens

| Option | Pros | Cons |
|---|---|---|
| **C1. `manual` sessions never count as reaches** | preserves 0045 intent (no self-inflation); no opens dependency; simplest honest rule | a journaling session that *did* lead to opening the app no longer counts (previously it did) |
| C2. `manual` sessions always count | no data needed | inflates reach numbers with deliberate journaling — the exact thing 0045 guarded against |

**Choice: C1.** Numbers shift slightly for anyone who journals from the
mirror and then opens the app; the counting rule becomes one sentence with
no hidden dependency.

## Recommendation

```mermaid
erDiagram
    Target ||--o{ Reach : "reaches (cascade)"
    WebTarget ||--o{ Reach : "web reaches"
    WebTarget ||--o{ WebVisit : "visits (cascade)"
    Reach {
        UUID id
        Date at "the time"
        String surface "typed via Surface enum"
        Bool intercepted "false = slid through while paused"
        String reflection "the reason, users own words"
        String inputMethod "typed via InputMethod"
        Bool isSensitive
    }
    WebVisit {
        UUID id
        Date startedAt
        Double seconds
    }
    CheckInResponse {
        UUID id
        String status "answered/skipped/ignored"
        Date createdAt
    }
```

Corpus cell after: `{ app, hour, reaches }` under `schema: 2`. Export
reflection row after (schemaVersion 4): `{ timestamp, app, text, inputMethod,
wordCount, trigger, isSensitive, id }`.

```mermaid
flowchart LR
    P1[Phase 1\ndead-field purge] --> P2[Phase 2\nopens elimination\nmodel + every reader\n+ walked-away card]
    P2 --> P3[Phase 3\ncorpus slim-down\nwire schema 2 + server\n+ consent copy sync]
    P3 --> P4[Phase 4\nhonest names\ntyped Surface/InputMethod,\nattempt-era renames]
    P4 --> P5[Phase 5\nhygiene\nkey pruning, CLAUDE.md,\nsuperseded-doc notes]
```

Explicitly **not** in this purge: the export's sensitive-metadata leak and
`LedgerExport` consent bypass (tier-1 audit findings — real fixes, separate
branch).

## Example Code

```swift
// Model/Reach.swift — after: reaches, words, times. Nothing else.
@Model
final class Reach {
    @Attribute(.unique) var id: UUID
    var target: Target?
    var webTarget: WebTarget?
    var at: Date
    var surface: String          // Surface.rawValue; typed accessor below
    var intercepted: Bool
    var reflection: String?
    var inputMethod: String?
    var isSensitive: Bool
}

extension Reach {
    var surfaceKind: Surface? { Surface(rawValue: surface) }
}

/// Every surface that can start a reach. Raw values are the historical strings.
enum Surface: String, CaseIterable {
    case appIntent, appIntentAllApps, safariExt, deepLink, macAppOpen
    case manual, onboardingDemo, preview, demoSeed
}

// MirrorStats — the whole counting rule, no hidden dependency:
/// Reaches that count: everything except journaling sessions the user
/// started themselves from the mirror (manual surface) and demo surfaces.
static func reaches(_ all: [Reach]) -> [Reach] {
    all.filter { $0.surface != Surface.manual.rawValue }
}
```

```sql
-- server/drizzle/0002_drop_unmeasured_dimensions.sql (shape)
DROP VIEW publishable_reason_by_hour;
DROP VIEW publishable_app_by_reason;
DROP VIEW publishable_deliberation;
ALTER TABLE cells
  DROP COLUMN reason_code,
  DROP COLUMN deliberation,
  DROP COLUMN opens;
-- recreate the one honest view: app × hour × reaches, k >= 50 over >= 4 weeks,
-- dating apps still withheld.
```

## Risks And Open Questions

- **Numbers change.** Manual-surface reaches that previously counted (because
  they opened) disappear from mirror totals; weekly digests lose the opened
  dimension. Both are the point, but the first device pass should expect it.
- **One-time store reset** (possibly avoided by lightweight migration, but
  expected). Old `StoredReview` week files containing walked-away cards are
  deleted on failed decode — past reviews with that card are gone.
- **Wire compatibility window.** `schema: 2` server rejects `schema: 1`
  payloads. Two-person userbase, agreed with Chris; old builds simply fail
  contribution until updated (failure is latched-retried, harmless).
- **`ReviewPrompt`/template writer** may reference "walked away"/"opened"
  wording — audit those strings when removing the digest fields so the
  five-card deck's prose stays coherent.
- **Manual sessions and the counting rule — revisit (Ananta, 2026-07-28).**
  Phase 2 made `manual`-surface sessions never count as reaches. Maybe some
  should: a user deliberately logging a reach that happened off-phone (a
  computer session, say) is a real reach the automations couldn't see. The
  candidate design is a small choice on the manual reflection screen — "count
  this as a reach?" or a save-as picker (journal entry vs logged reach). Until
  that screen exists, manual stays journaling-only.
- **Health strings.** `project.yml` ships `NSHealthUpdateUsageDescription`
  promising State of Mind saving; no HealthKit code exists. Decision for
  Ananta (leaning: drop the strings), tracked here but not blocking.

## Implementation Checklist

Phase 1 — dead-field purge:

- [x] Delete `Target.isPro` and `Target.createdAt`; delete `WebTarget.createdAt`. *(Revised: `isPro` was restored later in the branch — Ananta's call after assessing the 0043/0044 entitlement path as real-and-parked rather than slop. It stays as the deliberate monetization seam.)*
- [x] Delete `WebVisit.sliceCount` and `WebVisit.endedReason`, and stop threading them through `WebVisitOutbox`/`WebIngest`.
- [x] `CheckInResponse`: drop `value`, `itemId`, `packId`; keep `status` + `createdAt`; update `CheckInView` to stop composing them.
- [x] Delete `AppCode.withheldFromPublication` and fix the phantom `ResearchPolicy.publishable` comment in `ResearchPayload.swift`.
- [x] Remove the false HealthKit claim from `TelemetryConsent.swift`; file the Health-strings decision (build vs drop) as its own item for Ananta.

Phase 2 — opens elimination:

- [x] Delete the `Open` model; remove it from the `AppDatabase` schema; `Reach` loses the `opens` relationship.
- [x] `SilentOpen` dissolves: paused → insert `Reach` only; cooldown → consume window, record nothing; selfOpen → consume stamp. Remove the macOS `SilentOpen.record(.cooldown…)` call in `QuickReflectionView.openTarget`.
- [x] `WebReflectionView` proceed path stops minting `Open` rows; `DemoSeed` stops seeding them.
- [x] `MirrorStats`: new manual rule (C1), delete `opens()`; update doc comments.
- [x] `RealWeekDigest`/`WeeklyDigest`: drop `AppWeek.opens`, drop reach-log `outcome`; audit `ReviewPrompt` + template writer for walked-away/opened wording.
- [x] Remove the `walkedAway` card: `CardKind`, `WrappedPalette` moss gradient, `WrappedCardFace` branch, `CardComposer`/fixtures/lint references.
- [x] `ReviewStore.load` deletes week files that fail to decode (self-healing for old decks).
- [x] `ReflectionsExport`: drop `opens`, bump `schemaVersion` to 4.
- [x] Tests updated (`AttentionMirrorTests` counting/digest/export coverage).

Phase 3 — corpus slim-down (agreed with Chris, 0052 sync-up done):

- [x] `ResearchPayload`: cells become `[app, hour, reaches]`; `schema: 2`; delete `ReasonCode`, `Deliberation`, `opens`.
- [x] Server `corpus.ts`: zod schema v2 (strict, `schema: 2`, no reason/deliberation/opens); drop `DELIBERATIONS`/reason constants.
- [x] Server migration `0002_drop_unmeasured_dimensions.sql`: drop the three publish views, drop `cells.reason_code`/`deliberation`/`opens` + their constraints, recreate the app×hour publishable view (k ≥ 50, ≥ 4 weeks, dating apps withheld).
- [x] Server tests updated and passing.
- [x] Copy sync (all three, per CLAUDE.md): `privacy.md` §3, `ResearchDisclosureView` (example tally + captions), `RESEARCH_METHODOLOGY.md`; fix the `TelemetryScope.research.blurb` "which reason" line.

Phase 4 — honest names:

- [x] Add the `Surface` enum; all nine writer sites use `.rawValue`; typed accessor on `Reach`; exhaustive-switch the export's `triggerName` with a fallback.
- [x] Exclude `demoSeed` from `ReflectionsExport` alongside `onboardingDemo`.
- [x] Type `inputMethod` the same way.
- [x] Rename `MirrorView`'s `attemptsAllTime`/`attemptsToday`/`dailyAttempts` to reach vocabulary.
- [x] Rename `WeeklyReviewCoordinator.Attempt` (the generation enum) and its `attempts` locals; retire the `ReachRow` typealias.
- [x] Rename `Journal/JournalStore.swift` → `Journal/JournalRecorder.swift` (regenerate project).
- [x] Fix stale comments: `ReflectionsExport.swift:61`, `FailureLog.swift:130`, `InterceptionPause.swift:4`.
- [x] `DigestDocument`/`RealWeekDigest`: reach-log header `reason` → `words`; `outcome` column is gone with opens.

Phase 5 — hygiene:

- [x] Prune `automation.fired.targetIds` entries and `reflectCooldown.app.<uuid>` keys when a target is deleted/untracked.
- [x] Update `CLAUDE.md`'s data-model section: `Reach` only; opens eliminated in 0054; corpus cells are app×hour×reaches.
- [x] Note in `docs/explorations/0045_...md` that its `Open` model section is superseded by 0054.

Phase 6 — feature purge (added mid-implementation, per Ananta: the app is
three pillars — interceptions, reporting, settings/onboarding — and anything
outside them goes):

- [x] Delete the check-in feature entirely: `CheckIns/` (models, scheduler, view), the `CheckInResponse` schema entry, the app/intent/Mac wiring, and the mood catalog.
- [x] Move the survivors to the review side (`Wrapped/ReviewNotifications.swift`): the notification delegate (it also routes "your week is ready" taps), the authorization helper, and `QuietHours`.
- [x] Delete the dormant reason-tagger experiment: `CanonicalTagger`, `CanonicalReason`, `TaggerTestView`, and the debug links in `MirrorView`/`JournalsListView`.
- [x] Drop unbuilt capability strings from `project.yml`: `NSSupportsLiveActivities` (no ActivityKit code) and both HealthKit usage strings (no HealthKit code — resolves the phase-1 open item as "drop").
- [x] Drop the HealthKit **entitlement** too (`AttentionMirror.entitlements.template`). Missed above, and dropping only the strings was the worse of the two halves: App Store validation rejected the first upload with ITMS 90683 twice over, demanding `NSHealthShareUsageDescription` and `NSHealthUpdateUsageDescription` — an entitlement that *permits* access requires the strings whether or not a single HealthKit call exists. (2026-07-31)

- [x] Remove the notification layer entirely (Ananta: "there's nothing we notify for now"): the permission ask, the review announce banner, the Sunday backstop, the tap-routing delegate, and `QuietHours`. The weekly review is discovered via the home row's unviewed dot; the background pre-warm stays (it just precomputes).

Phase 7 — time-on-site removal + createdAt restore (Ananta, 2026-07-28):

- [x] Restore `Target.createdAt` / `WebTarget.createdAt` with their purpose stated: "we need to know when we started tracking an app."
- [x] Delete time-on-site end to end: the `WebVisit` model, `WebVisitOutbox`, the stitcher in `WebIngest`, the `slice` message in `WebBridgeCore`, the content script's visible-time clock, the `sensitive` flag in published rules (its only job was gating the clock), and the "min on the site" line in `TrackedSitesView`.

Phase 9 — the migration plan (Ananta, 2026-07-28: "I don't want to lose my data"):

- [x] `SchemaHistory.swift`: `SchemaV1` (frozen pre-0054 models), `SchemaV2` (current), `MirrorMigrationPlan` with a lightweight V1 → V2 stage.
- [x] `AppDatabase` opens with the plan; destructive reset demoted to last resort.
- [x] `MigrationTests`: a populated V1 store on disk reopens under V2 with targets, reaches, reflections, and relationships intact.
- [x] Docs updated: the "store resets once" warnings above are superseded — a pre-0054 install upgrades in place.

Phase 12 — second review pass (two reviewers: one over the phase-11 fixes themselves, one broad sweep with fresh lenses, 2026-07-28):

- [x] Lock screens no longer auto-authenticate on appear: the `.task` prompt fired under the Settings sheet the instant the lock was armed (silently unlocking the screen beneath) and during backgrounding re-locks (failing silently, so no prompt on return). One explicit Unlock tap is the surface now.
- [x] Re-lock is platform-aware (`AppLock.shouldRelock`): macOS re-locks on `.inactive` (it may never report `.background` with a window open); iOS keeps `.background` so transient occlusions don't thrash auth.
- [x] `BiometricLock.isAvailable` + Settings refuses to ARM the lock on a device that cannot authenticate (authenticate fails open to avoid lockouts, which made an armed lock decorative on a passwordless Mac); the toggle also snaps back visibly when disarm-auth fails.
- [x] The unread dot and the weeklyReviewOpened analytics event fire only when the cards are actually on screen — not on present, where the lock could still refuse the viewer (and never for DEBUG lab pushes).
- [x] `ReviewStore.weekExists` guards generation, so a week whose file exists but cannot be read or decoded is never regenerated over (the UserDefaults latch alone protected that only until defaults were lost).
- [x] Delivered ghost notifications cleared on launch alongside pending; export excludes `.preview` rows, aligned with the corpus's demo exclusion.
- [x] Fixtures: saga-week-4's rewritten finding contradicted its own reach log (the midnight reach is Instagram, not Reddit) — corrected; heavy-week's two remaining dead-metric findings (decision-seconds, put-the-phone-down) rewritten words-derivable.
- [x] CLAUDE.md corrected: ReviewStore skips, never deletes.

No-remnants policy, made explicit and enforced (Ananta, after finding opens
language in old stored review cards: "I don't care that we had old data about
it... no more remnants"):

- [x] Pre-0054 stored review artifacts are DELETED on load, not preserved as
  immutable history — the quote-delimited `"opens"` / `"walkedAway"` JSON
  tokens are the tell (impossible inside string values, so user words can
  never trigger the purge). `ReviewStorePurgeTests` pins all three behaviors:
  old era deleted, current files kept, unreadable files skipped-not-deleted.
- [x] Stale pre-0054 export/diagnostics files in tmp cleaned at launch.
- [x] Remnant-surface sweep (everything that renders PERSISTED content):
  SwiftData post-migration carries no opens-era fields; UserDefaults renders
  nothing stale; App Group rules are republished without the dead key and the
  visits file is purged; notifications cleared; temp files cleaned; the only
  surviving pre-0054 prose anywhere is the user's own reflections, which are
  the product. DEBUG-only lab ratings retain historical model outputs by
  design (dev eval data, never rendered in release).

Pass-2 residuals, subsequently fixed too (Ananta: "fix those"):

- [x] `AppLock.isActive` — an armed lock on a device that can no longer authenticate gates nothing, honestly (no lock-screen theater in front of a fail-open prompt); Settings still refuses to arm in that state.
- [x] Lock copy is platform-aware via `BiometricLock.uiName` ("Face ID" on iOS, "Touch ID or your password" on the Mac) across Settings and all three lock screens.
- [x] The disarm toggle guards against queued prompts (one in-flight auth at a time).
- [x] The last-resort reset QUARANTINES the unopenable store as `*.broken` instead of deleting it — the bytes stay on disk for manual recovery.

Phase 11 — code-review fixes (three independent reviewers over the full diff, 2026-07-28):

- [x] `ReviewStore.load` no longer deletes on transient read failure (which could have wiped the whole review history during a background wake) — and no longer deletes at all: pre-0054 files decode fine, so the deletion premise was false. Skip, never destroy.
- [x] The app lock re-locks on backgrounding (scenePhase reset in the three gated views) and turning it OFF now requires Face ID — previously both gaps made the lock advisory.
- [x] Demo surfaces (`onboardingDemo`/`preview`/`demoSeed`) are excluded from the corpus payload, so DEBUG seed data can never ship as research; test-covered in the hostile week.
- [x] Legacy notifications cancelled on launch (pre-0054 builds scheduled a REPEATING Sunday backstop that would otherwise fire forever after upgrade).
- [x] Legacy `web-visits.jsonl` purged from the App Group container on ingest.
- [x] Export/diagnostics temp files deleted when their share sheets dismiss.
- [x] Fixture `findings` sentences rewritten opens-free (nine walk-away claims the mechanical transform missed).
- [x] privacy.md: removed the mood-meter/Apple Health promise (feature never built) and the "whether you continued or backed out" claim; comment rot fixed across nine files.

Noted, not fixed (pre-existing or accepted): the web "Reach #2" first-reach flicker, histogram drift in two non-strict fixtures, drizzle meta snapshots diverging since 0001 (tell Chris before his next `drizzle-kit generate`), export double-tap double-prompt, and `MigrationTests`' self-consistency limit (mitigated by two independent field-by-field diffs of SchemaV1 against fb1fcc5; the true proof is the install-over-old-build device test).

Phase 10 — final from-scratch audit outcomes (Ananta, 2026-07-28):

- [x] `Reach.intercepted` KEPT, documented as deliberately dormant: the only record of the paused/slid-through distinction, reserved as a future report dimension. (The opens purge had orphaned its last reader.)
- [x] `Reach.inputMethod` KEPT with a declared future: exported today, and destined for the report digest as a low-priority hint so the model can read through dictation garble (spoken vs typed have different error profiles) without over-weighting it.
- [x] `createdAt` → `trackedSince` on `Target` and `WebTarget` (`@Attribute(originalName:)` maps V1 values through the migration; proven in `MigrationTests`).
- [x] `LedgerExport` honors the operational-consent toggle and builds its file on tap, not on every Diagnostics render.
- [x] Declared-dormant ledger, so the next audit reads intent instead of flagging: `isPro` (entitlement seam), `trackedSince` (awaiting a "Tracking since" surface), `intercepted` (paused dimension), `inputMethod` (dictation hint). Everything else in the schema has a reader.

Phase 8 — flat sensitivity (Ananta, 2026-07-28: "let's go flat", one setting):

- [x] Delete `isSensitive` from `Target`, `WebTarget`, and `Reach`, and every reader: the digest filter, `ReflectionSelector`'s sensitive-turn filter, the corpus exclusion, the export's field-and-nil-text handling, the AddTargetView toggle.
- [x] Add `AppLock` (Core) + one Settings toggle "Lock with Face ID"; gate the mirror, journal, weekly review, and Export data behind `BiometricLock` when on. Export rows now always carry full text (schemaVersion 5) — the audit's tier-1 sensitive-metadata leak is resolved by gating the share action itself.
- [x] Copy sync: privacy.md §3, `ResearchDisclosureView`, `RESEARCH_METHODOLOGY.md`, `CLAUDE.md`; supersession note on 0002.

> **TEST BEFORE MERGE (Ananta's note):** exercise the app lock on device on
> this branch — toggle it on in Settings, then confirm Face ID gates each of:
> a mirror, the journal, the weekly review cover, and Export data; confirm all
> four open freely with the toggle off; confirm backgrounding and returning
> re-locks a previously unlocked screen. **And the migration:** install this
> build over the current one and confirm your tracked apps, mirrors, and
> journal entries are all still there (no store reset).

Known residue, deliberately left: ~~`checkin.*` UserDefaults keys on existing
installs~~ (superseded by phase 13: `LegacyCleanup` now removes them).
If notifications ever return, they return deliberately, with the permission
ask designed in — 0050's announce/backstop rationale lives in git history.

Phase 13 — from-scratch no-remnants audit (Ananta: "as if we were building
from scratch today without any of this old history"; three auditors — code
and tests, docs and user copy, persisted-data resurfacing — 2026-07-28):

- [x] `LegacyCleanup.run()` at launch on both platforms: removes `checkin.*`
  defaults (reversing the "deliberately left" call above — no-remnants
  outranks tidiness), deletes stale tmp export/diagnostics files, and sweeps
  orphaned journal audio older than a day (`JournalRecorder.sweepOrphans`).
  Notification cancellation was in this sweep briefly, then cut (Ananta): the
  old builds only scheduled if permission was ever granted, no real install
  ever granted it, and the install base is the two of us — so there is
  nothing to cancel and the app carries zero notification code.
- [x] The ReviewStore purge now also unlatches `WeeklyReviewCoordinator`'s
  considered-key for a purged week, so a review deleted for opens-era content
  regenerates in today's vocabulary instead of leaving a silent hole.
- [x] Comment/doc archaeology stripped from the code: QuickReflectionView's
  open/resolve doc comments, InterceptionGate's resolution framing,
  BiometricLock's per-target-sensitivity doc, and stale comments in
  MirrorView, JournalsListView, WrappedCardFace, ReflectionSelector,
  TargetsListView, WebReflectionView, and both app entry points — all rewritten
  to describe today's model.
- [x] `WeeklyDigest.AppWeek.topReason` deleted (nothing rendered it — reasons
  are free text, not rankable labels), with CardComposer, RealWeekDigest,
  every fixture JSON, and ReviewTests following.
- [x] Fixture families renamed to today's vocabulary: finding kinds
  `resistRate`→`volume`, `reasonFingerprint`→`themes`, `hesitation`→`rhythm`,
  `state`→`tone`; `chip-only-week` → `short-answers-week` (chips don't exist);
  put-the-phone-down sentences rewritten words-derivable.
- [x] User copy: onboarding says "type why, or hold to speak it"; both pause
  surfaces say reaches are still counted; the Safari popup no longer says
  "attempts"; project.yml's Face ID and speech plist strings describe the flat
  lock and on-device transcription.
- [x] README fully rewritten as today's product (reaches, reasons, times;
  three pillars; flat lock; corpus = app × hour × reaches). Site copy
  (FeatureGrid, HowItWorks, MirrorShowcase, Heatmap, Hero, Faq) rewritten the
  same way — no check-ins, no reason packs, no sparklines-per-reason, no
  searchable journal, no per-app Face ID.
- [x] `server/README.md` retitled (entitlement desk + research corpus, with
  the `/v1/contribute` route); RESEARCH_METHODOLOGY's example finding and
  REVIEW_LAB's vocabulary updated.

Still needing a human eye, not greppable: `site/public/screenshots/*.png`
almost certainly show the pre-0054 UI (reason buttons, opens counts) and need
reshooting once the visual branch lands.

Phase 14 — third review pass, on the squashed branch (three reviewers:
correctness/data, fresh-eyes from-scratch read, introduced-defect hunt over
the diff, 2026-07-29):

- [x] **The digest's week had no upper bound.** `RealWeekDigest.build` filtered
  `at >= weekStart` with no `< now`, and generation runs at the first app-open
  AFTER the close — so a reach made between the close and the next launch was
  counted in the closing week AND the one already underway, while the corpus
  contribution (correctly bounded) reported a different total for the same
  week. Both windows are half-open now. Pre-existing, not introduced by 0054.
- [x] **The pre-0054 purge tell is structural, not a byte scan.** The old
  comment claimed the quoted tokens could not appear inside JSON string
  values; false for a value EXACTLY equal to the token, so a custom target
  named `opens` would have had its review deleted and regenerated on every
  launch. It now parses the JSON and looks for an `opens` KEY or a `walkedAway`
  card `kind` — positions the user cannot author. A file that will not parse is
  not claimed to be pre-0054; it falls through to the decoder and is skipped.
  `ReviewStorePurgeTests` gained the exact-value case.
- [x] **Mac bootstrap is process-level.** It ran in every "main" window's
  `.task`, so opening a second window re-ran `LegacyCleanup` and could delete
  an export temp file out from under a share sheet open in the first.
- [x] **CLAUDE.md was describing the opposite of the shipped purge** ("still
  decode… never deleted") — a leftover from the pass that briefly removed
  deletion, never re-corrected when no-remnants reinstated it. Rewritten to
  state the real rule: old *eras* are purged, unreadable *files* are left
  alone. Its `schemaVersion 4` claim corrected to 5.
- [x] **Dev tooling was verifying the dead schema.** `verify-corpus.sh` applied
  only migrations 0000–0001, inserted `reason_code`/`opens`/`deliberation`, and
  queried the three dropped views — so today's `publishable_app_by_hour`
  k-anonymity gate was verified by nothing; it now globs every migration,
  inserts real cells, and asserts the dropped columns stay dropped.
  `verify-migrate.sh` asserted the dropped views exist (a guaranteed failure);
  it now asserts the new view exists AND the old three are gone.
  `scripts/webext-check/check.mjs` asserted the removed time-on-site clock and
  a `sensitive` rule flag; those checks are inverted into guardrails that no
  timer starts and no duration slice is ever reported.
- [x] **Eight fixtures contradicted their own evidence**: findings claiming
  more late-night reaches than the histogram holds (`big-change` 22 vs a
  ceiling of 16, `first-week` 11 vs 8, `hostile-labels` 15 vs 13), histograms
  that did not sum to their app totals (`heavy-week` 114/119,
  `hostile-labels` 33/34), complete logs disagreeing with their own histograms
  (`light-week`, `short-answers-week`), Reddit "most often in the evening"
  over logs that end at 4pm (`freeform-week`, `saga-week-1`), a Sunday count
  of 2 over a log with 1, and two reflections still ending "(marked energy:
  low)" — a probe removed back in 0025. All corrected against each fixture's
  own data.
- [x] **And the reason they drifted: nothing checked the arithmetic.**
  `testFixtureNumbersAgreeWithTheirOwnEvidence` now holds every fixture to its
  own numbers — histogram sums to the app totals, a complete log matches its
  histogram exactly, and every "N of M App reaches came after H" claim is
  within the histogram's ceiling and exact against a complete log. Verified by
  sabotage: perturbing one fixture's histogram fails the test.
- [x] **`MigrationTests`' `trackedSince` assertion was tautological** — the V1
  fixture's `createdAt` was set to "now", so a broken `originalName` mapping
  that re-defaulted the field would still have passed. The V1 rows are
  backdated to a fixed 2023 date and asserted by equality; `isPro` survival is
  asserted too.
- [x] Comment archaeology: "confirmed opens" in the app-intent path (also
  factually wrong — a paused fire mints a reach, a cooldown fire records
  nothing), "visit slices" in a project.yml target comment, and "reason label"
  in four privacy comments where reasons are free text. `SystemSettingsLink`
  (notification-settings deep link, zero callers) deleted outright.

Not fixed, deliberately: one reviewer flagged the un-cancelled pre-0054 Sunday
backstop notification as major. That cancellation existed and was removed on
purpose earlier this phase — it only ever mattered on a device that granted
notification permission, and none did (Ananta: "we didn't have anything that
had notifications").

Not runnable here: `verify-corpus.sh` and `verify-migrate.sh` were syntax-
checked only, since this machine has no Postgres. Chris should run both
against a real cluster before deploying migration 0002.

## Validation Checklist

- [x] iOS and Mac targets build; `AttentionMirrorTests` pass; server test suite passes.
- [x] Grep proves the purge: no `Open` model, no `opens` reads, no `walkedAway`, no `isPro`/`sliceCount`/`endedReason`, no `withheldFromPublication`, no `ReasonCode`/`Deliberation` in the payload, no `attempts`-named reach code outside history docs.
- [x] Mirror totals follow the new one-sentence rule (manual excluded) on seeded data.
- [x] Export JSON is schemaVersion 5, has no `opens` and no sensitivity field, and excludes demo-surface rows.
- [x] Wire payload validates against the v2 server schema locally (server tests cover accept + reject-of-v1).
- [ ] Wrapped review renders a five-card deck; old stored weeks either decode or are cleanly dropped, no crash.
- [x] The three consent/privacy copies agree with each other and with the code.
- [ ] Device pass by Ananta: intercept flow, paused flow, weekly review, export share.

## References

- Session data audit (2026-07-28): persisted-model, egress, and export sweeps.
- `docs/explorations/0045_[_]_REACH_AND_OPEN_AS_FIRST_CLASS_MODELS.md` — superseded in its `Open` half by this doc.
- `docs/explorations/0052_[_]_ANONYMOUS_TELEMETRY_AND_THE_ATTENTION_CORPUS.md` + `docs/RESEARCH_METHODOLOGY.md` — the placeholder dimensions this removes.
- [SwiftData migrations: lightweight vs custom — Blake Crosley](https://blakecrosley.com/blog/swiftdata-migrations-guide)
- [Lightweight vs complex migrations — Hacking with Swift](https://www.hackingwithswift.com/quick-start/swiftdata/lightweight-vs-complex-migrations)
- [A deep dive into SwiftData migrations — Donny Wals](https://www.donnywals.com/a-deep-dive-into-swiftdata-migrations/)
