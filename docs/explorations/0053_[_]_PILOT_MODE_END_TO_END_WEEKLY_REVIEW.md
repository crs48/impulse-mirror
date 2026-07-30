# Pilot Mode: The Weekly Review End To End Without A Purchase

## Problem Statement

We want to run the whole weekly review path for real, once, on a device:

> app asks the desk for a key → desk mints a capped OpenRouter key → app calls
> OpenRouter directly with the real digest → the model's review renders in the
> wrapped carousel.

Today none of that happens. The desk is deployed and healthy, the app has a
`ProvisionedKey` client and a `provisioned` writer factory, and the two have
never spoken. The blocking link is a StoreKit 2 purchase — `POST /v1/key` wants
a signed `jwsRepresentation`, and the app contains no StoreKit code at all.

For a pilot we do not want to prove someone paid. We want **one review per
week per participant, free**, with a hard ceiling on what that can cost, and we
want the whole loop exercisable from a simulator build against the live server
at `attention-mirror-production.up.railway.app`.

This document works out what is actually missing (four links, not one), what
the cheapest reversible shape for a payment-free grant is, and how to tell — at
the end of the run — whether the model wrote the review or the offline template
quietly stood in for it.

## Executive Summary

**The server is fine. The app has never called it.** Probed live on
2026-07-28:

| Request | Response |
|---|---|
| `GET /healthz` | `200 {"ok":true}` — Postgres reachable |
| `GET /v1/config` | `200 {"model":"google/gemini-3.1-flash-lite","promptVersion":"v5"}` |
| `POST /v1/key` `{"jws":"x"}` | `403 {"error":"not_entitled"}` |

Railway, the migrations, the env validation, and Apple's offline verifier are
all up and behaving. The gaps are all on the near side:

1. **The app points at URLs that do not exist.**
   [`ProvisionedKey.deskBaseURL`](AttentionMirror/Review/ProvisionedKey.swift:18)
   returns `attention-mirror-desk-staging.up.railway.app` (DEBUG) and
   `attention-mirror-desk.up.railway.app` (release). The deployed service is
   `attention-mirror-production.up.railway.app`. There is no staging service.
2. **`ProvisionedKey.obtain` has no call sites.** A grep for `ProvisionedKey`
   outside its own file returns nothing. There is no StoreKit code anywhere in
   the app — every `StoreKit` hit in the tree is a doc comment. So even with
   the right URL there is no `jws` to send.
3. **The AI writer is never selected.**
   [`generateIfDue(ctx:now:writer:…)`](AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:111)
   defaults `writer` to `TemplateWriter()`, and all three real call sites
   ([TargetsListView:117](AttentionMirror/Targets/TargetsListView.swift:117),
   [TargetsListView:124](AttentionMirror/Targets/TargetsListView.swift:124),
   [CheckInScheduler:93](AttentionMirror/CheckIns/CheckInScheduler.swift:93))
   take the default. Nothing in the shipping path can produce a model review.
4. **The one piece that *is* ready** is
   [`OpenRouterWriter.provisioned(key:modelId:systemPrompt:)`](AttentionMirror/Review/ProvisionedKey.swift:81)
   — same client and wire format as the DEBUG lab, differing only in where the
   key came from.

**Recommendation:** add a new, flag-gated `POST /v1/pilot-key` route rather
than weakening `issueKey`. It takes a device-minted pilot id, writes the same
ledger row under a `pilot:` prefix (no migration, rotate-on-reissue and prune
come free), and mints the same capped key. Enforce "one per week" in two
places: an issuance check in the desk (cheap, honest, spoofable) and
OpenRouter's own `limit_reset: "weekly"` spend cap (the one that actually
bounds cost, and the only one an attacker cannot talk their way past). On the
app side: fix the URL, add a writer resolver, and add a DEBUG launch argument
that runs obtain → generate → present in one go.

**The sharpest trap:** `OpenRouterWriter.provisioned` does not set
`deckMode: true`, so a "successful" model run returns no card copy and
[`CardDeck.build`](AttentionMirror/Review/CardDeck.swift:123) silently fills
every slot with `TemplateWriter.deckCopy` — while `StoredReview.writer` records
the model id. The carousel would look exactly like the offline floor and claim
the model wrote it. Fix that before running the test, or the test cannot fail
visibly.

## Current State In The Repository

### The desk (deployed, complete, untouched by the app)

```
server/src/index.ts     Hono routes: /healthz, /v1/config, /v1/key, /v1/rotate,
                        /v1/contribute, /internal/prune + daily prune cron
server/src/desk.ts      issueKey(): verify → rotate → mint → ledger → audit
server/src/apple.ts     offline StoreKit 2 JWS verification (committed root CAs)
server/src/openrouter.ts  provisioning client: createKey / deleteKey
server/src/db.ts        entitlements + audit_events (Drizzle/Postgres)
server/src/env.ts       zod-validated env, fails at boot
server/src/ratelimit.ts salted in-memory fixed-window limiter (built for 0052)
server/railway.json     healthcheck + `pnpm migrate && pnpm start`
```

[`issueKey`](server/src/desk.ts:24) is the whole gate:

```ts
const entitled =
  txn != null &&
  txn.productId === deps.env.PRODUCT_ID &&
  typeof txn.expiresDate === "number" &&
  txn.expiresDate > now.getTime() &&
  typeof txn.originalTransactionId === "string";
```

Everything downstream of that check — rotate the prior key, mint at
`WEEKLY_LIMIT_USD`, upsert the ledger, write an audit row — is exactly what a
pilot grant wants. Only the proof differs.

### The app (client written, never wired)

