# Background Weekly Review And The "Ready" Push

> **Half superseded by
> [0054](0054_%5B_%5D_DEAD_DATA_PURGE_AND_HONEST_NAMES.md) and
> [0055](0055_%5B_%5D_FINDING_REMNANTS_BY_METHOD.md) (July 2026).** The
> *pre-warm* stands and still ships: `BackgroundReviewTask` arms for the next
> close so the review is already written when you look. The **push does not**
> — 0054 removed notifications entirely, along with the permission ask that
> never shipped, so nothing announces a finished review; the home screen's
> review row and its unviewed dot are how it is discovered. Read every "the
> notification lands" here as "the next time you open the app".
>
> 0055 also changed *which* weeks generate: `generateIfDue` walks the last
> four closes oldest-first rather than only the most recent, because a week
> you did not open the app during was skipped permanently. The latch this doc
> describes as a single considered-week string is now a bounded list.

## Problem Statement

The weekly review should arrive the way a newspaper arrives: it is *already
written* when the notification lands. Tap the banner, see the cards, no spinner,
no network, no chore.

What ships today is the opposite order. `WeeklyReviewCoordinator` registers a
**repeating calendar notification** for Sunday 19:00 that fires unconditionally,
and the review is generated *afterwards* — either on the next foreground or
inside the notification-tap handler:

- [`WeeklyReviewCoordinator.scheduleSundayNotification()`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:66)
  — `UNCalendarNotificationTrigger(weekday: 1, hour: 19, repeats: true)`, title
  "Your week is ready".
- [`CheckInNotificationDelegate`](../../AttentionMirror/CheckIns/CheckInScheduler.swift:96)
  — on tap: `await generateIfDue(...)` **then** `presentLatest()`.
- [`TargetsListView`](../../AttentionMirror/Targets/TargetsListView.swift:107)
  — `generateIfDue` again on every `.active` scene phase.

With today's offline `TemplateWriter` that's fine: generation is a SwiftData
fetch plus string formatting, a few milliseconds, invisible. The moment the AI
writer lands — desk round trip for a key, then an OpenRouter completion with
`max_tokens: 8_000` and reasoning enabled
([`OpenRouterClient`](../../AttentionMirror/Review/OpenRouterClient.swift:114))
— the tap handler becomes a 15–60 second `await` between the banner and the
first card, on whatever network the user happens to be on. And the notification
title becomes a claim the app cannot yet back: "Your week is ready" fires even
when the week was below the evidence floor and nothing will ever be shown.

The ask, restated as invariants:

1. **Once a week**, near the Sunday close, without the user doing anything.
2. **The work happens before the notification.** Fetch the desk token, generate
   the report, persist it.
3. **The notification is the completion signal**, not a timer — and it carries
   the real headline.
4. **No notification when there is nothing to show** (below-floor weeks stay
   silent, per 0038).
5. Ideally "a cron baked into the app itself."

## Executive Summary

There is no cron on iOS. Every mechanism available is *opportunistic* — the
system decides whether and when your code runs. So the design cannot be "pick
the reliable scheduler"; it has to be **several independent wake sources racing
to satisfy one idempotent, latched piece of work**, with the notification
emitted by whichever one wins, and today's generate-on-foreground behaviour left
in place as the floor that always works.

Recommended, in three tiers that ship independently:

- **Tier 1 — `BGProcessingTask` + a self-cancelling backstop.** Register one
  background task armed for the Sunday close. When iOS runs it, generate and
  post an **immediate** notification carrying the real headline, then cancel the
  pre-scheduled backstop. When iOS doesn't run it, the backstop fires at 19:00
  and behaves exactly as today. This is a strict improvement with zero
  reliability regression, needs no server, no APNs, no StoreKit, and can land
  before the entitlement path does. **This is the whole answer for the offline
  writer, and most of the answer for the AI writer.**
- **Tier 2 — a silent push from the desk's existing cron as a second wake
  source.** [`server/src/index.ts:86`](../../server/src/index.ts:86) already
  runs `node-cron` in-process. A weekly `content-available: 1` push per
  registered device is a *second, independent* chance to run the same code, and
  it fires on a schedule we control rather than one iOS infers. Cost: the desk
  must learn a device token per subscription — a new identifier in a ledger that
  currently holds nothing but `originalTransactionId`.
- **Tier 3 — generate inside a Notification Service Extension.** The only
  design where the notification is *guaranteed* to be preceded by a generation
  attempt, because the NSE runs whenever the alert is displayed, even after a
  force-quit. Blocked today by two concrete facts, both fixable but neither
  cheap: the SwiftData store is app-local, not in the App Group
  ([`AppDatabase.swift:17`](../../AttentionMirror/Core/AppDatabase.swift:17)),
  and the Keychain item carries no access group
  ([`KeychainItem.swift`](../../AttentionMirror/Review/KeychainItem.swift:11)).
  Do not start here.

Explicitly **rejected**: having the desk generate the review and push the
content down. It is the only fully reliable design, and it breaks 0043/0044's
load-bearing invariant — *review content never touches our server* — which is
also what lets the desk log almost nothing. Not worth it.

Two bugs found along the way that this work must fix regardless of which tier
ships, because both become severe once generation can fail on a network:

- **The week-latch burns on failure.**
  [`generateIfDue`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:46)
  writes `consideredKey` *before* attempting generation and returns `nil` on any
  failure. A transient offline moment at the wrong second permanently loses that
  week. The latch must distinguish "considered and correctly produced nothing"
  from "tried and failed."
- **`ReviewStore` is `@MainActor` and file-backed with no coordination.** A
  background task and a foreground `.task` can both call `generateIfDue` for the
  same `weekEnding`; the latch is the only thing preventing a double write, and
  it is a plain `UserDefaults` read-then-write with no atomicity.

## Current State In The Repository

### The clock, as built

```mermaid
flowchart TD
  A["UNCalendarNotificationTrigger<br/>weekday 1, hour 19, repeats"] -->|fires unconditionally| B["Banner: 'Your week is ready'"]
  B -->|tap| C["CheckInNotificationDelegate<br/>CheckInScheduler.swift:96"]
  C --> D["generateIfDue(ctx:)"]
  D --> E["presentLatest()"]
  F["scenePhase == .active<br/>TargetsListView.swift:110"] --> D
  G["app .task at launch<br/>TargetsListView.swift:113"] --> D
  D -->|"below floor / no digest"| H["nil — nothing to present<br/>(banner already lied)"]
  style H stroke-dasharray: 4 3
```

| Piece | File | Today |
| --- | --- | --- |
| Week boundary | `WeeklyReviewCoordinator.swift:15` | `closeHour = 18` Sunday, `lastClose()` walks back ≤7 days |
| Notification hour | `WeeklyReviewCoordinator.swift:16` | `notifyHour = 19`, repeating calendar trigger |
| Idempotence latch | `WeeklyReviewCoordinator.swift:17` | `UserDefaults` `"wrapped.lastConsideredWeek"` |
| Digest build | [`RealWeekDigest.build`](../../AttentionMirror/Review/RealWeekDigest.swift:12) | `@MainActor`, needs a `ModelContext` |
| Writer | [`TemplateWriter`](../../AttentionMirror/Review/ReviewWriter.swift:42) | offline, deterministic, always available |
| Persistence | [`ReviewStore`](../../AttentionMirror/Wrapped/ReviewStore.swift:25) | one JSON file per week in **Application Support** (not the App Group) |
| Token exchange | [`ProvisionedKey.obtain(jws:)`](../../AttentionMirror/Review/ProvisionedKey.swift:44) | `POST /v1/key`, caches key in Keychain (this-device-only) |
| Desk | [`server/src/index.ts`](../../server/src/index.ts) | Hono + `node-cron` daily prune at 05:00 UTC |

### What does not exist yet

Verified by grep across the tree:

- **No `BackgroundTasks` import anywhere.** No `UIBackgroundModes` key in
  [`project.yml`](../../project.yml) for any target, no
  `BGTaskSchedulerPermittedIdentifiers`.
- **No push at all.** No `aps-environment` entitlement, no
  `registerForRemoteNotifications`, no `UNNotificationServiceExtension` target.
  The five entitlements rendered by [`scripts/gen.sh`](../../scripts/gen.sh)
  cover App Groups and the sandbox only.
- **No StoreKit code.** `ProvisionedKey.obtain(jws:)` takes the JWS as a
  parameter and deliberately does not import StoreKit; nothing produces one yet
  (0043 Move 1 is unstarted).
- **SwiftData is app-local.**
  [`AppDatabase`](../../AttentionMirror/Core/AppDatabase.swift:17) uses
  `ModelConfiguration(schema:isStoredInMemoryOnly: false)` with no
  `groupContainer:` — so the store lives in the app container, invisible to any
  extension. The Web/ plumbing shares an App Group via
  [`AppGroup.swift`](../../AttentionMirror/Web/AppGroup.swift) for file-drop
  inboxes only.
- **Keychain has no access group.**
  [`KeychainItem`](../../AttentionMirror/Review/KeychainItem.swift:11) queries
  by service + account with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` and
  no `kSecAttrAccessGroup`.

### The prior decision this exploration reopens

0038 ruled on exactly this, and the ruling should be read before overriding it
([`0038_[_]_AI_WEEKLY_REVIEWS.md:144`](0038_[_]_AI_WEEKLY_REVIEWS.md)):

> No `BGTaskScheduler` and no background modes anywhere. Local notifications
> only … **notify on a schedule, do the real work when the app next comes
> forward** — which avoids `BGTaskScheduler` and its whole class of "iOS never
> ran my task" bugs.

and, in Key Findings #5:

> **The server cannot own the schedule.** No accounts + on-device data means
> there is nothing for a cron to run against.

Both statements are still true. Nothing below contradicts them; the proposal is
**additive**. `BGTaskScheduler` is not adopted as *the* schedule — the calendar
notification plus foreground reconciliation stays exactly as the floor, and the
background task is a best-effort **pre-warm** whose only job is to make the
banner honest when it happens to run. The "iOS never ran my task" failure mode
is therefore not a bug in this design; it is the already-shipped behaviour.

The pattern already has a name in this repo:
[`HarnessScheduler.reconcileExpired()`](../../AttentionMirror/Harness/HarnessScheduler.swift:130)
— *"We can't run code at fire time while backgrounded, so this is where 'let it
pass' gets recorded."* The weekly review needs the same shape with one extra
edge: sometimes we *can* run code at fire time, and when we do, we should.

## External Research

### `BGAppRefreshTask` — 30 seconds, and once a day at best

The system grants roughly **30 seconds** of execution and decides scheduling
from battery, network, and — critically — *how often the user opens the app*.
Developer-forum reports converge on "no more often than once a day" on real
devices, with intervals of hours where minutes were requested, and no run at all
for apps the user opens rarely. Weekly wall-clock targeting is not something
this API promises. ([Apple forums — How accurate is
BGTaskScheduler?](https://developer.apple.com/forums/thread/725675), [Periodic
iOS background execution](https://developer.apple.com/forums/thread/724506),
[Uy Nguyen — Best
practice](https://uynguyen.github.io/2020/09/26/Best-practice-iOS-background-processing-Background-App-Refresh-Task/))

30 seconds is also uncomfortably tight for a reasoning-model completion with
`max_tokens: 8_000`.

### `BGProcessingTask` — minutes, but on the system's terms

`BGProcessingTaskRequest` grants **several minutes** and is meant for
"maintenance"-shaped work — the documented examples are Core ML training and
cleanup. It takes `requiresNetworkConnectivity` and `requiresExternalPower`; the
system tends to run these when the device is idle and charging, i.e. overnight.
`earliestBeginDate` is a floor, never a promise, and setting it too far out is a
known way to get a task that never runs. ([Andy Ibanez — Modern Background
Tasks](https://www.andyibanez.com/posts/modern-background-tasks-ios13/), [Apple
forums — earliestBeginDate prevents task from
running](https://developer.apple.com/forums/thread/134031))

For "the review is written by the time you look at your phone Monday morning,"
overnight-and-charging is not a limitation. It is the ideal window.

### `BGContinuedProcessingTask` (iOS 26) — wrong tool

New in iOS 26: dynamic registration, wildcard identifiers, GPU access, and a
system progress UI. It is explicitly for **user-initiated** work that should
survive backgrounding — the user taps "export", then leaves. It cannot be armed
for next Sunday, and the deployment target here is iOS 17
([`project.yml:7`](../../project.yml:7)). Useful later for a *manual* "generate
now" button; irrelevant to the weekly trigger. ([WWDC25 — iOS 26 background
APIs](https://dev.to/arshtechpro/wwdc-2025-ios-26-background-apis-explained-bgcontinuedprocessingtask-changes-everything-9b5))

### Silent push (`content-available: 1`) — a better clock, same lack of guarantee

Wakes the app for ~30 seconds. Throttled by the system on usage patterns and
battery; **entirely blocked in Low Power Mode**; blocked if the user turns off
Background App Refresh; and **not delivered to an app the user force-quit** until
they open it again. Guidance is to stay under a few per hour and to treat
delivery as an opportunity, not a contract — a weekly cadence is about as
system-friendly as it gets. ([Pushwoosh — silent
push](https://www.pushwoosh.com/blog/silent-push-notifications/), [Apple forums
— wake a terminated app with silent
push](https://developer.apple.com/forums/thread/741130), [Apple forums — silent
push not received when
dismissed](https://developer.apple.com/forums/thread/677597))

The important asymmetry: silent push and `BGProcessingTask` fail for *different*
reasons. Low Power Mode kills the push; a plugged-in idle phone is when the
processing task thrives. Running both is not redundancy theatre — it is genuine
coverage.

### Notification Service Extension — the only "guaranteed pre-work" hook

With `mutable-content: 1`, an alert push is routed to
`UNNotificationServiceExtension.didReceive(_:withContentHandler:)` **before it
is displayed**, with ~30 seconds to do work — including network — and the
ability to replace title and body wholesale. If the budget expires, iOS shows
the original payload, so the fallback is automatic. It runs even when the app
has been force-quit, because it is tied to alert *display*, not to app life
cycle. ([Apple — UNNotificationServiceExtension](https://developer.apple.com/documentation/usernotifications/unnotificationserviceextension),
[Apple — Modifying and presenting
notifications](https://developer.apple.com/library/archive/documentation/NetworkingInternet/Conceptual/RemoteNotificationsPG/ModifyingNotifications.html),
[STRV — intro to Notification
Service](https://www.strv.com/blog/app-extensions-introduction-to-notification-service-engineering))

Its 30-second ceiling and ~24 MB memory limit are the reasons it is Tier 3 and
not Tier 1, along with the App Group / Keychain migrations it requires here.

### APNs from the desk

Token-based auth: a `.p8` signing key plus Key ID and Team ID, signed into a
JWT, over HTTP/2. `node-apn` is the standard Node client and supports p8/JWT
directly; `@vlasky/node-apn-http2` is a drop-in on native `node:http2`. Railway
runs a long-lived process, so the connection can be reused and the existing
`node-cron` schedule extended rather than adding a service. ([node-apn](https://github.com/node-apn/node-apn),
[node-apn-http2](https://github.com/vlasky/node-apn-http2), [Apple forums —
APNs with auth key / JWT](https://forums.developer.apple.com/forums/thread/64151))

### StoreKit in an extension

`Transaction.currentEntitlements` is the supported path for entitlement state
and works offline against cached transactions; using StoreKit from an app
extension is not clearly documented and is best avoided.
([WWDC25 — What's new in StoreKit](https://developer.apple.com/videos/play/wwdc2025/241/),
[Apple forums — currentEntitlements without
internet](https://developer.apple.com/forums/thread/706450))

The clean answer for any extension-based tier: the **app** owns StoreKit,
refreshes the desk key on foreground, and stores it in a Keychain **access
group**; the extension never touches StoreKit and simply reads the cached key.
That also matches how `ProvisionedKey` is already shaped — it takes a JWS in and
hands a key to the Keychain.

## Key Findings

1. **There is no cron on iOS, and asking for one is the wrong frame.** Every
   mechanism is discretionary. The design that works is *idempotent latched
   work + several racing wake sources + notification-as-output*.
2. **The notification and the generation must swap places.** The notification
   should be `add`-ed by the code path that just finished writing the review,
   with the real headline in the body. The calendar trigger degrades to a
   backstop that is *cancelled on success*.
3. **`BGProcessingTask` beats `BGAppRefreshTask` here.** Minutes instead of 30
   seconds, and its natural window — idle and charging, overnight — is precisely
   "written before you wake up Monday." The review is not time-critical to the
   minute; it is time-critical to the *day*.
4. **Nothing regresses if the background task never runs.** Keep
   `generateIfDue` on `.active` and on notification tap. Worst case is today's
   behaviour, which already ships.
5. **The desk's cron is already there** ([`index.ts:86`](../../server/src/index.ts:86)),
   and a weekly silent-push fan-out is a small addition to it — but it forces a
   real privacy decision: a device token per subscription is a new
   pseudonymous identifier in a ledger whose current boast is
   `originalTransactionId` and nothing else.
6. **Server-side generation is the only reliable design and must still be
   rejected**, because it inverts 0043's core invariant. Say no once, clearly,
   so it stops coming up.
7. **Two existing defects become severe with a network writer**: the
   fail-burns-the-week latch (`WeeklyReviewCoordinator.swift:46`) and the
   uncoordinated `@MainActor` file store. Fix both as part of this.
8. **Tier 3 has a hard prerequisite nobody has paid for yet**: moving SwiftData
   into the App Group. That is a data migration on real users' stores, not a
   config flag — and it is also a prerequisite the 0042 history layer may want
   anyway, so it should be priced as its own piece of work.
9. **A user-authored Shortcuts automation is a legitimate escape hatch.** The
   repo already asks users to build Shortcuts automations for interception
   (0031) and ships an `AppIntent` surface
   ([`ShortcutsApp.swift`](../../AttentionMirror/Core/ShortcutsApp.swift),
   [`Intents/`](../../AttentionMirror/Intents)). A "Generate my weekly review"
   intent plus a personal automation at Sunday 18:05 is the *only* option on
   this list with user-controlled timing — and it costs one intent to expose.

## Options And Tradeoffs

```mermaid
flowchart LR
  subgraph Wake["Wake sources (race, all optional)"]
    A["BGProcessingTask<br/>armed for the close"]
    B["Silent push<br/>desk cron, Sun 18:30 local"]
    C["scenePhase .active<br/>(ships today)"]
    D["Notification tap<br/>(ships today)"]
    E["Shortcuts AppIntent<br/>(user-authored)"]
  end
  A --> W["generateIfDue()<br/>idempotent, latched per weekEnding"]
  B --> W
  C --> W
  D --> W
  E --> W
  W -->|produced a review| N["post immediate notification<br/>with the real headline<br/>+ cancel backstop"]
  W -->|below floor| S["stay silent<br/>+ cancel backstop"]
  W -->|failed| R["leave backstop armed,<br/>retry on next wake"]
```

| Option | Reliability | Latency at tap | Server work | New entitlements | Privacy cost | Verdict |
| --- | --- | --- | --- | --- | --- | --- |
| **0. Today** — calendar notify, generate on tap | notification: high; *content*: none | full generation (15–60 s with AI) | none | none | none | the floor, keep it |
| **1. `BGProcessingTask` pre-warm** | opportunistic; good on charging/idle | zero when it ran | none | `processing` background mode | none | **ship first** |
| 1b. `BGAppRefreshTask` instead | opportunistic, ≤1×/day | zero when it ran | none | `fetch` background mode | none | 30 s too tight for the AI writer; use as a *second* request, not the primary |
| **2. Silent push from desk cron** | opportunistic; dies in Low Power Mode / force-quit | zero when it ran | token table, APNs, fan-out | `aps-environment`, `remote-notification` | **device token per subscription** | **ship second**, with the desk deployed |
| 3. NSE generates inline | highest — runs whenever the alert displays | zero, always | same as 2 | + NSE target, Keychain group | same as 2 | needs SwiftData in the App Group first |
| 4. Desk generates + pushes content | total | zero | large | as 2 | **breaks 0043** — digest content on our server | **reject** |
| 5. Shortcuts personal automation | user-controlled, precise | zero | none | none | none | cheap opt-in extra; not a default |
| 6. `BGContinuedProcessingTask` | n/a | n/a | none | iOS 26 | none | wrong API — user-initiated only |

### Why not just make the backstop notification honest?

A tempting minimal fix: keep everything, but instead of a *repeating* trigger,
re-schedule a one-shot each week whose body depends on whether a review exists.
That fixes the lying banner but not the tap latency — and it cannot, because at
scheduling time (Sunday, from the previous foreground) the review has not been
generated. Honest copy is necessary; it is not sufficient.

### Why `BGProcessingTask` and not both request types at once?

Both, actually — but ordered. Submit a `BGProcessingTaskRequest`
(`requiresNetworkConnectivity = true`, `requiresExternalPower = false`) for the
long-form attempt, *and* a `BGAppRefreshTaskRequest` as a cheap second chance.
Two identifiers, one handler body; whichever fires first does the work and the
other no-ops on the latch. iOS permits multiple pending requests with distinct
identifiers, and the marginal cost is a few lines.

`requiresExternalPower = false` is deliberate: `true` gets a longer, calmer
window but excludes every user who does not charge overnight near a Sunday. The
work is one HTTP request and a JSON write, not Core ML training.

## Recommendation

**Land Tier 1 now, as a self-contained change with no server dependency. Fix
the two latch/coordination defects in the same pass. Revisit Tier 2 when the
desk is actually deployed and StoreKit exists. Treat Tier 3 as gated on a
separate "SwiftData into the App Group" piece of work, and only pursue it if
telemetry says Tier 1 + 2 miss too often.**

### The target sequence

```mermaid
sequenceDiagram
  autonumber
  participant iOS as iOS scheduler
  participant App as App (background)
  participant SD as SwiftData / RealWeekDigest
  participant Desk as Entitlement desk
  participant OR as OpenRouter
  participant UN as UNUserNotificationCenter
  participant U as User

  Note over App: Sunday 18:00 — week closes.<br/>Requests were armed at the last foreground.
  iOS->>App: launch, BGProcessingTask handler
  App->>App: generateIfDue(weekEnding) — latch check
  App->>SD: RealWeekDigest.build(ctx:, now: close)
  alt below evidence floor
    App->>UN: cancel the 19:00 backstop
    App->>App: latch = considered, produced nothing
    Note over U: silence — the correct output (0038)
  else has a week
    App->>Desk: POST /v1/key { jws }
    Desk-->>App: { key, model }
    App->>OR: generate(digest, prompt, model)
    OR-->>App: structured review + deck copy
    App->>App: ReviewStore.save(StoredReview)
    App->>UN: cancel backstop; add immediate notification<br/>title = review.headline
    UN-->>U: "142 reaches across 4 apps this week."
    U->>App: tap → WrappedReviewRouter.presentLatest()
    Note over App: no await, no spinner — already on disk
  end
  App->>iOS: setTaskCompleted(success:) + re-arm next week
```

### The state machine, with the failure edges that matter

```mermaid
stateDiagram-v2
  [*] --> Armed: last foreground armed BG requests<br/>+ scheduled the 19:00 backstop
  Armed --> Working: BG task runs (or silent push, or foreground)
  Armed --> BackstopFired: nothing ran by 19:00
  BackstopFired --> Working: user taps the generic banner
  Working --> Silent: below evidence floor
  Working --> Ready: generated + persisted
  Working --> Retryable: desk 5xx / offline / OpenRouter timeout
  Retryable --> Working: next wake source (latch NOT burned)
  Retryable --> Floor: deadline passed → TemplateWriter over the same digest
  Floor --> Ready
  Silent --> [*]: backstop cancelled, week latched
  Ready --> [*]: backstop cancelled, notification posted with headline
```

`Retryable --> Working` is the edge today's code gets wrong, and
`Retryable --> Floor` is what keeps a bad network week from producing nothing at
all: the digest is already a complete, true report; the template renderer over
the same struct is a worse essay and an equally honest one (0038's
`Failed --> Ready`).

### Notification copy

The banner should say something only a generated review could say. `headline` is
already exactly one sentence of verbatim-numeral fact
([`TemplateWriter.write`](../../AttentionMirror/Review/ReviewWriter.swift:50)),
so:

- title: `Your week is ready`
- body: `review.headline`
- `userInfo`: `["weeklyReview": true, "weekEnding": weekEnding]` — so the tap
  handler presents *that* week rather than `latest`, which matters once 0042's
  history layer exists.

The backstop keeps a deliberately weaker line, because when it fires we do not
know there is anything to show — something like "Your week is ready to look at"
rather than a claim about content. And `interruptionLevel` stays
`.active`/default: a weekly reflection is not time-sensitive, and
`.timeSensitive` needs its own entitlement for no benefit here.

## Example Code

### `BackgroundReviewTask.swift` (new)

```swift
import BackgroundTasks
import UserNotifications

/// The weekly pre-warm (0050). iOS has no cron; this is one of several
/// opportunistic wake sources racing to satisfy the same latched work. If it
/// never runs, `WeeklyReviewCoordinator`'s 19:00 backstop and the foreground
/// reconciliation still deliver the review — this only makes the banner honest.
enum BackgroundReviewTask {
    /// Two identifiers, one body: `processing` buys minutes for the model call,
    /// `refresh` is a cheap second chance. Both must be listed in
    /// BGTaskSchedulerPermittedIdentifiers.
    static let processingId = "com.attentionmirror.review.weekly.processing"
    static let refreshId    = "com.attentionmirror.review.weekly.refresh"

    /// Must be called before the app finishes launching — from
    /// `AttentionMirrorApp.init()`, not a `.task`.
    static func register() {
        for id in [processingId, refreshId] {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
                handle(task)
            }
        }
    }

    /// Arm for the *next* close. Called on every foreground: submitting again
    /// replaces the pending request of the same identifier, so it cannot stack.
    static func arm(now: Date = Date()) {
        guard let next = WeeklyReviewCoordinator.nextClose(now: now) else { return }

        let processing = BGProcessingTaskRequest(identifier: processingId)
        processing.earliestBeginDate = next
        processing.requiresNetworkConnectivity = true
        // Deliberately false: most people don't charge near a Sunday evening,
        // and this is one HTTP request, not on-device training.
        processing.requiresExternalPower = false

        let refresh = BGAppRefreshTaskRequest(identifier: refreshId)
        refresh.earliestBeginDate = next

        for request in [processing as BGTaskRequest, refresh as BGTaskRequest] {
            do { try BGTaskScheduler.shared.submit(request) }
            catch { /* simulator, or Background App Refresh off — the floor covers us */ }
        }
    }

    private static func handle(_ task: BGTask) {
        let work = Task { @MainActor in
            let stored = await WeeklyReviewCoordinator.generateIfDue(
                ctx: AppDatabase.shared.context)
            await WeeklyReviewCoordinator.announce(stored)
            arm()                                  // re-arm for next week
            task.setTaskCompleted(success: stored != nil)
        }
        // iOS reclaims the process when the budget runs out; leave the review
        // unlatched so the next wake source retries.
        task.expirationHandler = {
            work.cancel()
            task.setTaskCompleted(success: false)
        }
    }
}
```

### `WeeklyReviewCoordinator` — the three changes

```swift
extension WeeklyReviewCoordinator {
    /// The next Sunday-18:00 strictly after `now` — what the BG requests arm for.
    static func nextClose(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        for daysAhead in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: daysAhead, to: now),
                  calendar.component(.weekday, from: day) == 1 else { continue }
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = closeHour
            if let close = calendar.date(from: comps), close > now { return close }
        }
        return nil
    }

    /// The notification as an *output*. Called by whichever wake source won.
    /// Silence is a valid result: a below-floor week says nothing, and the
    /// backstop is cancelled either way so it cannot contradict us.
    @MainActor
    static func announce(_ stored: StoredReview?) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [backstopId])

        guard let stored,
              await center.notificationSettings().authorizationStatus == .authorized,
              !QuietHours.isNow                       // 0004's rule, honoured here too
        else { return }

        let content = UNMutableNotificationContent()
        content.title = "Your week is ready"
        content.body = stored.review.headline        // verbatim digest facts
        content.userInfo = ["weeklyReview": true, "weekEnding": stored.weekEnding]

        // nil trigger == deliver now, which is the whole point of this change.
        try? await center.add(UNNotificationRequest(
            identifier: "weekly-review-\(stored.weekEnding)",
            content: content, trigger: nil))
    }
}
```

And the latch, which currently burns on failure
([`WeeklyReviewCoordinator.swift:44`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:44)):

```swift
// BEFORE — a transient network blip permanently loses the week.
guard store.review(for: weekEnding) == nil,
      UserDefaults.standard.string(forKey: consideredKey) != weekEnding
else { return nil }
UserDefaults.standard.set(weekEnding, forKey: consideredKey)   // ← too early
guard var digest = RealWeekDigest.build(ctx: ctx, now: close) else { return nil }
guard var review = try? await TemplateWriter().write(digest) else { return nil }

// AFTER — latch only the two terminal outcomes; leave failure retryable.
guard store.review(for: weekEnding) == nil,
      UserDefaults.standard.string(forKey: consideredKey) != weekEnding
else { return nil }

guard var digest = RealWeekDigest.build(ctx: ctx, now: close) else {
    latch(weekEnding)                     // no week to review: terminal, silent
    return nil
}
digest.lastHeadline = store.headlineBefore(weekEnding)

let review: WeeklyReview
do { review = try await writer.write(digest) }
catch ReviewError.belowEvidenceFloor {
    latch(weekEnding); return nil         // terminal, silent (0038)
} catch {
    // Retryable. Past the deadline, fall to the offline floor rather than
    // shipping nothing (0038's Failed --> Ready edge).
    guard now > close.addingTimeInterval(deadlineHours * 3600),
          let floor = try? await TemplateWriter().write(digest)
    else { return nil }                   // latch untouched — retry next wake
    review = floor
}
latch(weekEnding)
// ... compose deck, save, return
```

### `project.yml` — the background mode and identifiers

```yaml
  AttentionMirror:
    info:
      path: AttentionMirror/Info.plist
      properties:
        # 0050 — the weekly pre-warm. `processing` buys minutes for the model
        # call; `fetch` is the cheap second chance. Neither is the schedule —
        # the 19:00 backstop notification still is.
        UIBackgroundModes:
          - processing
          - fetch
        BGTaskSchedulerPermittedIdentifiers:
          - com.attentionmirror.review.weekly.processing
          - com.attentionmirror.review.weekly.refresh
```

Registration must happen before launch finishes — so in
[`AttentionMirrorApp.init()`](../../AttentionMirror/App/AttentionMirrorApp.swift:15),
alongside the existing `-previewPaused` handling, not in the `.task` block where
`HarnessScheduler.registerCategory()` lives. Arming goes next to the existing
`generateIfDue` calls in
[`TargetsListView`](../../AttentionMirror/Targets/TargetsListView.swift:107).

### Tier 2 — the desk side (deferred)

The ledger gains one table, keyed on the identifier it already holds, plus the
device's local UTC offset so the fan-out can hit *their* Sunday evening:

```ts
// server/src/db.ts — 0050. A device token is a new pseudonymous identifier;
// it is rotated by iOS, and it is deleted on 410 Unregistered and on prune.
export const devices = pgTable("devices", {
  token: text("token").primaryKey(),
  originalTransactionId: text("original_transaction_id").notNull(),
  utcOffsetMinutes: integer("utc_offset_minutes").notNull().default(0),
  updatedAt: timestamp("updated_at", { withTimezone: true }).notNull().defaultNow(),
});
```

```ts
// server/src/index.ts — hourly tick; each device is nudged once, in the hour
// that is 18:30 local for it. Reuses the existing in-process cron.
cron.schedule("30 * * * *", async () => {
  const rows = await ledger.devicesDueForWeeklyNudge(new Date());
  for (const row of rows) {
    // content-available only: no alert, no sound. The *app* decides whether
    // there is anything worth showing, and posts its own local notification.
    await apns.sendSilent(row.token).catch((e) => {
      if (e.reason === "Unregistered") return ledger.forgetDevice(row.token);
      log.warn({ err: String(e) }, "weekly nudge failed");
    });
  }
});
```

`POST /v1/device { jws, token, utcOffsetMinutes }` reuses `issueKey`'s
verification so an unentitled device cannot register, and the daily prune
already knows how to forget lapsed subscriptions — it just gains a
`delete from devices` alongside `clearKey`.

The app side is `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)`
calling the same `generateIfDue` + `announce` pair, with a 25-second budget
guard.

## Risks And Open Questions

- **This adds a background mode to an app whose pitch is restraint.** `processing`
  + `fetch` show up in the App Store listing's data/behaviour surface and in the
  user's Background App Refresh toggle. Is "the review is pre-written" worth
  that? Argument for: the alternative is a 30-second spinner on the one screen
  the product is named after. Argument against: it is the first thing in this
  app that runs without the user present.
- **App Review may ask what the background mode is for.** `processing` for a
  once-weekly local summarisation is squarely legitimate, but the answer should
  be written down before submission.
- **Device tokens change the desk's privacy story.** Today's claim is
  "`originalTransactionId` and nothing else." A token is device-scoped and
  rotating, not a name — but it is a per-device identifier, and the honest
  framing is "the desk knows a device exists and when its Sunday is." That
  belongs in the privacy copy before Tier 2 ships, not after. **Open question:
  is the reliability gain worth it, or is Tier 1 + foreground reconciliation
  actually enough?** This should be measured, not assumed.
- **Timezone drift.** A user who flies from London to Los Angeles on Saturday
  gets a `nextClose` computed in the old zone. `Calendar.current` recomputes on
  the next foreground, and `lastClose` is tolerant, but the armed
  `earliestBeginDate` is a fixed instant. Acceptable — worst case the pre-warm
  is a few hours off and the backstop covers it.
- **Where does the JWS come from in the background?** `Transaction.currentEntitlements`
  works offline against cached transactions, so a background task in the app
  process should be fine. Unverified against a real device with a sandbox
  subscription, and it cannot be verified until 0043 Move 1 exists. If it turns
  out to be unreliable while backgrounded, cache the JWS on the last foreground
  — it is signed by Apple and short-lived enough to be safe in the Keychain.
- **Double generation — confirmed real, and fixed.** The guess below was wrong:
  `@MainActor` is *not* sufficient. `generateIfDue` suspends at
  `await writer.write(digest)`, and a second `@MainActor` caller arriving during
  that suspension passes the stored-review and latch checks against state the
  first caller has not written yet. Observed live in the Simulator — the app's
  `.task` and `TargetsListView`'s raced 0.27 s apart and *both* generated the
  week. Harmless with the offline template (identical output, second write
  overwrites the first), but two paid model calls and two banners once the AI
  writer ships. Fixed with a `@MainActor` in-flight set inserted before the
  first suspension point, and `testConcurrentCallersGenerateTheWeekExactlyOnce`
  fails without it.

  Original (incorrect) reasoning, kept because the failure mode is instructive:
  *"The `UserDefaults` latch is read-then-write with no atomicity, and
  `ReviewStore.save` is a plain file write. Both actors are `@MainActor`, which
  serialises them within a process — so this is probably sufficient."* Actor
  isolation serialises **statements**, not **transactions** across an `await`.
- **`BGTaskScheduler` cannot be tested normally.** The debugger's
  `_simulateLaunchForTaskWithIdentifier:` private call is the standard trick;
  plan on it, and keep the handler body thin enough that its logic is unit
  testable without the framework.
- **What is the deadline for falling to the template floor?** Proposed above as
  `close + deadlineHours`. If it is too short, a user with the AI writer gets
  template output on a flaky Sunday; too long, and the review shows up Tuesday.
  Monday 09:00 local is probably the honest answer, but it should be a named
  constant with a comment, not a guess buried in a `catch`.
- **Should the backstop notification exist at all once Tier 1 ships?** Keeping
  it means occasionally showing a weaker banner. Dropping it means a user whose
  BG task never runs gets *no* weekly prompt at all — strictly worse than today.
  Keep it.

## Implementation Checklist

**Tier 0 — fix what's already broken (no new capabilities)**

- [x] `generateIfDue`: move the latch write after the outcome is known; latch
      only "no digest" and `belowEvidenceFloor`, leave transport failures
      retryable
- [x] Add a `deadlineHours` constant and the `Retryable --> Floor` fall-back to
      `TemplateWriter` past the deadline
- [x] Take the writer as a parameter (`writer: ReviewWriter = TemplateWriter()`)
      so the AI writer and the tests can substitute one
- [x] Unit tests: fail-then-retry generates; below-floor latches and stays
      silent; deadline passes → template floor; second call for the same week
      is a no-op

**Tier 1 — the background pre-warm**

- [x] `WeeklyReviewCoordinator.nextClose(now:calendar:)` + tests across a
      Sunday boundary, a DST change, and a leap into a new month
- [x] `WeeklyReviewCoordinator.announce(_:)` — cancel the backstop, post an
      immediate notification with `review.headline`, respect `QuietHours` and
      authorization status
- [x] Rename the backstop to a stable `backstopId`, keep the repeating
      calendar trigger, and weaken its body copy so it claims nothing about
      content
- [x] New `AttentionMirror/Review/BackgroundReviewTask.swift` with `register()`,
      `arm(now:)`, and a thin `handle(_:)`
- [x] `project.yml`: `UIBackgroundModes: [processing, fetch]` and
      `BGTaskSchedulerPermittedIdentifiers` on the `AttentionMirror` target only
      (not the Mac target, not the appexes); run `scripts/gen.sh`
- [x] `BackgroundReviewTask.register()` in `AttentionMirrorApp.init()`
- [x] `BackgroundReviewTask.arm()` beside the existing `generateIfDue` calls in
      `TargetsListView` (`.task` and `scenePhase == .active`)
- [x] Tap handler: read `userInfo["weekEnding"]` and present *that* week, not
      `latest`
- [x] `#if DEBUG` `-previewWeeklyBackground` launch arg that runs the handler
      body inline, so the whole path is exercisable in the Simulator

Added during implementation, once the code met the Simulator:

- [x] A `@MainActor` in-flight set in `generateIfDue`, entered before the first
      suspension point — two concurrent callers were each generating the week
      (see Risks). `testConcurrentCallersGenerateTheWeekExactlyOnce` fails
      without it.
- [x] `announce` cancels the backstop **only when it has something to say**, and
      `shouldArmBackstop` holds the re-arm back until the backstop's own hour has
      passed. A repeating trigger cannot skip one occurrence, so an unconditional
      cancel-then-re-add fires a weaker duplicate the same evening — and
      cancelling on an empty result would drop the floor entirely for a user who
      never foregrounds again.
- [x] `QuietHours.isQuiet(_:)` / `end(after:)`, so the announcement is **delayed
      to 08:00** rather than suppressed. Suppressing it would mean a review
      generated at 3am — the pre-warm's most likely window — announces never,
      with the backstop already cancelled.
- [x] `ReviewWriter.name`, so a review that falls back to the floor mid-flight
      records `"template"` instead of the model that failed.

**Tier 2 — the desk nudge (blocked on 0043 Move 1 + a deployed desk)**

- [ ] Decide, in writing, whether a device token in the ledger is acceptable;
      update the privacy copy first if yes
- [ ] APNs key (`.p8`), Key ID, Team ID → Railway env; add `node-apn`
- [ ] `devices` table + Drizzle migration; `POST /v1/device { jws, token,
      utcOffsetMinutes }` reusing `issueKey`'s verification
- [ ] Extend the daily prune to forget devices for lapsed subscriptions
- [ ] Hourly cron: silent push to devices whose local time is 18:30, once per
      week per device; drop tokens on `410 Unregistered`
- [ ] App: `aps-environment` entitlement + `remote-notification` background mode,
      `registerForRemoteNotifications`, token → `POST /v1/device` on foreground
- [ ] Silent-push handler → `generateIfDue` + `announce`, with a 25 s guard

**Tier 3 — NSE inline generation (gated, do not start)**

- [ ] Separate piece of work: move SwiftData into the App Group
      (`ModelConfiguration(groupContainer:)`) with a migration for existing
      stores, and move `ReviewStore`'s directory alongside it
- [ ] Keychain access group on `KeychainItem` + keychain-sharing entitlement
- [ ] NSE target, `mutable-content: 1` on the desk's alert push, 30 s budget
      with the original payload as the automatic fallback

## Validation Checklist

Verifiable here (Simulator, unit tests, builds):

- [x] With `BGTaskScheduler` unavailable — the Simulator, which is also what
      Background App Refresh **off** looks like to `submit()` — the app behaves
      exactly as it does today: generation happens on foreground, cards show, no
      crash from the swallowed `submit` throw
- [x] `-previewWeeklyBackground` runs the pre-warm's exact handler body: the
      review lands on disk (`writer: "template"`, one file for `2026-07-19`) and
      the banner appears within seconds carrying the real headline — verified
      twice by screenshot ("Your week is ready" / "70 reaches across 2 apps this
      week.", delivered `now`)
- [x] A below-floor / no-digest week produces no notification and latches
      (`testAWeekWithNoReachesLatchesAndStaysSilent`, plus
      `testBelowEvidenceFloorIsSilentNotRetryable`). **Amended from the original
      line**: the backstop is deliberately *not* cancelled in this case — see the
      implementation note above
- [x] A transport failure before the deadline leaves the latch unset so the next
      wake source retries (`testTransportFailureBeforeTheDeadlineRetries`) —
      the unit-test form of the airplane-mode check, since the AI writer does
      not exist yet
- [x] Past the deadline the template floor generates and records
      `writer == "template"`
      (`testTransportFailurePastTheDeadlineFallsToTheTemplateFloor`, and
      `writer: template` in the stored JSON on device)
- [x] Concurrent callers generate the week exactly once
      (`testConcurrentCallersGenerateTheWeekExactlyOnce` — confirmed to fail
      without the in-flight guard)
- [x] The backstop's re-arm rule holds inside the duplicate window and releases
      once its hour passes (`testBackstopIsHeldBackAfterAnAnnounceUntilItsHourPasses`,
      `testBackstopAlwaysArmsWhenNothingWasAnnounced`)
- [x] Quiet hours delay the announcement to 08:00 rather than swallowing it
      (`testQuietHoursDelaysTheAnnouncementToBreakfast`)
- [x] `nextClose` is local 18:00 across a Sunday boundary, a DST transition, and
      month/year boundaries (four tests)
- [x] 148 unit tests green; `AttentionMirror` and `AttentionMirrorMac` both build
- [x] `UIBackgroundModes` and `BGTaskSchedulerPermittedIdentifiers` are present
      in the built iOS `Info.plist` and **absent** from the Mac target's
      (`plutil -extract` on both products); `BackgroundReviewTask` is
      `#if os(iOS)`-guarded so the Mac target — which compiles all of
      `AttentionMirror/`, per [`project.yml:183`](../../project.yml:183) —
      still builds

Device-only, still open (a Simulator cannot answer these):

- [ ] Debugger `_simulateLaunchForTaskWithIdentifier:` on a real device: the BG
      handler actually fires, and `getPendingNotificationRequests` confirms the
      backstop is gone afterwards (the Simulator keeps both queues out of reach,
      and `submit()` throws there, so `pendingTaskRequests()` is always empty)
- [ ] Re-arming does not stack: after ten foregrounds,
      `getPendingTaskRequests()` shows exactly two
- [ ] Tapping the ready notification presents instantly — no spinner, verified
      by breakpointing that no `URLSession` task is created on the tap path
- [ ] Tapping an *older* week's notification (with 0042's history) presents that
      week, not `latest`
