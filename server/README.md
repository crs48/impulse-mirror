# Entitlement desk

The production AI-access server for Attention Mirror. It verifies a StoreKit 2
subscription proof and mints a per-install OpenRouter key capped at pennies per
week; the weekly review then flows **device → OpenRouter directly**. This
server never sees review content. Designed in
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

## Deployment (Railway)

Two environments from `main`, differing only in variables:

- **staging** — `APPLE_ENVIRONMENT=Sandbox`, its own Postgres, a management
  key on a **low-balance** OpenRouter account. TestFlight/dev purchases
  verify here.
- **production** — `APPLE_ENVIRONMENT=Production`, its own Postgres and
  management key.

Service settings (both): root directory `server/`, watch paths `/server/**`,
**Wait for CI** on. `railway.json` pins the healthcheck and runs
`pnpm migrate && pnpm start` as the release/start command. Nixpacks detects
pnpm from `pnpm-lock.yaml`.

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

## Operational notes to fill in after setup

- [ ] Observed monthly cost (target ≤ ~$15):
- [ ] Staging URL / production URL:
- [ ] PITR restore drill date + result:
