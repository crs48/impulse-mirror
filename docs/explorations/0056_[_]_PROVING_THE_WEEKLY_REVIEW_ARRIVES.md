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

Three questions follow, and this document answers all three:

- **How do we validate the whole loop end to end** — key minted, review
  generated, notification delivered — without waiting for Sunday and without
  reading tea leaves?
- **How do we know the reviews will keep being created, every week, on
  installs that are not ours?** The honest answer today is that we cannot.
  Nothing on the device and nothing on the server records that a week was
  written, and the desk sees each install exactly once, ever.
- **When a week fails, how do we find out?** Today: we don't. The floor
  swallows it, and Sentry never hears a word.

Two policy decisions came out of writing this and are folded in throughout:

- **The desk key lives one week, then dies.** Not "forever with a weekly budget
  reset", which is what ships today.
- **There is no template floor.** If the model cannot write the week, the week
  fails, loudly, into Sentry with a reason attached.

And one architectural question, which the request raises and this document
answers with evidence rather than preference: **should any of this move to a
server?** The short answer is that generation stays on the device, because the
payload would be the user's own words; a server-sent *wake* is a defensible
future upgrade gated on measurement; and either way the reliability work that
pays off first is on-device and needs no server at all. See
[Prior Art](#prior-art--how-other-apps-ship-a-weekly-digest) and
[Making The Pipeline Robust](#making-the-pipeline-robust).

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
   `reviewWriterThrew` have zero `record(...)` call sites in shipping code. This
   is a bigger deal than it first looks: `FailureLog.record` already forwards
   into Sentry via `CrashReporter.recordFailure`
   ([`FailureLog.swift:85`](../../AttentionMirror/Core/FailureLog.swift:85)), so
   **the Sentry reporting the request asks for is already built and simply never
   called** on the writer-failure path. It is also why
   `WeeklyReviewStatus`'s "the last attempt failed" branch
   ([`WeeklyReviewStatus.swift:45`](../../AttentionMirror/Help/WeeklyReviewStatus.swift:45))
   is unreachable.
3. **No per-week signal exists anywhere.** The desk's `entitlements` ledger
   looks like a weekly heartbeat but is not — the app only asks for a key when
   it has none, so the desk sees one row per install and never hears from it
   again. Analytics has `review.opened` but no `review.generated`
   ([`UsageAnalytics.swift:14`](../../AttentionMirror/Core/UsageAnalytics.swift:14)),
   so a review that is generated and never opened is invisible.

The two policy changes attack these directly:

- **Weekly key expiry** converts finding 3's non-signal into a real one. If
  every active install must renew its key each week, the ledger's `issued_at`
  column *becomes* the weekly heartbeat, with no new endpoint, no new
  identifier, and no content anywhere near the desk. It also collapses finding
  1's timescale: a renewal bug that used to surface once, at day 90, on an
  install nobody is watching, now surfaces every seven days — inside the window
  a weekly canary can see.
- **Removing the template floor** collapses the "success and failure look
  identical" problem that makes this whole pipeline so hard to validate. When
  the only possible outcomes are *a model review*, *deliberate silence*, or *a
  loud failure*, every test can assert on the outcome instead of squinting at
  `StoredReview.writer`.

A third strand — **robustness** — comes out of looking at how everyone else
ships a weekly digest. The industry splits into two camps by one question: who
holds the data. Server-held data (Spotify Wrapped, Strava, Whoop, daily.dev)
means server generation, a queue, and push or email; device-held data (Apple's
Screen Time report, Journal's suggestions) means device generation and a local
notification. We are in the second camp by design and should stay there — but
three of the first camp's mechanisms translate straight onto a phone and we have
none of them: **backoff between attempts, a dead letter queue, and per-card jobs
that fail independently.** Six concrete robustness changes follow from that, and
none of them need a server.

On top of those, a four-layer validation pyramid, built in this order:

| Layer | What it proves | Cost | Runs |
| --- | --- | --- | --- |
| **L0 policy + fixes** | The loop is correct, keys rotate, failures are loud | ~2 days | once |
| **L0c robustness** | Backoff, outbox, jitter, model fallback | ~a day | once |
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
        DECK["CardDeck.build — per-slot template fill"]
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
    style TPL fill:#f9d5d5,stroke:#c00
```

Every arrow above is real code today except the dashed one. The two red-tinted
paths into `TemplateWriter` are what this document proposes to delete.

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
  `limit_reset: "weekly"`, with no `expires_at`. This is the current design
  intent: **one key, minted once, kept forever**, whose budget OpenRouter resets
  every Monday. The only bound on its life is `PILOT_EXPIRY_DAYS` (90) and the
  daily prune.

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
does not latch. Note that several of those tests assert the floor behaviour that
is about to be deleted; they do not go away, they invert.

What is not covered is everything with a network or a scheduler in it:
`ProvisionedKey.obtainPilot`, `ReviewWriterResolver.ensureProvisioned`,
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

This is the finding that motivates weekly rotation. A renewal path that is
exercised once every ninety days is a renewal path nobody has ever seen work.

**Hole 2 — the 429-with-no-cache trap.** `obtainPilot` treats a 429 as success
*only if* a key is already cached
([`:149`](../../AttentionMirror/Review/ProvisionedKey.swift:149)). If the
cache is empty — the user tapped "Forget the cached key" in the Pilot Desk, or
a Keychain read failed on a locked device during a background wake — the same
429 falls through to `guard status == 200` and throws
`.upstream(status: 429)`. The install has no key for up to seven days. Note that
the Keychain read *can* fail while locked: that is exactly the failure
`pilotId()` documents at length
([`:98`](../../AttentionMirror/Review/ProvisionedKey.swift:98)) and mitigates
with a UserDefaults mirror — but the mitigation was applied to the pilot id
only, not to the key itself.

**Hole 3 — the silent ledger, and the Sentry that never fires.** Three declared
failure codes are never recorded:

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
returns `.retry` without recording anything.

The consequence is larger than a missing log line. `FailureLog.record` already
calls `CrashReporter.recordFailure`, which builds a Sentry event tagged
`failure_code` with the detail in `extra`
([`CrashReporter.swift:129`](../../AttentionMirror/Core/CrashReporter.swift:129)),
and `ReviewError.telemetryCode` already exists as "the transmit-safe projection
(0052) … closed by construction". Every piece of the "tell Sentry why the review
failed" machine is built and wired. **The only missing part is the one line that
starts it**, on the one path that matters.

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

Two things to note. `Expired` is reachable and untested: an install left closed
for five weeks permanently loses the oldest week. That is a deliberate bound
([`:63`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:63) — "coming
back after a year should not mint fifty two reviews") and worth an explicit
validation case rather than an assumption. And there is **no `Failed` state at
all** — the "past deadline, template floor" edge is where failure goes to be
disguised as success.

## Policy Change 1 — One Key, One Week

### What changes

Today a key is minted once and kept indefinitely; OpenRouter resets its $0.05
budget every Monday ([`openrouter.ts:69`](../../server/src/openrouter.ts:69)).
The change: **each key carries a hard expiry ten days out, and the app renews
weekly.**

OpenRouter's key-creation API accepts an `expires_at` — an ISO 8601 UTC
timestamp — alongside `limit` and `limit_reset`. That matters: the expiry is
enforced *by the provider*, not by our cron. A leaked key dies on schedule even
if our desk is down, our database is lost, and our prune job has been broken for
a month. Desk-enforced expiry (deleting via `pruneLapsed`) is the weaker version
of the same idea and should be kept only as reconciliation.

With a ten-day life, `limit_reset: "weekly"` becomes vestigial — no key survives
to see a reset — so the cap becomes a simple one-shot $0.05 budget per key.

### The renewal window, and why it is three days wide

The desk already refuses to re-issue within seven days of `issued_at`
([`desk.ts:101`](../../server/src/desk.ts:101)). Keep that rule exactly as it is
and set the key's expiry to `issued_at + 10 days`. The two numbers together
produce a three-day overlap during which the app may obtain a new key while the
old one still works:

```mermaid
gantt
    title One key's life — issued Sunday 5 July, right after a close
    dateFormat YYYY-MM-DD
    axisFormat %b %d
    section Key
    valid, in use                   :done,   2026-07-05, 7d
    valid, renewal now permitted    :active, 2026-07-12, 3d
    dead, provider-enforced         :crit,   2026-07-15, 4d
    section Desk rule
    re-issue refused, 429           :done,   2026-07-05, 7d
    re-issue permitted              :active, 2026-07-12, 7d
    section App
    renews at the next wake         :milestone, m1, 2026-07-12, 0d
    next weekly close               :milestone, m2, 2026-07-12, 0d
```

Trace the normal week: a key issued Sunday 18:05 (right after a close) is seven
days old at the next close, so that Sunday's wake renews it first and generates
with the fresh key. Trace a bad week: the desk is unreachable that Sunday, the
renewal fails, and the generation proceeds on the old key — which is still valid
for three more days. Trace a long absence: the user is away for three weeks, the
key expired on day 10, and the wake on day 21 finds an expired key, clears it,
and asks the desk, which happily mints because the last issue was 21 days ago.

Without the overlap, every one of those middle cases is a lost week. With it,
only a desk outage lasting more than three days costs anything.

### One consequence to plan for: mint volume

Today the desk mints roughly one key per install, ever. After this change it
mints one key per active install per week. `PILOT_DAILY_CAP` defaults to 50
([`env.ts:73`](../../server/src/env.ts:73)), and renewals spread across the week
give roughly `installs / 7` mints per day — so the cap starts refusing real
users at around 350 installs, and it refuses them *silently from the app's
point of view* (a 429 that is not the weekly rule). The cap needs raising, and
the daily summary should report renewals separately from first issues so the two
are distinguishable in the log.

### And the thing it buys us for free

```mermaid
sequenceDiagram
    participant App as Installs (many)
    participant Desk
    participant DB as entitlements
    loop every week, per active install
        App->>Desk: POST /v1/pilot-key (renewal)
        Desk->>DB: upsert issued_at = now
    end
    Note over DB: select count(*) from entitlements<br/>where issued_at > now() - interval '8 days'<br/>= active installs that tried to write a review this week
```

That query is the answer to "are the weekly reviews still being created", and it
costs no new endpoint, no new identifier, and nothing about content. The pilot
id already goes to this route and only this route
([`ProvisionedKey.swift:86`](../../AttentionMirror/Review/ProvisionedKey.swift:86)).

It is not free of *any* cost, and the tradeoff should be named plainly: it turns
a one-time identifier contact into a weekly liveness ping. The desk learns "this
install is still active" every seven days, which it does not learn today. That
is a real privacy delta — small, since the id is opaque and reaches nothing
else, but real, and it belongs in the disclosure copy if the pilot ever becomes
the shipping path.

## Policy Change 2 — No Floor, Loud Failures

### What changes

`TemplateWriter` stops being a writer of record. Three edges disappear:

- `ReviewWriterResolver.current()` no longer returns a `TemplateWriter` when
  there is no key — no key is a *failure*, not a writer choice.
- `WeeklyReviewCoordinator.generate`'s past-deadline fallback no longer writes a
  template week.
- `CardDeck.build`'s per-slot fill from `TemplateWriter.deckCopy`
  ([`CardDeck.swift:122`](../../AttentionMirror/Review/CardDeck.swift:122))
  stops. A deck with a missing slot is an incomplete generation, not a deck to
  be patched — patching it is precisely what made a broken run look like a good
  one in 0053.

`TemplateWriter` itself stays in the codebase as a **test yardstick**: it is the
baseline the quality lab measures models against (0038/0040), and the canary in
L3 uses it to prove the model's copy is not accidentally identical to the floor.
It just never writes anything a user sees.

### Two things that must be hoisted before the floor is removed

**The evidence floor lives inside `TemplateWriter.write`.** Line
[`ReviewWriter.swift:73`](../../AttentionMirror/Review/ReviewWriter.swift:73) is
the *only* `meetsEvidenceFloor` check in the generation path. Delete the template
from the path without hoisting that guard and a two-reach week gets sent to a
model, which is the exact behaviour 0038 forbade. `meetsEvidenceFloor` must move
up into `generateWeek`, before any writer is chosen.

**Silence and failure must stay different.** A below-floor week is *not* a
failure — it is the correct answer, it latches, and it must never reach Sentry.
Conflating the two would make the new alerting useless within a week.

### The new outcome set

```mermaid
stateDiagram-v2
    [*] --> Open: Sunday 18:00 local
    Open --> Silent: below the evidence floor / no reaches
    Open --> InFlight: a wake source claims it, digest passes the floor
    InFlight --> Produced: model review, lint clean, complete deck, saved
    InFlight --> Open: retryable failure, before deadline+15h
    InFlight --> Failed: still failing past deadline+15h
    Silent --> [*]: latched, correct, no Sentry event
    Produced --> [*]: latched, notification posted
    Failed --> [*]: latched as failed, Sentry error, user told
    Failed --> InFlight: user taps "Try again"
```

`Failed` is a new terminal state and it needs all three of: a latch (so four
open weeks do not hammer the model on every wake), a stored marker (so the UI
can say "last week didn't work" rather than showing nothing), and a manual
retry.

### What reaches Sentry, and what it says

Every retryable attempt records `reviewWriterThrew` at warning level with
`ReviewError.telemetryCode` as the detail — `upstream_401`, `truncated`,
`malformed_response`, `missing_key`. Each terminal abandonment records a new
`reviewWeekAbandoned` at **error** level with the same code plus the attempt
count. Both flow into Sentry through machinery that already exists; the only
addition is a severity on `FailureCode`, since `recordFailure` currently
hardcodes `Event(level: .warning)`
([`CrashReporter.swift:132`](../../AttentionMirror/Core/CrashReporter.swift:132)).

The vocabulary is closed and content-free by construction — that is the whole
design of `FailureCode` and `telemetryCode`, and it is why this reporting is
safe to add without a privacy review of every call site. What Sentry sees is
`review.week_abandoned` / `upstream_401` / `attempts=3`. What it never sees is
an app name, a reflection, a headline, or a week's date beyond the ISO day
string already used as a file name.

One caveat to state honestly: Sentry is gated on `.operational` consent (on by
default, revocable in Diagnostics). A user who turns it off gives us no signal —
their `FailureLog` and `ReviewRunLog` still record everything locally, and the
bug-report flow can carry it if they choose to send one.

### What the user sees

Nothing gets quietly replaced with a lesser thing, which is the point. The home
row shows the week as unwritten with a one-line reason, and
`WeeklyReviewStatus.describe()` — which already has the sentence and cannot
currently produce it — starts telling the truth: *"Last week's review couldn't
be written (the writing service refused our key). We've been told about it, and
you can try again."*

That is strictly better than today, where a user whose model path is broken gets
a polished template review and never learns their weeks stopped being written by
a model at day 90.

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

**OpenRouter keys can carry a provider-enforced expiry.** `POST /api/v1/keys`
accepts `name`, `limit` (USD), `limit_reset` (`daily` | `weekly` | `monthly` |
null, resetting at midnight UTC), `expires_at` (ISO 8601 UTC date-time),
`include_byok_in_limit`, `creator_user_id`, and `workspace_id`. The docs do not
state what an expired key returns on inference, which makes it a validation
item rather than an assumption — our invalidate-on-401/403 logic depends on the
answer.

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

## Prior Art — How Other Apps Ship A Weekly Digest

Everyone who ships a recurring personalized digest has solved this, and the
solutions cluster into two camps divided by one question: **who holds the
data?** Whoever holds it does the generation, and the delivery channel follows
from that. There is no third camp.

### Camp 1 — server holds the data, server generates, push or email delivers

**Spotify Wrapped** is the extreme case: roughly 1.4 billion reports for ~350
million users, all pre-generated before launch day. Two of its design choices
transfer directly to a five-card deck on a phone:

- **Each story is its own job**, writing into the same row of the same store, so
  the jobs run in parallel and a mistake in one story does not force a re-run of
  all of them. Our deck is exactly this shape — five card slots — and today one
  bad slot fails or silently degrades the whole review.
- **Reports are processed one at a time per user**, in order, so an earlier
  report can inform a later one and the copy does not repeat itself. We
  independently arrived at the same rule: `owedCloses` returns weeks
  *oldest first* precisely so each week's `lastHeadline` can read the week
  before it ([`WeeklyReviewCoordinator.swift:52`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:52)).

**daily.dev's weekly digest** is the same architecture at a size we can actually
learn operational details from, and it is the closest published analogue to what
we are building:

- A per-user schedule computed from preferred day, hour, and timezone, converted
  to UTC.
- **Generation runs ~24 hours before delivery** — content is prepared ahead, not
  at the moment of sending. Our background pre-warm is the same idea aimed at
  the same goal.
- A daily cron worker selects that day's users and publishes them to a queue in
  batches of 1,000; a separate worker deployment consumes it, so digest work
  cannot degrade the main service.
- **Retries with exponential backoff, and a dead letter queue** for messages
  that exhaust them, so a failed digest is parked somewhere visible rather than
  disappearing.
- **A `lastSendDate` column as the idempotency key**, guaranteeing one digest per
  user per send date even under at-least-once delivery.

**Fitness and wearables** — Strava's weekly Relative Effort push, Whoop's and
Oura's weekly summaries — are the same camp for the simplest of reasons: the
data is already on their servers, so generating there and pushing is not a
choice they had to make. Their reliability is excellent and it is bought with an
architecture we cannot have without moving the user's reflections off the
device.

### Camp 2 — the device holds the data, the device generates, a local notification delivers

**Apple's own Screen Time weekly report** and **Journal's journaling
suggestions** are the reference implementations of the camp we are in. Apple's
framing for Journal is explicit: on-device machine learning produces the
suggestions, the data behind them is private and stays on the iPhone, and the
notifications that prompt you are scheduled locally from your own routines.

It is worth being clear-eyed about what that costs, because Apple pays it too:
**the Screen Time weekly report is famously vague about when it will actually
show up.** It generally lands on Sunday, and users on Apple's own forums have
been asking why it sometimes does not for years. That is the vendor with the
most privileged possible access to the scheduler, shipping the same class of
feature, with the same class of imprecision. It is a strong signal that
"reliably on Sunday evening, on the device" is not a target anyone hits — and
that the right design is one where late is fine and missing is not.

### What this means for us

We are in Camp 2 by deliberate design, not by accident: the reflections are the
user's own words, the corpus explicitly excludes them, and every privacy claim
in `privacy.md` §3 depends on them staying put. So the reliability work is not
"build a queue" — it is **wake-source redundancy plus a catch-up sweep**, which
is what a device-side pipeline has instead of a broker.

But three of Camp 1's mechanisms translate almost verbatim onto the phone, and
we have none of them:

| Camp 1 mechanism | Our equivalent today | Gap |
| --- | --- | --- |
| Idempotency key (`lastSendDate`) | `weekEnding` filename + latch + `inFlight` | **solid** — this one we have |
| Exponential backoff between attempts | none: every foreground retries immediately | ten app opens during an outage = ten failed model calls |
| Dead letter queue | none: a failed week silently becomes a template week | after 0056, a `.failed` state — but nowhere to see the corpses |
| Per-story jobs that fail independently | `CardDeck` patches missing slots from the template | one bad slot degrades the whole deck invisibly |
| Generate ahead of delivery | `BackgroundReviewTask` pre-warm | **solid** — same idea |
| Sequential per-user ordering | `owedCloses` oldest-first + `lastHeadline` | **solid** — same idea |

## Making The Pipeline Robust

Six changes, ordered by how much reliability they buy per line of code. None of
them require a server.

### 1 · Wake-source redundancy, stated as a design property

The pipeline already has three independent triggers; they have never been
written down as a set, which is why it is not obvious that two of them failing
is survivable.

| Trigger | Fires when | Covers |
| --- | --- | --- |
| `BGProcessingTask` | device idle, charging-agnostic, post-close | the user who never opens the app on Sunday |
| `BGAppRefresh` | cheap ~30s window, post-close | the same, when processing never gets scheduled |
| Foreground `.task` / `scenePhase` | every launch and every return to active | everybody, eventually |
| `owedCloses` backfill | any of the above | up to four missed weeks at once |

The property to preserve and test: **any one of these alone is sufficient**, and
the last one is what turns "the scheduler didn't run" from a lost week into a
late week. Every proposed change must be checked against it.

### 2 · An explicit on-device outbox

Today "which weeks are owed" is *derived* (`owedCloses`) and "which are settled"
is a string array in UserDefaults. That is enough to be correct and not enough
to be robust: there is nowhere to record that a week has been attempted three
times, what failed each time, or when it is reasonable to try again.

Replace the string array with a small record per week — `weekEnding`,
`firstAttemptAt`, `attempts`, `lastErrorCode`, `nextAttemptAfter`, `state` — and
three things fall out for free: backoff (below), a real dead letter queue
(`state == .failed` rows are the corpses, rendered in Diagnostics), and a
`ReviewRunLog` that is a projection of the outbox rather than a second source of
truth. This is daily.dev's `lastSendDate` + DLQ, on a phone.

### 3 · Backoff, and a circuit breaker on the provider

During a provider outage, a user who opens the app ten times today makes ten
model calls, each one failing and each one costing against a $0.05 weekly key
budget. Add `nextAttemptAfter = lastAttempt + min(2^attempts hours, 6 hours)`
and skip any week whose next-attempt time has not arrived. Add a process-level
breaker: after three consecutive transport failures, stop trying until the next
wake, whatever the caller.

This matters more after the floor is removed, not less: with no template
standing by, the retry budget between the close and the deadline is the only
thing between a blip and a lost week — so it should be spent on well-spaced
attempts rather than a burst.

### 4 · Jitter the renewal, not the generation

With weekly key rotation, every install in a timezone becomes eligible to renew
in the same hour. Sunday 18:00 local, across the populated timezones, is a
handful of sharp spikes at the desk — and the desk answers each one with an
OpenRouter mint. Add ±0–6 hours of per-install jitter to the *renewal* decision
(never to the generation, which the user is waiting on): renew when
`now >= issuedAt + 7 days + jitter(pilotId)`, deriving the jitter from a hash of
the pilot id so it is stable and needs no storage.

### 5 · Degrade across models, never below a model

The one legitimate form of fallback left after the template goes: if the primary
model fails in a way that is about *that model* — 404 on a retired id, a
persistent structured-output refusal, a context overflow — try the next model
rather than declaring the week lost. A different model still produces a real
review; the template did not.

The desk already owns the model choice and already exposes `/v1/config` with
`{model, promptVersion}` ([`index.ts:91`](../../server/src/index.ts:91)) — and
**nothing in the app has ever called it.** Extend the grant with an ordered
`models: [String]` and the writer walks it. Combined with weekly rotation, a
model retirement now costs at most seven days rather than an app release.

### 6 · Clock hygiene

`nextClose` is well tested across Sunday boundaries, DST, and month/year rollover
(four tests). One case is missing and it is the one that actually happens: **the
device clock moving backwards**, either by a timezone change during travel or by
NTP correction. A week already latched must never be un-latched by a clock going
back, and `owedCloses` must not mint a week that has not closed yet.

### And the architecture question underneath all of it

```mermaid
flowchart TD
    Q{"Where does the review get written?"}
    Q -->|"F1 · on the device"| F1["Today.<br/>Reflections never move.<br/>Reliability = wake redundancy + backfill"]
    Q -->|"F2 · device writes, server nudges"| F2["Silent push wakes the app at the local close.<br/>Server learns a device token + a timezone.<br/>Content still never moves."]
    Q -->|"F3 · on the server"| F3["Reflections upload.<br/>Reliability is excellent.<br/>Every privacy claim in privacy.md changes."]

    F1 --> KEEP["Recommended now"]
    F2 --> MAYBE["Only if L4 measures badly.<br/>Goes in the EXISTING desk."]
    F3 --> NO["Rejected"]

    style KEEP fill:#d5f9d5,stroke:#080
    style NO fill:#f9d5d5,stroke:#c00
```

**F3 is a real option and should be rejected on the record rather than ignored.**
It is what almost every app in Camp 1 does, it would make the pipeline
dramatically more reliable, and it would let a server compose and send the push
directly. It is rejected because the payload would be the user's reflections —
their own words about why they reached for an app — which is the most sensitive
data the product holds, which the corpus deliberately excludes
([0052](0052_[_]_ANONYMOUS_TELEMETRY_AND_THE_ATTENTION_CORPUS.md)), and which
`privacy.md` §3 promises stays on device. No amount of reliability buys that.

**F2 is the upgrade worth holding in reserve.** A silent (`content-available`)
push from the desk at each user's local close wakes the app to do the same
work it does today; the payload carries nothing, and the notification the user
eventually sees is still composed on-device. It costs a device token and a
timezone at the desk, which is a genuine identifier increment on top of the
pilot id.

If F2 ever ships, **it goes into the existing desk, not a separate push
service.** The desk is already always-on, already runs `node-cron`, already has
Postgres, already holds a per-install row, and already has an alert webhook. A
second service means a second deploy, a second secret store, a second thing to
be down, and a second place for a device token to live — in exchange for one
cron entry and one HTTP/2 connection to APNs. The one thing to get right is that
the token lives on the same `entitlements` row as the pilot id rather than in a
new table keyed differently: one identifier per install, not two that can be
correlated into a graph.

The decision gate is L4's measurement. If the soak and the receipts show the
pre-warm winning most Sundays, F2 buys a few hours of latency for a real privacy
cost and should not ship. If they show the pre-warm almost never winning — so
that in practice reviews only appear when someone opens the app — the argument
changes, and the data will say so.

## Key Findings

1. **The pipeline expires at ~90 days and nothing notices.** Hole 1. Any
   end-to-end validation performed within a week of provisioning passes while
   the property "reviews get created each week" is false in the long run.
   Weekly rotation is the structural fix: it moves the renewal path from
   *exercised once per quarter, unobserved* to *exercised every week, on the
   canary, where a failure is visible within seven days*.
2. **Success and failure are byte-identical to the user.** The deck always
   renders; `StoredReview.writer` is the only witness, and it is visible only in
   a DEBUG footer and the Pilot Desk screen. 0053 already named this ("the thing
   being tested is invisible on success") and built `PilotDeskView` for it.
   Removing the floor removes the problem at the root rather than instrumenting
   around it.
3. **The Sentry reporting already exists and is never invoked.** `FailureLog` →
   `CrashReporter.recordFailure` → tagged Sentry event is fully built
   ([`FailureLog.swift:85`](../../AttentionMirror/Core/FailureLog.swift:85)),
   and `ReviewError.telemetryCode` is a purpose-built content-free projection.
   Nobody calls it on the writer path. This is a one-line-per-branch fix with a
   disproportionate payoff.
4. **Deleting the floor deletes the evidence-floor check.** `meetsEvidenceFloor`
   is tested only inside `TemplateWriter.write`
   ([`ReviewWriter.swift:73`](../../AttentionMirror/Review/ReviewWriter.swift:73)).
   Hoisting it into `generateWeek` is a prerequisite, not a follow-up.
5. **There is no per-week signal, anywhere.** Not on the device (no run log),
   not in analytics (no `review.generated`), not on the desk (one ledger row per
   install, ever). Weekly rotation turns the ledger into that signal for free.
6. **The backfill, not the background task, is the guarantee.** `owedCloses`
   covers four missed weeks; the BG task only makes the review *earlier*. This
   inverts the usual validation priority: the hard-to-test scheduler is the
   low-stakes part, and the easy-to-test backfill is what must never regress.
7. **Both sides of the desk contract are tested; the contract is not.** The
   server tests assert its own status codes; the app asserts nothing. The
   404/429/403/503 semantics live in two comment blocks that agree today and
   have no mechanism to keep agreeing. Rotation adds a fourth case (a renewal
   arriving one day early) that neither side tests.
8. **Weekly rotation multiplies mint volume by ~52.** `PILOT_DAILY_CAP` of 50
   becomes a real ceiling at a few hundred installs, and it refuses in a way the
   app currently mistakes for a transport error.
9. **A live canary is cheap and, after rotation, tests more.** One key and one
   model call per week is pennies, bounded by the same `WEEKLY_LIMIT_USD` cap as
   a real install — and because the canary's own key now expires, it exercises
   the *renewal* path weekly rather than the mint path once.
10. **Every retry today is immediate, and that gets worse when the floor goes.**
    There is no backoff anywhere: ten app opens during a provider outage make ten
    failing model calls against a $0.05 weekly budget. Camp 1 solved this with
    exponential backoff and a DLQ; both port onto the device as an explicit
    outbox record per owed week.
11. **`/v1/config` exists and has never been called.**
    ([`index.ts:91`](../../server/src/index.ts:91)) The desk can already tell the
    app which model and prompt version to use, which means a model retirement is
    fixable without an app release — but only if the app ever asks. Weekly
    rotation makes the grant itself the delivery vehicle, and shrinks the
    exposure to a retired model from "until the next App Store review" to
    "at most seven days".
12. **Apple ships this exact feature and cannot make it punctual either.** The
    Screen Time weekly report lands "generally Sunday", with a long tail of users
    asking why it sometimes doesn't. That is the most privileged possible access
    to the scheduler. It is the clearest available evidence that the target
    should be *late is fine, missing is not* — which is precisely what the
    backfill guarantees and the pre-warm merely accelerates.

## Options And Tradeoffs

### A. How deep does validation go?

| Option | Catches | Misses | Cost |
| --- | --- | --- | --- |
| **A1 · Unit tests only** (status quo +) | policy edges, clock maths | every wire contract, the real model, the scheduler | low |
| **A2 · + local full-stack harness** | desk↔app status semantics, migrations, Keychain caching, the Simulator run | the real model, production config, the scheduler | medium |
| **A3 · + live weekly canary** | production desk config, model retirement, balance exhaustion, prompt drift, expired-key handling | the scheduler, the real population | medium, pennies/week |
| **A4 · + device receipts and soak** | whether iOS wakes us; what real installs actually experience | nothing material | ongoing attention |

Cumulative, not exclusive. A1 alone is where we are, and it is why the three
holes exist: all three live in the gaps *between* well-tested units.

### B. How the review announces itself

| Option | Permission cost | Reliability | Privacy cost | Verdict |
| --- | --- | --- | --- | --- |
| **B1 · Nothing** (status quo, 0054) | zero | user finds it on next open | zero | the fallback |
| **B2 · Local notification, provisional auth** | **no prompt** | fires whenever generation completes, incl. from the BG task | zero — nothing leaves the device | **recommended** |
| **B3 · Local notification, full auth ask** | a prompt, at a bad moment | banner + lock screen | zero | later, as a *promotion* from B2 |
| **B4 · Remote push from the desk** | a prompt | needs a device token per install, and the desk to know your timezone | a new per-install identifier at our server | rejected |

B2's real tradeoff is that provisional notifications arrive **quietly** — no
banner, no sound, Notification Center only. Some users will not notice. The
mitigation is a promotion path: after the user opens a review *from* a
notification, ask once for full authorization. That is a deliberate ask, at the
moment the feature has already proven its worth, which is what 0054 asked for.

An open sub-question the floor removal creates: **does a failed week notify?**
Recommendation: no. A notification that says "we couldn't write your week" is a
push notification about our bug, delivered to someone who cannot act on it. The
home row and Diagnostics carry it; Sentry carries the urgency to us.

### C. What guarantees "every week"?

| Option | Guarantee | Notes |
| --- | --- | --- |
| **C1 · Foreground only** | any week you open the app within 4 weeks | already true; the actual floor |
| **C2 · + BGProcessing/BGAppRefresh** (current) | best-effort earlier delivery | unmeasured; L4 measures it |
| **C3 · + silent push fan-out** (0050 Tier 2) | wakes a force-quit-free device more reliably | device tokens; revisit only if C2 measures badly |
| **C4 · + a longer backfill window** | more missed weeks recoverable | cheap; but 0054's "no fifty-two reviews" bound is deliberate |

Keep C2, **measure it** (L4), and treat C3 as a decision that waits for the
measurement.

### D. How long does a key live?

| Option | Blast radius of a leak | Renewal exercised | Survives our infra failing | Verdict |
| --- | --- | --- | --- | --- |
| **D1 · Forever + weekly budget reset** (today) | indefinite, $0.05/wk in perpetuity | never | n/a | the status quo, and the cliff |
| **D2 · Desk-enforced expiry via prune** | ≤ prune interval + grace | weekly | no — a broken cron means immortal keys | reconciliation only |
| **D3 · Provider-enforced `expires_at`** | ≤ 10 days, ≤ $0.05 | weekly | **yes** — OpenRouter enforces it | **recommended** |
| **D4 · D3 + ledger + prune as belt-and-braces** | same as D3 | weekly | yes, twice | recommended in full |

The argument for D3 over D2 is the one that matters when things go wrong: the
expiry must not depend on the health of the system that issued the key.

One implementation note that falls out of D3: `issuePilotKey` currently deletes
the prior key before minting the replacement
([`desk.ts:104`](../../server/src/desk.ts:104)). With provider-enforced expiry
that delete should stop for renewals. Otherwise a device that successfully
renews but fails to persist the new key — a locked-device Keychain write, the
exact failure `pilotId()` already documents — is left with **no** working key
and a desk that will refuse to mint another for seven days. Let the old key age
out on its own during the overlap instead.

### E. What happens when the model cannot write the week?

| Option | User sees | We learn | Risk |
| --- | --- | --- | --- |
| **E1 · Template floor** (today) | a polished review | nothing | a broken pipeline is indistinguishable from a healthy one |
| **E2 · Silence** | nothing, no explanation | nothing unless instrumented | indistinguishable from a thin week |
| **E3 · Fail loudly, tell Sentry, tell the user** | "last week couldn't be written", with a retry | code, reason, attempt count | a bad week for the user is a visibly bad week |
| **E4 · E3 + template as an explicitly-labelled fallback** | a review marked "written offline" | same as E3 | the label will be missed; the ambiguity returns through the back door |

**E3 is the recommendation and the request.** E4 is the tempting compromise and
should be rejected for the reason 0053 already discovered the hard way: a
fallback that renders is a fallback that gets ignored, and the label does not
survive contact with a carousel someone is swiping through.

The cost of E3 is real and worth stating: a week with a genuine outage becomes a
week with no review at all, where today it becomes a week with a template
review. The judgement is that a missing review the user knows about is better
than a lesser review presented as the real thing — and, decisively for this
document's purpose, that it is the only version we can validate.

Note that E3 raises the value of **model-to-model fallback** (robustness item 5):
with no floor beneath it, the writer should exhaust the model options the desk
gave it before it gives up.

### F. Where does generation live?

| Option | Reliability | Privacy cost | Server work | Verdict |
| --- | --- | --- | --- | --- |
| **F1 · On the device** (today) | wake redundancy + 4-week backfill | none | none | **recommended now** |
| **F2 · Device writes, desk nudges** (silent push) | + a reliable weekly wake | a device token and a timezone per install | one cron, one APNs connection, in the *existing* desk | hold in reserve, gated on L4's data |
| **F3 · Server writes** | excellent | reflections leave the device | a real pipeline | **rejected** |

Argued in full under [Making The Pipeline Robust](#making-the-pipeline-robust).
The short version: F3 is what Camp 1 does and it is off the table because the
payload would be the user's own words; F2 is a latency upgrade whose privacy
cost only makes sense if the measurement says the background wake is failing;
F1 plus the six robustness items is the plan.

## Recommendation

Build in this order. Each step makes the next one assertable.

```mermaid
flowchart LR
    L0A["L0a · key policy<br/>expires_at +10d<br/>renew at +7d<br/>invalidate on 401"]
    L0B["L0b · failure policy<br/>hoist the evidence floor<br/>delete the template path<br/>record + Sentry, with reasons"]
    L0C["L0c · robustness<br/>outbox + backoff + breaker<br/>renewal jitter<br/>model-to-model fallback"]
    L1["L1 · unit + contract tests<br/>URLProtocol desk stubs<br/>renewal window edges<br/>terminal-failure latch"]
    L2["L2 · verify-weekly-review.sh<br/>real Postgres + real desk<br/>fake OpenRouter + Simulator"]
    L3["L3 · weekly live canary<br/>production desk, real renewal<br/>dead man's switch"]
    L4["L4 · receipts + soak<br/>ReviewRunLog, review.generated<br/>2 real Sundays on device"]
    NOTIF["Notification<br/>provisional auth<br/>fires only on .produced"]

    L0A --> L0C
    L0B --> L0C
    L0C --> L1
    L1 --> L2 --> L3
    L0B --> L4
    L4 --> NOTIF
```

**L0a — one key, one week.** Server: pass `expires_at = issuedAt + 10 days` to
`createKey`, return `expiresAt` in the grant JSON, stop deleting the prior key
on a pilot renewal, keep the seven-day re-issue rule unchanged, raise
`PILOT_DAILY_CAP`, and split the daily summary's issuance count into first
issues and renewals. Client: store the grant's `expiresAt`, treat a key past its
expiry as absent, attempt a renewal on the first wake after `issuedAt + 7 days`,
tolerate a failed renewal while the current key is still valid, and call a new
`ProvisionedKey.invalidate()` on an OpenRouter 401/403 so a revoked key
re-provisions rather than persisting as a corpse.

**L0b — no floor, loud failures.** Hoist `meetsEvidenceFloor` into
`generateWeek` before any writer is chosen. Delete the three template edges
(resolver fallback, past-deadline fallback, per-slot deck fill). Add a
`.failed(ReviewError)` outcome, a failed-week latch distinct from the silent
latch, and a stored marker the UI can read. Record `reviewWriterThrew` (warning)
per attempt and a new `reviewWeekAbandoned` (error) on abandonment, both with
`telemetryCode` as the detail — which is all that is needed for Sentry, since
`FailureLog` already forwards. Give `FailureCode` a severity so the abandonment
lands as an error rather than a warning. Update `WeeklyReviewStatus` copy and
add a "Try again" affordance.

**L0c — robustness.** Replace the `consideredWeeks` string array with an outbox
record per owed week (`attempts`, `lastErrorCode`, `nextAttemptAfter`, `state`),
which gives backoff, a dead letter queue, and a Diagnostics view in one change.
Add a per-provider circuit breaker, jitter the renewal moment off a hash of the
pilot id, and extend the grant to an ordered list of models so the writer can
walk to the next one before declaring the week lost. All six items are argued in
[Making The Pipeline Robust](#making-the-pipeline-robust).

**L1 — the seams that have no tests.** Give `ensureProvisioned` an injectable
`URLSession`. Then a `URLProtocol` stub can assert the whole desk contract from
the app's side: 200 caches key, model *and expiry*; 404 → `.missingKey`; 429
with a valid cached key → cached grant; 429 without one → `.missingKey`; 403 →
`.upstream`; malformed body → decode error and *no* Keychain write. Plus the
renewal-window edges (day 6 does not ask, day 7 does, day 11 treats the key as
absent), the terminal-failure latch, and a fast-forward test proving a revoked
key re-provisions.

**L2 — `scripts/verify-weekly-review.sh`.** Modelled on `verify-corpus.sh`:
throwaway Postgres, `pnpm migrate`, boot the real desk with `PILOT_MODE=true`
against a **fake OpenRouter** (a tiny local HTTP server that mints `sk-test-…`
keys, honours `expires_at`, and serves one canned completion), then drive the
Simulator with `-previewProvisionedReview` pointed at `http://localhost:PORT`,
and finally `xcrun simctl get_app_container` + `jq` the stored review JSON. This
needs one production change: the desk base URL must be overridable in DEBUG,
which today is hardcoded
([`ProvisionedKey.swift:22`](../../AttentionMirror/Review/ProvisionedKey.swift:22)).
With the floor gone the assertion gets much simpler — *a review exists* is now
sufficient, where before it had to be *a review exists and was not secretly
written by the template*.

**L3 — the live canary.** A scheduled GitHub Actions job every Sunday that runs
one XCTest against the *production* desk and the *real* model, using the shipping
Swift code, with a reserved canary pilot id whose key is now a week old — so the
canary tests renewal, not just minting. Assert the grant's expiry is ~10 days
out, write `DigestFixtures.load("freeform-week")`, lint the result, and assert
the copy differs from `TemplateWriter`'s baseline. On success it pings a dead
man's switch; the absence of a ping past a grace window alerts through the
desk's existing `ALERT_WEBHOOK`.

**L4 — receipts.** A bounded on-device `ReviewRunLog` — one row per wake
attempt: when, which source, which writer, what outcome, what error code — is
what turns every future question into a lookup instead of an investigation.
Surface it in Diagnostics under the existing "Last weekly review" section, and
add parameter-free analytics cases (`review.generated`, `review.failed`,
`review.skipped.thin`) so the population-level question has an answer. The
closed-enum discipline in `AnalyticsEvent` is preserved: separate cases, no
dimensions.

**The notification.** Post it from exactly one place — the `.produced` branch of
`generateWeek`, after `store.save` returns and the latch is set, so "fully
processed" is literally true. Suppress it when the app is already active.
Request `.provisional` authorization lazily, the first time we have something to
announce, never at launch. A failed week posts nothing.

## Example Code

### The key, with a life

```typescript
// server/src/openrouter.ts — createKey gains an expiry
body: JSON.stringify({
  name,
  limit: limitUsd,
  // 0056 — the provider enforces this, which is the point: the key dies on
  // schedule even if this desk, its database, and its prune cron are all down.
  // `limit_reset` is now vestigial (no key lives to see a reset) but harmless.
  expires_at: expiresAt.toISOString(),
  limit_reset: "weekly",
  ...(workspaceId ? { workspace_id: workspaceId } : {}),
}),
```

```typescript
// server/src/desk.ts — issuePilotKey
/// Ten days, against a seven-day re-issue rule: a three-day overlap during
/// which a device can obtain its next key while the current one still works.
/// Without the overlap, one unreachable Sunday costs a whole week's review.
export const PILOT_KEY_LIFE_DAYS = 10;

const expiresAt = new Date(now.getTime() + PILOT_KEY_LIFE_DAYS * 86_400_000);
// NOT deleted on renewal any more. A device that renews successfully but fails
// to persist the new key — a locked-device Keychain write — would otherwise be
// left with no working key and a desk that refuses to mint for seven days.
// Let the old one age out inside the overlap instead.
if (prior?.keyHash && !isRenewal) await deps.openrouter.deleteKey(prior.keyHash);

const minted = await deps.openrouter.createKey({
  name: id, limitUsd: deps.env.WEEKLY_LIMIT_USD, expiresAt,
});
return { ok: true, key: minted.key, model: deps.env.REVIEW_MODEL, expiresAt };
```

```swift
// ProvisionedKey.swift
struct Grant: Codable {
    let key: String
    let model: String
    /// When the provider will stop honouring this key. Optional so a desk that
    /// predates 0056 still decodes; absent means "assume a week from now", which
    /// is conservative in the safe direction — we renew early, never late.
    let expiresAt: Date?
}

/// The renewal window opens three days before expiry, matching the desk's
/// seven-day re-issue rule against a ten-day key.
static var needsRenewal: Bool {
    guard let expiry = currentExpiry() else { return current() == nil }
    return Date() >= expiry.addingTimeInterval(-3 * 86_400)
}

/// Discard a key the provider has stopped honouring. Keeps the pilot id: the
/// one-per-week rule is counted against it, and minting a new id would evade it.
static func invalidate() {
    KeychainItem.delete(keychainKey)
    UserDefaults.standard.removeObject(forKey: modelDefaultsKey)
    UserDefaults.standard.removeObject(forKey: expiryDefaultsKey)
    Log.review.notice("desk key invalidated — re-provisioning on the next wake")
}
```

```swift
// ReviewWriterResolver.swift
/// Renewal tolerates its own failure while the current key is still valid —
/// that is what the overlap is for. It only hard-fails when there is nothing
/// usable left, and after 0056 that is a failed week, not a template week.
static func ensureProvisioned(token: String = pilotToken,
                              session: URLSession = .shared) async throws {
    guard ProvisionedKey.needsRenewal else { return }
    do {
        _ = try await ProvisionedKey.obtainPilot(token: token, session: session)
    } catch {
        guard ProvisionedKey.isCurrentKeyStillValid else { throw error }
        Log.review.notice("renewal failed, riding the overlap: \(String(describing: error), privacy: .public)")
    }
}
```

### The failure path, with the floor removed

```swift
// WeeklyReviewCoordinator
enum GenerationOutcome: Equatable {
    case produced(WeeklyReview, writer: String)
    case silent                      // below the floor — correct, not a fault
    case retry(ReviewError)          // try again on the next wake
    case failed(ReviewError)         // past the deadline: the week is lost, loudly
}

static func generate(digest: WeeklyDigest, close: Date, now: Date,
                     writer: ReviewWriter) async -> GenerationOutcome {
    do {
        return .produced(try await writer.write(digest), writer: writer.name)
    } catch {
        let reviewError = (error as? ReviewError) ?? .malformedResponse
        // 0056 — the provider says this key is dead. Nothing else clears it, so
        // without this the install spends the rest of its life failing.
        if case .upstream(let status, _) = reviewError, status == 401 || status == 403 {
            ProvisionedKey.invalidate()
        }
        // Every attempt is recorded; FailureLog already forwards to Sentry, and
        // `telemetryCode` is the content-free projection built for exactly this.
        FailureLog.shared.record(.reviewWriterThrew, detail: reviewError.telemetryCode)
        guard now >= close.addingTimeInterval(TimeInterval(deadlineHours * 3600))
        else { return .retry(reviewError) }
        // 0056 — this is where TemplateWriter used to stand in. A week we cannot
        // write is a week we say we cannot write.
        return .failed(reviewError)
    }
}
```

```swift
// generateWeek — the floor check, hoisted out of TemplateWriter
guard digest.meetsEvidenceFloor else {
    latch(weekEnding, defaults)                 // terminal and correct
    FailureLog.shared.record(.reviewBelowFloor, detail: weekEnding)
    return nil                                  // deliberately NOT a Sentry error
}

switch await generate(digest: digest, close: close, now: now, writer: writer) {
case .retry:
    return nil                                  // latch untouched
case .silent:
    latch(weekEnding, defaults); return nil
case .failed(let error):
    // Error level, not warning: a lost week is the thing we want woken up for.
    FailureLog.shared.record(.reviewWeekAbandoned, detail: error.telemetryCode)
    store.markFailed(weekEnding, code: error.telemetryCode)
    latch(weekEnding, defaults)                 // stop hammering the model
    return nil
case .produced(var review, let writerName):
    ...
}
```

```swift
// FailureLog — severity, so an abandoned week is not filed as a warning
extension FailureCode {
    /// Sentry level. The ledger keeps everything; severity decides what wakes
    /// somebody up. Terminal review failure is the only `.error` today.
    var severity: FailureSeverity {
        switch self {
        case .reviewWeekAbandoned: .error
        default: .warning
        }
    }
}
```

### The desk contract, asserted from the app's side

```swift
final class DeskContractTests: XCTestCase {
    /// 429 with nothing usable cached is NOT a transport failure — it is the
    /// weekly rule, and the honest answer is "no key this week".
    func testWeeklyRuleWithoutAValidCachedKeyReadsAsMissingKey() async {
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

    /// The overlap, from the app's side: a renewal that fails on day 7 must not
    /// throw away a key that is good until day 10.
    func testAFailedRenewalRidesTheOverlap() async throws {
        ProvisionedKey.store(Grant(key: "sk-old", model: "m",
                                   expiresAt: Date().addingTimeInterval(3 * 86_400)))
        let session = StubSession.responding(status: 503, body: "{}")
        try await ReviewWriterResolver.ensureProvisioned(session: session)
        XCTAssertEqual(ProvisionedKey.current(), "sk-old")
    }

    /// Past expiry, the key is absent even though the Keychain still holds it.
    func testAnExpiredKeyIsTreatedAsNoKey() {
        ProvisionedKey.store(Grant(key: "sk-dead", model: "m",
                                   expiresAt: Date().addingTimeInterval(-3_600)))
        XCTAssertFalse(ReviewWriterResolver.hasProvisionedKey)
    }
}
```

```swift
/// The floor is gone: a writer that always throws must produce a *failed* week,
/// not a template one, and the ledger must say why.
func testAPermanentlyFailingWriterAbandonsTheWeekLoudly() async throws {
    let past = close.addingTimeInterval(TimeInterval(16 * 3600))
    let outcome = await WeeklyReviewCoordinator.generate(
        digest: digest, close: close, now: past,
        writer: ThrowingWriter(error: .upstream(status: 401, message: nil)))
    XCTAssertEqual(outcome, .failed(.upstream(status: 401, message: nil)))
    XCTAssertTrue(FailureLog.shared.records.contains {
        $0.code == .reviewWeekAbandoned && $0.detail == "upstream_401"
    })
    XCTAssertNil(ReviewStore.shared.review(for: weekEnding))   // nothing pretend
}
```

### The receipt

```swift
/// One row per wake attempt (0056). The answer to "did anything happen last
/// Sunday", kept on device, bounded, and free of content by construction —
/// every field is an enum, a date, or a closed-vocabulary code.
struct ReviewRun: Codable, Equatable {
    enum Source: String, Codable { case background, foreground, debug }
    enum Outcome: String, Codable { case produced, silent, retry, failed, alreadyDone }
    var at: Date
    var weekEnding: String
    var source: Source
    var outcome: Outcome
    var writer: String?          // a model id — never "template" after 0056
    var errorCode: String?       // ReviewError.telemetryCode
}
```

### The announcement

```swift
/// The ready notification (0056, reinstating what 0054 removed — deliberately,
/// with the permission ask designed in, which is the condition 0054 set).
///
/// Provisional authorization means **no prompt**: the first notification arrives
/// quietly in Notification Center with Keep/Turn Off attached to it.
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

Called from exactly one place, after the save and the latch — and never from the
`.failed` branch:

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

The test skips unless `AM_LIVE_DESK` is set, so PR CI never touches production:

```swift
func testTheProductionDeskRenewsAKeyThatWritesAReview() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["AM_LIVE_DESK"] == "1")
    // The canary's previous key is a week old, so this exercises RENEWAL —
    // the path a real install takes 51 times a year and the mint path takes once.
    let grant = try await ProvisionedKey.obtainPilot(
        id: ProcessInfo.processInfo.environment["AM_CANARY_PILOT_ID"]!,
        token: ProcessInfo.processInfo.environment["AM_PILOT_TOKEN"] ?? "")
    let life = try XCTUnwrap(grant.expiresAt).timeIntervalSinceNow / 86_400
    XCTAssertEqual(life, 10, accuracy: 1, "the desk stopped setting a key expiry")

    let digest = try DigestFixtures.load("freeform-week")
    let writer = OpenRouterWriter.provisioned(
        key: grant.key, modelId: grant.model,
        systemPrompt: ReviewPrompt.text(version: ReviewPrompt.current))
    let review = try await writer.write(digest)
    XCTAssertTrue(ReviewLint.check(review, against: digest).passed)
    // TemplateWriter survives as the yardstick: the model's copy must not be it.
    let baseline = try await TemplateWriter().write(digest)
    XCTAssertNotEqual(review.headline, baseline.headline)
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

**From removing the floor:**

- **A bad week is now a visibly bad week.** An outage on a Sunday that lasts
  past Monday 09:00 leaves a user with no review where today they would have a
  template one. That is the accepted cost of being able to tell the two apart —
  but it raises the stakes on the retry window. Is `deadlineHours = 15` still
  right when the fallback is nothing rather than something? A longer window
  (say, until the *next* close) costs the user nothing and buys many more
  chances. Worth deciding explicitly rather than inheriting.
- **Sentry volume on a bad day.** If the model provider has a two-hour outage on
  a Sunday evening, every install records `reviewWriterThrew` — potentially
  thousands of identical warnings. Grouping is by `failure_code`, so it is one
  Sentry issue with a large count, but the abandonment errors deserve a rate
  limit or a sampling rule before the pilot grows.
- **`TemplateWriter` must not rot.** Kept as a test yardstick and nothing else,
  it will drift out of usefulness unless the canary's "must differ from the
  baseline" assertion keeps compiling against it. That assertion is the reason
  to keep it at all.
- **The evidence floor is now load-bearing in a new place.** Hoisting it into
  `generateWeek` is the single riskiest line in this plan: get it wrong and thin
  weeks either reach the model (0038's rule broken) or every week goes silent.

**From weekly rotation:**

- **A desk outage longer than three days costs a week.** The overlap is sized
  for an ordinary blip, not a sustained outage. Extending the key's life widens
  the safety margin and the leak window in equal measure; ten days against a
  seven-day rule is the balance proposed, and it is a number worth revisiting
  once there is data.
- **Mint volume and `PILOT_DAILY_CAP`.** Covered above; the cap must be raised
  before rotation ships or it becomes a silent throttle on real users.
- **What does an expired OpenRouter key actually return?** The docs do not say.
  Our invalidate-on-401/403 logic assumes one of those two. If it is a 402 or a
  bare 400, the cliff quietly persists in a new form. This is a five-minute
  empirical check and it must happen before the policy ships.
- **A weekly ping is a weekly ping.** Rotation gives the desk a per-install
  liveness signal it does not have today. Small, opaque, and confined to one
  endpoint — but it belongs in the disclosure copy, not in a comment.

**From the robustness work:**

- **Backoff can hide a fast fix.** If the provider recovers ten minutes into a
  six-hour backoff, the user waits out the backoff. Cap the backoff well below
  the deadline (6h against a 15h deadline leaves two clean attempts) and reset
  it on any successful desk or model call from any path.
- **The outbox is a migration.** `consideredWeeks` is live in UserDefaults on
  every install; replacing it needs a carry-across in `LegacyCleanup` exactly
  like the pre-0055 singular key got, or every install re-examines and re-latches
  its recent weeks once. Harmless but worth doing deliberately.
- **Model-to-model fallback can mask a real problem.** If the primary model is
  quietly broken for a month and the secondary carries every review, we should
  know. The `ReviewRunLog` records which model wrote each week, and the canary
  should assert the *primary* was used, not merely that some model was.
- **F2 remains a door, and doors get opened.** Writing down that a silent-push
  wake would live in the existing desk makes it easy to build — which is the
  point, and also the risk. The gate is L4's measurement, and it should be
  stated as a gate in the code review of any push work, not just here.

**From the validation plan itself:**

- **Provisional notifications are quiet.** Some users will never notice one. The
  soak's "days between generation and first view" data should decide whether the
  promotion prompt is worth building.
- **The canary spends a real key every week**, and one of `PILOT_DAILY_CAP`'s
  budget. It should be recognizable in the ledger (`pilot:canary-…`) so it is
  never mistaken for a user.
- **A device soak is n=2 phones.** It can prove the BG task *can* fire; it
  cannot establish a population rate. Only consented counts can, and only for
  the consenting subset.
- **GitHub disables scheduled workflows after 60 days of repo inactivity.** The
  canary needs `workflow_dispatch` and a runbook note — or the dead man's switch
  will one day be reporting on a job that no longer exists, which is, in
  fairness, exactly what a dead man's switch is for.

## What Remains, And Why

Everything below is implemented and verified except the items that need
credentials, a dashboard, a real device, or the passage of time. Those are left
unchecked deliberately rather than optimistically — a checked box that nobody
actually checked is worse than an unchecked one.

**Needs an OpenRouter account:**

- What an expired key actually returns on inference. The docs do not say, the
  app invalidates on 401 **and** 403, and the fake provider returns 401 for
  expired, revoked, and unknown keys alike. That is an assumption encoded in a
  fake, not a measurement. If the real answer is 402 or a bare 400, the cliff
  returns in a new form and only a live check will show it. This is a
  five-minute check and it should happen before the policy is trusted.
- Deliberately revoking the canary's key to confirm the failure is loud.

**Needs repository secrets:** `AM_CANARY_PILOT_ID`, `AM_PILOT_TOKEN`,
`AM_CANARY_PING_URL`. The workflow is written and skips cleanly without them;
the canary cannot run until they exist.

**Needs time:** four consecutive green Sundays before the canary is trusted, and
one deliberate week of silence to confirm the dead man's switch fires.

**Needs a real device** (a Simulator cannot answer any of these — `submit()`
throws `unavailable` there, which is also what Background App Refresh being off
looks like): the BG handler actually firing under
`_simulateLaunchForTaskWithIdentifier:`, expiration leaving the week retryable,
`getPendingTaskRequests()` after ten foregrounds, the provisional notification
arriving with no prompt, tap routing, Low Power Mode, airplane mode across a
close, and the two-Sunday soak.

The soak is the one that matters most, because it is the only measurement that
decides anything: whether a server-sent wake (option F2, which costs a device
token per install) is ever worth its privacy cost. The protocol and its decision
gate are written down in [`docs/WEEKLY_REVIEW_RUNBOOK.md`](../WEEKLY_REVIEW_RUNBOOK.md).

## Implementation Checklist

L0a — one key, one week:

- [ ] Confirm empirically what an expired OpenRouter key returns on inference
      (401? 403? 402?) and make `invalidate()` trigger on all of them
- [x] `createKey` takes and sends `expires_at`; `PILOT_KEY_LIFE_DAYS = 10`
- [x] `issuePilotKey` sets `expiresAt = now + 10d` and stops deleting the prior
      key on a renewal (first issues still rotate)
- [x] The pilot grant response carries `expiresAt`; the app's `Grant` decodes it
      optionally, defaulting to +7d when absent
- [x] Client stores the expiry; `hasProvisionedKey` requires an unexpired key
- [x] `ensureProvisioned` renews inside the window and tolerates failure while
      the current key is still valid
- [x] `ProvisionedKey.invalidate()`, called on an OpenRouter 401/403
- [x] Process-lifetime memo for the key (not a UserDefaults mirror — it is a
      credential), so a locked-device Keychain miss does not read as "no key"
- [x] `obtainPilot`: 429 with no *valid* cached key throws `.missingKey`
- [x] Raise `PILOT_DAILY_CAP` and split the daily summary into issues vs renewals
- [x] Keep `pruneLapsed` as reconciliation; confirm it still reclaims pilot rows

L0b — no floor, loud failures:

- [x] Hoist `meetsEvidenceFloor` from `TemplateWriter.write` into `generateWeek`
- [x] `ReviewWriterResolver.current()` returns an optional writer; no key is a
      failure, not a fallback
- [x] Delete the past-deadline template fallback; add `.failed(ReviewError)`
- [x] Delete `CardDeck.build`'s per-slot template fill; a missing slot fails lint
- [x] Keep `TemplateWriter` as a test/lab yardstick only, and say so in its doc
      comment
- [x] New `FailureCode.reviewWeekAbandoned`; add `severity` and honour it in
      `CrashReporter.recordFailure`
- [x] Record `reviewWriterThrew` per attempt and `reviewBelowFloor` on silence,
      both with `ReviewError.telemetryCode` as the detail
- [x] Failed-week latch and stored marker, distinct from the silent latch
- [x] `WeeklyReviewStatus` tells the truth about a failed week; add "Try again"
- [x] Delete `reviewNoClose` and `reviewRetryScheduled`, or record them
- [x] Decide `deadlineHours` deliberately now that the fallback is nothing

L0c — robustness:

- [x] Replace the `consideredWeeks` string array with an outbox record per owed
      week: `weekEnding`, `firstAttemptAt`, `attempts`, `lastErrorCode`,
      `nextAttemptAfter`, `state`
- [x] Exponential backoff — `min(2^attempts hours, 6h)` — honoured by every wake
      source, so ten foregrounds during an outage make one call, not ten
- [x] Dead letter view: failed weeks rendered in Diagnostics with their codes
- [x] Per-provider circuit breaker: three consecutive transport failures stop
      further attempts until the next wake
- [x] Renewal jitter derived from a hash of the pilot id (±0–6h), applied to the
      renewal decision only, never to generation
- [x] Grant carries an ordered `models: [String]`; the writer walks it before
      giving up, so a retired model id is not a lost week
- [x] Decide whether the app should consult `/v1/config` at all, or whether the
      grant is the only channel (recommended: the grant — one round trip, and
      rotation already bounds staleness to seven days)
- [x] Write down the wake-source redundancy property, and add a test that any
      single source alone settles the week
- [x] Clock-moves-backwards test: a latched week stays latched, and `owedCloses`
      never mints an unclosed week

L1 — the untested seams:

- [x] Injectable `URLSession` on `ensureProvisioned`; `StubSession` helper
- [x] `DeskContractTests`: 200 / 403 / 404 / 429-with-valid-cache /
      429-without / 503 / malformed-body, each asserting the Keychain end state
- [x] Renewal window edges: day 6 does not ask, day 7 does, day 11 is "no key"
- [x] A failed renewal rides the overlap; an expired key does not
- [x] `BackgroundReviewTaskTests`: `run()` renews then generates; a fresh key
      skips the desk; a revoked key re-provisions
- [x] A permanently failing writer abandons the week, records
      `reviewWeekAbandoned`, and stores no review
- [x] A thin week stays silent and produces **no** Sentry event
- [x] Five weeks away loses only the fifth (the `Expired` state)
- [x] Ten wakes during a simulated outage produce **one** model call, not ten
      (backoff), and the breaker opens after three consecutive failures
- [x] A retired primary model falls through to the next model in the grant and
      still produces a review
- [x] Renewal jitter is stable for a given pilot id and spread across six hours
      over a population of ids
- [x] Each wake source, in isolation, settles the week — three tests, one per
      source, with the other two disabled

L2 — the local full stack:

- [x] DEBUG-only `-deskBaseURL` launch argument
- [x] `server/test/fake-openrouter.ts`: mints `sk-test-…`, honours `expires_at`
      (401s after it), serves one canned completion
- [x] `scripts/verify-weekly-review.sh`: Postgres → `pnpm migrate` → desk →
      fake provider → `simctl` launch → assert the stored review JSON
- [x] A second pass with the fake provider's clock advanced 8 days, asserting a
      renewal happened and the review still generated
- [x] Assert the ledger has one `pilot:` row, `issued_at` advanced, and two
      `issued` audit events after the renewal pass
- [x] Wire into CI with its own path filter

L3 — the live canary:

- [x] `obtainPilot(id:token:session:)` overload for a stable canary id
- [x] `LiveDeskCanaryTests`, skipped unless `AM_LIVE_DESK == "1"`
- [x] `.github/workflows/review-canary.yml`, Monday 03:00 UTC
- [ ] Secrets: canary pilot id, pilot token, ping URL
- [x] Dead man's switch, ~36h grace, alerting into `ALERT_WEBHOOK`
- [x] Runbook note: `workflow_dispatch` monthly to defeat the 60-day disable

L4 — receipts and the soak:

- [x] `ReviewRunLog`, written from `generateWeek` on every terminal outcome
- [x] Diagnostics renders the last ~10 runs
- [x] `AnalyticsEvent`: `reviewGenerated`, `reviewFailed`, `reviewSkippedThin`
- [x] Soak protocol written down: two consecutive real Sundays, two devices

Notification:

- [x] `ReviewAnnounce` with lazy `.provisional` authorization
- [x] Called only from `.produced`, after save and latch; never from `.failed`
- [x] Suppressed when the app is active
- [x] Tap routing via `userInfo["weekEnding"]` → that week, not `latest`
- [x] Backfill posts one notification (the newest), not four

## Validation Checklist

Answerable offline, in unit tests:

- [x] A renewal on day 7 succeeds and the new key's expiry is ~10 days out
- [x] A failed renewal on day 7 leaves the old key in place and the week still
      generates
- [x] A key past its expiry is treated as absent even though the Keychain holds it
- [x] After `invalidate()`, the next wake re-provisions and the generation uses
      the model writer
- [x] 429-without-a-valid-key surfaces as `.missingKey`, and Diagnostics does not
      describe it as a transport failure
- [x] A permanently failing writer produces `.failed`, records
      `reviewWeekAbandoned` with the right `telemetryCode`, latches the week, and
      stores **no** review
- [x] A thin week is silent, latched, and produces no error-level event
- [x] `meetsEvidenceFloor` is enforced with the template writer entirely absent
      from the path
- [x] No code path can produce a `StoredReview` whose `writer == "template"`
- [x] A deck with a missing model slot fails rather than being patched
- [x] `BackgroundReviewTask.run()` returns the newest stored review and re-arms
- [x] Five weeks away: four weeks written, the fifth gone, nothing claiming
      otherwise

Answerable locally, in the Simulator, with `verify-weekly-review.sh`:

- [x] A clean install mints one key with a ten-day expiry and writes one review
- [x] Advancing the fake provider's clock past day 7 produces a renewal, a second
      `issued` audit event, and a generated review
- [x] Advancing past day 10 without a renewal produces a *failed* week — not a
      template one — with `reviewWeekAbandoned` in the ledger
- [x] With `PILOT_MODE=false`, the run fails loudly and explicably; no crash, no
      retry storm, no pretend review
- [x] The desk log for the whole run contains the pilot id and nothing else — no
      token, no key, no digest
- [x] The stored JSON contains no `opens` key and no `walkedAway` card (0054's
      purge still holds through this path)

Answerable weekly, in CI:

- [ ] The canary is green for four consecutive Sundays before it is trusted
- [ ] It exercises a *renewal*, not a first mint, from week two onward
- [ ] Deliberately break it once — revoke the canary's key in the OpenRouter
      dashboard — and confirm the failure is loud within the grace window
- [ ] Disable the workflow for one week and confirm the dead man's switch fires
- [ ] A deliberately-failed generation appears in Sentry within minutes, at error
      level, carrying the right `telemetryCode` and **no** content

Device-only:

- [ ] `_simulateLaunchForTaskWithIdentifier:` runs the handler, renews if due,
      writes the week, and posts the notification while backgrounded
- [ ] `_simulateExpirationForTaskWithIdentifier:` leaves the week unlatched and
      the next foreground writes it
- [ ] `getPendingTaskRequests()` shows exactly two after ten foregrounds
- [ ] The provisional notification arrives with no permission prompt ever shown,
      and appears in Notification Center only
- [ ] Tapping it presents that week instantly, with no network call on the tap
      path (breakpoint on `URLSession` task creation)
- [ ] A failed week posts no notification, and the home row explains itself
- [ ] Background App Refresh off: no crash, and the next foreground writes the week
- [ ] Airplane mode across a close: retries, then a real generation once
      connectivity returns — and a failed week only past the deadline
- [ ] Two real Sundays on two devices: which wake source won, and at what hour
- [ ] Eleven days after provisioning, a real device renews and still writes a
      model review — the cliff, closed, and now closed weekly

## References

Repo:

- [`BackgroundReviewTask.swift`](../../AttentionMirror/Review/BackgroundReviewTask.swift) ·
  [`WeeklyReviewCoordinator.swift`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift) ·
  [`ReviewWriterResolver.swift`](../../AttentionMirror/Review/ReviewWriterResolver.swift) ·
  [`ProvisionedKey.swift`](../../AttentionMirror/Review/ProvisionedKey.swift)
- [`ReviewWriter.swift`](../../AttentionMirror/Review/ReviewWriter.swift) ·
  [`CardDeck.swift`](../../AttentionMirror/Review/CardDeck.swift) ·
  [`ReviewLint.swift`](../../AttentionMirror/Review/ReviewLint.swift) ·
  [`ReviewStore.swift`](../../AttentionMirror/Wrapped/ReviewStore.swift)
- [`FailureLog.swift`](../../AttentionMirror/Core/FailureLog.swift) ·
  [`CrashReporter.swift`](../../AttentionMirror/Core/CrashReporter.swift) ·
  [`WeeklyReviewStatus.swift`](../../AttentionMirror/Help/WeeklyReviewStatus.swift) ·
  [`UsageAnalytics.swift`](../../AttentionMirror/Core/UsageAnalytics.swift) ·
  [`DiagnosticsView.swift`](../../AttentionMirror/Help/DiagnosticsView.swift)
- [`PilotDeskView.swift`](../../AttentionMirror/Review/PilotDeskView.swift) ·
  [`AttentionMirrorApp.swift`](../../AttentionMirror/App/AttentionMirrorApp.swift) ·
  [`TargetsListView.swift`](../../AttentionMirror/Targets/TargetsListView.swift)
- [`server/src/index.ts`](../../server/src/index.ts) ·
  [`server/src/desk.ts`](../../server/src/desk.ts) ·
  [`server/src/openrouter.ts`](../../server/src/openrouter.ts) ·
  [`server/src/db.ts`](../../server/src/db.ts) ·
  [`server/src/env.ts`](../../server/src/env.ts)
- [`server/scripts/verify-corpus.sh`](../../server/scripts/verify-corpus.sh) ·
  [`server/scripts/verify-migrate.sh`](../../server/scripts/verify-migrate.sh) —
  the harness pattern this document copies
- [`app-ci.yml`](../../.github/workflows/app-ci.yml) ·
  [`server-ci.yml`](../../.github/workflows/server-ci.yml)
- Prior explorations:
  [0038 AI weekly reviews](0038_[_]_AI_WEEKLY_REVIEWS.md) — the evidence floor,
  and the template as the measurement baseline ·
  [0043 production AI access](0043_[_]_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md) ·
  [0044 entitlement server](0044_[_]_ENTITLEMENT_SERVER_ON_RAILWAY.md) ·
  [0050 background review and ready push](0050_[_]_BACKGROUND_WEEKLY_REVIEW_AND_READY_PUSH.md) —
  whose retry/fallback policy this document amends ·
  [0051 bug tracking and failure logging](0051_[_]_BUG_TRACKING_CRASH_AND_FAILURE_LOGGING.md) ·
  [0052 anonymous telemetry](0052_[_]_ANONYMOUS_TELEMETRY_AND_THE_ATTENTION_CORPUS.md) —
  `telemetryCode` and the consent gates ·
  [0053 pilot mode end to end](0053_[_]_PILOT_MODE_END_TO_END_WEEKLY_REVIEW.md) ·
  [0054 dead data purge](0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md) — where the
  notification layer was removed, and on what condition it may return

Prior art — how other people ship a weekly digest:

- [Spotify Engineering — Spotify Unwrapped: a decade of data](https://engineering.atspotify.com/2020/02/spotify-unwrapped-how-we-brought-you-a-decade-of-data)
  — per-story jobs writing into one row, so one broken story is not a full re-run ·
  [Inside the Archive: the tech behind 2025 Wrapped](https://engineering.atspotify.com/2026/3/inside-the-archive-2025-wrapped)
  — pre-generated reports, and per-user sequential processing so earlier reports
  inform later ones
- [daily.dev — under the hood of the weekly digest](https://daily.dev/blog/under-the-hood-daily-dev-weekly-digest/)
  — the closest published analogue: per-user timezone scheduling, generation ~24h
  ahead, batched fan-out, exponential backoff, a dead letter queue, and a
  `lastSendDate` idempotency column
- [Digest scheduler low-level design](https://www.techinterview.org/post/3233470550/lld-digest-scheduler/) ·
  [Notification system architecture: channels, fan-out, delivery](https://codelit.io/blog/notification-system-architecture)
  — the generic shape, and where its costs land
- [Apple — Journaling Suggestions & Privacy](https://www.apple.com/legal/privacy/data/en/journaling-suggestions/) ·
  [Apple Newsroom — the Journal app](https://www.apple.com/newsroom/2023/12/apple-launches-journal-app-a-new-app-for-reflecting-on-everyday-moments/)
  — the on-device camp, stated as a design principle by its largest practitioner
- [Screen Time weekly report — when does it actually arrive?](https://discussions.apple.com/thread/250766841)
  — the honest cost of the on-device camp, from the vendor with the best possible
  scheduler access
- [Strava — the weekly Relative Effort push](https://communityhub.strava.com/strava-features-chat-5/how-do-i-disable-the-weekly-relative-effort-push-notification-9913)
  — server-held data, server generation, push delivery

OpenRouter:

- [Create a new API key](https://openrouter.ai/docs/api/api-reference/api-keys/create-a-new-api-key)
  — `expires_at`, `limit`, `limit_reset`, `workspace_id` ·
  [Provisioning API keys](https://openrouter.ai/docs/features/provisioning-api-keys) ·
  [One API key per user with its own spending limit](https://openrouter.zendesk.com/hc/en-us/articles/51680687417499-Can-I-create-one-API-key-per-user-with-its-own-spending-limit-Management-API-keys)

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
