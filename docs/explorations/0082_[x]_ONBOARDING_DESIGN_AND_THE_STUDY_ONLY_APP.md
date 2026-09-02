# Onboarding Design And The Study-Only App

> **REVERTED (2026-08-28).** Built in waves 1–4 (PRs #116–#121), then the
> whole v2 study program was reverted to `120a808f` by 0085. The code
> exists only in git history; this document is preserved as the planning
> record.

> **Implemented (2026-08-26).** Built by the v2 program's agent waves
> (PRs #116–#120), sequenced by 0083 — whose Program Status section
> lists the small set of items still open for humans.

## Problem Statement

The onboarding design is done —
[Impulse Mirror Onboarding.dc.html](../design/onboarding-study/Impulse%20Mirror%20Onboarding.dc.html),
imported into [docs/design/onboarding-study/](../design/onboarding-study/):
one board, eight screens, a five-step funnel from "pick one app" to
purchase. And alongside it, Chris has made the sharpest product decision of
the v2 pivot so far:

> **Outside a weekly study there is no app logging.** The app does not sit
> in the background mirroring arbitrary apps. You are either in the middle
> of a study or you are not logging. One study at a time; one app at a time.

That decision finishes what 0079 started and reverses its one hedge. 0079
recommended "gate at study start, free mirror stays" — an always-on free
logging tier with studies layered on top. Chris's call deletes the
always-on tier entirely: **the study is the product, and the mirror only
exists inside one.**

This exploration does three jobs:

1. Reads the onboarding design screen by screen and reconciles it with
   0078–0081 (it changes the funnel order, the price, and the survey
   placement).
2. Traces the study-only decision through the entire codebase — the
   interception seams, the home screen, pause, the journal, Settings,
   Shortcuts automations — because "no logging outside a study" touches
   every file that today assumes a persistent set of tracked apps.
3. Updates the 0080 execution plan where these two inputs change it.

## Executive Summary

**The design, in one line**: pick one app → try the mirror *in the app*
(a fully-live demo, no automation needed) → answer three tailored baseline
questions → pay once ($14.99 first study, $9.99 repeats, nothing renews) →
set up the automation → day 0. Demo before money, money before automation.

**The study-only decision, in one line**: the app has exactly two modes —
*in a study* (one app, seven days, everything recording) and *not* (no
logging anywhere, home shows the archive and the door to the next study).

The five load-bearing findings:

1. **The repo already contains the study-only mechanism.** 0076's rule —
   every interception seam checks `Target.isTracked` *before* the gate and
   shows/records nothing for a removed app — is exactly the shape of "no
   logging outside a study." The check generalizes from "is this target
   tracked" to "does this target have an active study." One predicate,
   already enforced at every seam, already tested by `RemovalTests`.
2. **The dead-automation problem is the hard part, and it has no clean
   fix.** iOS personal automations cannot be created, modified, or removed
   by the app. When a study ends, the user's "when Instagram opens" 
   automation keeps firing forever. The intercept must become a **silent
   pass-through outside a study** (recording nothing — 0076's behavior, not
   0054's paused-reach behavior), with one quiet "your study ended" surface
   in-app, never an interstitial toll booth. The flip side is a gift: a
   *repeat* study of the same app needs no step 5 at all — the automation
   is already installed and verified.
3. **The funnel reorders 0080's Phase 4 assumptions**: baseline survey
   *before* purchase (steps 3 → 4), not after. The design is right — the
   user invests words before money, and the paywall lands with their own
   baseline fresh in mind. Consequence: baseline answers exist on-device
   for people who never buy; they are kept (they're the user's, they're
   local, and they make "Not yet — keep exploring" resumable), and the
   funnel's resume matrix gains a state.
4. **Pricing inverted**: first study `$14.99`, repeats `$9.99` ("Liked it?
   Future studies are $9.99. Nothing auto-renews."). Two consumable
   products, not one. The premium-first shape is unusual and deliberate —
   the first study carries onboarding, the demo, and the novelty premium;
   the discount points *forward*, making the second purchase the designed
   habit. StoreKit has no intro-pricing for consumables, so two product ids
   is the mechanism, and the app must never show the $14.99 product to
   someone with a completed study.
5. **The demo mirror is in-app and fully live** (mic, chips, typing — the
   real `ReflectionContainer`, a DEMO sticker, a fake "Save & Open"), which
   is what makes demo-before-automation possible at all. Demo reflections
   must be quarantined from real data — a demo `Reach` that leaked into a
   report or the corpus would be the app lying to itself.

Everything else — the 42-app curated picker over the 147-entry
`SchemeRegistry`, the "Request an app" door, the sample-report peek reusing
0081's share card, the per-app baseline variants proving the pack authoring
pipeline's worth — lands as amendments to 0078–0081, tabulated below.

## The Design, Screen By Screen

What each screen commits us to, and what it quietly decides:

| screen | content | commitments and consequences |
|---|---|---|
| **1a · Step 1 — Pick one app** | Top six (Instagram, Reddit, X, YouTube, TikTok, Hinge) + "See all 42 supported apps". Copy: "One app, one week. You can mirror more later." CTA names the choice: "Mirror Instagram". | The picker is the front door — before any concept teaching. "More later" = serial studies, consistent with one-at-a-time. The top-six ordering is a curation decision (`AppSearch` deliberately browses alphabetically today (0064 note in [AppSearch.swift](../../ImpulseMirror/Targets/AppSearch.swift)); the funnel's top-six is a different, popularity-ordered surface and should not silently replace the search's neutrality rule). |
| **1b · Step 1 — full catalog sheet** | Search + category chips (SOCIAL / VIDEO & STREAMING / DATING / AI & WORK), "Every app we support", "Don't see yours? … Request an app". | Confirms support *before* anything else — the right failure order (a user whose app is missing leaves at step 1, not after paying). Catalog shows apps outside 0078's launch table: Snapchat, Threads, BeReal, Twitch, Netflix, Prime Video, Slack, LinkedIn — each needs a family assignment (below). "Request an app" gets the support-email treatment (the report-a-problem precedent from PR #113). |
| **1c · Step 2 — the demo mirror** | Fully live reflection screen; DEMO sticker ("imagine you just tapped Instagram"); the real question, chips ("I'm waiting for · I'm looking for · I'm avoiding"), mic; CTA "Save & Open Instagram"; "Skip demo". | The demo is the product teaching itself — no carousel of abstractions (0072's carousel dies or shrinks). Uses the intercept surface itself; needs a demo mode in `ReflectionContainer`, not a lookalike. The question shown is "Why are you opening Instagram?" — the *old* wording; 0079/0081 recommended "What brought you to {app} right now?". The screen must render whatever the pack's `prompt:` says, demo included; the design text is a placeholder, not a decision — flag for Chris regardless. |
| **1d · Step 2 — Saved** | "Saved. That's the whole ritual." + the journal-entry card of what they just said + "In real life this takes about five seconds. Speak it or type it, then the app opens like normal." | The five-second promise is now product copy — the intercept must actually be this fast (it is; 0071 kept the drawer light). The saved card is the first journal entry the user ever sees; demo entries display here but never persist beyond the funnel. |
| **1e · Step 2 — the count** | "You'd have reached for Instagram 4 times today." Four time cards (8:14 AM waking up · 12:36 PM lunch · 2:47 PM just now · ? tonight). "No blocking, no limits — just a count you actually see." Ghost button "Open Instagram *(this is where it would)*" + "Continue setup instead". | The aggregate pitch in one screen — counts, not judgment. The hypothetical day is fixture content (extend `DemoSeed`'s narrative from 0081 so demo, fixtures, and this screen share one story). The ghost button is a *drawn disabled affordance* teaching where the flow would go — a nice honesty pattern. |
| **1f · Step 3 — baseline (Instagram)** | "STEP 3 OF 5 · BASELINE". Three free-text speak-or-type questions: "When you close Instagram, how do you usually feel?" / "What do you go there hoping to find — people, escape, inspiration, something else?" / "If this week changed one thing about you and Instagram, what would you want it to be?" | Free-text ×3 confirms 0081's amendment (design supersedes 0078's enum taps). The *wording differs* from the weekly-report board's baseline (1a there) — proof the baseline bank is per-family pack content, not fixed copy. "Your report will read the week against this" — the `answers_echo`/`DAY 0 → DAY 7` contract, stated to the user. |
| **1g · Step 3 — baseline (Claude variant)** | Same skeleton: "What do you actually reach for Claude for — work, thinking, company, curiosity?" / "Do you like how much you use it? Is there anything you've stopped doing in your own head?" / "What do you hope a week of mirroring shows you?" | The per-family tailoring is visible product surface now, not just report plumbing — the pack authoring pipeline (0080 Phase 1) owns these strings, and the llm family's "stopped doing in your own head" is the standard its agent-drafted siblings must meet. |
| **1h · Step 4 — purchase** | "Start your Week 1 study" · benefit list ("Every reach counted…", "clustered into threads by AI", "Closing questions only your week could raise", "A shareable report") · sample-report thumbnail (SAMPLE sticker, Midnight Correspondent card) · price card `{{ price }}` = $14.99 "one time" · "Liked it? Future studies are `{{ repeatPrice }}` = $9.99. Nothing auto-renews." · CTA "Start Week 1 · $14.99" · decline: "Not yet — keep exploring". | Purchase *after* the user has already spoken three baseline answers — investment before ask. "Nothing auto-renews" is the anti-subscription positioning made explicit. The sample report peek re-uses the share card — including "The Midnight Correspondent", so 0081's archetype decision now gates *two* surfaces. Step 5 (automation setup) is implied by the counter but not drawn: it is 0072's walk, post-purchase. |

## Current State In The Repository

What the study-only decision actually touches, file by file:

- **The seams and the gate.**
  [InterceptionGate.swift](../../ImpulseMirror/Core/InterceptionGate.swift)
  is the one pure decision (re-trigger window → pause → present), and its
  header documents the rule that matters here: *a fire for a removed app
  never reaches the gate* — each seam checks `Target.isTracked` first and
  shows/records nothing (0076). [SilentOpen.swift](../../ImpulseMirror/Core/SilentOpen.swift)
  records the silent branches (cooldown: nothing; paused: an
  `intercepted == false` reach). Study-only logging is the 0076 check with
  a new predicate — **not** a new `SilentOpen` case, because outside a
  study nothing may be recorded at all.
- **The home.** [MirrorView.swift](../../ImpulseMirror/Mirror/MirrorView.swift),
  [MirrorStats.swift](../../ImpulseMirror/Mirror/MirrorStats.swift),
  [DaySnapshot.swift](../../ImpulseMirror/Mirror/DaySnapshot.swift) + the
  day-swiping of 0073 render per-target mirrors over an open-ended past.
  The v2 home is a **study dashboard**: active study card (day N of 7,
  today's count, days remaining), or — with no active study — the report
  archive and the "start a study" door.
- **Targets.** [TargetStore.swift](../../ImpulseMirror/Core/TargetStore.swift),
  [TrackedAppsView.swift](../../ImpulseMirror/Targets/TrackedAppsView.swift),
  [AppSearch.swift](../../ImpulseMirror/Targets/AppSearch.swift),
  [SchemeRegistry.swift](../../ImpulseMirror/Core/SchemeRegistry.swift)
  (147 known entries; the design curates 42 for the picker). Targets
  survive as the app-identity layer (UUIDs are forever — Shortcuts pins
  them), but "tracked apps" as a user-managed list dies; the picker creates
  or reuses a Target per study.
- **Onboarding.** [OnboardingGate.swift](../../ImpulseMirror/Onboarding/OnboardingGate.swift)'s
  four signals are built around "has Mirrors" — the study-only world keys
  on "has an active or past study" instead, and the resume-mid-flow
  priority (signal 2) inherits three new resumable states (baseline
  answered, purchased-unconfigured, automation-unverified).
  [OnboardingCarousel.swift](../../ImpulseMirror/Onboarding/OnboardingCarousel.swift)'s
  concept-teaching role is largely replaced by the live demo (1c–1e).
- **Pause.** [InterceptionPause.swift](../../ImpulseMirror/Core/InterceptionPause.swift)
  (global, 0035) and per-app pause (0067). Inside a paid seven-day study,
  pause still matters (meetings, emergencies) and the data model already
  tells the truth about it (`intercepted == false` reaches → the 0067
  "slid by" caption; the report counts them as unrecorded opens). Days do
  not extend; the report says what happened. Outside a study there is
  nothing to pause — the per-app pause UI collapses into the study card.
- **Journal & export.** `JournalsListView` is already Target-scoped (0066);
  it becomes study-scoped trivially. The DEBUG-only export gains a
  per-study framing.
- **Paid loop.** [Entitlement.swift](../../ImpulseMirror/Review/Entitlement.swift) /
  `PaidLoopTests` / desk `PRODUCT_IDS` — per 0079's purchase-time
  provisioning, now with **two** consumables.
- **What already agrees.** `WeeklyReviewWake`'s single sequence, `ProBeta`,
  the parked web/corpus features (0066 — still parked; note the Safari
  seam's un-parking checklist inherits a study-scoped world), and the
  0080 fresh-lineage schema reset, which this decision makes *more*
  attractive — the old store's multi-target reach history has no v2 home.

## Key Findings

### 1. Study-only logging is one predicate, enforced where 0076 already enforces one

```swift
/// The v2 seam check, replacing `Target.isTracked` (0076) at every seam:
/// the App Intent, the deep-link router, the Mac activation observer, and
/// the (parked) web seam. Nothing shown, nothing recorded, no gate call,
/// when no study is live for this target.
func studyScope(for targetId: UUID, at date: Date) -> StudyScope {
    guard let study = StudyStore.shared.activeStudy else { return .noStudy }
    guard study.targetId == targetId else { return .otherApp }
    guard study.window.contains(date) else { return .ended }
    return .active(study)
}
```

Three of the four outcomes are silent pass-throughs that record nothing;
only `.active` proceeds to `InterceptionGate.decide`. This is deliberately
**not** a `SilentOpen` case: 0054's paused-reach ("still a reach, screen
stays quiet") is about an app *being studied*; a fire outside any study is
0076's removed-app shape ("must not be counted at all"). The distinction
already has a name in the codebase and tests
(`RemovalTests`) — v2 widens its jurisdiction.

Single-active-study enforcement lives in `StudyStore` app code — **never**
as a uniqueness constraint (0065: no `@Attribute(.unique)`, and
`MigrationTests` asserts it). `activeStudy` returns the newest
`state ∈ {entrySurveyDone…closingDue}` row and the purchase flow refuses to
start a study while one is active — which the UI makes unreachable anyway
(the only "start" door lives on the no-study home).

### 2. The dead automation: silent pass-through, one quiet card, and free repeat setup

The app cannot touch personal automations. After day 7, "when Instagram
opens → open Impulse Mirror" fires forever until the *user* deletes it.
Options:

| | A: silent pass-through (recommended) | B: end-of-study interstitial ("study over — start another?") | C: closing survey instructs deleting the automation |
|---|---|---|---|
| Post-study open of the studied app | opens normally, imperceptible delay, nothing recorded | every open of Instagram becomes an ad for the app — a toll booth wearing a mirror's face | user does homework; automation gone; repeat study must rebuild it |
| Fit with the app's ethics (the PaywallView stance: never interrupt to sell) | exact | violates it on every open | neutral |
| Repeat-study friction | none — automation already installed and verified, step 5 skipped | none | full step 5 again |
| Cost | the app launches and immediately hands off — same path as 0076's removed-app fire; battery/time negligible | — | — |
| Verdict | **yes** | never | offer as an *optional* line in the study-complete screen for users who say they're done, not the default |

The one communication surface: the **in-app** study-complete card (home +
the closing flow's opener) says the mirror is down and opens are passing
through untouched. Nothing is said at intercept time — the pass-through is
the message.

The gift half: a repeat study of the *same* app skips step 5 entirely if
`AutomationVerification` has seen a fire for that target since install —
purchase → baseline → day 0 in under a minute. That is the $9.99 repeat
experience the pricing depends on, and it falls out of infrastructure that
already exists.

### 3. The app has two modes now, and the state machine is the app

0079's study lifecycle survives intact *inside* the right half; the left
half is new — what the app *is* when no study exists:

```mermaid
stateDiagram-v2
    state "No-study mode" as NS {
        [*] --> Fresh : first launch
        Fresh --> Funnel : onboarding (steps 1–4)
        Funnel --> Between : "Not yet — keep exploring"
        Between --> Funnel : start-a-study door
        Between --> Between : browse archive, sample report,\nreplay demo — NO LOGGING
    }
    state "Study mode" as SM {
        Purchased --> Configured : automation verified (step 5;\nskipped if already verified)
        Configured --> Active : baseline already answered (step 3)\n→ day 0 begins
        Active --> ClosingDue : day 7
        ClosingDue --> ReportReady : sort → questions → build (0081)
    }
    Funnel --> Purchased : Start Week 1 · $14.99
    ReportReady --> Between : report archived;\nautomation goes silent
    Between --> Purchased : repeat study · $9.99
```

Every transition must survive force-quit (the OnboardingGate discipline).
The new resume states the funnel adds: *baseline-answered-unpurchased*
(resume at the paywall, answers intact), *purchased-unconfigured* (resume
at step 5 — a $14.99 credit must never strand), and
*configured-not-started* (edge: automation verified but the user quit
before day 0 confirmation; day 0 should simply begin at verification).

### 4. Two consumables, one honesty rule

`com.impulsemirror.app.study.first` ($14.99) and
`com.impulsemirror.app.study.repeat` ($9.99). Mechanics per 0079
(purchase-time provisioning, transaction ledger, provision before
`finish()`), with the additions:

- **Selection rule**: show `.first` iff no study row exists (any state past
  `Purchased`); show `.repeat` otherwise. The desk enforces the same rule
  at provision time (ledger knows), so a client bug cannot double-charge
  the premium — it refuses and re-issues at the right tier.
- The "Liked it? Future studies are $9.99" line makes the *repeat* price a
  representation at *first* purchase — the price card copy renders from
  live `Product.price` values, never hardcoded (the design's `{{ price }}`
  / `{{ repeatPrice }}` props say exactly this).
- 0079's refund posture and App Store Server Notification stance carry
  over unchanged; the ledger gains a `tier` column.

### 5. The demo needs a hard quarantine, and it teaches what the carousel taught

The demo intercept is the real `ReflectionContainer` in a demo mode: a
visible sticker, a synthetic target, and a **no-persistence rule** — the
demo answer renders on the Saved screen (1d) from memory and is gone at
funnel exit. Not a `Reach` with a flag; no row at all (a flag would leak
through every future query that forgets to filter — the 0054 lesson).
`DemoSeed`'s narrative (0081: the 191-reach week) extends to the count
screen's four-moment day so the funnel, fixtures, and lab previews tell one
story. The 0072 carousel shrinks to at most one frame ahead of the picker;
the demo *is* the concept teaching now.

### 6. The catalog is a pack-coverage contract

"42 supported apps" is a curated promise the packs must honor. New
assignments the design forces: Snapchat/Threads/BeReal → `social_feed`;
Twitch/Netflix/Prime Video → `video`; Slack → `messaging`; LinkedIn →
`social_feed`; Gmail already `email`; unknown/requested apps → family
defaults + noun swaps (0078). Two consequences: the pack authoring pipeline
(0080 Phase 1) owns ~42 overlays or explicit family-default fallbacks, and
the picker's curation list becomes pack data (which apps are *featured*
per category), not code. "Request an app" drafts the support email
(the PR #113 mechanism) with the app name prefilled.

## Options And Tradeoffs

Beyond the automation table above, the calls with real alternatives:

### Baseline before or after purchase

| | Before (design; recommended) | After (0080's assumption) |
|---|---|---|
| Funnel psychology | words invested before money; paywall lands against their own answers | cleaner "paid product starts here" line |
| Data for non-buyers | three answers on-device from people who never pay — kept, local, resume-friendly | none |
| Risk | a user who answers and balks at $14.99 may feel baited | a buyer who balks at the survey has already paid — worse |
| Verdict | **adopt the design** — and the paywall's benefit list already references "your week", inheriting their words | — |

### What "keep exploring" opens into

The decline path can't fall back to a free mirror anymore — there isn't
one. Options: (a) a **browse mode** — sample report (SAMPLE-stickered),
replayable demo, the picker, and a quiet start-a-study card; (b) locked
app (paywall is the only screen). (a) is the only choice consistent with
the app's ethics and App Review's want for reviewable surface; it is also
0079's "warm lead" logic with the logging removed. Recommended: (a).

### When the study-only gating lands in the 0080 phase plan

Folding it into Phase 2 (data layer) is tempting — the predicate is data-
adjacent — but the gating's *consequences* are UI (home, pause, journal).
Recommended: the predicate + `StudyStore` land in Phase 2 (with the old
multi-target behavior behind it untouched), the home/journal/pause rework
becomes the now-larger Phase 6, and the funnel (this design) is Phase 6's
first half. Phase 6 splits: **6a funnel + study-only UI**, **6b wording +
prompts**. The deletion of the old home rides the Phase 5 swap PR's
pattern: delete and replace in one PR, `main` green throughout.

## Recommendation

Adopt the design and the study-only decision wholesale, with the
resolutions above. The funnel, end to end, with its resume points:

```mermaid
flowchart TD
    A[Step 1 · pick one app\n1a/1b — catalog sheet,\nRequest an app door] --> B[Step 2 · demo mirror\n1c live intercept → 1d Saved →\n1e the count · skippable]
    B --> C[Step 3 · baseline ×3\n1f/1g — pack-authored,\nfree text, speak or type]
    C --> D{Step 4 · purchase\n$14.99 first / $9.99 repeat\nNothing auto-renews}
    D -- Not yet --> E[Browse mode\nsample report · replay demo ·\npicker · NO LOGGING]
    E -. quiet card .-> D
    D -- paid --> F[Step 5 · automation walk\n0072's verified setup —\nSKIPPED if already verified]
    F --> G[Day 0 · study active\nseven days, one app]
    C -. resume: baseline kept .-> D
    D -. resume: credit provisioned .-> F
```

And the end-of-study seam behavior that makes the whole model honest:

```mermaid
sequenceDiagram
    participant IG as Instagram (day 8+)
    participant AI as App Intent seam
    participant SS as StudyStore
    IG->>AI: automation fires (user cannot remove it,\napp cannot remove it)
    AI->>SS: studyScope(target, now)
    SS-->>AI: .ended
    AI-->>IG: hand back immediately — no screen,\nno Reach, no counter, nothing
    Note over AI: the only mention is the study-complete\ncard inside the app, once
```

Amendments this doc makes to the stack:

| doc | amendment |
|---|---|
| 0078 | picker/catalog becomes pack data; baseline question banks per family are funnel surface (1f/1g are the gold standards); overlay coverage grows toward 42 |
| 0079 | **free-mirror recommendation superseded** — no logging outside studies; single consumable becomes two ($14.99 first / $9.99 repeat); funnel order fixed as demo → baseline → purchase → automation |
| 0080 | Phase 2 gains `StudyStore` + the seam predicate; Phase 6 splits into 6a (funnel + study-only home/journal/pause rework + old-home deletion) and 6b (wording); "free path intact" validation items replaced by "browse mode + pass-through" items |
| 0081 | baseline wording per-pack confirmed (two designed variants); the share card / archetype decision now also gates the paywall's sample peek; `DemoSeed` narrative extends to the funnel's count screen |

## Risks And Open Questions

- **A $14.99 credit stranded at step 5.** Purchase precedes automation
  setup, and automation setup is the flow most likely to lose people
  (Shortcuts context-switch). Mitigations: the provisioned credit persists
  (0079's ledger re-issue), the resume state lands them back at the walk,
  and the walk's verified-fire check (`AutomationVerification`) is the
  completion signal. The refund posture for "never configured, wants out"
  should be decided before launch — likely: point at Apple's refund flow,
  no server-side heroics.
- **"You can mirror more later"** (1a) reads as *parallel* to some ears;
  the model is *serial*. Copy nit for the design; the enforcement is
  structural either way.
- **The demo question wording** — design says "Why are you opening
  Instagram?", 0079/0081 recommended the softer default. The screen renders
  the pack's prompt, so this is a pack decision, but the design and the
  packs must not ship disagreeing. Needs Chris's one-word answer.
- **App Review**: fully-gated logging is fine (browse mode + demo is ample
  reviewable surface), but the reviewer needs the automation walk to work
  in review conditions — the runbook's demo-study decision (0079/0080 open
  question) is now blocking for Notes for Review. Prices in copy
  ("$9.99") must come from StoreKit at render time; ASC price changes must
  not orphan hardcoded strings.
- **The Mac.** `ImpulseMirrorMac` compiles the same sources; the study-only
  predicate applies to its activation observer symmetrically (a study is
  device-local — a phone study does not mirror Mac opens; cooldown stamps
  were always device-local, 0065). The Mac's role in a phone-purchased
  study is *nothing* — worth one explicit test.
- **Ananta's decisions in the blast radius** — the 0054 vocabulary
  (silent-open cases), the 0067 per-app pause UI (collapsing into the study
  card), and the archetype call from 0081 all intersect this doc; the
  Phase 6a PR wants her review as much as Phase 5's did.
- **Baseline answers of never-buyers** sit on-device indefinitely. Local,
  private, and resumable — but the privacy page should say the app keeps
  what you typed even if you didn't start a study, and browse mode's
  settings need the delete door (0076's removal discipline extends to
  funnel data).

## Implementation Checklist

### Design + assets
- [x] Import the onboarding board into
      [docs/design/onboarding-study/](../design/onboarding-study/) with
      provenance README (runtime files shared with the weekly-report import)
- [ ] Get Chris's answer on the intercept/demo question wording; propagate
      to packs and both design boards

### Study-only core (0080 Phase 2 additions)
- [ ] `StudyStore` with `activeStudy` (code-enforced single-active, no
      uniques) and `studyScope(target:date:)`
- [ ] Replace the seams' `Target.isTracked` check with the study-scope
      check (App Intent, deep-link router, Mac observer; note in the parked
      web seam's un-parking list); `.noStudy/.otherApp/.ended` are
      record-nothing pass-throughs
- [ ] Extend `RemovalTests`' pattern to the three silent scopes; explicit
      Mac pass-through test

### Purchase (0080 Phase 3 amendments)
- [ ] Two consumables (`study.first` $14.99 / `study.repeat` $9.99); tier
      selection rule client-side and desk-side (ledger `tier` column);
      price strings always from `Product.price`
- [ ] Resume states: baseline-answered-unpurchased, purchased-unconfigured;
      provisioned-credit re-issue path tested

### Funnel (0080 Phase 6a)
- [ ] Step 1 picker: top-six + full-catalog sheet from pack data; search;
      "Request an app" support-email draft
- [ ] Step 2 demo: `ReflectionContainer` demo mode (sticker, synthetic
      target, zero persistence), Saved screen, count screen from the
      extended `DemoSeed` narrative; skippable
- [ ] Step 3 baseline: three pack-authored free-text questions,
      speak-or-type, answers persist locally pre-purchase
- [ ] Step 4 paywall: benefit list, sample-report peek (SAMPLE sticker;
      share-card surface per 0081's decision), price card + repeat-price
      line, decline → browse mode
- [ ] Step 5 automation walk (0072's, post-purchase), skipped when
      `AutomationVerification` has a verified fire for the target
- [ ] `OnboardingGate` signals rewritten around studies; resume matrix
      covers every funnel state; carousel reduced to ≤1 frame

### Study-only app surface (0080 Phase 6a)
- [ ] Home: active-study dashboard (day N of 7, today's count) / no-study
      home (archive, sample report, start-a-study card, replay demo);
      delete the multi-mirror home in the same PR
- [ ] Study-complete card (the only place the dead automation is
      mentioned; optional "how to remove the automation" line)
- [ ] Pause collapses into the study card (global + per-app scopes become
      one study-scoped pause; paused reaches keep their 0054 semantics
      inside a study)
- [ ] Journal scoped to studies; browse-mode settings gain the
      funnel-data delete door; privacy page notes baseline retention
- [ ] Catalog/family coverage for the 42 (Snapchat, Threads, BeReal →
      social_feed; Twitch, Netflix, Prime Video → video; Slack →
      messaging; LinkedIn → social_feed) in packs or explicit defaults

### Launch surface (0080 Phase 7 amendments)
- [ ] Notes for Review: the demo-study decision, the automation walk under
      review conditions, two-tier pricing disclosure
- [ ] Terms/privacy: study-only logging stated plainly (arguably the
      simplest privacy story the app has ever had — nothing is recorded
      except during a study you bought)

## Validation Checklist

- [ ] With no study: opening a previously-studied app records nothing, shows
      nothing, and adds no counter anywhere (assert on the store, not the UI)
- [ ] Repeat study of the same app: step 5 skipped, automation fires on
      day 0 without touching Shortcuts
- [ ] Force-quit at every funnel screen resumes correctly; baseline answers
      survive quit-before-purchase; a provisioned credit survives
      quit-before-configuration and reinstall (ledger re-issue)
- [ ] First-study device sees only $14.99; any-completed-study device sees
      only $9.99; desk refuses a mismatched tier
- [ ] Demo leaves zero rows: complete the funnel, inspect the store,
      no `Reach` exists before day 0
- [ ] Browse mode is fully navigable with zero purchases and zero studies;
      sample report renders with the SAMPLE treatment
- [ ] Mac target: activation of a studied app on the Mac during a phone
      study records nothing
- [ ] Prices rendered anywhere come from StoreKit product values (grep for
      hardcoded `$14.99`/`$9.99` finds only fixtures)
- [ ] The study-complete card appears exactly once per study; no
      interstitial ever appears outside an active study

## References

- Design: [Impulse Mirror Onboarding.dc.html](../design/onboarding-study/Impulse%20Mirror%20Onboarding.dc.html) ([README](../design/onboarding-study/README.md)) · sibling import [docs/design/weekly-report-study/](../design/weekly-report-study/)
- The stack: [0078](0078_%5B_%5D_STUDY_PACKS_A_DETERMINISTIC_WEEKLY_REPORT.md) · [0079](0079_%5B_%5D_PAID_WEEK_STUDIES_REPLACING_THE_SUBSCRIPTION.md) · [0080](0080_%5B_%5D_V2_EXECUTION_PLAN_STUDIES_SURVEYS_SCROLLING_REPORT.md) · [0081](0081_%5B_%5D_WEEKLY_REPORT_DESIGN_INTEGRATION.md)
- Standing decisions honored or explicitly touched: 0035/0067 (pause scopes), 0044/0054 (windows, silent opens), 0064 (alphabetical search neutrality), 0065 (no uniques; device-local stamps), 0066 (parked seams), 0072 (onboarding gate + automation walk), 0073 (day swiping — superseded on the home), 0076 (the removed-app seam rule this generalizes), ProBeta 0075
- Code anchors: [InterceptionGate.swift](../../ImpulseMirror/Core/InterceptionGate.swift) · [SilentOpen.swift](../../ImpulseMirror/Core/SilentOpen.swift) · [OnboardingGate.swift](../../ImpulseMirror/Onboarding/OnboardingGate.swift) · [TargetStore.swift](../../ImpulseMirror/Core/TargetStore.swift) · [SchemeRegistry.swift](../../ImpulseMirror/Core/SchemeRegistry.swift) · [MirrorView.swift](../../ImpulseMirror/Mirror/MirrorView.swift) · [AutomationVerification.swift](../../ImpulseMirror/Core/AutomationVerification.swift) · [DemoSeed.swift](../../ImpulseMirror/Core/DemoSeed.swift)
