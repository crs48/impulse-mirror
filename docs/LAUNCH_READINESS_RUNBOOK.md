# Launch Runbook — Week Studies (v2)

**Rewritten 2026-08-26 (WP10).** This walks you from "the code is done" to "a
stranger can buy a week study and get their report," one click at a time. It
replaces the subscription-era runbook wholesale: the app sells **two
consumables and nothing recurring** (0079/0082), the report is the study
pipeline (0078/0080/0081), and the desk makes the one model call itself.
The subscription-era version of this document is in git history
(`git log -- docs/LAUNCH_READINESS_RUNBOOK.md`, pre-2026-08-26) — its Apple
plumbing steps (management key, APP_APPLE_ID, webhook doorbell) were done and
verified there and are summarized, not repeated, here.

---

## The map — what all the pieces are

```
                         ┌──────────────────────────────┐
                         │   APPLE (App Store Connect)   │
                         │                               │
                         │  · sells the two consumables  │
                         │  · signs a receipt (a "JWS")  │
                         │  · POSTs refund revocations   │
                         └───────┬──────────────────────┘
                signed receipt   │ (via the app, at PURCHASE time)
                                 ▼
   ┌────────────┐ /v1/study/provision ┌──────────────────────────────┐
   │   iPHONE   │────────────────────▶│    THE DESK  (Railway)        │
   │            │◀────────────────────│                               │
   │  the app,  │   a study credit    │  · verifies the purchase      │
   │  all data  │                     │  · keeps the study ledger     │
   │  on-device │ /v1/study/generate  │    (one credit per txn)       │
   │            │────────────────────▶│  · makes the ONE model call   │
   │  renders   │◀────────────────────│    with STUDY_INFERENCE_KEY   │
   │  its own   │   validated ids     │  · stores NOTHING of the body │
   │  report    │   (never text)      └──────────────┬───────────────┘
   └────────────┘                                    │ inference key
                                                     ▼
                                       ┌──────────────────────────────┐
                                       │         OPENROUTER            │
                                       │  runs the classify call.      │
                                       │  ZDR endpoints only.          │
                                       └──────────────────────────────┘
```

Four things to hold in your head:

1. **The proof moves at purchase time.** A consumable never appears in
   `currentEntitlements`, so the app posts the transaction JWS to
   `/v1/study/provision` BEFORE `finish()` and stores the credit the desk
   answers with. Replaying the same JWS returns the same credit — that is the
   crash-heal and the reinstall-restore path, not a bug.
2. **The desk makes the model call now** (v2 change). The week's written
   reasons ride the one `/v1/study/generate` request; the desk relays them to
   OpenRouter and returns validated ids into data the phone already holds —
   never text, and nothing from the body is ever logged or stored. The phone
   renders the report itself, deterministically.
3. **`STUDY_INFERENCE_KEY` is a deploy prerequisite** (Wave 1 retro). It is
   an ordinary capped `sk-or-v1-…` inference key — NOT the management key,
   which cannot run inference. Absent, `/v1/study/generate` answers 503
   `unconfigured` and every paid report ships without its AI sections. The
   canary (Step 5) exists to catch exactly this.
4. **Apple has two worlds** (Production / Sandbox), each desk verifies one,
   and a receipt from the wrong world is refused. Unchanged from v1; the
   staging desk is still the sandbox world's desk.

## Decision gates D1–D5, recorded as launch facts

Answered by Chris 2026-08-26 (0083); these are the contract the shipped build
implements. Changing any answer is a product change, not a launch step.

| gate | answer, as shipped |
|---|---|
| **D1** | The intercept/demo question is **"What sensation or thought brought you to {app} right now?"** (pack `prompt:` can specialize per app; verified live on the demo intercept 2026-08-26). |
| **D2** | **No turn-back signal anywhere** — the 0054 line holds. The report's share chip is skip rate; there is no `turnbacks` section to look for. |
| **D3** | The share card's title is a **user-picked verbatim quote** from their own top-3. No generated or curated persona names anywhere (the archetype deck is deleted). |
| **D4** | **The ProBeta code opens a pre-seeded demo study** (Settings → Studies → "Open the demo study") — the App Review path, disclosed under 2.3.1 (Step 7). |
| **D5** | Launch catalog: 7 families + launch-table overlays, everything else on family defaults. The picker's count is pack data, not code — the shipped build currently says "78 supported apps". |

