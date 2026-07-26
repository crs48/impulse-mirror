# Entitlement Server On Railway

## Problem Statement

[0043](0043_%5B_%5D_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md) designed the
entitlement desk: verify a StoreKit 2 JWS, mint a per-install OpenRouter key
capped at pennies per week, stay out of the data path. This exploration plans
**the actual server**: a TypeScript service in this repo (monorepo), deployed
to Railway via GitHub, with a small durable store (Postgres or SQLite) that
has real backups.

## Executive Summary

**One small Node service, one managed Postgres, one workflow file. The repo
becomes a monorepo by adding `server/` — which it already almost is, since
`site/` has lived here as a deployable non-Swift artifact all along.**

The plan in one paragraph: `server/` holds a **Node 22 + TypeScript + Hono**
app (~6 files) exposing `POST /v1/key`, `POST /v1/rotate`, `GET /v1/config`,
and `GET /healthz`. Apple's **official `@apple/app-store-server-library`**
does JWS verification — and running it on real Node **dissolves 0043's
biggest open risk** (the x509-on-edge spike that made Workers uncertain;
on Railway it's just a library). **Drizzle + Railway Postgres** stores the
tiny ledger (one row per subscription, one audit table). Deployment is
Railway's native GitHub integration — root directory `server/`, watch paths
`/server/**`, **Wait for CI** enabled so a push deploys only after the
GitHub Actions checks (typecheck, tests) go green. Two Railway environments,
staging (Apple sandbox) and production, from the same branch.

Why these picks over the alternatives:

- **Railway over Workers** (revising 0043's platform, keeping its design):
  the desk's one hard dependency is Apple's verification library, which is
  built for Node. A real runtime also gives us boring cron, boring logs,
  and a managed database next door. The cost is ~$10–12/month against the
  Worker's $0 — cheap insurance against fighting a runtime.
- **Postgres over SQLite**: SQLite on Railway means a volume plus
  hand-rolled backup shipping (litestream et al). Railway's managed
  Postgres does **weekly full + daily incremental backups via pgBackRest
  with point-in-time recovery over a ~4-week window** — the user's
  "ideally with backups, of course" answered by a checkbox instead of a
  sidecar. The data is dozens of bytes per subscriber; either store is
  technically fine, so the backup story decides it.
- **Hono over Express/Fastify**: two routes need a router, zod-friendly
  types, and nothing else. Hono is tiny, TS-first, and would even port
  back to a Worker unchanged if we ever reverse the platform call.

```mermaid
flowchart LR
  subgraph repo["attention-mirror (monorepo)"]
    A["AttentionMirror/ (Swift)"]
    S["site/ (Astro → GitHub Pages)"]
    V["server/ (TS → Railway)"]
    W[".github/workflows/server-ci.yml"]
  end
  V -->|"push to main, /server/** changed"| CI["Actions: typecheck + test"]
  CI -->|"Wait for CI: green"| R["Railway build & deploy"]
  R --> P[("Railway Postgres<br/>daily incr + weekly full,<br/>PITR ~4 weeks")]
  R --> D["entitlement desk<br/>staging (sandbox) + production"]
```

## Current State In The Repository

- **The monorepo precedent exists**:
  [`site/`](../../site/astro.config.mjs) is a complete non-Swift project
  deployed by its own path-filtered workflow
  ([`deploy-site.yml`](../../.github/workflows/deploy-site.yml) triggers on
  `site/**`). `server/` follows the identical pattern with Railway as the
  target instead of Pages.
- **CI precedent exists**: `dialogue-trees.yml` already runs Swift-free
  checks; workflows in this repo are small and path-scoped. A
  `server-ci.yml` fits the house style.
- **The client half is built** (0040–0043):
  [`OpenRouterClient`](../../AttentionMirror/Review/OpenRouterClient.swift)
  + [`KeychainItem`](../../AttentionMirror/Review/KeychainItem.swift) need
  only the `ProvisionedKey` obtain/refresh flow pointed at this server's
  URL.
- **Nothing server-side exists** — no package.json outside `site/`, no
  Docker, no workflows deploying compute. This is the repo's first service.
- **What the server must do is already specified** (0043): verify JWS
  (bundle id, product id, expiry), one live key per
  `originalTransactionId`, rotate-on-reissue, weekly prune of lapsed keys,
  provisioning-velocity alarm, no PII beyond Apple's opaque transaction id,
  never touch review content.

## External Research

### Railway (verified against current docs)

- **Monorepo**: per-service **root directory** plus **watch paths**
  (gitignore-style, evaluated from repo root even when a root directory is
  set — a documented gotcha) so only `/server/**` pushes redeploy the desk
  ([monorepo docs](https://docs.railway.com/deployments/monorepo),
  [build config](https://docs.railway.com/builds/build-configuration)).
- **Wait for CI**: deployments sit in WAITING until GitHub Actions on the
  commit pass ([autodeploy docs](https://docs.railway.com/deployments/github-autodeploys)).
  This gives the "GitHub deploys from the repository" flow with tests as
  the gate and zero deploy credentials in Actions. (The alternative — the
  `railway up` CLI from an Actions job with a `RAILWAY_TOKEN` — works and
  is the fallback if we ever need explicit deploy ordering, e.g. migrations
  from CI.)
- **Postgres backups**: managed Postgres archives WAL via pgBackRest —
  **full weekly, incremental daily, last 4 fulls retained → ~4-week PITR
  window with a datetime picker restore**
  ([PITR docs](https://docs.railway.com/volumes/point-in-time-recovery),
  [backups blog](https://blog.railway.com/p/automated-postgresql-backups)).
  Volume snapshot schedules (daily/weekly/monthly) exist independently
  ([backups docs](https://docs.railway.com/volumes/backups)). Belt and
  suspenders available: S3-shipping templates for off-Railway copies.
- **Config as code**: `railway.json` in the service root pins builder,
  health check path, and restart policy.

### Apple verification on real Node

`@apple/app-store-server-library` (`SignedDataVerifier`) verifies a
device-obtained `jwsRepresentation` **offline**: x5c chain to Apple's root
CAs (bundled into the repo — 4 certs downloaded from Apple's PKI page),
environment (Sandbox/Production), bundle id, and decodes `expiresDate` /
`productId` / `originalTransactionId`
([library docs](https://apple.github.io/app-store-server-library-node/classes/SignedDataVerifier.html)).
Online checks (App Store Server API with an ES256 JWT) remain available for
revocation-grade freshness, which lazy re-verification makes unnecessary at
issuance frequency.

### OpenRouter (from 0043, unchanged)

Provisioning API under a management key: create/list/delete keys with
per-key `limit` and `limit_reset: "weekly"`. The desk holds the management
key as a Railway secret; it is the only secret that matters.

## Key Findings

1. **Railway erases 0043's one technical unknown.** The Apple library is
   Node-native; the Workers spike is simply no longer on the critical path.
   That alone justifies the platform switch for a solo operator.
2. **The database is a ledger, not a datastore.** One row per subscription
   (`original_transaction_id`, `key_hash`, `product_id`, `expires_at`,
   timestamps) plus an append-only audit table. At 10K subscribers this is
   a few MB — the choice of Postgres is about *operations* (managed
   backups, PITR), not capacity.
3. **Two Apple environments force two service environments.** Sandbox JWS
   verifies only against `Environment.SANDBOX`; TestFlight/dev builds need
   a staging desk. Railway environments (same repo, different env vars:
   `APPLE_ENVIRONMENT`, separate DB, separate management key with a small
   account balance) map one-to-one.
4. **Deploy gating belongs to Wait for CI, not to Actions credentials.**
   The workflow runs typecheck + vitest; Railway deploys only green
   commits; no `RAILWAY_TOKEN` lives in GitHub. Fewer secrets, same
   guarantee. Migrations run as the service's release phase
   (`drizzle-kit migrate` in the start command) — acceptable at this
   schema's size.
5. **The cron can live in-process.** The desk is an always-on service
   (Railway hobby doesn't idle it); a `node-cron` daily prune (delete
   OpenRouter keys whose ledger row lapsed >7 days ago, mark audit) avoids
   a second service. A manual `POST /internal/prune` (management-key-authed)
   covers "run it now".
6. **The blast-radius math from 0043 carries over unchanged** — the server
   adds no new trust: compromise of the box exposes the management key,
   whose damage ceiling is the account balance; review content never
   transits; the ledger contains nothing personal.

## Options And Tradeoffs

### Platform (revisiting 0043 with the user's constraints)

| | Cloudflare Worker | **Railway service** | Fly.io / Render |
|---|---|---|---|
| Apple JWS library | ⚠️ spike (edge x509) | **native** | native |
| DB + backups | D1 (young) / external | **managed PG, PITR** | managed PG (varies) |
| Monorepo GitHub deploy | wrangler action | **native, watch paths, Wait for CI** | similar |
| Cost | ~$0 | ~$10–12/mo | ~$5–15/mo |
| Cron | Worker cron | in-process or service cron | similar |
| Verdict | fallback | **build** | no edge over Railway here |

### Database

| | **Railway Postgres** | SQLite + volume | SQLite + litestream→S3 |
|---|---|---|---|
| Backups | **managed: daily incr, weekly full, PITR ~4wk** | manual volume snapshots | good, but a sidecar to own |
| Ops surface | connection string | volume + file locking | + S3 bucket + creds |
| Fit for ~KB of ledger | overkill in capacity, right in ops | fine | fine |
| Verdict | **yes** | no (backup story) | only if leaving Railway PG |

### Framework and libraries

| Concern | Pick | Why |
|---|---|---|
| HTTP | **Hono** | 2 routes; tiny, TS-first, portable back to Workers if 0043's platform call ever reverses |
| Validation | **zod** | request bodies + env parsing, one idiom |
| DB access | **Drizzle + drizzle-kit** | SQL-shaped, no codegen daemon, migrations as files |
| Logging | **pino** | structured JSON into Railway logs; no PII fields by construction |
| Apple | **@apple/app-store-server-library** | official, offline verify |
| Tests | **vitest** | fixture JWS (self-signed chain via the library's test utilities) + route tests |

### Deploy trigger

| | **Railway GitHub integration + Wait for CI** | Actions runs `railway up` |
|---|---|---|
| Secrets in GitHub | **none** | RAILWAY_TOKEN |
| Test gating | Wait for CI | job ordering |
| Explicit migration step in pipeline | no (release-phase instead) | possible |
| Verdict | **start here** | adopt only if release-phase migrations outgrow us |

## Recommendation

Build `server/` with this exact shape:

```
server/
  package.json            # node 22, type: module, packageManager: pnpm@9
  pnpm-lock.yaml          # railpack detects pnpm from this automatically
  tsconfig.json
  railway.json            # healthcheck /healthz, restart on failure
  drizzle.config.ts
  drizzle/                # generated SQL migrations, committed
  certs/AppleRootCA-*.cer # Apple PKI roots, committed
  src/
    index.ts              # Hono app + node-cron prune
    env.ts                # zod-validated process.env
    apple.ts              # SignedDataVerifier wrapper
    openrouter.ts         # provisioning API client
    db.ts                 # drizzle schema + queries
    routes/key.ts         # POST /v1/key, POST /v1/rotate
    routes/config.ts      # GET /v1/config
```

- **Endpoints** (0043 semantics, unchanged): `POST /v1/key` { jws } →
  verify → upsert ledger → rotate-provision capped key
  (`limit_reset: "weekly"`) → `{ key, model }`. `POST /v1/rotate` alias.
  `GET /v1/config` → `{ model, promptVersion }` (the no-release model swap
  from 0038, now server-side). `GET /healthz` → DB ping.
- **Environments**: `staging` (Apple sandbox, its own PG + low-balance
  management key) and `production`. Both auto-deploy `main`; watch paths
  `/server/**`.
- **CI**: `.github/workflows/server-ci.yml` — path-filtered to
  `server/**`: install, typecheck, vitest. Railway's Wait for CI makes it
  the deploy gate.
- **Backups**: rely on managed PITR; revisit S3-shipping only if the
  ledger ever grows teeth.
- **Alarming, right-sized**: a daily summary log line (issuances, rotations,
  prunes) plus a Discord/ntfy webhook when issuance velocity exceeds N/day
  or `/healthz` fails (Railway's own alerting covers deploys).

```mermaid
sequenceDiagram
  participant Dev as push to main
  participant GH as Actions (server-ci)
  participant RW as Railway
  participant PG as Postgres
  Dev->>GH: /server/** changed
  GH->>GH: typecheck + vitest
  RW-->>RW: deployment WAITING (Wait for CI)
  GH-->>RW: checks green
  RW->>RW: build (railpack), release: drizzle-kit migrate
  RW->>PG: migrations
  RW->>RW: healthcheck /healthz → live
```

## Example Code

**The whole route, essentially** (`src/routes/key.ts`):

```ts
// POST /v1/key — the entitlement desk (0043/0044). Sees subscription
// proofs, never review content. One live key per subscription.
key.post("/v1/key", async (c) => {
  const { jws } = bodySchema.parse(await c.req.json());

  const txn = await verifyTransaction(jws);           // apple.ts: offline chain verify
  if (!txn || txn.expiresDate < Date.now() || txn.productId !== env.PRODUCT_ID) {
    return c.json({ error: "not_entitled" }, 403);
  }

  const prior = await ledger.find(txn.originalTransactionId);
  if (prior?.keyHash) await openrouter.deleteKey(prior.keyHash);   // rotate-on-reissue

  const minted = await openrouter.createKey({
    name: `am-${txn.originalTransactionId}`,
    limit: env.WEEKLY_LIMIT_USD,                      // ~3 generations of headroom
    limit_reset: "weekly",
  });

  await ledger.upsert({
    originalTransactionId: txn.originalTransactionId,
    keyHash: minted.hash,
    productId: txn.productId,
    expiresAt: new Date(txn.expiresDate),
  });
  await audit("issued", txn.originalTransactionId);

  return c.json({ key: minted.key, model: env.REVIEW_MODEL });
});
```

**The ledger** (`src/db.ts`):

```ts
// Dozens of bytes per subscriber; Postgres for its backups, not its size.
export const entitlements = pgTable("entitlements", {
  originalTransactionId: text("original_transaction_id").primaryKey(),
  keyHash: text("key_hash"),
  productId: text("product_id").notNull(),
  expiresAt: timestamp("expires_at").notNull(),
  issuedAt: timestamp("issued_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const auditEvents = pgTable("audit_events", {
  id: serial("id").primaryKey(),
  kind: text("kind").notNull(),        // issued | rotated | pruned | refused
  originalTransactionId: text("original_transaction_id").notNull(),
  at: timestamp("at").notNull().defaultNow(),
});
```

**Apple wrapper** (`src/apple.ts`):

```ts
// Offline verification on real Node: the 0043 Workers spike, dissolved.
const verifier = new SignedDataVerifier(
  appleRootCAs,                        // certs/ loaded at boot
  false,                               // no online checks at issuance
  env.APPLE_ENVIRONMENT,               // Sandbox on staging, Production on prod
  env.BUNDLE_ID,
);
export const verifyTransaction = (jws: string) =>
  verifier.verifyAndDecodeTransaction(jws).catch(() => null);
```

**CI** (`.github/workflows/server-ci.yml`):

```yaml
name: Server CI
on:
  push: { branches: [main], paths: ["server/**"] }
  pull_request: { paths: ["server/**"] }
jobs:
  check:
    runs-on: ubuntu-latest
    defaults: { run: { working-directory: server } }
    steps:
      - uses: actions/checkout@v4
      - uses: pnpm/action-setup@v4
        with: { package_json_file: server/package.json }   # no root package.json
      - uses: actions/setup-node@v4
        with: { node-version: 22, cache: pnpm, cache-dependency-path: server/pnpm-lock.yaml }
      - run: pnpm install --frozen-lockfile
      - run: pnpm typecheck
      - run: pnpm test
```

**`railway.json`**:

```json
{
  "build": { "builder": "RAILPACK" },
  "deploy": {
    "startCommand": "pnpm migrate && pnpm start",
    "healthcheckPath": "/healthz",
    "restartPolicyType": "ON_FAILURE"
  }
}
```

## Risks And Open Questions

- **Sandbox coverage is the real test surface.** JWS fixtures verify the
  plumbing, but only a sandbox purchase from a TestFlight build proves the
  whole loop. Staging must exist before the first external tester.
- **Release-phase migrations block deploys on failure** — that's the
  point, but it means a bad migration holds the desk down. Mitigation: the
  desk being down never blocks existing subscribers (0043 finding 4);
  migrations at this schema size are near-trivial.
- **Railway pricing drift.** Hobby-tier economics are assumed (~$10–12/mo
  total). ⚠️ Verify the current plan floor + PG pricing at setup; the
  design ports to Fly/Render without change if that ever sours.
- **Apple root CA rotation.** The bundled certs expire on Apple's schedule
  (years); a test asserting cert validity dates > 6 months out turns
  silent future breakage into a loud CI failure.
- **The management key on a long-lived box** is a fatter target than in a
  Worker secret store — same ceiling as before (account balance,
  auto-top-up off), plus Railway secrets are env-scoped and the staging
  key's balance is pocket change.
- **Monorepo watch-path gotcha**: patterns evaluate from repo root even
  with a root directory set — misconfigure and either every Swift commit
  redeploys the desk or no server commit does. One deliberate test push of
  each kind at setup.
- **Open: preview environments?** Railway can spin PR environments; for a
  two-route service, probably ceremony. Skip until a second contributor
  exists.
- **Open: does `GET /v1/config` need auth?** It leaks only a model id and
  prompt version string. Leave it public and cacheable; revisit if it ever
  carries more.

## Implementation Checklist

**Scaffold (`server/`)**
- [x] `package.json` (Node 22, ESM, `packageManager: pnpm@9`) + `pnpm-lock.yaml` + `tsconfig` + Hono + zod + pino + drizzle + vitest
- [x] `env.ts`: zod-validated env (`DATABASE_URL`, `OPENROUTER_MANAGEMENT_KEY`, `APPLE_ENVIRONMENT`, `BUNDLE_ID`, `PRODUCT_ID`, `REVIEW_MODEL`, `WEEKLY_LIMIT_USD`, `ALERT_WEBHOOK?`)
- [x] Apple root CAs downloaded, committed to `certs/`, loaded at boot; CI test on cert expiry margin
- [x] `apple.ts` wrapper (offline verify, sandbox/production by env)
- [x] `openrouter.ts` provisioning client (create/delete/list, weekly limit)
- [x] Drizzle schema (`entitlements`, `audit_events`) + first migration committed
- [x] Routes: `POST /v1/key` (verify → rotate → mint → ledger → audit), `POST /v1/rotate`, `GET /v1/config`, `GET /healthz`
- [x] In-process daily prune (node-cron) + authed `POST /internal/prune`
- [x] Daily summary log + issuance-velocity webhook alert
- [x] Vitest: route tests with fixture JWS (self-signed chain), ledger rotation, prune logic; no-PII log assertion

**Deploy**
- [x] `.github/workflows/server-ci.yml` (path-filtered typecheck + test)
- [ ] Railway project: `staging` (Apple sandbox, own PG, low-balance management key) + `production`
- [ ] Service config: root directory `server/`, watch paths `/server/**`, config-as-code path `/server/railway.json` (not relative to the root directory), Wait for CI on, `railway.json` committed
- [x] Verify PG backup/PITR visible in dashboard; note restore procedure in `server/README.md`
- [ ] Watch-path smoke: one Swift-only push (no deploy), one server push (deploy)

**App wiring (0043 Move 3, now with a URL)**
- [x] `ProvisionedKey.obtain/refresh` pointed at the desk (staging for DEBUG/TestFlight, production for release)
- [ ] End-to-end: sandbox purchase → key → direct OpenRouter generation → template fallback on 401

## Validation Checklist

- [ ] CI green on a `server/**` PR; Railway deployment WAITING until checks pass, then live
- [ ] Staging: sandbox-purchase JWS → 200 + working capped key; expired/garbage JWS → 403; wrong product → 403
- [ ] Re-issuance rotates: old key 401s at OpenRouter, new key works, audit shows `rotated`
- [ ] Key visible in OpenRouter dashboard with weekly limit; hits cap → OpenRouter refuses → app falls to template
- [ ] Prune removes a lapsed ledger row's key; audit shows `pruned`
- [ ] `/healthz` fails when PG is paused (alert fires); desk downtime does not block an already-keyed device's Sunday review
- [ ] PITR restore drill on staging: restore to a pre-issuance timestamp, confirm ledger state matches
- [x] Logs contain no JWS bodies, no keys, nothing beyond `originalTransactionId` (inspect)
- [ ] Monthly cost observed ≤ ~$15; recorded in `server/README.md`

## References

- [0043 — Production AI Access And Entitlement](0043_%5B_%5D_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md) — the design this deploys
- [Railway — monorepo](https://docs.railway.com/deployments/monorepo) · [GitHub autodeploys / Wait for CI](https://docs.railway.com/deployments/github-autodeploys) · [build config](https://docs.railway.com/builds/build-configuration) · [Postgres PITR](https://docs.railway.com/volumes/point-in-time-recovery) · [automated Postgres backups](https://blog.railway.com/p/automated-postgresql-backups) · [volume backups](https://docs.railway.com/volumes/backups) · [CLI deploys](https://docs.railway.com/cli/deploying)
- [Apple — App Store Server Library (Node)](https://apple.github.io/app-store-server-library-node/classes/SignedDataVerifier.html)
- [OpenRouter — provisioning API](https://openrouter.ai/docs/features/provisioning-api-keys)