- [ ] Force-quit the app on Saturday, leave it closed: confirm the documented
      behaviour (no BG launch, backstop still fires) rather than assuming it
- [ ] Low Power Mode: Tier 1 degrades to the backstop; when Tier 2 lands,
      confirm the silent push is dropped and nothing breaks
- [ ] Airplane mode with a real AI writer, once 0043 Move 1 exists
- [ ] Overnight soak on a real device across a real Sunday, twice: record
      whether the pre-warm ran, and at what hour — this is the measurement that
      decides whether Tier 2 is worth its privacy cost
- [ ] Desk logs after a Tier 2 fan-out contain no device tokens and no digest
      content (`grep` the Railway logs)

## References

Repo:

- [`WeeklyReviewCoordinator.swift`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift) ·
  [`ReviewStore.swift`](../../AttentionMirror/Wrapped/ReviewStore.swift) ·
  [`ReviewWriter.swift`](../../AttentionMirror/Review/ReviewWriter.swift) ·
  [`RealWeekDigest.swift`](../../AttentionMirror/Review/RealWeekDigest.swift)
- [`ProvisionedKey.swift`](../../AttentionMirror/Review/ProvisionedKey.swift) ·
  [`KeychainItem.swift`](../../AttentionMirror/Review/KeychainItem.swift) ·
  [`OpenRouterClient.swift`](../../AttentionMirror/Review/OpenRouterClient.swift)
- [`CheckInScheduler.swift`](../../AttentionMirror/CheckIns/CheckInScheduler.swift) ·
  [`HarnessScheduler.swift`](../../AttentionMirror/Harness/HarnessScheduler.swift) ·
  [`CheckInModels.swift:103`](../../AttentionMirror/CheckIns/CheckInModels.swift:103) (`QuietHours`)
- [`AppDatabase.swift`](../../AttentionMirror/Core/AppDatabase.swift) ·
  [`AppGroup.swift`](../../AttentionMirror/Web/AppGroup.swift) ·
  [`project.yml`](../../project.yml) · [`scripts/gen.sh`](../../scripts/gen.sh)
- [`server/src/index.ts`](../../server/src/index.ts) ·
  [`server/src/desk.ts`](../../server/src/desk.ts) ·
  [`server/src/db.ts`](../../server/src/db.ts) ·
  [`server/src/env.ts`](../../server/src/env.ts)
- Prior explorations: [0038 AI weekly reviews](0038_[_]_AI_WEEKLY_REVIEWS.md) ·
  [0042 history layer](0042_[_]_HISTORY_LAYER_AND_REVIEW_MEMORY.md) ·
  [0043 production AI access](0043_[_]_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md) ·
  [0044 entitlement server](0044_[_]_ENTITLEMENT_SERVER_ON_RAILWAY.md) ·
  [0045 wrapped cards](0045_[_]_WRAPPED_WEEKLY_REVIEW_CARDS.md)

Apple:

- [BGTaskScheduler](https://developer.apple.com/documentation/backgroundtasks/bgtaskscheduler) ·
  [BGProcessingTaskRequest](https://developer.apple.com/documentation/backgroundtasks/bgprocessingtaskrequest) ·
  [BGAppRefreshTaskRequest](https://developer.apple.com/documentation/backgroundtasks/bgapprefreshtaskrequest)
- [UNNotificationServiceExtension](https://developer.apple.com/documentation/usernotifications/unnotificationserviceextension) ·
  [Modifying and presenting notifications](https://developer.apple.com/library/archive/documentation/NetworkingInternet/Conceptual/RemoteNotificationsPG/ModifyingNotifications.html)
- [WWDC25 — What's new in StoreKit and In-App Purchase](https://developer.apple.com/videos/play/wwdc2025/241/)

Forums and prior art:

- [How accurate is BGTaskScheduler?](https://developer.apple.com/forums/thread/725675) ·
  [Periodic iOS background execution](https://developer.apple.com/forums/thread/724506) ·
  [earliestBeginDate prevents a task from running](https://developer.apple.com/forums/thread/134031)
- [Wake a terminated app using silent push](https://developer.apple.com/forums/thread/741130) ·
  [Silent push not received when dismissed](https://developer.apple.com/forums/thread/677597) ·
  [Pushwoosh — silent push notifications](https://www.pushwoosh.com/blog/silent-push-notifications/)
- [StoreKit 2 currentEntitlements without internet](https://developer.apple.com/forums/thread/706450)
- [Andy Ibanez — Modern background tasks in iOS 13](https://www.andyibanez.com/posts/modern-background-tasks-ios13/) ·
  [Uy Nguyen — Background app refresh best practice](https://uynguyen.github.io/2020/09/26/Best-practice-iOS-background-processing-Background-App-Refresh-Task/)
- [WWDC25 — BGContinuedProcessingTask](https://dev.to/arshtechpro/wwdc-2025-ios-26-background-apis-explained-bgcontinuedprocessingtask-changes-everything-9b5)
- [node-apn](https://github.com/node-apn/node-apn) ·
  [node-apn-http2](https://github.com/vlasky/node-apn-http2) ·
  [APNs with auth key / JWT](https://forums.developer.apple.com/forums/thread/64151) ·
  [STRV — intro to Notification Service extensions](https://www.strv.com/blog/app-extensions-introduction-to-notification-service-engineering)