```
AttentionMirror/Review/ProvisionedKey.swift    obtain/refresh + provisioned() factory
AttentionMirror/Review/OpenRouterClient.swift  OpenRouterWriter (.byok, lab)
AttentionMirror/Review/ReviewWriter.swift      protocol + TemplateWriter (the floor)
AttentionMirror/Review/ModelLabView.swift      DEBUG BYOK lab — the only live model path
AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift  generateIfDue / attempt / announce
AttentionMirror/Review/BackgroundReviewTask.swift      the 0050 pre-warm
AttentionMirror/Review/CardDeck.swift          model copy where present, template elsewhere
```

The coordinator's own doc comment states the situation plainly:

> Today's writer is the TemplateWriter with deck slots: deterministic, offline,
> nothing leaves the device. The AI writers slot in behind the same
> `ReviewWriter` parameter once 0043/0044's entitlement path ships.

The retry policy in [`attempt`](AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:84)
is already correct for a model writer: `belowEvidenceFloor` → `.silent`
(terminal), anything else → `.retry` until `deadlineHours` past close, then the
template floor. A pilot key that 401s therefore degrades to a template review
rather than an error screen — good product behaviour, bad test ergonomics
(see Key Findings).

### What the two prior explorations already decided

[0043](docs/explorations/0043_%5B_%5D_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md)
chose the architecture: review content flows **device → OpenRouter directly**,
the desk sees only subscription proofs, per-install keys are capped and rotate
on reissue. It also named the free-taste mechanism it would use if one shipped
— DeviceCheck's 2-bit store — and left it optional.

