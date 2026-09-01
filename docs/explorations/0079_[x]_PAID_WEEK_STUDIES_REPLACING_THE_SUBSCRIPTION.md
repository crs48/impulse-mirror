# Paid Week Studies Replacing The Subscription

> **REVERTED (2026-08-28).** Built in waves 1–4 (PRs #116–#121), then the
> whole v2 study program was reverted to `120a808f` by 0085. The code
> exists only in git history; this document is preserved as the planning
> record.

> **Implemented (2026-08-26).** Built by the v2 program's agent waves
> (PRs #116–#120), sequenced by 0083 — whose Program Status section
> lists the small set of items still open for humans.
>
> **Status (2026-08-25, after 0080–0082).** The purchase architecture here
> stands — purchase-time provisioning, the desk transaction ledger,
> provision-before-`finish()`, the refund posture, and the ESM burden
> rationale are all current. Three pieces are superseded:
>
> - **The free-mirror recommendation (finding 2) is dead**: Chris decided
>   the app is study-only — no logging outside an active study, one study
>   at a time (0082). The decline path is 0082's browse mode, not a free
>   mirror.
> - **One consumable becomes two**: `$14.99` first study, `$9.99` repeats,
>   with a tier-selection rule on client and desk (0082 finding 4).
> - **Funnel order is fixed by the design**: demo → baseline survey →
>   purchase → automation walk (0082); the `EntrySurvey` model is three
>   free-text fields, not enum ids (0081 finding 4).
>
> Sequencing and agent delegation: **0083**.

## Problem Statement

Chris wants to replace the monthly/yearly Pro subscription with **one-off
$9.99 purchases of week-long, single-app studies**: pick one app, commit to
one week, get one report. Around that pivot hang four more changes:

1. **Onboarding becomes a funnel**: mini demo of the app → purchase the
   study → set up the automation → start logging.
2. **Surveys bracket the week**: a short entry survey before the study
   starts, and a closing survey that *reads the week back* — a mini-report
   that calls out key details and asks for more, including the
   swipe-your-own-reasons sort (each reason grouping rated more / less /
   same for next week).
3. **The report is templated**: AI answers specific questions about the
   dataset per section; it never writes the whole report. Sections can be
   app-family-specific (social, video, LLM, gaming…).
4. **The intercept question softens**: friends find "Why are you opening
   Reddit?" annoying — asking for the *mental* when the honest answer is
   often somatic. Candidate replacements: "What brought you here?", or a
   two-question form — what's going through your body / your mind right now.

Items 2–3 are the product half of the study-pack system 0078 just specified
technically (families, taxonomy, detectors, deterministic renderer, closing
sort). This exploration covers what 0078 deliberately left open: the
**business model**, the **purchase-gated lifecycle**, the **onboarding
funnel**, and the **question-wording change** — and what each does to code
that exists today.

## Executive Summary

The pivot is well-timed and mostly buildable on existing seams, but three
findings shape everything:

1. **The entitlement proof chain breaks by construction.** Everything paid
   runs through `Transaction.currentEntitlements`
   ([Entitlement.swift:44](../../ImpulseMirror/Review/Entitlement.swift)) —
   and a finished **consumable never appears there**. A one-off study cannot
   be proven the way a subscription is. The fix is a *purchase-time*
   provisioning handshake: capture the transaction JWS at purchase, send it
   to the desk immediately, desk verifies + records the transaction id
   (idempotent, one study per purchase) and issues the study credit. This is
   arguably a **better** server story than the current
   generate-time-entitlement check — but it is a redesign of
   `Entitlement`/`ProvisionedKey`/desk `issueKey`, not a product-id swap.
2. **Now is the cheapest moment this pivot will ever be.** Payments ship
   locked behind the ProBeta gate (0075); there are **zero live
   subscribers**. Removing the subscription today deletes UI and desk
   config; removing it after launch means grandfathering, pro-rating, and
   App Review scrutiny. The 0069 legal surface (terms/privacy just rewritten
   for subscriptions in PR #114) must be rewritten again — before launch,
   not after.
3. **A hard purchase gate in onboarding contradicts the app's own stated
   ethics — resolve it by moving the gate, not dropping it.**
   [PaywallView.swift](../../ImpulseMirror/Review/PaywallView.swift)'s
   header is explicit: the free tier is the on-device app, the paid thing is
   the model call, and "an app whose subject is compulsive attention has no
   business interrupting anybody to sell them something." Recommendation:
   the **mirror stays free** (intercept, journal, reflection — all
   on-device, all already built); what $9.99 buys is the **study** — the
   structured week: entry survey, classification, deterministic report,
   closing sort. Onboarding demos the mirror for free and offers the study
   as the next step, required only to *start a study*, not to use the app.

On the intercept question: keep **one** free-text question per intercept
(ESM research is unambiguous that per-prompt burden drives attrition), make
its wording a pack/overlay field (0078 already has `prompt:` per overlay),
and change the default from "Why are you opening {app}?" to a
softer *what-brought-you* form. The two-question body/mind idea is real but
belongs as a **guided-drawer chip row** (0071's machinery, zero typing) or a
lab A/B — not as a second mandatory free-text field. Changing the question
means a new frozen prompt version (v12), never an edit to v11.

## Current State In The Repository

### The subscription, end to end

- [Entitlement.swift](../../ImpulseMirror/Review/Entitlement.swift) — the
  only StoreKit import in the app (a defended property). Two auto-renewable
  products (`com.impulsemirror.app.pro.monthly` / `.yearly`) in one group;
  `currentJWS()` walks `Transaction.currentEntitlements` for the proof the
  desk verifies. The header's own rationale ("ask Apple every time; a cached
  purchase result accounts for nothing") is precisely the model consumables
  cannot use.
- [PaywallView.swift](../../ImpulseMirror/Review/PaywallView.swift) — quiet
  by design, reachable from exactly two places, sells "the model call, paid
  per week, per install." Note: the subscription's own framing is *already
  per-week* — the pivot makes the billing unit match the value unit.
- [SubscriptionSettings.swift](../../ImpulseMirror/Review/SubscriptionSettings.swift)
  (0069) — Manage / Cancel / Restore / Switch Plan. Becomes "Your studies"
  (history, active study, buy another).
- [ProBeta.swift](../../ImpulseMirror/Core/ProBeta.swift) (0075) —
  entitlement overrides the lock (`isActive`), keyed today on the
  subscription entitlement. Under studies, "holds an active or completed
  study" must satisfy the same override, and the App Review disclosure in
  `docs/LAUNCH_READINESS_RUNBOOK.md` needs updating alongside.
- [server/src/env.ts:59](../../server/src/env.ts) — desk `PRODUCT_IDS`;
  `issueKey` refuses transactions for other products. Gains the study
  product id and, more importantly, a **transaction-id ledger** (one
  provision per transaction, replay-proof).
- [WeeklyReviewWake.swift](../../ImpulseMirror/Review/WeeklyReviewWake.swift)
  — the single provision → generate → receipt → arm sequence, calendar-week
  aligned. Studies start any day and end 7 days later: the wake sources stay,
  but the trigger condition becomes "an active study crossed its end date,"
  per-study rather than per-week.

### Onboarding

- [OnboardingGate.swift](../../ImpulseMirror/Onboarding/OnboardingGate.swift)
  (0072) — four prioritized signals; resumable mid-flow (the picker creates
  a `Target` mid-onboarding, and interruption-safety outranks
  has-Mirrors). Any purchase step inserted into this flow inherits that
  requirement: **killed mid-purchase must resume at the purchase, and a
  purchased-but-unconfigured study must resume at automation setup.**
- [DemoSeed.swift](../../ImpulseMirror/Core/DemoSeed.swift) — seeded demo
  data already exists; the "mini demo of what the app is like" has a
  starting point.
- The carousel, picker, and automation walk
  ([OnboardingCarousel.swift](../../ImpulseMirror/Onboarding/OnboardingCarousel.swift),
  [OnboardingPickerView.swift](../../ImpulseMirror/Onboarding/OnboardingPickerView.swift))
  are the pieces the funnel reorders, not replaces.

### The question, the surveys, the report

- The intercept asks one free-text question; its exact text is baked into
  the frozen prompts (v11 opens by quoting it) and into per-overlay
  `prompt:` in 0078's pack schema — the wiring for per-app/per-family
  wording already has a design.
- [GuidedReflection.swift](../../ImpulseMirror/Reflection/GuidedReflection.swift)
  (0071) — chip questions that flatten into a sentence, tagged
  `InputMethod.buttons`, excluded from verbatim quoting. This is the
  no-typing path for a somatic question.
- 0078 specifies the entry survey (3 taps: intent / body-state / cost), the
  closing sequence (cluster sort → max-2 anomaly questions → intention), the
  family grouping, and the "AI answers specific questions, never writes the
  report" architecture — this exploration adopts all of it and adds the
  lifecycle around it. The swipe-your-reasons idea **is** 0078's cluster
  sort with a swipe presentation: card per cluster, verbatim quotes,
  more / less / fine.

## External Research

- **Product type.** Apple's catalog offers consumables, non-consumables,
  non-renewing subscriptions, and auto-renewables
  ([overview](https://medium.com/@ishay_13213/consumable-vs-auto-renewable-subscription-in-apples-in-app-purchases-ec04250051dd),
  [StoreKit 2 guide](https://superwall.com/blog/make-a-swiftui-app-with-in-app-purchases-and-subscriptions-using-storekit-2)).
  Neither of the two candidates restores through StoreKit: consumables are
  not restorable by design, and non-renewing subscriptions are also outside
  the StoreKit restore path — App Review has historically required apps
  selling non-renewing subscriptions to provide their **own** cross-device
  restore (an account system), which this app deliberately does not have
  (0065: no sync, no accounts). A study is consumed on the device that runs
  it, which makes the **consumable** the honest type — with the caveat that
  the app, not Apple, is then the system of record for owned studies.
  WWDC24's StoreKit additions allow consumables to opt into appearing in
  transaction history
  ([What's new in StoreKit, WWDC24](https://developer.apple.com/videos/play/wwdc2024/10061/)),
  which softens the lost-record failure mode and should be enabled.
- **ESM burden.** The experience-sampling literature consistently ties
  per-prompt burden and confusing wording to declining compliance and
  attrition ([m-path ESM overview](https://m-path.io/learn/what-is-esm/),
  [10 essential ESM topics](https://journals.sagepub.com/doi/10.1177/25152459241267912),
  [compliance predictors](https://www.researchgate.net/publication/328754627_Response_Compliance_and_Predictors_Thereof_in_Studies_Using_the_Experience_Sampling_Method)).
  Repeated-daily instruments should take seconds, not minutes. A second
  mandatory free-text field per intercept is exactly the kind of burden
  that erodes a one-week study's back half — the week's data quality *is*
  the product, so friction budget belongs to the intercept above all.
  Nothing in the literature surfaced a direct somatic-vs-cognitive prompt
  comparison; that is genuinely untested ground, which argues for the lab
  A/B rather than a bet.
- **Prior art on the pricing shape.** Screen-time apps (Opal, one sec)
  monetize by subscription; the one-off, time-boxed "study" framing is
  closer to paid self-experiments (Quantified Self protocols, paid sleep
  reports) and to game "passes." The differentiated claim here — you are
  buying a *finding*, not renting a *service* — is honest precisely because
  the deliverable is a single report. It also removes the subscription-guilt
  dynamic (paying monthly for an app about compulsive use) that the
  PaywallView header already tiptoes around.

## Key Findings

### 1. Consumables invert the proof model — and that's an improvement

Today: proof is queried at *generate time* (`currentJWS()` →
`ProvisionedKey` → desk). A consumable's transaction is only reliably in
hand at *purchase time*. So the handshake moves: purchase → send JWS to desk
→ desk verifies signature, checks product id, **records transaction id**
(replay-proof, idempotent) → returns a study credit the device stores.
Generate-time then presents the credit, not a StoreKit query. Consequences:

- The desk's k-issuance gains natural per-study accounting (one purchase,
  one provision, one report) instead of "subscriber: issue weekly."
- `ProvisionedKey.inFlightGrant` and the test-host caveat (unit tests run
  `-proBetaLocked` so a stubbed provision never coalesces with a production
  call) both survive, but the tests pinning them need rework.
- **Refunds** become a real path: Apple can refund a consumable after the
  study started. The desk should consume App Store Server Notifications
  (revocation) — or accept the loss for v1 and note it. A $9.99 one-off has
  a bounded blast radius.
- The local study record is a new persisted thing. Per 0065 discipline it
  belongs in the store (SchemaV4 + migration stage), **not** a UserDefaults
  latch — "this user bought a study" is exactly the kind of state that must
  someday sync.

### 2. Free mirror, paid study — the gate placement that survives contact

Three ways to place the purchase gate, one of which self-destructs:

- **Hard gate (purchase to use the app at all).** Contradicts the shipped
  free tier, PaywallView's stated ethics, and turns App Review's demo into
  a purchase wall. Reject.
- **Gate at study start (recommended).** The mirror — intercept, journal,
  reflections — stays free and fully functional, as today. Onboarding runs
  the demo, offers the first study, and a user who declines still has a
  working mirror (and becomes a warm lead the home card can quietly
  re-invite, exactly as the current review-absence card does). Buying a
  study starts the structured week: entry survey → classified logging →
  closing sort → report.
- **First study free, pay from the second.** Strong funnel economics, but
  it gives away the exact thing that costs money (the desk call) and
  invites one-account-one-free-study abuse. Viable later as a promo
  (offer codes already work through the entitlement path), not as the
  launch architecture.

### 3. The study is a state machine, and interruption-safety is the spec

Every transition below must survive app death and resume (the
OnboardingGate lesson, signal 2). The week has a definite end but a fuzzy
report moment: generation still needs the desk, breaker, and receipt
machinery — so `reportPending` is a real state, not an instant.

```mermaid
stateDiagram-v2
    [*] --> Demoed : onboarding carousel + DemoSeed walkthrough
    Demoed --> Purchased : $9.99 consumable, desk-provisioned
    Purchased --> Configured : app picked, automation verified
    Configured --> EntrySurveyDone : 3 taps (intent / body / cost)
    EntrySurveyDone --> Active : day 0 starts
    Active --> Active : intercepts log reaches (7 days)
    Active --> ClosingDue : end date crossed
    ClosingDue --> Sorted : cluster sort (swipe more/less/fine)
    Sorted --> Answered : ≤2 anomaly questions + intention
    Answered --> ReportPending : desk call (classify + generate)
    ReportPending --> ReportReady : receipt recorded
    ReportReady --> Archived : on-device, forever
    Archived --> Purchased : buy the next study (delta unlocks week 2+)
```

### 4. The onboarding funnel reorders 0072, it does not replace it

```mermaid
flowchart TD
    A[Carousel: what a mirror is 0072, kept] --> B[Live demo intercept\non seeded data DemoSeed]
    B --> C{Buy a week study?\n$9.99, one app, one report}
    C -- yes --> D[Pick the app\nOnboardingPickerView]
    C -- not now --> E[Free mirror setup\ntoday's flow, unchanged]
    D --> F[Automation walk\nverified by AutomationVerification]
    F --> G[Entry survey, 3 taps]
    G --> H[Study day 0]
    E -.home card invites a study later.-> C
```

The resumability matrix is the hard part: killed at C resumes at C; paid
but killed at F resumes at F (the credit is already provisioned — losing it
is losing $9.99); the picker's mid-flow `Target` creation keeps its
0072-documented priority.

### 5. The question change is a wording change, a prompt version, and an A/B — in that order

The complaint ("why feels like an interrogation") targets the *default
wording*, not the one-question architecture. 0078's overlays already carry
`prompt:` per app; families can carry a default. Candidate ladder:

| per-intercept form | burden | data character | verdict |
|---|---|---|---|
| "Why are you opening {app}?" (today) | 1 free text | causal self-report | current default; keeps v11 compatibility |
| "What brought you to {app} right now?" | 1 free text | narrative/somatic-leaning | **recommended new default** — same field, same schema, zero model changes |
| Body chip row + free text (0071 drawer) | 1 tap + optional text | somatic tag + words | recommended as the *guided* path; chips flatten to a clause as today |
| Two mandatory questions (body + mind) | 2 free texts | richest | rejected for per-intercept use — ESM burden findings; park as a lab A/B |

The body question the friends actually want already exists in 0078's entry
survey ("How does your body feel in the second before you open it?") —
asked once per study, where it costs nothing. Changing the intercept
default means `review-prompt-v12.txt` (v11 quotes the old question; frozen
prompts are never edited) and a new `InputMethod`-preserving pass through
`RealWeekDigest` — which 0071 already proved is not a schema change.

## Options And Tradeoffs

### StoreKit product type for the study

| | Consumable (recommended) | Non-renewing subscription | Non-consumable per study |
|---|---|---|---|
| Repeat purchase of same product | yes | yes | no — one product id per study, absurd |
| StoreKit restore | no (opt into txn history, WWDC24) | no — App Review expects your own cross-device restore, i.e. accounts | yes |
| Fit with no-accounts, no-sync (0065) | clean — the study runs on this device | poor — restore expectation unmeetable | n/a |
| Desk proof | purchase-time JWS handshake | same problem | currentEntitlements works, but see left |
| Failure mode | lost local record = lost study → mitigate with txn history + desk ledger re-issue | review rejection risk | product catalog explosion |

### What happens to the subscription products

| | Delete now (recommended) | Keep both (sub OR studies) | Convert sub to "study bundle" |
|---|---|---|---|
| Live subscribers affected | zero — ProBeta ships locked, nothing sold yet | n/a | n/a |
| Complexity | one product, one paywall, one desk path | two entitlement models forever, two 3.1.1 surfaces | pricing gymnastics, worst of both |
| Revenue optionality | bundles/offer codes can return later | hedged but muddy | — |
| 0069 legal surface | terms/privacy rewritten once, pre-launch | rewritten to cover both | rewritten twice |

### Where the purchase gate sits

Covered in finding 2 — gate at study start wins; the demo-then-hard-wall
funnel Chris described is preserved as the *happy path* of onboarding, with
the free mirror as the decline path rather than a dead end.

## Recommendation

Do the pivot, now, in this order — and treat 0078 as the substrate (its
packs, surveys, sort, and renderer are the content of the study; this
exploration supplies its wrapper):

1. **Product + proof.** One consumable (`com.impulsemirror.app.study.week`,
   $9.99, consumable transaction history enabled). Purchase-time
   provisioning handshake; desk transaction-id ledger; `Study` model in
   SchemaV4 (target, pack id, purchase txn id, start/end dates, state —
   every field optional/defaulted, no uniques, reflection-adjacent text
   cloud-encrypted).
2. **Delete the subscription** while it has zero subscribers: products,
   `SubscriptionSettings` (becomes Studies), paywall copy, desk
   `PRODUCT_IDS`, launch-runbook 3.1.1 notes, and the 0069 terms/privacy
   language (site + in-app).
3. **Lifecycle + wake.** The study state machine above; wake sources fire
   the closing flow and report generation off the study's own end date
   instead of the calendar week. One sequence, still only in
   `WeeklyReviewWake.run`.
4. **Onboarding funnel** per the flowchart — demo on `DemoSeed`, offer,
   decline path intact, resumability matrix tested.
5. **Surveys and sort** — implement 0078's entry survey, closing sort
   (swipe presentation), anomaly questions, and templated renderer as
   specced there; the closing survey's "mini report that reads your week
   back" is exactly 0078's detector-ranked anomaly questions quoting the
   user verbatim.
6. **Question wording** — new default "What brought you to {app} right
   now?" via pack/overlay `prompt:`, somatic chip row in the guided drawer,
   `review-prompt-v12.txt`, and a lab A/B for the two-question variant
   before it ever ships.

```mermaid
sequenceDiagram
    participant U as User
    participant App as App (StoreKit)
    participant D as Desk
    U->>App: buy week study ($9.99 consumable)
    App->>D: POST /provision {jwsRepresentation}
    D->>D: verify signature, product id,<br/>txn id unseen → record in ledger
    D-->>App: study credit (key material)
    App->>App: persist Study row (SchemaV4),<br/>finish() the transaction
    Note over U,App: entry survey → 7 days of intercepts → closing sort
    App->>D: generate {credit, digest, classify request}
    D-->>App: cluster ids + section answers (0078)
    App->>App: render report, write receipt, archive
```

## Example Code

The shape of the proof-model change, at the seam that matters:

```swift
/// Purchase-time provisioning: the one moment a consumable's JWS is
/// reliably in hand. Contrast Entitlement.currentJWS(), which walks
/// currentEntitlements and can never see a finished consumable.
static func purchaseStudy() async throws -> Study {
    let product = try await Product.products(for: [studyProductId]).first!
    let result = try await product.purchase()
    guard case .success(let verification) = result,
          case .verified(let txn) = verification else { throw StudyError.unverified }
    // Provision BEFORE finish(): an unfinished transaction re-delivers on
    // next launch, so a crash between purchase and provision self-heals.
    let credit = try await Desk.provision(jws: verification.jwsRepresentation)
    let study = Study(purchaseTxnId: String(txn.id), credit: credit)
    try persist(study)
    await txn.finish()
    return study
}
```

## Risks And Open Questions

- **Refund-after-report.** A user can complete the study, get the report,
  and get refunded. Bounded at $9.99/report; v1 can eat it. If it matters,
  the desk consumes App Store Server Notifications and marks the study
  revoked (report already delivered stays — clawing back an on-device file
  is neither possible nor decent).
- **Price vs. anchor.** $9.99/week reads high against subscription anchors
  ($9.99/*month* elsewhere). The framing must sell the artifact (one
  report, one finding) not the duration. Untested; softness here is a
  pricing-page problem, not an architecture one.
- **Study-per-app, user with three problem apps.** Three studies = $30 and
  three weeks, serialized. Is a multi-app bundle a later product, and does
  the mirror keep logging (free, unclassified) for non-study apps during a
  study? Recommend yes — free logging continues everywhere; the study only
  adds the paid layer for its one app. Needs Chris's confirmation.
- **App Review, guideline 2.3.1 / 3.1.1.** The ProBeta disclosure note
  already exists; the studies model adds "consumable that gates a service"
  — normal, but the runbook's Notes for Review must describe the study
  lifecycle so the reviewer can exercise it (a review build likely needs a
  sandbox study or the ProBeta code opening a demo study).
- **Does the free mirror keep the *old* question or the new one?** The new
  default wording applies everywhere (it is just better copy); the
  pack-specific prompts apply only inside a study. If v11 keeps generating
  free... it doesn't — the review is paid, so v12 is the only prompt the
  studies path uses. The free tier generates no review at all, as today.
- **Somatic data sensitivity.** Body-state answers edge toward health-ish
  data. Everything stays on-device except the desk call the user bought;
  the entry survey's chips are enum ids, not prose. Check the privacy page
  copy covers survey answers explicitly (0069 surface).
- **The lab has no A/B harness for intercept wording** — the two-question
  experiment needs either a lab fixture study or a `#if DEBUG` toggle;
  don't invent a remote-config system for one experiment.

## Implementation Checklist

- [ ] Decide the open products questions with Chris: free-mirror-continues
      (recommended yes), refund handling depth, price framing copy
- [ ] App Store Connect: create `com.impulsemirror.app.study.week`
      consumable, enable consumable transaction history; delete/never-ship
      the monthly/yearly subscription products
- [ ] `Entitlement.swift` → `StudyPurchase.swift`: purchase-time
      provisioning (provision before `finish()`), remove
      `currentEntitlements`-based proof; keep it the app's only StoreKit
      import
- [ ] Desk: `/provision` accepts consumable JWS, verifies product id, adds
      a transaction-id ledger table (idempotent re-issue on repeat call with
      same txn id — the lost-local-record recovery path); update
      `PRODUCT_IDS` in [server/src/env.ts](../../server/src/env.ts)
- [ ] `Study` model: SchemaV4 + migration stage + `MigrationTests` (0065
      rules: no uniques, optional/defaulted, survey prose cloud-encrypted)
- [ ] Study state machine (finding 3) with resume-from-death tests for
      every transition; wake trigger keyed to study end date inside
      `WeeklyReviewWake.run` (no second sequence)
- [ ] `SubscriptionSettings` → `StudiesSettings`: active study, history,
      buy-another; ProBeta override keys on owned-study instead of
      subscription entitlement; update `docs/LAUNCH_READINESS_RUNBOOK.md`
- [ ] Paywall → StudyOffer screen: one product, artifact-first copy; still
      quiet (reachable from onboarding offer + home card + Studies settings,
      never self-presenting)
- [ ] Onboarding funnel: demo intercept on `DemoSeed`, offer step, decline
      path to free mirror, resumability matrix (paid-but-unconfigured
      resumes at automation walk) — extends `OnboardingGate`'s signals
- [ ] Entry survey + closing sort + anomaly questions: per 0078's
      checklist (packs, renderer, classifier); swipe presentation for the
      cluster sort
- [ ] Intercept wording: default prompt → "What brought you to {app} right
      now?"; overlay `prompt:` plumbed; somatic chip row added to the
      guided drawer (0071 copy rules apply — no ` | `, no em dash, short)
- [ ] `review-prompt-v12.txt` referencing the new question; v11 frozen
      untouched
- [ ] 0069 legal surface: terms + privacy (site and in-app) rewritten for
      one-off purchases — no auto-renewal language, refund policy, survey
      data description
- [ ] Lab A/B fixture for the two-question (body/mind) variant; ship
      nothing until it wins

## Validation Checklist

- [ ] Sandbox purchase → kill app before `finish()` → relaunch re-delivers
      the transaction and provisioning completes (self-healing proven)
- [ ] Same JWS posted twice → desk returns the same credit (idempotency),
      never two studies
- [ ] Delete + reinstall mid-study → transaction history + desk ledger
      recover the study record
- [ ] Study end date crossing fires the closing flow exactly once
      (per-study latch lives in the `Study` row, not a new UserDefaults
      latch — 0065)
- [ ] Onboarding: decline path lands in a fully working free mirror; every
      funnel step resumes after force-quit
- [ ] `MigrationTests` proves V1→V4 and V3→V4 against real stores
- [ ] ProBeta-locked build shows the studies surface only with the access
      code; entitled-by-study device reaches it without the code
- [ ] No `currentEntitlements` reads remain anywhere
      (`grep -rn currentEntitlements ImpulseMirror` is empty)
- [ ] Terms/privacy pages contain no subscription vocabulary; App Review
      notes describe the study lifecycle with a working sandbox path
- [ ] Existing free-tier suites (intercept, journal, digest, lint) green
      and unchanged

## References

- [0078 — Study Packs: A Deterministic Weekly Report](0078_%5B_%5D_STUDY_PACKS_A_DETERMINISTIC_WEEKLY_REPORT.md) — the technical substrate this wraps
- Explorations: 0043/0061 (paid gate), 0065 (no accounts/sync; latch rules), 0066 (launch scope), 0069 (plan management + legal surface), 0071 (guided chips, InputMethod), 0072 (onboarding gate + resumability), 0075 (ProBeta)
- [ImpulseMirror/Review/Entitlement.swift](../../ImpulseMirror/Review/Entitlement.swift) · [PaywallView.swift](../../ImpulseMirror/Review/PaywallView.swift) · [SubscriptionSettings.swift](../../ImpulseMirror/Review/SubscriptionSettings.swift) · [WeeklyReviewWake.swift](../../ImpulseMirror/Review/WeeklyReviewWake.swift)
- [ImpulseMirror/Onboarding/OnboardingGate.swift](../../ImpulseMirror/Onboarding/OnboardingGate.swift) · [ImpulseMirror/Core/DemoSeed.swift](../../ImpulseMirror/Core/DemoSeed.swift) · [server/src/env.ts](../../server/src/env.ts)
- [Consumable vs auto-renewable IAP](https://medium.com/@ishay_13213/consumable-vs-auto-renewable-subscription-in-apples-in-app-purchases-ec04250051dd) · [StoreKit 2 IAP guide (Superwall)](https://superwall.com/blog/make-a-swiftui-app-with-in-app-purchases-and-subscriptions-using-storekit-2) · [What's new in StoreKit — WWDC24](https://developer.apple.com/videos/play/wwdc2024/10061/)
- [What is ESM? (m-path)](https://m-path.io/learn/what-is-esm/) · [10 essential ESM topics](https://journals.sagepub.com/doi/10.1177/25152459241267912) · [ESM response compliance predictors](https://www.researchgate.net/publication/328754627_Response_Compliance_and_Predictors_Thereof_in_Studies_Using_the_Experience_Sampling_Method)
