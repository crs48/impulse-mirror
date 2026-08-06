# Where The Cron Lives: On-Device Pipeline vs Worker Queue

## Problem Statement

The weekly review runs entirely on the phone. A small server (the desk) checks
that the user has paid and mints a short-lived, spend-capped OpenRouter key;
the device then sends its own data directly to a zero-data-retention endpoint
and stores the result locally. No server we run ever holds the user's words.

The cost of that shape is that the *scheduler* lives on ten thousand phones
instead of one server. There is no worker queue we can watch, no cron we can
restart, no dashboard row per user. Every reliability property has to be
engineered into an environment — iOS background execution — that Apple
explicitly describes as opportunistic and discretionary. The question this
document answers:

> Is the on-device pipeline the right trade against a classic server-side
> worker queue (or anything in between), weighing reliability, simplicity,
> maintainability, testability, and privacy? Maybe we change, maybe we don't —
> but the decision should be made once, on the record, with the alternatives
> priced.

This is a sibling of *0061 — The Paid Loop: StoreKit To Notification* (on the
`claude/0061-the-paid-loop-storekit-to-notification` branch, not yet merged),
which designs the purchase-to-notification harness on top of whatever
architecture this document settles. It assumes 0053 (pilot mode), 0056
(proving the review arrives), and 0054 (the flat data model).

## Executive Summary