[0044](docs/explorations/0044_%5B_%5D_ENTITLEMENT_SERVER_ON_RAILWAY.md) built
the desk. Its unchecked items are precisely our blockers: item 5 ("point
`ProvisionedKey.deskBaseURL` at the real URLs") and item 6 ("end-to-end:
purchase → key → generation → fallback"). `server/README.md` still has
`Staging URL / production URL:` blank.

This document is 0044 item 6 with the purchase taken out of the loop.

## External Research

**OpenRouter provisioning API.** `POST /api/v1/keys` under a management key
accepts `name`, `limit`, `limit_reset` (`daily` | `weekly` | `monthly` | null)
and `include_byok_in_limit`; the response returns `key` once and `data.hash`
for later delete. Resets run at **midnight UTC**, and a weekly window is
**Monday–Sunday**. Key creation through the management API is itself rate
limited. There is no `expires_at` on creation — expiry is our ledger's job,
which is what `pruneLapsed` already does.

That Monday–Sunday boundary matters here: our review week closes **Sunday
18:00 local** (`WeeklyReviewCoordinator.closeHour`). A Sunday-evening
generation lands at the very end of OpenRouter's week, and a retry that slips
past midnight UTC lands in the next one with a full budget. For a pilot this is
harmless slack; it is worth knowing before someone reads the spend graph and
concludes a user generated twice.

**Apple DeviceCheck / App Attest.** The right long-term answer for "has this
device already had its free one?" — DeviceCheck's two bits survive reinstall
and carry no PII, and App Attest proves the caller is a genuine instance of our
app. Sandbox attestation uses a different `aaguid` (`appattestsandbox`) and a
different base URL (`data-development.appattest.apple.com`), so it is
environment-aware work, not a one-line addition. WWDC 2026 brought App Attest
to macOS, which matters for the Mac target eventually. **Not for this pilot** —
it is a week of work to defend a route whose worst case is already bounded by
an account balance we control.

**Prior art on payment-free pilots.** The pattern that keeps working in small
betas is: a shared secret to keep the route off the open internet, a
client-supplied opaque id for per-participant accounting, and a hard
provider-side spend cap as the real ceiling. The first two are honest-user
mechanisms; only the third survives an adversary. Naming that split up front
avoids building elaborate identity for a route whose actual defence is a $20
balance with auto-top-up off.

Sources: [OpenRouter provisioning keys](https://openrouter.ai/docs/features/provisioning-api-keys),
[OpenRouter management API keys](https://openrouter.ai/docs/guides/overview/auth/management-api-keys),
[resettable key limits announcement](https://x.com/OpenRouterAI/status/1983226306104885293),
[Apple DeviceCheck & App Attest overview](https://adjoe.io/company/engineer-blog/prevent-fraud-on-ios-with-apple-devicecheck-and-app-attest/),
[App Attest sandbox notes](https://a-sit-plus.github.io/warden-supreme/technical/ios/).

## Key Findings

### 1. Four links are missing, not one

```mermaid
flowchart LR
    subgraph app["App"]
        C[WeeklyReviewCoordinator<br/>generateIfDue]
        R[ReviewWriterResolver]
        P[ProvisionedKey]
        W[OpenRouterWriter.provisioned]
    end
    subgraph net["Network"]
        D[Desk<br/>attention-mirror-production]
        O[OpenRouter]
    end
    C -.->|"❶ writer: defaults to<br/>TemplateWriter"| R
    R -.->|"❷ resolver does<br/>not exist"| P
    P -.->|"❸ wrong URL,<br/>❹ needs a JWS"| D
    D -->|mints capped key| O
    P --> W
    W -->|"✅ ready"| O

    style C fill:#fee,stroke:#c33
    style R fill:#fee,stroke:#c33
    style P fill:#fee,stroke:#c33
    style W fill:#efe,stroke:#3a3
    style D fill:#efe,stroke:#3a3
```

Any plan that fixes only the server leaves three of the four broken. This is
the single most important framing in the document: **removing payment
validation is roughly a fifth of the work.**

### 2. The ledger already has the right shape for a pilot row

`entitlements` is keyed on `original_transaction_id: text` — a text primary
key, not a foreign key to anything Apple owns. A row written as
`pilot:<uuid>` needs **no migration**, and inherits for free:

- **rotate-on-reissue** — `issueKey`'s prior-key delete works identically
- **prune** — `pruneLapsed` picks up any row whose `expires_at` is more than
  `graceDays` past, so a pilot row with a 90-day expiry self-cleans
- **audit trail** — `issued` / `rotated` / `pruned` rows land as usual

```mermaid
erDiagram
    entitlements {
        text original_transaction_id PK "otx-… (Apple) or pilot:… (pilot)"
        text key_hash "null once pruned"
        text product_id "PRODUCT_ID, or 'pilot'"
        timestamptz expires_at "Apple expiry, or now + 90d"
        timestamptz issued_at
        timestamptz updated_at
    }
    audit_events {
        serial id PK
        text kind "issued | rotated | pruned | refused"
        text original_transaction_id FK
        timestamptz at
    }
    entitlements ||--o{ audit_events : "trails"
```

The one thing that changes is the **claim**. `server/README.md` says the ledger
holds "nothing personal: `original_transaction_id` is Apple's opaque, stable
identifier". A pilot id is an identifier *we* mint. Still not personal data in
any linkable sense, but the sentence stops being true as written and must be
updated (see Risks).

### 3. The weekly cap is enforced by OpenRouter, not by us

"One report per week even if you're not paying" has two candidate meanings, and
they are enforced in different places:

| Meaning | Enforced by | Strength |
|---|---|---|
| One *key issuance* per week | our desk (ledger `issued_at` check) | honest-user only — a new pilot id gets a new key |
| One *review's worth of spend* per week | OpenRouter `limit: 0.05`, `limit_reset: "weekly"` | hard — the provider refuses over-cap calls |

At `WEEKLY_LIMIT_USD = 0.05` on `google/gemini-3.1-flash-lite`, a single deck
generation costs a small fraction of a cent, so the cap permits dozens of
retries — which is what you want, because
[`attempt`](AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift:84) retries
a failed week on every wake source. The cap is a cost ceiling, not a quota of
one. If you literally want one generation, lower `WEEKLY_LIMIT_USD` until it
buys one — but that turns every transient failure into a template week.
**Recommendation: keep the cap generous per key and treat the desk's issuance
check as the "one report per week" rule.**

The world-ceiling on the whole pilot is the OpenRouter **account balance** with
auto-top-up off. That is the number to set deliberately.

### 4. `provisioned()` produces a template-looking deck

[`OpenRouterWriter.provisioned`](AttentionMirror/Review/ProvisionedKey.swift:81)
constructs the writer without `deckMode`, which defaults to `false`. So
`write()` sends no card manifest, the model returns no `cards`, and
[`CardDeck.build`](AttentionMirror/Review/CardDeck.swift:123) falls back per
slot to `TemplateWriter.deckCopy` — every slot, because there is nothing to
prefer. Meanwhile `StoredReview.writer` is set to the model id, so the
artifact claims a model wrote copy the model never saw.

The user-visible symptom of a *successful* end-to-end run would be a carousel
indistinguishable from the offline one. This must be fixed before the test, or
the test proves nothing.

### 5. Two smaller drifts worth fixing while we are here

- **Prompt version.** `/v1/config` returns `promptVersion: "v5"`
  (`env.ts` default). The app is on `ReviewPrompt.current = "v10"`, and does
  not read `/v1/config` at all. Either set `PROMPT_VERSION=v10` in Railway and
  wire the app to honour it, or accept that the endpoint is decorative for now
  — but do not leave a server that thinks it is steering a client that is not
  listening.
- **No staging environment.** 0044 designed two Railway environments; one
  exists. A DEBUG build pointed at production shares the production Postgres
  and the production OpenRouter balance. Acceptable for a pilot with a known
  participant list; state it explicitly rather than discovering it from a
  spend graph.

### 6. The corpus must not learn the pilot id

0052's central property is that `contributions` has **no column by which a row
could be joined to `entitlements`**. A pilot id is exactly such a column if it
ever leaks into a contribution payload. It must live in the Keychain, be sent
only to `/v1/pilot-key`, and never touch `ResearchContribution`. Worth an
assertion in the app tests, not just a rule in a comment.

## Options And Tradeoffs

### A. How the desk grants a pilot key

| Option | Change | Reversibility | Risk |
|---|---|---|---|
| **A1. `PILOT_MODE` short-circuit inside `issueKey`** | one `if` at the top of `desk.ts` | must edit desk logic to remove | pollutes the entitlement path and its tests; a stale env var silently disables the paywall forever |
| **A2. New `POST /v1/pilot-key` route, flag-gated** ⭐ | new handler + env flag; `issueKey` untouched | delete one route, one env var | route is a second minting path to keep an eye on |
| **A3. Manual pre-provisioning** (mint keys by hand, paste into the app) | none | trivial | proves nothing about the desk; the E2E test skips the link we most want to test |
| **A4. Full StoreKit sandbox purchase** | StoreKit code + App Store Connect product + sandbox tester | n/a | the correct final state, but days of external setup — and it is what the pilot exists to defer |

A2 keeps `issueKey`'s 403 and its test suite honest, keeps the paid path
shippable while the pilot runs, and is removed by deleting a file section. A1's
failure mode — a `PILOT_MODE=true` left set in production after launch — is a
silent, total loss of the paywall, and it looks like nothing in the logs.

### B. How a pilot participant is identified

| Option | Per-user weekly counting | Spoofable | Work |
|---|---|---|---|
| **B1. Nothing** — any caller gets a key | no | n/a | none |
| **B2. Client-minted pilot UUID** (Keychain) ⭐ | yes | yes (new UUID) | ~20 lines |
| **B3. Salted IP limiter** (reuse `ratelimit.ts`) | approximately | yes (NAT/VPN) | ~5 lines |
| **B4. DeviceCheck 2-bit store** | yes, survives reinstall | hard | days; Apple key + server-to-server calls |
| **B5. App Attest** | yes + proves genuine app | very hard | days; sandbox/prod environments |

B2 is the honest choice for a pilot: it gives real per-participant accounting
for cooperative users, costs almost nothing, and is upgraded to B4/B5 later
without changing the route's shape (the id becomes attested rather than
asserted). Pair it with **B3 as a flood brake** — `ratelimit.ts` already exists
and was built for exactly this.

### C. How the route is kept off the open internet

A shared `PILOT_TOKEN` in an `x-pilot-token` header. Not identity — every
participant sends the same value and it is extractable from the binary — but it
turns "anyone who finds the URL" into "anyone who unpacks the app", which for a
TestFlight-sized pilot is the whole difference. Cheap, and removed with the
route.

### D. How the app selects the writer

| Option | Shape | Notes |
|---|---|---|
| **D1. Resolver function** ⭐ | `ReviewWriterResolver.current()` → provisioned or template; passed at the three call sites | one place to reason about precedence; matches 0043's "PCC → provisioned → template" ordering |
| **D2. Change `generateIfDue`'s default parameter** | `writer: ReviewWriter = ReviewWriterResolver.current()` | fewer edits, but hides a network-dependent choice inside a default argument and breaks the tests that rely on injecting a writer |
| **D3. Make `TemplateWriter` internally delegate** | none at call sites | worst option — `writer.name` lies about who wrote the review |

D1. The three call sites are two lines each.

## Recommendation

Ship a **pilot mode** in five moves. Moves 1–2 are the server; 3–5 are the app.
Each is independently revertible, and after move 5 the loop closes in a
simulator.

```mermaid
sequenceDiagram
    autonumber
    participant U as User (simulator)
    participant A as App
    participant K as Keychain
    participant D as Desk (Railway)
    participant P as Postgres ledger
    participant O as OpenRouter

    U->>A: Settings → Developer → "Generate with desk key"
    A->>K: pilot id?
    alt first run
        K-->>A: none
        A->>K: mint + store UUID
    end
    A->>D: POST /v1/pilot-key {pilotId} + x-pilot-token
    D->>D: PILOT_MODE on? token ok? rate ok?
    D->>P: find("pilot:<id>")
    alt issued < 7 days ago
        P-->>D: recent row
        D-->>A: 429 already_issued_this_week
    else
        D->>O: POST /keys {limit: 0.05, limit_reset: weekly}
        O-->>D: {key, hash}
        D->>P: upsert + audit("issued")
        D-->>A: 200 {key, model}
    end
    A->>K: store key; UserDefaults ← model id
    A->>A: RealWeekDigest.build(now: lastClose)
    A->>O: POST /chat/completions (digest + v10 prompt + card manifest)
    O-->>A: review JSON (headline, sections, cards, archetype)
    A->>A: CardDeck.build → StoredReview(writer: "google/gemini-3.1-flash-lite")
    A-->>U: wrapped carousel, model copy in every slot
```

### Move 1 — `POST /v1/pilot-key` (server)

New handler in `index.ts`, new logic in `desk.ts` beside `issueKey` (not
inside it). Gated on `PILOT_MODE`. Behaviour:

- `404` when `PILOT_MODE` is off — the route does not exist when not piloting
- `403` on a missing/incorrect `x-pilot-token`
- `429` on the flood limiter, and `429` when this pilot id already got a key
  inside the last 7 days
- otherwise mint exactly as `issueKey` does, under `pilot:<id>`

Log `pilot:<id>` and nothing else — same discipline as `log.ts` already
enforces for the entitlement path.

### Move 2 — env + operations (server)

Add `PILOT_MODE`, `PILOT_TOKEN`, and `PILOT_EXPIRY_DAYS` (default 90). Set
`PROMPT_VERSION=v10` while in there. Keep OpenRouter auto-top-up **off** and
put a deliberate, small balance on the account — that balance is the
world-ceiling on this route.

> **Defaults, revised during implementation.** The draft above had
> `PILOT_MODE` default to `false` with `PILOT_TOKEN` required-when-on. Both were
> wrong for the situation we are actually in, and shipping them would have made
> the pilot un-runnable without dashboard access:
>
> - **`PILOT_MODE` defaults to `true`.** The safety argument for `false` was
>   "don't leave the paywall bypassed" — but there is no paywall. The app has no
>   StoreKit code, so `/v1/key` has never issued a key to anyone. Defaulting off
>   would only mean the route 404s on the deployed desk until someone opens
>   Railway. Set `PILOT_MODE=false` the day a purchase flow exists.
> - **`PILOT_TOKEN` is optional, enforced when present.** Required-when-on is a
>   boot failure waiting to happen: `loadEnv` throws before `serve()`, so a
>   missing pilot secret would take down `/healthz`, `/v1/key`, and the corpus
>   route along with the pilot. A pilot secret is not worth the whole desk. When
>   it is absent the route still has the rate limiter, the one-per-week rule, and
>   OpenRouter's cap; the boot line says which mode it is in.
> - **Not `z.coerce.boolean()`.** `Boolean("false") === true`, so the coercing
>   parser turns a deliberate `PILOT_MODE=false` into `true`. `env.ts` uses a
>   string-aware parser that treats `0/false/no/off` as false.

### Move 3 — point the app at the real desk

`ProvisionedKey.deskBaseURL` → `https://attention-mirror-production.up.railway.app`
for both configurations until a staging service exists, with a comment saying
so. Record the URL in `server/README.md`'s blank operational note.

### Move 4 — the pilot client and the resolver (app)

`ProvisionedKey.pilotId()` (Keychain-backed, minted once) and
`obtainPilot()` beside `obtain(jws:)`. A `ReviewWriterResolver` that returns
the provisioned writer when a key is cached and the template otherwise, passed
explicitly at the three `generateIfDue` call sites. **And fix `provisioned()`
to set `deckMode: true`** — finding 4.

### Move 5 — the DEBUG trigger (app)

A `-previewProvisionedReview` launch argument, mirroring
`-previewWeeklyBackground`: seed a week, forget the latch, obtain a pilot key,
generate with the resolved writer, present the carousel. Plus a Settings →
Developer row for the same thing on a real device. This is what makes the loop
runnable without waiting for Sunday.

### What we are explicitly *not* doing

- No StoreKit, no App Store Connect product, no sandbox tester (that is 0043
  Move 1, and the pilot exists to defer it).
- No DeviceCheck/App Attest. Revisit when the pilot ends or the route leaks.
- No staging Railway environment. Noted as a risk, not fixed here.

## Example Code

### `server/src/env.ts` — the flag

```ts
  // Pilot mode (0053). Default OFF: a fork, and production after the pilot,
  // are strict unless someone deliberately opts in. `PILOT_TOKEN` is required
  // when the flag is on — a pilot route with no shared secret is an open
  // key-minting endpoint, and boot is the right place to refuse that.
  PILOT_MODE: z.coerce.boolean().default(false),
  PILOT_TOKEN: z.string().min(16).optional(),
  PILOT_EXPIRY_DAYS: z.coerce.number().int().positive().default(90),
}).refine((e) => !e.PILOT_MODE || e.PILOT_TOKEN != null, {
  message: "PILOT_TOKEN is required when PILOT_MODE is on",
  path: ["PILOT_TOKEN"],
});
```

### `server/src/desk.ts` — beside `issueKey`, not inside it

```ts
export type PilotResult =
  | { ok: true; key: string; model: string }
  | { ok: false; reason: "disabled" | "forbidden" | "already_issued_this_week" };

/// The payment-free grant (0053). Deliberately a separate function from
/// `issueKey`: the entitlement path keeps its 403 and its tests, and deleting
/// the pilot means deleting this function and its route — not surgery on the
/// gate that protects revenue.
///
/// One key per pilot id per week. That bound is honest-user only (a fresh id
/// gets a fresh key); the ceiling that survives an adversary is the account
/// balance and OpenRouter's own weekly `limit_reset` on every minted key.
export async function issuePilotKey(deps: Deps, pilotId: string): Promise<PilotResult> {
  if (!deps.env.PILOT_MODE) return { ok: false, reason: "disabled" };
  const now = (deps.now ?? (() => new Date()))();
  const id = `pilot:${pilotId}`;

  const prior = await deps.ledger.find(id);
  if (prior && now.getTime() - prior.issuedAt.getTime() < 7 * 86_400_000) {
    // Not an error worth auditing as "refused" — this is the rule working.
    return { ok: false, reason: "already_issued_this_week" };
  }
  if (prior?.keyHash) await deps.openrouter.deleteKey(prior.keyHash);

  const minted = await deps.openrouter.createKey({
    name: id,
    limitUsd: deps.env.WEEKLY_LIMIT_USD,
  });
  await deps.ledger.upsert({
    originalTransactionId: id,
    keyHash: minted.hash,
    productId: "pilot",
    // A real expiry, so the existing prune cron reclaims pilot keys without
    // knowing what a pilot is.
    expiresAt: new Date(now.getTime() + deps.env.PILOT_EXPIRY_DAYS * 86_400_000),
  });
  await deps.ledger.audit(prior ? "rotated" : "issued", id);

  return { ok: true, key: minted.key, model: deps.env.REVIEW_MODEL };
}
```

> **Note on `issuedAt`:** `ledger.upsert` does not currently update
> `issued_at` on conflict (only `updated_at`), so the weekly check reads the
> *first* issuance forever. Either add `issuedAt` to the `onConflictDoUpdate`
> set, or compare against `updatedAt`. Flagged rather than papered over — it is
> the kind of thing that makes a rate rule quietly stop working.

### `server/src/index.ts` — the route

```ts
// 0053 — the pilot grant. Absent (404) unless PILOT_MODE is on, so this is not
// a route that exists-but-refuses in production; it is a route that is not there.
const pilotBody = z.object({ pilotId: z.string().uuid() });
const pilotLimiter = makeRateLimiter({ limit: 5, windowMs: 60 * 60 * 1000 });

app.post("/v1/pilot-key", async (c) => {
  if (!env.PILOT_MODE) return c.json({ error: "not_found" }, 404);
  if (c.req.header("x-pilot-token") !== env.PILOT_TOKEN) {
    return c.json({ error: "forbidden" }, 403);
  }
  if (!pilotLimiter.allow(clientIp(c.req.raw, c.req.header("x-forwarded-for")))) {
    return c.json({ error: "rate_limited" }, 429);
  }
  const parsed = pilotBody.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) return c.json({ error: "bad_request" }, 400);

  const result = await issuePilotKey(deps, parsed.data.pilotId);
  if (!result.ok) {
    return c.json({ error: result.reason },
                  result.reason === "already_issued_this_week" ? 429 : 403);
  }
  issuedToday += 1;
  return c.json({ key: result.key, model: result.model });
});
```

### `AttentionMirror/Review/ProvisionedKey.swift` — pilot client

```swift
/// The deployed desk. One URL for both configurations: 0044 designed a staging
/// environment and it does not exist yet, so a DEBUG build talks to the same
/// service (and the same Postgres and OpenRouter balance) as release. Split
/// this the day a staging service is deployed.
static var deskBaseURL: URL {
    URL(string: "https://attention-mirror-production.up.railway.app")!
}

private static let pilotIdKey = "pilot.installId"

/// A per-install opaque id for the payment-free pilot (0053).
///
/// **Never leaves this file's two callers.** It goes to `/v1/pilot-key` and
/// nowhere else — in particular never to `/v1/contribute`, whose entire
/// privacy claim (0052) is that no column can join a contribution to the
/// entitlement ledger. A pilot id in a contribution payload would be that join.
static func pilotId() -> String {
    if let existing = KeychainItem.get(pilotIdKey) { return existing }
    let minted = UUID().uuidString
    KeychainItem.set(minted, for: pilotIdKey)
    return minted
}

/// Trade the pilot id for a capped key. Same storage and same failure
/// semantics as `obtain(jws:)`; only the proof differs.
@discardableResult
static func obtainPilot(token: String, session: URLSession = .shared) async throws -> Grant {
    var req = URLRequest(url: deskBaseURL.appendingPathComponent("v1/pilot-key"))
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue(token, forHTTPHeaderField: "x-pilot-token")
    req.httpBody = try JSONEncoder().encode(["pilotId": pilotId()])

    let (data, resp) = try await session.data(for: req)
    let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
    // 429 = this week's key already issued. Not a failure: the cached key is
    // still good, and callers fall through to whatever is in the Keychain.
    if status == 429, let cached = current(), let model = currentModel() {
        return Grant(key: cached, model: model)
    }
    guard status == 200 else {
        throw ReviewError.upstream(status: status, message: "pilot desk")
    }
    let grant = try JSONDecoder().decode(Grant.self, from: data)
    KeychainItem.set(grant.key, for: keychainKey)
    UserDefaults.standard.set(grant.model, forKey: modelDefaultsKey)
    return grant
}
```

### The `deckMode` fix (finding 4)

```swift
 static func provisioned(key: String, modelId: String, systemPrompt: String) -> OpenRouterWriter {
     OpenRouterWriter(
         client: OpenRouterClient(apiKey: key),
         model: OpenRouterClient.Model(
             id: modelId, name: modelId,
             promptPricePerToken: 0, completionPricePerToken: 0,
             supportsStructuredOutputs: true),
-        systemPrompt: systemPrompt)
+        systemPrompt: systemPrompt,
+        // Without this the model is never asked for card copy, CardDeck.build
+        // fills every slot from TemplateWriter.deckCopy, and the carousel is
+        // byte-identical to the offline floor while `writer` names the model.
+        deckMode: true)
 }
```

### `AttentionMirror/Review/ReviewWriterResolver.swift` — new

```swift
/// Which writer generates this week (0053). The 0043 precedence, minus the
/// tracks that have not landed: PCC (0039 Track B) → provisioned → template.
///
/// Cheap and synchronous on purpose: it inspects cached credentials only, so
/// the coordinator's `writer` argument stays a value rather than a network
/// call. Obtaining the key is a separate, explicit step.
enum ReviewWriterResolver {
    static func current(promptVersion: String = ReviewPrompt.current) -> ReviewWriter {
        guard let key = ProvisionedKey.current(),
              let model = ProvisionedKey.currentModel()
        else { return TemplateWriter() }
        return OpenRouterWriter.provisioned(
            key: key, modelId: model,
            systemPrompt: ReviewPrompt.text(version: promptVersion))
    }
}
```

Call sites become `generateIfDue(ctx: ctx, writer: ReviewWriterResolver.current())`.

### The DEBUG trigger

```swift
// 0053 — the end-to-end pilot run: obtain a desk key, generate the closed week
// with the provisioned writer, present the result. The whole loop in one
// launch argument, so it does not have to be Sunday to test it.
//   xcrun simctl launch … -previewProvisionedReview -pilotToken <token>
if ProcessInfo.processInfo.arguments.contains("-previewProvisionedReview") {
    DemoSeed.seedMirror(AppDatabase.shared.context)
    WeeklyReviewCoordinator.forgetConsideredWeek()
    let args = ProcessInfo.processInfo.arguments
    let token = args.firstIndex(of: "-pilotToken")
        .flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } ?? ""
    do {
        _ = try await ProvisionedKey.obtainPilot(token: token)
    } catch {
        Log.review.error("pilot key: \(error.localizedDescription, privacy: .public)")
    }
    let stored = await WeeklyReviewCoordinator.generateIfDue(
        ctx: AppDatabase.shared.context, writer: ReviewWriterResolver.current())
    // The writer name is the assertion under test: "template" here means the
    // model path failed and `attempt`'s fallback saved the week — which is
    // correct product behaviour and a failed E2E run.
    Log.review.info("pilot run wrote: \(stored?.writer ?? "nothing", privacy: .public)")
    WrappedReviewRouter.shared.presentLatest()
}
```

### Key lifecycle

```mermaid
stateDiagram-v2
    [*] --> NoKey
    NoKey --> Minted: POST /v1/pilot-key (200)
    NoKey --> NoKey: 429 already_issued_this_week
    Minted --> Generating: OpenRouterWriter.write(digest)
    Generating --> Reviewed: 200 → CardDeck.build → StoredReview
    Generating --> Capped: 402/429 — weekly limit spent
    Generating --> Rejected: 401/403 — rotated or deleted
    Capped --> Minted: OpenRouter weekly reset (Mon 00:00 UTC)
    Rejected --> NoKey: clear Keychain, re-obtain
    Minted --> Rotated: second /v1/pilot-key next week
    Rotated --> Minted: old key deleted, new key stored
    Minted --> Pruned: expires_at + grace → daily cron
    Pruned --> [*]
    Reviewed --> [*]

    note right of Capped
        attempt() returns .retry until
        deadlineHours past close, then
        writes the template floor.
    end note
```

## Risks And Open Questions

**An unauthenticated minting route is an unauthenticated minting route.** The
`x-pilot-token` raises the bar but does not close it — the token ships in the
app binary. Layered mitigations, in order of how much they actually matter:
(1) the OpenRouter **account balance** with auto-top-up off — the true world
ceiling; (2) `PILOT_DAILY_CAP` — see below; (3) `WEEKLY_LIMIT_USD` per minted
key; (4) the salted IP limiter; (5) `ISSUANCE_ALERT_THRESHOLD`'s webhook;
(6) `PILOT_MODE=false` turns the route into a 404 in one variable change. Use a
**separate, low-balance OpenRouter account** for the pilot — this is the
"staging management key" 0044 already specified and nobody has created yet.

> **`PILOT_DAILY_CAP`, added during implementation.** The draft's mitigation
> list went straight from the per-key cap to the account balance, and doing the
> arithmetic while shipping it showed the gap: the per-IP limiter bounds *one*
> caller at 5/hour, so the exposure scales with distinct addresses —
> 5 × 24 × `WEEKLY_LIMIT_USD` **per address per day**, which passes the ~$15/month
> target inside a week and is only stopped by the balance running dry. A global
> daily counter (default 50 ≈ $2.50/day) bounds it without identity, and alerts
> once on the crossing. It is in-process, so it resets on redeploy — a durable
> counter is a schema and a migration for a route we intend to delete, and the
> balance is still the backstop underneath it.

**`PILOT_MODE` left on after the pilot is a total paywall bypass, and it is
invisible.** The mitigation that costs nothing: log the flag's state in the
"desk listening" boot line and in the daily summary, so an unexpected `true`
shows up in the place someone already looks.

**The privacy claim changes shape.** `server/README.md` and any consent copy
that says the ledger holds only Apple's opaque identifier must be amended for
the duration of the pilot: it also holds an id our app minted. `privacy.md` §3,
`ResearchDisclosureView`, and `RESEARCH_METHODOLOGY.md` are the three files
CLAUDE.md says must stay in sync. **Open question:** is a pilot id inside the
existing "entitlement ledger" disclosure, or does it need its own sentence? My
read is that it needs its own sentence, because "we mint an id for you" is a
different statement from "we store the id Apple gives us".

**A successful run and a failed run look the same.** `attempt`'s fallback is
good product design and terrible test ergonomics: an expired key produces a
polished template review with no error UI. `StoredReview.writer` is the only
signal. Surface it — a DEBUG footer on the carousel, or a row in
`DiagnosticsView` — before running the test, not after being confused by it.

**Week boundaries do not line up.** Our week closes Sunday 18:00 *local*;
OpenRouter's weekly limit resets Monday 00:00 *UTC*. A Sunday-evening
generation is near the end of one budget window; a Monday-morning retry is in
the next. Fine for a pilot; note it before reading spend graphs.

**Testing against production infrastructure.** One Railway environment, one
Postgres, one balance. Pilot rows will sit in the same table as real
entitlements (distinguishable by the `pilot:` prefix and `product_id = 'pilot'`,
which is why the prefix matters). Acceptable for a known participant list;
revisit if the pilot grows.

**Open: what happens when the pilot ends?** Flipping `PILOT_MODE` off leaves
live keys minted and cached in Keychains until they lapse and the prune cron
reclaims them. That is probably the desired soft landing, but it means "the
pilot is over" is not instantaneous. A one-off `/internal/prune`-style sweep of
`product_id = 'pilot'` would make it so, and does not exist.

**Found during implementation: the management key is rejected, and always
was.** The first live pilot mint returned `401` from OpenRouter. That is not a
pilot problem — `/v1/key` uses the same client and the same credential, so the
**entitlement path has never worked end to end either**, and 0044's validation
checklist could never have passed. It was invisible because `env.ts` validates
only that `OPENROUTER_MANAGEMENT_KEY` is non-empty: the `.env.example`
placeholder boots a desk whose `/healthz` is green and whose every route
answers, right up until something tries to mint. Two changes came out of it — a
typed `OpenRouterError` so the route returns `503 … orStatus` instead of an
anonymous 500, and a boot-time probe that logs (and alerts on) a rejected key in
the first seconds of a deploy. Neither fixes it; it needs a real key in Railway.

The general lesson is worth keeping: **a credential validated for shape is not
validated.** Every other secret in this service has the same property, and the
boot probe is the pattern to copy if one of them ever matters as much.

**Open: does `/v1/config` earn its keep?** The app ignores it and the values
have already drifted (v5 vs v10). Either wire it — fetch on foreground, use
`promptVersion` in the resolver — or delete it and stop maintaining a
misleading source of truth.

## Implementation Checklist

**Server**

- [x] `env.ts`: `PILOT_MODE` (default **true** — see the note below), `PILOT_TOKEN` (optional, min 16 chars, enforced when present), `PILOT_EXPIRY_DAYS` (default 90); a string-aware bool parser, not `z.coerce.boolean()`
- [x] `db.ts`: include `issuedAt` in `upsert`'s `onConflictDoUpdate` set (or key the weekly check off `updatedAt`) — the rate rule is inert otherwise
- [x] `desk.ts`: `issuePilotKey(deps, pilotId)` beside `issueKey`, writing `pilot:<id>` with `product_id = 'pilot'`
- [x] `index.ts`: `POST /v1/pilot-key` — 404 when disabled, 403 on token mismatch, 429 on limiter and on already-issued, 400 on a bad body
- [x] `index.ts`: log `PILOT_MODE` in the boot line and the daily summary
- [x] `test/desk.test.ts`: pilot fakes — disabled → `disabled`; second call inside 7 days → `already_issued_this_week`; call after 7 days → rotates and audits `rotated`; ledger row carries the `pilot:` prefix
- [x] `test/log.test.ts` (or a new case): no pilot token in logs
- [x] `server/README.md`: document the route, the flag, the "delete this after the pilot" note, and fill in the production URL
- [ ] Railway: set `PILOT_MODE=true`, `PILOT_TOKEN=<generated>`, `PROMPT_VERSION=v10`; confirm OpenRouter auto-top-up off and a deliberate small balance
- [x] Push to `main`, confirm the `server/**` watch path triggers a redeploy and `/healthz` stays 200

**App**

- [x] `ProvisionedKey.deskBaseURL` → `https://attention-mirror-production.up.railway.app` (both configurations, with the staging comment)
- [x] `ProvisionedKey.pilotId()` (Keychain) + `obtainPilot(token:)`, with the 429-means-cached-key path
- [x] Fix `OpenRouterWriter.provisioned` to pass `deckMode: true`
- [x] New `ReviewWriterResolver.current()`
- [x] Pass the resolver at all three `generateIfDue` call sites (`TargetsListView` ×2, `CheckInScheduler`)
- [x] `-previewProvisionedReview -pilotToken <token>` launch argument in `AttentionMirrorApp`
- [x] Settings → Developer row for the same run on a real device
- [x] Surface `StoredReview.writer` somewhere visible in DEBUG (carousel footer or `DiagnosticsView`)
- [x] Test: the pilot id is never included in a `ResearchPayload`

**Added during implementation** (not in the original plan — see the notes above)

- [x] `OpenRouterClient.providerPolicy`: `data_collection: "deny"` + `zdr: true` on every review request, and the relaxation ladder fixed so a 404 can never retry without them
- [x] `OPENROUTER_WORKSPACE_ID` passed as `workspace_id` on key creation, so pilot keys land in the product's own workspace rather than the account default
- [x] `createKey` reads the key back and reports the workspace it *actually* landed in; the route alerts on a mismatch
- [x] `OpenRouterError` + boot-time management-key probe, so a rejected credential is visible in seconds rather than at the first mint
- [x] `PILOT_DAILY_CAP`, a global daily ceiling the per-IP limiter cannot provide
- [x] `ReviewWriterResolver.ensureProvisioned()` at every wake source — without it nothing ever obtained a key and the feature was inert
- [x] `forgetClosedWeek()` — forgetting the latch alone never regenerates a week

**Docs**

- [x] `privacy.md` §3 + `ResearchDisclosureView` + `RESEARCH_METHODOLOGY.md`: a sentence for the app-minted pilot id, kept in sync per CLAUDE.md
- [ ] Check off 0044 items 5 and 6 if this run satisfies them

## Validation Checklist

- [x] `PILOT_MODE=false`: `POST /v1/pilot-key` → 404; `POST /v1/key` with garbage → still 403
- [x] `PILOT_MODE=true`, wrong token → 403; no body → 400; valid → 200 `{key, model}`
- [x] Same pilot id immediately again → 429 `already_issued_this_week`; the ledger has exactly one `pilot:` row
- [x] The minted key is visible in the OpenRouter dashboard with a $0.05 limit and weekly reset
- [x] Simulator: `-previewProvisionedReview` produces a carousel whose copy is **not** the template's — verify by diffing against a `-previewWrapped` run of the same fixture
- [x] `StoredReview.writer == "google/gemini-3.1-flash-lite"`, not `"template"` — the assertion that the model path actually ran
- [x] Every card slot carries model copy (the `deckMode` fix): no slot matches `TemplateWriter.deckCopy` verbatim
- [x] Delete the key in the OpenRouter dashboard, regenerate → OpenRouter 401 → `attempt` returns `.retry`, and past the deadline the template floor writes the week with `writer == "template"`
- [ ] Desk logs contain `pilot:<id>` and nothing else — no token, no key, no digest
- [ ] `entitlements` after the run: one `pilot:` row with `key_hash` set, `product_id = 'pilot'`, `expires_at ≈ +90d`; `audit_events` shows `issued`
- [ ] `POST /internal/prune` with a back-dated `expires_at` removes the pilot key and audits `pruned`
- [x] A contribution sent in the same session contains no pilot id (inspect the payload)
- [ ] Flip `PILOT_MODE` back to false; confirm 404 and that a cached key still generates (desk downtime does not block a keyed device — 0044's drill)
- [x] ZDR is satisfiable for `REVIEW_MODEL`: the same model serves from `Google AI Studio` unconstrained and `Google` under `zdr: true`, and the full app request (ZDR + `require_parameters` + structured outputs + reasoning) still resolves to an endpoint
- [x] A minted key's read-back `workspace_id` matches `OPENROUTER_WORKSPACE_ID`
- [x] `server/**` pushes redeploy the desk and `/healthz` stays 200 throughout

## References

- [0038 — AI weekly reviews](docs/explorations/0038_%5B_%5D_AI_WEEKLY_REVIEWS.md) — the evidence floor and the "don't ship AI" decision gate
- [0039 — Weekly review writer stack](docs/explorations/0039_%5B_%5D_WEEKLY_REVIEW_WRITER_STACK.md) — the `ReviewWriter` protocol and its three tracks
- [0040 — OpenRouter review quality lab](docs/explorations/0040_%5B_%5D_OPENROUTER_REVIEW_QUALITY_LAB.md) — the BYOK path this pilot reuses
- [0043 — Production AI access and entitlement](docs/explorations/0043_%5B_%5D_PRODUCTION_AI_ACCESS_AND_ENTITLEMENT.md) — device → OpenRouter directly; capped per-install keys; the DeviceCheck free-taste option
- [0044 — Entitlement server on Railway](docs/explorations/0044_%5B_%5D_ENTITLEMENT_SERVER_ON_RAILWAY.md) — the desk; items 5 and 6 are what this document unblocks
- [0045 — Wrapped weekly review cards](docs/explorations/0045_%5B_%5D_WRAPPED_WEEKLY_REVIEW_CARDS.md) — the deck, the manifest, and the per-slot fallback
- [0050 — Background weekly review and ready push](docs/explorations/0050_%5B_%5D_BACKGROUND_WEEKLY_REVIEW_AND_READY_PUSH.md) — `attempt`'s retry/fallback policy
- [0052 — Anonymous telemetry and the attention corpus](docs/explorations/0052_%5B_%5D_ANONYMOUS_TELEMETRY_AND_THE_ATTENTION_CORPUS.md) — why no pilot id may reach a contribution
- [OpenRouter provisioning API keys](https://openrouter.ai/docs/features/provisioning-api-keys)
- [OpenRouter management API keys](https://openrouter.ai/docs/guides/overview/auth/management-api-keys)
- [Apple DeviceCheck & App Attest](https://adjoe.io/company/engineer-blog/prevent-fraud-on-ios-with-apple-devicecheck-and-app-attest/)
- [App Attest sandbox environment notes](https://a-sit-plus.github.io/warden-supreme/technical/ios/)
