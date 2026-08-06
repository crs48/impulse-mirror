# The Paid Loop: StoreKit To Notification, On A Clock We Control

## Problem Statement

Two questions arrived together, and they turn out to be the same question.

1. **"How do I test the weekly review end to end without waiting a week?"**
   The review pipeline has five stages — wake, renew the key, build the digest,
   call the model, announce — and each one is tested somewhere, but the only
   thing that exercises all five in order is Sunday. (Or, right now, 08:00 and
   14:00 local, because `ReviewSchedule.active` has been left on the twice-daily
   testing cadence.)

2. **"Make it use Apple payments: check the user has paid, mint an API key,
   generate on OpenRouter, push a notification when it's ready."**

The second is not a new architecture. It is *the architecture that was designed
in [0043](0043_%5B_%5D_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md) and half-built in
[0044](0044_%5B_%5D_ENTITLEMENT_SERVER_ON_RAILWAY.md)* — `POST /v1/key` verifies a
StoreKit 2 JWS offline against Apple's committed root CAs and mints a capped
OpenRouter key today, in production, with tests. What never landed is 0043's
"Move 1 — StoreKit (app, no server)". The app has no `import StoreKit` anywhere.
`ProvisionedKey.obtain(jws:)` has never had a caller. The pilot route
(`/v1/pilot-key`, [0053](0053_%5B_%5D_PILOT_MODE_END_TO_END_WEEKLY_REVIEW.md))
exists precisely because that gap made the paid path unrunnable.

So the two questions collapse: **a harness that can buy a subscription on a clock
we control is the same harness that proves the weekly review arrives**, because
the purchase is the first link in the chain and every link after it is already
built. What follows designs that harness, names the code the harness will run
against, and flags the three things in the existing paid path that would break on
first contact with a real subscriber.

## Executive Summary

- **Three of the four things you asked for already exist.** The desk verifies
  Apple JWS (`server/src/apple.ts`, `server/src/desk.ts:24`), mints a
  spend-capped OpenRouter key, and the app generates the review by calling
  OpenRouter directly with that key. A "Your week is ready" notification already
  fires from the produced path (`AttentionMirror/Wrapped/ReviewAnnounce.swift`).
  The gap is StoreKit in the app, and nothing else.

- **There are three clocks, not one**, and the interesting bugs live where they
  disagree: the *review close* clock (`ReviewSchedule`), the *key life* clock (10
  days, provider-enforced), and the *subscription period* clock (Apple's). Today
  the harness can move the first two — `ReviewSchedule.twiceDaily` and
  `scripts/verify-weekly-review.sh`'s `/__control/advance` plus an aged
  `entitlements.issued_at` row. It cannot move the third at all, because there is
  no subscription. StoreKit Test's `SKTestSession.timeRate` is the missing dial.

- **The linchpin for a local harness is `Environment.LOCAL_TESTING`** in
  `@apple/app-store-server-library`: in that environment `SignedDataVerifier`
  skips signature verification, because StoreKit Test signs with a per-machine
  certificate rather than Apple's roots. One extra value on the existing
  `APPLE_ENVIRONMENT` enum lets the **real desk code path** accept a
  StoreKit-Test purchase, so the harness tests `issueKey`, not a stub of it.

- **Three latent bugs in the paid path**, all invisible today because it has
  never run:
  1. `issueKey` mints a key with **no `expires_at`** and returns **no `expiresAt`
     / `models`** — so a paying install would cache an immortal key, assume a
     seven-day life (`ProvisionedKey.store`'s fallback), and re-ask forever.
  2. `issueKey` **deletes the prior key on rotation**. 0056 removed exactly that
     from the pilot path, because a device that renews and then fails to persist
     (a locked-device Keychain write) is left holding nothing.
  3. `issueKey` has **no re-issue rule**, so every renewal attempt mints. The
     pilot's seven-day rule and three-day overlap are the design; the paid path
     never got them.

- **On the push notification: you already have one, and it should stay local.**
  `ReviewAnnounce` posts a `UNNotificationRequest` with a nil trigger from the
  `.produced` branch, after the review is safely on disk. A *remote* push would
  need a device token at the desk — a new per-install identifier that
  `privacy.md` §3 does not describe — to deliver a payload the device already
  holds. A *silent* push as a fifth wake source is defensible but is throttled to
  roughly 2–3/hour with no delivery guarantee, so it cannot replace the
  foreground floor. Recommendation: keep local delivery; close the real gap,
  which is that **no automated test asserts the notification fired**.

- **TestFlight is no longer a fast loop.** Since December 2024, TestFlight
  subscriptions renew once every 24 hours, up to 6 times a week, regardless of
  duration. Sandbox on device still defaults to 1 month = 5 minutes. StoreKit
  Test is instant. Pick the tier by what you are asking.

- **Recommended path — five moves**, in order: (1) StoreKit 2 in the app behind a
  small `Entitlement` type; (2) bring `issueKey` to 0056 parity; (3)
  `APPLE_ENVIRONMENT=LocalTesting` + a `.storekit` config; (4)
  `scripts/verify-paid-loop.sh` — the existing harness with a purchase at the
  front and a notification assertion at the back; (5) App Store Server
  Notifications V2 so a cancellation reaches the desk in minutes rather than in
  up to seventeen days.

---

## Current State In The Repository

### The chain today

```mermaid
sequenceDiagram
    autonumber
    participant App as App (device)
    participant Desk as Desk (Railway)
    participant OR as OpenRouter
    participant UN as UserNotifications

    Note over App: wake: BGProcessing / BGRefresh / foreground / backfill
    App->>App: ReviewWriterResolver.ensureProvisioned()
    alt inside renewal window (last 3 days + jitter)
        App->>Desk: POST /v1/pilot-key { pilotId }
        Note right of Desk: PAID PATH NOT WIRED —<br/>POST /v1/key { jws } exists,<br/>has never been called
        Desk->>OR: POST /api/v1/keys (limit, expires_at)
        OR-->>Desk: { key, hash }
        Desk-->>App: { key, model, models[], expiresAt }
        App->>App: Keychain + UserDefaults
    end
    App->>App: RealWeekDigest.build (on device, never leaves)
    App->>OR: POST /chat/completions (zdr, data_collection: deny)
    OR-->>App: review JSON
    App->>App: CardDeck.build → ReviewStore.save → outbox.settle
    App->>UN: ReviewAnnounce.announce("Your week is ready")
    App->>Desk: POST /v1/contribute (if consented, tally only)
```

### The desk (built, deployed, half-exercised)

| File | What it holds |
|---|---|
| `server/src/apple.ts` | `makeAppleVerifier` — `SignedDataVerifier` over the committed root CAs in `server/certs/`, `enableOnlineChecks: false` |
| `server/src/desk.ts:24` | `issueKey(deps, jws)` — the **paid** path. Verifies, checks `productId`/`expiresDate`, rotates, mints, audits |
| `server/src/desk.ts:119` | `issuePilotKey` — the payment-free stand-in. Ten-day key, seven-day re-issue rule, three-day overlap, `pilot:` prefixed ledger row |
| `server/src/index.ts:97` | `POST /v1/key` and its `/v1/rotate` alias |
| `server/src/index.ts:147` | `POST /v1/pilot-key` — rate limiter, daily cap, workspace read-back, `upstream_unavailable` mapping |
| `server/src/env.ts:30` | `APPLE_ENVIRONMENT: z.enum(["Sandbox", "Production"])` |
| `server/src/env.ts:63` | `PILOT_MODE`, **defaulting to `true`** — explicitly because "there is no paywall to bypass yet" |

`PRODUCT_ID` is already a required variable, and
`scripts/verify-weekly-review.sh` already passes
`PRODUCT_ID=app.attentionmirror.app.pro.monthly`. That is the product id this
document assumes; it is the only one written down anywhere in the repo.

### The app (every link but the first)

| File | Role |
|---|---|
| `AttentionMirror/Review/ProvisionedKey.swift:145` | `obtain(jws:)` — **the caller-less function.** Posts to `/v1/key`, maps 403 → `.missingKey` |
| `AttentionMirror/Review/ProvisionedKey.swift:299` | `obtainPilot` — what actually runs today, with in-flight coalescing |
| `AttentionMirror/Review/ProvisionedKey.swift:116` | `needsRenewal` — the three-day window plus per-install jitter |
| `AttentionMirror/Review/ReviewWriterResolver.swift:71` | `ensureProvisioned` — calls `obtainPilot` unconditionally. **The branch point for a paid build.** |
| `AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift` | the outcome machine: `produced` / `silent` / `retry` / `failed` |
| `AttentionMirror/Wrapped/ReviewOutbox.swift` | the owed-week ledger with backoff — `open`/`produced`/`silent`/`failed` |
| `AttentionMirror/Wrapped/ReviewAnnounce.swift` | the local notification, provisional auth, `NotificationScheduling` already injectable |
| `AttentionMirror/Review/BackgroundReviewTask.swift` | `BGProcessing` + `BGAppRefresh`, armed for `nextClose` |
| `AttentionMirror/Model/Target.swift:14` | `isPro` — 0043's "scaffold, not a system". Still a scaffold. |

`grep -rn "import StoreKit" AttentionMirror` returns nothing. Three doc comments
in `ProvisionedKey.swift` mention StoreKit; no code does.

### What is tested today, and where it stops

```mermaid
flowchart TB
    subgraph T1["Tier 1 — seconds, every PR"]
        A["AttentionMirrorTests<br/>DeskContractTests, KeyRenewalTests,<br/>ReviewAnnounceTests, WeeklyReviewFailureTests"]
        B["server vitest<br/>desk.test.ts, corpus.test.ts,<br/>apple-certs.test.ts"]
    end
    subgraph T2["Tier 2 — ~10 min, path-filtered"]
        C["scripts/verify-weekly-review.sh<br/>real Postgres · real desk ·<br/>fake OpenRouter · real app in a Simulator"]
    end
    subgraph T3["Tier 3 — weekly, live"]
        D["LiveDeskCanaryTests<br/>production desk · real model"]
    end
    A --> C
    B --> C
    C --> D
    E["PURCHASE"]:::gap --> A
    F["NOTIFICATION DELIVERY"]:::gap --> C
    classDef gap fill:#fee,stroke:#c00,stroke-width:2px
```

`scripts/verify-weekly-review.sh` is genuinely excellent prior art and the
harness you are asking for is mostly it. It already:

- boots a throwaway Postgres and runs the **real** `pnpm migrate`
- boots the **real** desk process with `PILOT_MODE` toggled between passes
- boots `server/test/fake-openrouter.ts`, which honours `expires_at` and exposes
  a control plane: `/__control/advance`, `/__control/revoke`, `/__control/fail`,
  `/__control/state`
- builds and drives the **real** app with `simctl launch -previewProvisionedReview
  -deskBaseURL … -openRouterBaseURL …`
- asserts on the app's own container (the stored review's `writer`, the outbox
  state read out of the plist by `scripts/read-outbox-state.py`), on the ledger
  via `psql`, and on the desk log for leaked secrets

Three holes, in order of how much they matter:

1. **No purchase.** The whole thing runs on the pilot route, so `issueKey` — the
   function that will one day protect revenue — is exercised only by vitest with
   a fake verifier.
2. **The notification is never asserted.** `ReviewAnnounceTests` proves the
   *rules* (not when active, not on failure, once per backfill) against a spy.
   Nothing proves the real `UNUserNotificationCenter` path ran at the end of a
   real generation.
3. **The subscription clock does not exist**, so nothing tests what happens when
   a subscription lapses mid-key-life, is refunded, or enters billing retry.

---

## External Research

**StoreKit Test (`StoreKitTest` framework, `SKTestSession`).** A local,
on-machine store. `SKTestSession(configurationFileNamed:)` loads a `.storekit`
configuration and gives programmatic control: `buyProduct(productIdentifier:)`,
`expireSubscription(productIdentifier:)`, `refundTransaction(identifier:)`,
`clearTransactions()`, `disableDialogs`, `askToBuyEnabled`, and — the one that
matters here — **`timeRate`**, whose cases include
`monthlyRenewalEveryThirtySeconds`, `monthlyRenewalEveryFiveMinutes` and
`monthlyRenewalEveryHour`. At the thirty-second rate, 1 week ≈ 10 s and 1 year ≈
6 min. Transactions produced this way carry a real `jwsRepresentation`, signed
with a *per-machine test certificate* rather than Apple's production chain.

**`Environment.LOCAL_TESTING` in `@apple/app-store-server-library`.** The library
we already depend on (`server/src/apple.ts`) exposes a `LOCAL_TESTING`
environment in which `SignedDataVerifier` **skips signature verification**,
precisely because local-testing data is not signed by Apple. This is the
sanctioned way to accept a StoreKit-Test JWS server-side; the alternative —
exporting Xcode's test root certificate via *Editor → Save Public Certificate*
and adding it to the trust list — is documented for receipt validation but is
per-machine and would put a developer-specific artifact in CI.

**Known CLI limitation.** A scheme's `StoreKitConfigurationFileReference` is
pushed to the simulator's `storekitd` by Xcode's IDE launch path; running the
same scheme through `xcodebuild test` from the command line on recent simulator
runtimes has been reported **not** to sync it. `SKTestSession` is the workaround
rather than a casualty: it establishes the local store itself from a
configuration file bundled with the test target, independent of the scheme
reference. The consequence for us is architectural — **the purchase has to happen
inside a test process, not inside a `simctl launch`ed app.**

**XcodeGen** supports `storeKitConfiguration` on a scheme's run action (plus
`schemePathPrefix` for path resolution), so the config can be declared in
`project.yml` and survive `scripts/gen.sh`.

**Sandbox and TestFlight renewal rates.** Sandbox Apple Accounts default to a
speed equalization of **1 month = 5 minutes**, adjustable per tester in App Store
Connect, and auto-renew up to 12 times before renewal switches off. TestFlight
changed in **December 2024**: subscriptions now renew **once every 24 hours, up
to 6 times in a week**, regardless of duration. TestFlight is therefore a
release-shape smoke test, not an iteration loop.

**App Store Server Notifications V2.** Apple POSTs signed `responseBodyV2`
payloads to a URL configured per environment in App Store Connect;
`app-store-server-library` decodes them with the same `SignedDataVerifier`, and
`requestTestNotification()` / `getTestNotificationStatus(token)` on the API
client let you prove the endpoint works without a purchase. (Field reports of
sandbox test notifications returning 200 with no delivery are common enough that
`getTestNotificationStatus` should be part of any check.)

**Push notifications.** `xcrun simctl push <device> <bundle-id> payload.apns`
delivers a payload to a booted simulator with no APNs account involved — the
notification *presentation* path is drivable in the harness. Silent pushes
(`content-available: 1`, `apns-push-type: background`, priority 5) require the
`remote-notification` background mode and are throttled by iOS on undocumented
logic: field guidance converges on ~2–3 per hour per device, with delivery
delayed or dropped entirely under Low Power Mode. Apple's own framing is that
background notifications are low priority and may be throttled if excessive.

---

## Key Findings

### 1. The paid path is three commits from being wrong in production

Reading `issueKey` (`server/src/desk.ts:24`) against `issuePilotKey`
(`server/src/desk.ts:119`) — the second is a year of hard-won policy ahead of the
first, and none of it was back-ported:

| Property | `issuePilotKey` (0056) | `issueKey` (0044, untouched) |
|---|---|---|
| Key lifetime | `expiresAt` = now + 10 days, sent to OpenRouter | **none** — the key never expires |
| Re-issue rule | refuses inside 7 days (`already_issued_this_week`) | **none** — every call mints |
| Prior key | **kept**, ages out inside the overlap | **deleted** — `deleteKey(prior.keyHash)` |
| Response | `{ key, model, models[], expiresAt }` | `{ key, model }` |

The client's behaviour against that server is predictable and bad.
`ProvisionedKey.store` falls back to `Date() + 7 days` when `expiresAt` is
absent, and `needsRenewal` opens the window three days before that — so a paying
install asks for a new key every four days, and every ask **deletes the key it is
currently holding**. A locked-device Keychain write failing at that moment
(precisely the failure `pilotId()`'s three-layer storage documents) leaves the
device with no key and, once a re-issue rule exists, no way to get one.

That the pilot path is safe and the paid path is not is an artifact of which one
0056 was looking at. Fixing it is small and must land before any purchase code.

### 2. Three clocks, and the harness must move each one separately

```mermaid
gantt
    title Three clocks that must be movable independently
    dateFormat X
    axisFormat %s
    section Subscription (Apple)
    period 1 (paid)          :done, 0, 30
    period 2 (paid)          :done, 30, 60
    lapsed                   :crit, 60, 80
    section Key life (OpenRouter)
    key A valid              :active, 0, 10
    key A renewable window   :7, 10
    key B valid              :active, 7, 17
    section Review closes
    close 1 :milestone, 7, 0
    close 2 :milestone, 14, 0
    close 3 :milestone, 21, 0
    close 4 — lapsed but still keyed :crit, milestone, 28, 0
```

The last milestone is the case nothing in the repo tests: **the subscription
lapses while the key is still alive.** `pruneLapsed` runs daily on a seven-day
grace, and a key lives ten days, so a cancelled subscriber can generate reviews
for up to ~17 days after cancelling. That may be an acceptable product decision —
it is a generous grace period, not a leak — but it should be a decision rather
than an emergent property of two independent constants.

| Clock | Moved today by | Moved in the proposed harness by |
|---|---|---|
| Review close | `ReviewSchedule.active`, `-previewProvisionedReview` | injected `now:` — every coordinator entry point already takes one |
| Key life | `/__control/advance` on the fake provider + `update entitlements set issued_at = issued_at - interval '8 days'` | unchanged (it works) |
| Subscription | *nothing* | `SKTestSession.timeRate` + `expireSubscription` + `buyProduct` |

### 3. The purchase cannot live in a `simctl launch`ed app

This is the finding that shapes the harness. The current script drives the app
with `simctl launch` and launch arguments, which is ideal for everything it does
today — but a StoreKit purchase in that process would hit the real App Store
(there is no local store configured for a bare `simctl launch`), and the scheme's
`storeKitConfiguration` is not reliably synced by CLI runs anyway.

The seam that does work is **`SKTestSession` inside `AttentionMirrorTests`**,
driven by `xcodebuild test`. The unit-test bundle is hosted by the app, so:

- `SKTestSession` establishes the local store for the app's process
- the shipping `Entitlement` type, `ProvisionedKey.obtain(jws:)`, the resolver,
  the coordinator, `ReviewStore` and `ReviewAnnounce` all run for real
- the app's own container is still readable afterwards by
  `simctl get_app_container`, so the shell script's existing assertions survive
- the notification can be asserted **in-process** with the `NotificationScheduling`
  spy that `ReviewAnnounceTests` already uses — no receipt file needed

The precedent is already in the repo: `LiveDeskCanaryTests` reads
`ProcessInfo.processInfo.environment["AM_LIVE_DESK"]`, set from a workflow `env:`
block. The same mechanism carries `AM_DESK_BASE_URL` and
`AM_OPENROUTER_BASE_URL` into a harness run. One small change is required:
`ProvisionedKey.deskBaseURL` and `OpenRouterClient`'s base URL currently read
**launch arguments only**, which `xcodebuild test` does not supply. They need a
DEBUG environment-variable fallback beside the existing argument override.

### 4. The desk can accept a test purchase without a fake verifier

`makeAppleVerifier` already takes an `environment`. Adding `"LocalTesting"` to
the `APPLE_ENVIRONMENT` enum and mapping it to `Environment.LOCAL_TESTING` means
the harness runs **`issueKey` itself** — the real product-id check, the real
`expiresDate` check, the real ledger write, the real audit row — with only the
cryptographic signature step relaxed. That is a much stronger test than injecting
a fake `AppleVerifier`, which is what `server/test/desk.test.ts` necessarily does.

It is also a verification bypass, and must be gated with the same discipline
`PILOT_MODE` gets: in the boot line, in the daily summary, and in a CI assertion
that no deployed environment sets it. See *Risks*.

### 5. The notification you asked for already exists — the gap is proof, not code

`ReviewAnnounce.announce` posts from exactly one place: the `.produced` branch,
after `ReviewStore.save` returned and the outbox settled. It uses provisional
authorization, so there is no permission prompt; the first notification arrives
quietly with Keep / Turn Off attached. It suppresses itself when the app is
frontmost, fires once per backfill rather than four times, and never fires for a
failed week. Tapping it routes to *that* week via `userInfo`.

What a remote push would add is a more reliable **wake**, at the cost of a device
token at the desk. `privacy.md` §3 and `ReviewAnnounce`'s own doc comment both
argue against it, and the numbers agree: silent push is throttled to a few per
hour with no delivery guarantee, so it could only ever be a fifth wake source
beside the four that already exist — never a replacement for the foreground
floor. Defer it; measure whether the four are insufficient first (the run log
already carries `source`, so that measurement is a query, not a project).

### 6. Retiring pilot mode is part of shipping payments

`PILOT_MODE` defaults to **`true`**, with a comment explaining that this is safe
"because there is no paywall to bypass yet". The day a paywall exists, that
sentence stops being true: an unauthenticated route beside the paid one that
mints the same key is the revenue hole. The default must flip with the same
commit that wires the purchase, and the route should stay only long enough to
carry the existing pilot cohort through one renewal cycle.

---

## Options And Tradeoffs

### A. Where the purchase happens in the harness

| Option | Realism | CI-able | Cost |
|---|---|---|---|
| **`SKTestSession` in `AttentionMirrorTests`** | real StoreKit 2 API, real JWS, test signature | yes | one new test target dependency (`StoreKitTest`), one `.storekit` file |
| XCUITest tapping the real paywall | also covers the UI | yes, but flaky | a UI test suite this repo does not have |
| Fabricate a JWS with our own key + a trusted test root | no StoreKit at all | yes | invents a signing story; tests our fake, not Apple's |
| Real sandbox purchase on device | maximal | no (needs a device + human) | the right tier-3 check, wrong tier-2 |

**Recommend `SKTestSession`**, with a real sandbox purchase on device as a
one-time manual gate before the first App Store submission.

### B. How the desk trusts a test purchase

| Option | Verdict |
|---|---|
| `APPLE_ENVIRONMENT=LocalTesting` → `Environment.LOCAL_TESTING` | **Recommended.** One enum value; runs real `issueKey`; Apple's own sanctioned mechanism |
| A separate `POST /v1/test-key` route | Mirrors the pilot precedent nicely, but duplicates `issueKey` — and duplicating the function under test defeats the point |
| Inject a fake `AppleVerifier` via env | Cheapest, weakest: the harness would prove nothing about the verifier wiring |
| Trust Xcode's exported test root certificate | Per-machine artifact; breaks on a fresh clone and in CI |

### C. Which failures the harness drives

The fake provider's control plane already covers the OpenRouter half. The
subscription half needs the StoreKit equivalents:

| Failure | Driven by | Expected outcome |
|---|---|---|
| Never purchased | no `buyProduct` | `/v1/key` → 403, resolver returns nil, week `failed` past deadline |
| Subscription expired | `expireSubscription(productIdentifier:)` | `currentEntitlements` empty → no JWS → same as above |
| Refunded | `refundTransaction(identifier:)` | entitlement gone; ledger row prunes |
| Key revoked upstream | `/__control/revoke` | 401 → `ProvisionedKey.invalidate()` → re-provision with a fresh JWS |
| Provider 5xx | `/__control/fail` | `.retry`, backoff, breaker opens |
| Desk unreachable | kill the desk process | renewal swallowed if inside the overlap; `failed` only when nothing usable is left |

### D. How the review announces itself

| Option | What it buys | What it costs |
|---|---|---|
| **Local notification (today)** | zero identifiers, zero infrastructure, instant tap-to-open | delivery only as reliable as the wake that produced it |
| Remote alert push from the desk | a wake we control | device token + timezone at the desk; a new identifier; and the desk would have to know the review exists, which it deliberately does not |
| Silent push as a fifth wake source | a nudge when the four wakes are quiet | still a device token; ~2–3/hour throttle; no guarantee; needs `remote-notification` background mode |

**Recommend keeping local**, and adding the assertion that closes the gap. Revisit
only if the run log shows foreground-only generation is materially late for real
users.

### E. Keeping entitlement fresh

| Option | Latency to a cancellation | Complexity |
|---|---|---|
| Renewal-time check only (today's shape) | up to key life + prune grace ≈ **17 days** | none |
| Shorten prune grace to 1 day | ≈ 11 days | one constant |
| **App Store Server Notifications V2** | minutes | a signed webhook route, a `DID_CHANGE_RENEWAL_STATUS` / `EXPIRED` / `REFUND` handler, and an ASC configuration step |

Recommend V2 as **Move 5** — after the loop works. It is also the piece that
makes `requestTestNotification()` available as a live health check, which is a
nice second use for it.

### F. Harness shape

Extend `verify-weekly-review.sh` in place, or add a sibling? The script is
already 380 lines and has four numbered passes. **Add
`scripts/verify-paid-loop.sh`** that sources the same infrastructure setup
(extracted to `scripts/lib/harness.sh`) but drives `xcodebuild test` rather than
`simctl launch`. Reason: the two differ in how they drive the app, which is the
one thing a shared script cannot abstract cleanly, and keeping the pilot harness
untouched means a regression in the new one cannot mask a regression in the old.

---

## Recommendation

Five moves. Moves 1–2 are prerequisites and should land together; 3–4 are the
harness; 5 is the operational close-out.

```mermaid
stateDiagram-v2
    [*] --> NoSubscription
    NoSubscription --> Subscribed: Product.purchase() verified
    Subscribed --> KeyHeld: POST /v1/key { jws } → 200
    KeyHeld --> KeyHeld: renewal inside overlap (day 7–10)
    KeyHeld --> Generating: a close is owed
    Generating --> Produced: model wrote it
    Generating --> Retrying: transport failure, before deadline
    Retrying --> Generating: next wake, after backoff
    Generating --> Failed: past deadline, nothing usable
    Produced --> Announced: local notification
    Announced --> [*]
    Subscribed --> Lapsed: expired / refunded / cancelled
    Lapsed --> NoSubscription: pruneLapsed or ASN v2
    KeyHeld --> NoKey: OpenRouter 401 → invalidate()
    NoKey --> KeyHeld: fresh JWS → re-provision
```

**Move 1 — StoreKit 2 in the app.** A single `Entitlement` type: one
auto-renewable product (`app.attentionmirror.app.pro.monthly`, the id already in
the harness), `Transaction.currentEntitlements` for state, `jwsRepresentation`
handed to `ProvisionedKey.obtain(jws:)`, and a `Transaction.updates` listener so a
renewal or revocation that arrives while the app is running is not missed.
`ReviewWriterResolver.ensureProvisioned` gains one branch: entitled → `obtain`,
otherwise → `obtainPilot` while the pilot lasts.

**Move 2 — bring `issueKey` to 0056 parity.** `expiresAt` on the minted key and
in the response; `models` in the response; the seven-day re-issue rule; stop
deleting the prior key. This is a copy of `issuePilotKey`'s policy, not a
redesign — the two functions stay separate for exactly the reason 0053 gave.

**Move 3 — make a test purchase verifiable.** `APPLE_ENVIRONMENT` gains
`"LocalTesting"`; `makeAppleVerifier` maps it; the boot line and the daily
summary carry it; a server test asserts a `LocalTesting` desk still refuses a
wrong `productId` (the bypass is the *signature*, not the entitlement check). Add
`AttentionMirror/Testing/Products.storekit`, referenced from the scheme via
XcodeGen's `storeKitConfiguration` and bundled into the test target.

**Move 4 — `scripts/verify-paid-loop.sh`.** Same Postgres, same desk, same fake
OpenRouter; the app is driven by `xcodebuild test -only-testing:…/PaidLoopTests`
with `AM_DESK_BASE_URL` / `AM_OPENROUTER_BASE_URL` in the environment. Passes:

1. **buy → key → review → notification.** One mint, one ledger row keyed on the
   *real* `originalTransactionId` (not `pilot:`), one `issued` audit row, a
   review on disk written by the model, and the announce spy holding exactly one
   post whose `userInfo["weekEnding"]` matches the close.
2. **renewal.** `timeRate = .monthlyRenewalEveryThirtySeconds`, advance the fake
   provider eight days, age `issued_at`; expect a `rotated` audit row, still one
   ledger row, and the prior key **still alive** (the overlap).
3. **lapse.** `expireSubscription`; expect `/v1/key` → 403, no new key, and a
   week recorded `failed` past the deadline — never a template.
4. **revocation.** `/__control/revoke`; expect a 401, `ProvisionedKey.invalidate()`,
   and a successful re-provision from a fresh JWS in the same run.
5. **hygiene.** The existing assertions carry over unchanged: no `opens` key or
   `walkedAway` card in a stored review; no key, token, digest or review content
   in the desk log — plus one new forbidden string, the JWS.

Wire it into a `paid-loop-e2e` job in `.github/workflows/weekly-review-e2e.yml`,
path-filtered the same way.

**Move 5 — App Store Server Notifications V2.** `POST /v1/apple-notifications`,
verified with the same `SignedDataVerifier`, handling `EXPIRED`,
`DID_CHANGE_RENEWAL_STATUS`, `REFUND` and `REVOKE` by clearing the key
immediately. Configure the sandbox URL in App Store Connect and prove it with
`requestTestNotification()` + `getTestNotificationStatus()`. Then flip
`PILOT_MODE` to default `false`.

---

## Example Code

### The StoreKit configuration (`AttentionMirror/Testing/Products.storekit`)

```jsonc
{
  "identifier": "attention-mirror-products",
  "subscriptionGroups": [{
    "id": "21451234",
    "name": "Attention Mirror Pro",
    "subscriptions": [{
      "id": "app.attentionmirror.app.pro.monthly",   // === server PRODUCT_ID
      "referenceName": "Pro Monthly",
      "recurringSubscriptionPeriod": "P1M",
      "displayPrice": "2.99",
      "introductoryOffer": null,
      "familyShareable": false
    }]
  }]
}
```

```yaml
# project.yml — the scheme reference, so Cmd+R uses the local store too
    scheme:
      testTargets:
        - AttentionMirrorTests
      # XcodeGen resolves this against schemePathPrefix (default "../../").
      storeKitConfiguration: AttentionMirror/Testing/Products.storekit
```

### `AttentionMirror/Review/Entitlement.swift` (new)

```swift
import Foundation
import StoreKit

/// The paid gate (0043 Move 1, finally landed by 0061).
///
/// Deliberately the *only* file in the app that imports StoreKit.
/// `ProvisionedKey` stays StoreKit-free — that is what keeps it testable and
/// cross-platform, and it is a property worth preserving rather than an accident.
///
/// One product, one question: does this install hold a current entitlement, and
/// what is the JWS that proves it? Everything downstream (`obtain(jws:)`, the
/// resolver, the coordinator) already exists and does not change shape.
enum Entitlement {
    static let productId = "app.attentionmirror.app.pro.monthly"

    /// The proof to hand the desk, or nil when nobody has paid.
    ///
    /// `currentEntitlements` is the state-of-the-world query — it already
    /// accounts for expiry, refunds, revocation, and Family Sharing, which is
    /// why it is preferred over holding on to a purchase result.
    static func currentJWS() async -> String? {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let txn) = result, txn.productID == productId else { continue }
            return result.jwsRepresentation
        }
        return nil
    }

    static func product() async throws -> Product? {
        try await Product.products(for: [productId]).first
    }

    /// Buy. Returns the JWS on success so the caller can provision immediately
    /// rather than waiting for the next wake — a subscriber who just paid should
    /// not have to wait until Sunday to find out it worked.
    @discardableResult
    static func purchase() async throws -> String? {
        guard let product = try await product() else { return nil }
        switch try await product.purchase() {
        case .success(let verification):
            guard case .verified(let txn) = verification else { return nil }
            await txn.finish()
            return verification.jwsRepresentation
        case .userCancelled, .pending:
            return nil
        @unknown default:
            return nil
        }
    }

    /// Renewals, revocations and refunds that arrive while we are running.
    /// Started once from `AttentionMirrorApp.init()`; without it, a renewal is
    /// only noticed at the next `currentEntitlements` read, which for a
    /// background-only install could be days.
    static func startListening() -> Task<Void, Never> {
        Task.detached {
            for await result in Transaction.updates {
                guard case .verified(let txn) = result else { continue }
                await txn.finish()
                // Do not provision here — just drop the stale key so the next
                // wake re-provisions with a fresh proof. Provisioning from a
                // detached task would race `ensureProvisioned`'s in-flight
                // coalescing.
                if txn.revocationDate != nil { ProvisionedKey.invalidate() }
            }
        }
    }
}
```

### The resolver branch (`ReviewWriterResolver.ensureProvisioned`)

```swift
    static func ensureProvisioned(token: String = pilotToken,
                                  session: URLSession = .shared,
                                  now: Date = Date()) async throws {
        guard ProvisionedKey.needsRenewal(now: now) else { return }
        do {
            // 0061 — the paid path first. `obtainPilot` survives only while the
            // pilot cohort is still rotating; deleting this `else` branch is how
            // the pilot ends on the app side, exactly as deleting
            // `issuePilotKey` ends it on the desk's.
            if let jws = await Entitlement.currentJWS() {
                _ = try await ProvisionedKey.obtain(jws: jws, session: session)
            } else {
                _ = try await ProvisionedKey.obtainPilot(token: token, session: session, now: now)
            }
        } catch {
            guard ProvisionedKey.currentIfValid(now: now) == nil else {
                Log.review.notice("renewal failed, riding the overlap: \(String(describing: error), privacy: .public)")
                return
            }
            Log.review.error("no desk key: \(String(describing: error), privacy: .public)")
            throw error
        }
    }
```

### `server/src/desk.ts` — `issueKey` at 0056 parity

```ts
export async function issueKey(deps: Deps, jws: string): Promise<IssueResult> {
  const now = (deps.now ?? (() => new Date()))();
  const txn = await deps.apple.verify(jws);

  const entitled = /* unchanged */;
  if (!entitled || txn == null || txn.originalTransactionId == null) { /* unchanged */ }

  const originalTransactionId = txn.originalTransactionId;
  const prior = await deps.ledger.find(originalTransactionId);

  // 0061 — the same weekly rule the pilot has had since 0053. Without it every
  // wake inside the renewal window mints, and the renewal window is three days
  // wide by design.
  if (prior && now.getTime() - prior.issuedAt.getTime()
      < PILOT_REISSUE_AFTER_DAYS * 86_400_000) {
    return { ok: false, reason: "already_issued_this_week" };
  }

  // 0061 — deliberately NOT deleting the prior key. See issuePilotKey: the
  // three-day overlap is what stops a failed Keychain write from stranding a
  // device with no working key and a desk that refuses to mint for a week.
  const renewal = prior != null;
  const expiresAt = new Date(now.getTime() + PILOT_KEY_LIFE_DAYS * 86_400_000);

  const minted = await deps.openrouter.createKey({
    name: `am-${originalTransactionId}`,
    limitUsd: deps.env.WEEKLY_LIMIT_USD,
    expiresAt,                                  // 0061 — was absent: immortal keys
  });

  await deps.ledger.upsert({
    originalTransactionId,
    keyHash: minted.hash,
    productId: txn.productId!,
    // The SUBSCRIPTION's expiry, not the key's — this row is what `pruneLapsed`
    // reads, and it must reflect Apple's answer rather than ours.
    expiresAt: new Date(txn.expiresDate!),
  });
  await deps.ledger.audit(renewal ? "rotated" : "issued", originalTransactionId);

  return {
    ok: true,
    key: minted.key,
    model: deps.env.REVIEW_MODEL,
    models: [deps.env.REVIEW_MODEL, ...deps.env.REVIEW_MODEL_FALLBACKS],
    expiresAt,
    renewal,
  };
}
```

> Note the two different expiries. The **key** expires in ten days (provider
> enforced, the thing that bounds a leak); the **ledger row** carries the
> subscription's expiry (what `pruneLapsed` reconciles against). Conflating them
> is the easiest mistake available here.

### `server/src/apple.ts` + `env.ts` — the local-testing environment

```ts
// env.ts
  // 0061 — "LocalTesting" makes SignedDataVerifier SKIP signature verification,
  // because StoreKit Test signs with a per-machine certificate rather than
  // Apple's chain. It is a verification BYPASS and is treated like one: it
  // appears in the boot line and the daily summary, and CI asserts no deployed
  // environment sets it. The entitlement checks (product id, expiry) are
  // untouched — only the signature is relaxed.
  APPLE_ENVIRONMENT: z.enum(["Sandbox", "Production", "LocalTesting"]),
```

```ts
// apple.ts
  const environment =
    opts.environment === "LocalTesting" ? Environment.LOCAL_TESTING
    : opts.environment === "Sandbox"    ? Environment.SANDBOX
    :                                     Environment.PRODUCTION;
```

### `AttentionMirrorTests/PaidLoopTests.swift` (new)

```swift
import XCTest
import StoreKitTest
@testable import AttentionMirror

/// The paid loop, end to end, against real infrastructure (0061).
///
/// Runs only under `scripts/verify-paid-loop.sh`, which supplies a throwaway
/// Postgres, the real desk on `AM_DESK_BASE_URL`, and the fake provider on
/// `AM_OPENROUTER_BASE_URL`. Skipped otherwise, exactly like
/// `LiveDeskCanaryTests` — a fresh clone must not try to buy anything.
///
/// The purchase lives HERE rather than in the shell script because a
/// `simctl launch`ed app has no local store: the scheme's StoreKit
/// configuration is not reliably synced to the simulator by CLI runs, and
/// `SKTestSession` establishes it from the bundled config itself.
@MainActor
final class PaidLoopTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AM_PAID_LOOP"] == "1")
        session = try SKTestSession(configurationFileNamed: "Products")
        session.disableDialogs = true
        session.clearTransactions()
        // A month every thirty seconds: one renewal per half minute, so a
        // multi-period test costs a coffee's worth of wall clock, not a week's.
        session.timeRate = .monthlyRenewalEveryThirtySeconds
        ProvisionedKey.clear()
    }

    override func tearDown() async throws {
        session.clearTransactions()
        ProvisionedKey.clear()
    }

    func testAPurchaseProducesAKeyAReviewAndOneNotification() async throws {
        try await session.buyProduct(productIdentifier: Entitlement.productId)

        // 1 — the entitlement is real, and its JWS is what the desk verifies.
        let jws = try XCTUnwrap(await Entitlement.currentJWS())

        // 2 — the REAL /v1/key path: real product-id check, real ledger write.
        let grant = try await ProvisionedKey.obtain(jws: jws)
        XCTAssertEqual(try XCTUnwrap(grant.expiresAt).timeIntervalSinceNow / 86_400,
                       10, accuracy: 1, "the paid path stopped setting a key expiry")
        XCTAssertFalse(grant.modelList.isEmpty)

        // 3 — a real generation, through the shipping coordinator.
        let spy = AnnounceSpy()
        DemoSeed.seedMirror(AppDatabase.shared.context)
        WeeklyReviewCoordinator.forgetClosedWeek()
        let stored = try XCTUnwrap(
            await WeeklyReviewCoordinator.generateIfDue(
                ctx: AppDatabase.shared.context,
                writer: ReviewWriterResolver.current(),
                source: .debug,
                announcer: spy),
            "no review was written from a paid entitlement")
        XCTAssertNotEqual(stored.writer, "template", "the floor is back — 0056 regressed")

        // 4 — the stage nothing asserted before: it announced, once, for THIS week.
        XCTAssertEqual(spy.posts.count, 1)
        XCTAssertEqual(spy.posts.first?.userInfo[ReviewAnnounce.weekKey], stored.weekEnding)
        XCTAssertEqual(spy.posts.first?.title, "Your week is ready")
    }

    func testALapsedSubscriptionGetsNoKey() async throws {
        try await session.buyProduct(productIdentifier: Entitlement.productId)
        try await session.expireSubscription(productIdentifier: Entitlement.productId)

        let jws = await Entitlement.currentJWS()
        if let jws {
            // An expired-but-present transaction must be refused by the DESK,
            // not only by the client — that is the gate that protects revenue.
            do {
                _ = try await ProvisionedKey.obtain(jws: jws)
                XCTFail("the desk minted a key for a lapsed subscription")
            } catch ReviewError.missingKey {
                // 403 — correct.
            }
        }
        XCTAssertNil(ReviewWriterResolver.current(), "a lapsed install must have no writer")
    }
}
```

### `scripts/verify-paid-loop.sh` (the shape)

```bash
#!/usr/bin/env bash
# verify-paid-loop.sh (0061) — the WHOLE paid loop against real infrastructure.
#
# Sibling of verify-weekly-review.sh, which it shares its infrastructure with
# (scripts/lib/harness.sh) and differs from in exactly one way: the app is driven
# by `xcodebuild test` rather than `simctl launch`, because the purchase needs
# SKTestSession and SKTestSession needs a test process.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/lib/harness.sh          # start_postgres, start_fake_provider, start_desk, free_port

start_postgres                     # throwaway cluster + real `pnpm migrate`
start_fake_provider                # server/test/fake-openrouter.ts, honours expires_at
start_desk --apple-env LocalTesting --pilot-mode false   # the paid gate, ALONE

echo "▸ the paid loop, in a test process that can buy"
AM_PAID_LOOP=1 \
AM_DESK_BASE_URL="http://localhost:$DESK_PORT" \
AM_OPENROUTER_BASE_URL="http://localhost:$FAKE_PORT/api/v1" \
xcodebuild -project AttentionMirror.xcodeproj -scheme AttentionMirror \
  -destination "id=$SIM_UDID" -derivedDataPath "$LOGS/dd" \
  -only-testing:AttentionMirrorTests/PaidLoopTests \
  CODE_SIGNING_ALLOWED=NO test >"$LOGS/paid.log" 2>&1 \
  || fail "the paid loop failed — see $LOGS/paid.log"

# The ledger assertions the test process cannot make.
ROWS="$($PSQL -c "select count(*) from entitlements where original_transaction_id not like 'pilot:%'")"
[ "$ROWS" = "1" ] || fail "expected one real entitlement row, got $ROWS"
ISSUED="$($PSQL -c "select count(*) from audit_events where kind = 'issued'")"
[ "$ISSUED" = "1" ] || fail "expected one 'issued' audit event, got $ISSUED"
pass "one real ledger row, one issued event, zero pilot rows"

echo "▸ the desk log carries no proof material"
for forbidden in "eyJ" "sk-test-" "sk-fake-management" "reflection" "headline"; do
  grep -qi -- "$forbidden" "$LOGS/desk.log" && fail "the desk log contains '$forbidden'"
done
pass "no JWS, no key, no digest, no review content in the desk log"
```

> `eyJ` is the base64 prefix of every JWS header — a cheap, reliable canary for
> "a subscription proof reached the log", which is the one credential this route
> handles and the one `log.ts` must keep redacting.

### `POST /v1/apple-notifications` (Move 5, sketch)

```ts
// Apple POSTs { signedPayload }. Verified with the SAME SignedDataVerifier the
// key route uses, so a forged cancellation cannot clear a paying user's key.
app.post("/v1/apple-notifications", async (c) => {
  const { signedPayload } = await c.req.json().catch(() => ({}));
  const decoded = await deps.apple.verifyNotification(signedPayload);
  if (!decoded) return c.json({ error: "bad_request" }, 400);

  const id = decoded.data?.signedTransactionInfo?.originalTransactionId;
  if (!id) return c.json({ ok: true });          // TEST notifications carry none

  switch (decoded.notificationType) {
    case "EXPIRED": case "REFUND": case "REVOKE": case "GRACE_PERIOD_EXPIRED": {
      const row = await ledger.find(id);
      if (row?.keyHash) await deps.openrouter.deleteKey(row.keyHash);
      await ledger.clearKey(id);
      await ledger.audit("pruned", id);
      break;
    }
    default: break;   // renewals need no action: the device re-provisions itself
  }
  return c.json({ ok: true });
});
```

---

## Risks And Open Questions

**`LocalTesting` is a verification bypass.** A desk booted with
`APPLE_ENVIRONMENT=LocalTesting` will accept *any* well-formed JWS claiming the
right product id. Mitigations, all cheap: it appears in the `desk listening` boot
line beside `pilotMode`; it appears in the daily summary; a `server-ci` test
asserts `railway.json` and the documented production variables never set it; and
the harness is the only thing that ever passes it. Consider going further and
having `loadEnv` refuse `LocalTesting` when `NODE_ENV === "production"` — the one
place a boot failure is genuinely the right answer, because a desk in that state
is worse than no desk.

**The `xcodebuild test` / storekitd sync issue is a moving target.** The design
above routes around it (SKTestSession loads its own configuration), but if a
future runtime breaks `SKTestSession` from the CLI too, the fallback is a UI test
or a manual sandbox gate. Worth re-checking on each Xcode bump; the harness
failing loudly is the detection mechanism.

**Simulators cannot do sandbox purchases.** StoreKit Test is the *only* store
available in a Simulator. Real sandbox verification — the one that exercises
Apple's actual signature chain against our committed root CAs — requires a
physical device with a sandbox Apple Account, and cannot be automated in this
repo's CI. It should be a one-time manual gate, recorded in `server/README.md`
beside the other "needs accounts" items.

**Staging still does not exist.** `ProvisionedKey.deskBaseURL` has one URL for
both configurations and `server/README.md` records staging as "none deployed".
The paid path makes this materially worse than it was for the pilot: sandbox
purchases must be verified by a desk with `APPLE_ENVIRONMENT=Sandbox`, and
production must be `Production`. One desk cannot be both. **A staging environment
becomes a prerequisite rather than a nicety at Move 5.**

**Up to ~17 days of generation after cancelling.** Key life (10 days) plus prune
grace (7 days) with no notification path. Move 5 closes it; until then, decide
deliberately whether that is a grace period you are happy to advertise.

**What is actually gated?** `Target.isPro` exists and is inert. This document
assumes the weekly review is the subscriber feature and everything else stays
free, because that is what the entitlement desk was designed around — but the
paywall *surface* (where it appears, what it says, what a non-subscriber sees in
place of a review) is unspecified product work, and `WeeklyReviewStatus.describe`
will need a fifth case for "not subscribed" that is an invitation rather than an
error.

**Family Sharing, billing retry, grace period, and Ask to Buy** all produce
entitlement states this design does not distinguish. `currentEntitlements`
handles most of them correctly by construction; billing retry with grace is the
one worth an explicit decision (Apple keeps the entitlement current during grace,
so the desk would keep minting — probably right, but it should be a choice).

**Cost.** Every real subscriber renews weekly at `WEEKLY_LIMIT_USD` (default
$0.05), so the marginal AI cost is ~$0.22/subscriber/month against Apple's 70%
(or 85%) revenue share. That is fine at any price above roughly $0.50/month, but
`ISSUANCE_ALERT_THRESHOLD` (200/day) was sized for the pilot and should be
re-derived once installs are growing.

**Does the notification actually arrive on real hardware?** The harness proves
the announce *fires*; iOS decides whether it *lands*, and provisional
notifications go to Notification Center quietly rather than to the lock screen.
There is no automated substitute for putting a build on a phone and waiting for a
close. `xcrun simctl push` can drive the presentation and tap-routing path in the
Simulator, which is worth having, but it is a different assertion.

---

## Implementation Checklist

**Move 1 — StoreKit in the app**

- [x] Add `AttentionMirror/Review/Entitlement.swift` — `currentJWS`, `product`,
      `purchase`, `startListening`; the only file importing StoreKit
- [x] Start `Entitlement.startListening()` from `AttentionMirrorApp.init()`,
      beside `BackgroundReviewTask.register()`
- [x] Branch `ReviewWriterResolver.ensureProvisioned`: entitled → `obtain(jws:)`,
      else → `obtainPilot` (with a comment naming this as the pilot's app-side
      end)
- [x] Re-provision on a 401 with a **fresh** JWS, not the cached one
      (`ProvisionedKey.refresh(jws:)` already exists and has no caller either)
- [x] Add a DEBUG env-var fallback to `ProvisionedKey.deskBaseURL` and
      `OpenRouterClient`'s base URL (`AM_DESK_BASE_URL`,
      `AM_OPENROUTER_BASE_URL`) — launch arguments do not reach an
      `xcodebuild test` process
- [x] Paywall surface: where a non-subscriber meets the ask, and a fifth
      `WeeklyReviewStatus` case for "not subscribed"

**Move 2 — `issueKey` at 0056 parity (server)**

- [x] Mint with `expiresAt` = now + `PILOT_KEY_LIFE_DAYS`
- [x] Return `models` and `expiresAt` alongside `key` and `model`
- [x] Add the seven-day re-issue rule → `429 already_issued_this_week`
- [x] Stop deleting the prior key on rotation (keep the overlap)
- [x] Ledger `expiresAt` stays the **subscription's** expiry, not the key's
- [x] Extend `server/test/desk.test.ts` for all five behaviours
- [x] Extend `AttentionMirrorTests/DeskContractTests.swift` for the paid route's
      403 / 429 / 200 shapes

**Move 3 — a verifiable test purchase**

- [x] `APPLE_ENVIRONMENT` gains `"LocalTesting"`; `makeAppleVerifier` maps it
- [x] Boot line + daily summary carry it, like `pilotMode`
- [x] `server-ci` asserts no deployed configuration sets it
- [x] A server test proves `LocalTesting` still refuses a wrong `productId` and
      a lapsed `expiresDate`
- [x] `AttentionMirror/Testing/Products.storekit` with the real product id
- [x] `project.yml`: `storeKitConfiguration` on the scheme; the config bundled
      into `AttentionMirrorTests`; `scripts/gen.sh` regenerated

**Move 4 — the harness**

- [x] Extract shared infrastructure from `verify-weekly-review.sh` into
      `scripts/lib/harness.sh` (no behaviour change; the pilot script must still
      pass byte-for-byte on its assertions)
- [x] `AttentionMirrorTests/PaidLoopTests.swift` with the four passes
- [x] `scripts/verify-paid-loop.sh`
- [x] A `paid-loop` job in `.github/workflows/weekly-review-e2e.yml`, path-filtered
- [x] Add `eyJ` to the desk-log forbidden-strings list in **both** scripts

**Move 5 — freshness and close-out**

- [x] `POST /v1/apple-notifications` with `SignedDataVerifier` on the payload
- [x] Handle `EXPIRED`, `REFUND`, `REVOKE`, `GRACE_PERIOD_EXPIRED`
- [ ] Configure the sandbox + production URLs in App Store Connect
- [ ] Prove with `requestTestNotification()` + `getTestNotificationStatus()`
- [ ] Deploy a **staging** desk (`APPLE_ENVIRONMENT=Sandbox`) — now a prerequisite
- [x] Flip `PILOT_MODE` default to `false`; keep the route one renewal cycle
- [x] Set `ReviewSchedule.active` back to `.weekly` before shipping
- [x] Update `privacy.md` §3 to describe the entitlement ledger's real
      `originalTransactionId` rather than the pilot uuid

## Validation Checklist

- [x] `scripts/verify-paid-loop.sh` passes locally from a clean checkout
- [ ] A purchase produces **exactly one** mint, one non-pilot ledger row, one
      `issued` audit row, and a review whose `writer` is a model id
- [ ] The review's local notification fires **once**, titled "Your week is
      ready", carrying the correct `weekEnding`
- [x] A backfill of four owed closes produces **one** notification, not four
- [ ] `timeRate = .monthlyRenewalEveryThirtySeconds` + eight days of provider
      clock produces a `rotated` audit row, still one ledger row, and the prior
      key still answering (the overlap)
- [x] A second `/v1/key` inside seven days returns 429 and mints nothing
- [ ] `expireSubscription` → `/v1/key` 403 → no writer → week `failed` past the
      deadline, and **never** a template
- [ ] `/__control/revoke` → 401 → `invalidate()` → successful re-provision in
      the same run
- [x] Desk log contains no `eyJ…`, no `sk-`, no digest text, no review content
- [x] A `LocalTesting` desk still refuses a wrong product id
- [x] `server-ci` fails if a deployed configuration sets `LocalTesting`
- [ ] A real sandbox purchase on a physical device against a
      `APPLE_ENVIRONMENT=Sandbox` staging desk mints a key and writes a review
      (manual, once, recorded in `server/README.md`)
- [ ] `xcrun simctl push` of a `review.<week>` payload opens the correct week
- [ ] The weekly canary (`LiveDeskCanaryTests`) still passes against production
- [x] `MigrationTests` still passes — nothing here touches the SwiftData schema,
      and a change that did would need a new `VersionedSchema`

## Implementation Notes (added on landing)

Everything in the two checklists that can be done from the repository is done.
What is still unchecked needs an Apple Developer account, App Store Connect, a
physical device, or a deployed staging desk — the same class of item 0044 left
open in `server/README.md`, and for the same reason. The doc stays `[_]` until
an operator closes them.

**Three things turned out differently from the design, and the code follows what
was measured rather than what was planned.**

### 1. A StoreKit purchase cannot be driven from the command line

The plan was `SKTestSession` inside `AttentionMirrorTests`, driven by
`xcodebuild test`. It does not work on Xcode 17 / iOS 26.5, and it fails
*quietly*, which is worse. Measured:

| Attempt | Result |
|---|---|
| Scheme `storeKitConfiguration` (launch action) | applies to Cmd+R only — the Test action never reads it |
| A test plan carrying `storeKitConfigurationFileReference` | recognised by `-showTestPlans`; no StoreKit entry reaches the `.xctestrun` |
| `SKTestSession(configurationFileNamed:)` | constructs happily; `Product.products(for:)` resolves **zero** products |
| A purchase against that empty catalog | `notEntitled` |

So the loop is verified in two places instead of one:

- **`scripts/verify-paid-loop.sh`** — every link from a verified subscription
  proof onward, headlessly, in CI. The proof is minted by the harness.
- **`AttentionMirrorTests/PaidLoopTests`** — the real StoreKit purchase, run
  from Xcode with the environment set on the scheme's Test action.

The harness proof is not a skeleton key, and that is load-bearing: Apple's
library requires the payload to declare `environment: "LocalTesting"`, so a
Sandbox or Production desk **refuses** it. `test/apple-certs.test.ts` pins that
in both directions.

### 2. A production desk would not have booted

Writing those boundary tests surfaced a latent bug from 0044:
`new SignedDataVerifier(...)` throws *from its constructor* without an
`appAppleId` when the environment is `Production`, and `index.ts` constructs it
at import time. A desk configured `APPLE_ENVIRONMENT=Production` would not have
failed a request — it would have failed to **boot**, on the deploy that first
took real money. `APP_APPLE_ID` is now required in that environment, with a
message naming where to find it.

### 3. The weekly canary has been silently skipping

`review-canary.yml` passed `AM_LIVE_DESK` as a step-level `env:`, which does not
reach a process launched by `xcodebuild test`. `XCTSkipUnless` took its branch,
the run reported green, and the dead man's switch was pinged on the strength of
it — the canary has tested nothing since 0056. Fixed here with the mechanism the
paid harness proved (`simctl spawn … launchctl setenv`), plus a step that fails
the run if anything skipped. It cannot be confirmed green from the repository:
that needs the production desk and the workflow's secrets.

### Still open, and what each one needs

| Item | Needs |
|---|---|
| ASC notification URLs; `requestTestNotification` | App Store Connect |
| A staging desk (`APPLE_ENVIRONMENT=Sandbox`) | Railway. **Now a prerequisite** — one desk cannot be both Sandbox and Production |
| Sandbox purchase on a physical device | a device and a sandbox tester |
| The purchase-side validation rows | `PaidLoopTests` from Xcode (see its doc comment) |
| `simctl push` opens the right week | manual; the routing rule itself is covered by `ReviewAnnounceTests` |
| The canary passing against production | one scheduled run after this merges |

## References

**Repository**

- `server/src/desk.ts` · `server/src/apple.ts` · `server/src/index.ts` ·
  `server/src/env.ts` · `server/test/fake-openrouter.ts`
- `AttentionMirror/Review/ProvisionedKey.swift` ·
  `AttentionMirror/Review/ReviewWriterResolver.swift` ·
  `AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift` ·
  `AttentionMirror/Wrapped/ReviewAnnounce.swift` ·
  `AttentionMirror/Wrapped/ReviewOutbox.swift` ·
  `AttentionMirror/Review/BackgroundReviewTask.swift`
- `scripts/verify-weekly-review.sh` · `.github/workflows/weekly-review-e2e.yml` ·
  `.github/workflows/review-canary.yml` · `AttentionMirrorTests/DeskContractTests.swift`
  · `AttentionMirrorTests/LiveDeskCanaryTests.swift`
- [0043 — Production AI Access And Entitlement](0043_%5B_%5D_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md)
  (Move 1 is the gap this closes) ·
  [0044 — Entitlement Server On Railway](0044_%5B_%5D_ENTITLEMENT_SERVER_ON_RAILWAY.md) ·
  [0053 — Pilot Mode](0053_%5B_%5D_PILOT_MODE_END_TO_END_WEEKLY_REVIEW.md) ·
  [0056 — Proving The Weekly Review Arrives](0056_%5B_%5D_PROVING_THE_WEEKLY_REVIEW_ARRIVES.md)

**External**

- [Apple — StoreKit Test](https://developer.apple.com/documentation/storekittest) ·
  [SKTestSession.TimeRate](https://developer.apple.com/documentation/storekittest/sktestsession/timerate-swift.enum) ·
  [monthlyRenewalEveryFiveMinutes](https://developer.apple.com/documentation/storekittest/sktestsession/timerate-swift.enum/monthlyrenewaleveryfiveminutes)
- [Apple — Setting up StoreKit Testing in Xcode](https://developer.apple.com/documentation/Xcode/setting-up-storekit-testing-in-xcode)
- [Apple — Testing an auto-renewable subscription](https://developer.apple.com/documentation/storekit/testing-an-auto-renewable-subscription) ·
  [Manage Sandbox Apple Account settings](https://developer.apple.com/help/app-store-connect/test-in-app-purchases/manage-sandbox-apple-account-settings/) ·
  [Subscription renewal rate in TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/subscription-renewal-rate-in-testflight)
- [Apple — App Store Server Library (Node), SignedDataVerifier](https://apple.github.io/app-store-server-library-node/classes/SignedDataVerifier.html) ·
  [Testing App Store server notifications](https://developer.apple.com/documentation/storekit/testing-app-store-server-notifications)
- [WWDC22 — What's new in StoreKit testing](https://developer.apple.com/videos/play/wwdc2022/10039/) ·
  [WWDC23 — What's new in StoreKit 2 and StoreKit Testing in Xcode](https://developer.apple.com/videos/play/wwdc2023/10140/)
- [Swift with Majid — StoreKit testing in Swift](https://swiftwithmajid.com/2024/01/09/storekit-testing-in-swift/) ·
  [RevenueCat — The ultimate guide to subscription testing on iOS](https://www.revenuecat.com/blog/engineering/the-ultimate-guide-to-subscription-testing-on-ios)
- [XcodeGen — ProjectSpec (`storeKitConfiguration`, `schemePathPrefix`)](https://yonaskolb.github.io/XcodeGen/Docs/ProjectSpec.html)
- [SwiftLee — Testing push notifications on the iOS simulator](https://www.avanderlee.com/workflow/testing-push-notifications-ios-simulator/) ·
  [Silent push notifications: opportunities, not guarantees](https://mohsinkhan845.medium.com/silent-push-notifications-in-ios-opportunities-not-guarantees-2f18f645b5d5)
