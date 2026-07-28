# Attention Mirror — Gating Websites & Sensitive Content

> **Status:** Exploration. Builds directly on
> [0001 — Interception & Data Architecture](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md),
> which settled on **Shortcuts + App Intents** as the v1 mechanism for gating
> *apps*. This doc asks: how do we extend the same reflective, non‑blocking,
> self‑mirroring philosophy to **websites** — including sensitive / NSFW content
> (porn, specific addicting sites) — on iOS, mid‑2026 (iOS 17/18 baseline).

> **Implemented (partial, this pass):** the **in-app WKWebView mindful browser** (intercepts watched sites → reflection, on-device), the `isSensitive` toggle, Face ID lock on sensitive mirrors, the panic wipe, and sharing-exclusion. Deferred (entitlements/new target): the Safari Web Extension, the Network Extension filter, and the Family Controls web shield.
>
> **Superseded in part by 0054 (July 2026).** This status note grew stale: the
> mindful browser and panic wipe no longer exist in the codebase (removed in
> later refactors), and categories/privacy modes/hashed storage were never
> built. The per-target `isSensitive` flag itself — by then settable only for
> custom apps and never editable — was replaced by a **flat app-level Face ID
> lock** (`AppLock`, one Settings switch gating mirror, journal, weekly review,
> and export). The Safari Web Extension DID ship (0033). If the NSFW thesis
> here is ever pursued, rebuild it deliberately on the flat model.

## Problem Statement

0001 chose Shortcuts "Open App" automations to intercept *apps*. But that
mechanism **does not work for websites**: there is no native "when you visit
`pornhub.com`" Shortcuts trigger. A user who wants Attention Mirror to make them
pause and reflect before consuming **web content** — a specific site, or a whole
category like pornography — needs a different interception surface.

Two things make the website case meaningfully harder than the app case:

1. **There's no single clean "website opened" hook.** Web interception on iOS
   lives in a different, more fragmented part of the platform (Safari
   extensions, content filters, Screen Time web restrictions, or your own
   in‑app browser) — each with sharply different power, reach, and UI freedom.
2. **The stakes are different for NSFW.** Pornography/compulsive‑content gating
   is its own product category ("accountability software") with its own norms.
   The data is *extremely* sensitive, and the dominant incumbents work by
   **blocking** or **reporting to an accountability partner** — both of which
   clash with Attention Mirror's non‑blocking, non‑shaming, on‑device,
   self‑mirror philosophy. There's a real positioning gap here, and — usefully —
   the clinical evidence favors our approach.

This doc maps the web‑interception design space, recommends a path that
preserves the 0001 philosophy, and treats the NSFW privacy/ethics dimension as a
first‑class concern rather than a footnote.

## Executive Summary

- **The app trick doesn't transfer.** Shortcuts can't fire on a URL visit. Web
  gating on iOS comes from four surfaces, with very different tradeoffs:
  | Surface | Reach | Reflective UI? | Entitlement / gate |
  |---|---|---|---|
  | **Safari Web Extension** (content script → redirect to app) | Safari only | ✅ Full (in our app) | None special |
  | **In‑app WKWebView "mindful browser"** | Only inside our app | ✅ Full + total data | None special |
  | **Family Controls web‑domain shield** (`ManagedSettings`) | Safari (+ system) | ❌ 2‑button shield | Family Controls (Apple review) |
  | **Network Extension content filter** (`NEFilterDataProvider`/DNS) | System‑wide | ❌ drop/redirect only | **Supervised/MDM or managed FC profile only** |

- **Recommendation (web):** mirror 0001's pattern with a **Safari Web Extension
  whose content script redirects matched domains into Attention Mirror** (web
  analog of the App Intent flow), **plus an opt‑in in‑app WKWebView "mindful
  browser"** that is the most private option and the best fit for NSFW. Reuse the
  Family Controls **"Firm Mode"** from 0001 for users who want comprehensive
  Safari‑wide coverage (a curated ≤50‑domain shield + Apple's built‑in adult‑site
  filter for the long tail). **Reject the Network Extension content filter for
  v1** — on iOS it requires a *supervised device or a managed Family Controls
  profile* and is tightly sandboxed, so it's not a consumer path.

