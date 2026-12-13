# Entitlement desk + research corpus

Impulse Mirror's server does exactly two things (the same two privacy.md
promises). One: verify a StoreKit 2 subscription proof and mint a per-install
OpenRouter key capped at pennies per week; the weekly review then flows
**device → OpenRouter directly**, so this server never sees review content.
Two: receive the opt-in anonymous weekly research tally (app × hour × reaches,
wire schema 2, no identifier of any kind). Designed in
[0043](../docs/explorations/0043_%5B_%5D_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md)
and [0044](../docs/explorations/0044_%5B_%5D_ENTITLEMENT_SERVER_ON_RAILWAY.md).

## Contributor quickstart

The reflection app works without this server. Start with synthetic data and
local fake services when working on the optional weekly-review beta:

```sh
brew install postgresql@16 xcodegen
pnpm -C server install --frozen-lockfile
./scripts/gen.sh
PGBIN="$(brew --prefix postgresql@16)/bin" ./scripts/verify-weekly-review.sh
```

Run these commands from the repository root. The harness creates a throwaway
Postgres cluster, starts a fake OpenRouter and the real desk, then launches a
simulator with explicit local URLs and `-proBetaUnlocked`. It needs no upstream
credentials and cleans up its processes on exit.

For your own persistent desk, copy `server/.env.example` to an ignored local
environment file, supply your own Postgres `DATABASE_URL`, OpenRouter management
key, internal token, and Apple configuration, then export those values in your
shell before running `pnpm -C server migrate` and `pnpm -C server dev`. The dev
script does not automatically load `.env`. Keep `PILOT_MODE=false` unless you
intend to issue pilot keys. If enabling it, configure `PILOT_TOKEN`, a conservative
`PILOT_DAILY_CAP`, and provider spending limits; a client-side beta code is not
server authorization. The deployed app currently has no purchase flow.

Point a development app at **your** desk using `DESK_BASE_URL` in
`Signing.local.xcconfig` (see the example), or the Debug launch arguments
`-deskBaseURL http://localhost:3000 -proBetaUnlocked`. Run `scripts/gen.sh` after
changing signing configuration. Release endpoints require HTTPS. An iPhone's
`localhost` is the phone itself: use your own HTTPS development endpoint for
physical-device testing. `CORPUS_BASE_URL` is independent and stays empty unless
you are explicitly developing the parked research flow.

## Stack

Node 22 · TypeScript · [Hono](https://hono.dev) · [Drizzle](https://orm.drizzle.team)
+ Postgres · [pino](https://getpino.io) · pnpm. Apple JWS verification via the
official `@apple/app-store-server-library` (offline).

## Routes

| Route | Purpose |
|---|---|
| `POST /v1/key` | JWS in → verify → mint a capped ten-day key → `{ key, model, models, expiresAt }`. Refuses a re-issue inside seven days (429) |
| `POST /v1/contribute` | The anonymous weekly research tally (schema 2: app × hour × reaches); strict zod, rate-limited, k-anonymity publish gate in SQL |
| `POST /v1/receipt` | **The finish ping (0063).** Same credential as `/v1/key` (JWS, or pilot uuid) + `{ week, outcome, errorCode? }` → one row in `review_receipts`. Idempotent on `(id, week)`; 202 |
| `POST /v1/rotate` | Alias of `/v1/key` (issuance always rotates) |
| `POST /v1/pilot-key` | **Temporary (0053).** Pilot uuid in → mint the same capped key, no purchase. 404 when `PILOT_MODE` is off |
| `GET /v1/config` | `{ model, promptVersion }` — model/prompt swap with no App Store release |
| `GET /healthz` | DB ping; 503 if Postgres is unreachable |
| `POST /v1/apple-notifications` | App Store Server Notifications V2. Signature-verified; `EXPIRED` / `REFUND` / `REVOKE` / `GRACE_PERIOD_EXPIRED` delete the key at once |
| `POST /internal/prune` | Delete keys for lapsed subscriptions (needs `x-internal-token`) |

## The paid route (0061)

`/v1/key` was written in 0044 and called by nobody until 0061: the app had no
StoreKit, so it had never issued a key. Four policies 0056 taught the *pilot*
route had therefore never reached it, and all four are now shared:

| Property | Both routes |
|---|---|
| Key life | ten days, `expires_at` sent to OpenRouter — provider-enforced, so it holds even if this desk and its cron are down |
| Re-issue rule | refuses inside seven days → `429 already_issued_this_week` |
| Prior key on renewal | **kept**, ages out inside the three-day overlap |
| Grant shape | `{ key, model, models, expiresAt }` |

Two expiries live in the same row and mean different things — `entitlements.expires_at`
is the **subscription's** (what `pruneLapsed` reconciles against); the key's own
ten days are the credential's. Conflating them prunes every healthy subscriber a
week after issuance.

### `APP_APPLE_ID` — required in Production

Apple's `SignedDataVerifier` throws *from its constructor* without an
`appAppleId` when the environment is `Production`, and `index.ts` constructs it
at import time. Without this variable a production desk does not fail a request
— it **fails to boot**. `loadEnv` now says so by name. Find it in App Store
Connect → App Information → "Apple ID".

### `APPLE_ENVIRONMENT=LocalTesting` — the harness's mode, and only that

Makes `SignedDataVerifier` skip the signature so `scripts/verify-paid-loop.sh`
can hand the real `issueKey` a proof it minted itself. It is a verification
bypass and is held to four things:

1. `loadEnv` **refuses to boot** with it under `NODE_ENV=production`
2. `server-ci` greps `.env.example` and `railway.json` for it
3. it appears in the boot line (`appleSignatureVerification: false`), in a
   standalone warning, and in the daily summary
4. Apple's library still requires the payload to declare
   `environment: "LocalTesting"` — so a harness proof is **refused** by a Sandbox
   or Production desk, which `test/apple-certs.test.ts` pins in both directions

The product-id and expiry checks are untouched. Only the signature is relaxed,
which is what makes the harness a test of the real gate.

### App Store Server Notifications V2

Configure the URL per environment in App Store Connect → your app → App
Information → App Store Server Notifications, pointing at
`POST /v1/apple-notifications`. Prove it without a purchase using the App Store
Server API's `requestTestNotification()` and then `getTestNotificationStatus(token)`
— a `TEST` notification carries no transaction, so the handler verifies it,
logs it, and acts on nothing.

Why it is worth the endpoint: without it a cancellation reaches the desk only
through the daily prune's seven-day grace, against a key that lives ten days
regardless — **up to ~17 days** of generation after cancelling.

## Pilot mode (0053) — delete this section when the pilot ends

`POST /v1/pilot-key` mints the same capped OpenRouter key as `/v1/key` **without
a StoreKit purchase**, so the weekly review can be exercised end to end before
the purchase flow exists. It is a separate function and a separate route from
`issueKey` on purpose: retiring the pilot is deleting `issuePilotKey`, its
route, and this section — not surgery on the gate that will protect revenue.

```sh
curl -X POST https://attention-mirror-production.up.railway.app/v1/pilot-key \
  -H 'content-type: application/json' \
  -H 'x-pilot-token: <PILOT_TOKEN, if configured>' \
  -d '{"pilotId":"<uuid the app minted into its Keychain>"}'
# → 200 {"key":"sk-or-v1-…","model":"z-ai/glm-5.2",
#        "models":["z-ai/glm-5.2", …],
#        "expiresAt":"2026-08-03T18:00:00.000Z"}
```

| Status | Meaning |
|---|---|
| `404 not_found` | `PILOT_MODE` is off — the route is not there, rather than there and refusing |
| `403 forbidden` | `PILOT_TOKEN` is configured and the `x-pilot-token` header did not match |
| `429 rate_limited` | more than 30 requests from this caller in an hour — a DB-load brake, not the minting bound |
| `503 upstream_unavailable` | OpenRouter refused. `orStatus` says which: 401 bad management key, 402/403 account (balance / provisioning off), 429 their rate limit |
| `429 daily_cap_reached` | `PILOT_DAILY_CAP` pilot keys already minted today, across all callers |
| `429 already_issued_this_week` | this pilot id got a key less than 7 days ago; keep using it — it is valid for three more days |
| `400 bad_request` | body is not `{"pilotId": "<uuid>"}` |

**Variables** (`PILOT_*`; the same block belongs in `.env.example`):

| Variable | Default | Notes |
|---|---|---|
| `PILOT_MODE` | **`false` since 0061** | String-aware: `0/false/no/off` are false. The default flipped the day a purchase flow existed, which is the condition 0053 set. **Set `PILOT_MODE=true` explicitly for one more renewal cycle** so installs already in the pilot are not stranded; watch `pilotRenewalsToday` in the daily summary reach zero, then remove the variable |
| `PILOT_TOKEN` | unset | Optional, min 16 chars, enforced **only when set**. Not required-when-on deliberately: `loadEnv` throwing takes down `/healthz`, `/v1/key`, and the corpus route too, and a pilot secret is not worth the whole desk |
| `PILOT_DAILY_CAP` | `300` | Pilot keys mintable per day **across all callers**. In-process, so it resets on redeploy. Raised from 50 for weekly rotation: honest traffic is now ~`installs / 7` per day, and 50 would start refusing real users at ~350 installs |
| `REVIEW_MODEL_FALLBACKS` | unset | Comma-separated models to try after `REVIEW_MODEL`, in order. The grant carries the whole list; the app walks it before declaring a week lost, so a retired model id costs one renewal cycle instead of an App Store review |

### Key lifetime (0056)

A pilot key lives **ten days**, enforced by OpenRouter via `expires_at` — not by
this desk. That distinction is the point: the key dies on schedule even if the
desk, its database, and its prune cron are all down.

The desk still refuses to re-issue inside **seven days**, which leaves a
**three-day overlap** where a device can obtain its next key while the current
one still works. One unreachable Sunday therefore costs nothing; only an outage
lasting longer than the overlap costs a week's review.

```
day 0        7            10
 |-----------|------------|
 |  in use   |  renewable |  dead (provider-enforced)
 |           |  and still valid
```

Two consequences worth knowing:

- **A renewal does not delete the key in flight.** Deleting it would strand a
  device that renews successfully but fails to persist the new key — a
  locked-device Keychain write — with no working key and a desk that refuses to
  mint for a week. The old key ages out inside the overlap instead.
- **`issued_at` is now a weekly heartbeat.** Every active install renews once a
  week, so `select count(*) from entitlements where issued_at > now() -
  interval '8 days'` is "installs that woke up and tried to write a review this
  week". `pruneLapsed` stays as reconciliation only.

**What bounds the damage.** The token ships inside the app binary, so it is a
doorman, not a lock. In order of how much they actually matter:

1. the OpenRouter **account balance** with auto-top-up off — the world ceiling,
   and the only one that holds against anything
2. `PILOT_DAILY_CAP` × `WEEKLY_LIMIT_USD` — the daily exposure, ~$15 at the
   defaults, and only if an attacker reaches the cap *and* drains every key. The per-IP limiter bounds one caller and says nothing about many,
   which for an optionally-unauthenticated route is the case that matters
3. `WEEKLY_LIMIT_USD` on every minted key, enforced by OpenRouter
4. the one-key-per-pilot-per-week rule — honest-user only: a caller who mints a
   fresh uuid gets a fresh key, and nothing short of device attestation (0043's
   DeviceCheck note) changes that
5. the 30/hour per-caller limiter, and `ISSUANCE_ALERT_THRESHOLD`'s webhook

The per-caller limiter counts requests, not mints, so it is a load brake rather
than a spend bound — do not reach for it to control cost. `clientIp` reads the
leftmost `x-forwarded-for` hop, which is client-controlled in general; behind
Railway it is not (a spoofed header was verified not to change the bucket), but
that is a property of the proxy, so re-check it if the desk ever moves hosts.

**Pilot rows in the ledger.** Keyed `pilot:<uuid>` with `product_id = 'pilot'`,
so they are distinguishable from real subscriptions by primary key:

```sql
select * from entitlements where original_transaction_id like 'pilot:%';
```

Turning `PILOT_MODE` off does not revoke keys already minted — they lapse and
the prune cron reclaims them. To end the pilot immediately, delete those rows'
keys at OpenRouter and clear `key_hash`.

**One thing this changes.** "What's stored" below says the ledger holds nothing
but Apple's opaque identifier. While the pilot runs that is not quite true: it
also holds a uuid **our app minted**. Still no name, email, or device id, and
still nothing joinable to the research corpus (0052) — the app never sends the
pilot id anywhere but this route — but it is our identifier rather than Apple's,
and `privacy.md` §3 says so for the duration.

## Local development

```sh
cd server
pnpm install
cp .env.example .env         # fill in the values
pnpm migrate                 # apply migrations to DATABASE_URL
pnpm dev                     # tsx watch on :3000
pnpm typecheck && pnpm test  # what CI runs
```

## Error reporting (Sentry)

Optional and **inert without a DSN**, like the app and the site. Set
`SENTRY_DSN` (an EU-region DSN — `privacy.md` promises data stays in the EU) as a
Railway service variable, and add it to your local `.env` if you want it in dev.

Two things about the wiring that are easy to get wrong:

- **`@sentry/hono/node`, not `/cloudflare`.** The docs' copy-paste example is the
  Workers one and passes the DSN inline; the Node entry's `sentry()` accepts only
  `shouldHandleError`. Initialisation lives in `src/instrument.ts`, loaded via
  `node --import` **before** the app so the SDK can instrument modules as they
  load. `@sentry/node` is an *optional* peer of `@sentry/hono` — it is a direct
  dependency here on purpose, because without it the server crashes at boot.
- **`dataCollection` defaults are wrong for this service.** Sentry collects every
  request and response body by default, and `/v1/key` bodies carry a StoreKit JWS
  — the same credential `log.ts` redacts from logs. `src/instrument.ts` sets
  `httpBodies: []`, `userInfo: false`, no cookies, no query params, and denies
  `x-internal-token` by name. `test/instrument.test.ts` asserts all of it; treat a
  failure there as a privacy regression, not a broken test.

## Which workspace do minted keys land in?

Set `OPENROUTER_WORKSPACE_ID` to the **impulse-mirror** workspace's uuid. Absent,
OpenRouter puts every minted key in the account's *default* workspace, where this
product's budget, guardrails and usage are mixed in with everything else.

Find the id with the management key:

```bash
curl -sS -H "Authorization: Bearer $OPENROUTER_MANAGEMENT_KEY" \
  'https://openrouter.ai/api/v1/workspaces?limit=100' | jq '.data[] | {id, name}'
```

The boot line confirms it resolved — `keys will be minted in this workspace`
with the workspace's name, a warning when the variable is unset, and an alert
when the uuid matches nothing the management key can see.

## Zero data retention

Every review request the **app** sends carries `provider: {data_collection:
"deny", zdr: true}` (see `OpenRouterClient.providerPolicy`). That is where it has
to live: the desk never sees review content, so the desk cannot enforce a policy
about it — only the request carrying the digest can.

Verified to change routing rather than be ignored: the same model serves from
`Google AI Studio` unconstrained and from `Google` under those flags.

If no ZDR endpoint exists for `REVIEW_MODEL`, generation fails — and since 0056
there is no template floor beneath it, so the week is reported as failed rather
than quietly written by something else. **That is the intended trade** — do not
relax the policy to fix it, change the model (or add one to
`REVIEW_MODEL_FALLBACKS`). Worth re-checking whenever
`REVIEW_MODEL` changes, since it is a per-model property.

## Is the management key actually working?

Every boot makes one authenticated read against OpenRouter and logs the answer,
because a wrong management key is otherwise invisible: `/healthz` is green,
every route answers, and the failure appears only at the first mint.

```
openrouter management key accepted            ← good
OpenRouter rejected the management key (401)  ← also fires the alert webhook
```

It never blocks startup. A desk that refuses to boot because a third party had
a bad minute is worse than one that logs it — already-keyed devices generate
their reviews without us either way.

## Deployment (Railway)

Two environments from `main`, differing only in variables:

- **staging** — `APPLE_ENVIRONMENT=Sandbox`, its own Postgres, a management
  key on a **low-balance** OpenRouter account. TestFlight/dev purchases
  verify here.
- **production** — `APPLE_ENVIRONMENT=Production`, its own Postgres and
  management key.

Service settings (both): root directory `server/`, watch paths `/server/**`,
config-as-code path `/server/railway.json`, **Wait for CI** on. That config
path is *not* relative to the root directory — Railway needs the full repo
path or it silently ignores the file and falls back to defaults. `railway.json`
pins the healthcheck and runs `pnpm migrate && pnpm start` as the release/start
command. Railpack detects pnpm from `packageManager` and `pnpm-lock.yaml`.

If the root directory is unset, Railpack analyzes the repo root — the Xcode
project — and fails with "could not determine how to build the app."

Do **not** set `RAILPACK_PRUNE_DEPS=true`. `drizzle-kit` is a devDependency and
the start command runs `pnpm migrate`; pruning would strip it and every boot
would fail before the server ever starts.

Set the variables from `.env.example` as Railway service variables. Keep
OpenRouter **auto top-up OFF**: the account balance is the world-ceiling on
abuse.

### Backups & restore

Railway managed Postgres archives WAL via pgBackRest — weekly full, daily
incremental, ~4-week point-in-time-recovery window. To restore: the service's
**Backups** tab → PITR section → pick a timestamp → **Restore to this moment**.
The ledger is derived data (Apple + OpenRouter are the sources of truth), so a
restore that loses a few recent rows self-heals: affected devices re-provision
on their next 401.

## What's stored

A ledger, not a datastore. `entitlements` holds one row per subscription
(`original_transaction_id`, `key_hash`, `product_id`, `expires_at`, timestamps);
`audit_events` is an append-only trail (`issued` / `rotated` / `pruned` /
`refused`). Nothing personal: `original_transaction_id` is Apple's opaque,
stable identifier — no name, email, or device id, and never any review content.

## Remaining setup (needs accounts — not doable from the repo)

The code and CI are complete; these steps require Railway, OpenRouter, and
Apple Developer accounts, so an operator does them once by hand. They are the
still-unchecked items in
[0044](../docs/explorations/0044_%5B_%5D_ENTITLEMENT_SERVER_ON_RAILWAY.md).

1. **OpenRouter**: create a management key
   (openrouter.ai/settings/management-keys) for each of two accounts (a
   low-balance one for staging). Auto top-up **off**.

   > ⚠️ **Confirmed outstanding as of 2026-07-28.** Production's
   > `OPENROUTER_MANAGEMENT_KEY` is **rejected** — the first live pilot mint
   > returned `503 {"error":"upstream_unavailable","orStatus":401}`. No key can
   > be minted by `/v1/key` or `/v1/pilot-key` until this variable holds a real
   > management key, which also means the entitlement path has never completed
   > end to end. `env.ts` only checks the variable is non-empty, so the
   > `.env.example` placeholder boots a desk that looks entirely healthy. The
   > boot-time probe (below) now says so in the first seconds of every deploy.
2. **Apple**: define the subscription products in App Store Connect (one
   group, monthly + yearly at the same level); create a sandbox tester. Note
   the product ids → `PRODUCT_IDS` (comma-separated; the single-value
   `PRODUCT_ID` still works as a fallback).
3. **Railway**: new project, two environments (`staging`, `production`). Each:
   attach Postgres, set the `.env.example` variables (staging →
   `APPLE_ENVIRONMENT=Sandbox`), service **root directory** `server/`, **watch
   paths** `/server/**`, **Wait for CI** on. `railway.json` is already committed.
4. **Watch-path smoke**: push a Swift-only change (desk must NOT redeploy),
   then a `server/**` change (must redeploy). Watch-path patterns evaluate from
   repo root even with a root directory set — this catches a misconfig.
5. **Point `ProvisionedKey.deskBaseURL`** (app) at the real staging/production
   URLs once Railway assigns them.
6. **End-to-end**: sandbox purchase → `POST /v1/key` → 200 + capped key →
   direct OpenRouter generation → template fallback when the key 401s.
7. **Drills**: confirm re-issuance rotates (old key 401s, audit `rotated`);
   key hits its weekly cap → OpenRouter refuses → app falls to template; prune
   removes a lapsed key (audit `pruned`); pause Postgres → `/healthz` 503s and
   an already-keyed device still generates Sunday's review; PITR restore on
   staging to a pre-issuance timestamp.

## Operational notes to fill in after setup

- [ ] Observed monthly cost (target ≤ ~$15):
- Staging URL: **none deployed.** 0044 designed two environments and one
  exists, so a DEBUG build talks to production (see `ProvisionedKey.deskBaseURL`).
- Production URL: `https://attention-mirror-production.up.railway.app`
- [ ] PITR restore drill date + result:
