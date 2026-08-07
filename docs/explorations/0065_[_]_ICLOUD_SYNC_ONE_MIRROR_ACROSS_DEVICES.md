# iCloud Sync: One Mirror Across Devices

## Problem Statement

The app today is a set of islands. Each device — an iPhone, a second iPhone, an
iPad (if we ever enable the family), a Mac — keeps its own SwiftData store, its
own weekly-review JSON files, its own latches. A person who reaches for
Instagram on their phone in the morning and on their Mac at night gets two
partial mirrors, two weekly reviews, and no single answer to "what did my week
actually look like?"

The wish: the app should work across all of a user's devices, aggregate reaches
from all of them, and produce **one weekly review per user** — without accounts,
without a login screen, without us running an identity service. The user's
Apple ID and their iCloud should *be* the account.

Two questions, deliberately separated:

1. **Does iCloud make sense as the data store?** (Is CloudKit the right sync
   substrate for this data model and this privacy posture?)
2. **When?** Before we ship — so the schema is born sync-ready — or later, when
   multi-device is a feature we're actually building?

## Executive Summary

**Yes to iCloud, and the timing question splits in two.** CloudKit's private
database is close to purpose-built for this app's constraints: no accounts (the
Apple ID is the identity), no server we operate holding user text, data that
counts against the *user's* iCloud quota rather than our bill, and end-to-end
encryption available for the sensitive field (the reflection text). SwiftData
has a built-in path (`ModelConfiguration(cloudKitDatabase:)`) that fits the
existing stack in `AppDatabase.swift`.

But "plan for it upfront" does not mean "build it now." The expensive part of
sync is not the plumbing — it is the distributed-systems semantics this repo has
quietly accumulated in single-device form: the weekly-review generation latch
(`weekExists`), the research-contribution latch, Target dedup when the same app
is added on two devices, and Shortcuts automations that pin `Target.id` UUIDs.
Those all need real design when sync arrives, and none of them get cheaper by
being built early against zero users.

What *does* get dramatically cheaper by being decided now — while the installed
base is approximately zero and `SchemaHistory.swift` is two versions long — is
**schema hygiene**: CloudKit categorically rejects models with
`@Attribute(.unique)` (all three live models have it), requires every property
to be optional or defaulted, and — once a schema is deployed to CloudKit
production — never lets you remove or retype a field again. Being sync-*ready*
is a short checklist. Being sync-*on* is a project.

**Recommendation: sync-ready now, sync-on later.** Land a V3 schema and a set
of written rules (natural keys, no new device-local latches, UUIDs never
recycled) before ship; enable CloudKit as its own post-ship milestone, in the
order reaches → review artifacts → corpus semantics.

## Current State In The Repository

> Written before the pre-ship work landed, and left as written — this is the
> analysis that justified the change. What has since moved: `SchemaHistory.swift`
> now holds a frozen `SchemaV2` and a live `SchemaV3`, the three models carry no
> uniqueness constraints and are fully defaulted, `WebTarget.reaches` exists, and
> `Reach.reflection` is cloud-encrypted. Everything in "the per-device state",
> "identity that must not wobble", and "the edges" is still true.

### The store

- [`AttentionMirror/Core/AppDatabase.swift`](../../AttentionMirror/Core/AppDatabase.swift)
  — one SwiftData `ModelContainer`, store in the App Group container, opened
  with `MirrorMigrationPlan`. No `cloudKitDatabase` option; purely local.
- [`AttentionMirror/Model/SchemaHistory.swift`](../../AttentionMirror/Model/SchemaHistory.swift)
  — `SchemaV1` (frozen), `SchemaV2` (live), one lightweight stage. The 0054
  discipline: every model change is a new `VersionedSchema` plus a stage.
  Exactly the muscle a CloudKit adoption needs.
- The three live models — [`Target.swift`](../../AttentionMirror/Model/Target.swift),
  [`Reach.swift`](../../AttentionMirror/Model/Reach.swift),
  [`WebTarget.swift`](../../AttentionMirror/Model/WebTarget.swift) — each carry
  `@Attribute(.unique) var id: UUID`. **CloudKit sync refuses unique
  constraints outright**, so today's schema cannot be handed to
  `cloudKitDatabase:` at all; that alone forces a V3.
- `Reach.at`, `Reach.surface`, `Reach.intercepted`, `Target.displayName` (and
  friends) have no schema-level defaults. CloudKit requires every attribute
  optional-or-defaulted; another V3 item. (Relationships are already compliant:
  `Reach.target`/`Reach.webTarget` are optional, the inverse arrays have
  defaults, and delete rules are `.cascade`, not `.deny`.)

### The per-device state that would have to become per-user

- [`AttentionMirror/Wrapped/ReviewStore.swift`](../../AttentionMirror/Wrapped/ReviewStore.swift)
  — weekly reviews are JSON files in Application Support, one per week,
  deliberately outside SwiftData. Per device today. The user's wish ("one
  report per week that includes all devices") makes this the second thing to
  sync — or to regenerate from synced reaches.
- [`AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift)
  — generation is guarded by `store.weekExists(weekEnding)`: a latch against
  *wake sources on one device* racing. Two devices racing is a new problem the
  latch cannot see.
- [`AttentionMirror/Core/ResearchContribution.swift`](../../AttentionMirror/Core/ResearchContribution.swift)
  — the corpus contribution latch (`research.contributedWeeks`) is UserDefaults,
  deliberately the only research state on device. Today one corpus row means
  *one week of one device* — the code comment says exactly that. Sync changes
  the meaning of a row (see "The corpus problem" below).
- [`AttentionMirror/Core/RetriggerGuard.swift`](../../AttentionMirror/Core/RetriggerGuard.swift)
  / `StampWindow` — cooldown stamps in UserDefaults. These should **stay
  device-local**: a reach on the phone should not suppress the reflection
  screen on the Mac. Not everything wants to sync; this is the counterexample
  to keep in mind.

### Identity that must not wobble

- [`AttentionMirror/Intents/TargetAppEntity.swift`](../../AttentionMirror/Intents/TargetAppEntity.swift)
  — Shortcuts automations pin `Target.id` UUIDs. 0054's migration went out of
  its way to preserve them. Any future dedup pass ("Instagram was added on both
  devices") that deletes the losing row **breaks the losing device's
  automation silently**. Dedup must merge reaches onto a survivor *and* keep
  the loser's UUID resolvable (alias table or re-point rule), or the
  `EntityQuery` must learn a natural-key fallback.

### The edges of "all your devices"

- The iOS app is iPhone-only (`TARGETED_DEVICE_FAMILY: "1"` in
  [`project.yml`](../../project.yml), enforced for TestFlight orientation
  reasons). "Works on iPad" is its own scope — device family, orientations,
  layout — independent of sync.
- The Mac target compiles the same sources
  ([`AttentionMirrorMac/MacApp.swift`](../../AttentionMirrorMac/MacApp.swift))
  but its store is a different file on a different machine. Sync is the only
  realistic unifier; there is no shared-container trick across devices.
- Entitlements today are App Group only
  ([`AttentionMirror/AttentionMirror.entitlements.template`](../../AttentionMirror/AttentionMirror.entitlements.template)).
  CloudKit adds an iCloud container entitlement plus remote-notification
  background mode — and, per the 0036 signing setup, another
  `scripts/gen.sh`-rendered, per-developer-substituted value. The Mac dev-loop
  memory applies: iCloud entitlements are profile-gated exactly like the App
  Group, so ad-hoc Mac dev builds need the same care.

### What sync does NOT solve

Interception is inherently per-device. Shortcuts automations, the Safari
extension, and the Mac activation observer are all installed and configured on
each device separately — CloudKit moves *data*, not automations. Syncing makes
the **mirror, journal, weekly review, and corpus** whole; onboarding stays
per-device. (Syncing `Target` rows does mean a target added on the phone
appears pre-listed on the Mac, which shortens — but cannot eliminate — the
second device's setup.)

## External Research

Findings from Apple documentation and the practitioner literature (fatbobman,
Hacking with Swift, CloudKit docs); sources at the end.

### SwiftData's built-in path

- `ModelConfiguration(cloudKitDatabase: .automatic)` (or `.private("iCloud.…")`)
  turns on CloudKit mirroring over the same NSPersistentCloudKitContainer
  machinery Core Data uses. Requirements, enforced at container-open time
  (violations crash creation or silently fail sync):
  **no `#Unique` / `@Attribute(.unique)`**, every attribute optional or given a
  default, every relationship optional *with an inverse*, no ordered
  relationships, no `.deny` delete rules.
- Entitlements: iCloud → CloudKit with a container, plus Remote Notifications
  background mode so silent pushes can trigger imports. The CloudKit schema is
  auto-created in the *Development* environment as the app runs.
- Sync is opaque by design: no progress API, no per-record callbacks in the
  SwiftData surface, eventual consistency measured in seconds-to-minutes.
  The simulator **cannot receive CloudKit pushes** — remote changes appear
  only on relaunch/refetch; two physical devices is the honest test rig.
  (This isn't theoretical fragility: iOS 26.4 shipped a CloudKit push bug that
  delayed sync app-wide until 26.5.)
- Once CloudKit is on, **only lightweight migrations remain available** —
  custom/heavy migration stages are off the table. The 0054 discipline
  (`SchemaHistory` + `MirrorMigrationPlan`) survives, but every post-sync
  stage must be lightweight *and* CloudKit-additive.
- Sync is coupled to the signed-in iCloud account: **switching Apple IDs
  replaces the local mirrored data** with the new account's. Offline and
  signed-out behavior is otherwise the good kind of boring: the store works
  locally and mirrors when an account appears. **No login UI ever** — exactly
  the no-accounts wish.

### Enabling CloudKit on an existing store

- Export of *pre-existing* rows rides on persistent history tracking: rows
  written before history tracking existed are invisible to the mirroring
  machinery (the classic Core Data workaround was to touch every object).
  SwiftData's default store keeps history tracking always on, which should
  make today's rows exportable when `cloudKitDatabase:` flips from `.none` —
  but Apple documents no supported recipe for the flip, and the container
  crashes at load if any model violates a CloudKit rule. **Test the exact
  upgrade path against a copy of a real on-disk store** (the `MigrationTests`
  pattern, extended).
- This is the core argument for schema hygiene now: make the models
  CloudKit-legal before shipping the local-only version, so the later flip is
  configuration, not migration.
- Never move a live store file with `migratePersistentStore` under a CloudKit
  container (it breaks mirroring until relaunch); relocations happen with
  FileManager before the container loads.

### Production schema is append-only

- CloudKit schemas deploy from Development to Production per container. In
  Production you can **add** record types and fields, but never delete, rename,
  or retype them (a "rename" is a delete+add — data loss). Development can be
  reset freely; Production cannot, short of a new container. This is the
  strongest argument for *not* enabling sync the week before the data model's
  next re-think: the store's migration plan can drop fields (0054 did), but a
  deployed CloudKit schema carries every mistake forever. Enable sync when the
  model has stopped moving — 0054 just made it stop moving, but let
  ship-feedback confirm that.
- **The deployment is a manual release step**: dev/ad-hoc builds default to
  the Development environment, while **TestFlight and App Store builds always
  use Production** regardless of the `icloud-container-environment`
  entitlement. Ship a TestFlight build against an undeployed schema and sync
  silently fails. Development-environment data never migrates to Production —
  only the schema does.

### Encryption

- The CloudKit private database is encrypted at rest and in transit; with
  Advanced Data Protection enabled by the user, all third-party encrypted
  fields and assets become end-to-end encrypted (only trusted devices hold
  keys). Field-level `@Attribute(.allowsCloudEncryption)` stores the field in
  `CKRecord.encryptedValues`, keyed from the user's iCloud Keychain; it
  affects only the iCloud copy, not local storage.
  **`Reach.reflection` — the user's own words — must carry
  `.allowsCloudEncryption` from the first synced version**, because encryption
  status is part of the schema: a field deployed plain to Production can never
  be flipped to encrypted later. (Encrypted fields cannot be indexed or
  queried server-side; we never query reflections server-side, so the cost is
  zero.)

### The alternatives

- **CKSyncEngine** (iOS 17+): the modern low-level engine — you map your own
  records, own conflict resolution, get explicit sync state. Better fit for
  document apps or non-Core-Data stores; adopting it here would mean
  hand-writing the mirroring SwiftData gives for free. Worth knowing it exists
  as the escape hatch if SwiftData's opacity ever becomes intolerable.
- **`NSUbiquitousKeyValueStore`**: 1 MB / 1024 keys per app, last-writer-wins,
  no push entitlement needed, and — usefully — app-scoped rather than counted
  against the user's iCloud quota. Too small and too lossy for reaches,
  right-sized for *preferences* (syncing the AppLock preference or sort order
  is a non-goal today, but this is the tool if ever).
- **iCloud Documents** (`NSUbiquitousContainers`): file-level sync; could move
  `ReviewStore`'s JSONs as-is, but brings conflict *files* (the classic
  `weekEnding` collision would surface as duplicate documents to reconcile),
  a second sync system beside CloudKit, and a Mac-distribution trap: ubiquity
  containers are **Mac App Store-only** — Developer ID builds get CloudKit and
  the KV store but not iCloud Drive containers. If the Mac app ever ships
  outside MAS, review sync must ride CloudKit records, not documents.
- **Our own backend + accounts**: rejected without much ceremony — the user
  explicitly does not want accounts, the privacy posture ("we never see your
  words") is the product's spine, and the corpus server was deliberately built
  identity-free (`ResearchContribution`: "a pseudonym is not" an acceptable
  loss).

### The dedup pattern

- With unique constraints off the table, the canonical Apple pattern is: on
  every remote-change notification, walk persistent history for newly imported
  rows, fetch candidate duplicates by natural key, deterministically pick a
  survivor (lowest UUID), re-point children, delete the losers — on every
  device, idempotently, so all devices converge on the same survivor.
- The *trigger* machinery is generational: Core Data exposes remote-change
  notifications directly; SwiftData History arrives iOS 18+, and iOS 27's
  `HistoryObserver` is aimed at exactly this react-to-sync job. The repo's
  iOS 17.0 floor predates all of it — by the time sync ships, raising the
  floor to whatever makes `HistoryObserver` available is likely the cheapest
  correct trigger (or fall back to a dedup sweep on foreground, which is
  cruder but floor-independent). For this app the natural keys are:
  - `Target`: `bundleIdentifier` (Mac) / `urlScheme` (iOS), falling back to
    case-folded `displayName`.
  - `WebTarget`: `host` + `matchScope` + `path`.
  - `Reach`: **no dedup wanted** — reaches are append-only events; two devices
    can never create "the same" reach. This is the part of the model that is
    *naturally* sync-friendly.
  - The Shortcuts wrinkle: the loser's UUID is pinned by automations
    (`TargetAppEntity`), so the survivor-election here must either re-point via
    an alias (a small `MergedTargetAlias` model: `oldId → survivorId`) or the
    `EntityQuery` must resolve missing UUIDs by natural key. The alias model is
    simpler and honest.

## Key Findings

1. **The data model is 90% sync-shaped already.** An append-only event log
   (`Reach`) with free-text payloads and optional parents is the easy case for
   CloudKit; 0054's purge removed exactly the models (`Open`, `WebVisit`) that
   would have made merge semantics ugly. The remaining 10% is `.unique`,
   missing defaults, and dedup for the two user-created catalogs.
2. **CloudKit answers the no-accounts wish precisely.** Apple ID is the
   identity, the private database is invisible to us, storage bills to the
   user's quota, and signed-out devices degrade to today's behavior with no UI.
3. **The genuinely upfront decisions are cheap; the feature is not.** Schema
   hygiene (V3), natural-key rules, and a "no new device-local latches" habit
   cost days now. Cross-device review generation, corpus re-semantics, and
   entitlement/provisioning work cost weeks whenever they happen — and cost
   the *same* weeks later, with better information.
4. **Production schema immutability inverts "do it early."** Deploying a
   CloudKit schema before shipping means freezing field decisions at the moment
   of least knowledge. The store's own migration plan stays flexible; the
   CloudKit schema does not.
5. **Sync silently rewrites the corpus's unit of measurement** — see below;
   this is a consent-copy change, not just code.
6. **One report per user is an aggregation choice, not just a sync choice.**
   Reaches syncing continuously makes any device able to write the week's
   review from the union; the new problem is electing *which* device writes
   (and contributes to research) — a latch that must itself live in the synced
   store.

### The corpus problem (flag early, decide later)

Today `wire schema: 2` cells are `app × hour × reaches` for **one device's
week**, and `publishable_app_by_hour`'s k-anonymity gate counts device-weeks.
With sync, every device holds the union of reaches, so either:

- **N devices each contribute the union** → the same reach lands N times
  (inflation, and the per-device latch can't prevent it), or
- **only the review-writing device contributes** (latch moves into the synced
  store) → one row means *one user's week across devices* — a different
  statistical unit.

The second is correct, but it touches all three consent copies (`privacy.md`
§3, `ResearchDisclosureView`, `RESEARCH_METHODOLOGY.md`) which must move in
lockstep per the 0052/0054 rule, and it changes the k-anonymity denominator.
Also: `privacy.md`'s "everything stays on this device" framing becomes
"everything stays on your devices and in your private iCloud, which we cannot
read" — true, but different words. The privacy page is the product's spine;
this rewrite deserves its own care whenever sync ships.

## Options And Tradeoffs

| | A. SwiftData + CloudKit (`cloudKitDatabase:`) | B. CKSyncEngine, hand-rolled | C. iCloud Documents for review JSONs only | D. Stay local, export/import | E. Own backend + accounts |
|---|---|---|---|---|---|
| Effort to reach "one mirror" | Medium (schema V3 + dedup + latches) | High (all of A plus the mirroring layer itself) | Low, but only reviews sync — mirrors stay split | Zero, but the feature doesn't exist | High, plus ongoing ops |
| No accounts / no login | ✅ Apple ID implicit | ✅ | ✅ | ✅ | ❌ defeats the premise |
| We can read user text | Never (private DB, field encryption) | Never | Never | Never | We hold it — posture collapse |
| Conflict story | Mirroring's last-writer-wins + our dedup pass | Fully ours (power and burden) | Conflict *files* per week | n/a | Fully ours |
| Sync visibility/control | Opaque, eventual | Explicit | File-level | n/a | Total |
| Fits existing `AppDatabase`/`SchemaHistory` | ✅ same stack, one config change + V3 | Parallel machinery beside SwiftData | Orthogonal bolt-on | ✅ | New client layer |
| Android/web future | ❌ Apple-only | ❌ | ❌ | ✅ (export is portable) | ✅ |
| Cost to us | $0 (user's quota) | $0 | $0 | $0 | Real money + on-call |

Option A is the recommendation. B is the documented escape hatch. C is worth
remembering as a *complement* (the review artifact could sync as a document),
but reviews-without-reaches doesn't deliver "one mirror." E is out on identity
grounds alone. The Apple-only column is worth one honest sentence: choosing
CloudKit is choosing the Apple ecosystem as the product's boundary — which the
interception mechanics (Shortcuts, Safari extension, NSWorkspace) already
chose.

## The Shape Of It

```mermaid
flowchart LR
    subgraph iPhone
        A1[Shortcuts automation] --> S1[(SwiftData store)]
        S1 --> M1[Mirror / Journal]
    end
    subgraph Mac
        A2[Activation observer] --> S2[(SwiftData store)]
        S2 --> M2[Mirror / Journal]
    end
    subgraph iPad someday
        A3[Shortcuts + Safari ext] --> S3[(SwiftData store)]
    end
    S1 <-->|mirroring| CK[(CloudKit private DB\nuser's iCloud, E2E-capable)]
    S2 <-->|mirroring| CK
    S3 <-->|mirroring| CK
    CK -.->|never| US[Us / any server we run]
    W[Winning device's Sunday close-out] -->|one review, one corpus row| R[Weekly review + corpus]
    S1 --- W
```

Per-device surfaces stay per-device; the stores converge; exactly one device
closes the week.

### Week close across two devices (the latch race)

```mermaid
sequenceDiagram
    participant P as iPhone
    participant CK as CloudKit
    participant M as Mac
    Note over P,M: Sunday close. Both may wake; reaches already merged.
    P->>P: weekExists("2026-08-09")? no
    P->>P: generate review from union of reaches
    P->>CK: save GeneratedWeek(weekEnding, generatedAt, deviceSalt)
    M->>M: weekExists? no (offline race)
    M->>M: generate review too
    M->>CK: save GeneratedWeek(same weekEnding)
    CK-->>P: merge: two GeneratedWeek rows for one week
    CK-->>M: merge: same two rows
    Note over P,M: Deterministic winner: earliest generatedAt,<br/>tie-break lowest deviceSalt. Both devices<br/>keep the winner's review, discard their loser.
    P->>P: winner? yes → contribute corpus row (once, per user-week)
    M->>M: winner? no → keep winner's review, contribute nothing
```

The latch (`GeneratedWeek`) must be a **synced model**, not a JSON file or
UserDefaults key — it is the one piece of coordination state, and the race
resolves by convergence, not prevention. The same election answers "who
contributes to research."

### Target dedup without breaking Shortcuts

```mermaid
flowchart TD
    N[Remote change notification] --> F[Fetch Targets grouped by natural key\nbundleId / urlScheme / folded name]
    F --> D{Duplicates?}
    D -- no --> Z[Done]
    D -- yes --> S[Survivor = lowest UUID]
    S --> R[Re-point loser's reaches to survivor]
    R --> AL[Write MergedTargetAlias: loserId → survivorId]
    AL --> DEL[Delete loser Target]
    DEL --> Q[TargetAppEntity.entities-for resolves\npinned UUIDs through the alias table]
```

## Recommendation

**Sync-ready now. Sync-on later, as its own milestone.** Concretely:

### Now (pre-ship, days)

1. **SchemaV3** in `SchemaHistory.swift`: drop `@Attribute(.unique)` from
   `Target`, `Reach`, `WebTarget`; give every attribute a default
   (`at: Date = Date()`, `surface: String = "appIntent"`, etc.). Lightweight
   stage — removals and defaults only. Nothing else changes; app code already
   never relied on the constraint (every `id` is minted once in `init`).
2. **Write the rules down** (this doc is most of it): UUIDs are forever
   (Shortcuts pins them); natural keys are `bundleIdentifier`/`urlScheme` and
   `host+matchScope+path`; reaches never dedup; cooldown stamps stay local;
   **no new per-device latches** — any future "did X happen this week?" state
   goes where it can someday sync.
3. **Reserve nothing at Apple.** Do *not* create the iCloud container or add
   entitlements yet — a deployed schema is forever, and an unused entitlement
   is review-bait (the HealthKit lesson in the entitlements template).

### Later (post-ship, when multi-device is the milestone)

4. Phase 1 — **reaches converge**: add the iCloud container +
   remote-notification entitlements to the 0036 signing pipeline, open the
   store with `cloudKitDatabase: .private`, mark `reflection` with
   `.allowsCloudEncryption`, land the Target/WebTarget dedup pass and the
   `MergedTargetAlias`. Ship: the mirror and journal show all devices.
5. Phase 2 — **one review per user**: `GeneratedWeek` synced latch with
   deterministic winner; the winner's `StoredReview` syncs as a CloudKit-backed
   model row (`StoredReviewRecord` holding the JSON blob — not iCloud
   Documents, which are MAS-only on Mac and add a second sync system). Syncing
   the artifact keeps the AI call single; losers adopt, never regenerate.
6. Phase 3 — **corpus honesty**: contribution moves to the winning device;
   rewrite the three consent copies together; revisit the k-anonymity
   denominator server-side.
7. Orthogonal, any time: iPad device family; Mac provisioning for the iCloud
   entitlement (the ad-hoc dev recipe grows one entitlement).

## Example Code

The eventual flip is small — which is the point of doing V3 early:

```swift
// AppDatabase.swift, Phase 1
let config = ModelConfiguration(
    schema: schema,
    isStoredInMemoryOnly: false,
    cloudKitDatabase: .private("iCloud.app.attentionmirror"))
```

```swift
// SchemaV3 sketch (SchemaHistory.swift) — the sync-ready shape
@Model
final class Reach {
    var id: UUID = UUID()                    // no .unique — CloudKit forbids it
    var target: Target?
    var webTarget: WebTarget?
    var at: Date = Date()                    // defaulted for CloudKit
    var surface: String = Surface.appIntent.rawValue
    var intercepted: Bool = true
    @Attribute(.allowsCloudEncryption)       // the user's words: E2E field
    var reflection: String?
    var inputMethod: String?
    // init unchanged — defaults are for the schema, not for callers
}
```

```swift
// The synced latch, Phase 2 — coordination state lives in the store
@Model
final class GeneratedWeek {
    var weekEnding: String = ""              // "2026-08-09"
    var generatedAt: Date = Date()
    var deviceSalt: UUID = UUID()            // tie-break only; never leaves iCloud
    var writer: String = ""                  // mirrors StoredReview.writer
}
// Winner = min by (generatedAt, deviceSalt) among rows for a weekEnding.
```

## Risks And Open Questions

- **SwiftData mirroring opacity.** No sync-progress API; a support question
  like "my Mac doesn't show my phone's reaches" has no in-app answer today.
  Mitigation: a debug-only sync inspector; escape hatch: CKSyncEngine.
- **The migration ceiling drops.** Once CloudKit is on, only lightweight
  stages remain possible, and every stage must also be CloudKit-additive. The
  0054 discipline gets a second clause; a future model re-think as aggressive
  as 0054's purge would be impossible post-sync. Price of admission — pay it
  knowingly.
- **Account switching.** Signing into a different Apple ID replaces the local
  mirrored data with that account's. For a journal, that reads as "my
  reflections vanished." Needs at minimum a copy decision, possibly an export
  nudge on account-change detection.
- **Migration interplay.** Does `cloudKitDatabase:` compose cleanly with
  `MirrorMigrationPlan` and the quarantine fallback in `AppDatabase`? Apple
  documents no supported flip-recipe for existing stores; needs a
  `MigrationTests`-style proof against a copy of a real on-disk store before
  Phase 1 ships.
- **First-sync flood.** A year of reaches exporting on first enable — fine at
  this app's data volume (rows are tiny), but the review backfill and
  `contributedWeeks` interplay on a *newly joined* device needs a test: a Mac
  joining in August must not backfill-generate July weeks the phone already
  closed. The `GeneratedWeek` latch answers this, but only once it exists —
  order Phase 2 accordingly, or gate backfill on sync having settled.
- **Quota-full iCloud.** Writes queue locally when the user's iCloud is full;
  behavior is degraded-but-local. Verify nothing user-facing lies about it.
- **Two same-model devices** (the "multiple phones" case) exercise every race
  above with identical timing habits; the deterministic-winner rules must not
  assume heterogeneous wake times.
- **Demo/preview data.** `DemoSeed` and `-preview*` launch arguments write to
  the store; a debug build signed into a real iCloud account would sync fake
  reaches into the user's real mirror. Debug builds should use `.none` or a
  separate container environment.
- **Does the Safari extension / Share extension ever open the store directly?**
  If any appex writes to the same store file, CloudKit mirroring from multiple
  processes needs checking (mirroring belongs to the app process; appexes
  should hand off via the existing inbox pattern in `Web/WebCaptureInbox.swift`
  — verify this holds everywhere).
- **Is multi-device real for the actual audience?** Sync-ready costs days and
  is insurance; sync-on costs weeks and should be pulled by evidence (users
  with Macs asking for it, the Mac app itself shipping) — not by architecture
  romance.

## Implementation Checklist

> **Status: the pre-ship half has landed.** SchemaV3 is in, the store is
> CloudKit-legal, and `MigrationTests` enforces that structurally on every run.
> Sync itself is **not** on — no iCloud container exists, no entitlement is
> requested, no CloudKit schema is deployed — which is the recommendation of
> this document, not an unfinished edge. The Phase 1–3 boxes below stay
> unchecked on purpose and are gated on shipping: a CloudKit production schema
> is append-only forever, so freezing the model before it has taken any user
> feedback is the one irreversible mistake available here. This doc therefore
> keeps its `[_]` until sync actually ships.

Now (pre-ship):

- [x] Add `SchemaV3` to `SchemaHistory.swift`: no `.unique`, all attributes
      defaulted; stage V2 → V3 in `MirrorMigrationPlan`.
- [x] Extend `MigrationTests` with the V2 → V3 path (and V1 → V3 chain).
- [x] Verify no code relies on `.unique` upsert semantics (audit `insert`
      call sites).
- [x] Add the sync-rules section to `CLAUDE.md` (UUIDs forever, natural keys,
      no new device-local latches, reaches never dedup).
- [x] Decide the container ID string (`iCloud.app.attentionmirror`) in this
      doc so 0036's signing pipeline has one source of truth when the time
      comes — without creating it yet.

Later (Phase 1 — reaches converge):

- [ ] iCloud + remote-notification entitlements through `scripts/gen.sh`
      templates (iOS and Mac); dev vs prod container environment strategy.
- [ ] `cloudKitDatabase: .private(...)` in `AppDatabase` (Release);
      `.none` for DEBUG/demo-seeded builds.
- [x] `@Attribute(.allowsCloudEncryption)` on `Reach.reflection` (SchemaV4 if
      V3 already shipped without it — or fold into V3 now and it's free).
- [ ] Target/WebTarget dedup pass on remote-change notification;
      `MergedTargetAlias` model; `TargetAppEntity` resolves through aliases.
- [ ] Two-physical-device test protocol (the simulator cannot receive
      CloudKit pushes).
- [ ] Deploy the CloudKit schema Development → Production **before the first
      TestFlight build with the entitlement** (TestFlight always uses
      Production); record what was deployed in an exploration.

Later (Phase 2 — one review per user):

- [ ] `GeneratedWeek` synced model; `WeeklyReviewCoordinator` consults it
      before `weekExists`; deterministic winner election.
- [ ] Sync the winner's `StoredReview` (decide: model row vs iCloud document).
- [ ] New-device backfill guard: joined-late devices adopt, never regenerate.

Later (Phase 3 — corpus honesty):

- [ ] Contribution latch moves into the synced store; only the week's winner
      submits.
- [ ] Rewrite `privacy.md` §3, `ResearchDisclosureView`,
      `RESEARCH_METHODOLOGY.md` together (device-week → user-week; "on this
      device" → "on your devices and your private iCloud").
- [ ] Revisit server-side k-anonymity denominator for user-weeks.

## Validation Checklist

- [x] `MigrationTests` proves V1 → V2 → V3 against a real on-disk store; app
      code compiles with zero references to `.unique`.
- [x] A store opened with the V3 schema round-trips reaches, targets,
      reflections, and Shortcuts-facing target IDs unchanged.
- [ ] (Phase 1) Two physical devices converge: a reach recorded on one appears
      in the other's mirror; a Target added on both dedups to one row and
      both devices' automations still fire.
- [ ] (Phase 1) Reflection text appears as an encrypted field in CloudKit
      console, not plaintext.
- [ ] (Phase 1) Signed-out / quota-full devices behave exactly like today's
      local-only app.
- [ ] (Phase 2) Two devices racing a Sunday close converge on one review and
      the loser's artifact is gone from both.
- [ ] (Phase 3) One user-week produces exactly one corpus row regardless of
      device count; all three consent copies describe the same payload.

## References

Apple documentation:

- Syncing model data across a person's devices (SwiftData + CloudKit):
  https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices
- `@Attribute(.allowsCloudEncryption)`:
  https://developer.apple.com/documentation/swiftdata/schema/attribute/option/allowscloudencryption
- Encrypting user data (CKRecord encrypted values):
  https://developer.apple.com/documentation/cloudkit/encrypting-user-data
- Advanced Data Protection data classes:
  https://support.apple.com/guide/security/advanced-data-protection-for-icloud-sec973254c5f/web
- `CKSyncEngine` (WWDC23 "Sync to iCloud with CKSyncEngine"):
  https://developer.apple.com/videos/play/wwdc2023/10188/
- CloudKit schema deployment tooling (WWDC21):
  https://developer.apple.com/videos/play/wwdc2021/10118/
- Dedup sample (Core Data + CloudKit, lowest-UUID survivor):
  https://github.com/apple/sample-cloudkit-coredatasync
- Developer ID capabilities (CloudKit outside MAS):
  https://developer-rno.apple.com/developer-id/
- Container environment entitlement / TestFlight-uses-Production:
  https://developer.apple.com/forums/thread/694531
- Existing-store flip pitfalls: https://developer.apple.com/forums/thread/808974 ,
  https://developer.apple.com/forums/thread/120328
- WWDC25 SwiftData: https://developer.apple.com/videos/play/wwdc2025/291/ ;
  WWDC26 SwiftData (`HistoryObserver`, `ResultsObserver`):
  https://developer.apple.com/videos/play/wwdc2026/274/

Practitioner literature:

- fatbobman — rules for adapting models to CloudKit:
  https://fatbobman.com/en/snippet/rules-for-adapting-data-models-to-cloudkit/
- fatbobman — production schema immutability ("Add-Only, No-Delete, No-Change"):
  https://fatbobman.com/en/posts/coredatawithcloudkit-4/
- fatbobman — fixing dev-vs-production sync failures:
  https://fatbobman.medium.com/fix-core-data-swiftdata-cloud-sync-issues-in-production-b35ae50f8501
- fatbobman — eight years with CloudKit (CKSyncEngine adoption reality):
  https://fatbobman.com/en/posts/my-eight-years-with-cloudkit/
- Hacking with Swift — SwiftData + iCloud requirements:
  https://www.hackingwithswift.com/quick-start/swiftdata/how-to-sync-swiftdata-with-icloud
- CloudKit 101 (quotas: private DB bills the user, free for the developer):
  https://www.rambo.codes/posts/2020-02-25-cloudkit-101
- iOS 26.4 CloudKit push regression:
  https://tidbits.com/2026/04/06/ios-26-4-cloudkit-bug-disrupts-icloud-sync-fix-coming/

Repo:

- `docs/explorations/0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md`
  (migration discipline, flat privacy, the purge that made the model
  sync-shaped)
- `docs/explorations/0052_[_]_ANONYMOUS_TELEMETRY_AND_THE_ATTENTION_CORPUS.md`
  (corpus semantics and the three consent copies)
- `docs/explorations/0036_[_]_PER_DEVELOPER_SIGNING_WITHOUT_A_SHARED_TEAM.md`
  (per-developer signing/entitlements pipeline the iCloud entitlement will
  join)
