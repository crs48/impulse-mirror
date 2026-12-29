# Launch Runbook — Production First, Then Sandbox

> **Status 2026-09-16: superseded.** Every StoreKit / subscription path this
> runbook walks — `PaywallView`, `Entitlement`, the app's calls to `/v1/key`,
> `scripts/verify-paid-loop.sh`, `PaidLoopTests`, `Products.storekit` — was
> removed from the app that day. The desk routes it describes remain deployed
> and uncalled. Kept as the record of how the paid loop was built; the free
> launch packet is `docs/APP_STORE_FREE_LAUNCH.md`, and the Pro beta is a
> latch-only door onto the weekly review (`CLAUDE.md`, "The Pro beta gate").

**Written 2026-08-10.** This walks you from "the code is done" to "a stranger
can pay and get their weekly review," one click at a time. It replaces the
earlier stage-ordered draft: this version gets **production earning money
first**, then does sandbox/staging as a second pass.

Everything here needs an account (Apple, Railway, OpenRouter) or a physical
device — that's why the code couldn't do it for you. The repository half is
finished and green: `scripts/verify-paid-loop.sh` proves every link from a
verified purchase onward, in CI, today.

---

## The map — what all the pieces are

```
                         ┌──────────────────────────────┐
                         │   APPLE (App Store Connect)   │
                         │                               │
                         │  · sells the subscription     │
                         │  · signs a receipt (a "JWS")  │
                         │  · POSTs you cancellations    │
                         └───────┬───────────────┬──────┘
                signed receipt   │               │  "they cancelled!"
                 (via the app)   │               │  (server notification)
                                 ▼               ▼
   ┌────────────┐  POST /v1/key  ┌──────────────────────────────┐
   │   iPHONE   │───────────────▶│    THE DESK  (Railway)        │
   │            │                │                               │
   │  the app,  │◀───────────────│  · checks the receipt         │
   │  all data  │  a capped key  │  · mints a 10-day AI key      │
   │  on-device │                │  · keeps the payment ledger   │
   └─────┬──────┘                └──────────────┬───────────────┘
         │                                      │ management key
         │  writes its own review,              │ ("make me a small key")
         │  directly, with that key             ▼
         │                        ┌──────────────────────────────┐
         └───────────────────────▶│         OPENROUTER            │
                                  │  runs the AI model. The desk  │
                                  │  never sees the user's words. │
                                  └──────────────────────────────┘
```

Three things to hold in your head:

1. **The desk never touches user words.** It only checks receipts and mints
   keys. The phone talks to OpenRouter directly.
2. **A "management key" is the desk's master credential at OpenRouter** — it
   can create the small capped keys but cannot run AI itself.
3. **Apple has exactly two worlds**: *Production* (real money) and *Sandbox*
   (pretend money, for testing). Every receipt says which world it came from,
   inside Apple's signature — a desk configured for one world **refuses**
   receipts from the other. That's why we need two desks eventually, and why
   we can do production alone first.

## The plan

```
  PASS 1 · PRODUCTION                     PASS 2 · SANDBOX
  (real money works)                      (safe testing works)

  1 fix the OpenRouter key   ─┐
  2 find your APP_APPLE_ID    │           8  make a sandbox tester
  3 create the subscription   ├─ then ──▶ 9  make the staging desk
  4 set the cancel-webhook    │           10 sandbox cancel-webhook
  5 prove the webhook         │           11 buy on a real device
  6 decide about PILOT_MODE   │           12 the renewal drill
  7 run the local harnesses  ─┘           13 fix the TestFlight gap
```

Pass 1 is an afternoon. Pass 2 is another afternoon plus one small code
change. Do them in order — several Pass 2 steps reuse IDs you collect in
Pass 1.

---
---

# PASS 0 — THE RENAME (0074)

The app became **Impulse Mirror** (`com.impulsemirror`) in August 2026,
after the first (rejected) upload went out as Attention Mirror
(`app.attentionmirror.app`). Before Step 2 below means anything, the Apple
side has to be on the new identity — and the desk has to agree with it.

- [ ] App Store Connect → Apps → the existing "Attention Mirror" record: is
      a build attached? If **no**, edit its bundle ID to `com.impulsemirror`
      and its name to Impulse Mirror. If **yes**, create a new "Impulse Mirror"
      record on `com.impulsemirror` and delete the old one after the first
      new upload. Either way, the **Apple ID number in Step 2 is the new
      record's**.
- [ ] developer.apple.com → Identifiers: `com.impulsemirror`, `.Share`,
      `.WebExtension` registered; App Group `group.com.impulsemirror`.
- [ ] Railway (production desk) → Variables: `BUNDLE_ID=com.impulsemirror`,
      `PRODUCT_IDS=com.impulsemirror.app.pro.monthly,com.impulsemirror.app.pro.yearly`.
      The desk refuses receipts that name any other bundle id, so this and the
      first new TestFlight build land together.
- [ ] (Optional, recommended) custom domains `desk.impulsemirror.com` and
      `corpus.impulsemirror.com` on the two Railway services; then point
      `ProvisionedKey.swift` / `ResearchContribution.swift` at them and the
      webhook URL in Step 4 at the desk domain.

---
---

# PASS 1 — PRODUCTION

The goal: the desk at
`https://attention-mirror-production.up.railway.app` can verify a real
purchase, mint a real key, and hear about cancellations.

---

## Step 1 — Fix the OpenRouter management key  🚨 do this first

**Why:** this is a known, confirmed breakage.
[server/README.md:329](../server/README.md) records that on 2026-07-28 the
production desk's `OPENROUTER_MANAGEMENT_KEY` was **rejected** — the first
live mint returned `503 {"orStatus":401}`. Until this is fixed, *nothing*
else in this document matters: no key can ever be minted.

**The trap:** the desk looks perfectly healthy anyway. `/healthz` only pings
the database. The one honest signal is a log line printed at every boot.

### 1a. Look at the boot log

```bash
railway logs --environment production | grep -i "management key"
```

| You see | It means |
|---|---|
| `openrouter management key accepted` | already fixed — skip to Step 2 |
| `OpenRouter rejected the management key (401)` | continue below |

### 1b. Make a real key

1. Go to **https://openrouter.ai/settings/management-keys** (log in with the
   OpenRouter account that holds the production balance).
2. Click **Create Key**. Name it so future-you knows what it is:

   > Suggested name: **`impulse-mirror-desk-production`**

3. Copy the key (starts with `sk-or-`). You will not see it again.

### 1c. Two safety checks while you're logged in

- **https://openrouter.ai/settings/credits** → confirm **auto top-up is
  OFF**. The account balance is the worldwide ceiling on abuse — if someone
  ever games the desk, they can spend at most what's in the account.
- Confirm there IS a balance (a few dollars is fine to start).

### 1d. Put the key in Railway

1. Go to **https://railway.app** → your project → make sure the
   **production** environment is selected (dropdown, top of the canvas).
2. Click the desk **service** → **Variables** tab.
3. Find `OPENROUTER_MANAGEMENT_KEY`, click it, paste the new value.
4. Railway will offer to redeploy — accept.

### 1e. Prove it

```bash
railway logs --environment production | grep -i "management key"
```

You want: `openrouter management key accepted`.

- [ ] Boot log says `accepted`
- [ ] Auto top-up is OFF
- [ ] The old warning block in [server/README.md:329](../server/README.md)
      updated to say when this was fixed

---

## Step 2 — Find your APP_APPLE_ID (a number Apple assigns)

**Why this is not optional:** Apple's verifier library **throws from its
constructor** when the environment is `Production` and this number is
missing — and the desk constructs it at boot. Without it, the production
desk doesn't fail a request; it **fails to start**, on the deploy that first
takes real money. ([server/README.md:50](../server/README.md) — found by
0061's tests, latent since 0044.)

### Where to find it

1. Go to **https://appstoreconnect.apple.com** → **Apps** → click
   **Impulse Mirror**.
2. Left sidebar → **App Information** (under "General").
3. In the **General Information** box there is a field literally labelled
   **Apple ID**. It is a plain number, roughly 10 digits, like
   `6741234567`. That's it. (Not your team ID, not the bundle id — the
   numeric one.)

### Where to put it

Railway → production environment → desk service → **Variables** → **New
Variable**:

```
APP_APPLE_ID=<the number you just copied>
```

Redeploy. Check the boot log is clean (no constructor error).

- [ ] `APP_APPLE_ID` set in production Railway variables
- [ ] Desk redeployed and boots cleanly

---

## Step 3 — Create the subscription products (and pick the prices)

**Why:** the paywall in the app asks StoreKit for a product id, and the
desk refuses any receipt that names a different one. App, desk, and ASC
must all agree. The monthly id the code already expects (from
[`.env.example:18`](../server/.env.example) and
[`Products.storekit`](../ImpulseMirror/Testing/Products.storekit)):

```
com.impulsemirror.app.pro.monthly
```

### 3a. Decide the prices (researched 2026-08-10)

What the category charges:

| App | Monthly | Yearly | Lifetime |
|---|---|---|---|
| Opal | $19.99 | $99.99 | $399 |
| one sec | €3.99 | €14.99 | €99.99 |
| Clearspace | $5.99 | $29.99 | $99.99 |
| Roots | $5–10 | — | — |
| Jomo | $4.99 | ~$12.99 † | ~$29.99 † |
| ScreenZen | free (donations) | — | — |

† from a third-party comparison site and possibly stale — verify in the App
Store before anchoring on it.

Our unit economics, which are unusually knowable because the desk **caps AI
spend per key by design** (`WEEKLY_LIMIT_USD=0.05`/week, provider-enforced →
worst case **$0.22/user/month**, typical ≈ $0.07). Apple takes **15%** under
the Small Business Program (enroll once at developer.apple.com; you qualify
below $1M/year proceeds). Margin per user per month, worst-case AI cost:

| Price | Effective /mo | Net after Apple | Margin | % | Subs to cover the ~$15 desk |
|---|---|---|---|---|---|
| $0.99/mo | $0.99 | $0.84 | $0.62 | 74% | ~25 |
| $9.99/yr | $0.83 | $0.71 | $0.49 | 69% | ~31 |
| **$1.99/mo** | $1.99 | $1.69 | $1.47 | 87% | ~11 |
| **$14.99/yr** | $1.25 | $1.06 | $0.84 | 79% | ~18 |
| $2.99/mo | $2.99 | $2.54 | $2.32 | 91% | ~7 |
| $19.99/yr | $1.67 | $1.42 | $1.20 | 85% | ~13 |

> **Decided (2026-08-10): $1.99/mo + $14.99/yr.** Yearly is 37% off ("5 months free"),
> sits right on one sec's yearly, and every price above is unit-profitable —
> the weekly cap guarantees margin can never fall below (net − $0.22).
> Avoid underpricing: you can lower a price for everyone later with one
> click, but raising it on existing subscribers is a consent-flow mess.
> Skip lifetime at launch — this app has a *recurring* marginal cost
> (the weekly AI review), which is exactly what lifetime pricing breaks on.

### 3b. ⚠️ Yearly needs a small code change first

The code currently pins **one** product id in three places. Adding yearly
without these changes means the paywall never shows it and the desk refuses
its receipts:

| Place | Today | Becomes |
|---|---|---|
| [`Entitlement.swift:28`](../ImpulseMirror/Review/Entitlement.swift:28) | `static let productId = "…pro.monthly"` (checked at `:39`) | a `productIds: Set<String>` containing both |
| [`desk.ts:60`](../server/src/desk.ts:60) and [`:363`](../server/src/desk.ts:363) | `txn.productId === env.PRODUCT_ID` | membership in `PRODUCT_IDS` (comma-separated env var) |
| [`Products.storekit`](../ImpulseMirror/Testing/Products.storekit) | one product | both products, same group |

Land that first (or launch monthly-only and add yearly in an update —
subscriptions can be added to a live app without a new binary only if the
app already fetches them, which is what the code change above does).

### 3c. The clicks

1. App Store Connect → **Apps** → Impulse Mirror → left sidebar →
   **Monetization** → **Subscriptions**.
2. Apple requires every subscription to live in a **Subscription Group** —
   and the group is what lets a user *switch* between monthly and yearly,
   so both products go in **one** group. Click **Create** under
   Subscription Groups.

   > **Reference Name** (internal only, users never see it):
   > **`Impulse Mirror Pro`**

3. Inside the group, click **Create** for each subscription:

   | Field | Monthly | Yearly |
   |---|---|---|
   | Reference Name (internal) | **`Pro Monthly`** | **`Pro Yearly`** |
   | Product ID (permanent, never reusable) | **`com.impulsemirror.app.pro.monthly`** | **`com.impulsemirror.app.pro.yearly`** |
   | Subscription Duration | 1 month | 1 year |
   | Price (from 3a) | $1.99 | $14.99 |

   Within a group, Apple ranks products by **level** — put both at the same
   level (they're the same service at different durations), so switching
   either way is a "crossgrade" that takes effect at the next renewal.

4. Each asks for a localized **Display Name** (users DO see this — suggest
   **"Impulse Mirror Pro"**) and a description. Editable later.
5. Products must eventually ride an app version submission to go live for
   real customers — but they work in **sandbox immediately**, which is all
   Pass 2 needs.

### 3d. Confirm the desk agrees

Railway → production → Variables → after 3b lands, set:

```
PRODUCT_IDS=com.impulsemirror.app.pro.monthly,com.impulsemirror.app.pro.yearly
```

(or leave the single `PRODUCT_ID` if launching monthly-only).

- [ ] Prices decided and written down (default: $1.99 / $14.99)
- [ ] Small Business Program enrollment confirmed (15%, not 30%)
- [ ] Multi-product code change landed — or monthly-only explicitly chosen
- [ ] One group, both products, same level
- [ ] Product ids match app + desk + `Products.storekit`

---

## Step 4 — Tell Apple where to send cancellations

**Why you care:** when someone cancels or gets a refund, Apple POSTs your
desk a signed message and the desk deletes their key immediately (the
handler for `EXPIRED` / `REFUND` / `REVOKE` / `GRACE_PERIOD_EXPIRED` is
already written). Without this URL, a cancellation only surfaces through the
daily prune's 7-day grace period, against a key that lives 10 days anyway —
**up to ~17 days of free AI after cancelling**.

### The clicks

1. App Store Connect → Apps → Impulse Mirror → **App Information** (same
   page as Step 2).
2. Scroll to the section **App Store Server Notifications**.
3. There are **two URL slots** — this is Apple's built-in support for
   separate test/real worlds:

   | Slot | Put | When |
   |---|---|---|
   | **Production Server URL** | `https://attention-mirror-production.up.railway.app/v1/apple-notifications` | now |
   | **Sandbox Server URL** | the staging desk's URL + `/v1/apple-notifications` | in Pass 2, Step 10 (leave blank for now) |

4. Choose **Version 2** notifications for both.

- [ ] Production URL set, Version 2
- [ ] Sandbox slot noted as "to do in Pass 2"

---

## Step 5 — Prove the webhook works (no purchase needed)

Apple has a "ring my doorbell" API: you ask it to send a harmless `TEST`
notification, then ask whether it was delivered. The desk verifies a TEST
like any other notification and acts on nothing —
[index.ts:425](../server/src/index.ts) notes this is exactly what makes it
safe to fire at production.

### 5a. Get an API key (different from any key so far)

1. App Store Connect → **Users and Access** → **Integrations** tab →
   **In-App Purchase** (left side).
2. Click **＋** to generate a key.

   > Suggested name: **`impulse-mirror-server-api`**

3. Collect **three things**:
   - the **Issuer ID** (shown at the top of the page, a UUID)
   - the **Key ID** (10 characters, like `2X9R4HXF34`)
   - the downloaded **`.p8` file** — you get exactly **one** download;
     store it somewhere safe like `~/secrets/AuthKey_<KeyID>.p8`

### 5b. Ring the doorbell

The server already depends on Apple's official library, so a one-off script
works from `server/`:

```bash
cd server && node --input-type=module -e '
import { AppStoreServerAPIClient, Environment } from "@apple/app-store-server-library";
import { readFileSync } from "fs";

const key      = readFileSync(process.env.P8_PATH, "utf8");
const client   = new AppStoreServerAPIClient(
  key,
  process.env.KEY_ID,
  process.env.ISSUER_ID,
  "com.impulsemirror",
  Environment.PRODUCTION,
);

const { testNotificationToken } = await client.requestTestNotification();
console.log("token:", testNotificationToken);
await new Promise(r => setTimeout(r, 5000));
const status = await client.getTestNotificationStatus(testNotificationToken);
console.log(JSON.stringify(status, null, 2));
' 
```

Run it with the three things from 5a:

```bash
P8_PATH=~/secrets/AuthKey_XXXXXXXXXX.p8 KEY_ID=XXXXXXXXXX ISSUER_ID=<uuid> node ...
```

**Always check the status call, not just the 200** — field reports of test
notifications returning 200 with no delivery are common enough that 0061's
research calls this out specifically.

> **Measured 2026-08-10 — two gotchas, both expected:**
>
> 1. **`Environment.PRODUCTION` returns a bare 401 until the app is
>    published.** The credentials are not wrong — Apple's production servers
>    simply don't know the bundle id until the first version is live. Prove
>    your credentials with `Environment.SANDBOX` (same script, one word
>    changed) pre-launch, and re-run the production check as a post-launch
>    item.
> 2. **A sandbox TEST delivered to the *production* desk fails with
>    `UNSUCCESSFUL_HTTP_RESPONSE_CODE` — correctly.** The TEST payload
>    declares `environment: "Sandbox"`, and a `Production`-configured desk
>    refuses it (the same signed-environment check that protects `/v1/key`).
>    The sandbox slot only reports a successful delivery once it points at
>    the staging desk (Step 10). Seeing this failure is a live demonstration
>    that the environment split works.

### 5c. Watch it arrive

```bash
railway logs --environment production | grep -i "apple-notification"
```

- [x] Credentials proven via `Environment.SANDBOX` (done 2026-08-10 — token
      minted, delivery attempted)
- [ ] Post-launch: re-run against `Environment.PRODUCTION`;
      `getTestNotificationStatus` shows a successful delivery
- [ ] Desk log shows the TEST arriving and being verified
- [ ] Issuer ID / Key ID / `.p8` stored somewhere you'll find again (you
      reuse them in Pass 2)

---

## Step 6 — Decide about PILOT_MODE (the canary depends on it)

Two facts that now collide:

1. 0061 flipped `PILOT_MODE`'s **default to off**
   ([env.ts:92](../server/src/env.ts:92)) — correct, because the
   payment-free `/v1/pilot-key` route next to a real paywall is a revenue
   hole.
2. The weekly canary ([LiveDeskCanaryTests.swift:39](../ImpulseMirrorTests/LiveDeskCanaryTests.swift:39))
   mints **through that pilot route**, which 404s when pilot mode is off.
   And separately, the canary has been **silently skipping since 0056** (its
   env var never reached the test process — fixed in 0061, never yet
   confirmed green).

The sequence [env.ts:86](../server/src/env.ts:86) prescribes:

```
   set PILOT_MODE=true          watch pilotRenewalsToday        remove the
   explicitly in Railway   ──▶  in the daily summary       ──▶  variable;
   (pilot users renew           fall to zero                    default (off)
    weekly; don't strand        (≈ one renewal cycle)           takes over
    them mid-cycle)
```

While it's still `true`, get the canary honestly green once:

1. GitHub repo → **Settings** → **Secrets and variables** → **Actions**.
   Confirm these three exist:

   | Secret | What it is |
   |---|---|
   | `AM_CANARY_PILOT_ID` | the pilot identity the canary mints as (a UUID) |
   | `AM_PILOT_TOKEN` | the pilot route's shared secret (matches Railway's `PILOT_TOKEN`, ≥16 chars) |
   | `AM_CANARY_PING_URL` | a dead-man's-switch ping URL — make a free check at **https://healthchecks.io**, suggested name **`impulse-mirror-canary`**, period 1 week |

2. GitHub → **Actions** → **Weekly Review Canary** → **Run workflow**.
3. Read the run: it must **pass and report zero skipped tests** (the
   workflow now fails if anything skipped — a skip is how it lied before).

Before the pilot route finally closes, the canary needs to move to the paid
route or be retired — write that down as a followup, don't let it rot red.

- [ ] `PILOT_MODE=true` set explicitly in production Railway (temporary)
- [ ] All three GitHub secrets present
- [ ] One manual canary run: green, zero skips
- [ ] healthchecks.io check created and pinged
- [ ] Followup filed: move canary off the pilot route before removing PILOT_MODE

---

## Step 7 — Run the local harnesses (proves the repo half, needs nothing)

These stand up a throwaway Postgres, the **real** desk code, a fake
OpenRouter, and the real app in a Simulator. Ten minutes each.

One-time prerequisites:

```bash
brew install postgresql@14 pnpm
```

(and a Simulator named "iPhone 17" — override with `SIM_NAME=...` if yours
differs).

```bash
scripts/verify-weekly-review.sh
```

```bash
scripts/verify-paid-loop.sh
```

Ports used: Postgres `55434`, desk `4544`, fake AI `4545`. The paid-loop
script asserts, among seven things: exactly one key minted per purchase, the
review written by the **model** (never the template), the payment-free route
really closed, and the desk log free of secrets and user words.

- [ ] Both scripts pass from a clean checkout

---

## ✅ PASS 1 DONE WHEN

- [ ] Production boot log: `openrouter management key accepted`
- [ ] `APP_APPLE_ID` set; desk boots
- [ ] Subscription product exists, ids match everywhere
- [ ] Production notification URL set; API credentials proven via sandbox
      (production TEST delivery is a post-launch check — see Step 5)
- [ ] Canary green with zero skips; dead-man's switch alive
- [ ] Both local harnesses pass

At this point a real App Store purchase would verify, mint, and generate.
You just can't *rehearse* one safely yet — that's Pass 2.

---
---

# PASS 2 — SANDBOX / STAGING

The goal: a world where purchases are free and fake, so you can rehearse
buying, renewing, cancelling, and refunding without touching real money —
and where TestFlight testers will land.

**Why a second desk instead of a switch on the first one:** the desk builds
its Apple verifier once, at boot, from `APPLE_ENVIRONMENT`
([apple.ts:59](../server/src/apple.ts:59)) — one process, one world. And you
*want* that: sandbox purchases are free and unlimited, so a desk that
accepted them while spending the production OpenRouter balance would be a
money hole. The split is at the money and the database, not just the
verifier. [server/test/apple-certs.test.ts:70](../server/test/apple-certs.test.ts)
pins the refusal in both directions.

```
        PRODUCTION DESK                      STAGING DESK
  ┌──────────────────────────┐        ┌──────────────────────────┐
  │ APPLE_ENVIRONMENT=       │        │ APPLE_ENVIRONMENT=       │
  │   Production             │        │   Sandbox                │
  │ own Postgres             │        │ own Postgres             │
  │ own OpenRouter account   │        │ SEPARATE low-balance     │
  │   (real balance)         │        │   OpenRouter account     │
  │ real customers' ledger   │        │ testers' ledger          │
  └──────────▲───────────────┘        └──────────▲───────────────┘
             │ accepts ONLY                      │ accepts ONLY
             │ Production receipts               │ Sandbox receipts
        App Store purchases              sandbox testers, TestFlight
```

---

## Step 8 — Make a sandbox tester (a pretend customer)

1. App Store Connect → **Users and Access** → **Sandbox** tab →
   **Testers** → **＋**.
2. The email must not belong to any existing Apple Account. Gmail
   plus-addressing makes this painless:

   > Suggested email: **`developer+mirror-sandbox@example.com`**
   > (replace this placeholder with an address you control)

3. Fill the name/password/region form (pick your real region so prices look
   familiar). **Do not** sign into iCloud with this account anywhere — it's
   only ever entered when a device prompts for purchase credentials.

Useful to know: sandbox time is compressed — **1 month = 5 minutes**, and a
subscription auto-renews up to 12 times before switching off. A full
"year" of renewals takes an hour of wall-clock.

- [ ] Sandbox tester created, credentials saved somewhere safe

---

## Step 9 — Stand up the staging desk on Railway

### 9a. A second OpenRouter account first

Make a **separate** OpenRouter account (different email — the plus-address
trick works here too), put a **small** balance on it ($5), auto top-up
**off**, and create a management key:

> Suggested name: **`impulse-mirror-desk-staging`**

The low balance is deliberate: it's the blast-radius cap for everything
testers can ever do.

### 9b. The Railway environment

