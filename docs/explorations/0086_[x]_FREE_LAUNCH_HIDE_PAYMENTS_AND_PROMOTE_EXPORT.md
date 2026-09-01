# Free Launch: Hide Payments, Weekly Reviews, and the Developer Panel; Promote Export

## Problem Statement

Chris wants to go live with a **completely free** app: tracking and
reflection only, no reporting. Concretely:

1. No "Your week, mirrored" / weekly review anywhere.
2. No subscription surfaces — no paywall, no invite, no Manage/Cancel rows.
3. No developer panel in production — not even the password-protected
   ("Pro beta" access code) version. Production Settings should be simple.
4. **Export must always be available.** Today "Export your reflections"
   lives inside the developer panel; it should be a plain user feature.

The question this exploration answers: how much of that is already true
after 0075, what remains visible, and what is the smallest honest change
that ships it — without deleting the paid loop we intend to launch later.

## Executive Summary

**0075 already built the free app.** A fresh App Store install is locked:
no Subscription section, no home invitation, no "Last weekly review" in
Diagnostics, and the wake sources never run the review pipeline (no desk
call, no failed weeks). What 0075 deliberately left visible is the *door*:
a "Pro beta" code-entry row in Settings, and — behind the committed access
code — the Developer section, which is where export lives.

So the free launch is **one knob plus one relocation**:

- **Blank the knob.** `PRO_BETA_CODE_HASH =` (empty) in `Signing.xcconfig`
  already means "no code opens this build" (`ProBeta.shippedHash` returns
  nil, `unlock` always fails — pinned by `testABlankHashNeverOpens`). Add
  the missing half: when no code can open the build, **don't render the
  code-entry row either**. A code-entry row that no code can open is a lie
  today; fixing that lie *is* the hide-everything feature. Expose it as
  `ProBeta.isOffered` (`shippedHash != nil`) and key the row on it.
- **Promote export.** Move "Export your reflections" out of
  `ProBetaDeveloperSection` into the Privacy section of Settings,
  unconditionally visible, still behind the flat app lock. Update
  `privacy.md` and the 0066 "users get no bulk export" record.

Everything else stays parked, not deleted — the same policy as the web
park (0066): `Review/`, `PaywallView`, `Entitlement`, the desk client, and
their tests all keep compiling in every build; they are simply
unreachable. Internal/TestFlight builds that need the beta back set the
hash in `Signing.local.xcconfig` (the "stale local hash wins" rule stops
being a hazard and becomes the feature).

## Current State In The Repository

### What 0075 already hides on a locked device

The single gate is `ProBeta` ([ProBeta.swift](ImpulseMirror/Core/ProBeta.swift)),
with two reads:

- `isActive` (= `isUnlocked || entitled()`) — product surfaces and wake
  sources.
- `isUnlocked` — the latch alone; the Developer rows.

Already gated (nothing to do for these):

| Surface | File | Gate |
| --- | --- | --- |
| Subscription section | [ProBetaSection.swift:23](ImpulseMirror/Settings/ProBetaSection.swift:23) | `isActive` → shows code entry instead |
| Home "unlock weekly reviews" invite | [TargetsListView.swift:386](ImpulseMirror/Targets/TargetsListView.swift:386) | `showInvite: ProBeta.shared.isActive && …` |
| Paywall | [TargetsListView.swift:173](ImpulseMirror/Targets/TargetsListView.swift:173), [SubscriptionSettings.swift](ImpulseMirror/Review/SubscriptionSettings.swift) | only reachable from the two rows above |
| "Last weekly review" in Diagnostics | [DiagnosticsView.swift:47](ImpulseMirror/Help/DiagnosticsView.swift:47) | `ProBeta.shared.isActive` |
| The whole review pipeline (provision → generate → receipt) | [WeeklyReviewWake.swift:36](ImpulseMirror/Review/WeeklyReviewWake.swift:36) | `guard gate.isActive` — the ONLY wake sequence; a locked device calls no server and records no failed week |
| Home "Your week, mirrored" row | [TargetsListView.swift:565](ImpulseMirror/Targets/TargetsListView.swift:565) | indirectly: renders only `if let review`, and a locked device never generates one |

### What remains visible in a shipped build today

1. **The "Pro beta" code-entry row** —
   [ProBetaSection.swift:26-37](ImpulseMirror/Settings/ProBetaSection.swift:26)
   renders a `SecureField` + Unlock button with footer copy that names
   "Weekly reviews and subscriptions". This is the app's one visible trace
   of the paid loop, and it is exactly what Chris wants gone.
2. **The Developer section is *reachable* in Release** — the access code is
   committed in `Signing.xcconfig` (line 51, beside its hash), so every
   build from the repo accepts it. `ProBetaDeveloperSection`
   ([ProBetaSection.swift:60](ImpulseMirror/Settings/ProBetaSection.swift:60))
   keys on `isUnlocked` and carries: Build stamp, "Write this week now",
   Replay Onboarding, **Export your reflections**, Lock Pro beta (Review
   Lab and Pilot Desk are already `#if DEBUG` inside it).
3. **Export lives only there** —
   [ReflectionsExport.swift](ImpulseMirror/Core/ReflectionsExport.swift) is
   sound (schemaVersion 5, demo surfaces excluded, full text, app-lock
   gated at the button), but its only button is a developer row, and its
   doc comment still calls it "a DEBUG-only local dump".
4. **Site copy sells the subscription in the present tense** —
   [terms.md:20-49](site/src/pages/terms.md:20) ("The subscription",
   pricing, one-device-per-week) and
   [privacy.md:11](site/src/pages/privacy.md:11) ("when the AI writes your
   weekly review, that week's reasons go to the AI provider") plus the
   server section describing receipt checks.
5. **The launch runbook's App Review story assumes the beta is offered** —
   `docs/LAUNCH_READINESS_RUNBOOK.md` step 15 puts the access code in
   Notes for Review, which is what made a *disclosed* dormant feature
   legal under guideline 2.3.1. With the door removed, that step inverts.
6. **StoreKit is still asked at launch** —
   [TargetsListView.swift:229](ImpulseMirror/Targets/TargetsListView.swift:229)
   `await entitlement.refresh()` before the wake. Harmless (local query,
   no products purchasable), and load-bearing for 3.1.1 should anyone ever
   be entitled.

### Structural facts that constrain the design

- **DEBUG starts unlocked regardless of the hash**
  ([ProBeta.swift:98-102](ImpulseMirror/Core/ProBeta.swift:98)) — so
  blanking the committed hash changes nothing about the development loop,
  Review Lab, Pilot Desk, or the previews. `-proBetaLocked` still previews
  the shipped state.
- **A blank hash already means "no code opens this build"** — documented
  in `Signing.xcconfig` and `ProBeta.shippedHash`, pinned by
  `ProBetaTests.testABlankHashNeverOpens`. The old pre-2026-08-22 default
  *was* blank; we are returning to it deliberately.
- **`Signing.local.xcconfig` wins** — a hash set there overrides the
  committed blank (CLAUDE.md calls this out as a foot-gun; here it is the
  mechanism for internal beta builds).
- **The unit-test host launches `-proBetaLocked`** (load-bearing per 0075:
  a locked host never provisions, so tests own the desk protocol). Nothing
  in this change touches that.
- **CI never compiles Release** (0066/0068 caveat) — which is an argument
  for a *runtime* hide (blank hash read from Info.plist) over new
  `#if !DEBUG` gates that no CI job would ever compile.
- **The Mac target compiles all of `ImpulseMirror/`** — `SettingsView`,
  `ProBetaSection`, and the export row change on both platforms at once;
  `ShareLink` works on macOS.
- **`proBeta.unlocked` is a persisted per-device latch** — a device that
  was ever unlocked (Chris's own) stays unlocked even under a blank hash;
  "Lock Pro beta" is the way back. No App Store user can be in this state.

### How the gate reads flow after the change

```mermaid
flowchart TD
    subgraph knob["Signing.xcconfig"]
        H["PRO_BETA_CODE_HASH = (blank)"]
    end
    H -->|"project.yml → Info.plist ProBetaCodeHash"| SH["ProBeta.shippedHash == nil"]
    SH --> IO["isOffered == false"]

    IO -->|hides| Row["Settings 'Pro beta' code-entry row"]
    SH -->|"unlock() always fails"| UL["isUnlocked stays false (Release)"]
    UL -->|hides| Dev["Developer section"]
    UL --> IA["isActive == false (nobody entitled)"]
    IA -->|already hides| Inv["Home invite"]
    IA -->|already hides| Diag["Diagnostics 'Last weekly review'"]
    IA -->|"already guards"| Wake["WeeklyReviewWake.run → no-op + re-arm"]

    style knob fill:#fdf6e3,stroke:#b58900,color:#333
    style Row fill:#fee,stroke:#c00,color:#333
    style Dev fill:#fee,stroke:#c00,color:#333
    style Inv fill:#efe,stroke:#090,color:#333
    style Diag fill:#efe,stroke:#090,color:#333
    style Wake fill:#efe,stroke:#090,color:#333
```

Green boxes need no code change; red boxes are the two visible remainders
this exploration removes.

### ProBeta as a state machine, after `isOffered`

```mermaid
stateDiagram-v2
    [*] --> Hidden : Release, blank hash
    [*] --> Locked : Release, hash present
    [*] --> Unlocked : DEBUG (default)

    Hidden : Hidden (isOffered=false)
    Hidden : no code row, no dev rows,\nno pipeline, no invite
    Locked : Locked (isOffered=true)
    Locked : code row shows;\npipeline off
    Unlocked : Unlocked
    Unlocked : dev rows + pipeline\n(isActive=true)
    Entitled : Entitled, not unlocked
    Entitled : subscription rows show (3.1.1);\nno dev rows

    Locked --> Unlocked : correct code
    Unlocked --> Locked : "Lock Pro beta"
    Hidden --> Entitled : StoreKit entitlement\n(impossible for App Store users\nwhile no product is offered)
    Locked --> Entitled : offer code / restore
```

The `Hidden → Entitled` edge is kept deliberately: `isActive`'s
entitlement override costs nothing and means a hypothetically entitled
device can always reach Manage/Cancel/Restore, which is what guideline
3.1.1 demands. While no paywall is reachable and no product is submitted,
no App Store user can take that edge.

## External Research

- **Guideline 2.3.1 (hidden/dormant features).** Apple prohibits hidden,
  dormant, or *undocumented* features; new functionality must be
  described in Notes for Review and be accessible to the reviewer.
  0075's answer was disclosure (code in Notes for Review). The free
  launch's answer is stronger: the feature is not activatable at all in
  the shipped binary — the same class as compiled-but-unreachable code
  behind a server-side or config feature flag, which is ubiquitous
  industry practice (see the long-running MacRumors thread on
  [2.3.1 and feature flags](https://forums.macrumors.com/threads/section-2-3-1-of-the-app-store-review-guidelines-and-feature-flags.2032080/)).
  What 2.3.1 actually punishes is *behaving differently under review* or
  activating undisclosed functionality post-approval. Shipping unused
  StoreKit code with no reachable paywall and no submitted IAPs is
  routine and not a rejection pattern.
- **IAP submission is per-version and optional.** Auto-renewable products
  created in App Store Connect can sit unsubmitted; a binary that
  references their ids but never surfaces purchase UI passes review. The
  inverse (visible paywall, no submitted IAP) is the 2.1/3.1.1 rejection
  magnet — we are on the safe side of it.
- **Sources:** [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) ·
  [2.3.1 and feature flags discussion](https://forums.macrumors.com/threads/section-2-3-1-of-the-app-store-review-guidelines-and-feature-flags.2032080/)

## Key Findings

1. **The free app already exists behind the gate.** The launch delta is
   presentation, not pipeline: hide one Settings row, move one button,
   blank one xcconfig line, update copy.
2. **The blank hash is the designed off-switch, half-wired.** The unlock
   half honors it (`testABlankHashNeverOpens`); the UI half doesn't — a
   blank-hash build today shows a code-entry row that can never succeed.
   `isOffered` completes the design rather than adding a second knob.
3. **Export is already user-grade.** `ReflectionsExport.write` excludes
   demo surfaces, carries full text, and its button already honors the
   app lock. Promotion is a relocation plus honest doc comments, not a
   rewrite. Two content decisions ride along (see Open Questions): web
   reflections stay in the export (it is the user's data and the shipping
   UI can't otherwise reach them), and the file keeps schemaVersion 5.
4. **A runtime hide beats a compile-time hide here** because CI compiles
   only Debug: `#if !DEBUG` gates would join the "unverified by CI" pile
   the CLAUDE.md build-coverage caveat already warns about, while a
   blank-hash runtime path is exercised by existing tests and by
   `-proBetaLocked` runs.
5. **Copy debt is real.** `terms.md` and `privacy.md` on the site describe
   a live subscription and an AI provider receiving weekly reasons;
   `privacy.md` (per 0066) stopped offering an export. Both statements
   become false at free launch — the site must describe the free app, and
   the runbook's Notes-for-Review step inverts (nothing to disclose).

## Options And Tradeoffs

### A. Blank the hash + `isOffered` (config-only park) — recommended

Blank `PRO_BETA_CODE_HASH` in `Signing.xcconfig`; add
`ProBeta.isOffered` (`shippedHash != nil`); `ProBetaSection` renders
nothing when `!isOffered && !isActive`.

- **For:** smallest diff; symmetric with the existing blank-hash
  semantics; DEBUG loop untouched; Release behavior previewable today via
  `-proBetaLocked`; the beta returns by *restoring one line* (or a local
  override for a TestFlight archive); all paid-loop code keeps compiling
  everywhere, so no bit-rot; nothing for App Review to see or disclose.
- **Against:** internal TestFlight builds of the beta now require a
  `Signing.local.xcconfig` hash at archive time; a previously-unlocked
  device keeps its Developer rows until "Lock Pro beta" is tapped
  (affects only Chris's devices).

### B. A separate `PRO_BETA_OFFERED` boolean flag

Keep the hash committed; add a second Info.plist key gating visibility.

- **For:** hash stays committed, so flipping the flag alone re-offers the
  beta with the same code.
- **Against:** two knobs answering one question ("is the beta offered?")
  can disagree — flag off + hash present, flag on + hash blank — and each
  disagreement is a new state to reason about; a second pinned Info.plist
  key in `StoredValueTests` and `project.yml`; no advantage over A, since
  A re-offers by restoring one line that is sitting in git history.

### C. `#if !DEBUG` the ProBeta surfaces out of Release

- **Against, decisively:** defeats 0075's purpose (testing production
  builds — the reason the Developer section became Release-visible);
  creates gates no CI job compiles (the Release-coverage hole); a bigger
  diff through view code. Reject.

### D. Delete the paid loop and the review pipeline

- **Against, decisively:** contradicts the parked-feature policy (0066)
  and the intent to launch reviews later; 0085 *just* restored this v1
  code by reverting the v2 study era; deletion would also orphan the desk
  server, the receipts protocol, and dozens of green tests. Reject.

### Export destination options

1. **Privacy section of Settings** (beside the app-lock toggle and
   Diagnostics & Data) — recommended. The section header is literally
   "who can see them"; the row's Face ID gate belongs there; one-tap
   discoverable.
2. Inside Diagnostics & Data — buries a user right two levels deep among
   technical ledgers; export is not diagnostics.
3. A new top-level "Your data" section — a one-row section for now;
   revisit if deletion/import ever join it.

## Recommendation

Option A plus export destination 1, as one PR:

1. `ProBeta.isOffered` (nonisolated, `shippedHash != nil`), documented as
   the visibility half of the blank-hash contract.
2. `ProBetaSection`: render `SubscriptionSettingsSection` when `isActive`
   (unchanged, 3.1.1); render the code-entry section only when
   `isOffered`; otherwise render nothing. `ProBetaDeveloperSection` stays
   keyed on `isUnlocked` alone — with a blank hash Release can never
   unlock, and DEBUG keeps its tools.
3. Move the export button (with its app-lock gate, share sheet, and
   cleanup-on-dismiss) into a small `ExportReflectionsRow` view placed in
   `SettingsView`'s Privacy section; delete the row from the Developer
   section. Rewrite `ReflectionsExport`'s and the row's doc comments —
   it is a user feature now, not a DEBUG dump.
4. `Signing.xcconfig`: `PRO_BETA_CODE_HASH =` blank, with a comment
   explaining blank = free launch (0086), and that the code + hash live in
   git history / `Signing.local.xcconfig` for internal builds.
5. Copy and docs: site `privacy.md` (free app, export exists, no AI
   sentence in the present tense), site `terms.md` (subscription section
   reframed or removed until offered), `LAUNCH_READINESS_RUNBOOK.md`
   (step 15 inverts: nothing to disclose; TestFlight beta instructions
   move behind a local-hash note), CLAUDE.md's 0075 section (state the
   0086 hide) and the 0066 "users get no bulk export" line.
6. Tests: `isOffered` truth table in `ProBetaTests` (blank → false,
   present → true); leave every existing pin untouched.

What deliberately does **not** change: `WeeklyReviewWake` (already
guarded, still re-arms), `entitlement.refresh()` at launch, the home
row's `if let review` (a fresh install can never have one; readable stays
readable on beta devices), `BackgroundReviewTask.arm` on locked devices,
the `-proBetaLocked` test-host argument, Review Lab / Pilot Desk, and the
entire `Review/` directory.

## Example Code

```swift
// ProBeta.swift — the visibility half of the blank-hash contract (0086).
/// Whether this build offers the Pro beta at all. Blank hash = not offered:
/// no code-entry row renders, matching "no code opens this build". The
/// subscription section still renders for an entitled device (3.1.1) via
/// `isActive`, which this does not consult.
nonisolated static var isOffered: Bool { shippedHash != nil }
```

```swift
// ProBetaSection.swift
var body: some View {
    if beta.isActive {
        SubscriptionSettingsSection()          // 3.1.1: entitled always sees it
    } else if ProBeta.isOffered {
        codeEntrySection                       // today's SecureField + footer
    }
    // Not offered and not entitled: nothing. The free app has no trace.
}
```

```swift
// SettingsView.swift — Privacy section gains the export row.
Section {
    appLockToggle                              // existing
    ExportReflectionsRow()                     // moved from ProBetaDeveloperSection
    NavigationLink { DiagnosticsView() } label: {
        Label("Diagnostics & Data", systemImage: "waveform.path.ecg")
    }
} header: { Text("Privacy") }
```

The wake path, unchanged, for the record of why no pipeline work is
needed:

```mermaid
sequenceDiagram
    participant App as Foreground/BG wake
    participant Wake as WeeklyReviewWake.run
    participant Desk as Desk server
    App->>Wake: run(ctx, source)
    Wake->>Wake: guard gate.isActive — false on every free-launch device
    Wake->>App: re-arm only, return nil
    Note over Wake,Desk: no provision, no generate,<br/>no receipt, no failed week
```

## Risks And Open Questions

- **Are the auto-renewable products already created/submitted in App
  Store Connect?** If created, leave them unsubmitted with this version.
  If a previous review already approved them, do nothing — an approved
  IAP with no reachable paywall is still fine; just don't feature it in
  metadata.
- **terms.md scope** — reframe the subscription section as "not currently
  offered" versus removing it until the beta ships. Removing is cleaner
  for launch; Chris should choose (the terms govern what users can buy
  *today*).
- **Web reflections in the export** — recommendation is to keep them (the
  user's data; the shipping UI cannot otherwise reach a web reflection to
  read or delete it, which makes export their only exit). If that feels
  wrong, filtering to app reaches is one predicate — but then a web
  reflection is data the user can neither see nor extract, which is worse.
- **Previously-unlocked devices** keep Developer rows until "Lock Pro
  beta" — only Chris's devices; acceptable, but worth remembering when
  screenshotting the "simple" production Settings.
- **App-lock scope comment drift** — the lock's code comments say it
  covers "mirrors, journal, weekly review"; with reviews hidden the user
  copy ("Require Face ID to view your reflections") is still accurate, so
  only comments may want a touch-up.
- **`quotableAnswers` / digest code paths** are untouched and dormant;
  no risk, noted for completeness.

## Implementation Checklist

- [x] Add `ProBeta.isOffered` (`shippedHash != nil`) with doc comment
      tying it to the blank-hash contract.
- [x] `ProBetaSection`: render nothing when `!isActive && !isOffered`;
      keep `SubscriptionSettingsSection` for `isActive`.
- [x] Extract `ExportReflectionsRow` (button + app-lock gate + share
      sheet + `cleanup()` on dismiss) and place it in `SettingsView`'s
      Privacy section; remove the export row from
      `ProBetaDeveloperSection`.
- [x] Rewrite `ReflectionsExport` and row doc comments: user feature,
      not DEBUG dump; keep demo-surface exclusion and web reflections.
- [x] `Signing.xcconfig`: blank `PRO_BETA_CODE_HASH` with a 0086 comment;
      note the internal-build override path
      (`Signing.local.xcconfig`).
- [x] `ProBetaTests`: `isOffered` false on blank/nil, true on present.
- [x] Site `privacy.md`: describe the free app; export exists; remove
      present-tense AI-provider sentence (or scope it to "if you join the
      weekly-review beta" — pick one story).
- [x] Site `terms.md`: subscription section reframed or removed per
      Chris's call.
- [x] `LAUNCH_READINESS_RUNBOOK.md`: step 15 inverts (no disclosure
      needed while the hash is blank); add the archive-time local-hash
      recipe for internal beta builds; drop the TestFlight code note.
- [x] CLAUDE.md: update the 0075 section (0086 hides the door entirely in
      shipped builds) and the 0066 "users get no bulk export" line.
- [x] Verify App Store Connect: no IAP submitted with this version; no
      metadata mentions reviews or Pro. *(Repo side verified — no
      fastlane/ASC metadata lives in the repo, so nothing here can submit
      an IAP. The ASC console half is a manual step at submission time,
      now recorded in the runbook's Pass 3 banner: attach no IAPs to the
      free version, keep reviews/Pro out of the metadata.)*
- [x] *(Found during validation)* `DiagnosticsView`: two Release-visible
      passages still described the review in the present tense on a device
      that will never run it — the data-flow disclosure's "one exception"
      sentence and the "About the weekly review key" section. Both now key
      on `ProBeta.shared.isActive`, the same condition under which the
      sends they disclose can actually happen; an inactive device reads
      "Everything you log stays on this device. We never receive it."

## Validation Checklist

- [x] `xcodebuild test` (iOS scheme) green — existing ProBeta, pipeline
      robustness, and stored-value pins all untouched. *(546 tests, 0
      failures, run by the pre-commit hook on every app-code commit.)*
- [x] DEBUG run with `-proBetaLocked` **and** a blanked local hash:
      Settings shows Mirrors / Privacy (with export row) / Feedback /
      version — no Pro beta row, no Developer section; Diagnostics shows
      no "Last weekly review"; home shows no invite and no review row.
      *(iPhone 17 Pro / iOS 26.5 simulator, fresh install; all confirmed
      by screenshot. Diagnostics also now reads "We never receive it."
      with no weekly-review-key section — the two copy fixes found during
      this run.)*
- [x] Normal DEBUG run: Developer section present (unlocked start),
      Review Lab and Pilot Desk reachable — dev loop unchanged. *(Build
      stamp row showed this branch @ its head commit.)*
- [x] Export from the Privacy row: Face ID prompt when the app lock is
      on; JSON schemaVersion 5; demo rows absent; file removed from tmp
      after the share sheet closes. *(Verified with the lock off in the
      simulator: sheet, schemaVersion 5 JSON on disk. The Face ID branch
      is the same `AppLock.isActive` guard the developer row shipped
      with, moved verbatim — the simulator has no enrolled biometrics, so
      the prompt itself is a device check for Chris.)*
- [x] Mac build: same Settings shape, export row works via `ShareLink`.
      *(`ImpulseMirrorMac` scheme builds green — same shared
      `SettingsView`/`ExportReflectionsRow` code. Live sandboxed-run
      check remains the ad-hoc recipe if wanted.)*
- [x] Release archive smoke (manual, per the runbook): fresh install
      shows the simple Settings; entering nothing anywhere reaches any
      beta surface. *(Done as a Release-configuration simulator build —
      which no CI job ever compiles — fresh-installed: Info.plist carries
      a blank `ProBetaCodeHash`, Settings shows exactly Mirrors / Privacy
      (with export) / Feedback / version. The actual App Store archive
      happens at submission, per the runbook.)*
- [x] Site preview: privacy and terms pages describe the free app.
      *(Astro build green; built privacy/terms HTML grepped clean of
      subscription, weekly review, AI provider, and pricing copy. The
      landing page's "Your week, mirrored — Coming soon" showcase card
      remains by design; its body copy is flagged separately.)*

## References

- [ProBeta.swift](../../ImpulseMirror/Core/ProBeta.swift) — the gate, both reads, blank-hash semantics.
- [ProBetaSection.swift](../../ImpulseMirror/Settings/ProBetaSection.swift) — code-entry row + Developer section (export's current home).
- [SettingsView.swift](../../ImpulseMirror/Settings/SettingsView.swift) — where the Privacy section gains the export row.
- [WeeklyReviewWake.swift](../../ImpulseMirror/Review/WeeklyReviewWake.swift) — the one guarded wake sequence (unchanged).
- [ReflectionsExport.swift](../../ImpulseMirror/Core/ReflectionsExport.swift) — the export being promoted.
- [TargetsListView.swift](../../ImpulseMirror/Targets/TargetsListView.swift) — home invite, review row, wake sources.
- [DiagnosticsView.swift](../../ImpulseMirror/Help/DiagnosticsView.swift) — gated "Last weekly review".
- `Signing.xcconfig` — the hash knob and committed code.
- [0075 Pro beta access code gate](0075_[_]_PRO_BETA_ACCESS_CODE_GATE.md) — the gate this completes; [0066 launch scope simplification](0066_[x]_LAUNCH_SCOPE_SIMPLIFICATION.md) — the parked-feature policy this follows; [0069 plan management](0069_[_]_PLAN_MANAGEMENT_AND_THE_LEGAL_SURFACE_OF_A_PAID_APP.md) — the subscription settings that stay dormant.
- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) · [2.3.1 & feature flags](https://forums.macrumors.com/threads/section-2-3-1-of-the-app-store-review-guidelines-and-feature-flags.2032080/)
