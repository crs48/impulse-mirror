# Anonymous Telemetry and the Attention Corpus

## Problem Statement

Drop the absolutist privacy promise and build real instrumentation. Three
outcomes are wanted, in ascending order of difficulty:

1. **Make sure the app works** — crashes, hangs, and the silent failures
   [`0051`](0051_[_]_BUG_TRACKING_CRASH_AND_FAILURE_LOGGING.md) catalogued, off
   the device and in front of us fast enough to fix.
2. **Catch bugs and understand usage** — which flows people finish, where they
   drop, whether the weekly review is ever opened.
3. **Build a corpus worth writing about** — anonymous usage data good enough to
   support [`0008`](0008_[_]_RESEARCH_BLOG_AND_DATA_JOURNALISM.md)'s
   OkTrends-style posts on *where people are actually spending their attention*.

The stated constraint is "anonymize as much as possible." That phrase is doing a
lot of work, and the whole exploration turns on taking it literally, because for
**this** app the third outcome is not the same kind of request as the first two.

Product analytics for a normal app means *"which screen did they tap."* Here,
the data that makes a blog post worth reading is **which app someone reached
for, at what hour, because they felt lonely, and whether they went in anyway.**
That is not screen telemetry. That is an intimate psychological record, and it
is the exact substance the product exists to keep private. Any design that
treats streams 1–3 as one pipe with one toggle will either under-collect (no
blog) or over-collect (the product becomes the thing it critiques).

There is also a factual correction to make up front, and it changes the framing
of the whole task. **The promise being "removed" is already three-quarters
gone.** The absolute wording no longer exists in the shipping copy;
[`Principles.astro:5`](../../site/src/components/Principles.astro) now reads *"No
account, no profile, no selling your data, nothing that tracks you across the
web"*; the site already runs **Plausible and Sentry**; and — most importantly —
**there is already a server, and the app already talks to it**:
[`ProvisionedKey.swift:18`](../../AttentionMirror/Review/ProvisionedKey.swift)
POSTs a StoreKit receipt to `attention-mirror-desk.up.railway.app`. Meanwhile
[`Faq.tsx:10`](../../site/src/components/Faq.tsx) still tells users *"there's no
account, no server behind it."*

So this is not "give up a principle." It is **finish a migration that already
started, and make the published copy true again** — while deciding, deliberately,
how much anonymity to buy and what it costs.

> **Model note (2026-07-25, the 0045 merge).** This exploration was written
> against the old `Attempt` model, which stored a per-reach `canonicalKey`
> (reason bucket) and `secondsToDecide`. The 0045 `Reach`/`Open` model has
> neither: the reflection is free text only (no bucket is collected from the
> user, and the on-device tagger's derived buckets are unvalidated — not
> honest to publish as self-reported), and decision timing is not recorded.
> Consequently the corpus currently sends every cell with `reason: none` and
> the deliberation slot filled with the constant placeholder `quick` (chosen
> so the deployed server's strict schema needs no change; being constant, it
> carries zero signal and is excluded from analysis per
> `RESEARCH_METHODOLOGY.md`). The live dimensions are app × hour × reach/open
> counts. The wire shape, server vocabularies, consent flow, and publish
> gates all stand, entirely untouched.
> **Open decision, needs a sync-up:** whether the reason dimension returns
> (validated tagger + a user-visible confirmation, an optional quick-pick, or
> not at all) and whether decision timing is worth re-adding to the model.
> Until then, `RESEARCH_METHODOLOGY.md` carries the same note for anything
> published.

## Executive Summary

Split telemetry into **three streams with three different consent bases, three
retention policies, and three destinations.** Collapsing them is the only real
way to get this wrong.

```mermaid
flowchart TB
    subgraph DEV["On device"]
        E1["Crash / hang / FailureLog<br/><small>0050's ledger</small>"]
        E2["Flow events<br/><small>screen reached, step completed</small>"]
        E3["Weekly digest<br/><small>already computed for the review</small>"]
    end

    subgraph G["Consent gates — separate, revocable"]
        G1{{"Stream 1: Operational<br/><b>opt-out</b><br/>legitimate interest"}}
        G2{{"Stream 2: Product<br/><b>opt-out</b><br/>legitimate interest"}}
        G3{{"Stream 3: Research<br/><b>explicit opt-in</b><br/>GDPR Art. 9"}}
    end

    subgraph OUT["Destination"]
        S1["Sentry Cocoa (EU)<br/><small>no PII, no replay</small>"]
        S2["TelemetryDeck<br/><small>no stable device id</small>"]
        S3["<b>Our corpus</b><br/>Railway + Postgres<br/><small>closed-vocab codes only</small>"]
    end

    E1 --> G1 --> S1
    E2 --> G2 --> S2
    E3 --> G3 --> S3
    S3 --> K{{"k-anonymity gate<br/>k ≥ 50"}}
    K --> BLOG["Blog posts / charts"]

    style G3 fill:#ffebee,stroke:#c62828,stroke-width:3px
    style S3 fill:#fff3e0,stroke:#e65100,stroke-width:2px
    style K fill:#e8f5e9,stroke:#2e7d32,stroke-width:2px
```

**The recommendation in one paragraph.** For **stream 1**, add **Sentry Cocoa**
(EU region, `sendDefaultPii = false`, no session replay) alongside the MetricKit
and `FailureLog` work from [`0051`](0051_[_]_BUG_TRACKING_CRASH_AND_FAILURE_LOGGING.md)
— crash latency in minutes rather than a day is worth an SDK once the promise no
longer forbids one. For **stream 2**, use **TelemetryDeck** (Apple-native,
double-hashed identifiers, no ATT prompt) for coarse flow counters, with
**no free text ever** in an event payload. For **stream 3**, do **not** buy a
product — **own the corpus** on the `server/` stack that already exists (Railway,
Postgres, Drizzle, zod env, pino redaction, CI), because a SaaS aggregate
dashboard cannot support the analysis a blog post needs.

The anonymity design rests on one observation about this codebase: **everything
worth aggregating is already a closed vocabulary, and everything dangerous is
free text.** `CanonicalReason.catalog` is 13 fixed keys; `SchemeRegistry` is 33
known apps; `Attempt.outcome` is two values; the hour is a bucket. Whereas
`reasonLabel` is the user's own words, journal transcripts are essays, and
`webTarget.host` is an arbitrary domain — i.e. a fingerprint. So the rule writes
itself and can be enforced by the **type system** rather than by code review:
**the research payload is a fixed-shape tuple of enum codes plus a bucketed
hour. If a value isn't drawn from a closed vocabulary, it cannot be in the
payload.** Submit it **once a week, in aggregate**, piggybacking the Sunday
close-out that [`WeeklyReviewCoordinator`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift)
already runs — so there is no event stream, no timing side channel, and no
stable device identifier.

Two findings shape this more than any tooling choice. First, **the research
stream is probably GDPR Article 9 special-category data.** The reason taxonomy
includes `lonely`, `anxious`, and `avoidance`, and the app **already writes
`HKStateOfMind` samples to Apple Health**
([`StateOfMindBridge.swift`](../../AttentionMirror/Probes/StateOfMindBridge.swift))
— it already treats this as health data. The ICO's test is intent-based: if you
intend to infer something in a special category, it *is* Article 9 data. "People
reach for Instagram when they're lonely" is precisely that inference. So stream 3
needs **explicit, unbundled, revocable consent**; legitimate interest is not
available to it. Second, **differential privacy is the wrong tool at our scale
and adopting it would be privacy theater.** Local DP noise grows with √N and the
literature notes a billion reports can miss signals present in a million; at
hundreds or low thousands of users LDP destroys the signal while producing an
impressive-sounding claim. The honest mechanisms here are **data minimization,
closed vocabularies, no identifier, coarse buckets, and a k-anonymity gate at
publish time.**

Net effect: crashes surface in minutes, product questions become answerable,
the blog gets a real dataset — and the strongest remaining privacy claim is one
we can actually defend: *we never learn who you are, and we never store a
sentence you wrote.*

## Current State In The Repository

### The promise, as actually shipped today

The absolutist wording in the prompt is **not** what the site says any more —
[`0015`](0015_[_]_OBSERVABILITY_ANALYTICS_AND_CONSENT.md)'s Phase 0 copy rewrite
landed. What remains is a partly-migrated set of claims, one of which is now
false:

| Location | Claim today | Status |
|---|---|---|
| [`Principles.astro:5`](../../site/src/components/Principles.astro) | "No account, no profile, no selling your data, nothing that tracks you across the web" | **Survives** all three streams — none of them is cross-web tracking or profile-building |
| [`Faq.tsx:10`](../../site/src/components/Faq.tsx) | "there's no account, **no server behind it**" | **Already false** — see below |
| [`Faq.tsx:14`](../../site/src/components/Faq.tsx) | "The app has no analytics and sends nothing on its own" | True today; must change |
| [`privacy.md:20`](../../site/src/pages/privacy.md) | "The app collects no analytics and sends nothing on its own" | True today; must change |
| `privacy.md` § "What we never do" | "No analytics inside the app" | Must change |
| `privacy.md` § "Changes" | "this page will be updated **before** that happens, and any new collection in the app will be clearly **opt-in**" | **A binding commitment** on sequencing *and* on opt-in |

That last row is the most consequential line in the repo for this work. The
policy does not merely describe current behaviour; it **promises a process**.
Shipping a build that collects before the page is updated breaks the policy
regardless of what the build collects.

### There is already a server, and the app already calls it

[`AttentionMirror/Review/ProvisionedKey.swift`](../../AttentionMirror/Review/ProvisionedKey.swift):

```swift
static var deskBaseURL: URL {
    URL(string: "https://attention-mirror-desk.up.railway.app")!
}
...
var req = URLRequest(url: deskBaseURL.appendingPathComponent("v1/key"))
```

The entitlement desk from [`0044`](0044_[_]_ENTITLEMENT_SERVER_ON_RAILWAY.md) is
real code with real infrastructure, and it **stores a per-subscription row
keyed by `original_transaction_id`**
([`server/drizzle/0000_careless_silvermane.sql`](../../server/drizzle/0000_careless_silvermane.sql)):

```sql
CREATE TABLE "entitlements" (
    "original_transaction_id" text PRIMARY KEY NOT NULL,
    "key_hash" text, "product_id" text NOT NULL, ...);
CREATE TABLE "audit_events" (
    "kind" text NOT NULL, "original_transaction_id" text NOT NULL, "at" timestamptz ...);
```

`original_transaction_id` is a **stable, persistent, per-Apple-ID identifier**.
It is entirely appropriate for an entitlement ledger — but it means the server
already holds a durable pseudonym for every paying user. **The research corpus
must never share a database transaction, a request, or a joinable column with
that table.** If it can be joined, the corpus is pseudonymous, not anonymous,
and Apple's "Data Not Linked to You" label is unavailable.

### The site is already instrumented

- [`site/src/layouts/Base.astro:22,48`](../../site/src/layouts/Base.astro) —
  Plausible, gated on `PROD && PUBLIC_PLAUSIBLE_DOMAIN`.
- [`site/package.json:15`](../../site/package.json) — `@sentry/browser ^10.59.0`.

So *"instrumentation is incompatible with this brand"* is already an argument
the project has had and settled, on the web side, without a cookie banner. The
apps are the holdout.

### The seams that make stream 3 tractable

This is the part that makes the design cheap rather than a rewrite. The
aggregatable dimensions are **already closed vocabularies**:

| Field | Source | Cardinality | Safe to upload? |
|---|---|---:|---|
| `canonicalKey` | [`CanonicalReason.catalog`](../../AttentionMirror/Core/CanonicalReason.swift) | **13** fixed keys | ✅ enum code |
| app identity | [`SchemeRegistry.known`](../../AttentionMirror/Core/SchemeRegistry.swift) | **33** known apps | ✅ code, `other` otherwise |
| `outcome` | [`Attempt`](../../AttentionMirror/Model/Attempt.swift) | 2 (`opened`/`attempted`) | ✅ |
| `treeId` | `DialogueCatalog` | ~30 fixed ids | ✅ |
| `feeling` | [`FeelingRow`](../../AttentionMirror/Chat/FeelingRow.swift) | small fixed set | ⚠️ Art. 9 — opt-in only |
| `startedAt` → hour | derived | 24 buckets | ✅ bucketed |
| `secondsToDecide` | `Attempt` | continuous | ⚠️ bucket it |
| **`reasonLabel`** | user-typed | **unbounded** | ❌ **never** |
| **journal transcript** | voice/text | **unbounded** | ❌ **never** |
| **`webTarget.host`** | arbitrary domain | **unbounded** | ❌ **never** — a URL is a fingerprint |

Three existing mechanisms should be reused rather than reinvented:

- **`Target.isSensitive`** — [`RealWeekDigest.swift:22`](../../AttentionMirror/Review/RealWeekDigest.swift)
  already filters sensitive targets out of every digest layer (the
  [`0041`](0041_[_]_REFLECTION_LOG_IN_THE_DIGEST.md) privacy floor). The corpus
  filter is the same predicate, already written and already tested.
- **The weekly digest itself** — [`WeeklyReviewCoordinator`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift)
  computes a full week's aggregate every Sunday. The research payload is a
  *redacted projection of an artifact that already exists*, not new collection.
- **`TelemetryConsent`** — [`AttentionMirror/Core/TelemetryConsent.swift`](../../AttentionMirror/Core/TelemetryConsent.swift)
  is already the single consent seam, already `@Observable`, and its doc comment
  already names itself as the place a future backend would read. It needs to
  grow from one `Bool` to three, not be replaced.

And the discipline already exists in the codebase twice:
[`ReviewLint`](../../AttentionMirror/Review/ReviewLint.swift) enforces mechanical
content rules on generated text, and
[`server/test/log.test.ts`](../../server/test/log.test.ts) asserts that `pino`'s
`REDACT_PATHS` actually bite. A "no free text in the corpus payload" test is the
same move a third time.

### What is missing entirely

- No analytics SDK in any app target; no `os.Logger` at all (see
  [`0051`](0051_[_]_BUG_TRACKING_CRASH_AND_FAILURE_LOGGING.md)).
- No consent UI — `TelemetryConsent` has **no `SettingsView` row**, so its one
  flag cannot be flipped by any user.
- [`PrivacyInfo.xcprivacy`](../../AttentionMirror/PrivacyInfo.xcprivacy) declares
  `NSPrivacyCollectedDataTypes` as **empty**, with a comment anticipating this
  exact change: *"If a future version adds automatic crash reporting (e.g. Sentry
  Cocoa), declare Crash Data here."*
- No `server/` route, table, or migration for anything but entitlements.

## External Research

### Privacy-first app analytics, 2026

| Tool | Identifier model | ATT prompt? | Event model | Self-host |
|---|---|---|---|---|
| **TelemetryDeck** | double-hashed, salted | **no** | event-based, Apple-native, ~0.7KB SDK | yes (paid) |
| **Aptabase** | **daily-rotated salt** — cross-day re-identification infeasible | **no** | session + event | yes (OSS) |
| **PostHog** | configurable, person-profiles by default | depends on config | full product analytics + replay + flags | yes |
| Plausible / Fathom | none (web) | n/a | pageview-oriented | yes |

TelemetryDeck is purpose-built for Apple platforms and its double-hashed
identifiers are designed to avoid consent dialogs; it is event-based, which
Plausible-style tools are not
([TechConcepts: TelemetryDeck vs Firebase](https://techconcepts.org/blog/privacy-first-analytics-telemetrydeck-vs-firebase),
[analytics-alternatives: TelemetryDeck review](https://analytics-alternatives.com/tools/telemetrydeck/)).
Aptabase's **daily-rotated salt** is the more aggressive design and yields
"Data Not Collected" App Store labels without ATT
([Aptabase](https://repocloud.io/details/Aptabase/)). PostHog is a broader
platform that needs more configuration to reach the same posture
([PostHog: best GDPR-compliant analytics tools](https://posthog.com/blog/best-gdpr-compliant-analytics-tools)).

The rotated-salt design has a cost that the marketing doesn't dwell on: **if
cross-day re-identification is impossible, cross-day retention is
unmeasurable.** Day-2 retention and "did they come back next week" are not
recoverable from a corpus with no stable key. That is a genuine tradeoff to
accept knowingly, not a footnote.

### Apple's bar for "Data Not Linked to You"

To declare collected data *not linked*, a developer must strip direct
identifiers before collection and must not re-link afterward — and Apple's bar
is strict: if the data could be re-linked, **including via a pseudonymous ID
held on your own server**, it is not unlinked
([Apple: App privacy details](https://developer.apple.com/app-store/app-privacy-details/),
[Apple Support: privacy information on the App Store](https://support.apple.com/en-us/102399)).

Separately, data types are optional to disclose only when the data is **not used
for tracking** — not linked with third-party data for advertising and not shared
with a data broker. None of the three streams does either, so **`NSPrivacyTracking`
stays `false` and no ATT prompt is required** — but Crash Data and Product
Interaction must still be declared.

This is the requirement that rules out the obvious shortcut of keying corpus rows
by `original_transaction_id` or an install UUID.

### Differential privacy — and why it doesn't fit here

Apple adds noise on-device before data leaves, aggregates the noisy reports, and
bounds each data type with a privacy budget ε
([stealthcloud: how Apple and Google add noise](https://stealthcloud.ai/cryptography/differential-privacy/)).
Google's RAPPOR (Chrome, 2014) was the first internet-scale LDP deployment,
using Bloom filters plus randomized response
([Cormode: Local differential privacy in practice](https://dimacs.rutgers.edu/~graham/pubs/papers/ldptutorial.pdf),
[LDP survey](https://arxiv.org/pdf/2008.03686)).

The decisive constraint is statistical: because each client flips its own coins,
the noise standard deviation grows **proportional to √(report count)** — and the
tutorial literature notes that **a billion individuals' reports might miss common
signals present in even up to a million reports**. LDP is a
tens-of-millions-of-clients technology.

Attention Mirror is pre-launch. Applying LDP at hundreds-to-thousands of users
would add noise that swamps every effect we'd want to publish, *while letting us
write "differentially private" in a blog post.* That combination — degraded
signal plus an impressive claim — is worse than not using it, and worse than the
honest alternative.

### Distributed aggregation (Prio / DAP)

The stronger architecture is cryptographic rather than statistical: **Prio**
splits each client report into secret shares sent to **two non-colluding
aggregators**, so neither server ever sees an individual value. Mozilla and ISRG
standardized this as **DAP** at the IETF and deployed it in Firefox with one
aggregator run by Mozilla and one by Divvi Up; MPL-2.0 client and server
libraries exist
([LWN: Divvi Up](https://lwn.net/Articles/983843/),
[Divvi Up in Firefox](https://divviup.org/blog/divvi-up-in-firefox/),
[Mozilla Hacks: OHTTP and Prio in Firefox](https://hacks.mozilla.org/2023/10/built-for-privacy-partnering-to-deploy-oblivious-http-and-prio-in-firefox/)).

DAP is the correct long-term answer and the wrong near-term one: it requires a
**second independent operator** who genuinely does not collude, and it computes
only pre-declared aggregates — you cannot go back and ask a new question of a
DAP deployment, which is exactly what exploratory data journalism does. Note it
as the migration target for the day the corpus matters enough.

### k-anonymity as the publish gate

k-anonymity requires each published class to contain at least *k* individuals, so
any one is indistinguishable from k−1 others; it remains the de-facto minimum
anonymisation standard (the EMA treats it as such), and GDPR mandates no single
k — it is a context and risk judgement
([Immuta: k-anonymity guide](https://www.immuta.com/blog/k-anonymity-everything-you-need-to-know-2021-guide/),
[IEEE: robustness of k-anonymization under GDPR](https://ieeexplore.ieee.org/document/10080616/)).
Google's Privacy Sandbox settled on **k = 50**
([Google: k-anonymity](https://developers.google.com/privacy-sandbox/private-advertising/protected-audience-api/k-anonymity)).

The cost is quantified and should be stated plainly: relative to a threshold of
3, only about **65% of cohorts survive k = 5** and **38% survive k = 10**.
Higher k publishes strictly less. At k = 50, early posts will be able to say
"across all users, `lonely` peaks at 11pm" and will **not** be able to say
"for Pinterest users in Ireland on Tuesdays" — and that is the right trade.

### GDPR Article 9 — the finding that reshapes the consent design

Article 9 covers "data concerning health," and the analysis of *mental* data is
well developed: mental data is any data processable to infer cognitive or
affective states, and digital behavioural technologies increasingly support
reliable associations between data patterns and emotions
([Mental data protection and the GDPR, *J. Law Biosci.*](https://academic.oup.com/jlb/article/9/1/lsac006/6564354)).

The ICO's test is **intent-based**: whether inferred data counts as special
category data depends on whether *you intend to make an inference linked to a
special category* — and if you do, you are processing special category data
**regardless of how confident you are that the inference is correct**
([ICO: what is special category data?](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/lawful-basis/special-category-data/what-is-special-category-data/)).
Article 9 requires **explicit** consent — a clear affirmative statement naming
the specific categories, which **cannot be inferred from tapping "Accept"** on a
general terms screen
([Momentum: GDPR consent for health data](https://www.themomentum.ai/blog/gdpr-consent-requirements-health-data)).

There is a counter-reading worth recording: mood data is arguably *not* sensitive
where the link to health cannot be established. But we cannot lean on it, for a
reason internal to our own code — the app **already writes mood to Apple Health**
as `HKStateOfMind`, and the whole editorial premise of
[`0008`](0008_[_]_RESEARCH_BLOG_AND_DATA_JOURNALISM.md) is publishing exactly
that inference. We have declared our intent in both the code and the roadmap.

**Consequence:** the research stream cannot ride on legitimate interest, cannot
be bundled with the operational toggle, and cannot be a pre-ticked box.

## Key Findings

1. **The promise is already three-quarters gone, and one claim is already
   false.** [`Faq.tsx:10`](../../site/src/components/Faq.tsx) says "no server
   behind it" while [`ProvisionedKey`](../../AttentionMirror/Review/ProvisionedKey.swift)
   POSTs to Railway. Fixing that is a correctness task independent of everything
   else here.
2. **`privacy.md` binds the *sequence*, not just the content** — update the page
   **before** the collecting build ships, and make new app collection **opt-in**.
   The policy's own words constrain the rollout.
3. **The three streams are genuinely different data**, and only one is hard.
   Stream 3's payload is app + emotional reason + hour, which is the product's
   private core.
4. **Stream 3 is probably Article 9 special-category data.** The taxonomy has
   `lonely`/`anxious`; the app already writes `HKStateOfMind`; the blog's premise
   *is* the inference. Explicit, unbundled, revocable consent — no shortcuts.
5. **Differential privacy is the wrong tool at this scale.** LDP noise grows
   ~√N; a technology for tens of millions of clients. Adopting it pre-launch
   would be privacy theater that also destroys the signal.
6. **k-anonymity is the right gate, and it must bind at publish time, not
   collection time.** k = 50, with the honest admission that higher k publishes
   less (≈38% of cohorts survive even k = 10).
7. **Apple's "not linked" bar forbids a stable server-side pseudonym** — which
   forbids the easy implementation, and which the existing `entitlements` table
   makes an active hazard rather than a hypothetical.
8. **Anonymity costs retention.** No stable key means no cohort retention curve.
   Accept it explicitly rather than discovering it after the fact.
9. **The codebase makes the safe design cheap.** Every aggregatable dimension is
   already a closed vocabulary; `isSensitive` already exists as the exclusion
   predicate; the weekly digest is already computed. Stream 3 is a *projection of
   an existing artifact*, not new collection — which is both a privacy argument
   and an engineering one.
10. **Weekly aggregate submission removes a side channel nobody asks about.**
    Real-time event upload leaks *when the user is on their phone* — itself the
    product's data. One batched payload per week leaks nothing about timing.
11. **A SaaS dashboard cannot produce a blog post.** Streams 1–2 should be bought;
    stream 3 must be owned, and `server/` already has the right shape.

## Options And Tradeoffs

### A. Crash and error reporting (stream 1)

| Option | Latency | Privacy posture | Cost |
|---|---|---|---|
| MetricKit only (status quo + 0050) | ~1 day | best — no SDK, on-device | free |
| **Sentry Cocoa, EU, no PII, no replay** | minutes | good — declared, scrubbed, no replay | free tier → paid |
| TelemetryDeck only | n/a | good | no real crash grouping |
| PostHog + replay | minutes | **worst** — replay is a recording of the UI | free tier |

**Recommended: MetricKit + Sentry Cocoa.** Session Replay is an explicit
non-adoption: a recording of this app's UI is a recording of someone's
reflections. Keep MetricKit — it covers users who decline everything, and it is
the Mac app's only first-party channel (see
[`0051`](0051_[_]_BUG_TRACKING_CRASH_AND_FAILURE_LOGGING.md)).

### B. Product analytics (stream 2)

| Option | Identifier | Retention measurable? | Verdict |
|---|---|---|---|
| **TelemetryDeck** | double-hashed salted | coarse | **Recommended** — Apple-native, no ATT |
| Aptabase | daily-rotated salt | no | Strong alternative; pick if "no cross-day linkage" matters more than retention |
| PostHog | person profiles | yes | Rejected — profiles are the thing we promise not to build |
| Roll our own | ours | our choice | Rejected for stream 2; effort belongs in stream 3 |

### C. Anonymization mechanism for the corpus (stream 3) — the consequential choice

| Mechanism | Re-identification risk | Signal quality at N≈1k | Effort | Verdict |
|---|---|---|---|---|
| Raw events + install UUID | **high** | best | low | ❌ forfeits "not linked" |
| Rotating-salt pseudonym | medium | good | low | ❌ still a pseudonym on our server |
| **No id + weekly aggregate + closed vocab + k-anon publish gate** | **low** | good | medium | ✅ **Recommended** |
| + local differential privacy | low | **destroyed** | high | ❌ theater at this N |
| DAP / Prio, two aggregators | lowest | good | **very high** | ⏳ migration target |

The recommended row wins because it removes the identifier **and** the free text
**and** the timing channel, using primitives the repo already has — rather than
adding cryptography or noise on top of a payload that was never minimized.

```mermaid
flowchart LR
    subgraph BAD["What we do NOT send"]
        B1["reasonLabel<br/><small>user's own words</small>"]
        B2["journal transcripts<br/><small>voice / text</small>"]
        B3["webTarget.host<br/><small>a URL is a fingerprint</small>"]
        B4["exact timestamps"]
        B5["any device / install id"]
        B6["sensitive targets<br/><small>isSensitive == true</small>"]
    end
    subgraph GOOD["The whole payload"]
        G1["app code<br/><small>33 known + 'other'</small>"]
        G2["reason code<br/><small>13 fixed keys</small>"]
        G3["outcome<br/><small>2 values</small>"]
        G4["hour bucket<br/><small>0…23</small>"]
        G5["counts"]
    end
    BAD -.->|"excluded by type,<br/>not by review"| X["✗"]
    GOOD --> Y["✓ one weekly row"]
    style BAD fill:#ffebee,stroke:#c62828
    style GOOD fill:#e8f5e9,stroke:#2e7d32
```

### D. Where the corpus lives

| Option | Analysis freedom | Effort | Verdict |
|---|---|---|---|
| **Own it — Railway + Postgres + Drizzle** | full SQL | medium | ✅ the stack already exists |
| TelemetryDeck / PostHog as the corpus | dashboard queries only | none | ❌ can't write OkTrends from a funnel chart |
| Static aggregates in a repo file | full, versioned, auditable | low | ✅ good *companion* — publish the aggregates |
| DAP aggregators | pre-declared aggregates only | very high | ⏳ later |

Publishing the k-anonymised aggregate table into the repo alongside each post is
worth doing regardless: it makes the methodology auditable, which
[`0008`](0008_[_]_RESEARCH_BLOG_AND_DATA_JOURNALISM.md) already identifies as
the brand.

### E. The consent model

| Option | Art. 9 defensible? | Verdict |
|---|---|---|
| One "share diagnostics" toggle covering all three | ❌ bundled | No |
| Two (operational + research) | ⚠️ product analytics smuggled in | No |
| **Three independent, revocable toggles; research default OFF** | ✅ | **Recommended** |
| Onboarding wall | ✅ but hostile, and depresses opt-in | No |

```mermaid
stateDiagram-v2
    [*] --> Default
    Default --> Operational: install (opt-out, disclosed in onboarding)
    note right of Default
        Streams 1+2 ON by default (legitimate interest,
        no identifier, no content). Stream 3 always OFF
        until an explicit, separate, informed opt-in.
    end note
    Operational --> Contributing: user opts IN to research
    Contributing --> Operational: user opts OUT
    Contributing --> Purged: "delete my contributions"
    Purged --> Operational
    Operational --> Silent: user opts out of everything
    Silent --> Operational: re-enable
    note right of Purged
        Withdrawal must delete future contributions AND
        stop inclusion in unpublished aggregates. Already
        published k-anonymised aggregates cannot be
        unmixed — the consent copy must say so plainly.
    end note
```

## Recommendation

**Three streams, three consents, three retention policies. Buy streams 1–2, own
stream 3. Anonymize by minimizing and by removing the identifier — not by adding
noise. Gate publication on k ≥ 50. Update the privacy policy first, because it
promises exactly that.**

Phased so the risky part comes last and the copy correction comes first:

```mermaid
flowchart LR
    P0["<b>0. Copy truth</b><br/>fix 'no server',<br/>rewrite policy"]
    P1["<b>1. Stream 1</b><br/>Sentry Cocoa EU<br/>+ MetricKit (0050)"]
    P2["<b>2. Consent UI</b><br/>3 toggles,<br/>TelemetryConsent grows"]
    P3["<b>3. Stream 2</b><br/>TelemetryDeck,<br/>closed-vocab events"]
    P4["<b>4. Stream 3</b><br/>weekly aggregate,<br/>own corpus"]
    P5["<b>5. Publish gate</b><br/>k≥50, methodology,<br/>first post"]
    P0 --> P1 --> P2 --> P3 --> P4 --> P5
    style P0 fill:#e3f2fd,stroke:#1565c0
    style P4 fill:#fff3e0,stroke:#e65100,stroke-width:2px
    style P5 fill:#e8f5e9,stroke:#2e7d32
```

**0. Make the copy true, before any collecting build.** Fix
[`Faq.tsx:10`](../../site/src/components/Faq.tsx)'s "no server" claim — it is
wrong *today*, entitlement desk or not. Then rewrite `privacy.md`,
`Faq.tsx:14`, and `privacy.md` § "What we never do" to describe the three
streams. Keep [`Principles.astro`](../../site/src/components/Principles.astro)
**unchanged** — "no profile, nothing that tracks you across the web" survives all
three streams intact, and it is the promise actually worth keeping.

**1. Stream 1 — operational.** Sentry Cocoa, EU DSN, `sendDefaultPii = false`,
**no session replay**, `beforeSend` dropping anything but frames and versions.
Keep MetricKit and route [`0051`](0051_[_]_BUG_TRACKING_CRASH_AND_FAILURE_LOGGING.md)'s
`FailureLog` codes to Sentry as messages — `FailureCode` is a closed vocabulary
by construction, so the ledger is already safe to transmit. **This is where the
weekly-review failures from 0050 finally become visible to us rather than to
nobody.**

**2. Consent UI.** Grow `TelemetryConsent` from one `Bool` to three, add the
Settings section it has never had, and disclose streams 1–2 during onboarding
(opt-out) while leaving stream 3 off behind a separate, informed, Article-9-grade
ask. Add "delete my contributions."

**3. Stream 2 — product.** TelemetryDeck. A closed `AnalyticsEvent` enum —
signals only, **no free-text parameters, ever**, enforced by the type not by
discipline.

**4. Stream 3 — the corpus.** One `POST /v1/contribute` per device per week,
fired from the Sunday close-out, carrying a fixed-shape tuple of enum codes and
bucketed hours, with `isSensitive` targets excluded and web targets excluded
entirely. **No identifier of any kind.** Server-side: a table that shares no
joinable column with `entitlements`, a separate DB user, and an ingest route
that logs no IP.

**5. The publish gate.** A `k >= 50` HAVING clause between the corpus and any
chart, a standing methodology + selection-bias statement (0008 already calls for
this), and the k-anonymised aggregate committed to the repo beside each post.

**Explicitly deferred:** local differential privacy (wrong at this N), DAP/Prio
(needs a second non-colluding operator; the target once the corpus matters),
PostHog and any session replay (a recording of this UI is a recording of a
reflection), and any per-user retention metric (the price of having no
identifier).

## Example Code

### 1. Consent — three scopes, not one

```swift
import Foundation

/// The three telemetry scopes (0052). Separate because they are legally and
/// ethically different, not because separate toggles look thorough:
///
/// - `.operational` / `.product` — no identifier, no content, disclosed in
///   onboarding, opt-OUT. Legitimate interest.
/// - `.research` — app + emotional reason + hour. The reason taxonomy includes
///   `lonely` and `anxious`, and the app already writes HKStateOfMind, so this
///   is very likely GDPR Art. 9 special-category data. It therefore requires
///   EXPLICIT, unbundled, revocable consent and is ALWAYS off until asked for.
enum TelemetryScope: String, CaseIterable {
    case operational = "telemetry.operational"
    case product     = "telemetry.product"
    case research    = "telemetry.research"

    /// Streams 1–2 default on (disclosed, no identifier). Stream 3 never does.
    var defaultsOn: Bool { self != .research }
}

@MainActor
@Observable
final class TelemetryConsent {
    static let shared = TelemetryConsent()

    private var enabled: [TelemetryScope: Bool]

    private init() {
        let store = UserDefaults.standard
        enabled = Dictionary(uniqueKeysWithValues: TelemetryScope.allCases.map { scope in
            // `object(forKey:)` so an untouched scope falls back to its default
            // rather than to `false` — `bool(forKey:)` can't tell them apart.
            let stored = store.object(forKey: scope.rawValue) as? Bool
            return (scope, stored ?? scope.defaultsOn)
        })
    }

    func isEnabled(_ scope: TelemetryScope) -> Bool { enabled[scope] ?? scope.defaultsOn }

    func set(_ scope: TelemetryScope, _ on: Bool) {
        enabled[scope] = on
        UserDefaults.standard.set(on, forKey: scope.rawValue)
        if scope == .research && !on { ResearchContribution.stopAndForget() }
    }
}
```

### 2. The corpus payload — anonymity by type, not by review

```swift
import Foundation

/// The ONLY shape that may leave the device for research (0052).
///
/// Every field is drawn from a closed vocabulary or is a coarse bucket. There is
/// deliberately no `String` anywhere in this struct and no identifier of any
/// kind: no install UUID, no IDFV, no rotating salt, no `originalTransactionId`.
/// That is what earns Apple's "Data Not Linked to You" — their bar excludes
/// re-linking via a pseudonym we hold server-side, and `server/`'s `entitlements`
/// table already holds one, so the corpus must be joinless by construction.
///
/// One payload per device per WEEK, sent from the Sunday close-out. A per-event
/// stream would leak when the user is on their phone — itself the product's data.
struct ResearchPayload: Codable, Equatable {
    /// Bump when the shape changes; the server rejects unknown versions rather
    /// than coercing them.
    let schema = 1

    /// ISO week, not a date — "2026-W30". Coarser than a timestamp on purpose.
    let week: String
    /// Marketing version only. No build number, no device model, no OS point
    /// release: the triple (model, OS, locale) is a fingerprint.
    let appVersion: String
    /// The platform, so iOS and Mac trends are separable. Two values.
    let platform: Platform

    /// The week's reaches, bucketed. Never a log, never a row per reflection.
    let cells: [Cell]

    enum Platform: String, Codable { case iOS, macOS }

    /// One aggregated bucket: "8 reaches for app 3 at hour 23 because `lonely`,
    /// 6 of which opened." A count, not an event.
    struct Cell: Codable, Equatable {
        let app: AppCode        // 33 known + .other — NEVER a display name
        let reason: ReasonCode  // the 13 CanonicalReason keys + .none
        let hour: Int           // 0…23
        let reaches: Int
        let opens: Int
        /// Decision time as a bucket, never seconds: <5s, 5–30s, 30s+.
        let deliberation: Deliberation
    }
}

/// Known apps as an enum so an unknown or user-typed app collapses to `.other`
/// instead of leaking a name. Generated from SchemeRegistry.known (33 entries).
enum AppCode: String, Codable { case instagram, youtube, reddit, tiktok /* … */, other }

/// Mirrors CanonicalReason.catalog exactly — 13 keys, closed. A custom
/// free-text reason arrives here already canonicalized by CanonicalTagger;
/// `reasonLabel` (the user's own words) has no representation in this file.
enum ReasonCode: String, Codable {
    case bored, seeking, habit, avoidance, lonely, anxious, tired
    case connect, desire, notification, `break`, checking, other
    case none   // no reason picked
}

enum Deliberation: String, Codable { case quick, considered, long }
```

### 3. Building the payload from the digest that already exists

```swift
extension ResearchPayload {
    /// Project the week the review already computed into the research shape.
    ///
    /// This is the privacy argument *and* the engineering one: nothing new is
    /// collected. The digest exists because the user asked for a weekly review;
    /// this is a strictly lossy redaction of it.
    ///
    /// Exclusions, in order of importance:
    ///  1. `isSensitive` targets — the 0041 privacy floor, already applied
    ///     upstream by RealWeekDigest and re-asserted here.
    ///  2. ALL web targets — a domain is unbounded and effectively a fingerprint.
    ///  3. Unknown apps → `.other`, so no display name can escape.
    ///  4. Every free-text field: reasonLabel, transcripts, journal entries.
    @MainActor
    static func build(from attempts: [Attempt], week: String) -> ResearchPayload? {
        let eligible = attempts.filter { a in
            a.webTarget == nil                              // (2)
                && !(a.target?.isSensitive ?? true)         // (1) — nil ⇒ exclude
                && a.isCountedReach
        }
        guard !eligible.isEmpty else { return nil }

        // Group into cells so the payload carries counts, never rows.
        struct Key: Hashable {
            let app: AppCode; let reason: ReasonCode
            let hour: Int; let deliberation: Deliberation
        }
        var buckets: [Key: (reaches: Int, opens: Int)] = [:]
        for a in eligible {
            let key = Key(app: AppCode(displayName: a.target?.displayName),   // (3)
                          reason: ReasonCode(rawValue: a.canonicalKey ?? "") ?? .none,
                          hour: Calendar.current.component(.hour, from: a.startedAt),
                          deliberation: .init(seconds: a.secondsToDecide))
            var cell = buckets[key] ?? (0, 0)
            cell.reaches += 1
            if Outcome.allOpens.contains(a.outcome) { cell.opens += 1 }
            buckets[key] = cell
        }

        return ResearchPayload(
            week: week,
            appVersion: Bundle.main
                .infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
            platform: platformNow(),
            cells: buckets.map { key, v in
                Cell(app: key.app, reason: key.reason, hour: key.hour,
                     reaches: v.reaches, opens: v.opens, deliberation: key.deliberation)
            }.sorted { ($0.app.rawValue, $0.hour) < ($1.app.rawValue, $1.hour) })
    }
}

private extension AppCode {
    /// Unknown or user-typed names collapse to `.other`. The registry is the
    /// allowlist; anything off it is not a value we're willing to learn.
    init(displayName: String?) {
        guard let name = displayName?.lowercased(),
              let known = AppCode(rawValue: name) else { self = .other; return }
        self = known
    }
}

private extension Deliberation {
    init(seconds: Double) {
        self = seconds < 5 ? .quick : (seconds < 30 ? .considered : .long)
    }
}
```

### 4. Submission — piggybacking the Sunday close-out

```mermaid
sequenceDiagram
    participant U as User
    participant C as WeeklyReviewCoordinator
    participant P as ResearchPayload
    participant S as server /v1/contribute
    participant DB as corpus table

    U->>C: first foreground after Sunday 18:00
    C->>C: generateIfDue() — the review the user asked for
    C->>C: consent.isEnabled(.research)?
    Note over C: off ⇒ stop here. Nothing built, nothing queued.
    C->>P: build(from: attempts, week:)
    Note over P: sensitive + web excluded,<br/>unknown apps → .other,<br/>no free text, no id
    P->>S: POST once, no auth header, no cookie
    Note over S: no IP logged, no id column,<br/>separate DB user from entitlements
    S->>DB: INSERT cells
    DB-->>U: (nothing comes back)
    Note over C: On failure: retry next week only.<br/>A retry queue keyed by device<br/>would reintroduce an identifier.
```

```swift
enum ResearchContribution {
    /// Fire-and-forget, once a week, only with explicit consent.
    ///
    /// No auth header and no device id — so a failed submission cannot be
    /// retried "for that device" without inventing the identifier we just
    /// refused. A dropped week is an acceptable loss; a pseudonym is not.
    @MainActor
    static func submitIfConsented(attempts: [Attempt], week: String) async {
        guard TelemetryConsent.shared.isEnabled(.research),
              let payload = ResearchPayload.build(from: attempts, week: week)
        else { return }

        var req = URLRequest(url: corpusURL.appendingPathComponent("v1/contribute"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(payload)
        // Errors are logged locally (0050's FailureLog) and never retried.
        _ = try? await URLSession.shared.data(for: req)
        Log.diagnostics.notice("research: contributed week \(week, privacy: .public)")
    }

    /// Withdrawal. There is no id to delete server-side by design, so the honest
    /// promise is "we stop, immediately and forever" — not "we erase." The
    /// consent copy must say exactly that, because already-published
    /// k-anonymised aggregates cannot be unmixed.
    static func stopAndForget() {
        UserDefaults.standard.removeObject(forKey: "research.lastContributedWeek")
    }
}
```

### 5. The corpus schema — joinless by construction

```mermaid
erDiagram
    ENTITLEMENTS {
        text original_transaction_id PK "stable Apple pseudonym"
        text key_hash
        timestamptz expires_at
    }
    CONTRIBUTIONS {
        serial id PK
        text week "ISO week, e.g. 2026-W30"
        text app_version
        text platform
        timestamptz received_at "date-truncated, not exact"
    }
    CELLS {
        serial id PK
        int contribution_id FK
        text app_code "closed vocabulary"
        text reason_code "closed vocabulary"
        int hour "0-23"
        int reaches
        int opens
        text deliberation
    }
    CONTRIBUTIONS ||--o{ CELLS : has
    ENTITLEMENTS }|..|{ CONTRIBUTIONS : "NO JOIN KEY — deliberate"
```

```sql
-- server/drizzle/0001_corpus.sql
-- The research corpus (0052). Note what is ABSENT: no device id, no install
-- uuid, no original_transaction_id, no IP, no exact timestamp. There is no
-- column by which a row could be joined to `entitlements`, which is what makes
-- Apple's "Data Not Linked to You" defensible rather than aspirational.
CREATE TABLE "contributions" (
  "id"          serial PRIMARY KEY NOT NULL,
  "week"        text NOT NULL,
  "app_version" text NOT NULL,
  "platform"    text NOT NULL,
  -- Date, not timestamp: the arrival *time* would partly reconstruct the
  -- foreground moment we went to the trouble of not sending.
  "received_on" date NOT NULL DEFAULT CURRENT_DATE
);

CREATE TABLE "cells" (
  "id"              serial PRIMARY KEY NOT NULL,
  "contribution_id" integer NOT NULL REFERENCES "contributions"("id") ON DELETE CASCADE,
  "app_code"        text NOT NULL,
  "reason_code"     text NOT NULL,
  "hour"            integer NOT NULL CHECK ("hour" BETWEEN 0 AND 23),
  "reaches"         integer NOT NULL CHECK ("reaches" > 0),
  "opens"           integer NOT NULL CHECK ("opens" >= 0),
  "deliberation"    text NOT NULL
);

-- Enforce the closed vocabularies in the DATABASE, so a client bug or a forged
-- request cannot widen them into free text.
ALTER TABLE "cells" ADD CONSTRAINT "cells_reason_closed"
  CHECK ("reason_code" IN ('bored','seeking','habit','avoidance','lonely',
    'anxious','tired','connect','desire','notification','break','checking',
    'other','none'));
ALTER TABLE "cells" ADD CONSTRAINT "cells_deliberation_closed"
  CHECK ("deliberation" IN ('quick','considered','long'));
```

### 6. The publish gate

```sql
-- Nothing reaches a chart without clearing k-anonymity. k = 50, matching
-- Google's Privacy Sandbox threshold. The cost is real and must be stated in
-- the methodology note: relative to k=3, ~65% of cohorts survive k=5 and ~38%
-- survive k=10, so at k=50 only broad claims are publishable — which is the
-- point, not a limitation to be worked around.
CREATE OR REPLACE VIEW publishable_reason_by_hour AS
SELECT c.reason_code, c.hour,
       SUM(c.reaches) AS reaches,
       SUM(c.opens)   AS opens,
       COUNT(DISTINCT c.contribution_id) AS contributors
FROM cells c
GROUP BY c.reason_code, c.hour
HAVING COUNT(DISTINCT c.contribution_id) >= 50;   -- the gate
```

```mermaid
flowchart LR
    Q["A question<br/><small>'when does lonely peak?'</small>"] --> V["publishable_* view<br/><small>HAVING contributors >= 50</small>"]
    V --> R{"any rows?"}
    R -->|no| S["<b>Say so.</b><br/>'not enough contributors<br/>to answer this yet'"]
    R -->|yes| A["Aggregate table<br/>committed to the repo"]
    A --> B["Blog post + methodology<br/>+ selection-bias statement"]
    style S fill:#fff3e0,stroke:#e65100
    style B fill:#e8f5e9,stroke:#2e7d32
```

### 7. The test that keeps the payload honest

```swift
/// The corpus's whole claim is "closed vocabularies, no free text, no id".
/// Same bet ReviewLint and server/test/log.test.ts already make: a claim that
/// isn't mechanically enforced is a claim that will drift.
@Test func researchPayloadLeaksNoContent() throws {
    // A hostile week: a user-typed reason, a sensitive target, a web target,
    // an app not in the registry.
    let attempts = Fixtures.hostileWeek()
    let payload = try #require(ResearchPayload.build(from: attempts, week: "2026-W30"))
    let json = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)

    // No user-typed reason label may appear, in any form.
    for label in attempts.compactMap(\.reasonLabel) { #expect(!json.contains(label)) }
    // No sensitive target, and no web host at all.
    for a in attempts where a.target?.isSensitive == true {
        #expect(!json.contains(a.target!.displayName))
    }
    for host in attempts.compactMap(\.webTarget?.host) { #expect(!json.contains(host)) }
    // An unregistered app collapses to `.other` rather than leaking its name.
    #expect(!json.contains("SomeObscureApp"))
    #expect(payload.cells.contains { $0.app == .other })
    // And no identifier smuggled itself in.
    for banned in ["uuid", "identifier", "idfv", "deviceId", "originalTransactionId"] {
        #expect(!json.lowercased().contains(banned.lowercased()))
    }
}
```

## Risks And Open Questions

- **The Article 9 reading is a judgement call, and it should be a lawyer's.** The
  ICO's intent test plus our own `HKStateOfMind` write plus 0008's editorial
  premise make the conservative reading clearly right, but "probably special
  category data" is not a status to ship on a guess. **Open: get this reviewed
  before stream 3 ships.** Streams 1–2 do not depend on the answer and should
  not wait for it.
- **"Delete my contributions" cannot mean erasure**, because there is no
  identifier to delete by — that is the direct cost of the design that earns
  "not linked." The honest promise is *"we stop immediately, and you are never
  in a future aggregate."* If a regulator or a user reasonably expects erasure,
  the only way to offer it is to add a pseudonym, which forfeits the label. **Open,
  and a genuine fork in the road.** Whichever way it goes, the consent copy must
  say precisely what withdrawal does.
- **Weekly aggregation destroys within-week sequence.** No "reached for
  Instagram, bounced, then opened TikTok 30 seconds later." Some of the most
  interesting attention findings are sequential, and this design forecloses them.
  Accepting that now is right; it should be recorded as the price paid.
- **No retention metric.** Without a stable key we cannot say whether users come
  back — arguably the single most important product question. Stream 2's
  double-hashed identifiers give a coarse answer; the corpus gives none. **Open:
  is coarse TelemetryDeck retention enough, or does the product need more than
  the privacy design allows?**
- **The 33-app allowlist biases the corpus toward apps we already thought of.**
  Everything else is `.other`, so a rising app is invisible until we add it — and
  adding it is a client release. That is a real measurement blind spot, and the
  alternative (uploading unknown names) is exactly what we refused.
- **Selection bias will be severe and must be published, not managed.** People
  who install an attention-reflection app and then opt into research are not a
  sample of anyone. 0008 already recommends buying a representative panel to
  quantify the skew; that is not optional if the posts make population claims.
- **`k = 50` may be unreachable for a long time.** With a few hundred users and
  13 reasons × 24 hours, most cells will be empty. The first honest post may be
  "here is what we cannot yet say." Resist the pressure to lower k for a
  publishable chart — and note that `contributors >= 50` counts *contributions*,
  so a single device contributing 50 weeks must not be able to satisfy the gate
  on its own. **Open: the view above counts distinct `contribution_id`, which
  50 weeks from one device would pass — this needs a per-week contributor count
  or a distinct-device notion the schema deliberately lacks. Resolve before the
  first publish.**
- **Sentry can leak content through unexpected doors** — breadcrumbs, view
  hierarchy, error messages built by string interpolation. `sendDefaultPii =
  false` does not cover a `throw MyError("failed to save \(reflection)")`. A
  `beforeSend` allowlist plus an audit of every custom `Error` description is
  required, not optional.
- **Adding an SDK is a supply-chain decision.** Sentry Cocoa and TelemetryDeck
  run in the process that holds every reflection. Pin versions, review changelogs
  before bumping, and keep both out of the Share and Web extensions, which have
  no need for them.
- **The privacy policy's sequencing promise makes this rollout unusually
  brittle.** Any build that collects before the page updates is a broken promise
  even if the collection is exemplary. **Treat the copy change as a release
  blocker with the same weight as a signing failure.**

## Implementation Status

Phases 0–4 are built and merged. **The doc stays `[_]` deliberately** — two
implementation items and seven validation items cannot be done from a
development machine, and checking them off would make the record lie.

**Blocked on the world, not on code:**

- *Publish the first post* and *commit the k-anonymised aggregate table beside
  it* — there is no corpus yet. The publish gate needs 50 contributions over 4
  weeks, which needs shipped users who opt in. Nothing here can be faked.
- *Fill the App Store Connect privacy label* — manual, in App Store Connect. The
  answers are settled and written into `PrivacyInfo.xcprivacy`.
- *Induce a Sentry event and read it in the Sentry UI*, and *confirm opting out
  of `.operational` stops events* — both need a real DSN from an account we do
  not have. `SENTRY_DSN` is empty in the committed config, so the reporter is
  inert until someone fills it in.
- *Confirm the ingest route logs no IP (Railway logs)* — needs a deploy. The
  route logs nothing about the request by construction; that is code-reviewable
  but not yet observed in production.
- *Proxy-capture every request with Charles/mitmproxy*, and *check every claim in
  `privacy.md` against a captured request* — needs an interactive proxy and a
  device. The payload's shape is pinned mechanically instead, by
  `testPayloadJSONHasExactlyTheAgreedKeys`, which is a stronger check than one
  eyeballed capture; the *host set* still wants a real capture before launch.
- *Grep the corpus DB after a test submission* — covered in substance by
  `verify-corpus.sh` group 1, which proves the DB refuses free text outright,
  making "content in the corpus" unreachable rather than merely absent.

**One deviation from the plan, and why.** The doc said to leave
`Principles.astro` unchanged after verifying the three promises. Verification
showed one clause no longer holds: *"Everything you log stays on your device"* is
false once an anonymous tally of reaches can leave, even with consent. It now
reads *"What you write stays on your device"* — narrower, and exactly true. The
other two promises hold unchanged.

**One thing the exploration missed.** Dating apps are in `SchemeRegistry`, so
`tinder`/`hinge`/`bumble` are collectable codes — and "people reach for a dating
app when lonely at 11pm" is an Art. 9 inference about **sex life**, a different
special category from the mood question this doc analysed. They are stored but
withheld from every publish view, in both the SQL and `AppCode`. Revisit only
deliberately.

**Build caveat — RESOLVED (0051).** The packaged build initially hung at
`Resolve Package Graph`: Sentry Cocoa 9.x ships binary xcframework artifacts and
the download stalled at 0 bytes behind a `multiple (2) keychain entries found for
github.com` warning. It completed on a later attempt once the artifacts were in
the shared SPM cache. **Both targets now build with the SDKs compiled and
`Sentry.framework` embedded, and all 193 tests pass against that build.**

Compiling them for the first time immediately caught a second real bug that the
by-hand source audit had missed: `enableUserInteractionTracing`,
`attachScreenshot`, and `attachViewHierarchy` exist only on UIKit platforms
(Sentry gates them behind `(os(iOS) || os(tvOS) || os(visionOS)) &&
!SENTRY_NO_UI_FRAMEWORK`), so referencing them unconditionally broke the Mac
build. They are now `#if`-guarded — there is nothing to switch off on macOS
because the capture does not exist there.

Both bugs were in the same file and neither was reachable without a packaged
build, which is the argument for [`app-ci.yml`](../../.github/workflows/app-ci.yml)
in one sentence.

## Implementation Checklist

### Phase 0 — Make the copy true (blocking, do first)
- [x] Fix [`Faq.tsx:10`](../../site/src/components/Faq.tsx) — remove "no server
      behind it"; describe the entitlement desk accurately. **This is a bug
      today, independent of the rest of this document.**
- [x] Rewrite [`privacy.md`](../../site/src/pages/privacy.md): a section per
      stream, what each collects, the legal basis, retention, and what
      withdrawal actually does.
- [x] Rewrite `Faq.tsx:14` and `privacy.md` § "What we never do" (drop "No
      analytics inside the app"; keep "no accounts, no advertising, no selling,
      no cross-site tracking" — all still true).
- [x] Leave [`Principles.astro`](../../site/src/components/Principles.astro)
      **unchanged**; verify each of the three promises still holds under all
      three streams and record the reasoning in the PR.
- [x] Update `Last updated:` and land this **before** any collecting build.

### Phase 1 — Stream 1, operational
- [x] Add Sentry Cocoa (SPM, pinned) to the iOS and macOS targets only — not the
      Share, WebExt, or Widget targets.
- [x] Configure: EU DSN, `sendDefaultPii = false`, `enableAppHangTracking`, **no
      session replay**, `tracesSampleRate` low, `beforeSend` allowlisting fields.
- [x] Audit every custom `Error`/`CustomStringConvertible` for interpolated user
      content (start with [`ReviewError`](../../AttentionMirror/Review/ReviewWriter.swift)).
- [x] Route [`0051`](0051_[_]_BUG_TRACKING_CRASH_AND_FAILURE_LOGGING.md)'s
      `FailureCode` values to Sentry as messages; keep MetricKit and the local
      ledger.
- [x] Gate all of it on `TelemetryConsent.isEnabled(.operational)`.
- [x] Declare **Crash Data** in [`PrivacyInfo.xcprivacy`](../../AttentionMirror/PrivacyInfo.xcprivacy),
      "Not Linked to You", `NSPrivacyTracking` stays `false`.

### Phase 2 — Consent
- [x] Grow [`TelemetryConsent`](../../AttentionMirror/Core/TelemetryConsent.swift)
      to `TelemetryScope`-keyed storage, preserving the existing
      `telemetry.shareCrashDiagnostics` value as `.operational`.
- [x] Add the Settings section (its first UI ever) — three toggles, plain-language
      copy, a link to the policy.
- [x] Add an onboarding disclosure for streams 1–2 (informative, opt-out).
- [x] Add the separate, explicit research ask — **not** in onboarding, **not**
      pre-ticked, naming the categories collected and what withdrawal does.
- [x] Add "Stop contributing and delete local contribution state."

### Phase 3 — Stream 2, product
- [x] Add TelemetryDeck; configure with no custom user identifier.
- [x] Define a closed `AnalyticsEvent` enum — **no free-text parameters**; a
      test asserting every case's payload is `String`-free.
- [x] Instrument the flows worth knowing: onboarding completion, first target
      added, reflection completed, weekly review opened, card shared.
- [x] Declare **Product Interaction** in the privacy manifest.

### Phase 4 — Stream 3, the corpus
- [x] Add `ResearchPayload` + `AppCode`/`ReasonCode`/`Deliberation` (no `String`
      fields, no identifier).
- [x] Generate `AppCode` from [`SchemeRegistry`](../../AttentionMirror/Core/SchemeRegistry.swift)
      and `ReasonCode` from [`CanonicalReason.catalog`](../../AttentionMirror/Core/CanonicalReason.swift);
      add a test that both stay in sync with their sources.
- [x] Add `ResearchPayload.build(from:week:)` — exclude `isSensitive`, exclude all
      web targets, collapse unknown apps to `.other`.
- [x] Add the hostile-week fixture and `researchPayloadLeaksNoContent`.
- [x] Call `submitIfConsented` from the Sunday close-out in
      [`WeeklyReviewCoordinator`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift)
      — after the review, never blocking it, never retried.
- [x] Server: `server/drizzle/0001_corpus.sql` with the `CHECK` constraints; a
      `POST /v1/contribute` route with a body-size cap and zod validation; **no
      IP logging**; add `received_on` as a date.
- [x] Server: a **separate DB role** for corpus writes with no `SELECT` on
      `entitlements`; assert in a test that no corpus query can join it.
- [x] Add rate limiting on `/v1/contribute` and decide the abuse posture — with
      no auth, the corpus is publicly writable (see Validation).

### Phase 5 — Publishing
- [x] Add the `publishable_*` views with the `k >= 50` gate.
- [x] **Resolve the distinct-contributor question** (one device × 50 weeks must
      not satisfy k=50) before any publish.
- [x] Write the standing methodology + selection-bias statement (0008).
- [ ] Commit the k-anonymised aggregate table beside each post.
- [ ] Publish the first post, including what the data cannot yet support.

## Validation Checklist

### Privacy properties (the ones that matter)
- [ ] **Proxy-capture every request the app makes** (Charles/mitmproxy) across a
      full week's usage; assert the only outbound hosts are the desk, Sentry,
      TelemetryDeck, and the corpus — and that **no request body contains any
      `reasonLabel`, transcript, journal text, or web host**.
- [x] `researchPayloadLeaksNoContent` passes against the hostile-week fixture.
- [x] Encode a payload from a real seeded week and **read the JSON by hand**;
      confirm no `String` field carries anything but enum raw values and the ISO
      week.
- [ ] Grep the corpus DB after a test submission for any value matching a fixture
      app name, reason label, or host: zero rows.
- [x] Attempt to join `cells` to `entitlements` in `psql` as the corpus role —
      must fail on permissions, and there must be no column to join on anyway.
- [ ] Confirm the ingest route logs no IP (inspect Railway logs after a
      submission) and that `pino`'s `REDACT_PATHS` still holds.
- [x] Insert a forged `cells` row with `reason_code = 'i felt terrible today'` —
      must be rejected by the `CHECK` constraint.
- [ ] Induce a Sentry event from a throwing path and read the event JSON in the
      Sentry UI: no reflection content, no breadcrumb carrying user text, no
      replay attached.

### Consent behaviour
- [x] Research is **off** on a fresh install; no `/v1/contribute` request occurs
      across a simulated Sunday close-out.
- [x] Opting in, then closing a week, produces exactly **one** request.
- [x] Opting out mid-week produces **zero** requests at the next close-out.
- [ ] Opting out of `.operational` stops Sentry events (verify no event arrives).
- [x] The existing `telemetry.shareCrashDiagnostics` value migrates to
      `.operational` without resetting a user who had opted in.
- [x] A week where the review fails (0050's `.failed` path) does **not** submit a
      contribution — the corpus must never contain a week the user never saw.

### Correctness and operations
- [x] The weekly close-out still generates the review when the corpus POST fails
      (kill the server, confirm the review appears).
- [x] `AppCode`/`ReasonCode` sync tests fail when a `SchemeRegistry` or
      `CanonicalReason` entry is added — proving drift is caught.
- [ ] Aggregates computed from a seeded multi-device fixture match hand
      calculation.
- [x] The `k >= 50` view returns **nothing** for a fixture with 49 contributors
      and returns rows at 50.
- [x] Rate limiting rejects a flood of forged contributions; document what a
      poisoned corpus would look like and how we'd detect it (distributional
      sanity checks on ingest).
- [ ] App Store Connect privacy label filled: Crash Data + Product Interaction,
      **Not Linked to You**, tracking **off**; no ATT prompt appears at launch.

### Documentation truth
- [ ] Every claim in `privacy.md` matches a captured request, field for field.
- [x] `Faq.tsx` no longer says "no server."
- [x] The three `Principles.astro` promises are each still literally true.
- [x] `PrivacyInfo.xcprivacy`'s comments no longer describe a future that has
      arrived.
- [x] 0015's Phase 3 "deferred Sentry" item is reconciled with what shipped.

## References

### Repository
- [`site/src/pages/privacy.md`](../../site/src/pages/privacy.md) — the policy, including the binding "updated **before**" commitment
- [`site/src/components/Faq.tsx`](../../site/src/components/Faq.tsx) — the now-false "no server" claim
- [`site/src/components/Principles.astro`](../../site/src/components/Principles.astro) — the three promises that survive
- [`site/src/layouts/Base.astro`](../../site/src/layouts/Base.astro), [`site/package.json`](../../site/package.json) — Plausible and Sentry already shipping
- [`AttentionMirror/Review/ProvisionedKey.swift`](../../AttentionMirror/Review/ProvisionedKey.swift) — the app already calls a server
- [`server/drizzle/0000_careless_silvermane.sql`](../../server/drizzle/0000_careless_silvermane.sql) — the stable pseudonym the corpus must not touch
- [`server/src/env.ts`](../../server/src/env.ts), [`server/src/log.ts`](../../server/src/log.ts), [`server/test/log.test.ts`](../../server/test/log.test.ts) — the stack and the redaction-with-a-test pattern
- [`AttentionMirror/Core/TelemetryConsent.swift`](../../AttentionMirror/Core/TelemetryConsent.swift) — the consent seam, still with no UI
- [`AttentionMirror/Core/CanonicalReason.swift`](../../AttentionMirror/Core/CanonicalReason.swift), [`AttentionMirror/Core/SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift) — the closed vocabularies the design rests on
- [`AttentionMirror/Model/Attempt.swift`](../../AttentionMirror/Model/Attempt.swift) — what a reflection records
- [`AttentionMirror/Probes/StateOfMindBridge.swift`](../../AttentionMirror/Probes/StateOfMindBridge.swift) — the app already writes mood to Apple Health
- [`AttentionMirror/Review/RealWeekDigest.swift`](../../AttentionMirror/Review/RealWeekDigest.swift) — the `isSensitive` privacy floor to reuse
- [`AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift`](../../AttentionMirror/Wrapped/WeeklyReviewCoordinator.swift) — the weekly hook to piggyback
- [`AttentionMirror/Review/ReviewLint.swift`](../../AttentionMirror/Review/ReviewLint.swift) — precedent for mechanical content rules
- [`AttentionMirror/PrivacyInfo.xcprivacy`](../../AttentionMirror/PrivacyInfo.xcprivacy) — currently declares zero collection
- [`0007`](0007_[_]_VIRAL_SOCIAL_DISTRIBUTION.md) — the original k-anon + DP aggregation sketch
- [`0008`](0008_[_]_RESEARCH_BLOG_AND_DATA_JOURNALISM.md) — the two-pipeline design and the editorial plan this serves
- [`0015`](0015_[_]_OBSERVABILITY_ANALYTICS_AND_CONSENT.md) — the same problem with the promise intact; this doc is its sequel
- [`0041`](0041_[_]_REFLECTION_LOG_IN_THE_DIGEST.md) — the sensitive-target privacy floor
- [`0044`](0044_[_]_ENTITLEMENT_SERVER_ON_RAILWAY.md) — the server that already exists
- [`0051`](0051_[_]_BUG_TRACKING_CRASH_AND_FAILURE_LOGGING.md) — the on-device failure ledger this exploration gives an egress path

### Apple
- [App privacy details on the App Store](https://developer.apple.com/app-store/app-privacy-details/) — the "Data Not Linked to You" bar
- [About privacy information on the App Store](https://support.apple.com/en-us/102399)

### Tooling
- [TelemetryDeck vs Firebase (TechConcepts)](https://techconcepts.org/blog/privacy-first-analytics-telemetrydeck-vs-firebase) · [TelemetryDeck review](https://analytics-alternatives.com/tools/telemetrydeck/)
- [Aptabase — privacy-first app analytics](https://repocloud.io/details/Aptabase/)
- [PostHog — the 9 best GDPR-compliant analytics tools](https://posthog.com/blog/best-gdpr-compliant-analytics-tools)

### Privacy engineering
- [Cormode — Local differential privacy in practice (tutorial)](https://dimacs.rutgers.edu/~graham/pubs/papers/ldptutorial.pdf) — the √N noise argument
- [Local Differential Privacy and Its Applications: A Comprehensive Survey](https://arxiv.org/pdf/2008.03686) · [Prochlo: strong privacy for analytics in the crowd](https://arxiv.org/pdf/1710.00901)
- [How Apple and Google add noise](https://stealthcloud.ai/cryptography/differential-privacy/) · [Differential privacy, part 3: extraordinary claims (Access Now)](https://www.accessnow.org/differential-privacy-part-3-extraordinary-claims-require-extraordinary-scrutiny/)
- [LWN — Divvi Up: privacy-respecting telemetry aggregation](https://lwn.net/Articles/983843/) · [Divvi Up in Firefox](https://divviup.org/blog/divvi-up-in-firefox/) · [Mozilla Hacks — OHTTP and Prio in Firefox](https://hacks.mozilla.org/2023/10/built-for-privacy-partnering-to-deploy-oblivious-http-and-prio-in-firefox/)
- [Immuta — k-anonymity guide](https://www.immuta.com/blog/k-anonymity-everything-you-need-to-know-2021-guide/) · [Google Privacy Sandbox — k-anonymity](https://developers.google.com/privacy-sandbox/private-advertising/protected-audience-api/k-anonymity) · [IEEE — robustness of k-anonymization under GDPR](https://ieeexplore.ieee.org/document/10080616/)

### Law
- [Art. 9 GDPR](https://gdpr-info.eu/art-9-gdpr/) · [ICO — What is special category data?](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/lawful-basis/special-category-data/what-is-special-category-data/)
- [Mental data protection and the GDPR (*Journal of Law and the Biosciences*)](https://academic.oup.com/jlb/article/9/1/lsac006/6564354)
- [GDPR consent requirements for health data](https://www.themomentum.ai/blog/gdpr-consent-requirements-health-data)