1. Railway → the project → environment dropdown (top of canvas) → **New
   Environment**.

   > Suggested name: **`staging`** (0044's plan names it exactly this)

2. In staging, add a **Postgres** database service (Cmd+K → "Postgres").
   Its `DATABASE_URL` is injected automatically.
3. The desk service exists in the new environment too. Open it → **Settings**
   and verify three things that fail *silently* when wrong
   ([server/README.md:273](../server/README.md)):

   | Setting | Value | The trap |
   |---|---|---|
   | Root Directory | `server/` | unset → Railpack tries to build the Xcode project and dies |
   | Watch Paths | `/server/**` | evaluated from **repo root** even with a root directory set |
   | Config-as-code path | `/server/railway.json` | must be the full repo path — a relative one is **silently ignored** |

   And never set `RAILPACK_PRUNE_DEPS=true` — the start command runs
   `pnpm migrate`, which needs the devDependency `drizzle-kit`.

4. **Variables** tab → set the full set:

   ```bash
   OPENROUTER_MANAGEMENT_KEY=sk-or-...        # from 9a — the STAGING account
   APPLE_ENVIRONMENT=Sandbox                  # ← the whole point of this desk
   APP_APPLE_ID=<same number as Step 2>       # not required for Sandbox, harmless to set
   BUNDLE_ID=com.impulsemirror
   PRODUCT_ID=com.impulsemirror.app.pro.monthly
   # after Step 3b's multi-product change, this becomes instead:
   # PRODUCT_IDS=com.impulsemirror.app.pro.monthly,com.impulsemirror.app.pro.yearly
   REVIEW_MODEL=z-ai/glm-5.2
   PROMPT_VERSION=v5
   WEEKLY_LIMIT_USD=0.05
   INTERNAL_TOKEN=<run: openssl rand -hex 32> # different from production's
   ISSUANCE_ALERT_THRESHOLD=200
   PORT=3000
   ```

5. **Settings → Networking → Generate Domain.** Railway assigns something
   like:

   > `impulse-mirror-staging.up.railway.app`

   Write it down — Steps 10 and 11 and the app both need it.

### 9c. Prove the deploy

```bash
curl -s https://<staging-domain>/healthz          # want {"ok":true}
railway logs --environment staging | grep -iE "management key|appleSignature"
```

You want `management key accepted` **and** a boot line showing
`appleSignatureVerification: true` with environment `Sandbox`.

### 9d. The watch-path smoke test (both directions)

```bash
git commit --allow-empty -m "smoke: swift-only change, desk must NOT redeploy"
git push
```

Watch Railway: **no** staging deploy should start. Then touch anything under
`server/` (add a comment), push, and confirm a deploy **does** start. This
catches the root-directory/watch-path misconfig that otherwise hides until a
real desk change silently doesn't ship.

### 9e. Write it down

[server/README.md](../server/README.md) → "Operational notes" section
currently says `Staging URL: **none deployed.**` — replace that with the real
URL and the date.

- [ ] Staging OpenRouter account: low balance, top-up off, key made
- [ ] Environment `staging` with its own Postgres
- [ ] Root dir / watch paths / config path all verified
- [ ] `/healthz` green; boot log: key accepted, Sandbox, signature ON
- [ ] Watch-path smoke passed both ways
- [ ] Staging URL recorded in server/README.md

---

## Step 10 — Fill the sandbox webhook slot

Back to the same screen as Step 4 (App Store Connect → App Information →
App Store Server Notifications), fill the slot you left blank:

| Slot | Put |
|---|---|
| **Sandbox Server URL** | `https://<staging-domain>/v1/apple-notifications` |

Then ring the doorbell exactly like Step 5b, changing one word in the
script — `Environment.PRODUCTION` → `Environment.SANDBOX` — and watch
`railway logs --environment staging` for the TEST arriving.

- [ ] Sandbox URL set, Version 2
- [ ] TEST notification delivered to staging and verified in its log

---

## Step 11 — Buy something for pretend, on a real phone

The one rehearsal nothing else can substitute for: real device, real
StoreKit, real sandbox receipt, real staging desk, real AI generation.

### 11a. Point a Debug build at staging

The app hard-codes the production desk and, in Release, ignores every
override on purpose ([ProvisionedKey.swift:39](../ImpulseMirror/Review/ProvisionedKey.swift:39)).
Debug accepts a launch argument:

1. Xcode → scheme selector → **Edit Scheme…** → **Run** → **Arguments** →
   "Arguments Passed On Launch" → add:

   ```
   -deskBaseURL https://<staging-domain>
   ```

2. Build & run on your **physical iPhone** (sandbox StoreKit behaves most
   honestly on a real device).

### 11b. Sign the device into the sandbox account

iPhone **Settings → Developer → Sandbox Apple Account** (near the bottom;
the Developer menu exists once Xcode has run anything on the device) → sign
in with Step 8's tester. This does *not* touch your real Apple ID.

### 11c. Buy

In the app, reach the paywall and purchase. The confirmation sheet will say
**[Environment: Sandbox]** — that's how you know no real card is involved.

### 11d. Verify the whole chain

```bash
railway logs --environment staging | grep -iE "issued|/v1/key|minted"
```

Then confirm, in order:

- [ ] Desk log: one `/v1/key` 200, one `issued` audit event
- [ ] **Exactly one** key minted (check the staging OpenRouter account's
      key list — one new key)
- [ ] The app shows a written review, and Settings → Diagnostics → *Weekly
      review attempts* shows the run with a **model** writer, not `template`
- [ ] One local notification: **"Your week is ready"**
- [ ] Record the date + result in server/README.md "Operational notes" —
      the doc reserves a line for exactly this

---

## Step 12 — The renewal drill (a month passes in five minutes)

Sandbox's compressed clock makes the scary lifecycle stuff cheap to
rehearse. While still signed in as the tester:

1. **Renewal:** just wait ~5 minutes after Step 11's purchase — the
   subscription renews itself. After the desk's *next* issuance (the app
   re-provisions when its key ages), expect in the staging ledger:
   - a `rotated` audit row
   - **still one** ledger row for this subscriber
   - the **prior key still answering** (kept on purpose; it ages out inside
     the 3-day overlap)

   > Two expiries live in one row and mean different things:
   > `entitlements.expires_at` is the **subscription's**; the key's own ten
   > days are the credential's. Conflating them would prune every healthy
   > subscriber a week after issuance.

2. **Cancellation:** on the phone, Settings → Developer → Sandbox Apple
   Account → **Manage** → cancel the subscription. Because Step 10 is done,
   Apple POSTs staging an `EXPIRED` within minutes and the desk deletes the
   key. Watch:

   ```bash
   railway logs --environment staging | grep -i "apple-notification"
   ```

3. **The lapsed app:** with the key gone, the next review window must
   produce a **failed week and never a template** — visible in Diagnostics.

- [ ] `rotated` audit row; one ledger row; old key overlaps
- [ ] Cancellation notification arrives; key deleted at once
- [ ] Lapsed device: week fails honestly, no template

---

## Step 13 — Fix the TestFlight gap (one small code change)

Now that staging exists, there's a real hole to close before any beta:

```
  TestFlight build  =  Release build      →  talks to PRODUCTION desk
  TestFlight purchase = SANDBOX receipt   →  production desk REFUSES it
                                             (the signed environment check)
  result: tester pays pretend money, gets no key, no review, ever
```

Release ignores `-deskBaseURL` *by design* — a shipping build must not be
steerable to another server by anything external. The clean fix keeps that
property: choose the desk from the **transaction's own environment**, which
Apple signs:

```swift
// ProvisionedKey.deskBaseURL — dispatch on Apple's signed environment,
// not on anything an attacker (or a tester) can set.
if transactionEnvironment == .sandbox {
    return URL(string: "https://<staging-domain>")!     // TestFlight, dev
}
return URL(string: "https://attention-mirror-production.up.railway.app")!
```

(StoreKit 2 exposes this as `Transaction.environment` /
`AppStore.Environment`; thread it through `Entitlement` to the resolver.)

Also know before planning a beta: since December 2024 TestFlight
subscriptions renew only **once every 24 hours, max 6 per week** — TestFlight
is a release-shape smoke test, not an iteration loop. Iterate in sandbox
(5-minute months) and StoreKit Test (instant) instead.

- [ ] Desk-selection-by-transaction-environment implemented + tested
- [ ] One TestFlight install verified end-to-end against staging

---

## ✅ PASS 2 DONE WHEN

- [ ] Sandbox tester exists
- [ ] Staging desk: healthy, Sandbox, own Postgres, own low-balance AI account
- [ ] Sandbox webhook set + TEST-proven
- [ ] One real-device sandbox purchase → key → model-written review → notification
- [ ] Renewal, cancellation, and lapse all rehearsed and behaving
- [ ] TestFlight desk-selection fixed

---
---

# PASS 3 — THE PRO BETA (0075): test payments IN production, quietly

> **0086 — THE FREE LAUNCH SHIPS WITH THIS PASS PARKED.** The committed
> `PRO_BETA_CODE_HASH` is now **blank**: the public build is not offered the
> beta at all — no code-entry row renders (`ProBeta.isOffered`), no code
> opens it, and the app carries no visible trace of payments or the weekly
> review. Consequences for this pass:
>
> - **Notes for Review need NO disclosure of the beta** for the free release
>   (new features still have to be described there, 2.3.1(a)). Guideline
>   2.3.1 targets *undisclosed dormant features a reviewer could activate*;
>   a blank-hash build has no activation path at all — the paid loop is
>   compiled-but-unreachable, the same sanctioned shape as the parked
>   Safari extension (0066). Submit no IAPs with the free version and keep
>   reviews/Pro out of the metadata.
> - **Running this pass requires an INTERNAL build**: set
>   `PRO_BETA_CODE_HASH` in your `Signing.local.xcconfig` (the shared code
>   and its hash sit in a comment in `Signing.xcconfig`), regenerate, and
>   archive. Remove it again before any public archive — the local file
>   wins.
> - **Re-offering the beta publicly** = restoring the hash on the committed
>   line, at which point Steps 14–18 below apply exactly as written,
>   including the Notes-for-Review disclosure.

## Step 14 — The code, and where it lives

1. The access code lives in plain text in a comment in `Signing.xcconfig`,
   next to the (blank since 0086) `PRO_BETA_CODE_HASH` — decided 2026-08-22:
   the repo is private, the code is a developer convenience, and only the
   hash reaches the built product. To rotate it, replace the code in that
   comment and regenerate the hash:

   ```
   printf 'com.impulsemirror.probeta.v1%s' "$CODE" | shasum -a 256 | cut -d' ' -f1
   PRO_BETA_CODE_HASH = <that output>
   ```

   Since 0086 the hash you archive a *beta* with goes in your
   `Signing.local.xcconfig` (the local file wins); a public archive must
   carry the committed blank — check for a lingering local hash before any
   release archive, because it silently ships the code-entry row.
2. Regenerate (`./scripts/gen.sh`) before archiving. A beta archive's
   Info.plist must carry `ProBetaCodeHash`, or that build is permanently
   locked; a free-release archive must carry it blank.

## Step 15 — Notes for Review (guideline 2.3.1 — this is what makes it legal)

**While the committed hash is blank (0086): say nothing about the beta.**
What the update adds still belongs in the notes, feature by feature: 2.3.1(a)
rejects general descriptions, and 0094 has the text for its own features. There
is no beta to disclose — the reviewer's build contains no reachable beta, no
purchasable product, and no code that opens anything. Disclosure without an
activation path would only invite questions about a feature the build
cannot show.

**When the beta is offered again** (hash restored on the committed line),
paste into App Store Connect → version → **Notes for Review**, with the
real code:

> Weekly Review (an AI-written summary) and its auto-renewable subscription
> are in a closed beta behind an access code while we verify the purchase
> flow end to end. To review them: Settings → Pro beta → enter code
> `<CODE>`. The Subscription section, the paywall (Home → the weekly review
> card), and the developer diagnostics then appear. The subscription products
> are live and purchasable in sandbox. All other app functionality is fully
> available without the code.

Undisclosed dormant features *behind a working gate* are a 2.3.1 rejection
(or a later removal); a disclosed gate with working credentials is the
sanctioned shape. The code (`<CODE>` above, and in Step 18) is the one in
`Signing.xcconfig`'s comment. Do not put it anywhere PUBLIC — the private
repo, the review notes, and the TestFlight tester notes only.

## Step 16 — The first production purchase, without paying list price

ASC → your app → Monetization → **Offer Codes** → one-time-use codes, free
for 1 month, on the monthly product. Redeem on the phone via
App Store → account → Redeem, or:
`https://apps.apple.com/redeem?ctx=offercodes&id=<APP_APPLE_ID>&code=<OFFER_CODE>`

An offer-code redemption is a real `.production` transaction: the desk's
signed-environment check passes, a real key mints, and — note — the
Subscription section appears **without the beta code** (entitlement overrides
the lock, deliberately, per 3.1.1).

## Step 17 — The first production week, verified

- [ ] App Store build installed (not TestFlight — Step 13's gap means a
      TestFlight *purchase* still cannot mint against production)
- [ ] Settings → Pro beta → code accepted; Developer section shows the Build
      row with the release tag's branch @ hash (the stamp runs in Release
      since 0075)
- [ ] Offer code redeemed → Subscription section shows the plan
- [ ] "Write this week now" (or wait for Sunday) → a model-written review,
      `Written by` a model id, not `template`
- [ ] Desk ledger: one `entitlements` row (issued) and one receipt for that
      week; `pilotRenewalsToday` unaffected
- [ ] A second, code-less install (a friend's phone): no Subscription
      section, no invite, no "Last weekly review", and — check the desk
      logs — **no requests from that device at all across a Sunday**

## Step 18 — Telling the testers

TestFlight "What to Test" copy, when a beta build goes out:

> This build ships with weekly reviews and subscriptions hidden — the app
> starts locked for everyone, including you. To join the Pro beta: Settings →
> Pro beta → enter the code from this note: `<CODE>`. Purchases in TestFlight
> use sandbox money (you will not be charged). Note: TestFlight purchases
> can't reach the production review server yet (known gap), so buy on
> TestFlight only to test the *flow*, not the Sunday review.

## ✅ PASS 3 DONE WHEN

- [ ] The beta archive carries a `ProBetaCodeHash` (0086: set in
      `Signing.local.xcconfig` for internal builds; the committed line stays
      blank until the beta is offered publicly)
- [ ] Notes for Review carry the code (only once the beta is offered — while
      the committed hash is blank there is nothing to disclose, per Step 15)
- [ ] One offer-code production purchase → key → model-written week → receipt
- [ ] One code-less device verified silent
- [ ] Decision recorded for the open-the-gate release: remove the gate reads,
      or keep the section as a plain "Developer" unlock

---
---

# Appendix A — Every blank you'll fill in, and where its value comes from

| Blank | Suggested / actual value | Where it comes from |
|---|---|---|
| Production desk URL | `https://attention-mirror-production.up.railway.app` | already deployed |
| Staging desk URL | `impulse-mirror-staging.up.railway.app` (or whatever Railway assigns) | Step 9b, Generate Domain |
| `APP_APPLE_ID` | ~10-digit number | ASC → App Information → "Apple ID" |
| `BUNDLE_ID` | `com.impulsemirror` | fixed, in `.env.example` |
| `PRODUCT_ID` (monthly) | `com.impulsemirror.app.pro.monthly` | you create it in Step 3; must match `.env.example` + `Products.storekit` |
| Product ID (yearly) | `com.impulsemirror.app.pro.yearly` | Step 3c; needs Step 3b's code change first |
| Prices | $1.99/mo · $14.99/yr (decided 2026-08-10) | Step 3a's margin + competitor tables |
| Subscription group name | `Impulse Mirror Pro` | your choice, internal; ONE group holds both products |
| Subscription reference names | `Pro Monthly` / `Pro Yearly` | your choice, internal |
| OpenRouter mgmt key (prod) | `impulse-mirror-desk-production` | openrouter.ai → Settings → Management Keys |
| OpenRouter mgmt key (staging) | `impulse-mirror-desk-staging` | second account, Step 9a |
| `INTERNAL_TOKEN` | output of `openssl rand -hex 32` | you mint it; different per environment |
| `PILOT_TOKEN` | ≥16 chars, `openssl rand -hex 16` | matches GitHub secret `AM_PILOT_TOKEN` |
| `PRO_BETA_CODE_HASH` | 64 hex chars — `printf 'com.impulsemirror.probeta.v1%s' "$CODE" \| shasum -a 256` | Step 14; committed in `Signing.xcconfig` beside the plain-text code (since 2026-08-22); beware a stale local override |
| ASC API Issuer ID | a UUID | ASC → Users and Access → Integrations → In-App Purchase |
| ASC API Key ID + `.p8` | 10 chars + one-time download | same page, key `impulse-mirror-server-api` |
| Sandbox tester | `developer+mirror-sandbox@example.com` | Step 8 |
| Dead-man's switch | healthchecks.io check `impulse-mirror-canary` | Step 6 |
| Local harness ports | Postgres `55434`, desk `4544`, fake AI `4545` | `scripts/lib/harness.sh` (`PGPORT`/`DESK_PORT`/`FAKE_PORT`) |
| Xcode paid-loop test env | `AM_PAID_LOOP=1`, `AM_DESK_BASE_URL=http://localhost:4544`, `AM_OPENROUTER_BASE_URL=http://localhost:4545/api/v1` | scheme → Test → Arguments → Environment Variables |

# Appendix B — App Store Connect: where everything lives

```
appstoreconnect.apple.com
├── Apps → Impulse Mirror
│   ├── App Information
│   │   ├── "Apple ID" (the number)                → Step 2
│   │   └── App Store Server Notifications
│   │       ├── Production Server URL             → Step 4
│   │       └── Sandbox Server URL                → Step 10
│   └── Monetization → Subscriptions
│       └── group "Impulse Mirror Pro"          → Step 3
│           ├── "Pro Monthly"  $1.99
│           └── "Pro Yearly"   $14.99  (same level → crossgrade)
└── Users and Access
    ├── Sandbox → Testers                         → Step 8
    └── Integrations → In-App Purchase
        └── key "impulse-mirror-server-api"     → Step 5a
```

# Appendix C — Stale docs to fix as you go

- **[docs/WEEKLY_REVIEW_RUNBOOK.md:10](WEEKLY_REVIEW_RUNBOOK.md)** claims
  `ReviewSchedule.active` is `.twiceDaily`; the code has been back on
  `.weekly` since 0061
  ([ReviewSchedule.swift:50](../ImpulseMirror/Wrapped/ReviewSchedule.swift:50)).
- **[server/README.md:329](../server/README.md)** — the 2026-07-28
  management-key warning; update it in Step 1e.
- **CI never compiles Release** — every `#if DEBUG` gate from 0066 is
  unverified by CI. Build Release by hand once before submitting to the
  App Store.

# Appendix D — What's deliberately NOT in this runbook

- **The soak** (two real Sundays, two devices, measuring whether background
  pre-warm wins) — protocol and decision gate in
  [WEEKLY_REVIEW_RUNBOOK.md:234](WEEKLY_REVIEW_RUNBOOK.md). Start it
  whenever; it runs on calendar time, not effort.
- **The Xcode-only purchase tests** (`PaidLoopTests`, Cmd+U with the paid
  harness running) — covered in that suite's own doc comment.
- **The failure drills** (cap-hit → template fallback, prune, Postgres
  outage, PITR restore) — server/README.md "Remaining setup" item 7.