---

# PASS 1 — PRODUCTION

## Step 0 — Already done (subscription-era passes, still load-bearing)

Verified under the old runbook and unchanged by the pivot:

- [x] The rename (0074): ASC record + identifiers on `com.impulsemirror.app`;
      Railway `BUNDLE_ID` agrees.
- [x] OpenRouter management key accepted at boot; auto top-up OFF.
- [x] `APP_APPLE_ID` set in production Railway variables (Apple's verifier
      requires it in Production **at construction** — without it the desk
      does not boot).
- [x] App Store Server Notifications URL set (Production slot, Version 2);
      credentials proven via `Environment.SANDBOX`. Post-launch: re-run the
      doorbell against `Environment.PRODUCTION` (it 401s until the app is
      live — expected).

## Step 1 — Create the two consumables in App Store Connect

The paywall asks StoreKit for these exact ids and the desk refuses any other.
App (`StudyPurchase.swift`), desk (`STUDY_PRODUCT_IDS`), and ASC must agree.

1. ASC → Apps → Impulse Mirror → **Monetization → In-App Purchases** →
   **＋** → type **Consumable** (0079's product-type decision — a study is
   consumed on the device that runs it; do NOT create subscriptions):

   | Field | First study | Repeat study |
   |---|---|---|
   | Reference Name (internal) | `Study First` | `Study Repeat` |
   | Product ID (permanent) | `com.impulsemirror.app.study.first` | `com.impulsemirror.app.study.repeat` |
   | Price | **$9.99** | **$9.99** |
   | Display Name (users see) | `First Week Study` | `Week Study` |

   Pricing shape is deliberate (0082 finding 4): premium first (onboarding,
   demo, novelty), discounted repeats pointing forward. The app never shows
   `.first` to a device with a provisioned study — tier selection is
   client-side (`StudyPurchase.tier`), and the desk records which tier
   actually paid so the ledger stays honest about revenue either way.
2. Prices in copy are NEVER hardcoded — the paywall renders live
   `Product.price` strings, so an ASC price change needs no app release.
   (`OnboardingFunnelTests` greps the funnel sources for dollar literals.)
3. Consumables work in sandbox immediately; they ride a version submission to
   go live for real customers.

- [ ] Both consumables exist, ids exactly as above
- [ ] Small Business Program enrollment still active (15%, not 30%)

## Step 2 — Point the production desk at the study catalog

Railway → production → desk service → Variables:

```
STUDY_PRODUCT_IDS=com.impulsemirror.app.study.first,com.impulsemirror.app.study.repeat
STUDY_INFERENCE_KEY=sk-or-v1-...   ← the deploy prerequisite (map, item 3)
```

Make `STUDY_INFERENCE_KEY` at openrouter.ai → Keys (the PRODUCTION account),
**capped** — suggested name `impulse-mirror-study-inference-production`. The
per-credit generation cap (`STUDY_GENERATION_CAP = 25`) bounds a leaked
credit; the key's own spend cap bounds everything.

Leave `PRODUCT_IDS`/`PRODUCT_ID` in place: they are **historical** (the
retired weekly-key route `/v1/key` still checks them and deployed desks keep
booting on them — see `server/src/env.ts`). Do not point new work at them.

Prove it after redeploy:

```bash
curl -s https://attention-mirror-production.up.railway.app/healthz
# then the refusal probes (no purchase, no spend):
curl -s -X POST .../v1/study/provision -H 'content-type: application/json' -d '{"jws":"garbage"}'
#   want: 403 {"error":"not_entitled"}   (route up, verification refusing)
curl -s -X POST .../v1/study/generate -H 'content-type: application/json' \
  -d '{"credit":"nope","request":{"schema":1,"family":"social_feed","questions":[]}}'
#   want: 403 {"error":"unknown_credit"} — NOT 503 {"error":"unconfigured"},
#   which means STUDY_INFERENCE_KEY never reached the deploy.
```

- [ ] `STUDY_PRODUCT_IDS` + `STUDY_INFERENCE_KEY` set; boot log clean
- [ ] Both refusal probes answer as above

## Step 3 — Refunds posture (decided, 0079)

Apple grants refunds ([reportaproblem.apple.com](https://reportaproblem.apple.com));
the terms page says exactly that. A refund-after-report is eaten at v1 prices
(bounded per study; a delivered on-device report is not clawed back). The App
Store Server Notifications handler exists from the subscription era; teaching
it to mark a study's ledger row revoked is a later nicety, not a launch
blocker. Nothing to click here — this is the recorded decision.

## Step 4 — The dead man's switch (kept)

The healthchecks.io check (`impulse-mirror-canary`, weekly period, ~36h
grace) and `AM_CANARY_PING_URL` GitHub secret carry over unchanged. The
canary that pings it changed — see Step 5. The old canary's
`AM_CANARY_PILOT_ID` / `AM_PILOT_TOKEN` secrets are no longer read by the
workflow; leave or delete them.

## Step 5 — Run the re-pointed canary once, green

`review-canary.yml` now watches the **study desk surface** — the requests
production actually makes (WP10; the weekly writer it used to exercise is
retired). Weekly, hosted (`macos-latest` — 0070's holdout: it must fire when
the dev Mac sleeps), shipping Swift client code against the production desk:

1. `/v1/study/provision` with a garbage JWS must answer a clean 403
   (`StudyPurchase.provision` throws `.missingKey`) — the route is deployed
   and Apple verification is refusing, not erroring.
2. `/v1/study/generate` with an unknown credit and a real client-shaped
   request must answer 403 `unknown_credit` — and **fail loudly on 503
   `unconfigured`**, which is the forgotten-`STUDY_INFERENCE_KEY` deploy.

No model spend, no ledger rows, no Apple sandbox purchase. What it can NOT
watch: the model call itself (that needs a real credit — see the flag in the
WP10 report about a desk-minted canary credit if that coverage is wanted).

- [ ] GitHub → Actions → "Study Desk Canary" → Run workflow → green,
      zero skips
- [ ] Dead man's switch pinged

## Step 6 — Local proof (no accounts needed)

The paid-loop shell harnesses retired with the weekly writer. What stands in:

```bash
cd server && pnpm test     # desk unit + the fake-OpenRouter generate leg
cd lab && pnpm test        # packs, goldens, conformance
# iOS suite (from the repo root; the -proBetaLocked host is in the test plan):
xcodebuild -project ImpulseMirror.xcodeproj -scheme ImpulseMirror \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

`StudyWakeTests` pins the whole wake (both phases, every failure edge)
against a stubbed desk; `DeskContractTests`/`StudyPurchaseTests` pin the wire
shapes; `server/test/study-generate-fake.test.ts` runs the desk's generate
against a fake OpenRouter. The one thing only Xcode can do: a REAL StoreKit
consumable purchase through the settle seam —
`StudyPurchaseTests.testAConsumablePurchaseSettlesProvisionFirst`, run from
Xcode with `AM_PAID_LOOP=1` in the scheme's test environment (headless
`xcodebuild` cannot resolve a local store's products; measured, documented in
that suite's header).

- [ ] All three suites green; the AM_PAID_LOOP purchase test run once from
      Xcode after any StoreKit-adjacent change

## ✅ PASS 1 DONE WHEN

- [ ] Both consumables live in ASC, ids matching app + desk
- [ ] `STUDY_INFERENCE_KEY` deployed; generate probe answers `unknown_credit`
- [ ] Canary green with zero skips; dead man's switch alive
- [ ] All suites green

---

# PASS 2 — SANDBOX / STAGING

The staging desk (`APPLE_ENVIRONMENT=Sandbox`, own Postgres, own low-balance
OpenRouter account) carries over from the subscription era. What changes:

## Step 7 — Staging variables

Add to the staging desk (same shape as Step 2, staging account's keys):

```
STUDY_PRODUCT_IDS=com.impulsemirror.app.study.first,com.impulsemirror.app.study.repeat
STUDY_INFERENCE_KEY=sk-or-v1-...   # the STAGING OpenRouter account, capped
```

Run the same two refusal probes against the staging domain.

## Step 8 — Buy a study for pretend, on a real phone

The rehearsal nothing else substitutes for: real device, real StoreKit
sandbox, real staging desk, real provisioning.

1. Point a Debug build at staging: Edit Scheme → Run → Arguments →
   `-deskBaseURL https://<staging-domain>` (Release ignores overrides by
   design). Build to your physical iPhone.
2. iPhone Settings → Developer → Sandbox Apple Account → sign in with the
   sandbox tester (`chris.smothers+am-sandbox1@gmail.com`, created in the old
   runbook's Step 8).
3. Walk the funnel: pick an app → demo → baseline → **Start Week 1 · $9.99**.
   The confirmation sheet says `[Environment: Sandbox]` — no real card.
4. Verify the chain, in order:
   - [ ] Staging log: one `/v1/study/provision` 200, `study provisioned`,
         tier `first`, `replay: false`
   - [ ] Kill the app between purchase and provision (airplane mode during
         the sheet): relaunch re-delivers the unfinished transaction,
         `resumeUnfinished` settles it, the SAME credit comes back
         (`replay: true`) — the self-heal, proven
   - [ ] Buy again on the same device (new study after archiving): the
         paywall shows the **$9.99** card only, and the ledger row says tier
         `repeat`
   - [ ] Settings → Studies → Restore a purchase (after a delete + reinstall):
         the study record comes back without a second charge (the ledger
         re-issue path; requires the purchase to have been made by a build
         carrying `SKIncludeConsumableInAppPurchaseHistory`, which every
         build from this repo now does)
5. End-to-end without waiting a week: Settings → Developer → **Run the study
   wake now** fires the same guarded sequence every wake runs (it cannot
   double-ask the desk — phase A is idempotent). A study whose window you
   have manually aged past day 7 walks closing → generate → report.

## Step 9 — The TestFlight gap (unchanged, still open)

Same hole as the subscription era, new route: a TestFlight build is a Release
build → talks to the production desk; a TestFlight purchase is a Sandbox
receipt → production `/v1/study/provision` refuses it. The clean fix is
unchanged too: choose the desk from `Transaction.environment` (signed by
Apple, not settable by a tester), now threaded through `StudyPurchase`.
Until it lands, TestFlight buys test the *flow*, not the report.

- [ ] Desk-selection-by-transaction-environment implemented + tested, OR
      TestFlight notes keep disclosing the gap

---

# PASS 3 — APP REVIEW (the ProBeta gate + the demo study)

## Step 10 — What the gate actually gates in v2 (read before writing notes)

The access code (committed beside its hash in `Signing.xcconfig`; hash ships
via `PRO_BETA_CODE_HASH` → Info.plist `ProBetaCodeHash`; regenerate with
`./scripts/gen.sh` before archiving or the build is permanently locked):

- **Not the purchase flow.** The onboarding funnel — picker, demo, baseline,
  paywall — ships open to every fresh install, and buying a study
  self-activates every product surface (`ProBeta.isActive` keys on
  owned-study since WP10). A reviewer can buy in sandbox with no code.
- **The code opens**: the Studies section in Settings (code-entry row stands
  in its place when locked), the **demo study** (D4), the home's
  start-a-study card in browse mode, the "Last study report" Diagnostics row,
  and the Developer rows (`isUnlocked` only — paying never opens these).
- **A locked, unpaid device never touches the desk**: the wake sources and
  transaction settling are gated (`WeeklyReviewWake.run`, the only place the
  sequence exists), so it makes no desk call and settles nothing.

## Step 11 — Notes for Review (guideline 2.3.1 — this is what makes it legal)

Paste into ASC → version → Notes for Review, with the real code:

> Impulse Mirror sells one-off, one-week "studies" of a single app (two
> consumable IAPs: every study $9.99 (two product ids kept so the tiers can diverge in ASC without an app change) — nothing
> auto-renews). The purchase flow is open: first launch walks pick-an-app →
> live demo → three baseline questions → the purchase step, and the products
> are purchasable in sandbox.
>
> Because a study takes seven days to produce its report, the build includes
> a disclosed access code that opens a pre-seeded demo study so you can
> review the deliverable without waiting a week: Settings → Pro beta → enter
> code `<CODE>` → Studies → "Open the demo study" → return to the home
> screen (background and reopen the app if the card hasn't appeared) → a
> "Study complete" card offers **Read Your Report** — the full report the
> product sells. The same code also reveals a small Developer section
> (diagnostics for our beta testers). All other functionality — the demo
> mirror, the sample report, settings, diagnostics — is available without
> the code.
>
> The one Shortcuts personal automation the app asks users to create is
> user-created and user-removable; outside a purchased study the app records
> nothing and an old automation passes straight through.

The demo-study walk above was driven against the actual build on 2026-08-26
(iPhone 17 Pro simulator, `-proBetaLocked`): every tap verified, including
the wrinkle that the study-complete card appears on the next home refresh
(reopen/foreground) after seeding. Reviewer caveat, known and accepted: the
demo study is seeded at `reportReady`, so the **closing flow** (pile sort +
closing questions) is not part of the demo walk — it runs only in a real
study at day 7. If App Review asks to see it, the honest options are a
sandbox study with a shortened window on a demo device over screen share, or
extending `DemoSeed.seedDemoStudy` to optionally seed `closingDue` (flagged
to Chris in the WP10 report).

- [ ] `PRO_BETA_CODE_HASH` in the archive (no stale local override —
      `Signing.local.xcconfig` wins over the committed one)
- [ ] Notes for Review carry the code and the demo-study walk
- [ ] One code-less fresh install verified: no Studies section, no desk
      requests at all until a purchase

## Step 12 — Telling the testers

TestFlight "What to Test", when a beta build goes out:

> The app sells one-week studies of a single app (one-off purchases, nothing
> renews). Buying in TestFlight uses sandbox money — you will not be charged.
> Note: a TestFlight purchase can't reach the production report server yet
> (known gap), so buy to test the flow, not the report. To see a finished
> report without waiting a week: Settings → Pro beta → code `<CODE>` →
> Studies → "Open the demo study".

## ✅ PASS 3 DONE WHEN

- [ ] Archive carries the hash; the committed code opens it
- [ ] Notes for Review updated per Step 11
- [ ] One sandbox purchase → provision → (aged window) → closing → report,
      on a physical device
- [ ] One code-less device verified silent across a full day

---

# Appendix A — Every blank, and where its value comes from

| Blank | Value | Where it comes from |
|---|---|---|
| Production desk URL | `https://attention-mirror-production.up.railway.app` | deployed (Railway service name predates the 0074 rename; moves only with a custom domain) |
| Staging desk URL | Railway staging domain | old runbook Pass 2 |
| Product ids | `com.impulsemirror.app.study.first` / `.study.repeat` | `StudyPurchase.swift`; Step 1 |
| Prices | $9.99 first / $9.99 repeat (2026-08-28; was $14.99 first) | 0082 finding 4; ASC is the source of truth, app renders live values |
| `STUDY_PRODUCT_IDS` | both ids, comma-separated | Step 2 |
| `STUDY_INFERENCE_KEY` | capped `sk-or-v1-…` per environment | Step 2 / Step 7 |
| `PRO_BETA_CODE_HASH` | 64 hex chars | committed in `Signing.xcconfig` beside the plain-text code |
| The access code | in `Signing.xcconfig` (private repo, review notes, tester notes — nowhere public) | 0075, amended 2026-08-22 |
| Dead man's switch | healthchecks.io `impulse-mirror-canary` | old runbook Step 6; Step 4 here |
| `AM_CANARY_PING_URL` | GitHub Actions secret | same |
| Sandbox tester | `chris.smothers+am-sandbox1@gmail.com` | old runbook Step 8 |
| `APP_APPLE_ID`, webhook URLs, management keys | unchanged | old runbook Pass 1 |

# Appendix B — Stale docs to fix as you go

- **`docs/WEEKLY_REVIEW_RUNBOOK.md`** describes the retired weekly card
  pipeline end to end. Historical; do not follow it for v2 operations.
- **`server/README.md`** still documents the desk primarily as the
  subscription's key-mint; its study-route docs are the source of truth,
  the rest is history.
- **CI never compiles Release** — every `#if DEBUG` gate is unverified by
  CI. Build Release by hand once before submitting (the weekly hosted
  `clean-build.yml` covers cold-machine Debug only).
