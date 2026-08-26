# CLAUDE.md

## The name (0074) — read before grepping for the old one

The app is **Impulse Mirror** (`com.impulsemirror.app`, App Group
`group.com.impulsemirror`, scheme `impulsemirror://`, site
`impulsemirror.com`). It was **Attention Mirror** (`app.attentionmirror.app`)
until August 2026. Explorations 0001–0073, `docs/NAME_IDEAS.md`, the frozen
prompts `review-prompt-v1…v10.txt`, and commit history say the old name
because that was its name when they were written — do not "fix" them. The
only live places the old string may legitimately appear: Ananta's
per-developer ids in `Signing.local.xcconfig.example` (`com.attentionmirror.app`,
`group.com.attentionmirror.app` — registered under her team, not ours to
rename) and the Railway-generated desk/corpus hostnames
(`attention-mirror-*.up.railway.app`), which are service names that survive
a service rename and move only when custom domains are attached (0074).

## Data model: the study lineage (0080/0082, landed by 0083's waves) — read before touching study or reach data

The app is **study-only** (0082, Chris's call): you are either inside a
purchased one-week study of one app, or nothing is being recorded. If you are
about to write code that assumes a persistent set of tracked apps, a
multi-mirror home, always-on logging, or a weekly review, stop — that is the
v1 mental model, deleted by the 0080 swap PRs. The current shape
(`StudySchemaV1`, `Model/StudySchemaHistory.swift`):

- **`Study`** — one purchased week of one app. State lives IN the row
  (`purchased → configured → active → closingDue → reportReady → archived`;
  `StudyState.live` is everything through `closingDue`), which is what makes
  every lifecycle step survive force-quit: the row is the resume point.
  Transitions live on `StudyStore` and persist inside the method, never
  deferred to a caller. Single-active is enforced in `StudyStore.start` —
  code, never a uniqueness constraint.
- **`EntrySurvey`** — the three baseline answers (free text, pack-authored
  questions, 0082 screens 1f/1g). Answered BEFORE purchase; rows sit
  unattached (`study == nil`) until purchase adopts them, and unattached rows
  are deletable by the user (Settings → Studies — the 0082 funnel-data door).
- **`ClosingSurvey`** — the closing flow's write-once-whole record: sort
  outcomes, ≤3 anomaly answers, intention, the D3 share-card quote pick.
- **`Reach`** — unchanged from 0045/0054 (one row per distinct attempt,
  cooldown-bounded, reflection as free text, `intercepted`, `surface`), plus
  `clusterId: String?` — nil until the desk's validated classify answer
  writes it, once, at phase A (0080 finding 2).
- `Target`, `TrackingPeriod`, `WebTarget` carry over as the app-identity
  layer (UUIDs are forever — Shortcuts pins them). "Tracked apps" as a
  user-managed list is dead; the funnel's picker mints or reuses a Target per
  study.

**The seam rule** (0082 finding 1, unconditional since WP9):
`StudyStore.seamAdmits(targetId:at:)` is the FIRST question every
interception seam asks — the App Intent, `DeepLinkRouter`, the Mac observer.
Only a fire for the active study's app inside its watched week is admitted;
`.noStudy` / `.otherApp` / `.ended` are record-nothing pass-throughs (0076's
removed-app shape, deliberately NOT a `SilentOpen` case — outside a study
nothing may be counted at all). The dead automation firing after day 7 is
answered by silence plus one in-app study-complete card, never an
interstitial (0082 finding 2).

Still true from 0054/0071: privacy is FLAT (one `AppLock` switch, no
sensitive flags); "opened" is not a metric and turn-backs are not either
(gate D2 held the line); guided-button reflections write real sentences to
`Reach.reflection` tagged `InputMethod.buttons`, and **only `buttons` is
excluded from anything that quotes verbatim** — the study path enforces this
BEFORE the wire (`StudyReviewFlow.questionRequest` filters buttons out of the
quotes question, so the desk never ranks what the report may not print).
Counting rule unchanged (`MirrorStats.reaches`): every `Reach` counts except
`manual`-surface ones. The intercept's question is D1's wording — "What
sensation or thought brought you to {app} right now?" — supplied by the
pack's `prompt:`, not hardcoded.

## The paid loop (0079/0082, WP4/WP5/WP10): two consumables, no subscription

The subscription is DELETED (WP10, while it had zero subscribers — 0079's
window). If you are about to reference `Entitlement`, `EntitlementState`,
`SubscriptionSnapshot`, `PaywallView`, `SubscriptionSettingsSection`,
`currentEntitlements`, or `WeeklyReviewStatus`, stop — those files are gone.
The current shape:

- **Two consumables** (`com.impulsemirror.app.study.first` $14.99 /
  `.study.repeat` $9.99; `StudyPurchase.swift`, the app's purchase
  quarantine). Tier selection is client-side
  (`StudyPurchase.tier(history:)` over `StudyStore.hasEverProvisionedStudy`
  — a purchased `Study` row or a vaulted credit; demo/test rows without a
  `purchaseTxnId` deliberately do NOT flip the tier). Prices are never
  hardcoded; the paywall renders live `Product.price`.
- **Purchase-time provisioning** (0079 finding 1): a consumable never
  appears in `currentEntitlements`, so the JWS goes to
  `/v1/study/provision` BEFORE `finish()` — provision → record (credit into
  `StudyCreditVault`, Keychain) → finish. A crash anywhere in that window
  self-heals through unfinished-transaction redelivery plus the desk's
  per-transaction idempotency (same JWS, same credit — also the
  reinstall-restore path, surfaced as "Restore a purchase" in Studies
  settings and on the locked code-entry section, via
  `StudyPurchase.restore`; `SKIncludeConsumableInAppPurchaseHistory` in
  project.yml is what makes finished consumables visible to it, and it must
  never be dropped once a build has sold anything).
  `StudyPurchase.resumeUnfinished` is the ONLY finisher of study
  transactions; `startListening()` skips them on purpose.
- **The wake runs the study path only, in two phases**
  (`WeeklyReviewWake.run` → `StudyReviewFlow.run` — still the ONLY place the
  sequence exists; do not add a copy). **Phase A (prepare)**, at
  `closingDue`, BEFORE the closing UI: the one desk call
  (`/v1/study/generate`, vaulted credit, breaker-bounded), validate, merge
  `clusterId`s, persist pile/quote proposals durably — idempotent, so no
  wake ever makes a second call. **Phase B (finalize)**, once a
  `ClosingSurvey` exists: no desk call — render deterministically, lint
  (log-only on live reports; only user verbatim can violate), write the
  report JSON, `closingDue → reportReady`, owe the receipt. A degraded week
  (dead credit, no credit, desk down past retries) still finishes without
  AI sections; a paid report is never abandoned.
- The desk makes the model call itself now (`STUDY_INFERENCE_KEY`, a capped
  inference key — a DEPLOY PREREQUISITE: absent, generate answers 503 and
  reports ship without AI sections; the canary watches for exactly this).
  The old weekly key route (`/v1/key`, `ProvisionedKey`,
  `ReviewWriterResolver`, Pilot Desk) survives as lab machinery only.

## The Pro beta gate (0075, re-keyed by WP10) — what ships locked, and what does not

`ProBeta` (Core/ProBeta.swift) is a runtime latch, but read this carefully —
it does NOT gate the purchase flow. The onboarding funnel (picker → live
demo → baseline → paywall) ships open to every fresh install, and **buying a
study self-activates the product surfaces**: `isActive` is `isUnlocked` OR
owned-study (`StudyStore.hasEverProvisionedStudy` — 0075's
entitlement-overrides-the-lock, reinterpreted for consumables). What a
locked, unpaid device never sees: the Studies section (a code-entry row with
a Restore button stands in its place), the browse home's start-a-study card,
the "Last study report" Diagnostics row — and, the part that is not
cosmetic, **its wake sources never run the study pipeline and never settle
transactions**, so it makes no desk call of any kind.

Things that will bite if forgotten:

- **The unlock is an access code hashed into Info.plist**
  (`PRO_BETA_CODE_HASH` → `ProBetaCodeHash`). Since 2026-08-22 the code is
  committed in PLAIN TEXT in `Signing.xcconfig`, beside its hash — a
  deliberate decision (private repo, developer convenience, only the hash
  ships), so do not "fix" it by scrubbing the code. A blank hash still means
  *no code opens the build*, and a stale `PRO_BETA_CODE_HASH` in
  `Signing.local.xcconfig` wins over the committed one. The salt lives in
  `ProBeta.salt`; the shasum one-liner is documented in `Signing.xcconfig`.
- **The Developer rows key on `isUnlocked` alone** — paying does not hand
  anyone the developer tools. The demo-study row (gate D4: Settings →
  Studies → "Open the demo study", a `reportReady` Instagram week from the
  dense fixture) keys on `isUnlocked` too: it is a review/developer door,
  not a product feature. Pilot Desk and Report Lab stay `#if DEBUG` inside
  the Developer group; the Review Lab is deleted (0080 swap).
- **DEBUG builds start unlocked**; `-proBetaLocked` previews the shipped
  state. The **unit-test host launches `-proBetaLocked`**
  (`ImpulseMirror.xctestplan`) and that is load-bearing: a locked host never
  runs the wake or settles StoreKit transactions mid-suite against the
  production desk. One consequence of the owned-study override:
  `isActive` on the host also consults the host's real store and Keychain
  vault, so tests that touch `StudyCreditVault` must clear it around
  themselves (StudyPurchaseTests does) — a leftover credit would activate
  the host on the next launch.
- `proBeta.unlocked` is a deliberate per-device UserDefaults latch (0065
  rules considered: an owned study is store-backed state that opens the
  product surfaces on its own, and "this device was shown the developer
  rows" is device state).
- App Review must be told: the code goes in Notes for Review
  (`docs/LAUNCH_READINESS_RUNBOOK.md` Pass 3 has the exact text), because
  guideline 2.3.1 forbids *undisclosed* dormant features — the disclosure
  is what makes this legal. The disclosed walk is code → demo study →
  report; the closing flow is not demoable from the demo study (it seeds
  `reportReady`), a known caveat recorded in the runbook.

## Parked for launch (0066) — read before "cleaning up" either of these

Two whole features are **parked**: built, tested, and deliberately
unreachable in a shipping build. They are NOT dead code, and the no-remnants
policy does NOT apply to them. Do not delete them in a tidy-up pass.

- **Web / Safari interception, on BOTH platforms.** `project.yml` embeds
  neither `ImpulseMirrorShare`, `ImpulseMirrorWebExt`, nor the Mac's
  `ImpulseMirrorWebExtMac` (edges commented out, not removed), and
  `DeepLinkRouter` no longer handles `?webTarget=`. Everything else stays:
  `ImpulseMirror/Web/`, `WebReflectionView`, `TrackedSitesView`,
  `SafariSetupView`, `Surface.safariExt`, `WebTarget`, and their tests —
  and **`WebTarget` is still in the live schema** (`StudySchemaV1` carries
  it forward), so removing it needs a new `VersionedSchema` plus a
  migration stage, not a deletion. `RealWeekDigest` (dormant since the
  swap) survives partly because the un-parking list names its target
  filter. **Un-parking is the edit list in `project.yml`'s comment** (the
  two edges, the router branch, Settings rows, the digest filter + pinning
  tests, a screen that can show and delete a web reflection, the `app-ci.yml`
  path globs — 0068), PLUS the v2 addition 0082 noted: the web seam must
  learn the study-only rule (`StudyStore.seamAdmits`), because the
  `isTracked` check it parked with no longer governs the app seams.
- **The research corpus.** Parked at the **sender**
  (`ResearchContribution.submitIfConsented` returns immediately under
  `#if !DEBUG`), with the opt-in UI `#if DEBUG` — and, since the 0080 swap,
  **parked at the trigger too, structurally**: the weekly close-out that
  called `contributeIfConsented` is deleted, so NO code path invokes the
  sender at all (TelemetryTests pins this). Un-parking now means a
  study-path trigger designed from scratch (which week does a
  study contribute? consent copy per 0052/0054), not just deleting the
  DEBUG gates. The payload note below still applies; the server is
  untouched. `corpusBaseURL` still defaults to the production corpus, so
  the debug toggle on a real device still writes a real row.

Also 0066: the JSON export is `#if DEBUG` (users get no bulk export) and
`JournalsListView` takes a `Target` — study-scoped since WP9, reachable from
the study card and the archive's context menu.

Build coverage caveat (0066): CI builds only the `ImpulseMirror` and
`ImpulseMirrorMac` schemes, both in Debug (`app-ci.yml`'s `test` and
`build-mac` jobs). No CI job compiles Release — every `#if DEBUG` gate above
is unverified by CI — and nothing compiles `ImpulseMirrorShare` at all.

CI runner caveat (0070): every macOS job except two runs on a SELF-HOSTED
runner — the dev Mac — with warm everything. A green run there does NOT
prove a clean-machine build; `clean-build.yml` (weekly, `macos-latest`) is
the clean-machine truth, and `review-canary.yml` (the study-desk canary
since WP10 — spend-free refusal probes of `/v1/study/provision` and
`/v1/study/generate`, the second distinguishing 403 `unknown_credit` from
the forgotten-`STUDY_INFERENCE_KEY` 503) is the other deliberate hosted
holdout: it must fire when the dev Mac may be asleep. If the runner is
offline, macOS jobs queue rather than run — `gh api
repos/{owner}/{repo}/actions/runners` shows its status.

### The corpus payload, if you un-park it (0052, slimmed by 0054)

The research payload is wire `schema: 4` (client `ResearchPayload.schema`,
server `z.literal(4)`). Cells are `app × category × hour × reaches`; dating
and news bucket to category on-device (0061), though
`RESEARCH_METHODOLOGY.md` still contradicts itself about a server-side
exclusion — resolve with Chris before any revival. The three consent copies
(`privacy.md`, `ResearchDisclosureView`, `RESEARCH_METHODOLOGY.md`) must go
back into lockstep before it ships again; `ResearchDisclosureView`'s body
still describes the tally in the present tense (tolerable while DEBUG-only,
first thing to fix on revival). And per the parked note above: there is no
trigger any more — reviving the corpus is a design task, not a gate flip.

## Migration: two lineages, one live

**The live store is `Study.store`** — a FRESH lineage (0080 finding 1), not
version 5 of the old one. `Model/StudySchemaHistory.swift` holds
`StudySchemaV1` (current: `Target`, `Reach`, `WebTarget`, `TrackingPeriod`,
`Study`, `EntrySurvey`, `ClosingSurvey`) and `StudyMigrationPlan` (one
version, no stages — yet). **Discipline restarted: every future model change
needs a new `VersionedSchema` there plus a stage in the plan** — an
undeclared change crashes existing stores instead of migrating them.

**The v1 lineage is frozen and dead.** `Model/LegacySchemaHistory.swift`
keeps SchemaV1–V4 compiling for `MigrationTests`' history checks only;
nothing opens `default.store`, and `LegacyCleanup.purgeLegacyLineage`
deletes it (plus sidecars and `*.broken` quarantine sets) on the first v2
launch — its *existence* is the "this device ran v1" marker, deliberately
not a UserDefaults latch. Do not try to freeze the legacy history with
nested model copies: 19 test files build containers whose relationship
inference pulls the live entities in (Wave 1 retro; documented in
`LegacySchemaHistory.swift`).

Report artifacts follow the no-remnants policy, not migrate-in-place:
`ReviewStore.load` still purges pre-0054 card-era files structurally (an
`opens` key, a `walkedAway` kind — never by scanning user text) and SKIPS
unreadable files (old *eras* are purged; unreadable *files* are left alone).
The study era's artifacts live in `StudyReportStore` /
`StudyProposalsStore` (JSON per study; proposals deliberately outlive their
report for debuggability).

### Sync-readiness rules (0065, carried into the fresh lineage) — read before changing a model

The store is **CloudKit-legal but not synced** (no container, no
entitlement, no `cloudKitDatabase:` argument). The reset bought freedom
from the past, not the future — the rules carry over unchanged, and
`MigrationTests` asserts the structural ones on every run:

- **No `@Attribute(.unique)`, ever.** Dedupe by natural key in app code
  (`Target` → `bundleIdentifier`/`urlScheme`; `WebTarget` →
  `host`+`matchScope`+`path`). `Reach` never dedupes; **single-active
  `Study` is code-enforced in `StudyStore.start`**, never a constraint.
- **Every attribute optional or defaulted, every relationship optional with
  an inverse, no `.deny` delete rules.** Schema defaults are not a licence
  to skip setting the value in `init`.
- **UUIDs are forever.** Shortcuts automations pin `Target.id`
  (`TargetAppEntity`); never recycle one, never delete a row an automation
  might hold without leaving something that resolves it.
- **No new per-device latches.** The known deliberate device-local state:
  cooldown stamps (`RetriggerGuard`, `StampWindow` — a phone reach must not
  silence the Mac), the ProBeta latch, and the onboarding-completed flag
  (0082: automations do not sync, so a second device genuinely needs its
  own walk — signal 3's store check expires at sync, see
  `OnboardingGate`'s header). Study state syncs by construction (rows, not
  latches); the in-progress closing draft is a device-local file by design
  (write-once-whole `ClosingSurvey`).
- **Prose stays cloud-encrypted**: `Reach.reflection`, every `EntrySurvey`
  answer, every `ClosingSurvey` free-text field. Encryption status is part
  of the deployed CloudKit schema and can never be flipped afterwards.
  Desk-minted credentials (`StudyCreditVault`) live in the Keychain, never
  the store — they have no business syncing.
- **The container ID, when finally created, is `iCloud.com.impulsemirror`**
  (0065, renamed by 0074). Do not create it or add the entitlement before
  the sync milestone: an unused entitlement is App Review bait, and a
  CloudKit production schema is append-only forever.
- **Post-sync, the migration ceiling drops** to lightweight stages only. A
  re-think as aggressive as the 0080 reset is a pre-sync luxury — and it
  has now been spent.

Full rationale: `docs/explorations/0065_[_]_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md`;
the reset and swap: 0080; the study-only decision and seam rule: 0082;
sequencing and the wave retros: 0083.
