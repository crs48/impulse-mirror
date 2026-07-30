# Proving The Weekly Review Arrives

## Problem Statement

The weekly review is now a five-stage chain that runs unattended, once a week,
mostly while the phone is in a pocket:

1. **Wake** — `BGTaskScheduler` fires after Sunday 18:00 local, or the next
   foreground does.
2. **Provision** — trade the pilot id for an OpenRouter key at the desk.
3. **Build** — fetch the closed week's reaches, build the digest.
4. **Write** — the model writes the review; the deck fills its slots.
5. **Land** — the review is saved to disk and the user is told it exists.

Every stage can fail silently, and stage 4 is *designed* to fail silently: the
template floor produces a complete, polished review whenever the model path
breaks, so a total collapse of stages 1–4 looks, to the user and to us, exactly
like success. Stage 5's "tell the user" half does not exist at all — 0054
removed the notification layer.

Two questions follow, and this document answers both:

- **How do we validate the whole loop end to end** — key minted, review
  generated, notification delivered — without waiting for Sunday and without
  reading tea leaves?
- **How do we know the reviews will keep being created, every week, on
  installs that are not ours?**

The second question is the harder one, and the honest answer today is: we
cannot know. Nothing on the device and nothing on the server records that a
week was written. The desk sees each install exactly once, ever.

## Executive Summary

The pipeline has **three correctness holes** that no current test or signal
would detect, and one of them silently kills the model path on every install at
around day 90. Validating the current code would therefore validate something
that is already broken; the fixes come first.

Findings, in order of severity:

1. **The revoked-key cliff.** Nothing in the shipping path ever clears a dead
   desk key. `PILOT_EXPIRY_DAYS` defaults to 90
   ([`env.ts:61`](../../server/src/env.ts)), the daily prune deletes the
   OpenRouter key at that point, and the app keeps the corpse in its Keychain
   forever — `hasProvisionedKey` stays `true`, `ensureProvisioned` no-ops, and
   every subsequent week falls to the template floor. Permanently. Silently.
2. **Three of the seven review failure codes are declared but never
   recorded.** `reviewBelowFloor`, `reviewRetryScheduled`, and — worst —
   `reviewWriterThrew` have zero `record(...)` call sites in shipping code.
   `WeeklyReviewStatus`'s "the last attempt failed" branch
   ([`WeeklyReviewStatus.swift:45`](../../AttentionMirror/Help/WeeklyReviewStatus.swift:45))
   is therefore unreachable: a model failure is indistinguishable from
   "haven't tried yet".
3. **No per-week signal exists anywhere.** The desk's `entitlements` ledger
   looks like a weekly heartbeat but is not — the app only asks for a key when
   it has none, so the desk sees one row per install and never hears from it
   again. Analytics has `review.opened` but no `review.generated`
   ([`UsageAnalytics.swift:14`](../../AttentionMirror/Core/UsageAnalytics.swift:14)),
   so a review that is generated and never opened is invisible.

The recommendation is a four-layer validation pyramid, built in this order, on
top of two product fixes and one new on-device receipt:

| Layer | What it proves | Cost | Runs |
| --- | --- | --- | --- |
| **L0 fixes** | The loop is actually correct across a 90-day install | ~a day | once |
| **L1 unit + contract tests** | Every seam behaves at its edges, offline | ~a day | every PR |
| **L2 local full-stack harness** | Desk ↔ app wire contract, real Postgres, real Simulator | ~a day | on demand + PR |
| **L3 live weekly canary** | The *production* desk mints, the *real* model writes, this week | ~half a day | every Sunday, in CI |
| **L4 device receipts + soak** | The iOS scheduler actually wakes us, on real phones | ongoing | continuous |

And the notification the request asks for: a **local** notification, posted from
the completed generation, under **provisional authorization** so there is no
permission prompt. Not a remote push — a remote push would need a device token
(an identifier), a server that knows your timezone, and it would buy nothing,
because the content is on-device already.

One reframing worth stating up front, because it changes what is worth
validating: **the background wake is a latency optimization, not the
guarantee.** `owedCloses` backfills up to four missed weeks on the next
foreground ([`WeeklyReviewCoordinator.swift:55`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:55)),
so an install whose BG task never fires still gets every review — just later,
and only when the app is opened. The thing that must never break is the
backfill; the thing worth measuring is how often the pre-warm beats it.

## Current State In The Repository

### The chain, stage by stage

```mermaid
flowchart TD
    subgraph wake["1 · Wake"]
        BG["BackgroundReviewTask.handle<br/>processing + refresh"]
        FG["TargetsListView .task / scenePhase"]
    end
    subgraph prov["2 · Provision"]
        ENS["ReviewWriterResolver.ensureProvisioned"]
        DESK["POST /v1/pilot-key"]
        KC["Keychain: openrouter.provisioned"]
    end
    subgraph build["3 · Build"]
        OWED["owedCloses — up to 4 weeks, oldest first"]
        DIG["RealWeekDigest.build"]
    end
    subgraph write["4 · Write"]
        RES["ReviewWriterResolver.current"]
        OR["OpenRouterWriter.provisioned"]
        TPL["TemplateWriter — the floor"]
    end
    subgraph land["5 · Land"]
        DECK["CardDeck.build"]
        SAVE["ReviewStore.save"]
        LATCH["latch consideredWeeks"]
        DOT["home row unviewed dot"]
        PUSH["notification — DOES NOT EXIST"]
    end

    BG --> ENS
    FG --> ENS
    ENS -->|no key| DESK --> KC
    ENS -->|key cached| OWED
    KC --> OWED
    OWED --> DIG --> RES
    RES -->|key| OR
    RES -->|no key| TPL
    OR -->|throws past deadline| TPL
    OR --> DECK
    TPL --> DECK
    DECK --> SAVE --> LATCH --> DOT
    LATCH -.-> PUSH

    style PUSH stroke-dasharray: 5 5
```

Every arrow above is real code today except the dashed one.

The entry points:

- [`AttentionMirrorApp.swift:17`](../../AttentionMirror/App/AttentionMirrorApp.swift:17)
  — `BackgroundReviewTask.register()` in `init()`, before launch completes.
- [`TargetsListView.swift:120`](../../AttentionMirror/Targets/TargetsListView.swift:120)
  and [`:136`](../../AttentionMirror/Targets/TargetsListView.swift:136) — the
  foreground wake, on `scenePhase == .active` and on `.task`. Both call
  `ensureProvisioned` → `generateIfDue` → `arm`.
- [`BackgroundReviewTask.swift:71`](../../AttentionMirror/Review/BackgroundReviewTask.swift:71)
  — `run()`, the handler body factored out of the `BGTask` plumbing precisely so
  it can be driven from a test or a launch argument.

The desk half:

- [`server/src/index.ts:141`](../../server/src/index.ts:141) — `POST
  /v1/pilot-key`: 404 when `PILOT_MODE` is off, 403 on a wrong token, 429 from
  the per-IP limiter *and* from the daily cap *and* from the one-per-week rule,
  503 on an upstream OpenRouter failure, 200 `{key, model}` otherwise.
- [`server/src/desk.ts:88`](../../server/src/desk.ts:88) — `issuePilotKey`, and
  the seven-day rule at [`:101`](../../server/src/desk.ts:101).
- [`server/src/openrouter.ts:69`](../../server/src/openrouter.ts:69) —
  `limit_reset: "weekly"`. This is the design intent that makes a single minted
  key last: OpenRouter resets its own budget every week, so the app is *supposed*
  to keep one key forever.

### What is tested today

`AttentionMirrorTests` has 3,165 lines across 14 files. Mapped onto the chain:

| Stage | Coverage | Where |
| --- | --- | --- |
| 1 · Wake | **none** | `BackgroundReviewTask` has zero test references |
| 2 · Provision | **none** except `pilotId()` stability | `TelemetryTests.swift:175` |
| 3 · Build | good | `RealWeekDigestTests`, `WeeklyReviewFailureTests:250` |
| 4 · Write | good, offline only | `ReviewTests`, `WrappedReviewTests:208-250` |
| 5 · Land | good | `WeeklyReviewFailureTests`, `ReviewStorePurgeTests` |
| Clock | very good | four `nextClose` tests incl. DST, `WrappedReviewTests:148-190` |
| Concurrency | good | `testConcurrentCallersGenerateTheWeekExactlyOnce` |

The retry/fallback *policy* is well covered — transport failure before the
deadline retries, past it the floor writes, below-floor latches, a failed save
does not latch. What is not covered is everything with a network or a scheduler
in it: `ProvisionedKey.obtainPilot`, `ReviewWriterResolver.ensureProvisioned`,
`BackgroundReviewTask.run`. `obtainPilot` already takes an injectable
`session: URLSession` ([`ProvisionedKey.swift:136`](../../AttentionMirror/Review/ProvisionedKey.swift:136)),
so the seam is there and unused; `ensureProvisioned` does not, so it cannot be
stubbed at all today.

CI ([`app-ci.yml`](../../.github/workflows/app-ci.yml),
[`server-ci.yml`](../../.github/workflows/server-ci.yml)) runs iOS tests on a
simulator, builds the Mac app, and typechecks + tests the desk. Neither
workflow touches the other side's contract, and nothing runs on a schedule.

### The precedent this repo already set

[`server/scripts/verify-corpus.sh`](../../server/scripts/verify-corpus.sh) and
[`verify-migrate.sh`](../../server/scripts/verify-migrate.sh) are the model to
copy. They spin a throwaway Postgres on a fixed port, apply every migration,
and assert database-level guarantees that no mock can attest to — "SQL semantics
are not something a mock can attest to". The same argument applies here: *HTTP
status semantics between the app and the desk are not something two independent
test suites can attest to.* Each side tests its own beliefs about the other.

### The three holes

**Hole 1 — the revoked-key cliff.** Trace it:

```mermaid
sequenceDiagram
    participant App
    participant Desk
    participant OR as OpenRouter
    Note over App,OR: day 0
    App->>Desk: POST /v1/pilot-key
    Desk->>OR: createKey limit 0.05 weekly
    OR-->>Desk: sk-or-v1-… + hash
    Desk-->>App: 200 {key, model}
    App->>App: Keychain.set openrouter.provisioned
    Note over App,OR: days 1..89 — weekly reviews, model writer, all good
    Note over Desk: day 90 — cron pruneLapsed
    Desk->>OR: DELETE /keys/{hash}
    Note over App: the app is never told
    Note over App,OR: day 97 and every week after
    App->>App: hasProvisionedKey == true → ensureProvisioned no-ops
    App->>OR: chat/completions with the dead key
    OR-->>App: 401
    App->>App: .retry → past deadline → TemplateWriter
    Note over App: writer == "template", forever, silently
```

`ProvisionedKey.refresh(jws:)` exists for exactly this
([`:66`](../../AttentionMirror/Review/ProvisionedKey.swift:66)) and **has zero
callers** — and in pilot mode there is no JWS to give it anyway. There is no
`invalidate()`, and nothing anywhere reacts to a 401 from OpenRouter by
discarding the cached key.

This is the single most important finding in this document, because it means
the current pipeline has a built-in expiry date that our own end-to-end tests
(all run within days of provisioning) are structurally incapable of noticing.

**Hole 2 — the 429-with-no-cache trap.** `obtainPilot` treats a 429 as success
*only if* a key is already cached
([`:149`](../../AttentionMirror/Review/ProvisionedKey.swift:149)). If the
cache is empty — the user tapped "Forget the cached key" in the Pilot Desk, or
a Keychain read failed on a locked device during a background wake — the same
429 falls through to `guard status == 200` and throws
`.upstream(status: 429)`. The install is on the template floor for up to seven
days with no way to ask again. Note that the Keychain read *can* fail while
locked: that is exactly the failure `pilotId()` documents at length
([`:98`](../../AttentionMirror/Review/ProvisionedKey.swift:98)) and mitigates
with a UserDefaults mirror — but the mitigation was applied to the pilot id
only, not to the key itself.

**Hole 3 — the silent ledger.** Three declared failure codes are never
recorded:

```
reviewNoClose          0 call sites
reviewBelowFloor       0 call sites
reviewRetryScheduled   0 call sites
reviewFetchThrew       1
reviewDigestEmpty      2
reviewSaveThrew        2
```

`reviewWriterThrew` likewise: zero. The `catch` in
`WeeklyReviewCoordinator.generate`
([`:99`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:99))
returns `.retry` without recording anything, which is why the "last attempt
failed" sentence in `WeeklyReviewStatus` can never be produced. A user whose
model call fails every Sunday sees "hasn't been written yet — it will be the
next time you open the app" indefinitely, and Diagnostics shows an empty
failure list.

### The lifecycle of one week

```mermaid
stateDiagram-v2
    [*] --> Open: Sunday 18:00 local
    Open --> InFlight: a wake source claims it
    InFlight --> Produced: writer returned a review AND save succeeded
    InFlight --> Silent: below the evidence floor / no reaches
    InFlight --> Open: transport failure before deadline+15h
    InFlight --> Open: save threw
    InFlight --> Produced: past deadline, template floor
    Produced --> Viewed: user opens the deck
    Silent --> [*]: latched, correct, nothing to say
    Produced --> [*]: latched
    Open --> Expired: 4 weeks pass with no wake
    Expired --> [*]: falls out of owedCloses, lost forever
```

`Expired` is reachable and untested: an install left closed for five weeks
permanently loses the oldest week. That is a deliberate bound
([`:63`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:63) — "coming
back after a year should not mint fifty two reviews") and worth an explicit
validation case rather than an assumption.

## External Research

**BGTaskScheduler is best-effort, and always has been.** Apple's own
documentation for `BGProcessingTask` says the schedule is an implementation
detail; processing tasks run only when the device is idle and the system
terminates them when the user picks the phone up. Field reports converge on
"one or two triggers in 24 hours, sometimes never" — and the iOS 26 betas added
their own noise (`BGTaskScheduler.supportedResources` misreporting, tasks that
submit successfully and whose handler is never invoked). The practical guidance
is unchanged: real devices only, and never make correctness depend on it.

**The debugger can force a launch, on device.** The private-but-universally-used
technique is, while paused in LLDB:

```
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.attentionmirror.review.weekly.processing"]
```

with `_simulateExpirationForTaskWithIdentifier:` as the companion for testing
the expiration handler. This does not work on the Simulator, where `submit()`
throws `BGTaskScheduler.Error.Code.unavailable` — the same error Background App
Refresh being switched off produces, which is why 0050 could treat the
Simulator as a faithful model of that particular user setting.

**iOS 26's `BGContinuedProcessingTask` does not apply.** It is
foreground-initiated, user-visible, and shows progress in the Dynamic Island —
designed for "the user just asked for an export, keep going while they leave".
An unattended Sunday-evening job is not that. Worth stating so nobody spends a
week discovering it.

**Provisional authorization solves the permission problem.** Since iOS 12,
`UNAuthorizationOptions.provisional` delivers notifications quietly to
Notification Center with **no permission prompt at all**; the user sees the
first one and chooses "Keep" or "Turn Off" inline. This directly addresses
0054's stated blocker — that the notification layer shipped without a permission
ask ever having been designed — and its stated condition: "if notifications ever
return, they return deliberately, with the permission ask designed in".

**Dead man's switches are the standard shape for "did the scheduled thing
run".** healthchecks.io and its clones invert the alerting: the job pings on
success, and the *absence* of a ping past a grace window is the alert. This is
exactly what our situation needs, and it generalizes — a weekly CI canary that
silently stops running is itself a failure the pattern catches. (Relevant
gotcha: GitHub disables `schedule`-triggered workflows in repositories with 60
days of no activity. A canary that quietly stops is worse than no canary.)

## Key Findings

1. **The pipeline expires at ~90 days and nothing notices.** Hole 1 above. Any
   end-to-end validation performed within a week of provisioning will pass while
   the property "reviews get created each week" is false in the long run.
2. **Success and failure are byte-identical to the user.** The deck always
   renders; `StoredReview.writer` is the only witness, and it is visible only in
   a DEBUG footer and the Pilot Desk screen. 0053 already named this ("the thing
   being tested is invisible on success") and built `PilotDeskView` for it; that
   insight now needs to hold in production, not just on a developer's device.
3. **There is no per-week signal, anywhere.** Not on the device (no run log),
   not in analytics (no `review.generated`), not on the desk (one ledger row per
   install, ever). "Will the weekly reviews get created each week" is currently
   unanswerable even for our own installs, and the daily desk summary
   ([`index.ts:278`](../../server/src/index.ts:278)) reports issuance, not
   outcomes.
4. **The backfill, not the background task, is the guarantee.** `owedCloses`
   covers four missed weeks; the BG task only makes the review *earlier*. This
   inverts the usual validation priority: the hard-to-test scheduler is the
   low-stakes part, and the easy-to-test backfill is the part that must never
   regress.
5. **Both sides of the desk contract are tested; the contract is not.** The
   server tests assert its own status codes; the app asserts nothing. The
   404/429/403/503 semantics live in two comment blocks that agree today and
   have no mechanism to keep agreeing.
6. **The failure ledger has holes exactly where the model path fails.** Hole 3.
   The user-facing "where's my review" answer is therefore wrong in the one case
   it exists to explain.
7. **The notification the request asks for should be local, not remote.** The
   review content is generated on-device; a remote push would add device tokens
   (a per-install identifier reaching our server), require the desk to know each
   user's timezone and close hour, and deliver nothing the local path cannot.
   Silent push as a *wake* tier (0050's Tier 2) remains a separate, still-open
   question — one the soak in L4 is designed to answer with data.
8. **A live canary is cheap.** One pilot key and one model call per week is
   pennies, bounded by the same `WEEKLY_LIMIT_USD` cap as a real install, and it
   exercises the production desk, the real model id, the shipped prompt, and the
   Swift decode path — the four things that break without any code change on our
   side.

## Options And Tradeoffs

### A. How deep does validation go?

| Option | Catches | Misses | Cost |
| --- | --- | --- | --- |
| **A1 · Unit tests only** (status quo +) | policy edges, clock maths | every wire contract, the real model, the scheduler | low |
| **A2 · + local full-stack harness** | desk↔app status semantics, migrations, Keychain caching, the Simulator run | the real model, production config, the scheduler | medium |
| **A3 · + live weekly canary** | production desk config, model retirement, balance exhaustion, prompt drift, the 90-day cliff | the scheduler, the real population | medium, pennies/week |
| **A4 · + device receipts and soak** | whether iOS wakes us; what real installs actually experience | nothing material | ongoing attention |

These are cumulative, not exclusive. A1 alone is where we are, and it is why
the three holes exist: all three live in the gaps *between* well-tested units.

### B. How the review announces itself

| Option | Permission cost | Reliability | Privacy cost | Verdict |
| --- | --- | --- | --- | --- |
| **B1 · Nothing** (status quo, 0054) | zero | user finds it on next open | zero | the floor; keep as fallback |
| **B2 · Local notification, provisional auth** | **no prompt** | fires whenever generation completes, incl. from the BG task | zero — nothing leaves the device | **recommended** |
| **B3 · Local notification, full auth ask** | a prompt, at a bad moment | banner + lock screen | zero | later, as a *promotion* from B2 |
| **B4 · Remote push from the desk** | a prompt | needs a device token per install, and the desk to know your timezone | a new per-install identifier at our server | rejected |

B2's real tradeoff is that provisional notifications arrive **quietly** — no
banner, no sound, Notification Center only. Some users will not notice. The
mitigation is a promotion path: after the user opens a review *from* a
notification, ask once for full authorization. That is a deliberate ask, at the
moment the feature has already proven its worth, which is what 0054 asked for.

### C. What guarantees "every week"?

| Option | Guarantee | Notes |
| --- | --- | --- |
| **C1 · Foreground only** | any week you open the app within 4 weeks | already true; the actual floor |
| **C2 · + BGProcessing/BGAppRefresh** (current) | best-effort earlier delivery | unmeasured; L4 measures it |
| **C3 · + silent push fan-out** (0050 Tier 2) | wakes a force-quit-free device more reliably | device tokens; revisit only if C2 measures badly |
| **C4 · + a longer backfill window** | more missed weeks recoverable | cheap; but 0054's "no fifty-two reviews" bound is deliberate |

Recommendation: keep C2, **measure it** (L4), and treat C3 as a decision that
waits for the measurement. C1 is the guarantee and its tests must be the ones we
guard most jealously.

## Recommendation

Build in this order. Each step makes the next one assertable.

```mermaid
flowchart LR
    L0["L0 · fix the holes<br/>invalidate key on 401<br/>429 without cache<br/>record the missing codes"]
    L1["L1 · unit + contract tests<br/>URLProtocol desk stubs<br/>BackgroundReviewTask.run<br/>90-day fast-forward"]
    L2["L2 · verify-weekly-review.sh<br/>real Postgres + real desk<br/>fake OpenRouter + Simulator"]
    L3["L3 · weekly live canary<br/>production desk, real model<br/>dead man's switch"]
    L4["L4 · receipts + soak<br/>ReviewRunLog, review.generated<br/>2 real Sundays on device"]
    NOTIF["Notification<br/>provisional auth<br/>fires only on .produced"]

    L0 --> L1 --> L2 --> L3
    L0 --> L4
    L4 --> NOTIF
```

**L0 — fix first.** Three small changes, each with a test:

- On an OpenRouter 401/403 during a review write, call a new
  `ProvisionedKey.invalidate()` so the next wake re-provisions. This is the
  90-day cliff, and it is a dozen lines.
- On a desk 429 with no cached key, throw `.missingKey` rather than
  `.upstream(429)` — same outcome for the user (template floor) but honestly
  named, and it stops the Diagnostics screen from calling the weekly rule a
  transport error. Mirror the provisioned key the way `pilotId()` mirrors the
  id, so a locked-device Keychain miss stops looking like "no key" — with the
  caveat that the key *is* a credential, unlike the id, so the mirror belongs in
  memory for the process lifetime, not in UserDefaults.
- Record `reviewWriterThrew` on the `.retry` path (with `ReviewError.code` as
  the detail, which already exists and is content-free), `reviewBelowFloor` on
  `.silent`, and delete `reviewNoClose`/`reviewRetryScheduled` if they stay
  unused. A declared-but-never-recorded code is a lie in a diff.

**L1 — the seams that have no tests.** `obtainPilot` already accepts a session;
give `ensureProvisioned` one too. Then a `URLProtocol` stub can assert the whole
desk contract from the app's side: 200 caches key and model; 404 → `.missingKey`;
429 with cache → cached grant; 429 without cache → `.missingKey`; 403 →
`.upstream`; malformed body → decode error and *no* Keychain write. Plus
`BackgroundReviewTask.run()` with an injected clock and a fake writer, and a
fast-forward test that provisions, revokes, and proves the next run
re-provisions rather than falling to the floor.

**L2 — `scripts/verify-weekly-review.sh`.** Modelled on `verify-corpus.sh`:
throwaway Postgres, `pnpm migrate`, boot the real desk with `PILOT_MODE=true`
against a **fake OpenRouter** (a tiny local HTTP server that mints
`sk-test-…` keys and serves one canned completion), then drive the Simulator
with `-previewProvisionedReview` pointed at `http://localhost:PORT`, and finally
`xcrun simctl get_app_container` + `jq` the stored review JSON to assert
`writer != "template"`. This needs one production change: the desk base URL must
be overridable in DEBUG (a `-deskBaseURL` launch argument), which today is
hardcoded ([`ProvisionedKey.swift:22`](../../AttentionMirror/Review/ProvisionedKey.swift:22)).

**L3 — the live canary.** A scheduled GitHub Actions job every Sunday that runs
one XCTest against the *production* desk and the *real* model, using the shipping
Swift code: obtain a pilot key for a reserved canary id, write
`DigestFixtures.load("freeform-week")` with `OpenRouterWriter.provisioned`, lint
the result, assert every deck slot differs from `TemplateWriter.deckCopy`. On
success it pings a dead man's switch; the absence of a ping past a grace window
alerts through the desk's existing `ALERT_WEBHOOK`. This is the layer that
answers "will next Sunday work", because it fails when the model id is retired,
the balance runs out, the management key rotates, or the desk's `PILOT_MODE` gets
switched off and forgotten.

**L4 — receipts.** A bounded on-device `ReviewRunLog` — one row per wake
attempt: when, which source, which writer, what outcome — is what turns every
future question into a lookup instead of an investigation. Surface it in
Diagnostics under the existing "Last weekly review" section, and add
parameter-free analytics cases (`review.generated.model`,
`review.generated.template`, `review.skipped.thin`) so the population-level
question has an answer at all. The closed-enum discipline in `AnalyticsEvent`
is preserved: separate cases, no dimensions.

**The notification.** Post it from exactly one place — the `.produced` branch of
`generateWeek`, after `store.save` returns and the latch is set, so "fully
processed" is literally true. Suppress it when the app is already active.
Request `.provisional` authorization lazily, the first time we have something to
announce, never at launch.

## Example Code

### Closing the 90-day cliff

```swift
// ProvisionedKey.swift
/// Discard a key the provider has stopped honouring, so the next wake
/// re-provisions. Deliberately keeps the pilot id: the desk's one-per-week rule
/// is counted against the id, and minting a new one would evade it.
static func invalidate() {
    KeychainItem.delete(keychainKey)
    UserDefaults.standard.removeObject(forKey: modelDefaultsKey)
    Log.review.notice("desk key invalidated — re-provisioning on the next wake")
}
```

```swift
// WeeklyReviewCoordinator.generate — the catch that currently swallows everything
} catch {
    FailureLog.shared.record(.reviewWriterThrew,
                             detail: (error as? ReviewError)?.telemetryCode ?? "unknown")
    // 0056 — the provider says this key is dead. Nothing else clears it, so
    // without this the install spends the rest of its life on the template
    // floor while `hasProvisionedKey` cheerfully reports true.
    if case ReviewError.upstream(let status, _) = error, status == 401 || status == 403 {
        ProvisionedKey.invalidate()
    }
    guard now >= close.addingTimeInterval(TimeInterval(deadlineHours * 3600))
    else { return .retry }
    ...
}
```

### The desk contract, asserted from the app's side

```swift
final class DeskContractTests: XCTestCase {
    /// 429 with nothing cached is NOT a transport failure — it is the weekly
    /// rule, and the honest answer is "no key this week", not "the desk broke".
    func testWeeklyRuleWithoutACachedKeyReadsAsMissingKey() async {
        ProvisionedKey.clear()
        let session = StubSession.responding(status: 429,
                                             body: #"{"error":"already_issued_this_week"}"#)
        do {
            _ = try await ProvisionedKey.obtainPilot(session: session)
            XCTFail("expected a throw")
        } catch ReviewError.missingKey {
            // the assertion
        } catch {
            XCTFail("got \(error) — the weekly rule was mistaken for a transport failure")
        }
    }

    /// A 200 whose body we cannot decode must leave the Keychain untouched:
    /// a half-applied grant is worse than no grant.
    func testAMalformedGrantDoesNotPoisonTheKeychain() async {
        ProvisionedKey.clear()
        let session = StubSession.responding(status: 200, body: #"{"kee":"oops"}"#)
        _ = try? await ProvisionedKey.obtainPilot(session: session)
        XCTAssertNil(ProvisionedKey.current())
    }
}
```

### The receipt

```swift
/// One row per wake attempt (0056). The answer to "did anything happen last
/// Sunday", kept on device, bounded, and free of content by construction —
/// every field is an enum or a date.
struct ReviewRun: Codable, Equatable {
    enum Source: String, Codable { case background, foreground, debug }
    enum Outcome: String, Codable {
        case produced, silent, retry, alreadyDone, noKeyProvisioned
    }
    var at: Date
    var weekEnding: String
    var source: Source
    var outcome: Outcome
    var writer: String?        // a model id or "template" — never content
}
```

### The announcement

```swift
/// The ready notification (0056, reinstating what 0054 removed — deliberately,
/// with the permission ask designed in, which is the condition 0054 set).
///
/// Provisional authorization means **no prompt**: the first notification arrives
/// quietly in Notification Center with Keep/Turn Off attached to it. The user
/// decides after seeing one, not before.
enum ReviewAnnounce {
    static func announce(_ stored: StoredReview) async {
        #if os(iOS)
        // Already looking at the app? The home row's dot is right there.
        guard await UIApplication.shared.applicationState != .active else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .provisional])
        }
        let content = UNMutableNotificationContent()
        content.title = "Your week is ready"
        content.body = stored.review.headline
        content.userInfo = ["weekEnding": stored.weekEnding]   // routes the tap
        try? await center.add(UNNotificationRequest(
            identifier: "review.\(stored.weekEnding)",   // idempotent per week
            content: content, trigger: nil))             // nil = deliver now
        #endif
    }
}
```

Called from exactly one place, after the save and the latch:

```swift
latch(weekEnding, defaults)
await ReviewAnnounce.announce(stored)      // "fully processed" is literal here
await contributeIfConsented(...)
```

### The weekly canary

```yaml
name: Weekly Review Canary
on:
  schedule:
    - cron: "0 3 * * 1"        # Monday 03:00 UTC — after every timezone's close
  workflow_dispatch:            # and the 60-day-inactivity keepalive
jobs:
  canary:
    runs-on: macos-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v4
      - run: brew install xcodegen xcbeautify && ./scripts/gen.sh
      - name: Live end-to-end against the production desk
        env:
          AM_LIVE_DESK: "1"
          AM_CANARY_PILOT_ID: ${{ secrets.AM_CANARY_PILOT_ID }}
          AM_PILOT_TOKEN: ${{ secrets.AM_PILOT_TOKEN }}
        run: |
          set -o pipefail
          xcodebuild -project AttentionMirror.xcodeproj -scheme AttentionMirror \
            -destination "platform=iOS Simulator,name=iPhone 17" \
            -only-testing:AttentionMirrorTests/LiveDeskCanaryTests \
            CODE_SIGNING_ALLOWED=NO test | xcbeautify
      - name: Ping the dead man's switch
        run: curl -fsS --retry 3 "${{ secrets.AM_CANARY_PING_URL }}"
```

The test itself skips unless `AM_LIVE_DESK` is set, so PR CI never touches the
production desk:

```swift
func testTheProductionDeskStillMintsAKeyThatWritesAReview() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["AM_LIVE_DESK"] == "1")
    let grant = try await ProvisionedKey.obtainPilot(
        id: ProcessInfo.processInfo.environment["AM_CANARY_PILOT_ID"]!,
        token: ProcessInfo.processInfo.environment["AM_PILOT_TOKEN"] ?? "")
    let digest = try DigestFixtures.load("freeform-week")
    let writer = OpenRouterWriter.provisioned(
        key: grant.key, modelId: grant.model,
        systemPrompt: ReviewPrompt.text(version: ReviewPrompt.current))
    let review = try await writer.write(digest)
    XCTAssertTrue(ReviewLint.check(review, against: digest).passed)
    // The 0053 assertion: model copy, not the floor wearing a model's name.
    let floor = try await TemplateWriter().write(digest)
    XCTAssertNotEqual(review.headline, floor.headline)
}
```

`obtainPilot(id:)` is a small new overload — today the id comes only from
`pilotId()`, which mints a fresh uuid on every CI runner and would leave one
orphan ledger row per week.

### Forcing the background task on a real device

```
# Pause in the debugger after launch, then:
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.attentionmirror.review.weekly.processing"]
# and, to prove the expiration handler leaves the week unlatched:
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateExpirationForTaskWithIdentifier:@"com.attentionmirror.review.weekly.processing"]
```

Followed by, on the same device:

```bash
log stream --predicate 'subsystem == "com.attentionmirror.app" AND category == "review"' --level info
```

## Risks And Open Questions

- **Provisional notifications are quiet by design.** Some users will never
  notice one. Is the promotion prompt (after the first notification-opened
  review) worth building, or does the home row's dot already do the job well
  enough that the notification is only for people who *don't* open the app? The
  soak's data on "days between generation and first view" should decide this.
- **The canary spends a real key every week.** One `pilot:` row, one model call,
  bounded by `WEEKLY_LIMIT_USD`. It also consumes one of
  `PILOT_DAILY_CAP`'s 50. Acceptable, but the canary id should be recognizable in
  the ledger (`pilot:canary-…`) so it is never mistaken for a user.
- **Invalidating on 401 could, in principle, cause a mint storm.** It cannot in
  practice: the desk's one-per-week rule and `PILOT_DAILY_CAP` both sit
  downstream, and the app only re-provisions at a wake. Worth a test that a
  permanently-401ing key produces at most one desk request per wake, not a loop.
- **The 90-day expiry is the pilot's own shelf life.** Fixing the cliff makes
  installs survive it; it does not answer what happens when the pilot ends. That
  is 0043's purchase flow, still unbuilt.
- **A device soak is n=2 phones.** It can prove the BG task *can* fire and can
  measure our own experience; it cannot establish a population rate. Only the
  consented `review.generated` counts can do that, and only for the consenting
  subset.
- **GitHub disables scheduled workflows after 60 days of repo inactivity.** The
  canary needs `workflow_dispatch` and a note in the runbook, or the dead man's
  switch will one day be reporting on a job that no longer exists — which the
  dead man's switch does, in fact, catch. That is the point of it.
- **Should the desk get a weekly "still alive" ping from real installs?** It
  would turn the ledger into a genuine heartbeat and answer question two
  properly — but it would also make an install phone home weekly, which is a
  privacy posture change that 0052's separation was built to avoid. Deliberately
  left open; the on-device receipt plus consented counts is the version that
  costs nothing.

## Implementation Checklist

L0 — correctness first:

- [ ] Add `ProvisionedKey.invalidate()` and call it on OpenRouter 401/403 in the
      review write path
- [ ] Add a process-lifetime memo for the provisioned key (not a UserDefaults
      mirror — it is a credential), so a locked-device Keychain miss during a
      background wake does not read as "no key"
- [ ] `obtainPilot`: 429 with no cached key throws `.missingKey`, not
      `.upstream(429)`
- [ ] Record `reviewWriterThrew` (detail = `ReviewError.telemetryCode`, which is
      content-free by construction) on the `.retry` path and `reviewBelowFloor`
      on `.silent`
- [ ] Delete `reviewNoClose` and `reviewRetryScheduled`, or record them

L1 — the untested seams:

- [ ] Give `ReviewWriterResolver.ensureProvisioned` an injectable `URLSession`
- [ ] Add a `StubSession` / `URLProtocol` helper to the test target
- [ ] `DeskContractTests`: 200 / 403 / 404 / 429-with-cache / 429-without-cache /
      503 / malformed-body, each asserting the Keychain end state
- [ ] `BackgroundReviewTaskTests`: `run()` provisions then generates; a cached
      key skips the desk entirely; a revoked key re-provisions
- [ ] A fast-forward test: provision at T, revoke, run at T+90d, assert the run
      re-provisions rather than writing a template week
- [ ] A test that five weeks away loses only the fifth (the `Expired` state)

L2 — the local full stack:

- [ ] DEBUG-only `-deskBaseURL` launch argument overriding
      `ProvisionedKey.deskBaseURL`
- [ ] `server/test/fake-openrouter.ts`: mints `sk-test-…`, serves one canned
      completion, records what it was asked for
- [ ] `scripts/verify-weekly-review.sh`: Postgres → `pnpm migrate` → boot the
      desk → boot the fake provider → `simctl` launch with
      `-previewProvisionedReview -deskBaseURL http://localhost:PORT` → assert the
      stored JSON's `writer`
- [ ] Assert the desk's ledger has exactly one `pilot:` row and one `issued`
      audit event afterwards
- [ ] Wire it into `app-ci.yml` (or a `full-stack.yml` with its own path filter)

L3 — the live canary:

- [ ] `obtainPilot(id:token:session:)` overload so the canary id is stable
- [ ] `LiveDeskCanaryTests`, skipped unless `AM_LIVE_DESK == "1"`
- [ ] `.github/workflows/review-canary.yml` on a Monday 03:00 UTC schedule
- [ ] Repository secrets: canary pilot id, pilot token, ping URL
- [ ] Dead man's switch configured with a grace window of ~36h, alerting into
      the desk's existing `ALERT_WEBHOOK`
- [ ] Runbook note: `workflow_dispatch` monthly to defeat the 60-day disable

L4 — receipts and the soak:

- [ ] `ReviewRunLog` (bounded, JSON, alongside `ReviewStore`), written from
      `generateWeek` on every terminal outcome
- [ ] Diagnostics: render the last ~10 runs under "Last weekly review"
- [ ] `AnalyticsEvent`: `reviewGeneratedModel`, `reviewGeneratedTemplate`,
      `reviewSkippedThin` — parameter-free, one case each
- [ ] Soak protocol written down: two consecutive real Sundays, two devices, log
      whether the pre-warm or the foreground won and at what hour

Notification:

- [ ] `ReviewAnnounce` with lazy `.provisional` authorization
- [ ] Called only from the `.produced` branch, after save and latch
- [ ] Suppressed when the app is active
- [ ] Tap routing: `userInfo["weekEnding"]` → present that week, not `latest`
- [ ] Backfill posts one notification (the newest), not four
- [ ] Update `privacy.md` if anything about the notification is user-visible
      policy (it should not be — nothing leaves the device)

## Validation Checklist

Answerable offline, in unit tests:

- [ ] A revoked key produces exactly one re-provision attempt per wake, never a
      loop
- [ ] After `invalidate()`, the next `ensureProvisioned` calls the desk and the
      following generation uses the model writer
- [ ] 429-without-cache surfaces as `.missingKey`, and Diagnostics does not
      describe it as a failure
- [ ] `reviewWriterThrew` appears in the ledger after a model failure, and
      `WeeklyReviewStatus` produces its "last attempt failed" sentence — the
      branch that is unreachable today
- [ ] A malformed 200 leaves the Keychain empty
- [ ] `BackgroundReviewTask.run()` returns the newest stored review and re-arms
- [ ] Five weeks away: four weeks written, the fifth is gone, and nothing claims
      otherwise

Answerable locally, in the Simulator, with `verify-weekly-review.sh`:

- [ ] A clean install against a local desk mints exactly one key and writes one
      review whose `writer` is the fake provider's model id, not `"template"`
- [ ] Killing the fake provider mid-run leaves the week unlatched; restarting it
      and re-running writes the week
- [ ] With `PILOT_MODE=false` the run completes with `writer == "template"` and
      no crash, no hang, no retry storm
- [ ] The desk log for the whole run contains the pilot id and nothing else — no
      token, no key, no digest
- [ ] The stored JSON on disk contains no `opens` key and no `walkedAway` card
      (the 0054 purge still holds through this path)

Answerable weekly, in CI:

- [ ] The canary is green for four consecutive Sundays before it is trusted
- [ ] Deliberately break it once — revoke the canary's key in the OpenRouter
      dashboard — and confirm the failure is loud within the grace window
- [ ] Disable the workflow for one week and confirm the dead man's switch fires

Device-only:

- [ ] `_simulateLaunchForTaskWithIdentifier:` on a real device runs the handler,
      writes the week, and posts the notification while the app is backgrounded
- [ ] `_simulateExpirationForTaskWithIdentifier:` leaves the week unlatched and
      the next foreground writes it
- [ ] `getPendingTaskRequests()` shows exactly two after ten foregrounds
- [ ] The provisional notification arrives with no permission prompt ever having
      been shown, and appears in Notification Center only
- [ ] Tapping it presents that week instantly, with no network call on the tap
      path (breakpoint on `URLSession` task creation)
- [ ] Background App Refresh off: no notification, no crash, and the next
      foreground writes the week
- [ ] Airplane mode across a close: `.retry`, then a real generation once
      connectivity returns, and the template floor only past the deadline
- [ ] Two real Sundays on two devices: record which wake source won and at what
      hour — the measurement that decides whether 0050's Tier 2 is ever worth
      its privacy cost
- [ ] Ninety-one days after provisioning (or after a manual prune), a real
      device still writes a model review — the cliff, closed

## References

Repo:

- [`BackgroundReviewTask.swift`](../../AttentionMirror/Review/BackgroundReviewTask.swift) ·
  [`WeeklyReviewCoordinator.swift`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift) ·
  [`ReviewWriterResolver.swift`](../../AttentionMirror/Review/ReviewWriterResolver.swift) ·
  [`ProvisionedKey.swift`](../../AttentionMirror/Review/ProvisionedKey.swift)
- [`ReviewStore.swift`](../../AttentionMirror/Wrapped/ReviewStore.swift) ·
  [`WeeklyReviewStatus.swift`](../../AttentionMirror/Help/WeeklyReviewStatus.swift) ·
  [`FailureLog.swift`](../../AttentionMirror/Core/FailureLog.swift) ·
  [`UsageAnalytics.swift`](../../AttentionMirror/Core/UsageAnalytics.swift) ·
  [`DiagnosticsView.swift`](../../AttentionMirror/Help/DiagnosticsView.swift)
- [`PilotDeskView.swift`](../../AttentionMirror/Review/PilotDeskView.swift) ·
  [`AttentionMirrorApp.swift`](../../AttentionMirror/App/AttentionMirrorApp.swift) ·
  [`TargetsListView.swift`](../../AttentionMirror/Targets/TargetsListView.swift)
- [`server/src/index.ts`](../../server/src/index.ts) ·
  [`server/src/desk.ts`](../../server/src/desk.ts) ·
  [`server/src/openrouter.ts`](../../server/src/openrouter.ts) ·
  [`server/src/env.ts`](../../server/src/env.ts)
- [`server/scripts/verify-corpus.sh`](../../server/scripts/verify-corpus.sh) ·
  [`server/scripts/verify-migrate.sh`](../../server/scripts/verify-migrate.sh) —
  the harness pattern this document copies
- [`app-ci.yml`](../../.github/workflows/app-ci.yml) ·
  [`server-ci.yml`](../../.github/workflows/server-ci.yml)
- Prior explorations:
  [0038 AI weekly reviews](0038_[_]_AI_WEEKLY_REVIEWS.md) ·
  [0043 production AI access](0043_[_]_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md) ·
  [0044 entitlement server](0044_[_]_ENTITLEMENT_SERVER_ON_RAILWAY.md) ·
  [0050 background review and ready push](0050_[_]_BACKGROUND_WEEKLY_REVIEW_AND_READY_PUSH.md) ·
  [0051 bug tracking and failure logging](0051_[_]_BUG_TRACKING_CRASH_AND_FAILURE_LOGGING.md) ·
  [0053 pilot mode end to end](0053_[_]_PILOT_MODE_END_TO_END_WEEKLY_REVIEW.md) ·
  [0054 dead data purge](0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md) — where the
  notification layer was removed, and on what condition it may return

Apple:

- [BGTaskScheduler](https://developer.apple.com/documentation/backgroundtasks/bgtaskscheduler) ·
  [BGProcessingTask](https://developer.apple.com/documentation/backgroundtasks/bgprocessingtask) ·
  [BGTaskScheduler.Error.Code.unavailable](https://developer.apple.com/documentation/backgroundtasks/bgtaskscheduler/error/code/unavailable)
- [How accurate is BGTaskScheduler?](https://developer.apple.com/forums/thread/725675) ·
  [Can't simulate BGTaskScheduler in LLDB](https://developer.apple.com/forums/thread/722970) ·
  [Trouble getting a background refresh task working](https://developer.apple.com/forums/thread/764709)
- [Corona-Warn-App — background task scheduling notes](https://github.com/corona-warn-app/cwa-app-ios/wiki/Background-Task-Scheduling)
  — the `_simulateLaunchForTaskWithIdentifier:` recipe, documented in production use

Notifications:

- [Provisional authorization, explained](https://iosbrain.com/blog/2018/07/05/new-in-ios-12-implementing-provisional-authorization-for-quiet-notifications-in-swift/) ·
  [Provisional notifications reference](https://learn.microsoft.com/en-us/previous-versions/xamarin/ios/platform/introduction-to-ios12/notifications/provisional) ·
  [Quiet delivery and lock-screen hygiene](https://www.captechconsulting.com/blogs/clean-up-your-lock-screen-3-updates-to-user-notification-management-in-ios-12)

Background execution and monitoring:

- [iOS background execution limits, 2026](https://www.appsonair.com/blogs/background-execution-limits-in-ios-what-every-developer-must-know) ·
  [iOS background tasks, 2026](https://oneuptime.com/blog/post/2026-02-02-ios-background-tasks/view) ·
  [WWDC25 — BGContinuedProcessingTask](https://dev.to/arshtechpro/wwdc-2025-ios-26-background-apis-explained-bgcontinuedprocessingtask-changes-everything-9b5)
- [Healthchecks.io — monitoring cron jobs](https://healthchecks.io/docs/monitoring_cron_jobs/) ·
  [Dead man's switch, explained for developers](https://crontap.com/blog/dead-man-switch-explained-for-developers)
- [XCUITest launch arguments](https://medium.com/quality-engineering-university/xcuitests-pass-launch-arguments-to-the-target-application-3e6fa80d463b)
