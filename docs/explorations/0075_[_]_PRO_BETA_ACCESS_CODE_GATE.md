# Pro Beta: An Access-Code Gate For Payments And The Weekly Review

## Problem Statement

The paid loop works end to end — paywall, StoreKit purchase, desk key, model-
written Sunday review, delivery ledger — and 0069's Subscription section made
it a complete product surface. What has not happened is a single real
purchase on a real App Store build against the production desk. The runbook's
Pass 2 rehearses it in sandbox and staging, but sandbox is not production:
TestFlight purchases carry sandbox receipts that the production desk refuses
(runbook Step 13), and a StoreKit-configuration purchase proves nothing about
Apple's servers, the webhook, or the `.production` environment check.

Chris wants to ship the app to the App Store with the money parts **present
but not offered**: hide the subscription section, the home invitation, and the
weekly review pipeline from ordinary users; keep them reachable for him (and a
few invited testers) behind a code entered in Settings; and, while he is in
there, have the developer tools that are currently `#if DEBUG` — and therefore
absent from every App Store and TestFlight build — available on the same
terms. Then, once a few production weeks have been written and paid for by
real Apple money, flip the gate open for everyone.

The repo has no mechanism for this. `#if DEBUG` is the only gate in the
codebase and 0066 documents, approvingly, that it hides things from TestFlight
too. There is no feature-flag system, no remote config, no passcode UI, and no
environment detection. Everything here is net new — which is a reason to make
it small.

## Executive Summary

**Recommendation: one runtime latch, `ProBeta`, read at four seams, unlocked by
an access code whose hash lives in the local xcconfig — and auto-opened by an
active entitlement, so a paying subscriber can never be locked out of their
own plan.**

- **Locked** (every fresh install): no Subscription section, no
  `WeeklyReviewInviteRow`, no "Last weekly review" section in Diagnostics, and
  the review pipeline does not wake — no desk calls, no failed weeks in the
  ledger, no notification prompt. A `Pro beta` row in Settings is the only
  visible trace, and it asks for a code.
- **Unlocked** (code accepted, or an entitlement is live): exactly today's app,
  plus a `Developer` section that exists in Release for the first time — build
  stamp, replay onboarding, export, and a "write this week now" button. The
  DEBUG-only screens (`PilotDeskView`, `ModelLabView`) stay DEBUG-only; they
  depend on `DebugOverride`, which is compiled out of Release on purpose.
- **The code** is a short string; the binary carries only `SHA256(salt+code)`
  via the `Signing.local.xcconfig → Info.plist` channel the app already uses
  for `SentryDSN` and `TelemetryDeckAppID`. The committed default is blank,
  which means *no code opens it* — CI builds, and a build by anyone without
  the local xcconfig, ship locked.
- **App Review** gets the code in Notes for Review. Guideline 2.3.1 forbids
  *undisclosed* dormant features; a disclosed access-code gate with a working
  back door is the sanctioned shape, and the IAPs can only be reviewed at all
  if the reviewer can reach the paywall.
- **DEBUG builds are unlocked by default** so nothing about the current
  development loop changes; a `-proBetaLocked` launch argument previews the
  locked experience.

It is about 150 lines of new Swift, one new test file, and edits at four
existing call sites. It needs no server change and no schema change. It does
**not** fix the TestFlight gap (runbook Step 13) — that stays a prerequisite
for testing *on TestFlight*, but the whole point of this gate is to test on
the App Store build instead, where Step 13 does not apply.

## Current State In The Repository

### The surfaces that say "money" or "review"

```mermaid
flowchart TB
    subgraph Home["Home — TargetsListView.swift"]
        Row["WeeklyReviewRow<br/>:537 when reviewStore.latest != nil"]
        Invite["WeeklyReviewInviteRow<br/>:550 when showInvite"]
        Gate1["showInvite: entitlement.isSubscribed == false<br/>:376"]
    end
    subgraph Settings["Settings — SettingsView.swift"]
        Sub["SubscriptionSettingsSection()<br/>:78 — status, manage, switch, restore, refund, Subscribe"]
        Dev["Developer section<br/>:150-200 — #if DEBUG"]
    end
    subgraph Diag["Diagnostics — DiagnosticsView.swift"]
        Status["'Last weekly review'<br/>:44-60 → WeeklyReviewStatus.describe()"]
    end
    subgraph Pipeline["Wake sources"]
        FG1["TargetsListView .onChange(scenePhase) :198"]
        FG2["TargetsListView .task :220"]
        BG["BackgroundReviewTask.run :77"]
        Seq["ensureProvisioned → generateIfDue →<br/>flushOwed → arm"]
    end
    Gate1 --> Invite
    Invite -->|tap| Paywall["PaywallView"]
    Sub -->|Subscribe| Paywall
    FG1 --> Seq
    FG2 --> Seq
    BG --> Seq
    Seq -->|"no JWS"| Pilot["obtainPilot → desk 404<br/>(PILOT_MODE off) → week .failed"]
```

- [`TargetsListView.swift:376`](../../ImpulseMirror/Targets/TargetsListView.swift)
  — `showInvite: entitlement.isSubscribed == false`, the single expression
  that stands the invitation on the home. The comment at `:46-48` is explicit
  that entitlement is *read, never enforced* in the view; "the enforcement is
  the desk refusing a key".
- [`SettingsView.swift:78`](../../ImpulseMirror/Settings/SettingsView.swift)
  — `SubscriptionSettingsSection()` (0069), the second and last paywall door.
  In the `isSubscribed == false` state it renders a `Subscribe` button; in the
  `nil` state it still renders `Restore a purchase` — deliberately reachable
  in every state, per 3.1.1.
- [`DiagnosticsView.swift:44-60`](../../ImpulseMirror/Help/DiagnosticsView.swift)
  — the "Last weekly review" section. For a non-subscriber
  `WeeklyReviewStatus.describe()` returns "Weekly reviews are part of the
  subscription…" ([`WeeklyReviewStatus.swift:70-74`](../../ImpulseMirror/Help/WeeklyReviewStatus.swift)),
  which would leak the feature to a locked user.
- [`SettingsView.swift:150-200`](../../ImpulseMirror/Settings/SettingsView.swift)
  — the `#if DEBUG` Developer section: build stamp (`gitStamp`, from the
  "Stamp Git Branch (Debug)" build phase), Review Lab, Pilot Desk, Replay
  Onboarding, Export your reflections.

### The pipeline runs for everyone, and fails for everyone who has not paid

The four-line wake sequence — `ensureProvisioned` → `generateIfDue` →
`flushOwed` → `arm` — is copy-pasted at three sites:
[`TargetsListView.swift:198-212`](../../ImpulseMirror/Targets/TargetsListView.swift)
(foreground), `:220-236` (`.task`), and
[`BackgroundReviewTask.swift:77`](../../ImpulseMirror/Review/BackgroundReviewTask.swift).
For a device with no JWS, [`ReviewWriterResolver.ensureProvisioned`](../../ImpulseMirror/Review/ReviewWriterResolver.swift)
falls through to `obtainPilot`, which 404s against a desk with `PILOT_MODE`
off; `current()` returns nil; and since 0056 removed the template floor,
`generateIfDue` records the week as **failed** in `FailureLog`/`ReviewRunLog`.
So a locked user would, on every Sunday close, make a desk call that cannot
succeed and accrue a failed-week entry in Diagnostics. The gate must stop the
pipeline, not just hide the row.

### What exists to build on

- **`AppLock` / `BiometricLock`** ([`Core/AppLock.swift`](../../ImpulseMirror/Core/AppLock.swift),
  [`Core/BiometricLock.swift`](../../ImpulseMirror/Core/BiometricLock.swift)):
  a one-key `UserDefaults` latch (`privacy.appLock`) and an `LAPolicy
  .deviceOwnerAuthentication` wrapper that fails open when nothing is
  enrolled. The shape of a small `@MainActor @Observable` singleton with one
  persisted Bool is exactly what `ProBeta` wants; the biometric half is not
  relevant.
- **The `Signing.xcconfig` → Info.plist channel** ([`project.yml:210-222`](../../project.yml)):
  `SentryDSN`, `TelemetryDeckAppID`, `CorpusBaseURL`, `AppGroupID` are read
  from `Bundle.main.infoDictionary`, committed blank, filled in the gitignored
  `Signing.local.xcconfig`. Blank means inert. The code hash fits this channel
  without a new mechanism.
- **`OnboardingGate.forceEveryLaunch`** ([`OnboardingGate.swift:46`](../../ImpulseMirror/Onboarding/OnboardingGate.swift))
  and `OnboardingGateTests.testForceEveryLaunchIsOffBeforeMerge` — the
  precedent for a developer switch whose shipping value is pinned by a test.
- **`KeychainItem`** ([`Review/KeychainItem.swift`](../../ImpulseMirror/Review/KeychainItem.swift))
  — the only Keychain helper; `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`.
  Not needed here: the unlock latch protects nothing secret.
- **`EntitlementState.shared.snapshot?.isEntitled`** ([`Entitlement.swift:230`](../../ImpulseMirror/Review/Entitlement.swift))
  — the plain-Swift "is this device currently entitled" answer the gate can
  OR with.
