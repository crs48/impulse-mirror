# Entitlement desk + research corpus

Attention Mirror's server does exactly two things (the same two privacy.md
promises). One: verify a StoreKit 2 subscription proof and mint a per-install
OpenRouter key capped at pennies per week; the weekly review then flows
**device → OpenRouter directly**, so this server never sees review content.
Two: receive the opt-in anonymous weekly research tally (app × hour × reaches,
wire schema 2, no identifier of any kind). Designed in
[0043](../docs/explorations/0043_%5B_%5D_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md)
and [0044](../docs/explorations/0044_%5B_%5D_ENTITLEMENT_SERVER_ON_RAILWAY.md).

## Stack

Node 22 · TypeScript · [Hono](https://hono.dev) · [Drizzle](https://orm.drizzle.team)
+ Postgres · [pino](https://getpino.io) · pnpm. Apple JWS verification via the
official `@apple/app-store-server-library` (offline).

## Routes

| Route | Purpose |
|---|---|
| `POST /v1/key` | JWS in → verify → rotate any prior key → mint capped weekly key → `{ key, model }` |
| `POST /v1/contribute` | The anonymous weekly research tally (schema 2: app × hour × reaches); strict zod, rate-limited, k-anonymity publish gate in SQL |
| `POST /v1/rotate` | Alias of `/v1/key` (issuance always rotates) |
| `GET /v1/config` | `{ model, promptVersion }` — model/prompt swap with no App Store release |
| `GET /healthz` | DB ping; 503 if Postgres is unreachable |
| `POST /internal/prune` | Delete keys for lapsed subscriptions (needs `x-internal-token`) |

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
2. **Apple**: define the subscription product in App Store Connect; create a
   sandbox tester. Note the product id → `PRODUCT_ID`.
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
- [ ] Staging URL / production URL:
- [ ] PITR restore drill date + result:
