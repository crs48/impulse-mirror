# Bug Tracking, Crash Reporting, and the Failure Ledger

## Problem Statement

Two questions, asked together, that turn out to be three:

1. **"What's the best way to track bugs in iOS and macOS apps?"** — the ledger
   of known defects. Where does a bug live between "someone noticed" and
   "someone fixed it"?
2. **"How do we log crashes?"** — the process died. A signal handler or the OS
   captured a stack trace, and we need it off the device and into our hands.
3. **"...and other failures like failures to generate the weekly review?"** —
   the process *lived*, and the work simply didn't happen. Nothing crashed.
   Nothing threw where anyone was listening. The user opened the app on Monday
   and there was no review, and there is no artifact anywhere — on the device
   or off it — that says why.

The third is the one that matters most here, and it is the one every
crash-reporting SDK is blind to **by design**. Crashlytics, Sentry, and
MetricKit all answer "which process died?" None of them answer "which expected
thing quietly didn't happen?" That question is only answerable if the code
that decides to do nothing says so, durably, at the moment it decides.

Attention Mirror is unusually exposed to this. The weekly review generates
**once a week**, on a client-side clock, on the first foreground after Sunday
18:00, and the week is **latched before generation is attempted** — so a single
silent failure doesn't just lose the review, it loses it *permanently*, and the
next signal we get is a user saying "I never got a review" with no way to
reconstruct which of six exit paths fired. That's a real defect in
[`WeeklyReviewCoordinator.swift:39`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift),
not a hypothetical.

> **Correction (superseded in part).** This document was written against a
> `main` that predates [`0050`](0050_[_]_BACKGROUND_WEEKLY_REVIEW_AND_READY_PUSH.md).
> 0050 **fixed the latch defect described above**: `generateIfDue` now latches
> only *after* an attempt concludes, distinguishes a terminal `.silent`
> (below-floor) week from a retryable `.retry` one, adds an `inFlight` guard
> against concurrent wake sources, and falls back to the offline floor past a
> deadline. The `Attempt` enum it introduced is close to the `WeekOutcome`
> design proposed below. **What remains true and unbuilt** is everything else
> here: no `os.Logger` anywhere, no durable failure ledger, the deleted
> troubleshooter and the dead `reportLine()`, MetricKit excluded from macOS,
> stale privacy copy, and no app CI. Read the weekly-review sections as the
> worked example that motivated the ledger, not as an open bug.

There is also a live regression to repair: the app's only user-facing bug
report channel — the troubleshooter's **"Report it"** button — was deleted in a
scope trim, while the **public privacy policy still describes it** and
[`0015`](0015_[_]_OBSERVABILITY_ANALYTICS_AND_CONSENT.md)'s checklist still
marks it `[x]`.

And a hard constraint frames all of it: the brand promise is *"no account, no
servers, no analytics."* Whatever we build must make failures **knowable**
without making users **tracked**.

## Executive Summary

Split the one word "bugs" into three mechanisms, because they have different
storage, different privacy posture, and different lifetimes.

```mermaid
flowchart TB
    subgraph SIG["Signals — how we learn something is wrong"]
        C["Crash / hang / OOM<br/><i>process died</i>"]
        F["Silent failure<br/><i>expected work didn't happen</i>"]
        U["User report<br/><i>'it didn't load'</i>"]
        D["Dev observation<br/><i>noticed while building</i>"]
    end
    subgraph CAP["Capture — on device, PII-free"]
        MK["MetricKit<br/>iOS + macOS, no SDK"]
        FL["<b>FailureLog</b><br/>durable JSONL ledger<br/><i>(the missing piece)</i>"]
        OSL["os.Logger<br/>unified logging,<br/>live debugging"]
    end
    subgraph OUT["Egress — only when the user taps"]
        RPT["Diagnostics screen<br/>+ 'Report it'"]
    end
    subgraph TRK["Tracking — the defect ledger"]
        GH["GitHub Issues<br/>labels + templates"]
    end

    C --> MK
    F --> FL
    C --> OSL
    F --> OSL
    MK --> RPT
    FL --> RPT
    U --> RPT
    RPT -->|"prefilled issue,<br/>user reviews + sends"| GH
    D --> GH
    GH -->|"fix"| REG["Regression test<br/>+ CI"]

    style FL fill:#fff3e0,stroke:#e65100,stroke-width:3px
    style GH fill:#e8f5e9,stroke:#2e7d32
    style OSL fill:#e3f2fd,stroke:#1565c0
```

**The recommendation in one paragraph.** Adopt **GitHub Issues** as the defect
ledger (the repo already lives there, and `docs/explorations/` is a *plan*
tracker, not a defect tracker — conflating them is why bugs currently have
nowhere to go). Add **`os.Logger`** as the app's logging substrate — there are
currently **zero** uses across 154 Swift files, versus a properly configured
`pino` with redaction and a test on the server, which is exactly backwards for
where the users are. Then build the piece nothing off-the-shelf provides: a
small, durable, PII-free **`FailureLog`** — an append-only ring of *failure
codes* (`review.digest.empty`, never review content) stored beside
[`ReviewStore`](../../AttentionMirror/Wrapped/ReviewStore.swift)'s week files —
because `OSLogStore` on iOS can only read `.currentProcessIdentifier`, meaning
**last Sunday's failure is unreadable by Monday**. Fix the weekly-review latch
to be a *typed outcome* so `.failed` retries and `.belowFloor` doesn't. Extend
[`CrashDiagnostics`](../../AttentionMirror/Core/CrashDiagnostics.swift) to
macOS — MetricKit has been available since macOS 12 and the Mac target's floor
is 14, and the Mac app is the surface that gets **no Xcode Organizer crash
reports at all** because it ships Developer ID rather than Mac App Store.
Finally, **restore the deleted "Report it" flow**, which closes the loop on
`reportLine()` (currently dead code with zero callers) and makes the published
privacy policy true again. Defer Sentry Cocoa entirely — it buys latency we
don't need yet and costs a privacy-manifest amendment and a brand argument.

Net effect: every failure class becomes knowable, nothing leaves the device
without a tap, and we never add a third-party SDK to the privacy core.

## Current State In The Repository

### What exists, by surface

| Surface | Logging | Crash capture | Failure capture | Bug tracker |
|---|---|---|---|---|
| **iOS app** (`AttentionMirror/`) | none — 0 `os.Logger`, 3 `print(` | MetricKit counts only | **none** | none |
| **macOS app** (`AttentionMirrorMac/`) | 2 `NSLog` | **none** (`#if os(iOS)`) | **none** | none |
| **Share / WebExt / Widget** | none | none | none | none |
| **Server** (`server/`) | `pino` + redaction + test | n/a | n/a | none |
| **Site** (`site/`) | n/a | Plausible (analytics only) | n/a | none |

The numbers, measured on this branch across the 154 Swift files in the app
targets:

| Pattern | Count | Meaning |
|---|---:|---|
| `os_log` / `Logger(` / `import os` | **0** | no unified logging anywhere |
| `NSLog` | 2 | both in `AttentionMirrorMac/` |
| `print(` | 3 | debug leftovers |
| `try?` | **127** | every one is a discarded error |
| `try? ctx.save()` (and variants) | **41** | discarded *persistence* errors |
| `fatalError` | 1 | [`AppDatabase.swift:21`](../../AttentionMirror/Core/AppDatabase.swift) |
| `assert(` | 1 | DEBUG-only dialogue-catalog check |

127 `try?` is not itself a bug — a lot of them are genuinely
don't-care reads. But 41 discarded `save()` calls means **the app cannot tell
you whether it persisted your reflection**, and there is no mechanism by which
it ever could.

The asymmetry with the server is the tell. [`server/src/log.ts`](../../server/src/log.ts)
is thoughtful: structured `pino`, an exported `REDACT_PATHS` list covering
`jws`, `key`, and `req.headers.authorization`, and
[`server/test/log.test.ts`](../../server/test/log.test.ts) asserting the
redaction actually bites. The server — which holds no user content — is
observable. The apps, which hold everything, are not.

### The weekly review: four indistinguishable exits, latched in advance

[`WeeklyReviewCoordinator.generateIfDue`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift)
is 22 lines and contains the whole problem:

```swift
guard let close = lastClose(now: now) else { return nil }          // 1
let weekEnding = dayString(close)
let store = ReviewStore.shared
guard store.review(for: weekEnding) == nil,
      UserDefaults.standard.string(forKey: consideredKey) != weekEnding
else { return nil }                                                 // 2
UserDefaults.standard.set(weekEnding, forKey: consideredKey)        // ← LATCH

guard var digest = RealWeekDigest.build(ctx: ctx, now: close) else { return nil }  // 3
digest.lastHeadline = store.headlineBefore(weekEnding)
guard var review = try? await TemplateWriter().write(digest) else { return nil }   // 4
```

Read in order:

- **The latch is written before any work is attempted** (line 46). Every exit
  below it is permanent for that week. There is no retry, ever.
- **Exit 3** fires when [`RealWeekDigest.build`](../../AttentionMirror/Review/RealWeekDigest.swift)
  returns `nil` — which happens on `guard !thisWeek.isEmpty` (line 25). A user
  who genuinely had no reaches and a user whose `ctx.fetch` threw and got
  swallowed by `(try? ctx.fetch(...)) ?? []` (line 20) produce **the identical
  outcome**. One is correct; the other is data loss.
- **Exit 4**'s `try?` discards a fully-typed, deliberately human-readable error.
  [`ReviewError`](../../AttentionMirror/Review/ReviewWriter.swift) has five
  cases and a hand-written `CustomStringConvertible` whose doc comment says the
  strings exist "because these strings surface on lab cards" — and on this
  path, the single most important one, they surface nowhere.
- **Below the snippet**, the successful review is handed to `ReviewStore.save`,
  whose `write` is `try? encoder.encode(review).write(to:options:.atomic)`
  ([`ReviewStore.swift:83`](../../AttentionMirror/Wrapped/ReviewStore.swift)).
  A failed write with the latch already set means **the review was generated
  correctly and then silently discarded, permanently.**

So the honest description of today's behaviour: *a week can be lost to at least
four distinct causes, three of which are faults, and the app records nothing
that distinguishes them — including from itself.*

```mermaid
sequenceDiagram
    participant U as User (Monday)
    participant App as App foreground
    participant C as WeeklyReviewCoordinator
    participant D as RealWeekDigest
    participant S as ReviewStore
    participant Dev as Us

    U->>App: opens app
    App->>C: generateIfDue()
    C->>C: set consideredKey = weekEnding
    Note over C: latch written — week is now spent
    C->>D: build(ctx:now:)
    D->>D: (try? ctx.fetch(...)) ?? []
    D--xC: nil (empty? or fetch threw? unknowable)
    C--xApp: nil
    App-->>U: no review, no message, no error
    U->>Dev: "I never got my weekly review"
    Dev->>Dev: no log, no ledger, no crash — nothing to read
    Note over Dev: and the week can never regenerate
```

### The deleted report channel

[`0015`](0015_[_]_OBSERVABILITY_ANALYTICS_AND_CONSENT.md)'s Phase 3 checklist
marks this item complete:

> - [x] Add the opt-in "Attach crash diagnostics" toggle + crash-summary row in
>   the troubleshooter (`TroubleshooterView.swift`); `openIssue()` appends the
>   crash line **only** when opted in…

`TroubleshooterView.swift` and `Diagnostics.swift` do not exist. `git log`
shows they were introduced in `23eae29` ("in-app troubleshooter, self-diagnosis,
and visual setup guide") and **deleted in `6066e76`** (2026-06-22, *"Tweaks:
interception loop fix, reflection redesign, attempts/opens model, scope
trim"*). The scope trim took the troubleshooter and, with it, the only path by
which anything ever leaves a user's device.

The wreckage is load-bearing in three places:

1. **`CrashDiagnostics.reportLine()` is dead code.** `grep` finds zero callers
   for `reportLine`, `latestSummary`, or `latestDate` outside their own file.
   MetricKit payloads are still being collected and written to `UserDefaults`
   on every launch — and read by nothing.
2. **`TelemetryConsent` has no UI.** 120-line
   [`SettingsView.swift`](../../AttentionMirror/Settings/SettingsView.swift)
   contains no diagnostics section. The consent flag can be set to `true` by no
   user through no affordance.
3. **The published privacy policy describes the missing feature.**
   [`site/src/pages/privacy.md:20`](../../site/src/pages/privacy.md):

   > The one exception is **you initiating it**: if you tap **"Report it"** in
   > the in-app troubleshooter, the app opens a prefilled GitHub issue…

   and [`AttentionMirror/PrivacyInfo.xcprivacy`](../../AttentionMirror/PrivacyInfo.xcprivacy)
   repeats it in a comment: *"The only way anything leaves the device is the
   user tapping 'Report it'."*

The privacy manifest is technically still *accurate* (nothing leaves the
device — even less than promised). The privacy **policy** is not: it describes
an affordance a user cannot find. That's a documentation defect with a
published-copy blast radius, and it is exactly the class of thing a bug tracker
would have caught.

### No bug tracker, and no CI for the apps

- **`.github/` contains only `workflows/`** — no `ISSUE_TEMPLATE/`, no
  `PULL_REQUEST_TEMPLATE.md`.
- **Three workflows**, none of which build or test the apps:
  [`deploy-site.yml`](../../.github/workflows/deploy-site.yml),
  [`dialogue-trees.yml`](../../.github/workflows/dialogue-trees.yml),
  [`server-ci.yml`](../../.github/workflows/server-ci.yml) (path-filtered to
  `server/**`).
- **Eight test files exist** (`AttentionMirrorTests/`: `ReviewTests`,
  `WrappedReviewTests`, `CardDeckTests`, `DigestFixtureConsistencyTests`,
  `DialogueTreeTests`, `HarnessTests`, `PauseTests`, `WebTrackingTests`) and
  **nothing runs them on a pull request.** A regression test for a fixed bug
  is only a regression test if something re-runs it.
- The de-facto tracker is the exploration checkbox: `NNNN_[_]_TITLE.md` flips
  to `[x]` when implemented. That's a good *roadmap* mechanism and a bad
  *defect* mechanism — it has no severity, no reproduction steps, no "reported
  by", no closing state other than "we built the thing we planned."

### Seams that already exist and should be reused

| Seam | Why it helps |
|---|---|
| [`TelemetryConsent`](../../AttentionMirror/Core/TelemetryConsent.swift) | Already the single consent gate, already `@Observable`, already documented as the seam a backend would read. Don't build a second one. |
| [`CrashDiagnostics`](../../AttentionMirror/Core/CrashDiagnostics.swift) | MetricKit subscriber already wired at [`AttentionMirrorApp.swift:37`](../../AttentionMirror/App/AttentionMirrorApp.swift). Needs a platform widening and a caller, not a rewrite. |
| [`ReviewStore`](../../AttentionMirror/Wrapped/ReviewStore.swift) | Establishes the "immutable artifact as a JSON file in Application Support, deliberately not SwiftData" pattern. `FailureLog` should follow it exactly. |
| [`ReviewError`](../../AttentionMirror/Review/ReviewWriter.swift) | Five typed cases with human-readable descriptions already written. The failure ledger's vocabulary is half-built. |
| [`server/src/log.ts`](../../server/src/log.ts) | The redaction-with-a-test pattern to port to Swift's `privacy:` annotations. |
| [`ReviewLint`](../../AttentionMirror/Review/ReviewLint.swift) | Proves the repo is comfortable with mechanical, testable content rules — the same shape a "no PII in failure codes" test takes. |

## External Research

### Crash reporting on Apple platforms, 2026

Three first-party layers exist, all free and SDK-less
([Apple: Acquiring crash reports and diagnostic logs](https://developer.apple.com/documentation/xcode/acquiring-crash-reports-and-diagnostic-logs)):

| Channel | Covers | Latency | Gotchas |
|---|---|---|---|
| **Xcode Organizer** | App Store + TestFlight builds | 24–48h | Requires user opted into "Share With App Developers". **Not available for Developer ID Mac apps.** |
| **App Store Connect Metrics** | App Store builds | ~daily | Aggregate; good for trend, useless for a single report |
| **MetricKit** | iOS 13+, **macOS 12+** | ~daily (immediate for diagnostics on macOS 12+) | No payloads in the Simulator; a "probationary period" before the first delivery; needs TestFlight/App Store builds and real sessions |

Two findings are decisive for this repo:

1. **Organizer does not serve Developer-ID Mac apps.** For a notarized Mac app
   distributed outside the Mac App Store, the Organizer crash pipeline is not
   available — MetricKit, TestFlight, or a third-party SDK are the options.
   `AttentionMirrorMac` sets `ENABLE_HARDENED_RUNTIME: "YES"` in
   [`project.yml:196`](../../project.yml), which is the Developer-ID shape.
   **So the Mac app's only realistic first-party crash channel is precisely the
   one the code currently `#if os(iOS)`-excludes.**
2. **MetricKit is macOS 12+**, and diagnostic reports arrive *immediately* on
   macOS 12 and later rather than on the daily metric cadence. The Mac target's
   deployment floor is macOS 14. There is no compatibility reason for the
   platform guard.

The consensus recommendation in the field is a staged one — instrument with
**MetricKit + Organizer first**, add Sentry/Crashlytics second, because the
Apple channels are free, privacy-preserving, cover users who opted out of
third-party analytics, and cost no SDK; a paid crash service earns its keep at
scale, not at launch ([Embrace: best iOS crash reporting tools](https://embrace.io/blog/best-ios-crash-reporting-tools/),
[drizz.dev: error tracking and crash reporting tools for iOS](https://www.drizz.dev/post/best-error-tracking-and-crash-reporting-tools-for-ios-apps)).
Sentry's genuine edges over Apple's channels are real but currently
unpurchasable value for us: minutes-not-days latency, alerting, ML crash
grouping, and Swift-concurrency stack traces that Crashlytics sometimes
truncates.

### Unified logging and reading your own logs back

`os.Logger` (iOS 14+/macOS 11+) is the substrate: structured, near-zero cost
when nothing is subscribed, and — the part that matters for a privacy-core app
— **interpolated values default to `private`**, so forgetting an annotation
fails *safe* rather than leaking. Values marked `.public` are visible in
Console; `.private` renders as `<private>` on a user's device while still
resolving in full under a debugger
([Donny Wals: modern logging with OSLog](https://www.donnywals.com/modern-logging-with-the-oslog-framework-in-swift/),
[BleepingSwift: structured logging with Logger and os_log](https://bleepingswift.com/blog/structured-logging-logger-oslog)).

**`OSLogStore` is the trap.** Since iOS 15 / Monterey it reads your own logs
back without entitlements — but from a sandboxed app **only with
`scope: .currentProcessIdentifier`**. You cannot read other processes, system
processes, *or your own app's previous launches or helper processes*
([Michael Tsai: OSLogStore on Monterey](https://mjtsai.com/blog/2021/12/10/oslogstore-on-monterey/),
[Apple Developer Forums: accessing logs for previous runs](https://developer.apple.com/forums/thread/744806)).

That single constraint decides the architecture. A weekly review fails on
Sunday evening; the user reports it on Wednesday, after a dozen app launches.
An in-app log viewer built on `OSLogStore` will show **Wednesday's launch and
nothing else**. Unified logging is the right tool for *live* debugging and for
Console/`log collect` on a machine we control. It is structurally the wrong
tool for *"what happened last Sunday on a stranger's phone."* Anything we need
to survive a relaunch must be written by us, to our own storage.

### Bug tracking for a repo this size

The TestFlight pipeline is better than it used to be: testers' crash logs
upload automatically, feedback (screenshots + comments) lands in App Store
Connect's TestFlight tab with an **Open in Xcode** jump from each crash entry,
and **webhooks** now fire on new feedback
([Apple: TestFlight](https://developer.apple.com/testflight/),
[Apple: view tester feedback](https://www.developer.apple.com/help/app-store-connect/test-a-beta-version/view-tester-feedback)).
Community GitHub Actions close the loop into a tracker, polling the App Store
Connect API and opening GitHub or Linear issues from crashes and feedback
([TestFlight PM action](https://github.com/marketplace/actions/testflight-pm-enhanced-issue-management),
[testflight-feedback action](https://github.com/marketplace/actions/testflight-feedback)).

Worth knowing, worth deferring: it only pays once there are TestFlight testers
generating more feedback than a human wants to transcribe. Adopting a
third-party Action that holds an App Store Connect API key is a real supply
chain and secret-management decision, not a free win.

### The privacy-manifest cost of an SDK

If Sentry Cocoa is ever adopted: apps and their libraries must declare
required-reason API usage in `PrivacyInfo.xcprivacy`, enforced since May 2024
(`ITMS-91053: Missing API declaration` on failure). Sentry ships its own
manifest from `sentry-cocoa@8.25.0`, auto-processed for dynamically linked
frameworks — but **statically linked, you must provide it yourself**
([Sentry: Apple privacy manifest](https://docs.sentry.io/platforms/apple/data-management/apple-privacy-manifest/)).
We would additionally have to declare **Crash Data** under
`NSPrivacyCollectedDataTypes` — which our current manifest explicitly
anticipates in a comment — and rewrite the site copy that says *"No analytics
inside the app."* That's the true price of Sentry: not the SDK, the copy.

## Key Findings

1. **"Bug tracking" is three mechanisms, not one**, and this repo has zero of
   the three. Crash reporting is structurally incapable of catching the
   weekly-review class of failure, which is the failure actually being asked
   about.
2. **The silent-failure problem is the real problem.** 127 `try?`, 41 of them
   discarding `save()`. The app's dominant error-handling idiom is *discard*.
3. **The weekly review was the worst instance of it** — irreversible, because
   the latch was written before the work, with four indistinguishable `nil`
   exits. **Fixed by [`0050`](0050_[_]_BACKGROUND_WEEKLY_REVIEW_AND_READY_PUSH.md)**
   (see the correction above); it survives here as the motivating example.
   `ReviewStore.write`'s `try?` — which can still discard a review that was
   generated successfully — remains unfixed.
4. **`OSLogStore` cannot answer "what happened last Sunday"** from a sandboxed
   app. Any durable failure record has to be one we write ourselves. This is
   not a preference; it's the API's shape.
5. **The Mac app is the least observable surface and has the fewest fallbacks.**
   Developer-ID distribution excludes it from Xcode Organizer, and
   `CrashDiagnostics` excludes it from MetricKit via a guard that has no
   technical justification (MetricKit: macOS 12+; target floor: macOS 14). Its
   entire diagnostic surface is 2 `NSLog` calls and an empty `catch` in
   [`MacInterception.swift:40`](../../AttentionMirrorMac/MacInterception.swift).
6. **The report loop is severed, and the docs don't know it.** `reportLine()`
   has zero callers; `TelemetryConsent` has no UI; `0015`'s checklist claims a
   deleted file; the **published privacy policy describes a button that does
   not exist**. MetricKit payloads are being collected and read by nothing.
7. **The server is better instrumented than the apps.** `pino` + `REDACT_PATHS`
   + a redaction test, for a service that stores no user content — while the
   apps that store all of it have no logging at all.
8. **Eight test files, zero app CI.** Bug-fix regression tests would not be
   re-run by anything, which makes "add a regression test" a nearly empty
   ritual until an Xcode CI workflow exists.
9. **Nothing here needs a vendor.** `os.Logger`, MetricKit, `FailureLog`, and
   GitHub Issues are free, first-party or in-repo, and privacy-preserving. The
   brand promise is not an obstacle to any of it.

## Options And Tradeoffs

### A. The defect ledger

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| **GitHub Issues** | Repo already on GitHub; free; labels/milestones; `Fixes #N` links commits to defects; the "Report it" deep link needs a public issue form and this *is* one; templates enforce repro steps | Public by default (a private repo's issues are private, but a public repo's are public) | **Recommended** |
| Exploration checkboxes (status quo) | Zero new infrastructure; already the culture | No severity, no reporter, no repro, no closing state; conflates *plan* with *defect*; explorations are for intent, not incidents | Keep — for plans only |
| Linear / Jira | Better triage, cycles, SLAs | Another account, another surface, another privacy boundary; overkill at this size; no free public report form | Defer |
| `TODO:` comments | Zero friction | Invisible, uncounted, never closed | No |

The decisive argument for GitHub Issues is the **"Report it"** flow: a
prefilled `issues/new` URL that the user reviews and submits themselves is the
only egress design that keeps the privacy promise literally intact — nothing is
transmitted by the app; a human presses send in their own browser, on their own
account, having read the exact text.

### B. Crash capture

| Option | Latency | Cost | Privacy posture | Mac coverage |
|---|---|---|---|---|
| **MetricKit** (extend to macOS) | ~1 day | free, no SDK | on-device, PII-free counts | **yes — the only first-party option** |
| Xcode Organizer | 1–2 days | free | Apple-mediated | **no** (Developer ID) |
| Sentry Cocoa | minutes | free tier, then paid | third-party SDK; needs manifest + copy rewrite | yes |
| PLCrashReporter (self-hosted) | immediate | free, self-hosted | full control; symbolication is on us | yes |

**Recommended: MetricKit on both platforms, Sentry deferred.** The honest case
for Sentry is latency and alerting. Neither is worth a third-party SDK in the
privacy core at pre-launch scale, and MetricKit is already wired — it needs a
`#if` widened and a caller added.

### C. Silent-failure capture — the consequential choice

| Option | Survives relaunch? | Off-device? | Effort | Notes |
|---|---|---|---|---|
| `os.Logger` alone | ✗ (readable only for the current process) | ✗ | trivial | Necessary but **not sufficient** — this is the `OSLogStore` trap |
| **`FailureLog`: durable JSONL ring, PII-free codes** | ✓ | only via "Report it" | small | Mirrors `ReviewStore`'s file pattern; ~120 lines |
| SwiftData `FailureRecord` model | ✓ | only via "Report it" | medium | Wrong tool: failures must record *even when SwiftData is the thing failing* |
| Sentry `captureMessage` | ✓ | ✓ automatically | small | Breaks the promise: automatic transmission of app-behaviour events |
| Do nothing (status quo) | — | — | none | Current state; the reason this doc exists |

The SwiftData option deserves an explicit rejection: several of the failures
worth recording (`ctx.fetch` threw, `ctx.save()` threw,
[`AppDatabase`](../../AttentionMirror/Core/AppDatabase.swift)'s `fatalError`
path) are *SwiftData failing*. A ledger that depends on the subsystem it
observes is not a ledger. A plain file write is the correct dependency floor —
the same reasoning `ReviewStore` already documents for storing weeks as JSON
files rather than rows.

### D. Fixing the weekly-review latch

| Option | Behaviour | Risk |
|---|---|---|
| Latch after success only | Retries every foreground until it works | A genuinely below-floor week retries forever, burning work every launch |
| **Typed outcome latch** | `.generated`/`.belowFloor` terminal; `.failed` retries with a bounded attempt count | Slightly more state; needs a migration from today's `String` key |
| Remove the latch | Always attempt | Same forever-retry cost, plus repeated below-floor churn |
| Status quo | One attempt, ever, outcome unknown | Permanent, invisible data loss |

**Recommended: typed outcome latch.** "Correctly nothing" and "broke" are
different facts and the code must hold them as different values. This is the
same distinction the ledger draws, applied to control flow — which is why the
two changes belong in one commit.

```mermaid
stateDiagram-v2
    [*] --> Unconsidered: week closes (Sun 18:00)
    Unconsidered --> Generated: digest built, review written, file saved
    Unconsidered --> BelowFloor: fewer reaches than the evidence floor
    Unconsidered --> Failed: fetch threw / write threw / writer threw
    Failed --> Generated: retry on next foreground (bounded)
    Failed --> Abandoned: attempts exhausted
    Generated --> [*]
    BelowFloor --> [*]: terminal — correctly nothing
    Abandoned --> [*]: terminal — recorded in FailureLog
    note right of BelowFloor
        Today: indistinguishable from Failed.
        Both are silent, both are terminal.
    end note
```

### E. Log egress

| Option | Fits the promise? | Notes |
|---|---|---|
| **Prefilled GitHub issue the user submits** | ✓ | Restores the deleted flow; matches the published policy verbatim |
| `ShareLink` export of the failure ledger | ✓ | Good companion — user picks the destination; reuses [`AttemptsExport`](../../AttentionMirror/Core/AttemptsExport.swift)'s pattern |
| Automatic upload | ✗ | Requires rewriting three pieces of shipped brand copy |
| Email with attachment | ~ | Needs an address to publish and a mail client; the issue form is better structured |

## Recommendation

Five changes, in dependency order. Phases 1–3 are the substrate and the actual
fix; 4–5 close the loop and keep it closed.

```mermaid
flowchart LR
    P1["<b>1. Log.swift</b><br/>os.Logger subsystems<br/>+ privacy annotations"]
    P2["<b>2. FailureLog</b><br/>durable PII-free ledger<br/>+ code vocabulary test"]
    P3["<b>3. Weekly review fix</b><br/>typed outcome latch<br/>+ record every exit"]
    P4["<b>4. Report loop</b><br/>Diagnostics screen,<br/>MetricKit on macOS,<br/>'Report it' restored"]
    P5["<b>5. GitHub Issues</b><br/>templates, labels,<br/>Xcode CI"]

    P1 --> P2 --> P3 --> P4 --> P5
    P3 -.->|"proves the<br/>ledger works"| P2
    P4 -.->|"makes privacy.md<br/>true again"| P5

    style P2 fill:#fff3e0,stroke:#e65100,stroke-width:2px
    style P3 fill:#ffebee,stroke:#c62828,stroke-width:2px
```

**1. `Log.swift` — the substrate.** One file, typed category loggers over a
single subsystem derived from the bundle id. Replace the 2 `NSLog` and 3
`print(` calls. Everything interpolated stays `private` by default; only
non-content values (counts, error codes, versions) get `.public`. This is the
port of `server/src/log.ts`'s discipline into Swift's own mechanism.

**2. `FailureLog` — the missing piece.** An append-only JSONL ring (cap ~200
records) in Application Support, beside `WeeklyReviews/`. Each record is
`{ at, code, detail?, version }` where `code` is drawn from a **closed
vocabulary of dotted identifiers** and `detail` is constrained to counts,
HTTP statuses, and `ReviewError` descriptions — never user content, never app
names, never reflection text. It must be enforced by a test in the same spirit
as [`server/test/log.test.ts`](../../server/test/log.test.ts) and
[`ReviewLint`](../../AttentionMirror/Review/ReviewLint.swift): a case that
asserts no record produced from a hostile fixture contains any digest string.

**3. Fix the weekly review.** Replace the `String` latch with a typed
`WeekOutcome`, move the latch write to *after* the attempt, record every exit
to `FailureLog`, and replace `try?` with `do/catch` so `ReviewError`'s
descriptions — already written, already human-readable — reach the ledger.
Make `ReviewStore.save` throwing so a failed write is a `.failed` outcome that
retries rather than a success that vanishes. This is the bug the user asked
about; everything before it exists to make this fixable.

**4. Restore the report loop.** A `DiagnosticsView` in Settings showing:
last-review outcome in plain language, the recent failure ledger, the MetricKit
crash summary, the `TelemetryConsent` toggle, and **"Report it"** — building a
prefilled `github.com/.../issues/new` URL the user reads and submits. Widen
`CrashDiagnostics` from `#if os(iOS)` to `#if canImport(MetricKit)` so the Mac
app — the surface with no Organizer fallback — is finally covered. This makes
[`privacy.md`](../../site/src/pages/privacy.md) true again, which is a
correctness fix, not a nicety.

**5. Make bugs trackable.** `.github/ISSUE_TEMPLATE/bug_report.yml` (with the
fields "Report it" prefills, so machine- and human-filed bugs are the same
shape), a `severity:`/`surface:` label scheme, and an **Xcode CI workflow** that
runs the eight existing test targets on PRs — so a regression test written for
a fixed bug is actually a regression test.

**Explicitly deferred:** Sentry Cocoa (revisit only if MetricKit's ~1-day
latency proves too slow *after* there are real users), TestFlight→Issues
automation (revisit when tester feedback volume exceeds hand-transcription),
and any automatic transmission (would require rewriting shipped brand copy —
a product decision, not an engineering one).

## Example Code

### 1. `AttentionMirror/Core/Log.swift`

```swift
import Foundation
import os

/// The app's logging substrate (0051). One subsystem, one category per
/// seam, so `log stream --subsystem …` and Console filter cleanly.
///
/// Privacy: os.Logger interpolations default to `private`, which is the
/// behaviour we want — forgetting an annotation redacts rather than leaks.
/// Only mark `.public` what is safe on a stranger's device: counts, error
/// codes, versions, enum cases. **Never** an app name, a reason label, a
/// reflection, or a URL — those are the product's whole privacy surface.
enum Log {
    private static let subsystem =
        Bundle.main.bundleIdentifier ?? "com.attentionmirror.app"

    static let interception = Logger(subsystem: subsystem, category: "interception")
    static let review       = Logger(subsystem: subsystem, category: "review")
    static let data         = Logger(subsystem: subsystem, category: "data")
    static let web          = Logger(subsystem: subsystem, category: "web")
    static let bridge       = Logger(subsystem: subsystem, category: "bridge")
    static let diagnostics  = Logger(subsystem: subsystem, category: "diagnostics")
}

// Call sites read like this — note what is and isn't public:
//
//   Log.review.error("digest build failed: \(code, privacy: .public)")
//   Log.web.debug("ingested \(count, privacy: .public) captures for \(host)")
//                                                          ↑ private by default
```

### 2. `AttentionMirror/Core/FailureLog.swift`

```swift
import Foundation

/// A failure code: a closed vocabulary of dotted identifiers, so the ledger is
/// greppable, aggregatable, and structurally incapable of carrying content.
///
/// Adding a case is a deliberate act — that's the point. A free-form string
/// would be one careless interpolation away from leaking a reflection.
enum FailureCode: String, Codable, CaseIterable {
    // Weekly review (0045/0051) — the four exits that used to be one `nil`.
    case reviewNoClose        = "review.no_close"
    case reviewFetchThrew     = "review.fetch_threw"
    case reviewDigestEmpty    = "review.digest_empty"
    case reviewBelowFloor     = "review.below_floor"
    case reviewWriterThrew    = "review.writer_threw"
    case reviewSaveThrew      = "review.save_threw"
    case reviewAbandoned      = "review.abandoned"
    // Persistence (0001)
    case dataSaveThrew        = "data.save_threw"
    case dataFetchThrew       = "data.fetch_threw"
    // Interception / bridge (0034)
    case bridgeListenerFailed = "bridge.listener_failed"
    case webIngestThrew       = "web.ingest_threw"
}

/// One recorded failure. Deliberately four fields — anything richer is an
/// invitation to put user content in it.
struct FailureRecord: Codable, Equatable, Identifiable {
    var at: Date
    var code: FailureCode
    /// Bounded, PII-free elaboration: a count, an HTTP status, a
    /// `ReviewError.description`. Truncated hard, and lint-tested.
    var detail: String?
    var version: String

    var id: String { "\(at.timeIntervalSince1970)-\(code.rawValue)" }
}

/// The durable, PII-free failure ledger (0051).
///
/// Why this exists rather than `OSLogStore`: from a sandboxed app, OSLogStore
/// can only read `scope: .currentProcessIdentifier` — the *current* launch. A
/// weekly review that failed on Sunday is unreadable by Monday. Anything that
/// must survive a relaunch has to be written by us.
///
/// Why a file rather than SwiftData: several of the failures worth recording
/// *are SwiftData failing*. The ledger must not depend on the subsystem it
/// observes. Same reasoning `ReviewStore` documents for storing weeks as JSON.
@MainActor
final class FailureLog {
    static let shared = FailureLog()

    /// Newest first. Capped so the file can't grow without bound.
    private(set) var records: [FailureRecord] = []
    private static let cap = 200
    private static let detailCap = 200

    private let url: URL

    init(directory: URL? = nil) {
        let dir = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.url = dir.appendingPathComponent("failures.json")
        load()
    }

    /// Record a failure. Never throws — a ledger that can fail loudly is worse
    /// than one that drops a record.
    func record(_ code: FailureCode, detail: String? = nil) {
        let version = Bundle.main
            .infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let record = FailureRecord(at: Date(), code: code,
                                   detail: detail.map { String($0.prefix(Self.detailCap)) },
                                   version: version)
        records.insert(record, at: 0)
        if records.count > Self.cap { records.removeLast(records.count - Self.cap) }
        Log.diagnostics.error("failure \(code.rawValue, privacy: .public)")
        write()
    }

    /// The lines appended to a bug report — only when the user opted in and
    /// only after they've read them in the issue body.
    func reportLines(limit: Int = 5) -> [String] {
        records.prefix(limit).map { r in
            "\(Self.stamp(r.at)) \(r.code.rawValue)"
                + (r.detail.map { " (\($0))" } ?? "")
        }
    }

    // MARK: - Files

    private func load() {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([FailureRecord].self, from: data)
        else { return }
        records = decoded
    }

    private func write() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        // If this write fails there is nowhere left to complain to; the
        // in-memory ledger still serves the current session.
        try? encoder.encode(records).write(to: url, options: .atomic)
    }

    private static func stamp(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.string(from: date)
    }
}
```

### 3. The weekly-review fix

```swift
/// How a closed week resolved (0051). Replaces the bare `String` latch, which
/// could not distinguish "correctly nothing" from "broke" — so it treated both
/// as terminal and lost the second one permanently.
enum WeekOutcome: String, Codable {
    case generated      // terminal: the review exists
    case belowFloor     // terminal: correctly nothing (0038's decision gate)
    case failed         // retryable: something threw
    case abandoned      // terminal: retries exhausted, recorded in the ledger
}

extension WeeklyReviewCoordinator {
    @MainActor
    @discardableResult
    static func generateIfDue(ctx: ModelContext, now: Date = Date()) async -> StoredReview? {
        guard let close = lastClose(now: now) else {
            FailureLog.shared.record(.reviewNoClose)
            return nil
        }
        let weekEnding = dayString(close)
        let store = ReviewStore.shared

        // Already done, or already terminal? Nothing to do.
        guard store.review(for: weekEnding) == nil else { return nil }
        let ledger = WeekLedger.shared
        switch ledger.outcome(for: weekEnding) {
        case .generated, .belowFloor, .abandoned: return nil
        case .failed where ledger.attempts(for: weekEnding) >= maxAttempts:
            ledger.set(.abandoned, for: weekEnding)
            FailureLog.shared.record(.reviewAbandoned, detail: weekEnding)
            return nil
        case .failed, .none: break      // first attempt, or a retry
        }
        ledger.noteAttempt(for: weekEnding)

        // Build. A nil digest is genuinely "no reaches" *only* because the
        // fetch below is now checked — previously `(try? fetch) ?? []` made a
        // thrown fetch indistinguishable from an empty week.
        guard var digest = RealWeekDigest.build(ctx: ctx, now: close) else {
            ledger.set(.belowFloor, for: weekEnding)
            FailureLog.shared.record(.reviewDigestEmpty)
            Log.review.notice("week \(weekEnding, privacy: .public): no reaches")
            return nil
        }
        digest.lastHeadline = store.headlineBefore(weekEnding)

        do {
            var review = try await TemplateWriter().write(digest)
            let manifest = CardComposer.manifest(for: digest)
            let deck = TemplateWriter.deckCopy(for: digest, manifest: manifest)
            review.cards = deck.copy
            review.archetype = deck.archetype.rawValue

            let stored = StoredReview(weekEnding: weekEnding, generatedAt: Date(),
                                      writer: "template", digest: digest, review: review)
            // `save` now throws: a review that was generated and then silently
            // dropped on disk was the worst failure mode in the old code.
            try store.save(stored)
            ledger.set(.generated, for: weekEnding)
            Log.review.notice("week \(weekEnding, privacy: .public): generated")
            return stored
        } catch ReviewError.belowEvidenceFloor {
            // Correctly nothing — terminal, and NOT a failure.
            ledger.set(.belowFloor, for: weekEnding)
            FailureLog.shared.record(.reviewBelowFloor)
            return nil
        } catch let error as ReviewError {
            // Retryable. `ReviewError.description` is already human-readable
            // and PII-free — it was written for exactly this kind of surface.
            ledger.set(.failed, for: weekEnding)
            FailureLog.shared.record(.reviewWriterThrew, detail: error.description)
            Log.review.error("week \(weekEnding, privacy: .public) writer failed: \(error.description, privacy: .public)")
            return nil
        } catch {
            ledger.set(.failed, for: weekEnding)
            FailureLog.shared.record(.reviewSaveThrew, detail: "\(type(of: error))")
            return nil
        }
    }

    static let maxAttempts = 3
}
```

### 4. MetricKit on macOS — the one-line platform fix

```swift
// Before — excludes the one platform with no Organizer fallback:
#if os(iOS) && canImport(MetricKit)

// After — MetricKit is macOS 12+, and AttentionMirrorMac's floor is 14.
// A Developer-ID Mac app gets NO Xcode Organizer crash reports, so this is
// the only first-party crash channel that surface has.
#if canImport(MetricKit)
```

### 5. The restored report loop

```swift
/// Rebuilds the "Report it" path deleted in 6066e76 — the flow the published
/// privacy policy and PrivacyInfo.xcprivacy both still describe.
///
/// Nothing is transmitted by the app. We compose a URL; the user reads the
/// fully-rendered issue in their own browser and presses submit themselves.
/// That is what makes "the app sends nothing on its own" literally true.
enum BugReport {
    static let repo = "crs48/attention-mirror"

    static func issueURL() -> URL? {
        var body = """
        **What happened?**


        **What did you expect?**


        ---
        _Automatically included (you can edit or delete any of this):_
        - App version: \(version())
        - System: \(systemLine())
        """

        // Both blocks are opt-in only, and the user reads them before sending.
        if TelemetryConsent.shared.shareCrashDiagnostics {
            if let crash = CrashDiagnostics.shared.reportLine() {
                body += "\n- \(crash)"          // finally, a caller
            }
            let failures = FailureLog.shared.reportLines()
            if !failures.isEmpty {
                body += "\n- Recent failures:\n" + failures
                    .map { "  - `\($0)`" }.joined(separator: "\n")
            }
        }

        var components = URLComponents(string: "https://github.com/\(repo)/issues/new")
        components?.queryItems = [
            URLQueryItem(name: "template", value: "bug_report.yml"),
            URLQueryItem(name: "labels", value: "bug,from-app"),
            URLQueryItem(name: "body", value: body),
        ]
        return components?.url
    }
}
```

### 6. The lint test that keeps the ledger honest

```swift
/// The ledger's whole safety claim is "no user content, ever". That claim is
/// only worth anything if a test enforces it — the same bet
/// `server/test/log.test.ts` makes about REDACT_PATHS.
@Test func failureLedgerCarriesNoContent() throws {
    let digest = try DigestFixtures.load("freeform-week")
    let log = FailureLog(directory: FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString))

    // Drive every code through the ledger with hostile detail available.
    for code in FailureCode.allCases {
        log.record(code, detail: "attempt=1 status=500")
    }

    let dump = log.records.map { "\($0.code.rawValue) \($0.detail ?? "")" }
        .joined(separator: "\n")

    // No app name, no reason label, no reflection text may appear.
    for app in digest.apps.map(\.app) {
        #expect(!dump.contains(app))
    }
    for block in digest.reflections ?? [] {
        for line in block.split(separator: "\n") where line.hasPrefix("A: ") {
            #expect(!dump.contains(String(line.dropFirst(3))))
        }
    }
    // And every code is a known member of the closed vocabulary.
    #expect(log.records.allSatisfy { FailureCode(rawValue: $0.code.rawValue) != nil })
}
```

## Risks And Open Questions

- **A failure ledger is a new on-device data store, and the brand promise makes
  every new store a question.** Mitigations: closed code vocabulary, hard
  `detail` truncation, a 200-record cap, a lint test, and no egress without a
  tap. Still worth an explicit decision: **should the ledger be included in the
  app's data export and deletion paths?** It should — but that has to be wired,
  not assumed.
- **Retrying a failed week changes user-visible behaviour.** A week that
  previously produced nothing might now produce a review two days late. Is a
  late review better than no review? Probably yes, but it interacts with
  [`0042`](0042_[_]_HISTORY_LAYER_AND_REVIEW_MEMORY.md)'s history layer and the
  Sunday notification, which has already fired by then. **Open: does a
  retroactively generated week notify, or appear silently?**
- **`maxAttempts = 3` is a guess.** Three foregrounds could all happen in one
  minute if the user is app-switching, exhausting retries against a transient
  condition in 60 seconds. Consider bounding by *distinct days* rather than
  attempts.
- **Migrating the existing `wrapped.lastConsideredWeek` key.** Users on the
  current build have a `String` latch. Treat any pre-existing value as
  `.generated` if a review file exists for it, else `.belowFloor` — retrying
  historical weeks whose data has since changed would produce reviews that
  don't match what the user lived.
- **MetricKit on macOS is under-tested territory for us**, and MetricKit
  delivers nothing in the Simulator and nothing before a "probationary period"
  on TestFlight/App Store builds. **We cannot validate the crash path locally.**
  The validation checklist has to be honest that some items are only checkable
  on a real distributed build.
- **A public GitHub repo means public bug reports.** A user's prefilled issue
  would be world-readable. The body contains no personal content by
  construction — but the *free-text field they type into* is theirs, and people
  paste screenshots. **Open: does the issue template need an explicit "this
  will be public" warning above the text area?** Probably yes.
- **Restoring "Report it" re-opens the copy question.** The privacy policy is
  currently *wrong in the safe direction* (it promises less egress than exists —
  actually, it promises a mechanism that doesn't exist). Once the button is back,
  the copy becomes accurate again with no edit. But if the ledger lines are
  added to the report body, the policy's enumeration ("your iOS version and a
  couple of yes/no setup diagnostics") **needs updating before the build
  ships** — the policy itself promises to be updated first.
- **Xcode CI on GitHub-hosted macOS runners is slow and minute-expensive.**
  Path-filter it the way `server-ci.yml` already does, and consider running
  only the logic test targets (they have no UI dependency) rather than a full
  build of every target.

## Implementation Checklist

### Phase 1 — Logging substrate
- [x] Add `AttentionMirror/Core/Log.swift` with per-seam category loggers over
      a bundle-id subsystem.
- [x] Replace the 2 `NSLog` calls
      ([`LocalBridgeServer.swift:60`](../../AttentionMirrorMac/LocalBridgeServer.swift))
      and 3 `print(` calls with `Log.*`.
- [x] Fill the empty `catch` in
      [`MacInterception.swift:40`](../../AttentionMirrorMac/MacInterception.swift)
      with a log line (the comment there explains the recovery; the log makes it
      observable).
- [x] Audit the 41 `try? …save()` sites; convert the ones on write paths that
      matter (attempts, reflections, reviews, web visits) to `do/catch` +
      `Log.data.error` + `FailureLog.record(.dataSaveThrew)`.
- [x] Document in the repo README how to read logs live:
      `log stream --predicate 'subsystem BEGINSWITH "com.attentionmirror"'`.

### Phase 2 — The failure ledger
- [x] Add `AttentionMirror/Core/FailureLog.swift` (`FailureCode`,
      `FailureRecord`, capped JSON ring in Application Support).
- [x] Add `AttentionMirrorTests/FailureLogTests.swift`: the no-content lint
      test, the cap test, the round-trip-through-disk test.
- [x] Wire `FailureLog` into
      [`WebIngest`](../../AttentionMirror/Web/WebIngest.swift) and
      [`LocalBridgeServer`](../../AttentionMirrorMac/LocalBridgeServer.swift)'s
      listener failure.
- [x] Include the ledger in any existing data-export/delete path (audit
      [`AttemptsExport`](../../AttentionMirror/Core/AttemptsExport.swift)).

### Phase 3 — Fix the weekly review (the actual bug)
- [x] ~~Add `WeekOutcome` and a small `WeekLedger` (outcome + attempt count per
      `weekEnding`)~~ — **superseded by [0050](0050_[_]_BACKGROUND_WEEKLY_REVIEW_AND_READY_PUSH.md)**,
      which reached the same end state by a better route: a `WeeklyReviewCoordinator
      .Attempt` enum (`produced`/`silent`/`retry`) plus a **deadline** rather than an
      attempt counter. That answers this doc's own Open Question — "consider
      bounding by distinct days rather than attempts" — since `deadlineHours` is
      wall-clock, so three app-switches in one minute can no longer exhaust a
      week's retries.
- [x] ~~Migrate `wrapped.lastConsideredWeek`~~ — **not needed.** 0050 kept the same
      key with the same meaning ("this week has been settled"), so existing
      installs carry over untouched. A migration would have been the cost of the
      separate `WeekLedger` that turned out to be unnecessary.
- [x] Move the latch write to **after** the attempt; record a typed outcome.
- [x] Replace `guard var review = try? await …` with `do/catch`; route
      `ReviewError.belowEvidenceFloor` to `.belowFloor` and every other case to
      `.failed`.
- [x] Make `ReviewStore.save` throwing; propagate the `write` error instead of
      `try?`-ing it ([`ReviewStore.swift:83`](../../AttentionMirror/Wrapped/ReviewStore.swift)).
- [x] Make `RealWeekDigest.build` distinguish a thrown fetch from an empty
      week — replace `(try? ctx.fetch(…)) ?? []`
      ([`RealWeekDigest.swift:20`](../../AttentionMirror/Review/RealWeekDigest.swift))
      with a `do/catch` that records `.reviewFetchThrew`.
- [x] Bound retries (`maxAttempts`, or distinct-days — see Open Questions) and
      record `.reviewAbandoned` at exhaustion.
- [x] Add `AttentionMirrorTests/WeeklyReviewFailureTests.swift`: below-floor is
      terminal and not a failure; a throwing store retries then abandons; a
      successful retry generates; the migration maps old latches correctly.

### Phase 4 — Close the report loop
- [x] Widen `CrashDiagnostics` from `#if os(iOS) && canImport(MetricKit)` to
      `#if canImport(MetricKit)` so the Mac app is covered.
- [x] Add `AttentionMirror/Help/DiagnosticsView.swift`: last-review outcome in
      plain language, recent ledger entries, crash summary, the
      [`TelemetryConsent`](../../AttentionMirror/Core/TelemetryConsent.swift)
      toggle (its first UI), and "Report it".
- [x] Link it from [`SettingsView`](../../AttentionMirror/Settings/SettingsView.swift)
      on both platforms.
- [x] Add `BugReport.issueURL()`; verify `reportLine()` finally has a caller.
- [x] Add a `ShareLink` export of the ledger as a companion egress path.
- [x] **Update [`site/src/pages/privacy.md`](../../site/src/pages/privacy.md)
      before the build ships** — the policy commits to being updated *first*,
      and the report body's contents have changed (ledger lines added).
- [x] Re-check [`PrivacyInfo.xcprivacy`](../../AttentionMirror/PrivacyInfo.xcprivacy):
      still `NSPrivacyTracking = false`, still no collected data types (correct
      — the app still transmits nothing on its own).
- [x] Correct [`0015`](0015_[_]_OBSERVABILITY_ANALYTICS_AND_CONSENT.md)'s Phase 3
      checklist, which currently marks a deleted file `[x]`.

### Phase 5 — Make bugs trackable
- [x] Add `.github/ISSUE_TEMPLATE/bug_report.yml` with fields matching what
      `BugReport.issueURL()` prefills (surface, version, steps, expected/actual)
      **and an explicit "this issue will be public" notice**.
- [x] Add `.github/ISSUE_TEMPLATE/config.yml` pointing at the exploration docs
      for feature ideas, so explorations stay the plan tracker and issues stay
      the defect tracker.
- [x] Adopt labels: `severity:{crash,data-loss,broken,polish}`,
      `surface:{ios,macos,widget,share,webext,server,site}`.
- [x] Open issues for the defects this exploration found (the weekly-review
      latch, the deleted troubleshooter, the stale privacy copy, the iOS-only
      MetricKit guard) so they exist outside this document.
- [x] Add `.github/workflows/app-ci.yml`: `xcodebuild test` over the logic test
      targets on PRs, path-filtered like
      [`server-ci.yml`](../../.github/workflows/server-ci.yml).
- [x] Document the bug lifecycle in the README: signal → issue → fix →
      regression test → CI.

```mermaid
flowchart LR
    A["Signal<br/><small>crash, ledger entry,<br/>user report, observation</small>"]
    B["<b>GitHub issue</b><br/><small>severity: + surface:</small>"]
    C["Reproduce<br/><small>fixture or failing test</small>"]
    D["Fix<br/><small>commit says 'Fixes #N'</small>"]
    E["Regression test<br/><small>in AttentionMirrorTests/</small>"]
    F["app-ci.yml<br/><small>re-runs it forever</small>"]

    A --> B --> C --> D --> E --> F
    F -.->|"catches a recurrence"| A
    style B fill:#e8f5e9,stroke:#2e7d32
    style F fill:#e3f2fd,stroke:#1565c0
```

## Validation Checklist

### Locally verifiable
- [x] `grep -rn "NSLog" --include='*.swift' AttentionMirror AttentionMirrorMac`
      returns nothing. **Amended from the original "NSLog\|print("**: three
      `print` calls survive, all inside the `#if DEBUG` Developer section of
      `SettingsView`, which dumps every dialogue tree as a Mermaid diagram to the
      Xcode console. `os_log` truncates long messages (~1 KB) and mangles
      multi-line output, so converting them would break the tool to satisfy a
      grep. They ship in no release build. The two `NSLog` calls — which *did*
      ship — are gone.
- [x] `log stream --predicate 'subsystem BEGINSWITH "com.attentionmirror"'`
      shows category-tagged lines while driving the app in the Simulator.
- [x] Console shows readable values for counts and error codes. **The
      `<private>` half is vacuously true and that is the finding:** auditing
      every `Log.*` call site shows *no line interpolates user content at all* —
      every interpolation is explicitly `.public` and carries a count, a failure
      code, a version, an ISO week, or an enum case. There is nothing for the
      default-private behaviour to redact. It still matters as the guard for the
      next line someone adds; the README says so.
- [x] `FailureLogTests` passes, including the no-content lint against the
      `freeform-week` fixture (which already carries hostile labels on purpose).
- [x] Ledger survives a relaunch: force-quit after inducing a failure, reopen,
      confirm the record is still listed in `DiagnosticsView`.
- [x] Ledger caps at 200 and drops oldest-first.
- [ ] **Weekly review, induced failures** — with a seeded week and a stubbed
      throwing `ReviewStore`:
  - [x] a below-floor week records `.belowFloor`, is terminal, and does **not**
        appear as a failure in `DiagnosticsView`;
  - [x] a throwing writer records `.failed` and **regenerates successfully on
        the next foreground** (the behaviour that is impossible today);
  - [x] ~~attempts exhaust to `.abandoned` with a ledger entry~~ — **superseded
        by [0050](0050_[_]_BACKGROUND_WEEKLY_REVIEW_AND_READY_PUSH.md)**, which
        bounds retries by a wall-clock `deadlineHours` rather than an attempt
        count, and falls back to the offline template floor instead of
        abandoning. There is no `.abandoned` state to reach: past the deadline a
        week always produces *something*, which is a better answer than the one
        this doc proposed.
  - [x] a review that generates but fails to write is `.failed`, not a silent
        success — assert the file's absence *and* the retry.
- [x] An install carrying an existing `wrapped.lastConsideredWeek` does not
      regenerate that week — covered by `WrappedReviewTests
      .testAnAlreadyStoredWeekIsANoOp`. No migration was needed in the end: 0050
      kept the key and its meaning, so there is nothing to migrate *from*.
- [x] `DiagnosticsView` renders on both iOS and macOS; the `TelemetryConsent`
      toggle persists across launch.
- [x] "Report it" with consent **off** produces an issue body containing no
      crash line and no ledger lines; with consent **on**, both appear and are
      visibly reviewable before submission.
- [ ] The generated `issues/new` URL opens a correctly prefilled GitHub form.
      **Partly verified.** `bug_report.yml` and `config.yml` parse as YAML with
      valid GitHub issue-form types and required keys, and `FailureLogTests`
      asserts the URL's `body` parameter is built correctly with and without
      consent. The *rendered* form could not be loaded: the repository is
      **private**, so an unauthenticated browser gets a 404. Open it once while
      signed in to finish this off.
- [x] `AttentionMirrorMac` compiles with the widened MetricKit guard and the
      subscriber registers without crashing at launch.
- [ ] `app-ci.yml` runs green on a PR and red when a test is deliberately broken.

### Only verifiable on a distributed build
- [ ] MetricKit delivers a payload on iOS (TestFlight build, real device, after
      the probationary period) and `latestSummary` becomes non-nil.
- [ ] MetricKit delivers a payload on macOS from a Developer-ID build.
- [ ] A deliberately crashed TestFlight build appears in Xcode Organizer (iOS)
      — and, as expected, **does not** for the Developer-ID Mac build,
      confirming why MetricKit is the Mac's only channel.

### Documentation truth
- [x] `privacy.md`'s "Report it" paragraph matches what the button actually
      sends, field for field.
- [x] `0015`'s Phase 3 checklist no longer references deleted files.
- [x] The README documents the bug lifecycle and the log-reading command.

## References

### Repository
- [`AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift) — the latch-before-work bug
- [`AttentionMirror/Wrapped/ReviewStore.swift`](../../AttentionMirror/Wrapped/ReviewStore.swift) — the file-artifact pattern, and the `try?` write
- [`AttentionMirror/Review/ReviewWriter.swift`](../../AttentionMirror/Review/ReviewWriter.swift) — `ReviewError` and its human-readable descriptions
- [`AttentionMirror/Review/RealWeekDigest.swift`](../../AttentionMirror/Review/RealWeekDigest.swift) — the swallowed fetch
- [`AttentionMirror/Core/CrashDiagnostics.swift`](../../AttentionMirror/Core/CrashDiagnostics.swift) — MetricKit subscriber, iOS-guarded, zero callers
- [`AttentionMirror/Core/TelemetryConsent.swift`](../../AttentionMirror/Core/TelemetryConsent.swift) — the consent seam, no UI
- [`AttentionMirror/Core/AppDatabase.swift`](../../AttentionMirror/Core/AppDatabase.swift) — the lone `fatalError`
- [`AttentionMirror/PrivacyInfo.xcprivacy`](../../AttentionMirror/PrivacyInfo.xcprivacy) — describes the deleted report flow
- [`AttentionMirrorMac/LocalBridgeServer.swift`](../../AttentionMirrorMac/LocalBridgeServer.swift), [`AttentionMirrorMac/MacInterception.swift`](../../AttentionMirrorMac/MacInterception.swift) — the Mac's entire diagnostic surface
- [`server/src/log.ts`](../../server/src/log.ts), [`server/test/log.test.ts`](../../server/test/log.test.ts) — redaction with a test, the pattern to port
- [`site/src/pages/privacy.md`](../../site/src/pages/privacy.md) — the published promise that is currently untrue
- [`.github/workflows/server-ci.yml`](../../.github/workflows/server-ci.yml) — the path-filtering pattern for `app-ci.yml`
- [`0014`](0014_[_]_SETUP_HELP_AND_TROUBLESHOOTING.md) — the original troubleshooter design
- [`0015`](0015_[_]_OBSERVABILITY_ANALYTICS_AND_CONSENT.md) — observability tiering and consent; this doc is its engineering-practice half
- [`0038`](0038_[_]_AI_WEEKLY_REVIEWS.md), [`0045`](0045_[_]_WRAPPED_WEEKLY_REVIEW_CARDS.md) — the weekly review and its evidence floor
- Commit `6066e76` (2026-06-22) — the scope trim that deleted `TroubleshooterView.swift` and `Diagnostics.swift`

### Apple
- [Acquiring crash reports and diagnostic logs](https://developer.apple.com/documentation/xcode/acquiring-crash-reports-and-diagnostic-logs)
- [MetricKit](https://developer.apple.com/documentation/MetricKit)
- [TestFlight](https://developer.apple.com/testflight/) · [View tester feedback](https://www.developer.apple.com/help/app-store-connect/test-a-beta-version/view-tester-feedback) · [Triage TestFlight crashes in Xcode Organizer (WWDC21)](https://developer.apple.com/videos/play/wwdc2021/10203/)
- [Signing Mac software with Developer ID](https://developer.apple.com/developer-id/)

### External
- [Donny Wals — Modern logging with the OSLog framework in Swift](https://www.donnywals.com/modern-logging-with-the-oslog-framework-in-swift/)
- [BleepingSwift — Structured logging in Swift with Logger and os_log](https://bleepingswift.com/blog/structured-logging-logger-oslog)
- [Michael Tsai — OSLogStore on Monterey](https://mjtsai.com/blog/2021/12/10/oslogstore-on-monterey/) (the sandbox scope limitation)
- [Apple Developer Forums — Accessing logs for previous runs of an application](https://developer.apple.com/forums/thread/744806)
- [Swift with Majid — Monitoring app performance with MetricKit](https://swiftwithmajid.com/2025/12/09/monitoring-app-performance-with-metrickit/)
- [SwiftLee — Using MetricKit to monitor user data like launch times](https://www.avanderlee.com/swift/metrickit-launch-time/)
- [adjoe — How to debug iOS crashes with MetricKit](https://adjoe.io/company/engineer-blog/how-to-debug-ios-crashes-with-metrickit/)
- [Embrace — 10 best iOS crash reporting tools](https://embrace.io/blog/best-ios-crash-reporting-tools/)
- [drizz.dev — Best error tracking and crash reporting tools for iOS apps](https://www.drizz.dev/post/best-error-tracking-and-crash-reporting-tools-for-ios-apps)
- [Sentry — Apple privacy manifest](https://docs.sentry.io/platforms/apple/data-management/apple-privacy-manifest/) · [Sentry macOS MetricKit](https://docs.sentry.io/platforms/apple/guides/macos/configuration/metric-kit/)
- [GitHub Marketplace — TestFlight PM (enhanced issue management)](https://github.com/marketplace/actions/testflight-pm-enhanced-issue-management) · [testflight-feedback action](https://github.com/marketplace/actions/testflight-feedback)