- **Nothing** for environment detection: no `appStoreReceiptURL`, no
  `AppTransaction.environment`, no `Transaction.environment` anywhere
  (runbook Step 13 is still open).
- **No UI test target.** `ImpulseMirrorTests` is XCTest-only, so the gate's
  tests will be unit tests of pure functions, in the style of
  `SubscriptionStatusTests`.

### Prior mentions in the docs

- 0066 `:295-318`: "`#if DEBUG` is the right gate for developer-facing rows…
  TestFlight builds are Release, so debug rows disappear from TestFlight too."
  True, and the constraint this exploration exists to route around.
- 0039 `:233`: a deferred row — "TestFlight-visible hidden screen — later, if
  external testers should compare models; needs consent copy first." Never
  built.
- 0068 `:123`, 0026 `:280`: "hidden gesture" used pejoratively. The repo's
  taste is against tap-seven-times affordances; a visible row that asks for a
  code is the honest alternative.
- Runbook Step 13 (`LAUNCH_READINESS_RUNBOOK.md:773-808`): TestFlight =
  Release build → production desk; TestFlight purchase = sandbox receipt →
  refused. "A tester pays pretend money, gets no key, no review, ever."

## External Research

**Guideline 2.3.1 (hidden features).** "Don't include any hidden, dormant, or
undocumented features in your app; your app's functionality should be clear to
end users and App Review." The practical reading from the developer forums and
the [MacRumors thread on 2.3.1 and feature flags](https://forums.macrumors.com/threads/section-2-3-1-of-the-app-store-review-guidelines-and-feature-flags.2032080/)
is consistent: a feature that App Review cannot reach cannot be switched on
later, but a feature that is *disclosed* in Notes for Review with a back door
the reviewer can use is acceptable — that is the shape of every enterprise app
with a demo account. Apple's own [guideline text](https://developer.apple.com/app-store/review/guidelines/)
adds that new features must be "described with specificity in the Notes for
Review section". So the gate is fine; a gate Apple does not know about is not.

**Guideline 2.1 (demo credentials).** Anything behind a login or code needs
working credentials in the review notes. The access code *is* the demo
credential.

**Guideline 3.1.1 / 3.1.2.** Restore must remain reachable for anyone
entitled, and the subscription's manage/cancel path must exist. This is why the
gate auto-opens on entitlement: a subscriber — including one who redeemed an
offer code or restored on a new device — must always see the Subscription
section, code or no code. 0069's legal-links work is untouched.

**Detecting the environment.** StoreKit 2 exposes `AppTransaction.shared`
(iOS 16+) with `.environment` ∈ {`.production`, `.sandbox`, `.xcode`}, and
every `Transaction` carries the same. The older check is
`Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"`, which
is true for TestFlight *and* Xcode builds and false on the App Store
([zetrider](https://zetrider.medium.com/how-to-detect-testflight-simulator-appstore-device-working-with-ios-b449d1ec7ca8),
[Apple forum](https://developer.apple.com/forums/thread/704156)). Either could
auto-unlock the beta for TestFlight testers without a code — but TestFlight
purchases still hit the Step 13 wall, so auto-unlock there buys a visible
paywall and a guaranteed-failed review. Not recommended until Step 13 is
closed.

**Hidden debug menus in production.** The common pattern is a tap-N-times
gesture on the version row, or a passcode-protected screen, sometimes backed
by a server check. The AirTag firmware's four-tap debug menu was removed by
Apple within one beta cycle
([9to5Mac](https://9to5mac.com/2021/05/06/hidden-debug-mode-for-airtags-found-in-ios-14-5/)),
which is a fair illustration of how "hidden" reads to Apple. A visible,
disclosed row with a code is the defensible version.

**Testing subscriptions in production without paying list price.** App Store
Connect offer codes for auto-renewable subscriptions can be configured as
free for N periods and redeemed through
`apps.apple.com/redeem?ctx=offercodes&id=<appId>&code=<code>` with no in-app
support required. That lets Chris and invited testers run the production loop
with a real `.production` transaction and a $0 charge, and it is a better
answer than buying the plan from his own developer Apple ID.

## Key Findings

1. **Hiding payments is a three-site change; hiding the review is a
   pipeline change.** The invite (`:376`), the Subscription section (`:78`),
   and the Diagnostics copy (`:44`) are the payment surfaces. The review itself
   renders whenever `ReviewStore` has a week, independent of entitlement, and
   is *produced* by three identical wake sequences — so the gate has to stand
   in front of `generateIfDue`, or locked users accrue failed weeks and make
   pointless desk calls.
2. **The existing Developer section cannot simply be un-`#if DEBUG`'d.**
   `PilotDeskView` and `ModelLabView` are whole-file DEBUG and lean on
   `DebugOverride` (compiled out of Release — "that is the whole security
   property") and the DEBUG-only `ReviewWriterResolver.pilotToken`. The Pilot
   Desk is also useless in production, where `PILOT_MODE` is off. What is
   worth promoting into a Release-visible Developer section is the read-only
   and self-serve set: build stamp, Replay Onboarding, Export, plus a new
   "write this week now" that the runbook's production verification actually
   needs.
3. **The unlock protects nothing secret.** Worst case, someone extracts the
   hash and brute-forces a short code: they can now see a paywall and pay
   Chris money, and export their own reflections. That bounds the security
   design — a hash plus a try-counter is plenty; a server round-trip would be
   theatre.
4. **Entitlement must override the lock.** Offer codes, promo redemption,
   restores, and Family Sharing can all make a device entitled without ever
   entering the code. A locked app on an entitled device would hide Manage and
   Cancel — a 3.1.1 problem and a support nightmare.
5. **The latch is a per-device UserDefaults value, and that is fine.** 0065's
   "no new per-device latches" rule is about user-week facts that would
   double under sync. Whether *this device* has been shown the beta is
   genuinely per-device, and a relaxed rule (entitlement unlocks everywhere)
   makes the divergence harmless.
6. **DEBUG must stay unlocked by default** or every existing test, preview
   launch argument, and the `verify-*` harnesses that drive the review on a
   debug build break. The locked state is previewed, not defaulted, in DEBUG.
7. **The App Store product page will list the subscription** once the IAPs
   are approved, even while the app hides them. That is cosmetic and
   unavoidable if production purchases are to be testable at all (IAPs must
   be Ready for Sale to be purchasable), and the review notes should say so.

## Options And Tradeoffs

### How to unlock

| Option | What it is | For | Against |
| --- | --- | --- | --- |
| **A. Access code, hash in local xcconfig** | A `Pro beta` row asks for a code; `SHA256(salt+code)` compared to an Info.plist value | Tiny; reuses an existing channel; blank-by-default means CI/strangers ship locked; disclosable to App Review as a demo credential; works on the App Store build | Code lives in Chris's head and `Signing.local.xcconfig`; rotating it needs a release |
| B. Environment auto-unlock | `AppTransaction.shared.environment != .production` unlocks | No code to type; testers on TestFlight get it free | Does *not* unlock the App Store build, which is the build being tested; TestFlight purchases still fail at the desk until Step 13; Xcode builds are already DEBUG |
| C. Server-issued unlock | Desk endpoint exchanges a code for a signed grant; revocable | Rotatable without a release; could scope testers | A desk change, a new route, a new secret, offline failure modes — to protect a paywall |
| D. Hidden gesture on the version row | Tap seven times | Zero UI | Undisclosed by construction (2.3.1 risk); the repo's stated taste is against it; still needs a code or it is public |
| E. Deep link `impulsemirror://beta?code=` | Router already exists | Shareable to testers as a tappable link | Same hash check as A, just a second entry point; worth adding *later* for invited testers, not instead of A |

**A, with B and E as optional later additions.** B only after Step 13.

### What the gate should cover

| Scope | Locked hides | Notes |
| --- | --- | --- |
| **Payments only** | Subscription section, invite row, non-subscriber Diagnostics copy | Review pipeline still wakes and fails weekly for everyone; no |
| **Payments + review pipeline** ✅ | The above, plus no `generateIfDue` wake | Existing reviews (if any) still render — they are the user's data |
| Payments + review + existing reviews | Also hides `WeeklyReviewRow` | Relocking would make a written week vanish; no reason to |

### Where to put the developer tools

| Option | For | Against |
| --- | --- | --- |
| Promote the whole `#if DEBUG` Developer section to "unlocked" | One section | Pulls `PilotDeskView`/`ModelLabView`/`DebugOverride` into Release; Pilot Desk is dead in production anyway |
| **Two tiers: Release-visible "Developer" when unlocked; DEBUG-only rows stay DEBUG inside it** ✅ | Keeps 0066's property that Release is not steerable; gives production the rows it needs (stamp, export, replay, write-now) | Two `#if`s in one section — readable with comments |
| Separate "Pro beta" section, separate "Developer" section | Clear naming | Two headers for one audience |

### Where the latch lives

`UserDefaults` (`proBeta.unlocked`), mirroring `AppLock`. Keychain would
survive an uninstall, which is the opposite of what a tester wants, and the
value is not a secret. `StoredValueTests` pins the literal key.

## Recommendation

Build `ProBeta` — one `@MainActor @Observable` singleton with a persisted
`isUnlocked`, a pure `unlock(code:)`, and a derived `isActive` that is
`isUnlocked || EntitlementState.shared.snapshot?.isEntitled == true`; in
DEBUG, `isUnlocked` defaults true unless `-proBetaLocked` is passed. Read it at
the four seams. Add a `Pro beta` row to Settings that hosts the code entry when
locked and the Subscription + Developer sections when active. Ship the hash
through `Signing.local.xcconfig`. Put the code in Notes for Review. Leave the
paywall, the desk, and the pipeline internals alone.

```mermaid
stateDiagram-v2
    [*] --> Locked: fresh install (Release)
    [*] --> Unlocked: DEBUG build
    Locked --> Unlocked: correct code\n(hash matches Info.plist)
    Locked --> Entitled: purchase via offer code / restore /\nFamily Sharing — no code needed
    Unlocked --> Entitled: purchase
    Entitled --> Unlocked: subscription lapses\n(latch stays)
    Entitled --> Locked: lapses AND never entered code
    Unlocked --> Locked: "Lock Pro beta" row
    note right of Locked
        No Subscription section, no invite,
        no review wake, no "Last weekly review".
        One row: Settings › Pro beta.
    end note
    note right of Entitled
        isActive is true regardless of the latch:
        Manage / Cancel / Restore always reachable (3.1.1).
    end note
```

```mermaid
sequenceDiagram
    participant U as Chris / tester
    participant S as Settings › Pro beta
    participant P as ProBeta
    participant I as Info.plist (ProBetaCodeHash)
    participant H as Home + wake sources
    U->>S: enter code
    S->>P: unlock(code:)
    P->>I: read hash (blank → always false)
    P->>P: SHA256(salt + code) == hash ?
    alt match
        P-->>S: isUnlocked = true (UserDefaults)
        S-->>U: Subscription + Developer sections appear
        H->>P: isActive? — yes
        H->>H: next foreground: ensureProvisioned → generateIfDue → …
    else no match
        P-->>S: false; tries += 1 (60 s backoff after 5)
    end
```

### Changes, by file

| File | Change |
| --- | --- |
| `ImpulseMirror/Core/ProBeta.swift` (new) | The latch, the hash check, the try counter, the DEBUG default, `-proBetaLocked` |
| `ImpulseMirror/Settings/ProBetaSection.swift` (new) | Code-entry row when locked; `SubscriptionSettingsSection` + Developer rows when active; "Lock Pro beta" |
| `ImpulseMirror/Settings/SettingsView.swift` | Replace the bare `SubscriptionSettingsSection()` at `:78` and the `#if DEBUG Developer` block at `:150-200` with `ProBetaSection()` |
| `ImpulseMirror/Targets/TargetsListView.swift` | `showInvite: ProBeta.shared.isActive && entitlement.isSubscribed == false`; wrap the two wake sequences in a shared `WeeklyReviewWake.run` that returns early when inactive |
| `ImpulseMirror/Review/BackgroundReviewTask.swift` | Same early return in `run` (still re-arms so the schedule survives an unlock) |
| `ImpulseMirror/Help/DiagnosticsView.swift` | Omit the "Last weekly review" section when inactive |
| `Signing.xcconfig`, `project.yml` | `PRO_BETA_CODE_HASH` (blank) → Info.plist `ProBetaCodeHash`; the Mac target too |
| `ImpulseMirrorTests/ProBetaTests.swift` (new) | Hash match/mismatch, blank hash never opens, entitlement overrides, DEBUG default, backoff, stored key literal |
| `docs/LAUNCH_READINESS_RUNBOOK.md` | A "Notes for Review" paragraph and a "first production week" step that uses the gate |

## Example Code

```swift
// ImpulseMirror/Core/ProBeta.swift
import Foundation
import CryptoKit
import Observation

/// The Pro beta latch (0074): whether this device may see payments, the weekly
/// review pipeline, and the Release-visible developer rows. Unlocked by an
/// access code whose hash ships in Info.plist (blank → nothing opens it), and
/// overridden by a live entitlement — a subscriber is never locked out of
/// their own plan. DEBUG builds start unlocked so nothing about the
/// development loop changes; `-proBetaLocked` previews the shipped state.
@MainActor @Observable
final class ProBeta {
    static let shared = ProBeta()
    private static let key = "proBeta.unlocked"          // pinned by StoredValueTests
    private static let salt = "com.impulsemirror.probeta.v1"

    private(set) var isUnlocked: Bool
    private(set) var failedTries = 0
    private(set) var lockedUntil: Date?

    /// What the views and the wake sources read.
    var isActive: Bool {
        isUnlocked || EntitlementState.shared.snapshot?.isEntitled == true
    }

    init(defaults: UserDefaults = .standard, arguments: [String] = CommandLine.arguments) {
        #if DEBUG
        let debugDefault = !arguments.contains("-proBetaLocked")
        #else
        let debugDefault = false
        #endif
        isUnlocked = defaults.object(forKey: Self.key) as? Bool ?? debugDefault
    }

    /// The shipped hash; blank in the committed xcconfig, so CI and strangers
    /// build an app no code can open.
    static var shippedHash: String? {
        let v = Bundle.main.infoDictionary?["ProBetaCodeHash"] as? String
        return (v?.isEmpty ?? true) ? nil : v
    }

    static func hash(_ code: String) -> String {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let digest = SHA256.hash(data: Data((salt + trimmed).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Pure on the inputs so the test can drive it without Info.plist.
    @discardableResult
    func unlock(code: String, against hash: String? = ProBeta.shippedHash,
                now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        if let until = lockedUntil, now < until { return false }
        guard let hash, Self.hash(code) == hash else {
            failedTries += 1
            if failedTries >= 5 { lockedUntil = now.addingTimeInterval(60); failedTries = 0 }
            return false
        }
        isUnlocked = true
        defaults.set(true, forKey: Self.key)
        return true
    }

    func lock(defaults: UserDefaults = .standard) {
        isUnlocked = false
        defaults.set(false, forKey: Self.key)
    }
}
```

```swift
// The one wake sequence, in one place, behind the gate.
// ImpulseMirror/Review/WeeklyReviewWake.swift
enum WeeklyReviewWake {
    @MainActor
    static func run(ctx: ModelContext, source: WakeSource) async {
        // 0074 — a locked device neither calls the desk nor records a failed
        // week. Re-arm anyway so the schedule is live the moment it unlocks.
        guard ProBeta.shared.isActive else { BackgroundReviewTask.arm(); return }
        try? await ReviewWriterResolver.ensureProvisioned()
        await WeeklyReviewCoordinator.generateIfDue(
            ctx: ctx, writer: ReviewWriterResolver.current(), source: source)
        await ReviewReceiptOutbox.flushOwed()
        BackgroundReviewTask.arm()
    }
}
```

```swift
// ImpulseMirror/Settings/ProBetaSection.swift — the shape, not the polish
struct ProBetaSection: View {
    @State private var beta = ProBeta.shared
    @State private var code = ""
    @State private var wrong = false

    var body: some View {
        if beta.isActive {
            SubscriptionSettingsSection()                 // 0069, unchanged
            Section("Developer") {
                BuildStampRow()                            // gitStamp, now Release too
                Button("Write this week now") { /* generateIfDue(force:) */ }
                #if os(iOS)
                Button("Replay Onboarding") { OnboardingPresenter.shared.present() }
                #endif
                ExportReflectionsRow()                     // AppLock-gated as today
                #if DEBUG
                NavigationLink("Review Lab") { ModelLabView() }
                NavigationLink("Pilot Desk") { PilotDeskView() }
                #endif
                if beta.isUnlocked {
                    Button("Lock Pro beta", role: .destructive) { beta.lock() }
                }
            }
        } else {
            Section {
                SecureField("Access code", text: $code)
                    .onSubmit { wrong = !beta.unlock(code: code) }
            } header: { Text("Pro beta") } footer: {
                Text(wrong ? "That code didn't match."
                           : "Weekly reviews and subscriptions are in a closed beta. Enter the code you were given to join.")
            }
        }
    }
}
```

```
# Signing.local.xcconfig (gitignored) — generate with:
#   printf 'com.impulsemirror.probeta.v1%s' "$CODE" | shasum -a 256
PRO_BETA_CODE_HASH = 3f2a…e9
```

## Risks And Open Questions

- **The "Stamp Git Branch (Debug)" build phase is Debug-only**
  ([`project.yml:134-144`](../../project.yml)), so the promoted build-stamp row
  reads "unstamped" in Release unless the phase is widened. Cheap to widen;
  decide whether the stamp should be in a shipped binary (it is only a branch
  name and a short hash).
- **"Write this week now" in Release** is new capability: it bypasses the
  48-hour deadline and the once-per-close guard. It must not regenerate a
  week that exists (`weekExists` guards that already) and should call the
  same `generateIfDue` with a forced close rather than a new path, so it
  inherits the ledger and receipt behaviour. Make it DEBUG-only if that proves
  fiddly — the production verification can also wait for Sunday.
- **An entitled device that never entered the code** sees Subscription but
  should it see Developer? Recommendation: no — `isActive` opens the product
  surfaces, `isUnlocked` opens the developer rows (the sketch above does
  this for "Lock" only; extend it).
- **Existing installs.** Today's TestFlight/dev installs are DEBUG or
  Release-with-no-hash; a Release build with the hash will start **locked**
  on every current device. That is the intended behaviour, but say so in the
  release notes to testers.
- **The App Store product page lists the IAPs** once approved, and
  `privacy.md` / `terms.md` already describe the subscription. A user who
  reads the page and cannot find the paywall may email. The `Pro beta` footer
  copy exists to answer that. Should the store description mention the beta?
  Chris's call.
- **Review notes wording.** Something like: *"Weekly Review and its
  subscription are in a closed beta behind an access code. Settings › Pro
  beta › enter `XXXX`. The subscription products are live so the reviewer can
  purchase in sandbox."* Keep the code out of the public description.
- **Mac target.** `SettingsView` compiles for Mac; `ProBetaSection` must too.
  No `UNUserNotificationCenter` or BG-task concerns there, but the xcconfig
  variable needs to flow into the Mac Info.plist as well.
- **Rotation.** Changing the code means a release. Acceptable for a beta; if
  it ever needs to be revocable per tester, that is option C and a desk
  route — not now.
- **Step 13 is still open.** This gate makes the *App Store* build testable
  with real money or an offer code; it does nothing for TestFlight purchases,
  which still hit the production desk with a sandbox receipt. Do not invite
  TestFlight testers to buy until Step 13 lands, or give them the code only
  for the Developer rows.
- **0065 sync rule.** `proBeta.unlocked` is a new per-device latch. It is
  deliberately not synced: entitlement already opens the product surfaces on
  every device, and "has this device been shown developer rows" is device
  state. Note it next to the cooldown-stamp exception in CLAUDE.md.

## Implementation Checklist

- [ ] `ImpulseMirror/Core/ProBeta.swift`: latch, `hash`, `unlock(code:against:now:)`, `lock()`, try counter with 60 s backoff, DEBUG default + `-proBetaLocked`, `isActive` ORs entitlement.
- [ ] `Signing.xcconfig`: `PRO_BETA_CODE_HASH =` (blank, committed); `project.yml`: `ProBetaCodeHash: $(PRO_BETA_CODE_HASH)` in both the iOS and Mac Info.plist blocks; a comment with the `shasum` one-liner.
- [ ] `Signing.local.xcconfig` on the dev Mac: real hash. Note in `docs/LAUNCH_READINESS_RUNBOOK.md` Appendix A.
- [ ] `ImpulseMirror/Review/WeeklyReviewWake.swift`: the shared wake sequence with the early return; replace the three copies in `TargetsListView.swift:198-212`, `:220-236`, and `BackgroundReviewTask.run`.
- [ ] `TargetsListView.swift:376`: `showInvite: ProBeta.shared.isActive && entitlement.isSubscribed == false`.
- [ ] `DiagnosticsView.swift:44`: wrap the "Last weekly review" section in `if ProBeta.shared.isActive`.
- [ ] `ImpulseMirror/Settings/ProBetaSection.swift`: locked → code entry with footer copy; active → `SubscriptionSettingsSection` + Developer section (stamp, write-now, replay, export, DEBUG-only Review Lab / Pilot Desk, Lock).
- [ ] `SettingsView.swift`: swap `:78` and the `#if DEBUG Developer` block for `ProBetaSection()`; move `gitStamp` and the export plumbing into the new file or a `BuildStampRow`/`ExportReflectionsRow`.
- [ ] Widen the "Stamp Git Branch" build phase to Release, or accept "unstamped" — decide and record.
- [ ] `ImpulseMirrorTests/ProBetaTests.swift`: correct code opens; wrong code does not and counts; blank hash never opens; backoff after five; entitlement makes `isActive` true while `isUnlocked` is false; `-proBetaLocked` flips the DEBUG default; Release default is locked (compile-time assert via `#if !DEBUG` test or a documented manual check).
- [ ] `StoredValueTests`: pin `"proBeta.unlocked"` and `"ProBetaCodeHash"` as literals.
- [ ] `WakeSourceTests` / `PipelineRobustnessTests`: a locked device's wake does not call the desk and records no failed week; an unlocked one behaves exactly as before.
- [ ] `CLAUDE.md`: a short "Pro beta gate (0074)" paragraph — what is hidden, that entitlement overrides the lock, that DEBUG is unlocked, and the per-device-latch note under the sync rules.
- [ ] `docs/LAUNCH_READINESS_RUNBOOK.md`: Notes-for-Review paragraph with the code; an offer-code step for the first production purchase; a "first production week" verification that reads the Developer section's build stamp and the desk's ledger.
- [ ] Release notes to current testers: the app ships locked; here is the code.

## Validation Checklist

- [ ] Fresh Release install (no code): Settings shows Mirrors, Pro beta (code entry), Privacy, Feedback, version — no Subscription, no Developer; Home shows no invite; Diagnostics shows no "Last weekly review"; across a Sunday close the desk logs no call from the device and `ReviewRunLog` is empty.
- [ ] Enter the wrong code five times: footer says it did not match; a sixth try inside 60 s is refused.
- [ ] Enter the right code: Subscription section and Developer section appear without relaunch; the invite appears on Home; the next foreground runs the wake.
- [ ] Lock Pro beta: everything disappears again; an already-written review still shows on Home.
- [ ] Redeem an offer code on a *locked* device: Subscription section appears (Manage / Cancel / Restore reachable) without the code; Developer does not.
- [ ] DEBUG build with no arguments: identical to today — every existing test green, `verify-weekly-review.sh` and `verify-paid-loop.sh` unchanged.
- [ ] DEBUG build with `-proBetaLocked`: the locked experience, for screenshots and review.
- [ ] CI (`app-ci.yml`, blank hash): builds green; `ProBetaTests` pass without Info.plist.
- [ ] Mac build: the section renders and the gate applies.
- [ ] One App Store build, one real `.production` transaction (offer code), one Sunday: a model-written review arrives on Chris's phone, the desk ledger shows issued + receipt, and nobody else's device has called the desk.

## References

- [`ImpulseMirror/Settings/SettingsView.swift`](../../ImpulseMirror/Settings/SettingsView.swift) — Subscription at `:78`, DEBUG Developer at `:150-200`
- [`ImpulseMirror/Review/SubscriptionSettings.swift`](../../ImpulseMirror/Review/SubscriptionSettings.swift) — 0069's section
- [`ImpulseMirror/Targets/TargetsListView.swift`](../../ImpulseMirror/Targets/TargetsListView.swift) — invite `:376`, wakes `:198`, `:220`, rows `:534-553`
- [`ImpulseMirror/Review/BackgroundReviewTask.swift`](../../ImpulseMirror/Review/BackgroundReviewTask.swift), [`ReviewWriterResolver.swift`](../../ImpulseMirror/Review/ReviewWriterResolver.swift), [`ProvisionedKey.swift`](../../ImpulseMirror/Review/ProvisionedKey.swift)
- [`ImpulseMirror/Help/DiagnosticsView.swift`](../../ImpulseMirror/Help/DiagnosticsView.swift), [`WeeklyReviewStatus.swift`](../../ImpulseMirror/Help/WeeklyReviewStatus.swift)
- [`ImpulseMirror/Core/AppLock.swift`](../../ImpulseMirror/Core/AppLock.swift), [`OnboardingGate.swift:46`](../../ImpulseMirror/Onboarding/OnboardingGate.swift)
- [`project.yml`](../../project.yml) `:134-144` (stamp phase), `:210-222` (xcconfig → Info.plist)
- [`docs/LAUNCH_READINESS_RUNBOOK.md`](../LAUNCH_READINESS_RUNBOOK.md) — Step 6 (PILOT_MODE), Step 13 (TestFlight gap)
- 0066 `LAUNCH_SCOPE_SIMPLIFICATION` — `#if DEBUG` as the gate, and its TestFlight consequence; 0069 — plan management; 0061 — the paid loop; 0065 — per-device latches
- [App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) — 2.1, 2.3.1, 3.1.1, 3.1.2
- [MacRumors: Section 2.3.1 and feature flags](https://forums.macrumors.com/threads/section-2-3-1-of-the-app-store-review-guidelines-and-feature-flags.2032080/); [Apple forum: Guideline 2.3.1 hidden features](https://developer.apple.com/forums/thread/127626)
- [Detecting TestFlight vs App Store](https://zetrider.medium.com/how-to-detect-testflight-simulator-appstore-device-working-with-ios-b449d1ec7ca8); [Apple forum: TestFlight or App Store?](https://developer.apple.com/forums/thread/704156)
- [9to5Mac: AirTag hidden debug mode](https://9to5mac.com/2021/05/06/hidden-debug-mode-for-airtags-found-in-ios-14-5/)