- **The framing "worker queue vs on-device cron" undersells what would move.**
  A server-side worker queue does not just relocate the scheduler — it
  relocates the *data*. The digest is built from SwiftData on the device
  (`RealWeekDigest.build`, called at `WeeklyReviewCoordinator.swift:287`); a
  server that generates reviews must first receive the week's reaches and
  reflections, every week, for every user. That single fact converts the
  question from "where does the cron run?" to "does the user's inner monologue
  transit our infrastructure?" — and three published privacy copies, the App
  Store positioning, and `privacy.md:200-202` ("we never receive the words you
  write or speak") all answer no.

- **"Ephemeral processing" on our server is a policy promise, not a property.**
  External research is unambiguous: process-then-delete claims (Day One's AI
  carve-out from its own E2EE, enterprise ZDR contracts) are contractual and
  unverifiable by clients. The only server-side designs that restore a
  *verifiable* claim are PCC-class: attested TEEs, no privileged access,
  third-party OHTTP relays for IP-blinding — the stack Apple built for Private
  Cloud Compute and Meta built for WhatsApp Private Processing. That is the
  real price of "just run it on a server properly," and it is wildly
  disproportionate for one weekly report.

- **The reliability gap is smaller than it feels, and it is measured in hours,
  not weeks.** The pipeline already treats background execution as a latency
  optimisation, not the guarantee (`WeeklyReviewCoordinator.swift:24-26`):
  four redundant wake sources, any one of which alone settles the week
  (`PipelineRobustnessTests.swift:192`), an outbox that collapses ten launches
  during an outage into one request (`ReviewOutbox.swift:86-94`), a
  process-scoped circuit breaker, a 48-hour give-up deadline, a dead-letter
  queue with a user-visible retry, and three loud channels when a week is
  abandoned. The *unfixable* residual is: a user who does not open the app
  within the backfill window gets no review — and a server queue can't fix
  that either, because the report's inputs are on the phone.

- **The current design is also the more testable one, which is not the
  intuition.** A server cron is trivially testable *in isolation* — but the
  loop that matters spans purchase → key → digest → model → disk →
  notification, and the repo already exercises that loop deterministically:
  injected clocks everywhere, a fake provider with a control plane
  (`server/test/fake-openrouter.ts`), a real-app e2e harness in CI
  (`scripts/verify-weekly-review.sh`, nine assertions), a weekly production
  canary with a dead-man's switch (`review-canary.yml`). A fleet-shaped server
  queue would add the genuinely hard-to-test parts — per-user schedules,
  timezones, delivery push, retry storms — while the client display path would
  still need all its existing tests.

- **Recommendation: keep the architecture; spend the effort on the residuals.**
  Verdict first, then the work: (1) fix the three stale artifacts the research
  surfaced (a `privacy.md` claim describing a template floor that 0056
  removed, a stale backoff comment, the testing cadence still active);
  (2) run the runbook's soak protocol *before* any wake-architecture change —
  the decision gate for a server-sent silent push is already written down
  (`docs/WEEKLY_REVIEW_RUNBOOK.md:201-204`) and it starts with data we don't
  have; (3) widen the backfill window from 4 closes, which under `.weekly` is
  a month but was sized when closes were weeks, and give an out-of-window week
  an honest absence marker; (4) put OHTTP-style IP-blinding and on-device
  models on the roadmap as privacy *upgrades* to this architecture, not
  alternatives to it.

---

## Current State In The Repository

### The pipeline, end to end

```mermaid
sequenceDiagram
    autonumber
    participant iOS as iOS (scheduler of last resort)
    participant App as App (device)
    participant Desk as Desk (Railway)
    participant OR as OpenRouter (ZDR endpoint)

    Note over App: wake: BGProcessing · BGAppRefresh ·<br/>launch .task · scenePhase .active
    iOS-->>App: maybe, at earliestBeginDate = nextClose
    App->>App: outbox.mayAttempt? breaker closed? week owed?
    App->>Desk: POST /v1/pilot-key (renewal window only)
    Desk->>OR: create key (limit $0.05, expires +10d)
    Desk-->>App: { key, model, models[], expiresAt }
    App->>App: RealWeekDigest.build — data never leaves SwiftData until here
    App->>OR: chat/completions (data_collection: deny, zdr: true)
    OR-->>App: review JSON
    App->>App: CardDeck.build → ReviewStore.save → outbox.settle(.produced)
    App->>App: local notification "Your week is ready"
    App-->>Desk: POST /v1/contribute (tally only, unauthenticated, unjoinable)
```

### The reliability machinery, layer by layer

The design's stance is stated in one line: the background pre-warm is "a
latency optimisation, not the guarantee"
(`AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:24-26`). Everything
below is arranged around that.

| Layer | Mechanism | Where |
|---|---|---|
| Wake redundancy | `BGProcessingTask` + `BGAppRefreshTask` armed for `nextClose`, plus launch `.task`, plus `scenePhase → .active` | `BackgroundReviewTask.swift:24-70`, `TargetsListView.swift:106-135` |
| Missed weeks | `owedCloses` backfills up to 4 closes, oldest first so `lastHeadline` chains | `WeeklyReviewCoordinator.swift:60,77-89,240-248` |
| Request collapsing | `outbox.mayAttempt` — exponential backoff 1h/2h/4h → cap 6h; "ten launches during an outage into one request" | `ReviewOutbox.swift:86-118` |
| Burst bounding | `ProviderBreaker` — 3 consecutive transport failures open it; counts only `.upstream`/`.truncated`, never our own bugs | `ProviderBreaker.swift:18-39` |
| Give-up line | `deadlineHours = 48`; past it, `.retry` hardens to `.failed` | `WeeklyReviewCoordinator.swift:39-52` |
| Dead letters | `.failed` is terminal-until-user-retry; Diagnostics shows a closed-vocabulary reason and a Try Again button | `ReviewOutbox.swift:14-30`, `WeeklyReviewStatus.swift:23-81`, `DiagnosticsView.swift:31-37` |
| Loudness | abandonment fires the vocabulary's only `.error` (Sentry), an analytics event, and an os_log error | `WeeklyReviewCoordinator.swift:332-343` |
| Key resilience | 3-day desk-side overlap; renewal failures ride it; 401 invalidates; in-memory memo survives locked-Keychain wakes; per-install jitter spreads the herd | `ProvisionedKey.swift:64-138,188-211`, `server/src/desk.ts:71-78,142-146` |
| Provider death | keys expire in 10 days *at the provider* — "the key dies on schedule even if this desk, its database, and its prune cron are all down" | `server/src/openrouter.ts:80-86` |

Two properties worth naming because they are choices, not accidents:

- **There is no template floor.** Writer precedence is PCC → provisioned →
  *nothing* (`ReviewWriterResolver.swift:9-13`); a week that cannot be written
  by a real model fails honestly rather than shipping filler, and
  `PipelineRobustnessTests.testNoPathProducesATemplateWrittenWeek` pins it.
- **Silence is not failure.** An empty or below-floor week settles `.silent`
  and "must never reach the error stream" (`ReviewOutbox.swift:26-28`) — the
  error channel stays meaningful because it only ever means abandonment.

### What our server can see, structurally

The desk has **no route** through which a digest, reflection, or review can
pass (`server/src/index.ts:16-18`: "review content flows device → OpenRouter
directly and never touches this server"). The corpus route logs nothing about
requests — no IP, no body, not even on error (`index.ts:238-241`) — and the
corpus schema has no column joinable to `entitlements`
(`server/src/corpus.ts:8-16`). Log redaction is `remove: true` and
test-asserted (`server/src/log.ts:5-22`). This is the invariant a worker queue
would spend.

### What is already known to be stale (found during this research)

1. **`privacy.md:155-156` promises a fallback that no longer exists** — "the
   app writes your review on your device instead" describes the template floor
   0056 removed. The same stale claim lives in code comments at
   `OpenRouterClient.swift:116-121`, `:213-214`, and
   `AttentionMirrorApp.swift:149-151`.
2. **`ReviewOutbox.swift:62-63`** justifies the 6h backoff cap "against the
   fifteen-hour deadline"; the deadline has been 48h since the raise at
   `WeeklyReviewCoordinator.swift:39-52`.
3. **`ReviewSchedule.active = .twiceDaily`** (`ReviewSchedule.swift:44`) — the
   testing cadence, with its own "set this back before shipping" comment.

---

## External Research

### OpenRouter ZDR: what the trust actually rests on

- ZDR is a **routing restriction plus policy**, not a technical guarantee.
  Enabling `zdr: true` routes only to endpoints flagged zero-retention;
  `data_collection: "deny"` excludes endpoints that store or train. OpenRouter
  maintains these flags partly by provider declaration and partly by
  negotiated agreements, and where a policy can't be ascertained it
  conservatively assumes retention. ([docs](https://openrouter.ai/docs/guides/features/zdr))
- OpenRouter itself does not retain prompts unless the account opts into
  logging, but **request metadata is retained by default** (tokens, latency,
  model — and the device's IP is in ordinary traffic data). ([privacy](https://openrouter.ai/privacy), [provider logging](https://openrouter.ai/docs/guides/privacy/provider-logging))
- Caveats: in-memory prompt caching does not disqualify an endpoint from ZDR;
  ZDR routing does not cover plugins/tools like web search (we use none).
- Upstream context: true ZDR at Anthropic/OpenAI is a negotiated enterprise
  posture, and even then safety-classifier outputs may be retained
  ([Anthropic](https://privacy.claude.com/en/articles/8956058)).

The honest sentence for our threat model: **the device sends plaintext to the
provider, and the retention claim is enforced by contract and reputation, not
by cryptography.** The app already does everything a client can do — the
relaxation ladder's last rung deliberately refuses to drop `data_collection`
and `zdr` even to rescue a failing request (`OpenRouterClient.swift:207-218`).
The only ways to *strengthen* it are IP-blinding (OHTTP) and attested compute
— both covered under Options.

### iOS background execution: best-effort by design

- Apple (WWDC25, "Finish tasks in the background"): background runtime is
  "opportunistic, often discretionary, and tightly managed." No schedule
  guarantees exist, deliberately.
- The seven factors gating launches (WWDC20): critically-low battery, Low
  Power Mode, app-usage patterns, the Background App Refresh toggle, system
  budgets, rate limiting, airplane mode. **Usage-predictive scheduling** is
  the sharp one for us: a rarely-opened app gets little or no refresh time —
  and a weekly-report app is by construction rarely opened.
- Force-quit blocks refresh tasks; `BGProcessingTask` surviving force-quit is
  an *undocumented implementation detail* per Apple DTS ("changed in the past
  and will likely change again", [forum 793189](https://developer.apple.com/forums/thread/793189)).
- No credible public statistics on BGTask fire rates exist — which is exactly
  why the runbook's soak protocol (`WEEKLY_REVIEW_RUNBOOK.md:172-204`)
  proposes measuring our own, with the `ReviewRunLog.source` column built for
  the question.
- iOS 26's `BGContinuedProcessingTask` fits "generate now while I watch," not
  unattended weekly work.

Conclusion the design already embodies: **never build on background execution
as a floor.** The floor is the foreground; background is the pre-warm.

### What "private server-side compute" costs, per the people who built it

- **Apple Private Cloud Compute**: stateless computation, no privileged
  runtime access, non-targetability via third-party OHTTP relays, and client
  verification of a signed attestation against a public transparency log —
  five requirements, an entire security architecture, and still critiqued
  (Trail of Bits: "not without flaws"; Matthew Green: "building trustworthy
  computers is literally the hardest problem in computer security").
- **WhatsApp Private Processing** (Meta, 2025): device → Fastly OHTTP relay
  (hides IP from Meta) → gateway → AMD SEV-SNP CVMs with confidential-mode
  GPUs, RA-TLS from device to enclave, anonymous credentials. This is the
  going rate for "your data transits our servers but we provably can't read
  it."
- **The cheap version is weak**: Day One — an E2EE journal — carves its AI
  features *out* of E2EE ("temporarily not end-to-end encrypted while being
  processed"), a live example of how "process-then-delete" reads next to a
  real cryptographic claim. The academic treatment (Knodel et al., arXiv
  2412.20231) is blunt: if a third-party model must read plaintext, E2EE
  cannot save you; the industry answer is attestation, or keeping the data on
  the endpoint.
- **Category pattern**: privacy-marketed products keep generation
  client-initiated (Apple Journal on-device; Day One per user action; PCC and
  Private Processing both request-initiated with no server-side standing jobs
  over user data). Server-cron digests appear in products that already hold
  plaintext server-side. Rewind's "never leaves your Mac" → Limitless cloud
  pivot → Meta acquisition is the cautionary tale about how durable the
  marketing claim is once the data moves.

### RFC 9458 (Oblivious HTTP), for later

The exact split we would want — "the gateway never sees the client's IP; the
relay never sees plaintext" — with production relays run by Cloudflare and
Fastly. Two caveats: the *target* must operate a gateway (we cannot
unilaterally wrap OpenRouter), and streaming responses need the chunked-OHTTP
draft (we don't stream — `max_tokens: 8_000`, single JSON body — so this one
doesn't bite us).

---

## Key Findings

### 1. The worker queue moves the data, not just the work

This is the finding everything else hangs on. The digest is assembled from
SwiftData at generation time on the device; a server-side generator needs that
digest first. So the honest comparison is not

> on-device cron *vs* server cron

but

> on-device cron *vs* (weekly upload of every user's reaches and reflections
> + server cron + delivery channel + retention/deletion policy + breach
> surface + the rewrite of `privacy.md` §3, the disclosure view, and
> `RESEARCH_METHODOLOGY.md`, which currently promise the opposite in three
> voices)

The one-sentence product claim — "we never receive what you reflect on"
(`privacy.md:14-17`) — is load-bearing for a journaling app about attention.
It is also *simple to state and audit* precisely because it is structural: the
desk has no route that accepts content. "We receive it but delete it after
processing" is longer, weaker, and unverifiable, and the external research
shows the market reads it that way.

### 2. The complexity is real, but it is already paid for — and it is the honest kind

The instinct behind "a worker queue would be simpler" deserves a fair
accounting. What the on-device shape costs:

- ~9 Swift files of orchestration (coordinator, outbox, breaker, schedule,
  announce, run log, background task, resolver, provisioned key)
- the iOS background-execution appeasement (arming, re-arming, expiration
  handlers, locked-Keychain workarounds)
- a fleet you cannot inspect — diagnosis is Sentry codes, the run log, and
  the runbook's taxonomy, never a `SELECT * FROM jobs WHERE state='failed'`

What the server queue costs *instead* (not additionally — but instead of
almost none of it):

- an upload endpoint, schema, and storage for the most sensitive data in the
  product; encryption at rest; deletion jobs; GDPR/CCPA machinery
- per-user schedule state, timezone handling, retry/backoff — the same outbox
  logic, relocated, plus fleet-scale failure modes (thundering herds, queue
  poisoning) the current design cannot have by construction
- a delivery channel: either remote push with payload limits and a device
  token per install (a new identifier `privacy.md` would have to disclose), or
  polling — which reintroduces the on-device wake problem you were trying to
  escape
- the client still needs: display, storage, notification handling, and most
  of its current tests

The orchestration complexity does not disappear; it moves, grows a data
custody problem, and loses its best property — that *every failure is bounded
to one user's device and one $0.05 key*. A bug in the current pipeline
wastes a wake; a bug in a worker queue at fleet scale is an incident.

Meanwhile the on-device machinery is done, small, and heavily pinned: the
robustness suite asserts the collapsing, the breaker, the DLQ, the no-template
invariant, and that each wake source *alone* settles the week. Complexity that
is built, tested, and stable is maintenance, not risk.

### 3. The residual reliability gap is bounded — and shared by both architectures

Enumerate what actually goes wrong per architecture:

| Failure | On-device pipeline (today) | Server worker queue |
|---|---|---|
| Provider outage on close day | retry with backoff, 48h deadline, then honest `.failed` + user retry | same retries server-side; same eventual failure |
| Phone off / app unopened past backfill | **review permanently absent** (silently — see finding 4) | review generated… from data the phone never uploaded. **Same loss**, unless uploads are continuous |
| iOS declines background time | review is late until next foreground; notification arrives late | report is ready server-side, push arrives on time — **the one genuine win: hours of latency** |
| Force-quit | refresh wakes blocked; processing wake undocumented; foreground floor holds | push still arrives |
| Bug in pipeline logic | one device, one wake, one $0.05 key | fleet-wide incident |
| Desk down for a day | renewals ride the 3-day key overlap; generation unaffected if keyed | queue stalls for everyone at once |
| Silent data loss visibility | Sentry gets the vocabulary's only `.error` per abandoned week | queue metrics (better observability, honestly) |

Read the column carefully: the worker queue's *only* clean win is
**notification latency when iOS declines background time** — the report waits
server-side and a push announces it. Everything else is a wash or worse, and
the biggest user-visible loss (unopened phone past the window) is shared,
because the queue can only process data the device has uploaded.

And there is already a cheaper fix for the latency win on the books: the
runbook's F2 option — a server-sent *silent push* as a fifth wake source —
with an explicit decision gate: run the two-Sunday soak, and "if `background`
wins most Sundays… don't ship it; if it almost never wins, revisit. Until
there is data, the answer is no" (`WEEKLY_REVIEW_RUNBOOK.md:201-204`). That
gate was written for exactly this conversation.

### 4. The one honest hole: weeks outside the backfill window vanish without a trace

`backfillCloses = 4` was sized in *closes*, and under `.weekly` four closes is
a month — reasonable. But a week that falls outside the window is never
written and **nothing marks it**: no outbox record, no Diagnostics line, no
"this week was missed." `PipelineRobustnessTests.testFiveWeeksAwayLosesOnlyTheFifth`
pins the boundary, so the behaviour is intended — but the *silence* is a gap
in a product whose failure philosophy is otherwise "fail loudly or settle
honestly." A user back from a six-week trip sees weeks 5 and 6, and weeks 1–4
simply do not exist. This is fixable entirely on-device and is in the
recommendation.

### 5. Testability favours the current shape once you test the loop, not the box

A server cron wins the unit-test comparison: one process, one clock, one
database. But the deliverable is the *loop* — paid user's device ends the week
with a review on disk and a notification — and the repo's harness already
tests that loop with real components: real Postgres, real desk, fake provider
with a clock-advance/revoke/fail control plane, real app in a simulator, nine
ordered assertions including "no template week" and "no secrets in the desk
log." The weekly canary then tests the *production* half-loop with a
dead-man's switch. 0061 extends the same harness to the purchase.

A worker-queue version of that harness must simulate the part that is
genuinely hard: fleets of devices uploading at scattered times, per-user
schedule rows, push delivery, and the client's rendering of a server-produced
artifact — while every existing client test survives because the client still
does everything except call the model. Net: more moving surface under test,
less of it deterministic.

The one testing pain the on-device shape keeps is *time*: you cannot fast-
forward a phone's week. The repo's answer is injected `now:` on every
coordinator entry point, `ReviewSchedule` as a swappable `var`, and the
harness's `/__control/advance` — plus 0061's `SKTestSession.timeRate` for the
subscription clock. The pain is real but paid.

---

## Options And Tradeoffs

```mermaid
flowchart TB
    subgraph A["A · Today: on-device pipeline"]
        A1[Device: data + cron + call] -->|"content"| A2[OpenRouter ZDR]
        A3[Desk: payment → key] -.->|"never sees content"| A1
    end
    subgraph B["B · Server worker queue"]
        B1[Device uploads week] -->|"content"| B2[Our server: store + cron + call]
        B2 -->|"content"| B3[OpenRouter]
        B2 -->|push| B1
    end
    subgraph C["C · Ephemeral relay"]
        C1[Device: data + cron] -->|"content, not stored (promise)"| C2[Our server: proxy]
        C2 -->|"content"| C3[OpenRouter]
    end
    subgraph D["D · Attested compute (PCC-class)"]
        D1[Device] -->|"content via OHTTP relay"| D2[TEE: attested, stateless]
    end
    subgraph E["E · A + OHTTP relay"]
        E1[Device: data + cron] -->|"content, IP hidden"| E2[Relay] --> E3[Gateway + OpenRouter]
    end
    classDef bad fill:#fee,stroke:#c00
    classDef good fill:#efe,stroke:#080
    class B2,C2 bad
    class A1,D2,E2 good
```

| | A · Today | B · Worker queue | C · Ephemeral relay | D · PCC-class | E · A + OHTTP | F · A + silent-push wake | G · On-device model |
|---|---|---|---|---|---|---|---|
| Server sees content | **never (structural)** | yes, stored | yes, in transit | yes, but attested-unreadable | never | never | never (no network at all) |
| Privacy claim survives as written | ✅ | ❌ rewrite all three copies | ❌ weakened | ✅-ish, new copy | ✅ stronger (IP too) | ⚠️ new identifier (device token) | ✅ strongest |
| Fixes late-notification | ❌ | ✅ | ❌ | ✅ | ❌ | ✅ (a few hours) | ✅ (no call to wait on) |
| Fixes unopened-phone loss | ❌ | ❌ (data never uploaded) | ❌ | ❌ | ❌ | partial (wakes the app) | ❌ |
| New infrastructure | none | queue, storage, push, deletion, compliance | proxy + key custody | TEEs, attestation, relay contracts | gateway (+ relay partner) | APNs + token registry + desk route | none (OS provides) |
| Blast radius of a bug | one device, $0.05 | fleet | fleet (transit) | fleet | one device | one device | one device |
| E2E testability | built, in CI | fleet simulation needed | harness + proxy | attestation mocking | harness + gateway | harness + `simctl push` (already prior art in 0061) | simulator-only limits |
| Marginal cost | $0 | server + storage + push | server | very high | relay/gateway fees | APNs ≈ $0 | $0 |

**B — the classic worker queue** is the option the question asked about, and
it loses on its own terms: it does not fix the shared worst-case (unopened
phone), its one clean win (notification latency) is purchasable for a device
token via F, and it spends the product's structural privacy claim to get
there. Reject.

**C — ephemeral relay** ("device still schedules, but our server proxies the
model call and holds the OpenRouter account") is worth naming because it
deletes the entire key-provisioning machinery — no minting, no renewal window,
no overlap, no Keychain choreography. But it converts "never sees content"
into "sees content, promises not to look," the weakest position in the
external research, for a refactor that removes already-working code. Reject.

**D — PCC-class attested compute** is the only server-side design that keeps a
verifiable claim, and the WhatsApp write-up is the bill of materials:
TEE-capable GPU instances, remote attestation wired into the client, an OHTTP
relay contract, anonymous credentials. For a single weekly completion per
user, this is a security-engineering program, not a feature. Revisit only if
the product ever needs *continuous* server-side inference. Reject for now.

**E — OHTTP in front of the provider call** is not an alternative but an
upgrade to A: it removes the one identifier OpenRouter currently gets (the
device IP). It requires a gateway (a Cloudflare Worker terminating OHTTP and
forwarding to OpenRouter — note the gateway operator then sees content, so it
must be run by *a party who isn't us* or the claim collapses into C). Genuine,
incremental, deferrable. Keep on the roadmap behind measured demand.

**F — silent push as a fifth wake source** is A plus the latency fix. Costs a
device token at the desk (a new per-install identifier `privacy.md` must
disclose) and delivers a throttled, non-guaranteed nudge (~2–3/hour class,
worse in Low Power Mode). The runbook already contains its decision procedure;
the only correct next step is the soak, not the feature.

**G — on-device generation** (Apple Foundation Models / the `PCC` slot that
already sits *first* in writer precedence, `ReviewWriterResolver.swift:9-13`)
is the long game: no key, no desk call, no network, no latency, works in
airplane mode. Quality for long-form synthesis is the open question, and the
resolver's ordering means the moment an on-device writer exists and passes
`ReviewLint`, it wins automatically on capable hardware. This is the
architecture's stated direction, and it only makes sense *from* A — a worker
queue would be a step away from it.

---

## Recommendation

**Keep the on-device pipeline. Close the residuals. Measure before adding
wake sources.** The current design sits on the efficient frontier: every
alternative either spends the structural privacy claim for marginal
reliability (B, C), buys reliability at absurd cost (D), or is an incremental
upgrade *to* the current design rather than a replacement (E, F, G).

Concretely, in order:

**Move 1 — truth repairs (an afternoon).** Fix `privacy.md:155-156` to
describe the honest behaviour (no provider → the week fails visibly, retry in
Diagnostics), and sweep the matching stale comments
(`OpenRouterClient.swift:116-121`, `:213-214`, `AttentionMirrorApp.swift:149-151`).
Update `ReviewOutbox.swift:62-63`'s deadline rationale to 48h. These are
privacy-copy and comment fixes, but the privacy one matters: the published
copy currently promises a fallback that would *weaken* privacy if it existed,
and doesn't.

**Move 2 — the absence marker (small).** When `owedCloses` drops closes older
than the window, record them in the outbox as a new terminal state (`.lapsed`
or similar) so `WeeklyReviewStatus` can say "3 weeks passed while the app was
away; they weren't written" instead of nothing. Consider raising
`backfillCloses` once `.weekly` is restored — 4 *weekly* closes is a month and
probably right, but the constant should say why in weeks, not closes.

**Move 3 — the soak, exactly as the runbook specifies.** Two consecutive real
Sundays, ≥2 devices, `.weekly` cadence, recording the producing run's
`source`, hours-to-notification, and hours-to-first-open. This is the
prerequisite the runbook demands for the F decision and it doubles as the
first real-world reliability measurement of the whole design. (Note the
runbook's own warning: the twice-daily cadence flatters the foreground path —
the soak is only valid under `.weekly`.)

**Move 4 — decide F with the data.** If backgrounds rarely win and
notifications are late by hours that users notice, ship the silent-push wake
with its device-token disclosure. If foregrounds carry it, write the decision
down and close the question.

**Move 5 — roadmap entries, not work:** OHTTP gateway (E) as a privacy
upgrade once there's a partner-run relay story; on-device writer (G) as
model quality allows. Proceed with 0061's paid-loop moves independently —
nothing here changes them, and its harness is where Move 3's cadence
manipulation lives.

```mermaid
flowchart LR
    M1[Move 1<br/>truth repairs] --> M2[Move 2<br/>absence marker]
    M2 --> M3[Move 3<br/>two-Sunday soak<br/>under .weekly]
    M3 -->|backgrounds rarely win<br/>+ users notice| F[ship silent-push wake]
    M3 -->|foregrounds carry it| K[write it down, close the question]
    M3 -.-> R[roadmap: OHTTP · on-device writer]
```

## Risks And Open Questions

- **ZDR trust is contractual, and we say so nowhere user-visible.** The app
  does everything technically possible (`zdr: true`, `data_collection:
  "deny"`, a relaxation ladder that refuses to drop them), but the claim's
  foundation is OpenRouter's flags and agreements. `privacy.md` says "zero
  data retention required"; consider one sentence acknowledging it is a
  provider commitment, not encryption — over-claiming is the category's
  besetting sin (see Rewind).
- **The IP leak is the remaining identifier.** OpenRouter sees the device IP
  with every review. Option E fixes it; until then it is the honest asterisk
  on "the provider learns nothing about who you are."
- **Usage-predictive scheduling may be worse than we think for this app.** A
  weekly-report app trains iOS to expect weekly usage; the OS may grant
  near-zero background time. The soak measures exactly this, but if the answer
  is grim, F stops being optional. Budget for that outcome.
- **`BGProcessingTask` surviving force-quit is undocumented behaviour** and
  Apple DTS says it will change. Nothing in the design *depends* on it (the
  foreground floor holds), but any future reasoning that does would be built
  on sand.
- **The absence marker (Move 2) touches the outbox's persisted vocabulary.**
  A new state must round-trip through the JSON in UserDefaults and the
  bounded-retention sort; old records must decode. It does not touch SwiftData,
  so no `SchemaHistory` stage — but `ReviewStore.load`'s era-detection rules
  are nearby, and the no-remnants policy must not be tripped by a new key.
- **Multi-device is unsolved in *both* architectures** (reviews are per-device
  today; a server queue would face account identity instead). Out of scope,
  but worth knowing the choice here doesn't foreclose it: the corpus-style
  answer would be CloudKit sync of `ReviewStore`, which never touches our
  server either.

## Implementation Checklist

**Move 1 — truth repairs**

- [ ] Rewrite `site/src/pages/privacy.md:155-156` to describe failure-visible
      behaviour instead of the removed template fallback
- [ ] Fix stale floor comments: `OpenRouterClient.swift:116-121`, `:213-214`,
      `AttentionMirrorApp.swift:149-151`
- [ ] Update `ReviewOutbox.swift:62-63` backoff rationale to the 48h deadline
- [ ] (Ship-blocker, tracked in 0061 too) `ReviewSchedule.active` back to
      `.weekly` before release

**Move 2 — absence marker**

- [ ] Add a terminal outbox state for closes dropped from the backfill window
- [ ] Record it in `owedCloses`/`generateIfDue` when a close ages out unwritten
- [ ] Surface it in `WeeklyReviewStatus.describe()` with honest copy (not an
      error — the phone was away; nothing malfunctioned)
- [ ] Prove old persisted outbox JSON still decodes; new state survives the
      bounded-retention sort in `persist()`
- [ ] Revisit `backfillCloses = 4` under `.weekly` and document the unit as
      weeks

**Move 3 — the soak**

- [ ] Run the `WEEKLY_REVIEW_RUNBOOK.md:172-204` protocol: two consecutive
      Sundays, ≥2 devices, `.weekly` cadence, fields as specified
- [ ] Record results in the runbook's table, including Low Power Mode and
      force-quit variants

**Move 4 — the F decision**

- [ ] Apply the runbook's gate (`:201-204`) to the soak data
- [ ] Either: ship silent-push wake (device token at the desk, `privacy.md`
      §-server disclosure, APNs plumbing, `simctl push` harness pass per 0061)
      — or write the "no" down in the runbook with the numbers

**Move 5 — roadmap**

- [ ] File the OHTTP-gateway idea with the partner-run-relay constraint noted
- [ ] File the on-device-writer milestone against the existing PCC-first
      resolver precedence

## Validation Checklist

- [ ] `privacy.md`, the disclosure UI, and `RESEARCH_METHODOLOGY.md` agree
      with each other and with the code about what happens when no ZDR
      provider is available (the three-copy sync rule from CLAUDE.md)
- [ ] `PipelineRobustnessTests` extended: a close aged past the window
      produces the absence record, not silence, and never a generation attempt
- [ ] `WeeklyReviewStatus` renders the absence copy; failed/silent/open copy
      unchanged (existing `WeeklyReviewFailureTests` status cases still pass)
- [ ] Outbox round-trip test: pre-change JSON decodes; a mixed-state list
      persists within bounds with `.failed` and the new state retained
      preferentially
- [ ] `scripts/verify-weekly-review.sh` still passes end to end (no assertion
      in it depends on the absence state, but pass 6's `failed` read must not
      be confused by a neighbouring record)
- [ ] Soak data recorded for two Sundays; the F decision and its rationale
      committed to the runbook
- [ ] The weekly canary and `MigrationTests` still pass — nothing here touches
      SwiftData or the desk contract

## References

**Repository**

- `AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift` ·
  `ReviewOutbox.swift` · `ReviewSchedule.swift` · `ReviewRunLog.swift` ·
  `ReviewAnnounce.swift`
- `AttentionMirror/Review/BackgroundReviewTask.swift` ·
  `ProvisionedKey.swift` · `ReviewWriterResolver.swift` ·
  `OpenRouterClient.swift` · `ProviderBreaker.swift`
- `AttentionMirror/Help/WeeklyReviewStatus.swift` · `DiagnosticsView.swift`
- `server/src/desk.ts` · `index.ts` · `openrouter.ts` · `corpus.ts` · `log.ts`
- `scripts/verify-weekly-review.sh` · `server/test/fake-openrouter.ts` ·
  `.github/workflows/weekly-review-e2e.yml` · `review-canary.yml`
- `docs/WEEKLY_REVIEW_RUNBOOK.md` (soak protocol, F2 gate, failure taxonomy) ·
  `site/src/pages/privacy.md` · `docs/RESEARCH_METHODOLOGY.md`
- Explorations: 0050 (background review + ready push) · 0053 (pilot mode) ·
  0056 (proving the review arrives) · 0061, musing-yalow worktree (the paid
  loop and its harness)

**External**

- [OpenRouter — Zero Data Retention](https://openrouter.ai/docs/guides/features/zdr) ·
  [Provider logging](https://openrouter.ai/docs/guides/privacy/provider-logging) ·
  [Privacy policy](https://openrouter.ai/privacy)
- [Anthropic — Zero Data Retention](https://privacy.claude.com/en/articles/8956058) ·
  [OpenAI — your data](https://developers.openai.com/api/docs/guides/your-data)
- [WWDC25 — Finish tasks in the background](https://developer.apple.com/videos/play/wwdc2025/227/) ·
  [WWDC20 — Background execution demystified](https://nonstrict.eu/wwdcindex/wwdc2020/10063/) ·
  [Apple DTS on force-quit and BGProcessingTask (thread 793189)](https://developer.apple.com/forums/thread/793189) ·
  [BGProcessingTask](https://developer.apple.com/documentation/backgroundtasks/bgprocessingtask)
- [Apple — Private Cloud Compute](https://security.apple.com/blog/private-cloud-compute/) ·
  [Trail of Bits on PCC](https://blog.trailofbits.com/2024/06/14/pcc-bold-step-forward-not-without-flaws/) ·
  [WhatsApp Private Processing](https://engineering.fb.com/2025/04/29/security/whatsapp-private-processing-ai-tools/)
- [RFC 9458 — Oblivious HTTP](https://www.ietf.org/rfc/rfc9458.html) ·
  [Cloudflare Privacy Gateway](https://developers.cloudflare.com/privacy-gateway/) ·
  [chunked OHTTP draft](https://datatracker.ietf.org/doc/draft-ietf-ohai-chunked-ohttp/)
- [Knodel et al. — How To Think About End-To-End Encryption and AI (arXiv 2412.20231)](https://arxiv.org/abs/2412.20231)
- [Day One — AI features & E2EE carve-out](https://dayoneapp.com/guides/ai-features/ai-features/) ·
  [Apple — Journaling Suggestions privacy](https://www.apple.com/legal/privacy/data/en/journaling-suggestions/)
- [AWS Nitro Enclaves LLM sample](https://github.com/aws-samples/aws-nitro-enclaves-llm) ·
  [Azure confidential VMs with H100 GA](https://techcommunity.microsoft.com/blog/azureconfidentialcomputingblog/general-availability-azure-confidential-vms-with-nvidia-h100-tensor-core-gpus/4242644)
