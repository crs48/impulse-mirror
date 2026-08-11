# Plan Management And The Legal Surface Of A Paid App

## Problem Statement

The paid loop works. A tap on the home card opens the paywall, a purchase
returns a JWS, the desk verifies it and mints a capped key, and Sunday's review
gets written by a real model. `scripts/verify-paid-loop.sh` proves every link
from a verified proof onward, and as of 0068 it proves it twice a run without a
`sleep` anywhere.

What does not exist is everything *around* the purchase.

There is exactly one door to the paywall, and it is only open to people who are
**not** subscribed. Once you have paid, the app never mentions your
subscription again: no plan, no renewal date, no price, no way to switch
monthly to yearly, no way to cancel, no way to restore, no way to ask for a
refund, and nothing at all to say when your card is declined. The paywall
itself carries no link to the Terms of Use and none to the Privacy Policy —
which is not a nicety but the single most-cited reason an auto-renewable
subscription gets rejected under guideline 3.1.2. The Terms of Use on the site
predate the subscription entirely and do not mention auto-renewal, price, or
cancellation. And every legal URL the app would link to currently lives under
`https://crs48.github.io/attention-mirror/`, a project-pages path that is about
to become `https://attentionmirror.app`.

This exploration covers all of it: what a paid app is *required* to say, what a
subscriber is entitled to *do*, the domain move that both depend on, and the
things nobody has asked about yet that will bite in the first week — billing
grace periods, Family Sharing, and the second device.

## Executive Summary

**Recommendation: build a real Subscription screen, keep the bespoke paywall,
and treat the legal links as a launch blocker rather than a polish item.**

Five workstreams, in the order they block a submission:

1. **Legal surface (blocks review).** Terms of Use and Privacy Policy links on
   the paywall; a subscription clause in the site's Terms; the App Store
   Connect metadata fields that mirror them.
2. **Plan management (blocks a good first week).** A `Subscription` section in
   Settings that shows the real status, the renewal date and the price, and
   offers Manage, Switch, Restore and — quietly — Request a refund.
3. **A richer entitlement model.** `isSubscribed: Bool?` cannot express
   "declined card, three days of grace left", which is the one state where the
   app has something useful to say and currently says nothing.
4. **The domain move.** `site/astro.config.mjs` drops its `base`, every
   `/attention-mirror/...` link becomes `/...`, and the app gains its first
   outbound links to the new domain.
5. **The two-device truth.** The desk refuses a second device inside seven days
   and cannot re-emit the key it already minted, because it stores only a hash.
   That is a design consequence, not a bug, and it needs either a decision or a
   sentence of honest copy.

Nothing here changes the data model, the desk's gate, or the review pipeline.
It is all surface — which is precisely why it is easy to leave undone until an
App Review rejection makes it urgent.

## Current State In The Repository

### The one door

```mermaid
flowchart LR
    Home["HomeScroll<br/>TargetsListView.swift:252"] -->|"showInvite:<br/>isSubscribed == false"| Card["WeeklyReviewInviteRow<br/>PaywallView.swift:269"]
    Card -->|tap| Sheet["PaywallView<br/>.sheet, TargetsListView.swift:128"]
    Sheet -->|"Subscribe"| Buy["Entitlement.purchase(_:)"]
    Sheet -->|"Restore a purchase"| Restore["AppStore.sync()"]
    Buy --> Key["ProvisionedKey.obtainEntitled(jws:)"]
    Restore --> Key
    Sheet -.->|"isSubscribed == true"| Dismiss["dismiss()"]

    Settings["SettingsView"] -.->|"nothing"| Sheet
    Diagnostics["WeeklyReviewStatus.describe"] -.->|"a sentence, no button"| Sheet

    style Settings stroke-dasharray: 5 5
    style Diagnostics stroke-dasharray: 5 5
```

- [`AttentionMirror/Targets/TargetsListView.swift:264`](../../AttentionMirror/Targets/TargetsListView.swift) —
  `onInvite: { showPaywall = true }`, the only assignment in the app.
- [`AttentionMirror/Targets/TargetsListView.swift:128`](../../AttentionMirror/Targets/TargetsListView.swift) —
  `.sheet(isPresented: $showPaywall) { PaywallView() }`, the only presentation.
- [`AttentionMirror/Review/PaywallView.swift:19`](../../AttentionMirror/Review/PaywallView.swift) —
  the doc comment claims the screen is "reachable from exactly two places — the
  home card that stands where a review would be, and Settings". **The Settings
  half does not exist.** `grep -rn Paywall AttentionMirror` returns two files.
- [`AttentionMirror/Settings/SettingsView.swift`](../../AttentionMirror/Settings/SettingsView.swift) —
  sections are Mirrors, Privacy, Feedback, a version line, and `#if DEBUG`
  Developer. No subscription anything.

### What the paywall says, and what it omits

[`PaywallView.swift`](../../AttentionMirror/Review/PaywallView.swift) renders a
title, a paragraph explaining that the weekly review is a paid model call and
everything else is free, three `PaywallPoint` rows, both plans with real
localized prices via `Entitlement.products()`, and a cancellation line reading
"Cancel any time in Settings." The action stack is `Restore a purchase` +
`Subscribe — $1.99 a Month`.

Guideline 3.1.2 requires four things in the binary. Three are present:

| Required | Present? | Where |
| --- | --- | --- |
| Title of the subscription | ✅ | `planName(_:)` → "Monthly" / "Yearly" |
| Length of the subscription | ✅ | `periodSuffix(_:)` → "a Month" / "a Year" |
| Price, and per-unit if appropriate | ✅ | `product.displayPrice` |
| **Functional links to Privacy Policy and Terms of Use** | ❌ | nowhere in the app |

The fourth is missing entirely — not just from the paywall but from the whole
binary. The only outbound link in Settings is `mailto:hello@attentionmirror.app`
([`SettingsView.swift:133`](../../AttentionMirror/Settings/SettingsView.swift)).

### What the app knows about a subscription

```swift
// AttentionMirror/Review/Entitlement.swift:126
@Observable final class EntitlementState {
    private(set) var isSubscribed: Bool?   // nil until StoreKit answers
}
```

That is the entire model. It is derived from `currentJWS() != nil`, which walks
`Transaction.currentEntitlements` and returns the first verified transaction
whose `productID` is one of ours. The design note above it is right that this
must not be a source of truth for *minting* — `currentJWS()` is consulted
afresh at every provision — but it is also the only thing any view can read,
and a `Bool?` cannot express:

- which plan (monthly or yearly),
- when it renews, and for how much,
- whether auto-renew is on or the subscriber has already cancelled,
- whether the card was declined and Apple is retrying,
- whether a grace period is running out,
- whether the subscription was refunded or revoked.

`Transaction.updates` is listened to ([`Entitlement.swift:102`](../../AttentionMirror/Review/Entitlement.swift))
and correctly drops the desk key on revocation, but it updates no UI state.

### The site, and the domain it is about to leave

```
site/
  astro.config.mjs        site: 'https://crs48.github.io', base: '/attention-mirror'
  src/pages/index.astro
  src/pages/privacy.md    last updated 2026-08-06 — good, and covers the desk
  src/pages/terms.md      last updated 2026-06-20 — predates the subscription
```

Every internal link is written for the project path
(`[Privacy Policy](/attention-mirror/privacy)` in `terms.md`), and one link
lives in the *app*: [`OpenRouterClient.swift:61`](../../AttentionMirror/Review/OpenRouterClient.swift)
sends `"HTTP-Referer": "https://crs48.github.io/attention-mirror/"` on every
model call.

`terms.md` says "Your data stays on your device… the app sends nothing on its
own", which the weekly review made partly untrue; `privacy.md` handles this
correctly and at length, but the two now disagree in tone. `privacy.md` also
still says "While the app is in its **pilot**, there is no subscription to
check" — production has had `PILOT_MODE` off since the runbook's Step 6.

### The desk, for the parts plan management touches

- [`server/src/desk.ts:55`](../../server/src/desk.ts) `issueKey` refuses a
  second mint inside seven days with `already_issued_this_week`, which
  [`server/src/index.ts:138`](../../server/src/index.ts) maps to **429** —
  deliberately distinct from the 403 that means "nobody has paid".
- The ledger stores `keyHash`, never the key. The desk therefore **cannot
  re-emit** the key it minted; a 429 is all a second caller can ever get.
- `pruneLapsed` reconciles against `expiresAt`, which carries Apple's
  subscription expiry, not the key's.
- Apple's cancellation/refund notifications reach `/v1/apple-notifications` and
  delete the key at the provider.

## External Research

**Guideline 3.1.2 — the binary must carry the terms.** Apple's requirement is
explicit that apps offering auto-renewable subscriptions include, *in the
binary*, the title, the length, the price (and per-unit price where relevant),
and **functional links to the privacy policy and Terms of Use (EULA)**. The
metadata must repeat them: a Privacy Policy URL in App Store Connect, and the
EULA either as the standard Apple terms linked from the App Description or as a
custom EULA in the EULA field. Rejections citing exactly this are the most
common subscription rejection in the developer forums.

**Guideline 3.1.1 — restore must exist and must be reachable.** Apps selling
subscriptions must let a customer restore them. The recurring rejection pattern
is not a missing API call but a missing *control*: a paywall with a purchase
button and no visible restore, or a restore that a returning customer cannot
navigate to. Our restore exists and is correct (`AppStore.sync()`, which is the
only thing that belongs behind that button under StoreKit 2) — it is the
reachability that fails, because the only screen hosting it is hidden from
anyone the app believes is subscribed, and also from anyone whose StoreKit has
not answered yet (`showInvite` requires `== false`, so `nil` hides it too).

**`SubscriptionStoreView` (iOS 17+).** Apple's drop-in paywall handles product
fetching, price localization, accessibility and the purchase flow, and gets
Restore for free. The consistent criticism is customization: templates are
constrained, and it cannot mix a non-recurring product with recurring ones on
one screen. The consensus advice is "use it if it fits; otherwise wire StoreKit
2 into your own view" — which is what this app already did, for a reason the
doc comment states plainly (the ask is deliberately quiet and framed around
"everything else stays free", which is not a shape the template expresses).

**Subscription status is richer than entitlement.**
`Product.SubscriptionInfo.Status` exposes `state` — `.subscribed`, `.expired`,
`.inBillingRetryPeriod`, `.inGracePeriod`, `.revoked` — alongside a
`renewalInfo` carrying `willAutoRenew`, `autoRenewPreference`,
`expirationReason` and `priceIncreaseStatus`. In SwiftUI, `subscriptionStatusTask`
delivers it declaratively and keeps it live.

**Billing grace period is an App Store Connect switch, not code.** With it
enabled, a subscriber whose payment fails keeps service while Apple retries,
and StoreKit reports `.inGracePeriod`; `currentEntitlements` continues to yield
the transaction, so an app that gates on entitlement alone keeps working. With
it disabled, the entitlement vanishes the moment the charge fails. For this app
that difference is a whole week's review, silently lost, for a reason the
subscriber could have fixed in thirty seconds if anyone had told them.

## Key Findings

1. **The app has no legal links at all.** This is a launch blocker under 3.1.2,
   and it is a five-line fix once the domain exists.
2. **Restore is effectively unreachable** for the people who need it (returning
   customers, reinstalls, a second device, anyone offline while StoreKit is
   still thinking). This is a 3.1.1 risk on top of a support-load problem.
3. **`isSubscribed: Bool?` is the wrong shape** for every sentence the app
   should be writing about money.
4. **`terms.md` has no subscription clause.** It predates the paywall by two
   months and describes an app that "sends nothing on its own".
5. **The desk cannot serve a second device inside seven days**, and cannot ever
   re-emit a key, because it stores a hash. iPhone + iPad on one subscription
   means one device writes reviews and the other fails honestly. Nobody has
   decided whether that is acceptable or how to say it.
6. **Family Sharing is undecided.** If the products are marked family-shareable
   in App Store Connect, up to six people share one `originalTransactionId` —
   which the ledger treats as one subscriber, one key, one week. That is either
   a bargain or a bug depending on a switch nobody has flipped.
7. **A free trial is a cost decision, not a marketing one.** An introductory
   offer produces a verified transaction, which mints a real key with a real
   weekly budget. Trials are the one growth lever here that costs money per
   non-paying install.
8. **`privacy.md` and `terms.md` disagree**, and `privacy.md` still describes
   the pilot in the present tense.
9. **`OpenRouterClient`'s `HTTP-Referer` will 404** after the domain move — it
   is cosmetic (OpenRouter uses it for attribution) but it is a public string
   pointing at a dead URL.

## Options And Tradeoffs

### A. How much subscription UI to build

| Option | What it is | Pros | Cons |
| --- | --- | --- | --- |
| **A1 — Minimum to pass review** | Two links on the paywall; make the paywall reachable from Settings | Hours, not days. Unblocks submission | A subscriber still cannot see a renewal date or switch plans; every "how do I cancel" is an email to `hello@` |
| **A2 — A Subscription section in Settings** *(recommended)* | Status, plan, price, renewal date, Manage, Switch, Restore, Refund | Answers every routine question without support. Uses Apple's own sheets for the dangerous verbs | A day of work; needs the richer status model |
| **A3 — A full account screen** | A2 plus history, receipts, a usage view | Complete | There is no account. Nothing to show that Apple's own Manage Subscriptions does not show better |

### B. Bespoke paywall vs `SubscriptionStoreView`

| Option | Pros | Cons |
| --- | --- | --- |
| **Keep `PaywallView`** *(recommended)* | The framing — "the weekly review is the one thing that costs money to run; everything else is free and on your device" — is the argument, and it is bespoke. Already written, already tested | Legal links, restore reachability and accessibility are ours to get right |
| **Adopt `SubscriptionStoreView`** | Restore, localization, accessibility and eligibility for free; less code to maintain | Cannot express the free/paid framing without fighting the template. Would discard a screen 0061 deliberately designed to be quiet |
| **Hybrid** | `SubscriptionStoreView` behind the existing marketing copy | Two layout systems on one sheet; the seam shows | |

### C. The entitlement model

| Option | Pros | Cons |
| --- | --- | --- |
| **Keep `Bool?`** | Nothing to change | Cannot say anything true about grace, retry or cancellation |
| **Add `Product.SubscriptionInfo.Status`** *(recommended)* | Every state the UI needs, from Apple, live | One more async surface to keep in sync; must not become a minting source of truth |
| **Server-side status via App Store Server API** | Authoritative, survives a reinstall | A whole new desk route and a second source of truth for something the device already knows. 0061's principle — the device does not decide what a valid subscription looks like — is about *minting*, and minting still asks the desk |

### D. The second device

```mermaid
sequenceDiagram
    participant P as iPhone
    participant T as iPad
    participant D as Desk
    participant O as OpenRouter

    P->>D: POST /v1/key (JWS)
    D->>O: createKey (10 days, $0.05)
    O-->>D: key + hash
    D-->>P: 200 key
    Note over D: ledger stores the HASH, never the key

    T->>D: POST /v1/key (same subscription)
    D-->>T: 429 already_issued_this_week
    Note over T: no key → the week fails honestly
```

| Option | What changes | Cost |
| --- | --- | --- |
| **D1 — Say so** *(recommended for launch)* | Copy in the Subscription section: reviews are written on one device per week | Free. Honest. Wrong-ish for iPad owners |
| **D2 — Store the key encrypted** | Desk can re-emit inside the window | Turns the ledger into a credential store — the thing `keyHash` exists to avoid |
| **D3 — Per-device keys** | Drop the ledger's one-row-per-subscription assumption | N× the budget per subscriber; the weekly rule was the cost bound |
| **D4 — Sync the key via iCloud** | The 0065 shape: one mirror across devices | Blocked on the whole sync milestone; the Keychain item is deliberately not synced ([`KeychainItem.swift:6`](../../AttentionMirror/Review/KeychainItem.swift)) |

## Recommendation

Ship **A2 + B(keep) + C(status) + D1**, plus the legal and domain work, in one
branch. Concretely:

1. **`PaywallView` gains a legal footer** — "Terms of Use" and "Privacy Policy"
   as real links to `https://attentionmirror.app/terms` and `/privacy`, under
   the plan options and above the action stack.
2. **A `Subscription` section in `SettingsView`**, between Mirrors and Privacy,
   that reads its state from a new `EntitlementState.status` and offers:
   - a status line ("Yearly · renews 14 August 2027 · $14.99"),
   - **Manage Subscription** → `.manageSubscriptionsSheet(isPresented:)`,
   - **Switch plan** → the paywall, preselected on the other product,
   - **Restore a purchase** → the same `AppStore.sync()` path,
   - **Request a refund** → `.refundRequestSheet(for:isPresented:)`, quietly,
   - for a lapsed subscriber, the invitation and a **Subscribe** row.
3. **`EntitlementState` gains `status`** from `Product.SubscriptionInfo.status`,
   refreshed by `subscriptionStatusTask` where a view can host it and by the
   existing `Transaction.updates` listener otherwise. `isSubscribed` stays, is
   derived, and remains the only thing the *minting* path consults.
4. **Enable Billing Grace Period** in App Store Connect, and teach
   `WeeklyReviewStatus.describe` the two new sentences it makes possible.
5. **Terms of Use gains a Subscriptions section** — what is sold, both prices,
   auto-renewal, how to cancel, what happens to reviews already written (they
   stay; the app says this on the paywall already).
6. **The domain move**: drop `base` from `astro.config.mjs`, rewrite the
   `/attention-mirror/` links, update `HTTP-Referer`, and set the App Store
   Connect Privacy Policy URL and EULA link.
7. **One sentence about the second device**, in the Subscription section.

Deliberately **not** in scope: offer codes, price-increase consent UI, a
server-side status route, and any change to `issueKey`.

## Example Code

### The status model

```swift
// AttentionMirror/Review/Entitlement.swift
extension Entitlement {
    /// The full picture, for a screen that has to explain itself. Distinct from
    /// `currentJWS()`, which stays the only thing provisioning consults — a
    /// status is for talking to a person, not for deciding what to mint.
    static func status() async -> Product.SubscriptionInfo.Status? {
        guard let product = try? await products().first,
              let statuses = try? await product.subscription?.status
        else { return nil }
        // One group, so any product's status describes the group. Highest
        // state wins for a family-shared subscription with several rows.
        return statuses.first { status in
            guard case .verified(let renewal) = status.renewalInfo else { return false }
            return renewal.willAutoRenew || status.state == .inGracePeriod
        } ?? statuses.first
    }
}
```

### What each state should say

```mermaid
stateDiagram-v2
    [*] --> NotSubscribed
    NotSubscribed --> Subscribed: purchase
    Subscribed --> Cancelled: auto-renew off
    Subscribed --> BillingRetry: charge fails
    BillingRetry --> GracePeriod: grace enabled
    BillingRetry --> Expired: retries exhausted
    GracePeriod --> Subscribed: payment fixed
    GracePeriod --> Expired: grace runs out
    Cancelled --> Expired: period ends
    Expired --> NotSubscribed
    Subscribed --> Revoked: refund
    Revoked --> NotSubscribed

    note right of GracePeriod
        "Your payment didn't go through.
         Sunday's review still runs
         until 14 Aug."
    end note
    note right of Cancelled
        "Yearly · ends 14 Aug 2027.
         Reviews stop then; the ones
         you have stay on your device."
    end note
```

### The Settings section

```swift
Section {
    SubscriptionStatusRow(status: entitlement.status)
    if entitlement.isSubscribed == true {
        Button("Manage Subscription") { managingSubscription = true }
        Button("Switch Plan") { showPaywall = true }
    } else {
        Button("Subscribe") { showPaywall = true }
    }
    Button("Restore a Purchase") { Task { await restore() } }
} header: {
    Text("Subscription")
} footer: {
    // D1, said once, where it belongs.
    Text("Your weekly review is written on one device each week.")
}
.manageSubscriptionsSheet(isPresented: $managingSubscription)
```

### The paywall's legal footer

```swift
HStack(spacing: Tokens.Space.m) {
    Link("Terms of Use", destination: Legal.terms)
    Text("·").foregroundStyle(Tokens.textTertiary)
    Link("Privacy Policy", destination: Legal.privacy)
}
.font(.amCaption)

// AttentionMirror/Core/Legal.swift — one place, so the domain moves once.
enum Legal {
    static let site = URL(string: "https://attentionmirror.app")!
    static let terms = site.appending(path: "terms")
    static let privacy = site.appending(path: "privacy")
}
```

## Risks And Open Questions

- **Is `terms.md` good enough to be linked from a paid screen?** It says so
  itself: "Adapted from common open templates. This is not legal advice." Once
  it is the EULA behind a charge, that disclaimer is doing more work than it
  can carry. **Open question for Chris: a lawyer, or Apple's standard EULA?**
  Apple's standard terms are free, well-tested, and linkable from the App
  Description — the cheapest correct answer.
- **Family Sharing is a pricing decision.** Six people, one key, one weekly
  budget, one device's review per week. Probably fine at $1.99; worth deciding
  deliberately rather than discovering.
- **A free trial mints real keys.** Every trial install costs up to
  `WEEKLY_LIMIT_USD` per week with no revenue behind it, and the desk's only
  velocity guard is `ISSUANCE_ALERT_THRESHOLD` at 200/day.
- **`subscriptionStatusTask` needs a hosting view.** The Settings screen is a
  fine host; a background wake is not. The `Transaction.updates` listener must
  stay the backstop.
- **The refund sheet is a support-load tradeoff.** Present it and some people
  who would have emailed will refund instead; hide it and Apple's own Manage
  Subscriptions offers it anyway, one tap further away.
- **The domain move breaks every published link** to
  `crs48.github.io/attention-mirror` — including the one in the App Store
  Connect Privacy Policy field, if it is already set. Redirects are not
  available on GitHub Pages project sites once the custom domain takes over the
  same repo.
- **Nothing here is covered by the E2E harnesses.** `verify-paid-loop.sh` drives
  the app with `-previewEntitledReview` and never opens a screen. The new UI
  needs its own tests, and `PaidLoopTests` is the only place a purchase can
  actually happen.

## Implementation Checklist

### Legal surface (blocks submission)

- [x] Add `AttentionMirror/Core/Legal.swift` with `site` / `terms` / `privacy`
- [x] Legal footer on `PaywallView` above the action stack
- [ ] Add a **Subscriptions** section to `site/src/pages/terms.md`: what is
      sold, both prices, auto-renewal, cancellation, what happens to existing
      reviews
- [ ] Reconcile `terms.md`'s "the app sends nothing on its own" with
      `privacy.md`'s account of the weekly review
- [ ] Remove the present-tense pilot paragraph from `privacy.md`
- [ ] App Store Connect: Privacy Policy URL, EULA (standard or custom), and the
      Terms link in the App Description

### Plan management

- [x] `Entitlement.status()` returning `Product.SubscriptionInfo.Status?`
- [x] `EntitlementState.status`, refreshed alongside `isSubscribed`
- [x] `SubscriptionStatusRow` — plan, price, renewal date, state
- [x] `Subscription` section in `SettingsView`, between Mirrors and Privacy
- [x] `.manageSubscriptionsSheet` wired to Manage Subscription
- [x] Switch Plan opens `PaywallView` preselected on the other product
- [x] Restore reachable from Settings for every state, including `nil`
- [x] `.refundRequestSheet` behind a quiet Request a Refund row
- [x] One-device-per-week footer (D1)
- [x] `PaywallView` accepts a preselected product id

### Honest copy for the new states

- [x] `WeeklyReviewStatus.describe` learns `.inGracePeriod` and
      `.inBillingRetryPeriod`
- [x] Fix "Cancel any time in Settings" → name iOS Settings, or point at the
      manage sheet
- [x] Fix the stale `PaywallView` doc comment once Settings really is a door

### Domain move

- [ ] `site/astro.config.mjs`: `site: 'https://attentionmirror.app'`, drop `base`
- [ ] Rewrite `/attention-mirror/...` links in `terms.md`, `privacy.md`,
      `index.astro`
- [ ] `site/public/CNAME` with the apex domain; DNS at the registrar
- [x] `OpenRouterClient.swift:61` `HTTP-Referer` → `https://attentionmirror.app/`
- [ ] Repo Settings → Pages → custom domain, Enforce HTTPS

### App Store Connect (no code)

- [ ] Enable **Billing Grace Period** for the subscription group
- [ ] Decide and set **Family Sharing** per product
- [ ] Decide on an introductory offer; if yes, show eligibility on the paywall
- [ ] Both products Ready to Submit, localized, with review screenshots

## Validation Checklist

- [ ] Paywall shows title, length, price and both links; both links open
- [ ] From a subscribed install: Settings → Subscription shows the right plan,
      price and renewal date
- [ ] Manage Subscription opens Apple's sheet; cancelling there is reflected in
      the app within one `Transaction.updates` delivery
- [ ] Switch Plan opens the paywall with the *other* plan selected; buying it is
      a crossgrade, not a second subscription
- [ ] Restore is reachable in all three entitlement states (`true`, `false`,
      `nil`) and on a fresh install of a subscribed Apple Account
- [ ] Sandbox: a declined-card subscriber lands in `.inGracePeriod`, the app
      says so, and Sunday's review still runs
- [ ] Sandbox: a refund revokes the entitlement, drops the desk key, and the
      Subscription section says the subscription ended
- [ ] A second device on one subscription gets the honest failure, not a crash
- [ ] `https://attentionmirror.app/terms` and `/privacy` serve over HTTPS with
      no `/attention-mirror/` links left
- [ ] `scripts/verify-paid-loop.sh` and `scripts/verify-weekly-review.sh` still
      pass (nothing here touches the pipeline, and that should be provable)
- [ ] `PaidLoopTests` still resolves exactly the products the app sells

## References

### Internal

- [`0061_[_]_THE_PAID_LOOP_STOREKIT_TO_NOTIFICATION.md`](0061_%5B_%5D_THE_PAID_LOOP_STOREKIT_TO_NOTIFICATION.md) — the gate, the paywall, the harness split
- [`0063_[x]_THE_DELIVERY_LEDGER_A_FINISH_PING_FOR_EVERY_PAID_WEEK.md`](0063_%5Bx%5D_THE_DELIVERY_LEDGER_A_FINISH_PING_FOR_EVERY_PAID_WEEK.md) — receipts, the sweep
- [`0065_[_]_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md`](0065_%5B_%5D_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md) — where D4 lives
- [`0066_[x]_LAUNCH_SCOPE_SIMPLIFICATION.md`](0066_%5Bx%5D_LAUNCH_SCOPE_SIMPLIFICATION.md) — what Settings lost, and why
- [`docs/LAUNCH_READINESS_RUNBOOK.md`](../LAUNCH_READINESS_RUNBOOK.md) — Steps 3, 5, 8–12
- [`AttentionMirror/Review/PaywallView.swift`](../../AttentionMirror/Review/PaywallView.swift) · [`Entitlement.swift`](../../AttentionMirror/Review/Entitlement.swift) · [`SettingsView.swift`](../../AttentionMirror/Settings/SettingsView.swift) · [`server/src/desk.ts`](../../server/src/desk.ts)

### External

- [App Review Guidelines — Apple Developer](https://developer.apple.com/app-store/review/guidelines/) (3.1.1 restore, 3.1.2 subscriptions)
- [Guideline 3.1.2 rejection threads — Apple Developer Forums](https://developer.apple.com/forums/thread/812231)
- [Enable billing grace period — App Store Connect Help](https://developer.apple.com/help/app-store-connect/manage-subscriptions/enable-billing-grace-period-for-auto-renewable-subscriptions)
- [StoreKit paywall views in SwiftUI: The Complete Fieldguide — Superwall](https://superwall.com/blog/storekit-paywall-views-in-swiftui-the-complete-fieldguide)
- [StoreKit views guide: building a paywall with SwiftUI — RevenueCat](https://www.revenuecat.com/blog/engineering/storekit-views-guide-paywall-swift-ui)
- [Providing access to premium features with StoreKit 2 — Create with Swift](https://www.createwithswift.com/providing-access-to-premium-features-with-storekit-2/)
- [Restore Purchases rejection patterns — RevenueCat Community](https://community.revenuecat.com/sdks-51/we-get-rejected-from-apple-store-review-about-restore-purchases-693)
- [How to get a subscription's status in Swift — delasign](https://www.delasign.com/blog/swift-storekit-subscription-status/)