- **NSFW is where our philosophy is a genuine moat.** Every major incumbent is a
  **blocker** (Canopy) or a **snitch** (Covenant Eyes screenshots → accountability
  partner; Ever Accountable → weekly partner reports). None is a *reflective,
  private, self‑mirror*. And the clinical literature is on our side:
  **Acceptance & Commitment Therapy (ACT)** interventions for problematic porn
  use report **~85–90% reductions** by cultivating *openness to urges and
  values‑directed action* rather than restriction or shame — the opposite of the
  block/shame model ([Twohig & Crosby 2010](https://www.sciencedirect.com/science/article/abs/pii/S0005789410000043);
  [Sexual Addiction & Compulsivity 2019](https://www.tandfonline.com/doi/abs/10.1080/10720162.2019.1576560)).
  Shame‑based blocking can backfire; a reflective mirror aligns with what works.

- **Privacy is the product here, not a feature.** For NSFW: **no network, no
  accountability partner, no screenshots** (explicit non‑goals, and the direct
  anti‑positioning vs Covenant Eyes); on‑device encryption; Face ID lock; and an
  option to store **categories or salted hashes instead of raw URLs** so the data
  is private even within the app's own history.

## Current State In The Repository

Still pre‑code. Relevant files:

- [`docs/explorations/0001_[_]_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md`](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)
  — establishes the App Intent interception, the `TargetApp` / `Attempt` /
  `Reason` SwiftData model, the reflection state machine, the Swift Charts
  "mirror," and a roadmapped Family Controls **"Firm Mode."** This doc *extends*
  those, it doesn't replace them.
- [`README.md`](../../README.md) — current product framing ("local‑first, no
  account, no backend in v1"). The NSFW analysis below leans hard on that promise.
- `.claude/skills/explore/SKILL.md` — the skill producing this doc.

Proposed additions to the target layout from 0001 (new targets in **bold**):

```
AttentionMirror.xcodeproj
AttentionMirror/                 # main app (SwiftUI) — reflection, mirror, paywall
  Intents/                       # App Intents (app gating, from 0001)
  Reflection/                    # questionnaire + state machine (reused for web)
  Web/                           # NEW: deep-link router for web reflections
  Browser/                       # NEW: opt-in in-app WKWebView mindful browser
  Data/                          # SwiftData; extended for web/category targets
AttentionMirrorSafariExtension/  # NEW: Safari Web Extension (content script)
AttentionMirrorShield/           # ShieldConfiguration ext — now also webDomain (Firm Mode)
AttentionMirrorMonitor/          # DeviceActivityMonitor ext (Firm Mode)
AttentionMirrorKit/              # shared models + App Group store
```

## External Research

### The four web‑interception surfaces (what each can actually do)

**1. Safari Web Extension (`SFSafariWebExtension`, WebExtensions API).**
Content scripts run on matched domains and can rewrite/redirect navigation —
this is exactly how URL‑router extensions like
[Redirect Web](https://apps.apple.com/us/app/redirect-web-browser-ext/id1571283503)
work (wildcards/regex rules, exclude patterns to avoid loops). A content script
can replace the page with an injected interstitial *or* redirect to a custom app
scheme (`attentionmirror://…`). Caveats from the field: Safari restricts
server‑side 302→custom‑scheme redirects (broke in iOS 13), so the redirect must
happen from the **extension/content‑script context** (e.g. `tabs.update` /
user‑gesture), and injection timing matters for catching the load before content
renders ([Apple Forums: intercept + redirect to warning page](https://developer.apple.com/forums/thread/721970),
[how to build an iOS Safari Web Extension](https://medium.com/@razapadhani/how-to-build-an-ios-safari-web-extension-268cddfd6d65)).
**Reach:** Safari only. **UI:** full (in our app, or injected HTML). **Gate:**
none special; user must enable the extension and grant per‑site permission.

**2. In‑app WKWebView "mindful browser."** If the user browses *inside* Attention
Mirror, `WKNavigationDelegate.decidePolicyFor` gives total control over every
navigation — allow, cancel, or divert to a reflection screen — and
`WKURLSchemeHandler` handles custom schemes
([WKWebView in‑app browser](https://www.momentslog.com/development/ios/creating-a-custom-in-app-browser-integrating-wkwebview-for-web-content),
[intercepting WKWebView navigation](https://kumarreddy-b.medium.com/custom-scheme-handling-in-uiwebview-wkwebview-bbeb2f3f6cc1)).
Embedding a `WKWebView` needs **no special entitlement** (the
`com.apple.developer.web-browser-engine.*` entitlements are for *replacing the
system browser engine*, not for embedding a webview). **Reach:** only content
viewed in our browser. **UI:** full + perfect data. **Gate:** none — but
adoption friction (the user must choose to browse here).

**3. Family Controls web‑domain shield (`ManagedSettings`).**
`ManagedSettingsStore.shield.webDomains` blocks a set of `WebDomain` tokens in
Safari, and `ShieldConfiguration` can be customized for a blocked web domain
([ManagedSettings & shielding](https://oboe.com/learn/building-an-ios-content-filter-app-1n329rm/managedsettings-and-shielding-4),
[A Developer's Guide to Screen Time APIs](https://medium.com/@juliusbrussee/a-developers-guide-to-apple-s-screen-time-apis-familycontrols-managedsettings-deviceactivity-e660147367d7)).
Also, `ManagedSettings`' web‑content restriction can mirror Apple's built‑in
**"Limit Adult Websites"** (Apple maintains the adult‑domain list on‑device).
**Hard limits:** the shield UI is the same 2‑button dead end as for apps (no
charts, no questionnaire, *and it can't open our app* — per 0001), and there's a
**50‑item cap** on shielded apps *and* on shielded web domains — assign more than
50 and the store silently shields *nothing*
([50‑token limit](https://developer.apple.com/forums/thread/733361)). Requires
the Family Controls entitlement (Apple review).

**4. Network Extension content filter (`NEFilterDataProvider`, DNS proxy).**
System‑wide filtering across all apps and browsers — the "porn blocker that
catches everything" architecture. **But on iOS it's gated hard:** the system‑wide
content filter is **supported on supervised devices only**, and the
`NEFilterDataProvider` extension **activates only when the device is enrolled
under a managed Family Controls profile**; it's also tightly sandboxed (can
monitor but *can't export* traffic info), and filters can only return
allow/drop verdicts, not modify traffic
([iOS content‑filter constraints](https://factually.co/fact-checks/technology/ios-network-extension-content-filter-e38e9d),
[NEFilterDataProvider](https://developer.apple.com/documentation/networkextension/nefilterdataprovider),
[WWDC25: Filter and tunnel traffic](https://developer.apple.com/videos/play/wwdc2025/234/)).
Not a viable *consumer* path. (Some commercial blockers sidestep this with an
on‑device VPN profile, which carries its own App Store and trust costs.)

### Prior art in the NSFW / accountability space

| Product | Mechanism | Model | Privacy posture |
|---|---|---|---|
| **Covenant Eyes** | Periodic **screenshots** + on‑device AI → blurred flagged shots to an **accountability partner** | Accountability / relationship | Invasive by design; a human sees reports |
| **Canopy** | AI "smart filtering," blocks explicit images/text **before** viewing, across apps/browsers | Hard blocker | Filters content, parental‑control framing |
| **Ever Accountable** | Logs sites/apps → **weekly partner reports** (no screenshots) | Lighter accountability | Less invasive than CE, still reports out |
| **Built‑in Screen Time** | "Limit Adult Websites" web‑content restriction | OS block | Fully on‑device, no reflection |

Sources: [Canopy vs Covenant Eyes](https://everaccountable.com/blog/canopy-vs-covenant-eyes-which-porn-blocker-is-better/),
[Covenant Eyes vs alternatives (2026)](https://www.barchart.com/story/news/2235198/covenant-eyes-vs-alternatives-june-2026-how-the-screen-accountability-pioneer-compares-to-canopy-accountable2you-and-ever-accountable).

**The gap:** the whole category is **block** or **snitch**. Nobody offers a
*private, non‑blocking, reflective self‑mirror.* That's Attention Mirror's lane.

### The behavioral evidence (why reflective beats block/shame)

- **ACT for problematic pornography use:** Twohig & Crosby (2010) reported an
  **~85% reduction at post‑treatment (≈83% at 3‑month follow‑up)**; later RCTs
  report **>90% reductions** over a 12‑session course
  ([ScienceDirect](https://www.sciencedirect.com/science/article/abs/pii/S0005789410000043),
  [Psychology Today: treatments for problematic porn use](https://www.psychologytoday.com/us/blog/women-who-stray/202402/treatments-for-problematic-pornography-use)).
- **Mechanism:** ACT works by *openness to urges* and *values‑directed behavior*,
  explicitly **not** by restriction/control, and it targets **shame / moral
  disapproval**, which otherwise drives the cycle
  ([Sexual Addiction & Compulsivity 2019](https://www.tandfonline.com/doi/abs/10.1080/10720162.2019.1576560)).
- This dovetails with 0001's PNAS finding (the *dismiss option* and
  *self‑monitoring* did the work; the *deliberation message alone* didn't). The
  combined lesson: **a short, non‑judgmental "notice your urge → name your
  values → choose" + a frictionless out + your own data reflected back** is
  better supported than either shaming blocks or nagging messages.

## Key Findings

1. **No "URL opened" Shortcuts trigger exists** — so the elegant 0001 app flow
   can't be copy‑pasted to the web. The closest analog is a **Safari Web
   Extension content script that redirects into our app**, which preserves the
   "intercept → reflect in full SwiftUI → return" loop.
2. **The most private surface is also the most controllable: our own
   WKWebView.** Zero entitlement, total navigation control, perfect data, and
   nothing ever leaves the device — which is *exactly* what NSFW users need.
   Its only weakness (you must browse inside it) is least damaging precisely for
   sensitive browsing people already want to keep separate and private.
3. **System‑wide filtering is walled off on iOS.** `NEFilterDataProvider` needs
   supervision/MDM or a managed Family Controls profile — not a consumer path.
   So "block porn everywhere, in every app and browser" is *not* cleanly
   achievable for a consumer app without a VPN‑profile hack.
4. **Family Controls can shield web domains, but only as a blunt gate** (2‑button
   shield, 50‑domain cap, can't open our app). It's the "Firm Mode" lever from
   0001 — useful as an opt‑in safety layer, never as the reflective surface.
5. **The category gap is real and defensible.** Block/snitch dominates NSFW;
   reflective/private/self‑mirror is open — and the ACT evidence says it's the
   approach most likely to actually help.
6. **Privacy isn't a setting, it's the moat.** On‑device only, no partner, no
   screenshots, Face ID lock, and category/hash storage turn the sensitivity of
   the data from a liability into the core differentiator.

## Options And Tradeoffs

### Choosing the web interception surface

```mermaid
flowchart TD
    Start[User consumes web content we want to mirror] --> Q1{Where do they browse?}
    Q1 -->|Safari, want minimal change| SE[Safari Web Extension]
    Q1 -->|Willing to browse in-app for privacy| WV[In-app WKWebView browser]
    Q1 -->|Want it enforced Safari-wide| FC[Family Controls web-domain shield]
    Q1 -->|Want it everywhere, all apps| NE[Network Extension content filter]

    SE --> SEr[content script matches domain ->\nredirect attentionmirror://reflect]
    SEr --> Reflect[FULL SwiftUI reflection in app]

    WV --> WVr[WKNavigationDelegate.decidePolicyFor\n-> divert to reflection]
    WVr --> Reflect

    FC --> FCr[2-button shield only;\nrich reflect deferred to next app launch]
    FC --> FClim[/50-domain cap; needs entitlement/]

    NE --> NEr[supervised / MDM / managed FC profile ONLY]
    NEr --> NEx[REJECT for consumer v1]

    Reflect --> Decide{Proceed or dismiss?}
    Decide -->|Proceed| Back[return to site / continue]
    Decide -->|Dismiss| Away[leave; log dismissed]

    style Reflect fill:#d6f5d6,stroke:#2e7d32
    style NEx fill:#ffd6d6,stroke:#c62828
    style FClim fill:#fff3cd,stroke:#f9a825
```

| Surface | Reflective UI | Reach | Privacy | Entitlement | Best role |
|---|---|---|---|---|---|
| **Safari Web Extension** | ✅ full (redirect to app) | Safari | ✅ on‑device | none | **Primary web interceptor** |
| **In‑app WKWebView** | ✅ full + total data | in‑app only | ✅✅ best | none | **NSFW / max‑privacy mode** |
| **Family Controls webDomain** | ❌ 2‑button shield | Safari (+system) | ✅ tokens | FC (review) | Opt‑in **Firm Mode** |
| **Screen Time "Limit Adult Websites"** | ❌ system block | system (Safari) | ✅ on‑device | (via FC) | Long‑tail **safety net** |
| **Network Extension filter** | ❌ drop/redirect | system‑wide | sandboxed | supervised/MDM | **Reject (v1)** |

### How "porn / a category" gets recognized

You can't enumerate every adult domain. Layered options, weakest‑coupling first:

1. **User‑curated list** — the user names their own known triggers (most private,
   most values‑aligned, zero dependency). Matches Attention Mirror's
   self‑authored ethos. *Default.*
2. **Apple's built‑in adult filter** (via `ManagedSettings` web‑content
   restriction / "Limit Adult Websites") — Apple maintains the list on‑device,
   free, no data leaves. *Opt‑in long‑tail safety net.*
3. **Bundled category blocklist** (e.g. public adult‑host lists) shipped in‑app
   and matched **locally** — broader than user lists, still on‑device. *Optional.*
4. **Cloud categorization API** — broadest, but sends URLs off device. **Rejected
   for NSFW** — violates the privacy promise.

### Storage privacy modes (NSFW‑specific)

- **Category mode (default for sensitive targets):** store only
  `category = "adult"` + reason + outcome. The app never persists *which* site.
- **Hashed mode:** store a salted hash of the host for per‑site sparklines
  without a readable URL anywhere.
- **Full mode (opt‑in):** store the raw host for detailed personal analytics —
  for users who want it and accept the sensitivity.

### Monetization fit

Consistent with 0001's freemium: free = the reflective intervention (apps + web);
**Pro = the mirror** (sparklines, trends) **+ multi‑surface coverage** (the
in‑app browser, Firm Mode, multiple categories). The NSFW audience is notably
willing to pay (Covenant Eyes/Canopy are premium), but we should be careful not
to look like we're *monetizing shame* — price it as wellbeing, offer the core
reflection free.

## Recommendation

**Extend 0001's reflective pattern to the web on three layers, all on‑device, all
non‑blocking, with NSFW privacy as a first‑class constraint:**

1. **Primary — Safari Web Extension (reflective redirect).** A content script
   matches the user's chosen domains/categories and redirects into Attention
   Mirror (`attentionmirror://reflect?ctx=…`), where the *same* reflection state
   machine from 0001 runs in full SwiftUI. On *proceed*, return to the page; on
   *dismiss*, navigate away. This is the faithful web analog of the App Intent
   flow and keeps the philosophy intact.
2. **Co‑primary for NSFW — opt‑in in‑app "mindful browser" (WKWebView).** The
   most private, most controllable surface: total navigation control, perfect
   data, nothing leaves the device, no Safari history. Pitch it as a *private,
   reflective space* for the content people most want to be mindful and discreet
   about. Zero entitlement.
3. **Opt‑in — Family Controls "Firm Mode" + Apple's adult filter.** For users who
   want comprehensive Safari‑wide coverage: a curated ≤50‑domain `webDomains`
   shield plus the built‑in "Limit Adult Websites" long‑tail net. Accept the
   2‑button shield as a *gate*, with the rich reflection happening on the next
   launch into our app. Reuse the entitlement work already roadmapped in 0001.

**Reject** the Network Extension content filter for v1 (supervision/MDM wall),
and **reject** any cloud URL categorization for sensitive content.

**Frame the NSFW experience around ACT, not shame:** notice the urge → name the
value you're trading against → choose freely → see your own pattern. Never block,
never report, never shame. That framing is both our differentiator *and* the
approach with the strongest clinical support.

### Reflective web‑gate sequence (Safari Web Extension)

```mermaid
sequenceDiagram
    actor User
    participant Safari
    participant Ext as Safari Web Extension (content script)
    participant AM as Attention Mirror app
    participant DB as SwiftData (encrypted, on device)

    User->>Safari: navigate to a matched site/category
    Safari->>Ext: page load on matched domain
    Ext->>Ext: match rule -> build reflection context (category, not raw URL if private)
    Ext->>AM: redirect attentionmirror://reflect?ctx=adult
    AM->>User: Face ID unlock (for sensitive) + reflection UI (ACT-framed)
    User->>AM: name reason / value, choose
    alt Proceed
        AM->>DB: log Attempt(outcome: opened, category, reason)
        AM->>Safari: return to the page (continue)
    else Dismiss
        AM->>DB: log Attempt(outcome: dismissed, category, reason)
        AM-->>User: stay in app / breathing close
    end
```

### Defense‑in‑depth layering (how the surfaces stack)

```mermaid
flowchart LR
    subgraph L1[Layer 1 - Reflective default]
      A[Safari Web Extension] 
      B[In-app mindful browser]
    end
    subgraph L2[Layer 2 - Opt-in firm]
      C[Family Controls webDomain shield <=50]
      D[Apple 'Limit Adult Websites' long-tail]
    end
    subgraph X[Rejected v1]
      E[Network Extension system filter]
    end
    A --> Mirror[(On-device mirror data)]
    B --> Mirror
    C -.deferred reflect.-> Mirror
    D -.coarse net.-> Mirror
    style L1 fill:#d6f5d6,stroke:#2e7d32
    style L2 fill:#fff3cd,stroke:#f9a825
    style X fill:#ffd6d6,stroke:#c62828
```

### Reflection flow with NSFW reason taxonomy + privacy gate

```mermaid
stateDiagram-v2
    [*] --> Locked: sensitive context
    Locked --> Prompt: Face ID / passcode ok
    Prompt --> Name: "What's pulling you here right now?"
    Name --> Proceed: stress / lonely / bored / habit / winding down / genuine desire
    Name --> Dismiss: "not now"
    Name --> Values: "what would future-you want?" (opt-in, ACT)
    Values --> Proceed
    Values --> Dismiss
    Proceed --> Log: outcome=opened (category or hash, never raw if private)
    Dismiss --> Log2: outcome=dismissed
    Log --> [*]
    Log2 --> [*]
```

### Extended data model

```mermaid
erDiagram
    TARGET ||--o{ ATTEMPT : "opened via"
    CATEGORY ||--o{ TARGET : "groups"
    REASON ||--o{ REASON_SELECTION : "chosen in"
    ATTEMPT ||--o{ REASON_SELECTION : "records"

    TARGET {
        UUID    id
        string  type          "app | webDomain | category"
        string  displayName   "may be hidden for sensitive"
        string  hostOrScheme  "raw | salted-hash | null(category-only)"
        UUID    categoryId
        bool    isSensitive   "drives Face ID + private storage"
        bool    isPro
    }
    CATEGORY {
        UUID    id
        string  name          "adult, social, news, shopping..."
        string  privacyMode   "category | hashed | full"
        string  reasonSetId   "category-specific reason taxonomy"
    }
    ATTEMPT {
        UUID    id
        UUID    targetId
        date    startedAt
        double  secondsToDecide
        string  outcome       "opened | dismissed"
        string  surface       "safariExt | inAppBrowser | firmMode"
    }
    REASON {
        UUID    id
        string  label         "stress, lonely, bored, habit, desire..."
        string  reasonSetId
    }
    REASON_SELECTION { UUID id  UUID attemptId  UUID reasonId  int depth }
```

## Example Code

> Illustrative, not compile‑checked.

**Safari Web Extension — `manifest.json` (content script on matched domains):**

```json
{
  "manifest_version": 3,
  "name": "Attention Mirror — Web",
  "version": "1.0",
  "permissions": ["activeTab"],
  "host_permissions": ["*://*/*"],
  "content_scripts": [
    { "matches": ["*://*/*"], "js": ["reflect.js"], "run_at": "document_start" }
  ]
}
```

**`reflect.js` — match, then redirect into the app before the page renders:**

```js
// Rules sync'd from the app via storage (categories/domains the user chose).
// For sensitive categories we pass only the CATEGORY, never the raw URL.
const RULES = await browser.storage.local.get("rules"); // {host -> {category, sensitive}}

const host = location.hostname.replace(/^www\./, "");
const rule = matchRule(host, RULES.rules);

if (rule && !sessionStorage.getItem("am-proceeded")) {
  const ctx = rule.sensitive ? `category=${rule.category}` : `host=${host}`;
  // Redirect from the extension context (server 302 -> scheme is blocked by Safari).
  location.replace(`attentionmirror://reflect?${ctx}&surface=safariExt`);
}
```

On **proceed**, the app returns to Safari; the content script sets
`sessionStorage["am-proceeded"]` (via a returned deep link param) so it doesn't
loop on the same visit.

**In‑app mindful browser — intercept every navigation (no entitlement):**

```swift
final class MindfulBrowserCoordinator: NSObject, WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor nav: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let host = nav.request.url?.host,
              let target = TargetMatcher.shared.match(host: host),
              !ReflectionSession.shared.alreadyCleared(host) else {
            return decisionHandler(.allow)
        }
        decisionHandler(.cancel)                 // pause the navigation
        ReflectionRouter.shared.begin(           // show ACT-framed reflection
            context: target.isSensitive ? .category(target.categoryId)
                                        : .host(host),
            surface: .inAppBrowser,
            onProceed: { webView.load(nav.request) }   // resume only if they choose to
        )
    }
}
```

**Firm Mode — shield a curated web‑domain list (Family Controls, ≤50):**

```swift
import ManagedSettings

let store = ManagedSettingsStore(named: .init("firmMode"))
// `webTokens` come from FamilyActivityPicker (opaque WebDomain tokens).
store.shield.webDomains = webTokens.count <= 50 ? webTokens : nil  // >50 shields NOTHING
// Long-tail net: mirror Apple's "Limit Adult Websites".
store.webContent.blockedByFilter = .auto(WebDomain[]())            // system adult filter
```

**Sensitive‑target storage — never persist a raw host in private mode:**

```swift
func record(host: String, category: Category, reason: String, outcome: String) {
    let stored: String? = switch category.privacyMode {
        case .category: nil                                   // store nothing identifying
        case .hashed:   sha256(host + saltFromKeychain())     // per-site trend, unreadable
        case .full:     host                                  // user opted in
    }
    context.insert(Attempt(host: stored, categoryId: category.id,
                           reason: reason, outcome: outcome, surface: .safariExt))
}
```

## Risks And Open Questions

- **Safari redirect reliability.** Server 302→custom‑scheme is blocked by Safari;
  the redirect must come from the extension/content‑script context and can be
  janky or race the page render. **Mitigation:** `run_at: document_start`,
  inject a covering interstitial first, then redirect; test across iOS versions.
- **Extension is Safari‑only and disableable.** Chrome, in‑app webviews (e.g. a
  link opened inside Instagram), and the user toggling the extension off all
  escape it. **Mitigation:** be honest about scope; offer the in‑app browser for
  full coverage; Firm Mode for Safari‑wide enforcement.
- **No true system‑wide consumer filter.** The "block/reflect everywhere"
  promise is not achievable without supervision/MDM or a VPN‑profile hack.
  **Mitigation:** don't promise it; consider an MDM/parental edition later.
- **Sensitive data = high blast radius.** A leak or a shoulder‑surf is far worse
  here than for "you opened Instagram." **Mitigation:** Face ID lock, file
  protection (`.complete`), category/hash storage by default, no network, no
  backup of sensitive rows (or encrypted‑only), a panic "wipe sensitive data."
- **Shame backfire / mental health.** Framed wrong, an NSFW tracker becomes a
  shame engine — which the literature says *worsens* the cycle. **Mitigation:**
  ACT‑style, non‑judgmental copy; never use red/alarm UI; celebrate *noticing*,
  not abstinence; provide a link to real resources; consider a clinician review
  of copy.
- **App Store review.** The app must contain **no** adult content itself; gating
  is allowed, but Network Extension/VPN and "adult" framing draw scrutiny.
  **Mitigation:** position as digital‑wellbeing; keep filtering on‑device; avoid
  a VPN profile in v1.
- **50‑domain cap (Firm Mode).** Exceeding it silently shields nothing.
  **Mitigation:** enforce the cap in UI; lean on Apple's adult filter for breadth.
- **Open question — categorization source.** User‑curated only (most private) vs.
  a bundled local blocklist (broader, still on‑device)? Lean private by default,
  offer the bundled list as explicit opt‑in.
- **Open question — should sensitive data ever sync?** Default **no**. If users
  ask for multi‑device, it must be end‑to‑end encrypted and opt‑in per category.

## Implementation Checklist

- [ ] Extend the SwiftData model: add `Category`, make `Target` polymorphic
      (`app | webDomain | category`), add `isSensitive`, `privacyMode`, and a
      category‑specific `Reason` set.
- [ ] Add the `attentionmirror://reflect` deep‑link route and a `surface`
      dimension on `Attempt` (`safariExt | inAppBrowser | firmMode`).
- [ ] Build the **Safari Web Extension** target: `manifest.json`, `reflect.js`
      content script, rule sync from the app via shared storage / App Group.
- [ ] Implement the redirect‑into‑app flow + loop‑guard (`am-proceeded`), with
      category‑only context for sensitive targets.
- [ ] Build the **in‑app WKWebView mindful browser** with
      `decidePolicyFor`‑based interception and resume‑on‑proceed.
- [ ] Reuse the 0001 reflection state machine; add the **ACT‑framed NSFW reason
      taxonomy** and non‑judgmental copy.
- [ ] Add **Face ID / passcode lock** for sensitive contexts and `.complete`
      file protection on the store.
- [ ] Implement **privacy modes** (category / hashed / full) with Keychain salt;
      default sensitive targets to category mode.
- [ ] Wire **Firm Mode**: `FamilyActivityPicker` for web domains, ≤50‑domain
      `shield.webDomains`, and the built‑in adult‑content filter; enforce the cap
      in UI. (Depends on the Family Controls entitlement from 0001.)
- [ ] Add a **"wipe sensitive data"** panic action and exclude sensitive rows
      from unencrypted backups.
- [ ] Extend the **mirror** (Swift Charts) to web/category targets; gate behind
      Pro.
- [ ] Add a curated **resources** link (ACT, professional help) in sensitive
      flows.

## Validation Checklist

- [ ] Visiting a matched site in Safari reliably opens Attention Mirror's
      reflection screen **before** the page is usable, with no redirect loop on
      proceed.
- [ ] Choosing **proceed** returns to the page; **dismiss** navigates away; both
      log an `Attempt` with the correct `surface` and category.
- [ ] In the in‑app browser, **every** navigation to a matched host is paused and
      only resumes after an explicit proceed.
- [ ] For sensitive targets in **category mode**, no raw URL or host is ever
      written to disk (verify the store with a hex dump / inspection).
- [ ] Face ID is required to view sensitive reflection/history; the store is
      file‑protected when the device is locked.
- [ ] **No network calls** leave the device for sensitive flows (verify with a
      proxy) — no partner reports, no screenshots, no cloud categorization.
- [ ] Firm Mode shields a ≤50 list; the UI prevents exceeding 50 and explains the
      cap; Apple's adult filter covers the long tail.
- [ ] "Wipe sensitive data" removes all sensitive rows and rules irrecoverably.
- [ ] Copy review confirms non‑shaming, ACT‑aligned language; no alarm/red UI in
      sensitive flows.

## References

- iOS web interception:
  [Build an iOS Safari Web Extension](https://medium.com/@razapadhani/how-to-build-an-ios-safari-web-extension-268cddfd6d65) ·
  [Redirect Web (App Store)](https://apps.apple.com/us/app/redirect-web-browser-ext/id1571283503) ·
  [Apple Forums: intercept + redirect to warning page](https://developer.apple.com/forums/thread/721970) ·
  [WKWebView in‑app browser](https://www.momentslog.com/development/ios/creating-a-custom-in-app-browser-integrating-wkwebview-for-web-content) ·
  [Intercepting WKWebView navigation](https://kumarreddy-b.medium.com/custom-scheme-handling-in-uiwebview-wkwebview-bbeb2f3f6cc1)
- Screen Time / Family Controls web gating:
  [A Developer's Guide to Screen Time APIs](https://medium.com/@juliusbrussee/a-developers-guide-to-apple-s-screen-time-apis-familycontrols-managedsettings-deviceactivity-e660147367d7) ·
  [ManagedSettings & shielding](https://oboe.com/learn/building-an-ios-content-filter-app-1n329rm/managedsettings-and-shielding-4) ·
  [50‑token shield limit](https://developer.apple.com/forums/thread/733361)
- Network Extension content filter:
  [NEFilterDataProvider](https://developer.apple.com/documentation/networkextension/nefilterdataprovider) ·
  [iOS content‑filter constraints (supervised/MDM)](https://factually.co/fact-checks/technology/ios-network-extension-content-filter-e38e9d) ·
  [WWDC25: Filter and tunnel traffic](https://developer.apple.com/videos/play/wwdc2025/234/)
- NSFW prior art:
  [Canopy vs Covenant Eyes](https://everaccountable.com/blog/canopy-vs-covenant-eyes-which-porn-blocker-is-better/) ·
  [Covenant Eyes vs alternatives (2026)](https://www.barchart.com/story/news/2235198/covenant-eyes-vs-alternatives-june-2026-how-the-screen-accountability-pioneer-compares-to-canopy-accountable2you-and-ever-accountable)
- Behavioral evidence (ACT / shame):
  [Twohig & Crosby 2010 — ACT for problematic internet porn](https://www.sciencedirect.com/science/article/abs/pii/S0005789410000043) ·
  [Addiction & Mindfulness: porn & ACT (2019)](https://www.tandfonline.com/doi/abs/10.1080/10720162.2019.1576560) ·
  [Psychology Today — treatments for problematic porn use](https://www.psychologytoday.com/us/blog/women-who-stray/202402/treatments-for-problematic-pornography-use)
- Internal: [0001 — Interception & Data Architecture](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)
