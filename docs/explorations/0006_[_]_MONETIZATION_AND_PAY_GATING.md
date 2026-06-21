# Attention Mirror — Monetization & Pay Gating

> **Status:** Exploration. Settles the payment stack (RevenueCat vs. StoreKit
> direct), the pricing, and the tier structure for the Pro features defined
> across [0001](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)–[0005](0005_%5B_%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md).
> Pairs with [0007 — Viral Social Distribution](0007_%5B_%5D_VIRAL_SOCIAL_DISTRIBUTION.md)
> (the acquisition loop that feeds this funnel).

> **Implemented (scaffold, this pass):** a togglable Pro entitlement, a value-first paywall, mirror + app-limit gating, **Pro-lapse read-only mode + restore**, and a Settings hub. Deferred (needs an account): real billing via RevenueCat/StoreKit.

## Problem Statement

Every prior doc gates its richest features behind "Pro" — the mirror
(sparklines, the git‑open‑log heatmap), unlimited target apps, custom question
paths and packs ([0003](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)),
check‑in packs ([0004](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)),
web/NSFW modes ([0002](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md)). This
doc answers *how we actually charge*:

- **Payment infrastructure** — Apple StoreKit 2 directly, or a layer like
  **RevenueCat** (the user's stated bias, for ease of entitlements, paywall
  components, and "taxes/chargebacks")? Is the overhead worth it?
- **Price** — $0.99/mo? More? Monthly vs. annual? A one‑time/lifetime purchase?
- **Tiers** — just Free + Pro (the user's lean), or multiple paid tiers?

## Executive Summary

- **Use RevenueCat on top of StoreKit 2.** The user's bias is well‑founded: it's
  the pragmatic indie standard, **free until $2,500 monthly tracked revenue, then
  1% of gross** ([RevenueCat pricing 2026](https://costbench.com/software/subscription-billing/revenuecat/)).
  For a pre‑revenue app the overhead is **literally $0** until it's working, and
  the value is real: server‑side **entitlements**, **remote paywall config + A/B
  testing**, prebuilt **paywall UI**, analytics, and a clean cross‑platform path.
- **One important correction:** in the IAP model **Apple already handles tax
  collection/remittance and refunds/chargebacks** — that's not RevenueCat's job.
  RevenueCat's real value is the **entitlement/receipt‑validation layer** (so you
  don't run a validation server) plus **paywall experimentation and analytics**.
  Worth knowing so we adopt it for the right reasons.
- **Apple takes 15%, not 30%, for us.** As a new/small developer we qualify for
  the **App Store Small Business Program** (≤ $1M proceeds/year → **15%**)
  ([Apple SBP](https://developer.apple.com/app-store/small-business-program/)).
  So net of Apple + RevenueCat we keep roughly **~84%** of revenue.
- **Tiers: Free + a single Pro.** Resist multiple paid tiers at launch (decision
  overload, ops complexity). Free = the core intervention + basic logging; Pro =
  *the mirror and everything rich*. Leave a `Pro+` lane open for later.
- **Pricing: don't charge $0.99/mo.** It underprices the value, signals "cheap,"
  and the category supports more (one sec €3.99/mo·€14.99/yr·€99 lifetime; Opal
  ~$20/mo; Clearspace ~$35/yr). Recommend **~$4.99/mo, ~$29.99/yr (anchored so
  annual feels obvious), + a ~$79–99 lifetime**, and **lead with annual behind a
  7‑day free trial.**
- **Free trials are non‑negotiable.** RevenueCat's 2025 benchmarks (75k apps,
  $10B+): **trial‑to‑paid runs ~50–60%**, while **direct‑purchase paywalls (no
  trial) convert at only ~2–4% of installs**, and the **first renewal is the
  biggest churn cliff** ([State of Subscription Apps 2025](https://www.revenuecat.com/state-of-subscription-apps-2025/),
  [2026 benchmarks summary](https://www.revenuecat.com/blog/growth/subscription-app-trends-benchmarks-2026/)).
  Annual plans blunt that cliff.
- **Paywall philosophy must match the product's ethics.** This is a
  non‑shaming, awareness‑first app (0002/0004/0005). The paywall should be
  **value‑first and honest** — let people feel the free intervention, then reveal
  *their own mirror* behind Pro (the data is the aha) — **no dark patterns, no
  fake countdowns, no guilt.**

## Current State In The Repository

Still pre‑code; this concretizes seams the prior docs already named:

- **0001's `Paywall/` (StoreKit 2)** and the `isPro` flags on `TargetApp`/buttons
  ([0001 code](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md))
  are where the entitlement check lives — now backed by RevenueCat.
- **0003** gates create/import/customize behind Pro and proposes a **Pro‑lapse
  policy** (custom content goes read‑only, never deleted) — the entitlement layer
  must support that gracefully.
- **0004** packs and **0002** web/NSFW modes are Pro; **0005**'s mirror dashboard
  is the headline Pro surface and the paywall's best demo.
- [`README.md`](../../README.md): "free = intervention; Pro = the mirror." This doc
  fills in the numbers.

Proposed addition:

```
AttentionMirror/
  Paywall/
    Entitlements/     # RevenueCat SDK wrapper -> single `isPro` source of truth
    PaywallView/      # value-first paywall (RevenueCat remote-config + A/B)
    Restore/          # restore purchases, Pro-lapse handling (0003)
```

## External Research

### Payment stack: RevenueCat vs. StoreKit 2 direct

- **RevenueCat pricing:** free under **$2,500 MTR**, then **1% of gross MTR**;
  because the 1% is on gross (pre‑Apple‑commission), the effective net rate is
  ~**1.43%** at scale ([CostBench](https://costbench.com/software/subscription-billing/revenuecat/),
  [StoreKit 2 vs RevenueCat 2026](https://theswiftk.it.com/blog/storekit-2-vs-revenuecat-ios-subscriptions)).
- **What RevenueCat buys you:** cross‑platform entitlements, **server‑side
  receipt validation** (no validation server to run/secure), **remote paywall
  configuration + A/B testing**, prebuilt **Paywalls** UI, subscription
  analytics, and integrations. "For most indie developers, RevenueCat + StoreKit 2
  is the pragmatic choice: fast to implement, free to start, scales."
- **What StoreKit 2 direct buys you:** no third‑party fee ever, fewer
  dependencies, full control — at the cost of building entitlement state, receipt
  validation, and any paywall experimentation yourself. Reasonable to migrate to
  *later*, once revenue justifies the engineering.
- **What neither changes:** **Apple** runs the actual transaction, **collects and
  remits sales tax/VAT**, and **processes refunds/chargebacks** in the IAP model.

### Commission: the Small Business Program

- **15%** (not 30%) on paid apps, IAP, and subscriptions for developers with
  **≤ $1M proceeds** in the prior calendar year; **new developers qualify**
  ([Apple SBP](https://developer.apple.com/app-store/small-business-program/),
  [RevenueCat: the 15% fee](https://www.revenuecat.com/blog/engineering/small-business-program/)).

### Pricing & conversion benchmarks (RevenueCat 2025)

- Median prices **flat YoY**; the **top quartile got pricier**. Median across
  subscription apps clusters around a few $/month with annual at a discount.
- **Trial‑to‑paid ~50–60%** median; **no‑trial direct paywalls ~2–4% of installs**.
- **First renewal = biggest churn**: weekly **30–50%**, monthly **15–40%** →
  **annual + trial** is the resilient structure
  ([State of Subscription Apps 2025](https://www.revenuecat.com/state-of-subscription-apps-2025/),
  [RocketShip summary](https://www.rocketshiphq.com/revenuecat-state-of-subscription-apps-2025-summary/)).

### Direct competitors (from 0001)

| App | Monthly | Annual | Lifetime | Free tier |
|---|---|---|---|---|
| **one sec** | €3.99 | €14.99 | €99.99 | 1 app |
| **Opal** | ~$19.99 | — | — | limited |
| **Clearspace** | ~$12.99 | ~$34.99 | — | some |

one sec is the closest analog and proves **annual + lifetime** works in this
exact niche.

## Key Findings

1. **RevenueCat is the right call for the right reasons.** Adopt it for
   entitlements + paywall A/B + analytics + cross‑platform optionality — *not*
   for taxes/chargebacks (Apple's domain). $0 until $2.5k MTR makes it free to
   start.
2. **Keep tiers simple: Free + Pro.** Multiple paid tiers add decision friction
   and support load with little upside pre‑scale. Reserve `Pro+` for a future
   power‑user/creator bundle.
3. **Price for value, lead with annual + trial.** $0.99/mo is a mistake; ~$4.99/mo
   with a discounted annual behind a free trial matches benchmarks and the
   category, and annual fights the first‑renewal churn cliff.
4. **Offer lifetime to capture the subscription‑averse** (one sec proves demand).
   It also smooths early cash flow.
5. **The mirror *is* the paywall.** The most persuasive paywall is the user's own
   data partially revealed — value‑first, never coercive, on‑brand with the
   non‑shaming ethos.
6. **The viral share/Wrapped feature should be *free*** (see 0007) — it's the top
   of the funnel; gating it would throttle acquisition. Pro is the *ongoing depth*.

## Options And Tradeoffs

### Payment stack

```mermaid
flowchart TD
    UI["Paywall UI (value-first)"] --> RC["RevenueCat SDK\n(entitlements, A/B, analytics)"]
    RC --> SK["StoreKit 2"]
    SK --> AP["Apple IAP"]
    AP --> Tax["Apple: tax collection + remittance"]
    AP --> Ref["Apple: refunds / chargebacks"]
    AP --> Comm["Apple commission: 15% (Small Business Program)"]
    RC --> Ent["single isPro source of truth -> gates 0002-0005 features"]
    style RC fill:#d6f5d6,stroke:#2e7d32
    style Tax fill:#eef,stroke:#558
    style Ref fill:#eef,stroke:#558
```

| Dimension | **RevenueCat + StoreKit 2 (recommend)** | StoreKit 2 direct |
|---|---|---|
| Cost | $0 < $2.5k MTR, then ~1% gross | $0 ever (just Apple's cut) |
| Receipt validation / entitlements | ✅ managed | ❌ build + host yourself |
| Remote paywall + A/B | ✅ built‑in | ❌ DIY |
| Analytics | ✅ subscription dashboards | ❌ DIY |
| Cross‑platform (future Android/web) | ✅ same entitlements | ❌ re‑implement |
| Dependencies / lock‑in | one SDK | none |
| Best for | **shipping fast, experimenting on pricing** | squeezing fees at scale |

### Tier structure

| | **Free** | **Pro (recommend single tier)** |
|---|---|---|
| Reflection at launch (reasons, dismiss) | ✅ | ✅ |
| Basic local logging | ✅ | ✅ |
| **The mirror** (sparklines, git‑open‑log heatmap, 0005) | preview only | ✅ full |
| Unlimited target apps / web / NSFW modes (0002) | 1–2 apps | ✅ unlimited |
| Custom paths, packs, gallery (0003) | use first‑party | ✅ create/import |
| Check‑in packs (0004) | 1 starter | ✅ all |
| "Apps in Review" / share cards (0007) | ✅ **free (viral)** | ✅ + deeper |

> Rejected: 3‑tier "Basic/Plus/Premium." It fragments the value story and the
> codebase's entitlement checks for marginal ARPU. Revisit only if a clear
> power‑user/creator bundle emerges.

### Price points

```mermaid
flowchart LR
    A["Monthly ~$4.99\n(flexibility, higher churn)"] --> P{Plan mix}
    B["Annual ~$29.99\n(~$2.50/mo, low churn) — DEFAULT"] --> P
    C["Lifetime ~$79–99\n(subscription-averse, cash now)"] --> P
    P --> Trial["7-day free trial on subs\n(50–60% vs 2–4% conversion)"]
    style B fill:#d6f5d6,stroke:#2e7d32
    style Trial fill:#d6f5d6,stroke:#2e7d32
```

### Subscription lifecycle the entitlement layer must handle

```mermaid
stateDiagram-v2
    [*] --> Free
    Free --> Trial: start 7-day trial
    Trial --> Active: converts
    Trial --> Free: cancels (Pro-lapse -> read-only, 0003)
    Active --> BillingRetry: payment fails
    BillingRetry --> Active: recovered (grace period)
    BillingRetry --> Lapsed: not recovered
    Lapsed --> WinBack: offer / re-subscribe
    WinBack --> Active
    Lapsed --> Free
    Active --> Lifetime: upgrades (optional)
    Lifetime --> [*]
```

## Recommendation

**Adopt RevenueCat + StoreKit 2; ship a single Free/Pro split; price at ~$4.99/mo
and ~$29.99/yr behind a 7‑day free trial with annual as the default, plus a
~$79–99 lifetime; keep the paywall value‑first and honest.**

1. **Stack:** wrap RevenueCat behind one `Entitlements` service exposing a single
   `isPro` (and `proLapsed`) the whole app reads. Configure products in App Store
   Connect; mirror them in RevenueCat "offerings."
2. **Tiers:** Free + Pro only. Implement the Pro‑lapse read‑only behavior (0003)
   in the entitlement wrapper.
3. **Pricing:** monthly $4.99, annual $29.99 (shown as "~$2.50/mo, save ~50%"),
   lifetime $79–99; **annual pre‑selected**; **7‑day free trial** on subs.
4. **Paywall:** value‑first — trigger when the user taps into *their own mirror*
   (the aha), using RevenueCat **remote config + A/B** to test copy, price, and
   trial length without shipping. No countdowns, no shame.
5. **Acquisition link:** keep the **share/Wrapped feature free** (0007); it's the
   funnel, Pro is the conversion.
6. **Enroll in the Small Business Program** (15%) before launch.
7. **Defer:** StoreKit‑direct migration (only worth it past ~$100k+ MTR), `Pro+`
   tiering, and any web/Android billing until those platforms exist.

## Example Code

> Illustrative, not compile‑checked.

**Single entitlement source of truth (RevenueCat behind a thin wrapper):**

```swift
import RevenueCat

@MainActor @Observable final class Entitlements {
    static let shared = Entitlements()
    private(set) var isPro = false
    private(set) var proLapsed = false        // drives 0003 read-only mode

    func configure() {
        Purchases.configure(withAPIKey: Secrets.revenueCatKey)
        Task { await refresh() }
    }
    func refresh() async {
        guard let info = try? await Purchases.shared.customerInfo() else { return }
        let wasPro = isPro
        isPro = info.entitlements["pro"]?.isActive == true
        proLapsed = wasPro && !isPro          // lapsed -> keep data, lock authoring
    }
    func purchase(_ pkg: Package) async throws {
        _ = try await Purchases.shared.purchase(package: pkg)
        await refresh()
    }
    func restore() async { try? await Purchases.shared.restorePurchases(); await refresh() }
}
```

**Gating a feature (reads the single flag — same everywhere):**

```swift
struct MirrorDashboard: View {
    @State private var ent = Entitlements.shared
    var body: some View {
        if ent.isPro { FullMirror() }                 // 0005 heatmap + sparklines
        else { MirrorPreview().overlay(alignment: .bottom) { PaywallCTA() } }  // value-first
    }
}
```

**Value‑first paywall surfaced from the user's own data:**

```swift
struct PaywallCTA: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("See your full mirror").font(.headline)
            Text("Your trends, your patterns — no judgment.").font(.footnote)
                .foregroundStyle(.secondary)
            // RevenueCat remote-configured paywall (A/B: price, trial, copy)
            Button("Start 7-day free trial") { /* present RevenueCatUI.PaywallView */ }
                .buttonStyle(.borderedProminent)
        }.padding()
    }
}
```

## Risks And Open Questions

- **RevenueCat 1% at scale.** Past ~$100k+ MTR the fee adds up. **Mitigation:**
  it's free until $2.5k MTR; revisit StoreKit‑direct only when revenue funds the
  engineering.
- **Trial abuse / low trial conversion.** Trials can be gamed or convert poorly if
  the aha isn't shown first. **Mitigation:** value‑first paywall (show the mirror),
  A/B trial length, standard Apple trial‑eligibility rules.
- **Pro‑lapse UX (0003).** Mishandling can feel punitive (lost data) — against our
  ethos. **Mitigation:** read‑only, never delete; gentle re‑subscribe prompt.
- **Subscription fatigue.** Some users reflexively reject subs. **Mitigation:**
  the lifetime option; honest framing.
- **Pricing uncertainty.** $4.99 vs $3.99 vs $6.99 is empirical. **Mitigation:**
  ship A/B from day one via RevenueCat remote config; let data decide.
- **Ethical paywall line.** A wellbeing app using manipulative paywalls is
  self‑undermining and a review risk. **Mitigation:** no dark patterns; transparent
  pricing; easy cancel.
- **Open question — regional pricing.** Use App Store Connect price tiers /
  RevenueCat per‑region; localize the lifetime especially.
- **Open question — student/hardship pricing?** Possible discount (one sec offers
  50% student) — aligns with the wellbeing mission; decide post‑launch.

## Implementation Checklist

- [ ] Enroll in the **App Store Small Business Program** (15%).
- [ ] Create products in **App Store Connect**: monthly ($4.99), annual ($29.99,
      7‑day trial), lifetime (non‑consumable, ~$79–99).
- [ ] Integrate **RevenueCat**; define the `pro` entitlement + an "offering."
- [ ] Build the **`Entitlements`** wrapper exposing `isPro` / `proLapsed`; make it
      the single source the app reads.
- [ ] Replace all `isPro` placeholders (0001–0005) with the wrapper.
- [ ] Build the **value‑first paywall** triggered from the mirror; wire RevenueCat
      **remote config + A/B** (price, trial length, copy).
- [ ] Implement **restore purchases** and the **Pro‑lapse read‑only** behavior
      (0003).
- [ ] Keep **share/Wrapped free** (0007).
- [ ] Add subscription **lifecycle handling** (trial, grace/billing‑retry,
      win‑back) via RevenueCat.
- [ ] Configure **regional price tiers**.

## Validation Checklist

- [ ] A new user can start a **7‑day free trial**, gets Pro features immediately,
      and is charged only after the trial.
- [ ] `isPro` flips correctly across purchase, restore, expiry, and refund; one
      flag drives every gated feature (0002–0005).
- [ ] **Annual is pre‑selected** and shown with an effective monthly + savings;
      **lifetime** purchases unlock Pro permanently and survive reinstall/restore.
- [ ] On lapse, the user keeps all data and the mirror but **can't author/import**
      (0003) — and is offered re‑subscribe, never shamed.
- [ ] The paywall renders from RevenueCat remote config; changing price/copy/trial
      requires **no app update**; an A/B variant can be assigned.
- [ ] No dark patterns: cancel is easy, pricing is clear, no fake urgency.
- [ ] Small Business Program shows the **15%** rate in App Store Connect.

## References

- Payment stack:
  [StoreKit 2 vs RevenueCat 2026](https://theswiftk.it.com/blog/storekit-2-vs-revenuecat-ios-subscriptions) ·
  [RevenueCat pricing 2026](https://costbench.com/software/subscription-billing/revenuecat/)
- Commission:
  [Apple Small Business Program](https://developer.apple.com/app-store/small-business-program/) ·
  [RevenueCat: the 15% fee guide](https://www.revenuecat.com/blog/engineering/small-business-program/)
- Benchmarks:
  [State of Subscription Apps 2025](https://www.revenuecat.com/state-of-subscription-apps-2025/) ·
  [2026 benchmarks in 10 minutes](https://www.revenuecat.com/blog/growth/subscription-app-trends-benchmarks-2026/) ·
  [RocketShip summary](https://www.rocketshiphq.com/revenuecat-state-of-subscription-apps-2025-summary/)
- Internal: [0001](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0003](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md) ·
  [0007 — Viral Social Distribution](0007_%5B_%5D_VIRAL_SOCIAL_DISTRIBUTION.md)
```
