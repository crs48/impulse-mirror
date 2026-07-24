# Production AI Access And Entitlement

## Problem Statement

The lab runs on the developer's own OpenRouter key. Shipping needs an answer
to: **how does a customer's app get to call a model?** The tempting shortcut
is putting the OpenRouter key in the app; the fear is handing every customer
(and every person who unzips the IPA) unlimited access to a funded account.

The constraints, now crystallized:

- The review runs **once a week per person**. Not a chat, not on demand,
  one scheduled generation (plus retries).
- **Paying users only**, in the long run at least — some free taste may
  exist, but the steady state is subscribers.
- Solo developer: whatever ships must be operable by one person who would
  rather not run infrastructure (0038's original brief).

## Executive Summary

**The weekly-and-paid constraints are not obstacles to secure this around —
they are the security design.** A once-a-week, subscribers-only endpoint is
about the easiest thing on the internet to protect, because the two hard
problems (identity and rate) are both solved by money: Apple already
maintains the paid-user registry (StoreKit), and one review a week means the
legitimate usage envelope is so tiny that anything outside it is abuse by
definition.

Four options, and the deciding discovery:

1. **Shared key in the app: no, permanently** (0038's verdict stands —
   extractable in minutes, shared blast radius, unrevocable without an app
   update).
2. **Stateless proxy Worker** (0038's design): fine, but every digest —
   which since 0041 contains the user's *spoken words* — transits our
   server. Trust-wise that is the worst moment in the whole architecture.
3. **Per-install provisioned keys — the discovery.** OpenRouter's
   [provisioning API](https://openrouter.ai/docs/features/provisioning-api-keys)
   creates keys programmatically **with per-key credit limits and automatic
   weekly resets**. That enables a shape where our server is only an
   *entitlement desk*, never a data path: verify the subscription once,
   mint a key capped at pennies per week, and the app talks to OpenRouter
   **directly**. Review content never touches infrastructure we run. A key
   extracted from one device is capped at ~2 reviews/week of spend and dies
   with that subscription.
4. **Private Cloud Compute** (0039): still the endgame — no key, no server,
   no entitlement desk, Apple checks the subscription via the same StoreKit
   the Worker would. Everything below is the bridge until iOS 27 hardware
   is the installed base.

**The entitlement check is a StoreKit 2 JWS, not an account.** The app sends
its transaction's `jwsRepresentation` — signed by Apple, verifiable against
Apple's root — so "is this a paying customer?" is a signature check, not a
user database. Rate keying uses `originalTransactionId`: stable across
devices and reinstalls, no identity of ours anywhere.

**Recommendation: build the entitlement desk (one Worker, two endpoints),
provision capped weekly keys, keep the global spend ceiling, and treat App
Attest as still unnecessary** — an attacker must now buy a subscription
through Apple to obtain pennies of capped inference. That is a worse deal
than just buying their own OpenRouter key.

```mermaid
flowchart LR
  subgraph device["Device"]
    A["App + StoreKit JWS"]
  end
  subgraph us["Our Worker (entitlement desk, no content)"]
    E["verify JWS →<br/>provision capped key"]
  end
  subgraph or["OpenRouter"]
    K["per-install key<br/>limit ≈ $0.05, weekly reset"]
    M["models"]
  end
  A -->|"JWS, ~once per renewal"| E
  E -->|"management API"| K
  E -->|"key, once"| A
  A -->|"weekly digest, DIRECTLY"| M
  style us fill:#eef
```

## Current State In The Repository

- **The client is already built for this.**
  [`OpenRouterClient`](../../AttentionMirror/Review/OpenRouterClient.swift)
  talks to OpenRouter directly with whatever key it holds;
  [`KeychainItem`](../../AttentionMirror/Review/KeychainItem.swift) already
  stores a key securely. A provisioned key is BYOK where the server did the
  bring. `OpenRouterWriter.Mode` grows a `.provisioned` case that is `.byok`
  with a different key source — the `.worker` proxy mode sketched in 0039
  may never need to exist.
- **The paywall is a scaffold, not a system.** `Target.isPro` exists;
  README mentions the Pro-lapse scaffold; RevenueCat is listed as deferred.
  This exploration assumes **StoreKit 2 direct** (one product, one
  subscription — a solo dev does not need RevenueCat's cross-platform
  machinery to sell one thing).
- **No server exists** (0038). The entitlement desk is the first one; it is
  smaller than the proxy would have been because it never handles review
  payloads.
- **The privacy stakes rose with 0041/pivot:** the digest now carries
  transcribed spoken answers. "Your words go straight from your phone to
  the AI provider, never through our servers" is only claimable with
  option 3 or PCC.

## External Research

### OpenRouter provisioning API (verified)

- `POST/GET/PATCH/DELETE /api/v1/keys` under a **management key** that
  itself cannot do inference
  ([docs](https://openrouter.ai/docs/features/provisioning-api-keys),
  [support article](https://openrouter.zendesk.com/hc/en-us/articles/51680687417499)).
- Per-key **`limit`** (credit cap) with **`limit_reset: "weekly"`**
  (resets Monday, midnight UTC) — the once-a-week cadence enforced by
  OpenRouter's own metering, not our code. All keys draw from the shared
  account balance; the per-key limit is the per-user ceiling.
- Keys can be deleted (subscription lapsed → key dies) and listed
  (orphan cleanup).

### StoreKit 2 server-side verification (verified)

- The device-side `jwsRepresentation` is a JWS signed by Apple, and
  Apple's official **App Store Server Library** (`SignedDataVerifier`,
  Node/Java/Python/Swift) verifies and decodes it **offline** — no App
  Store Server API call needed for the basic "valid, current, this
  product" check
  ([library docs](https://apple.github.io/app-store-server-library-node/classes/SignedDataVerifier.html),
  [jwsRepresentation](https://developer.apple.com/documentation/storekit/verificationresult/jwsrepresentation-21vgo),
  [Apple's guidance](https://developer.apple.com/documentation/appstoreserverapi/simplifying-your-implementation-by-using-the-app-store-server-library)).
- ⚠️ *Workers-runtime compatibility of the Node library is unverified* —
  same x509-on-edge caveat as App Attest (0039), but this time Apple ships
  and maintains the implementation, which changes the odds. Prototype
  first; fallback is calling the App Store Server API over HTTPS (ES256
  JWT signing works in WebCrypto).
- `originalTransactionId` is the durable per-subscription identifier;
  `appAccountToken` exists if we ever want to bind a purchase to an
  install-generated UUID. Expiry (`expiresDate`) rides inside the decoded
  transaction, so "still paying?" is a field read.
- Refund/renewal lifecycle: **App Store Server Notifications V2** can push
  to an endpoint; or re-verify lazily whenever the app asks for a key
  (choose lazy first — one less endpoint).

### The free-taste mechanism (if wanted)

Apple's **DeviceCheck 2-bit store** (0039 research) survives reinstall and
is made for exactly "has this device consumed its free trial?" — a bit set
server-side after the first free review. No account, no fingerprinting.
Optional; the paid gate works without it.

## Key Findings

1. **"Secure it" decomposes into identity × rate × blast radius**, and the
   constraints hand us all three: identity = Apple's subscription registry
   (JWS), rate = weekly by product definition (enforced by OpenRouter's
   per-key weekly reset *and* the desk's issuance policy), blast radius =
   per-key credit cap ≈ one week of reviews.
2. **The provisioning discovery flips the privacy story.** A proxy sees
   every transcript in flight; an entitlement desk sees only subscription
   proofs. For an app whose brand is "your words are nobody's business,"
   option 3 is not just cheaper to run — it is the only server design
   consistent with the marketing copy 0038 already requires rewriting.
3. **An extracted provisioned key is a dead end for attackers.** Cap ≈
   $0.05/week, dies on lapse, revocable individually, and obtaining one
   requires paying Apple more than the inference is worth. This is why App
   Attest stays unnecessary (0039's "don't build it before abuse exists"
   survives another round).
4. **The Worker never becomes a data path**, so its failure modes are
   boring: if the desk is down, existing keys keep working (they live on
   devices); only *new* provisios wait. The weekly review of an existing
   subscriber has no dependency on our server at all.
5. **The account balance is the real ceiling.** Per-key caps bound each
   user; the OpenRouter account balance + auto-top-up-off bounds the world.
   Total worst case = balance, chosen by us, monthly.
6. **PCC unchanged as the destination.** When iOS 27 + entitlement land,
   `PCCWriter` outranks `.provisioned` in the resolver and the desk quietly
   serves a shrinking pre-27 tail until it serves nobody.

## Options And Tradeoffs

| | Key in app | Proxy Worker | **Entitlement desk + provisioned keys** | PCC (when available) |
|---|---|---|---|---|
| Our infra | none | every request | **once per renewal** | none |
| Sees user content | n/a | **yes (in flight)** | **never** | Apple only |
| Blast radius of extraction | whole account | n/a (no key ships) | **~$0.05/week, revocable** | n/a |
| Paid gate | none | JWS per request | **JWS at issuance** | App Store via Apple |
| Weekly cadence | client-side only (bypassable) | Worker rate limit | **OpenRouter weekly reset + issuance policy** | Apple's per-user quota |
| Model A/B, config swap | app update | server config | server config (key + model hint at issuance) | SPM/package |
| Verdict | **reject** | fallback if provisioning disappoints | **build** | **endgame** |

Worth naming the proxy's one advantage: per-request control (exact model
pinning, prompt server-side, request shaping). With provisioned keys the
prompt ships in the app and model choice is client-side config from the
desk's response. Acceptable: the prompt is not a secret (it is barely
half the product — the digest design is), and model pinning by desk-issued
config covers the A/B need. If OpenRouter someday allows restricting a
provisioned key to specific models, even better; ⚠️ not currently a
documented feature — the per-key cap is the real control.

### Rate policy, concretely

- OpenRouter: `limit` = cost of ~3 generations (headroom for retries and
  model-price drift), `limit_reset: weekly`.
- Desk: issues at most one key per `originalTransactionId`; re-issues only
  on lapse/renewal or explicit rotate; keeps a KV row
  `originalTransactionId → keyHash, expiresDate` (bookkeeping, not
  identity — no name, no email, nothing but Apple's opaque id).
- App: still schedules weekly (0038's notification + reconcile pattern);
  the caps are the backstop, not the scheduler.

## Recommendation

Ship in three moves; each is small and none blocks the lab.

1. **StoreKit 2 first** (app-side, no server): one subscription product,
   purchase + entitlement state, `jwsRepresentation` plumbed to where the
   writer can send it. This is also the paywall work the product needs
   regardless of AI.
2. **The entitlement desk**: one Worker, two routes —
   `POST /key` (JWS in → verify offline → provision capped weekly key →
   return it) and `POST /rotate` (same, deleting the old key). KV for the
   transaction→key bookkeeping. Global protections: account balance as the
   world-ceiling, alerting on provisioning velocity.
   **Spike Apple's Node library on Workers first**; if it fights the
   runtime, fall back to the App Store Server API call.
3. **App wiring**: `.provisioned` key source for `OpenRouterWriter`
   (Keychain-stored, this-device), lazy re-provision on 401/lapse, resolver
   order PCC → provisioned → template once Track B lands.

```mermaid
sequenceDiagram
  participant App
  participant Desk as Worker (desk)
  participant AS as Apple (offline verify)
  participant OR as OpenRouter

  Note over App: first run after subscribe (or key 401s)
  App->>Desk: POST /key { jws }
  Desk->>AS: verify signature chain + expiresDate + productId
  Desk->>OR: POST /api/v1/keys { limit: ~$0.05, limit_reset: weekly }
  OR-->>Desk: sk-or-v1-… (capped)
  Desk-->>App: key (stored in Keychain)
  Note over App,OR: every Sunday thereafter, zero desk involvement
  App->>OR: weekly digest, directly
  OR-->>App: review
```

## Example Code

**The desk's core, in full** (the entire server, minus the verify library):

```js
// Entitlement desk (0043). Sees subscription proofs, never review content.
export default {
  async fetch(req, env) {
    if (req.method !== "POST") return new Response("no", { status: 405 });
    const { jws } = await req.json();

    // Apple-signed, offline-verified: valid chain, our bundle + product,
    // not expired. This IS the paid gate; there are no accounts.
    const txn = await verifyAppleJWS(jws, env);           // spike: Apple's lib on Workers
    if (!txn || txn.expiresDate < Date.now()) {
      return new Response("not entitled", { status: 403 });
    }

    // One live key per subscription. Re-issue only replaces.
    const existing = await env.KV.get(`txn:${txn.originalTransactionId}`);
    if (existing) await deleteKey(existing, env);          // rotate-on-reissue

    const key = await fetch("https://openrouter.ai/api/v1/keys", {
      method: "POST",
      headers: { authorization: `Bearer ${env.MANAGEMENT_KEY}`,
                 "content-type": "application/json" },
      body: JSON.stringify({
        name: `am-${txn.originalTransactionId}`,
        limit: 0.05,                    // ~3 generations of headroom
        limit_reset: "weekly",          // the cadence, enforced by OpenRouter
      }),
    }).then(r => r.json());

    await env.KV.put(`txn:${txn.originalTransactionId}`, key.hash,
                     { expirationTtl: 60 * 60 * 24 * 400 });
    return Response.json({ key: key.key, model: env.REVIEW_MODEL });
  },
};
```

**The app side is a key source, not a new writer:**

```swift
/// Production key source (0043): a per-install OpenRouter key minted by the
/// entitlement desk against this subscription's Apple-signed JWS, capped at
/// pennies per week. Same client, same wire format as the lab's BYOK path;
/// review content goes device → OpenRouter directly, never through our server.
enum ProvisionedKey {
    static func current() -> String? { KeychainItem.get("openrouter.provisioned") }

    @MainActor
    static func obtain(jws: String) async throws -> String { /* POST /key */ }

    /// On 401/403 from OpenRouter: lapse, revocation, or cap tampering.
    /// Re-verify entitlement and re-provision; template floor covers the gap.
    static func refresh() async { ... }
}
```

## Risks And Open Questions

- ⚠️ **Apple's Node library on Workers is a spike, not a fact.** x509 chain
  validation on edge runtimes burned us in 0039's App Attest research. The
  difference: Apple maintains this one, and the fallback (App Store Server
  API over HTTPS with an ES256 WebCrypto JWT) is fully workable, just adds
  an Apple round trip per issuance — which happens ~once per renewal, so
  even the slow path is fine.
- **Key sprawl.** One OpenRouter key per subscriber; thousands of
  subscribers = thousands of keys. The management API lists and deletes;
  a weekly cron prunes keys whose KV row expired. ⚠️ Unverified: any
  OpenRouter cap on keys-per-account — ask before scale, irrelevant before
  ~1K subs.
- **Client-side prompt.** With no proxy, the system prompt ships in the
  binary and a determined user can read it. Accepted: it is editorial, not
  secret; the lint and digest design are where correctness lives. Revisit
  only if prompt extraction becomes an actual problem.
- **Refund abuse.** Subscribe, extract key, refund. The key survives until
  next issuance touch or prune. Worst case: $0.05/week until the weekly
  prune reads lapsed state. Ceiling: pennies. Lazy verification stays
  justified; App Store Server Notifications remain the upgrade if ever
  needed.
- **The desk is a mint.** Compromise of the management key = attacker can
  mint capped keys against our balance. Mitigations: it lives only in
  Worker secrets, the account balance is the world-ceiling, auto-top-up
  stays off, and provisioning velocity alarms. This is the one secret in
  the whole design; treat it like the crown jewels it is.
- **Family Sharing / multi-device**: same `originalTransactionId` on two
  devices → second device's issuance rotates the first's key → first
  re-provisions on its next 401. Self-healing but chatty; if it thrashes,
  key per (txn, device-salt) with a per-txn count cap of 2.
- **Open: free tier now or later?** The DeviceCheck 2-bit "trial consumed"
  mechanism is sketched and cheap, but every free review is pure marketing
  spend (0038). Decide when pricing is decided; nothing here blocks either
  answer.
- **Open: does `.worker` proxy mode ever get built?** Only if provisioning
  disappoints in practice (limits too coarse, key sprawl painful). The
  0039 client architecture keeps it a small addition, not a rewrite.

## Implementation Checklist

**Move 1 — StoreKit (app, no server)**
- [ ] Define the subscription product; StoreKit 2 purchase + entitlement state
- [ ] Surface `jwsRepresentation` + `originalTransactionID` to the Review module
- [ ] Paywall surface for the review feature (reuse the Pro scaffold)

**Move 2 — the entitlement desk (Worker)**
- [ ] Spike: Apple `app-store-server-library-node` under `nodejs_compat` ⚠️; fallback = App Store Server API (ES256 via WebCrypto)
- [ ] `POST /key`: verify JWS (chain, bundle, product, expiry) → provision key (`limit` ≈ 3 generations, `limit_reset: weekly`) → KV bookkeeping → return key + model hint
- [ ] Rotate-on-reissue (delete old key first); `POST /rotate` alias
- [ ] Weekly prune cron: delete keys for lapsed/expired KV rows
- [ ] Account hygiene: auto-top-up off, balance = chosen world-ceiling, provisioning-velocity alert
- [ ] Management key in Worker secrets only

**Move 3 — app wiring**
- [ ] `ProvisionedKey` source (Keychain, this-device) + obtain/refresh flow
- [ ] `OpenRouterWriter` reads provisioned key outside DEBUG; 401/403 → refresh → template floor for the gap
- [ ] Resolver order: PCC (when Track B lands) → provisioned → template
- [ ] Consent screen copy (0038 Stage 4) gains its strongest sentence: review content goes directly to the provider, never through our servers

**Later / conditional**
- [ ] DeviceCheck 2-bit free-trial gate, if a free taste ships
- [ ] App Store Server Notifications V2, only if lazy verification proves insufficient

## Validation Checklist

- [ ] Valid JWS → key issued; expired JWS → 403; wrong bundle/product → 403 (desk tests)
- [ ] Issued key generates a review end-to-end from a device build with no BYOK key present
- [ ] Same `originalTransactionId` re-issuance rotates: old key 401s, new key works
- [ ] A key at its weekly `limit` is refused by OpenRouter and the app falls to the template without error UI
- [ ] Key visible in OpenRouter dashboard with correct limit and weekly reset; prune cron removes a lapsed key
- [ ] Extracted-key drill: the key from a jailbroken-style dump spends ≤ the cap, then stops; deleting it kills it immediately
- [ ] Desk logs contain no digest content and no PII beyond `originalTransactionId` (inspect)
- [ ] Worker down: an already-provisioned device still generates Sunday's review
- [ ] Measured: issuance p95 latency; worst-case monthly exposure = account balance, documented in the repo

## References

- [0038 — AI Weekly Reviews](0038_%5B_%5D_AI_WEEKLY_REVIEWS.md) — the original survey; embedded-key rejection, spend-ceiling doctrine, consent gates
- [0039 — Weekly Review Writer Stack](0039_%5B_%5D_WEEKLY_REVIEW_WRITER_STACK.md) — writer architecture, App Attest deferral, PCC endgame
- [0041 — Reflection Log In The Digest](0041_%5B_%5D_REFLECTION_LOG_IN_THE_DIGEST.md) — why the payload is now too personal to transit a proxy casually
- [OpenRouter — provisioning API keys](https://openrouter.ai/docs/features/provisioning-api-keys) · [per-user keys with limits](https://openrouter.zendesk.com/hc/en-us/articles/51680687417499) · [limits reference](https://openrouter.ai/docs/api_reference/limits)
- [Apple — App Store Server Library (Node)](https://apple.github.io/app-store-server-library-node/classes/SignedDataVerifier.html) · [jwsRepresentation](https://developer.apple.com/documentation/storekit/verificationresult/jwsrepresentation-21vgo) · [simplifying with the server library](https://developer.apple.com/documentation/appstoreserverapi/simplifying-your-implementation-by-using-the-app-store-server-library)
