# The Delivery Ledger: A Finish Ping For Every Paid Week

## Problem Statement

The anxiety, stated plainly:

> Somebody pays us, doesn't get their weekly review, and we never find out.
> Especially if the job never starts on the device at all — then there is no
> error to report, because nothing ran.

[0062](0062_%5B_%5D_WHERE_THE_CRON_LIVES_ON_DEVICE_PIPELINE_VS_WORKER_QUEUE.md)
settled *where generation lives* (on the device, key from the desk, content
direct to OpenRouter) and that verdict is accepted here. This document is
about the narrower thing 0062 deferred: **observability**. The proposal on
the table is a worker-queue-shaped ledger — a server-side record, per paying
user per week, of whether the review was produced, what failed if it failed,
and an alert when a week is simply *missing*. Possibly with a cron that mints
the key proactively and a push that wakes the device.

The question: what is the smallest design that makes "every paying user got
their review, on time" a query we can run — and which parts of the
worker-queue sketch earn their place?

## Executive Summary

- **Half of the ledger already exists, and the code knows it.** The desk's
  `entitlements.issued_at` moves on every key renewal, keyed by
  `original_transaction_id` — and `server/src/desk.ts:133-136` describes it
  as exactly what it is: "the desk's only per-week signal… that install woke
  up **and tried** to write a review." In dead-man's-switch terms
  (Healthchecks.io's model), that is the **start ping**. What does not exist
  anywhere is the **finish ping**: on success the device tells nobody
  (`ReviewRunLog` never leaves the device; TelemetryDeck gets an
  identifier-free count; the corpus tally is unjoinable *by construction*),
  and on failure Sentry gets `review.week_abandoned` with **no identifier of
  any kind** — `CrashReporter.scrub` nils the user, sessions are off, so we
  can count abandoned weeks but never say whose, and Sentry cannot alert on
  the *absence* of an event at all.

- **Absence-based monitoring answers the scariest case without touching the
  device.** "If the job never starts, the device can't tell us" is true —
  and is precisely why the alert must key on *silence*, not on errors. The
  ledger knows who *should* report (paying subscribers — enumerable
  server-side via App Store Server Notifications / the subscription-status
  API with zero device cooperation, per 0061's Move 5) and when (the weekly
  close + the 48h deadline + renewal jitter). An expected row with no
  receipt past the grace line **is** the alert. No push, no server cron over
  user data, no device cooperation required for detection — the device's
  silence is the signal.

- **Two pings make failures triageable, not just visible.** Start ping
  without finish ping = "renewed a key, then vanished" — our bug,
  page-worthy. Neither ping = "device never woke" — a dormant phone,
  uninstall, or a dead install; not fixable by any server design (0062's
  shared worst case). Both pings with `outcome: failed` + a closed-vocabulary
  error code = debuggable, per-user, with the same `telemetryCode` vocabulary
  the pipeline already uses everywhere. This two-stage split is what the
  worker-queue intuition was actually reaching for, and it needs exactly one
  new thing: **a receipt**.

- **The orchestration half of the sketch should be split off and mostly
  declined.** A server cron that *mints keys proactively* inverts the pull
  model for no visibility gain (the device must fetch the key anyway; a push
  cannot safely carry it). A *push wake* is a latency/remediation feature,
  not an observability one — it is 0062's option F, silent pushes are
  explicitly non-guaranteed (2–3/hour budget, "you may receive none at
  all" — Apple), and the runbook's soak-first gate already governs it.
  Tracking and triggering are separable; take the tracking now, gate the
  triggering on data, skip proactive minting entirely.

- **The privacy cost is real, must be priced, and is payable.** A receipt
  route gives the desk, per subscription: week, outcome, closed-vocabulary
  error code, coarse timestamp. That is new metadata joined to payment
  identity — the first usage signal beyond "renewed a key." It is
  structurally incapable of carrying content (same closed-vocabulary
  discipline as `FailureLog`), it sits on the defensible side of the GDPR
  contract-necessity line (availability monitoring of a paid service, per
  EDPB 2/2019), and Signal's own precedent is that a privacy product may
  hold minimal per-account operational metadata (they keep two fields). But
  two published sentences must change before it ships — `privacy.md:137-145`
  promises the pilot id "goes to that one request and nowhere else," and
  `privacy.md:84-86` promises disclosure *before* any new measurement.

- **Recommendation:** build the **delivery ledger** — a `review_receipts`
  table, a `POST /v1/receipt` route, a fire-and-forget-with-retry reporter on
  the device's settle path, and a delinquency query in the existing daily
  cron — behind the paid identity from 0061 (pilot ids make the denominator
  fuzzy; `originalTransactionId` makes it exact). Decline proactive key
  minting. Leave push wake with the runbook's soak gate where 0062 put it.

---

## Current State In The Repository

### Every channel we have, and what each can answer

| Channel | Carries | Identifier | Can answer | Cannot answer |
|---|---|---|---|---|
| Desk ledger (`entitlements.issued_at`, `audit_events`) | key mints/renewals | `original_transaction_id` (or `pilot:<uuid>`) | "which installs woke and *tried* this week" (`WEEKLY_REVIEW_RUNBOOK.md:45-58` heartbeat) | whether anything was produced after the mint (`desk.ts:133-136`) |
| Sentry (app) | `review.week_abandoned` (the vocabulary's only `.error`, `FailureLog.swift:46-51`) + `detail` code | **none** — `event.user = nil`, device id stripped (`CrashReporter.swift:158-175`), sessions off (`:82`) | "how many weeks were abandoned, with what codes" | *whose*; and it fires only if the app runs — and never on success |
| TelemetryDeck | `review.generated` / `review.failed` / `review.skipped_thin`, **zero parameters** (`UsageAnalytics.swift:78-79`) | TelemetryDeck's own hashed default; none of ours (`:61-62`) | aggregate produce/fail ratio | any per-install or per-user question |
| Corpus (`/v1/contribute`) | app×hour×reaches tally | **none, by construction** — separate DB role with `REVOKE` on `entitlements` (`0001_corpus.sql:134-154`), key-set pinned by `TelemetryTests.swift:239-240` | research questions | anything operational — deliberately untouchable for this purpose |
| `ReviewRunLog` (on device) | every attempt: source, outcome, writer, errorCode (`ReviewRunLog.swift:12-40`) | n/a | everything — for the one user, in Diagnostics, if they contact support | anything, from where we sit: it never leaves the device (not even in `BugReport.issueURL`, `BugReport.swift:26-68`) |
| Weekly canary (`review-canary.yml`) | one synthetic pilot loop against production, dead-man's ping on success | n/a | "the production pipeline works for a healthy device" | anything about real users' devices |

Answering the "maybe Sentry already does this" question directly: **partially,
and structurally incapably of the rest.** Sentry today gives an anonymous
count of abandoned weeks with error codes — useful, kept. It cannot be made
per-user without breaking the scrub policy `privacy.md:33-35` advertises, it
never hears about success, and its alerting model only evaluates events that
*arrive* — a stream dropping to zero triggers nothing. The gap is not a
Sentry configuration away.

### What the app sends today, exhaustively

Five network calls exist in the entire app (`ProvisionedKey.swift:146,316`,
`ResearchContribution.swift:111`, `OpenRouterClient.swift:66,250`). On a
successful generation the desk hears **nothing** — the only desk-visible
trace of a review attempt is the key renewal that preceded it, up to ten days
earlier. There is no receipt, ack, or status route on either side
(`server/src/index.ts:81-286` is the full route table).

### What 0061 contributes to the denominator

The anxiety is about *paying* users, and today there are none — the pilot
path's `pilot:<uuid>` rows churn with reinstalls and tell us nothing about
who is owed what. 0061's Move 5 (App Store Server Notifications V2 + the
Get All Subscription Statuses endpoint) makes the expected set — "active
subscribers this week" — computable server-side with zero device
involvement. The ledger's precision is inherited from that work.

```mermaid
flowchart LR
    subgraph today["Today"]
        K["start ping ✅<br/>key renewal, per id<br/>entitlements.issued_at"] --> G["❓ ten days of nothing ❓"]
        G --> S["finish signal ❌<br/>success: silence<br/>failure: Sentry, anonymous"]
    end
```

---

## External Research

### The dead-man's-switch pattern (Healthchecks.io, Cronitor, Dead Man's Snitch)

All three converge on the same primitives, which are exactly the ones this
problem needs:

- **Alert on the missing ping, not the error.** The only pattern that
  catches "the job never started" — the monitor knows the schedule and
  flags silence past **grace**. Healthchecks models it as Up → Late →
  Down with a grace period sized to the job's jitter.
- **Start signals.** Healthchecks' `/start` ping distinguishes "never
  started" from "started and died" — our key renewal already is one.
- **Flap suppression.** Cronitor's `failure_tolerance` /
  `schedule_tolerance` (allow N misses before alerting) — for us: a user
  whose phone sat in a drawer one Sunday is not an incident; two consecutive
  silent weeks from an active subscriber might be.

Sentry's own version, **Sentry Crons**, implements precisely these
primitives (grace period, max runtime, failure/recovery thresholds) — but
it is priced and rate-limited as *one monitor per scheduled job*
($0.78/monitor/month, 6 check-ins/min/monitor), which makes
one-monitor-per-user a non-starter and confirms the shape belongs in our own
ledger where the per-user schedule already lives.

### Push-and-ack, measured

- APNs gives **no per-device delivery feedback API** — the HTTP response
  confirms acceptance by APNs, not arrival; the Push Notifications Console
  shows aggregate metrics and single-message lookups for debugging only.
- Background pushes: `apns-priority: 5` mandatory, "don't try to send more
  than two or three per hour," never delivered after force-quit, degraded by
  Low Power Mode — and Apple staff on the forums: "it is entirely possible
  and appropriate that you may receive none at all."
- The practitioner consensus pattern is exactly what the app already ships:
  push (if any) as opportunistic trigger, `BGTask` as scheduled backup,
  foreground pull as the floor, **client acks as the server's source of
  truth**. The ack is the part we are missing; the push is the part we
  already deferred.
- FCM's BigQuery delivery export is the closest industry analogue to a
  per-message delivery ledger — and notably it, too, is an *ack pipeline*,
  not a delivery guarantee.

### Privacy accounting precedents

- **Signal** — the canonical privacy product — keeps per-account operational
  metadata: its documented subpoena responses contain exactly two fields
  (account creation date, last-connection date). Minimal, enumerated,
  disclosed. A delivery ledger should imitate the *enumerated and disclosed*
  part, not pretend to zero.
- **EDPB Guidelines 2/2019** (Art. 6(1)(b) contract necessity): engagement
  analytics fail the necessity test, but monitoring the **availability of
  the contracted service** is treated as part of providing it. "Did the paid
  weekly review arrive" is an availability question about the one thing the
  subscription buys.
- **Apple/StoreKit**: server notifications + the status API mean the
  *denominator* (who is owed a review) never requires device cooperation —
  the subscription relationship already exists server-side.

---

## Key Findings

### 1. The worker queue's valuable half is a table, not a process

Walk the sketch's four components against what detection actually requires:

| Sketch component | Needed for visibility? | Verdict |
|---|---|---|
| Per-user per-week job rows with outcome + error | **yes — this is the whole feature** | build (the ledger) |
| Cron that *triggers* key generation | no — keys are pulled by the device inside its renewal window, with jitter designed against thundering herds (`ProvisionedKey.swift:111-134`); a pre-minted key still has to be fetched, and minting for devices that never show up burns ledger rows and audit noise | decline |
| Push to wake the device | no for visibility (absence detection needs no wake); *maybe* for latency/remediation | keep behind the runbook's soak gate (`WEEKLY_REVIEW_RUNBOOK.md:201-204`), unchanged from 0062 |
| Device reports success/error back | **yes — the finish ping**; and note the sketch's version only reports after success/failure, so "never started" still needs the absence logic | build (the receipt) |

The queue *machinery* (a runner, states, retries) adds nothing: there is no
server-side work to run. What the anxiety needs is the queue's *bookkeeping*
— expected / started / settled / overdue — and the desk's existing daily
cron (`index.ts:290-311`) is already the scheduler that can sweep it.

### 2. Absence is the only signal that survives every failure mode — including the one that scares you

Enumerate how a paid week can be lost, and what each channel shows:

| Failure | Key renewed? | Receipt? | Sentry? | Ledger verdict |
|---|---|---|---|---|
| Phone dormant / app force-quit all week | no | no | nothing | **missing-start** — flagged by absence alone |
| App uninstalled, subscription still active | no | no | nothing | missing-start (indistinguishable from dormant — see Risks) |
| Woke, renewed, then iOS never granted another wake | yes | no | nothing | **started-not-finished** — the highest-signal alert we can have |
| Woke, generated, model failed 4× past deadline | yes | yes: `failed`+code | `week_abandoned` (anon) | settled-failed, debuggable per user |
| Produced but notification never noticed | yes | yes: `produced` | — | settled-produced (notification observability doesn't exist in any design — APNs gives no delivery feedback either) |
| Empty/thin week | yes | yes: `silent` | — | settled-silent, correctly not an alert |
| Desk unreachable from device | maybe (overlap) | no (retries, then absence) | maybe | flagged — correctly, since OpenRouter is likely equally unreachable |

Every row lands somewhere visible. The device that "never even starts" — the
case the sketch worried a device-reported design can't catch — is caught by
the row it *fails to create*.

### 3. The receipt's shape is already designed — three existing disciplines compose

Nothing about the payload needs inventing:

- **Vocabulary**: `ReviewRun.outcome` (`produced|silent|retry|failed`) and
  `ReviewError.telemetryCode` (`below_floor|missing_key|malformed_response|truncated|upstream_<status>`)
  are the exact closed sets, already incapable of carrying content by
  construction (`ReviewRunLog.swift:9-11` — "there is no place to put
  content, by construction").
- **Identity**: the same credential the key route already uses —
  `originalTransactionId` for paid, pilot id during the pilot — so the
  receipt adds no *new* identifier, only a new use of an existing one
  (which is precisely the sentence `privacy.md:137-145` must be amended
  for).
- **Delivery discipline**: the outbox pattern (`ReviewOutbox`) — a receipt
  is *owed* from the moment a week settles until the desk 202s it; it rides
  the next wake if the first POST fails; it never blocks or delays
  generation. Fire-and-forget with memory.

### 4. The expected set is a StoreKit query, not a device census

"Everybody who's paid" is enumerable from `entitlements` (kept fresh by
0061's Move 5 notifications, reconciled by polling Get All Subscription
Statuses — Apple's own forums recommend the poll as reconciliation since V2
delivery isn't guaranteed-once). The ledger's weekly sweep is then a pure
SQL join: active subscribers × the week's close, minus receipts, past grace.
During the pilot era the same sweep runs with `pilot:%` rows and a softer
interpretation (pilot churn is legitimate), which makes the feature
buildable and testable *now* — but its alerting should only be trusted once
the denominator is real subscribers.

### 5. Timing needs one honest number: the grace line

The close fires at Sunday 18:00 local (`ReviewSchedule.weekly`), the
deadline gives the device 48h (`WeeklyReviewCoordinator.swift:52`), renewal
jitter adds up to 6h, and "local" spans timezones (UTC−12…+14). A receipt
can therefore legitimately arrive until roughly *close + 48h + jitter + the
last timezone* ≈ **Wednesday 12:00 UTC** for a Sunday-evening close. Alerting
before that line is flap; the sweep should run after it (the existing daily
05:00 UTC cron, checking "the week before last completeness" each Thursday,
is the simplest correct cadence). Healthchecks' Up → Late → Down maps
cleanly: settled / inside grace / delinquent.

---

## Options And Tradeoffs

### A. Where the finish ping lands

| Option | Latency to visibility | New identifier use | Cost | Verdict |
|---|---|---|---|---|
| **A1 · Dedicated `POST /v1/receipt`** after settle, outbox-owed retry | minutes–hours after settle | existing id, new route (copy change required) | one route, one table, one client type | **recommended** |
| A2 · Piggyback outcome on the *next* key-renewal body | up to ~7 days (renewal precedes the *next* week's generation) | none beyond today's | smallest possible diff; keeps "one request and nowhere else" literally true | too slow — a lost week surfaces a week late, after a second week is already at risk |
| A3 · Per-user Sentry Crons monitors | minutes | anon id per monitor | $0.78/user/month + 6 check-ins/min/monitor rate limit + monitor-per-user provisioning | priced out by design; validates the shape, wrong substrate |
| A4 · Attach an install id to existing Sentry events | minutes (failures only) | **breaks the published scrub promise** (`privacy.md:33-35`) | — | rejected — and still blind to success and to absence |

### B. What drives the week (the orchestration half)

| Option | Visibility gain | Reliability gain | Cost | Verdict |
|---|---|---|---|---|
| B1 · Status quo: device-pulled key, four wake sources | — (ledger provides it) | — | — | keep |
| B2 · Silent push wake (0062's F) | closes some *missing-start* rows by waking dormant apps | a few hours of latency, sometimes; never guaranteed (force-quit = never) | device token registry = a genuinely new identifier + APNs infra | unchanged: **soak first**, per `WEEKLY_REVIEW_RUNBOOK.md:201-204`. The ledger strengthens the soak — `started-not-finished` and `missing-start` rates become measurable fleet-wide instead of two-device anecdotes |
| B3 · Server cron pre-mints keys | none (mint ≠ delivered ≠ used) | none — device still must fetch; breaks pull-with-jitter; pollutes the heartbeat semantics of `issued_at` | ledger rows for ghosts | **decline** |

### C. How delinquency alerts

| Option | Fit |
|---|---|
| **C1 · Extend the desk's daily cron**: post-grace sweep → summary line + a server-Sentry event when delinquents > 0 (server Sentry is already scrubbed and disclosed, `instrument.ts`) | recommended — zero new services |
| C2 · External dead-man's service per cohort (Healthchecks: one check = "delinquency sweep ran and found zero") | nice second layer later; the canary already establishes the ping-on-success pattern (`review-canary.yml:74-86`) |
| C3 · A dashboard | build only when the count stops being zero; a daily line and an alert are the MVP |

```mermaid
stateDiagram-v2
    [*] --> Expected: close fires for an active subscriber
    Expected --> Started: key renewal seen (start ping — already exists)
    Expected --> MissingStart: grace passes, no renewal, no receipt
    Started --> Settled: receipt arrives — produced | silent | failed(code)
    Started --> StartedNotFinished: grace passes, no receipt
    Settled --> [*]
    MissingStart --> Alert: device never woke — dormant, uninstalled, or dead install
    StartedNotFinished --> Alert: pipeline broke mid-flight — OUR bug, highest priority
    note right of Settled
        failed(code) is visible per-user
        with the same closed vocabulary
        Sentry sees anonymously today
    end note
```

---

## Recommendation

Build the **delivery ledger** — the tracking half of the worker-queue
sketch, none of the orchestration half. Four moves; the first two are the
feature, the third is the alerting, the fourth is the paperwork that must
land *in the same release*.

**Move 1 — the receipt (app).** A `ReviewReceipt` type mirroring
`ReviewRun`'s closed fields; recorded as *owed* whenever the outbox settles a
week (`produced`, `silent`, `failed` — and 0062's `lapsed` when it exists);
POSTed fire-and-forget after settle and retried on subsequent wakes until the
desk 202s. Never blocks generation, never carries content, keyed by the same
credential the key route uses.

**Move 2 — the ledger (desk).** A `review_receipts` table
(`original_transaction_id`, `week`, `outcome`, `error_code?`, `received_on`
— date, not timestamp, matching the corpus's precedent for coarseness),
upsert-idempotent on `(id, week)`. Retention: prune with the daily cron
after ~13 weeks; the ledger is operational, not archival.

**Move 3 — the sweep (desk cron).** After the grace line (close + 48h +
jitter + timezone spread), compute per expected subscriber:
`settled / started-not-finished / missing-start`. Daily summary line gains
the three counts; a server-Sentry event fires when either alert bucket is
non-zero, with the offending (id, week) pairs — server Sentry already
scrubs and is already disclosed. During the pilot era, run it against
`pilot:%` rows but label it advisory; flip to authoritative when 0061's
subscription statuses land.

**Move 4 — the disclosure (same release, not after).**
`privacy.md:137-145`'s "goes to that one request and nowhere else" becomes
"goes to two requests: asking for a key, and reporting whether your review
was written — a status code from a fixed list, never its content." The
server section (`:129-135`) gains the receipt sentence. The in-app
disclosure and `RESEARCH_METHODOLOGY.md` stay untouched (the corpus is not
involved), but `ResearchDisclosureView`'s mirror-rule discipline applies:
copy first, code second. `privacy.md:84-86` promised disclosure before
measurement; honor it literally.

Explicitly declined: **proactive key minting** (B3 — no gain, real
pollution). Explicitly unchanged: **push wake** stays behind the soak gate;
revisit with the ledger's own `missing-start` rate as the fleet-scale soak
data the runbook wanted.

## Example Code

### The receipt, app side (`AttentionMirror/Review/ReviewReceipt.swift`, new)

```swift
/// The finish ping (0063). One tiny POST after a week settles, so the desk's
/// ledger can tell "renewed a key and vanished" from "wrote the week".
///
/// Discipline inherited from ReviewRunLog: every field is a closed-vocabulary
/// code or a week key — there is no place to put content, by construction.
/// Owed-until-acked like the outbox: a failed POST rides the next wake.
struct ReviewReceipt: Codable, Equatable {
    let week: String          // closeKey — "2026-08-09"
    let outcome: String       // ReviewRun.Outcome.rawValue: produced|silent|failed
    let errorCode: String?    // ReviewError.telemetryCode, failed only

    /// Called from the settle paths in WeeklyReviewCoordinator, after the
    /// outbox record is terminal. Enqueue is synchronous and cheap; the send
    /// is fire-and-forget on the next flush.
    static func owe(week: String, outcome: ReviewRun.Outcome, errorCode: String?)

    /// Called beside ensureProvisioned() on every wake: POST anything owed,
    /// drop each receipt only on a 2xx. Never throws into the generation path.
    static func flushOwed(session: URLSession = .shared) async
}
```

### The ledger, desk side

```ts
// server/src/db.ts — the delivery ledger (0063). Coarse on purpose:
// received_on is a DATE, matching the corpus's precedent — the question this
// table answers is "which week settled how", never "when was the user awake".
export const reviewReceipts = pgTable("review_receipts", {
  originalTransactionId: text("original_transaction_id").notNull(),
  week: text("week").notNull(),
  outcome: text("outcome").notNull(),        // produced | silent | failed  (CHECK constraint)
  errorCode: text("error_code"),             // closed vocabulary (CHECK constraint)
  receivedOn: date("received_on").notNull().defaultNow(),
}, (t) => [primaryKey({ columns: [t.originalTransactionId, t.week] })]);
```

```sql
-- The Thursday question, for the week whose grace line has passed:
-- every active subscriber lands in exactly one bucket.
select e.original_transaction_id,
       case
         when r.outcome is not null            then 'settled:' || r.outcome
         when e.issued_at > now() - interval '8 days' then 'started_not_finished'  -- OUR bug
         else                                       'missing_start'               -- device never woke
       end as verdict
from entitlements e
left join review_receipts r
  on r.original_transaction_id = e.original_transaction_id and r.week = $1
where e.expires_at > now();   -- the paid denominator (0061 keeps this fresh)
```

The route is a sibling of `/v1/pilot-key`'s handler shape: validate against
the closed vocabularies (zod `.strict()`, CHECK constraints as the second
fence, exactly as `corpus.ts` does), upsert, 202. Log the id and week only —
never a new logging surface beyond what the key route already establishes.

## Risks And Open Questions

- **`missing-start` conflates dormant, uninstalled, and broken.** An active
  subscriber who uninstalled (but keeps paying) is flagged every week
  forever. Flap suppression helps (alert on *newly* delinquent ids, plus a
  standing count); Apple's status API says "still paying," never "still
  installed." Accept the noise initially; if it drags, the answer is a
  Cronitor-style `schedule_tolerance` (N consecutive silent weeks changes
  the bucket to "presumed dormant"), not more device telemetry.
- **The receipt is honest-user-only**, like the pilot's weekly rule
  (`desk.ts:113-118`). Fine: this is ops observability, not billing — a
  forged receipt games a dashboard nobody but us reads.
- **Clock/timezone edge**: `week` must be the device's `closeKey` verbatim,
  not a desk-computed week, or DST and locale drift will double-count.
  The sweep's grace line must be derived from the *latest* timezone's close,
  and `ReviewScheduleTests`' DST case (`:102`) is the pattern to copy.
- **Privacy optics exceed the technical delta.** Technically this is one
  closed-vocabulary enum per week joined to an id the desk already holds.
  But it is the first time the desk learns anything about *usage* — a
  subscriber's weekly produced/failed rhythm is a (very low-resolution)
  activity trace. The mitigations are enumerated coarseness (date not
  timestamp), short retention (13 weeks), and disclosure-first shipping.
  Decide deliberately whether `silent` outcomes are reported at all —
  omitting them (report only `produced`/`failed`, treat receiptless-but-
  renewed as silent-or-broken) leaks less but muddies the triage buckets;
  this document recommends reporting them, disclosed, because "silent" is
  precisely the honest state the ledger exists to distinguish.
- **Pilot-era semantics are advisory.** Pilot ids churn with reinstalls;
  a `missing-start` pilot row is expected background noise. Do not wire the
  alert to page anyone until the denominator is subscriptions.
- **The receipt route must not become a wedge.** The next tempting field —
  latency, wake source, model used — each has an argument. The `.strict()`
  schema plus a `TelemetryTests`-style key-set pin (the exact discipline of
  `testPilotIdNeverReachesAContribution`, `TelemetryTests.swift:239-240`)
  makes growth a deliberate act with a failing test and a privacy-copy
  change attached, not a drift.

## Implementation Checklist

**Move 1 — the receipt (app)**

- [x] `ReviewReceipt` type: closed fields, owed-queue in UserDefaults beside
      the outbox, `owe()` + `flushOwed()`
- [x] Call `owe()` from every settle path in `WeeklyReviewCoordinator`
      (`produced` :388-397, `silent` :298-331, `failed` :332-343; `lapsed`
      when 0062 Move 2 lands)
- [x] Call `flushOwed()` beside `ensureProvisioned()` in all wake paths
      (background `BackgroundReviewTask.run`, both foreground sites)
- [x] Key-set pin test in `TelemetryTests` style: receipt JSON contains
      exactly `["week","outcome","errorCode"]` + credential, never content
- [x] Retry semantics test: failed POST leaves the receipt owed; 202 drops it;
      duplicate flush is idempotent

**Move 2 — the ledger (desk)**

- [x] `review_receipts` table + migration, CHECK constraints on both
      vocabularies, PK `(original_transaction_id, week)`
- [x] `POST /v1/receipt`: zod `.strict()`, upsert, 202; logs id + week only
- [x] 13-week retention prune in the daily cron
- [x] `server/test/desk.test.ts` coverage: idempotent upsert, vocabulary
      refusal, no new log surface (forbidden-strings pass)

**Move 3 — the sweep**

- [x] Grace-line constant derived from close + deadline + jitter + timezone
      spread, documented in the runbook
- [x] Daily-cron sweep: three buckets per expected subscriber; summary line
      gains `settled/startedNotFinished/missingStart`
- [x] Server-Sentry event on non-zero alert buckets with (id, week) pairs
- [x] Pilot-era advisory labeling; authoritative flip tied to 0061 Move 5
- [ ] Runbook: new section replacing the "desk weekly heartbeat" as the
      primary signal, with the triage table from this doc

**Move 4 — the disclosure (same release)**

- [x] `privacy.md:137-145`: "one request" → the two-request sentence
- [x] `privacy.md` server section: the receipt line (status code from a fixed
      list, never content; kept ~13 weeks)
- [x] Verify the corpus copies need no change (they don't — but re-read the
      three-copy sync rule in CLAUDE.md before shipping)

**Harness**

- [ ] `verify-weekly-review.sh`: after the produced pass, assert one
      `review_receipts` row with `outcome='produced'`; after the failure
      pass, `outcome='failed'` with the right code; forbidden-strings pass
      unchanged
- [ ] Sweep test against the throwaway Postgres: a ledger row with no receipt
      lands in the right bucket on both sides of the grace line

## Validation Checklist

- [ ] The Thursday query returns exactly one bucket per active id, and a
      seeded "renewed but silent" install lands in `started_not_finished`
- [ ] A device that never wakes produces `missing_start` with **zero** device
      cooperation — the anxiety case, detected by absence
- [ ] A failed week is visible per-user at the desk with the same code Sentry
      shows anonymously
- [ ] Receipt POST failure never delays or blocks generation (robustness
      suite addition), and the owed receipt survives relaunch
- [ ] Key-set pin test fails if anyone adds a field to the receipt
- [ ] `privacy.md` ships in the same release as the route; the "one request
      and nowhere else" sentence is gone from the live site before the first
      receipt is accepted
- [ ] Daily summary shows the three counts; a seeded delinquent fires the
      server-Sentry alert once, not daily-forever (flap suppression)
- [ ] `verify-weekly-review.sh` and the canary still pass; `MigrationTests`
      untouched (no SwiftData change — the owed queue is UserDefaults)

## References

**Repository**

- `server/src/desk.ts:133-136` (issued_at as the only per-week signal) ·
  `server/src/db.ts` · `server/src/index.ts:290-311` (daily cron) ·
  `server/src/corpus.ts` (coarseness + unjoinability precedents)
- `AttentionMirror/Core/FailureLog.swift` · `CrashReporter.swift:158-175`
  (the scrub) · `UsageAnalytics.swift:61-79` (no identifiers, no parameters)
- `AttentionMirror/Wrapped/ReviewRunLog.swift` (the on-device receipt this
  design exports one row of) · `ReviewOutbox.swift` (the owed-until-done
  pattern) · `WeeklyReviewCoordinator.swift:388-397` (the settle paths)
- `docs/WEEKLY_REVIEW_RUNBOOK.md:37-65` (today's signal table + heartbeat) ·
  `site/src/pages/privacy.md:84-86,129-145` (the sentences that must move
  first)
- Explorations: 0062 (the architecture verdict this builds on) · 0061,
  musing-yalow worktree (paid identity + ASSN V2, the denominator) · 0056
  (the run log and the no-template floor) · 0052 (the unjoinability bar)

**External**

- [Healthchecks.io — monitoring cron jobs](https://healthchecks.io/docs/monitoring_cron_jobs/) ·
  [configuring checks (grace, start signals)](https://healthchecks.io/docs/configuring_checks/) ·
  [Cronitor — tolerance & surge protection](https://cronitor.io/docs/cron-job-monitoring) ·
  [Dead Man's Snitch](https://deadmanssnitch.com/docs/faq)
- [Sentry — alert types (event-driven only)](https://docs.sentry.io/product/alerts/alert-types/) ·
  [Sentry Crons](https://docs.sentry.io/product/monitors-and-alerts/monitors/crons/job-monitoring/) ·
  [Crons pricing ($0.78/monitor)](https://sentry.zendesk.com/hc/en-us/articles/23058282687259-How-does-the-pricing-for-Crons-work) ·
  [mobile privacy guidance](https://docs.sentry.io/security-legal-pii/security/mobile-privacy/)
- [Apple — pushing background updates (2–3/hour)](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app) ·
  [forums: background pushes never guaranteed](https://developer.apple.com/forums/thread/721026) ·
  [APNs push metrics console (no per-device feedback API)](https://developer.apple.com/documentation/usernotifications/viewing-the-status-of-push-notifications-using-metrics-and-apns)
- [FCM — understanding message delivery (BigQuery export)](https://firebase.google.com/docs/cloud-messaging/understand-delivery)
- [App Store Server Notifications V2](https://developer.apple.com/documentation/appstoreservernotifications) ·
  [App Store Server API — Get All Subscription Statuses](https://developer.apple.com/documentation/appstoreserverapi)
- [Signal — government requests (two fields)](https://signal.org/bigbrother/) ·
  [EDPB Guidelines 2/2019 on Art. 6(1)(b)](https://www.edpb.europa.eu/sites/default/files/files/file1/edpb_guidelines-art_6-1-b-adopted_after_public_consultation_en.pdf) ·
  [Apple — device analytics & differential privacy](https://www.apple.com/legal/privacy/data/en/device-analytics/)
