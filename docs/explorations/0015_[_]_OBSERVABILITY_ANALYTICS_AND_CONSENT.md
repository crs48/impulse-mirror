# Observability, Privacy-Preserving Analytics, and Consent Across Every Surface

## Problem Statement

A friend tried to use Attention Mirror and "the app didn't load" — and we have
**zero data** on why. Today we are flying blind across every surface we ship:

- We can't see **who visits** the landing site (countries, referrers, which
  sections convert).
- We can't see **JavaScript errors** that break the site or any future web demo
  before a visitor ever reaches the App Store.
- We can't see **crashes or hangs** in the native iOS app once it's on real
  devices.
- We will be equally blind on the **cloud server** the roadmap calls for
  (entitlements, aggregation, sync — 0006/0007), where a single bad deploy could
  silently break paying customers.

We want to fix this with **Sentry** (errors/crashes) and **minimal,
privacy-preserving web analytics** (the prompt names PostHog) — instrumented
"through everything": the static website, the demo app, the native app, and the
cloud server. We also want this done **gracefully**: opt-in where appropriate,
with proper GDPR / cookie-consent handling on the websites.

But there is a hard constraint that makes this exploration more than a
copy-paste-the-SDK exercise: **Attention Mirror's entire brand is "no
tracking."** The promise is written, verbatim, in three places in the shipping
product:

- [`site/src/components/Principles.astro:5`](../../site/src/components/Principles.astro) —
  _"No account, no servers, no analytics. Your attention is nobody's business but
  yours."_
- [`site/src/components/Faq.tsx:10`](../../site/src/components/Faq.tsx) — _"There's
  no account, no server, and no analytics."_
- [`site/src/pages/privacy.md`](../../site/src/pages/privacy.md) — _"This site
  uses no cookies, no analytics, no trackers… If a future version ever collects
  or transmits data, this page will be updated **before** that happens, and any
  such feature will be clearly opt-in."_

So the real question is not "which SDK?" It is: **how do we get the
observability we need without breaking the promise that makes the product worth
trusting?** This document answers that.

## Executive Summary

The answer is to **tier instrumentation by surface and by sensitivity**, and to
choose tools that are privacy-preserving enough that we keep the brand intact —
in most cases without ever needing a cookie banner.

```mermaid
flowchart LR
    subgraph WEB["Web surfaces (users expect instrumentation)"]
        SITE["Static site<br/>(Astro / GitHub Pages)"]
        DEMO["Web demo<br/>(interactive 'try it')"]
    end
    subgraph NATIVE["Native app (the privacy core)"]
        IOS["iOS SwiftUI app"]
    end
    subgraph SERVER["Cloud (future)"]
        SRV["Our cloud server<br/>(entitlements / aggregation)"]
        HUB["Customer 'cloud hubs'<br/>(self-hosted)"]
    end

    SITE -->|"cookieless analytics + JS errors"| T2["Tier 2: aggregate,<br/>no consent banner"]
    DEMO -->|"cookieless analytics + JS errors"| T2
    SRV  -->|"server error tracking"| T1["Tier 1: operational,<br/>legitimate interest"]
    IOS  -->|"crashes only, opt-in"| T3["Tier 3: opt-in,<br/>off by default"]
    HUB  -->|"diagnostics the operator<br/>chooses to share"| T3

    style NATIVE fill:#e8f5e9,stroke:#2e7d32
    style T3 fill:#fff3e0,stroke:#e65100
```

**The recommendation in one paragraph:** Put **cookieless, no-PII web analytics**
(recommend **Plausible**, or self-hosted **Umami**; PostHog is overkill for a
marketing site) and **Sentry's browser SDK with errors-only, PII scrubbed, EU
region, no Session Replay** on the **website and web demo** — this is
operationally what we need, and it **does not legally require a cookie banner**.
On the **cloud server**, run **Sentry Node** server-side under legitimate
interest. Keep the **native iOS app essentially zero-telemetry by default** — use
Apple's **MetricKit** (a first-party, no-third-party crash channel) and a
**one-tap, opt-in "Send diagnostics"** button that reuses the **already-PII-free**
diagnostics report we built for the troubleshooter
(`Diagnostics.swift` **(deleted in `6066e76`; the replacement is [`DiagnosticsView.swift`](../../AttentionMirror/Help/DiagnosticsView.swift) + [`BugReport.swift`](../../AttentionMirror/Help/BugReport.swift), 0051)**). For
customer-operated cloud hubs, telemetry is **off by default** and the operator
opts in. Then **rewrite the brand copy** from the absolute "no analytics" to the
still-strong, now-accurate "**no tracking, no cookies, no selling your data —
privacy-preserving, aggregate-only analytics on our website**," and **update the
privacy policy before anything ships** (the policy literally promises this).

Net effect: we go from blind to instrumented, the native app stays a genuine
"your data never leaves your phone" product, and we likely **never show a single
cookie banner** — which is itself the most on-brand outcome.

## Current State In The Repository

### Four surfaces, today

| Surface | What exists today | Instrumentation today |
|---|---|---|
| **Static website** | Astro 5 site in [`site/`](../../site), deployed to GitHub Pages via [`.github/workflows/deploy-site.yml`](../../.github/workflows/deploy-site.yml) at `crs48.github.io/attention-mirror` | **None.** No script tags, no analytics, no error tracking. |
| **"Demo app"** | No standalone web demo yet. The site has **mockup** components ([`ReflectionMock.astro`](../../site/src/components/ReflectionMock.astro), [`MirrorShowcase.astro`](../../site/src/components/MirrorShowcase.astro), [`DeviceFrame.astro`](../../site/src/components/DeviceFrame.astro)) and the **native** app has an in-app demo step (0011). A browser-playable demo is implied but not built. | N/A |
| **Native iOS app** | SwiftUI + SwiftData in [`AttentionMirror/`](../../AttentionMirror), local-first, no network code at all | **None.** No crash reporting, no analytics. |
| **Cloud server** | Does **not exist**. Specced as a future need: entitlements server (0006), anonymous aggregation backend (0007). README: _"local-first, no account, no backend in v1."_ | N/A |

### The promise is load-bearing and repeated

The "no analytics" claim isn't a throwaway line — it's a top-level **selling
point** rendered in the UI:

- [`Principles.astro:5`](../../site/src/components/Principles.astro): one of the
  "Three promises."
- [`Faq.tsx:10`](../../site/src/components/Faq.tsx): the answer to "Where does my
  data go?"
- [`privacy.md`](../../site/src/pages/privacy.md): a dedicated _"This website
  collects nothing"_ section **and** a forward-looking commitment to update the
  page **before** any collection and to make it **opt-in**.

Any analytics work **must** treat updating this copy as a first-class, blocking
task — not a footnote.

### Seams that already help us

The repo is unusually well-prepared for privacy-respecting telemetry because the
team already thinks this way:

- **A PII-free diagnostics report already exists.**
  `Diagnostics.swift` **(deleted in `6066e76`; the replacement is [`DiagnosticsView.swift`](../../AttentionMirror/Help/DiagnosticsView.swift) + [`BugReport.swift`](../../AttentionMirror/Help/BugReport.swift), 0051)** produces
  `"Attention Mirror diagnostics — iOS 17.5; everFired=true; canReopen=false;
  apps=3"` — booleans, version, and a **count**, with an explicit comment:
  _"never the names of the apps the user tracks."_ This is exactly the payload an
  **opt-in "Send diagnostics" button** would transmit. The hard
  what-to-redact work is done.
- **A local-first export already exists.**
  [`AttemptsExport.swift`](../../AttentionMirror/Core/AttemptsExport.swift) shows
  the team's posture: data is the user's, it leaves only when they choose
  (share sheet). Telemetry should mirror that consent model.
- **Self-diagnosis logic already routes failures.** `SetupDiagnosis.likelyCause`
  already classifies the exact failure the friend hit ("the app didn't load" →
  automation never fired vs. can't reopen). Telemetry would let us see the
  **distribution** of these causes across users, not just help one user at a
  time.
- **A central entitlements seam exists.**
  `Entitlements.swift` (since removed; see [`TelemetryConsent.swift`](../../AttentionMirror/Core/TelemetryConsent.swift)) is the
  model for "one source of truth, swappable later." A telemetry consent flag
  should follow the same pattern (`TelemetryConsent.shared`).
- **The privacy manifest is unwritten.** `Info.plist` is generated from
  [`project.yml`](../../project.yml); there is no `PrivacyInfo.xcprivacy` yet. If
  we add any SDK (or even use MetricKit), we'll need one (Apple has required
  privacy manifests since May 2024).

## External Research

Three deep research passes (web analytics, Sentry/error tracking, GDPR/consent
law) produced the following, with sources in [References](#references).

### Privacy-preserving web analytics (2026)

| Tool | Cookies? | Consent banner needed? | EU hosting | Self-host / license | Free tier | Script | Scope |
|---|---|---|---|---|---|---|---|
| **Plausible** | No | No (cookieless, server-side hash) | Yes (EU-owned, DE/FI) | Yes — AGPL-3.0 | None (30-day trial) | ~1 KB | Pageviews, referrers, countries |
| **Umami** | No | No | Cloud unspecified; self-host anywhere | Yes — **MIT** | 100k events/mo (Cloud Hobby) | ~3 KB | Pageviews + custom events |
| **GoatCounter** | No | No | Self-host anywhere | Yes — EUPL-1.2 | Free (non-commercial) | ~0.9 KB | Pageviews + campaigns |
| **Cloudflare Web Analytics** | No | No | CF global | No | Free, unlimited | ~4 KB | Pageviews + Core Web Vitals |
| **Fathom** | No | No | Yes (Frankfurt, never US) | No | None (trial) | ~1–2 KB | Pageviews |
| **PostHog** | **Yes** by default; cookieless mode exists | No in cookieless mode (but you lose identity, replay, cross-session) | EU Cloud (Frankfurt) | Yes — MIT | 1M events/mo | ~50 KB+ full SDK | **Full product analytics**: funnels, replay, flags, A/B, surveys |

**Takeaways:** (1) All the cookieless tools avoid a consent banner by storing
**nothing** on the device — Article 5(3) of the ePrivacy Directive never fires.
(2) **PostHog is overkill for a marketing site** — it's a behavioral-analytics
platform; cookieless mode strips out most of what makes it PostHog and its full
SDK is ~50× the size of Plausible's. Its sweet spot is the **interactive web
demo**, where funnels ("how far through the demo do people get?") have real
value. (3) GitHub Pages caveat: with a `github.io` subdomain you can't proxy the
beacon, so adblockers will block any of these to some degree — fine for
directional traffic data; a custom domain later would let us proxy.

### Sentry and alternatives (2026)

- **Sentry browser SDK** defaults are **more data-hungry than expected**: the
  current `dataCollection` option defaults `cookies`, `httpBodies`, `queryParams`,
  and `userInfo` (IP/email/username context) to **ON** (`sendDefaultPii` is now
  deprecated). A privacy-first init **must** set `userInfo:false`, `cookies:false`
  and strip residuals in `beforeSend`.
- **Session Replay requires consent — full stop.** It records DOM interactions
  (behavioral profiling) and persists session state on the device. Do **not**
  enable it without a real consent flow. Errors-only does **not** require this.
- **EU data residency** (`de.sentry.io`) is available on all plans **but only if
  chosen at org creation** — there's no migration path. Choose EU from day one.
- **Sentry Cocoa SDK (iOS)** sends **no IP, no email, no user identity by
  default** (until you call `setUser` / set `sendDefaultPii=true`), uses a random
  per-install UUID (never IDFA), and ships its own `PrivacyInfo.xcprivacy`.
  Crash/Diagnostic data must still be declared on the App Store nutrition label.
- **MetricKit** (iOS 14+) is a genuine **zero-third-party** crash/hang/OOM
  channel: iOS hands your app `MXDiagnosticPayload` batches. Crucially, it is
  **not** gated by the "Share With App Developers" toggle (confirmed by an Apple
  engineer) — it runs for all users and is developer-controlled. Limitations:
  ~24h delivery delay, unsymbolicated stack traces, no real-time alerting, no
  custom events. Great as the **default, on-device-friendly** crash channel;
  weaker than Sentry for live debugging.
- **GlitchTip** is an **MIT-licensed, Sentry-API-compatible** self-hostable
  alternative (same DSNs, same SDKs) — runs on Postgres + Redis + 2 containers
  (~1–2 GB RAM) vs. Sentry's ~20-container, 16 GB+ self-host footprint. It lacks
  Session Replay and profiling — which, for us, is a **feature**, not a gap.
- **Pricing (2026):** Sentry free "Developer" tier = 5k errors/mo, 1 user, 0
  replays (plenty to start). Team ≈ $26/mo. GlitchTip self-host ≈ a small VPS.

### GDPR / ePrivacy / consent (2026)

The single most important legal finding, because it reshapes the whole plan:

> **The consent-banner trigger is not "cookies." It is the "storing of, or access
> to, information on the user's device" (ePrivacy Directive Art. 5(3) / UK PECR
> Reg. 6).** Purely **server-side** analytics that write/read **nothing** on the
> device — and don't retain raw IPs — are **outside Art. 5(3) entirely**. No
> banner required. (EDPB Guidelines 2/2023; CNIL Sheet 16; Plausible's legal
> assessment.)

Supporting points:

- **IP address is personal data** (CJEU _Breyer_), so transient IP handling must
  be hashed/truncated and not retained, and must stay in-region (EU).
- **Error tracking can rest on legitimate interest** (GDPR Art. 6(1)(f),
  analogous to Recital 49 IT-security monitoring) **if** PII is minimized, IP not
  stored identifiably, and it's disclosed — **except** Session Replay, which
  needs consent.
- **A compliant banner (if ever needed)** must have reject-as-easy-as-accept on
  the first layer, no pre-ticked boxes, granular purposes, and **no** "implied
  consent" via scrolling.
- **The irony is real:** putting a cookie banner on a genuinely cookieless site
  is unnecessary **and** signals you're collecting more than you are. Plausible's
  own framing: _"the best way to optimize opt-in rate is to build a website that
  doesn't require an opt-in in the first place."_ For a privacy brand, **no
  banner is the most on-brand outcome** — achieved by tool choice, not by a fancy
  CMP.

**Decision rule** distilled from the research:

```mermaid
flowchart TD
    Q1{"Does it store to / read from<br/>the user's device?<br/>(cookie, localStorage,<br/>fingerprint)"}
    Q1 -->|No| Q2{"Does it retain raw IP<br/>or other PII?"}
    Q1 -->|Yes| BANNER["Consent banner required<br/>(or make it strictly necessary)"]
    Q2 -->|No| NONE["No banner.<br/>Disclose in privacy policy."]
    Q2 -->|Yes| Q3{"Can you hash/truncate IP,<br/>keep EU-only, legitimate interest?"}
    Q3 -->|Yes, errors only| LI["No banner.<br/>Legitimate interest + disclosure."]
    Q3 -->|No / Session Replay / marketing| BANNER

    style NONE fill:#e8f5e9,stroke:#2e7d32
    style LI fill:#e8f5e9,stroke:#2e7d32
    style BANNER fill:#ffebee,stroke:#c62828
```

## Key Findings

1. **"No analytics" and "we'll instrument everything" cannot both survive
   literally.** Something must give. The resolution is to **narrow the promise to
   what users actually care about** ("no tracking, no cookies, we don't sell or
   profile you") and keep the **native app** — the part where the promise matters
   most — genuinely telemetry-free by default.
2. **The web surfaces are the cheap, high-value win.** Visitors *expect* websites
   to count visits and report errors; this is where the friend's "didn't load"
   failure most plausibly lives; and cookieless tools mean **no banner, no brand
   damage**. Do this first.
3. **The native app is the sacred surface.** Adding default-on product analytics
   here would be the single most damaging thing we could do to the brand. Crash
   reporting is defensible, but it should be **opt-in** (or via the no-network
   MetricKit channel), reusing the **already-PII-free** diagnostics payload.
4. **We almost certainly never need a cookie banner** — if we pick cookieless
   analytics and errors-only Sentry. The banner only becomes mandatory if we
   later add Session Replay, PostHog with cookies, or marketing pixels. So build
   the banner **only when** a consent-requiring feature is actually adopted.
5. **Customer "cloud hubs" are a distinct trust boundary.** If customers ever run
   their own instances, instrumenting *their* deployment tracks *their* users.
   Default **off**; let the operator opt in to share diagnostics. Our own cloud
   server is different — we can instrument it freely (it's our infrastructure).
6. **The privacy policy is a contract we wrote.** It promises to update **before**
   collecting and to make features **opt-in**. Shipping analytics without
   updating it first would break our own stated commitment — a worse look than
   the analytics themselves.
7. **EU-region-at-creation and PII-scrubbing are one-way doors.** Sentry's EU org
   can't be migrated later; Plausible/Umami EU hosting must be chosen up front.
   Get these right on day one.

## Options And Tradeoffs

### A. Web analytics tool

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| **Plausible (EU cloud)** | Cleanest "no banner" legal story; tiny script; lovely dashboard; EU-owned | $9/mo min, no free tier; AGPL if self-hosting | **Recommend** for the site if budget is fine |
| **Umami (self-host or Cloud Hobby)** | MIT; free Cloud Hobby (100k/mo); custom events for the demo | Self-host = a box to run; Cloud EU residency unspecified | **Recommend** if you want $0 / custom events |
| **Cloudflare Web Analytics** | Free, unlimited, zero-config-ish | Beacon blocked on `github.io` (no proxy); CF lock-in | Fallback only |
| **PostHog (cookieless, EU)** | Funnels/replay/flags; 1M/mo free | Overkill for a marketing site; big SDK; cookieless strips its value | **Only** for the interactive demo, later |
| **GoatCounter** | Free non-commercial; smallest script; works on Pages | Spartan; non-commercial license nuance | Great for a hobby launch |

### B. Error/crash tracking tool

| Option | Web | iOS | Server | Pros | Cons |
|---|---|---|---|---|---|
| **Sentry (EU, errors-only)** | ✅ | ✅ Cocoa | ✅ Node | One tool everywhere; great DX; free tier | Data-hungry defaults; replay tempting; SaaS |
| **GlitchTip (self-host)** | ✅ | ✅ (Sentry SDK) | ✅ | MIT; full data control; cheap; no replay to misuse | A box to run; no replay/profiling |
| **MetricKit (iOS only)** | ❌ | ✅ | ❌ | Zero third-party; on-device-respecting; all users | 24h delay; unsymbolicated; no live alerts |

### C. Native-app telemetry posture (the consequential one)

```mermaid
stateDiagram-v2
    [*] --> NoTelemetry: install (default)
    NoTelemetry --> MetricKitOnly: ship MetricKit<br/>(no network unless we forward)
    NoTelemetry --> OptInCrash: user enables<br/>"Send crash reports"
    NoTelemetry --> OptInDiag: user taps<br/>"Send diagnostics" (one-shot)
    OptInCrash --> NoTelemetry: user disables
    OptInDiag --> NoTelemetry: one-shot, returns to off
    note right of NoTelemetry
        Brand-critical default.
        "Your data never leaves
        your phone" stays true.
    end note
```

| Posture | Brand fit | Debug value | Verdict |
|---|---|---|---|
| Nothing (status quo) | Perfect | Zero | Untenable now we have device users |
| **MetricKit default + opt-in "Send diagnostics"** | Excellent | Good (crashes + the friend's exact failure class) | **Recommend** |
| Sentry Cocoa, **opt-in**, no PII | Good | Best (live, symbolicated) | Add later if MetricKit insufficient |
| Sentry Cocoa, **default-on** | Poor (breaks the spirit) | Best | **Reject** |
| PostHog product analytics in-app | Brand-fatal | High | **Reject** |

### D. Consent strategy

| Option | When it fits | Verdict |
|---|---|---|
| **No banner (tool choice avoids the trigger)** | Cookieless analytics + errors-only Sentry | **Recommend now** |
| **Klaro (self-hosted, MIT CMP)** | If/when Session Replay or PostHog-with-cookies ships | Build only when needed |
| Commercial CMP (Cookiebot/CookieYes/Termly) | If we want auto-scan + policy generation | Overkill for an indie privacy brand |

## Recommendation

Ship in **four phases**, smallest-blast-radius first. The native app's
zero-default posture and the privacy-policy update are non-negotiable.

```mermaid
flowchart TD
    P0["Phase 0 — Truth in copy<br/>Rewrite 'no analytics' → 'no tracking,<br/>no cookies'; update privacy policy FIRST"]
    P1["Phase 1 — Website (the cheap win)<br/>Plausible/Umami (cookieless) +<br/>Sentry browser (errors-only, EU, scrubbed)"]
    P2["Phase 2 — Web demo<br/>same analytics + errors; add PostHog<br/>funnels only if demo gets rich"]
    P3["Phase 3 — Native iOS<br/>MetricKit default + opt-in 'Send diagnostics'<br/>reusing Diagnostics.swift payload"]
    P4["Phase 4 — Cloud server (when it exists)<br/>Sentry Node (legitimate interest);<br/>customer hubs OFF by default, operator opt-in"]

    P0 --> P1 --> P2 --> P3 --> P4
    style P0 fill:#fff3e0,stroke:#e65100
    style P3 fill:#e8f5e9,stroke:#2e7d32
```

**Concrete choices:**

1. **Analytics:** **Plausible** (EU cloud) for the site — or **Umami**
   (self-hosted / Cloud Hobby) if you prefer $0 and custom events. **Not**
   PostHog for the marketing site. Reserve PostHog (cookieless, EU) for the
   **web demo** if/when it becomes a real funnel worth measuring.
2. **Errors:** **Sentry**, **EU region chosen at org creation**, **errors-only**
   (`replaysSessionSampleRate: 0`), `userInfo:false`, `cookies:false`,
   `sendDefaultPii:false`, with a `beforeSend` PII scrub. One Sentry org spans
   web + iOS + server. (If you'd rather own the data end-to-end, **GlitchTip
   self-hosted** is a drop-in — same SDKs.)
3. **Native app:** **MetricKit** as the default crash/hang channel, plus an
   **opt-in** "Send diagnostics" action that transmits the existing PII-free
   `SetupDiagnosis.report(...)` string. Defer Sentry Cocoa until MetricKit's
   delay/symbolication proves insufficient; if added, make it **opt-in, no PII**.
   Add `PrivacyInfo.xcprivacy` + App Store nutrition-label entries for
   Crash/Diagnostic data.
4. **Cloud server / hubs:** **Sentry Node** server-side on our infra (legitimate
   interest, PII scrubbed, EU). For **customer-operated hubs**: telemetry
   **off by default**, a clear operator opt-in ("Help us debug by sharing
   anonymized error reports"), and never forward end-user content.
5. **Consent:** **No banner now** — our tool choices keep us outside Art. 5(3).
   Pre-write a **Klaro** config and a minimal banner component, but only wire it
   up the day a consent-requiring feature (Session Replay, PostHog cookies,
   marketing) actually ships.

## Example Code

### Astro site — analytics + errors-only Sentry, no banner (Phase 1)

Add to [`site/src/layouts/Base.astro`](../../site/src/layouts/Base.astro) `<head>`:

```astro
---
// Only load in production builds, and only if the keys are set, so dev/CI stay clean.
const ANALYTICS = import.meta.env.PROD && import.meta.env.PUBLIC_PLAUSIBLE_DOMAIN;
const SENTRY = import.meta.env.PROD && import.meta.env.PUBLIC_SENTRY_DSN;
---
{ANALYTICS && (
  <script
    defer
    data-domain={import.meta.env.PUBLIC_PLAUSIBLE_DOMAIN}
    src="https://plausible.io/js/script.js"
  />
)}
{SENTRY && (
  <script type="module" set:html={`
    import * as Sentry from "https://esm.sh/@sentry/browser@10";
    Sentry.init({
      dsn: "${import.meta.env.PUBLIC_SENTRY_DSN}",   // a de.sentry.io DSN (EU region)
      tracesSampleRate: 0,                            // no perf tracing
      replaysSessionSampleRate: 0,                    // NO Session Replay (would need consent)
      replaysOnErrorSampleRate: 0,
      dataCollection: { userInfo: false, cookies: false, httpBodies: [] },
      sendDefaultPii: false,
      beforeSend(event) {
        if (event.user) { delete event.user.ip_address; delete event.user.email; }
        return event;
      },
    });
  `} />
)}
```

> No cookies, no localStorage, no Session Replay, no retained IP → **no consent
> banner required**. Keys live in repo/CI secrets as `PUBLIC_*` env vars (Astro
> exposes only `PUBLIC_`-prefixed vars to the client).

### Native iOS — opt-in diagnostics reusing the existing PII-free report (Phase 3)

A consent flag in the `Entitlements.swift` style:

```swift
// AttentionMirror/Core/TelemetryConsent.swift
import Foundation

/// Single source of truth for telemetry consent. Default OFF — the brand promise.
@MainActor @Observable
final class TelemetryConsent {
    static let shared = TelemetryConsent()
    private init() {}

    private let key = "telemetry.crashReports.enabled"
    var crashReportsEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }   // false by default
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
```

One-shot "Send diagnostics" — transmits ONLY the existing PII-free string:

```swift
// Reuses SetupDiagnosis.report(...) from Help/Diagnostics.swift (deleted; see 0051) — booleans,
// iOS version, and an app COUNT. Never app names, never reasons, never attempts.
func sendDiagnostics(for target: Target, targetCount: Int) async {
    let report = SetupDiagnosis.run(for: target).report(targetCount: targetCount)
    // POST `report` to our endpoint (or attach as a Sentry message if opted in).
    // Show the user the exact text first — consent is informed only if they see it.
}
```

### MetricKit — zero-third-party crash channel (Phase 3)

```swift
import MetricKit

final class DiagnosticsSubscriber: NSObject, MXMetricManagerSubscriber {
    static let shared = DiagnosticsSubscriber()
    func start() { MXMetricManager.shared.add(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        // iOS batches these (~daily). Crashes, hangs, OOM kills, watchdogs.
        // If (and only if) the user opted in, forward a redacted summary.
        guard TelemetryConsent.shared.crashReportsEnabled else { return }
        for payload in payloads { /* summarize crashDiagnostics, no PII, forward */ }
    }
}
```

### Customer cloud hub — operator-controlled, off by default (Phase 4)

```ts
// Server boots telemetry ONLY if the operator turned it on. Default: silent.
const TELEMETRY = process.env.AM_SHARE_DIAGNOSTICS === "true"; // operator opt-in
if (TELEMETRY) {
  Sentry.init({
    dsn: process.env.AM_SENTRY_DSN,          // de.sentry.io
    tracesSampleRate: 0.05,
    sendDefaultPii: false,
    beforeSend(event) {
      // Strip anything that could identify the hub's end-users.
      delete event.user; delete event.request?.cookies; return event;
    },
  });
}
```

## Risks And Open Questions

- **Brand perception even from cookieless analytics.** Some privacy-maximalist
  users will object to *any* analytics. Mitigation: be loud and specific about
  *what we don't do* (no cookies, no profiling, no selling, native app
  untouched), and keep it to the website. **Open question:** is the marketing
  upside (knowing what converts) worth any erosion of the absolutist stance? A
  defensible middle: even cheaper, ship **only** error tracking first (pure
  operational need) and decide on analytics after.
- **GitHub Pages can't proxy the beacon** (`github.io` subdomain), so adblockers
  undercount. Acceptable for directional data; a **custom domain** later unlocks
  first-party proxying. **Open question:** is a custom domain on the roadmap?
- **EU-region one-way doors.** Forget to choose EU at Sentry/Plausible setup and
  the only fix is recreating the org. Bake "choose EU" into the setup checklist.
- **"Demo app" is underspecified.** Is it the in-app demo (0011), or a new
  browser-playable demo? The friend's "didn't load" implies a **web** artifact.
  Clarify scope before building PostHog funnels for something that may not exist.
- **MetricKit's limits** (24h delay, unsymbolicated, no live alerts) may not
  satisfy "I want to know *now* why it broke." If real-time is required, we jump
  to opt-in Sentry Cocoa sooner — accepting the heavier brand conversation.
- **Self-host vs. SaaS for Sentry.** GlitchTip keeps all data on our infra
  (maximally on-brand) but is one more box to operate. SaaS Sentry-EU is less ops
  but a third-party processor (needs a DPA + disclosure). **Open question:**
  appetite for running infra?
- **App Store privacy nutrition label.** Any crash/diagnostic collection — even
  MetricKit forwarded with consent — must be declared. Mis-declaring is a review
  risk. Get the `PrivacyInfo.xcprivacy` right.
- **The legal "no banner" position is strong but not 100% settled** in Germany/
  Austria (per the EDPB 2/2023 nuance on UA/IP "access"). Mitigation: cookieless
  tools + EU hosting + privacy-policy disclosure put us firmly in the
  low-risk majority; revisit if we ever target those markets aggressively.

## Implementation Checklist

### Phase 0 — Truth in copy (do this first, it's a contract)
- [x] Decide the new promise wording (chosen: _"No tracking. No cookies. We never
      sell or profile you. The app keeps everything on your device; our website
      uses privacy-preserving, aggregate-only analytics."_).
- [x] Update [`Principles.astro:5`](../../site/src/components/Principles.astro),
      [`Faq.tsx:10`](../../site/src/components/Faq.tsx) (and added a new "Do you
      track me?" FAQ that turns it into a trust signal).
- [x] Rewrite [`privacy.md`](../../site/src/pages/privacy.md): split "app keeps
      data on device" (still true) from "website uses cookieless analytics +
      error tracking"; lists the tools, EU region, and what is/isn't collected;
      keeps the on-device / opt-in guarantees explicit.
- [x] Add a short **Telemetry** note to [`terms.md`](../../site/src/pages/terms.md).

### Phase 1 — Website
- [ ] **(manual)** Create analytics account **in the EU region** (Plausible EU) or
      stand up **Umami** (EU host); add site/domain.
- [ ] **(manual)** Create **Sentry org in the EU region** (one-way door); make a
      `site` project; copy the `de.sentry.io` DSN.
- [x] Wire the `Base.astro` snippet (prod-only, errors-only, PII-scrubbed, Sentry
      dynamic-imported so it isn't bundled/loaded without a DSN); read
      `PUBLIC_PLAUSIBLE_DOMAIN` / `PUBLIC_SENTRY_DSN`. _(Manual: add those two as
      repo **Variables** once the accounts exist — documented in the workflow.)_
- [x] Confirm the GitHub Actions build passes the env vars through to
      [`deploy-site.yml`](../../.github/workflows/deploy-site.yml) (job-level `env`
      from repo Variables).
- [x] Verify **no cookies / localStorage** are set — confirmed by design
      (Plausible is cookieless; Sentry errors-only, no Replay) and by build
      inspection (no Sentry chunk / Plausible tag emitted without keys). Runtime
      DevTools check tracked in the Validation Checklist.

### Phase 2 — Web demo (if/when it exists)
- [ ] Reuse the same analytics + Sentry config on the demo route.
- [ ] **Only if** the demo is a real funnel: add **PostHog** (EU, `cookieless_mode:
      "always"`) for step-completion funnels; proxy if a custom domain exists.

### Phase 3 — Native iOS
- [x] Add [`TelemetryConsent.swift`](../../AttentionMirror/Core/TelemetryConsent.swift)
      (default **off**), modeled on
      `Entitlements.swift` (since removed; see [`TelemetryConsent.swift`](../../AttentionMirror/Core/TelemetryConsent.swift)) /
      `OnboardingState` (stored + `didSet` persist, so SwiftUI observes it).
- [x] Wire the **MetricKit** subscriber
      ([`CrashDiagnostics.swift`](../../AttentionMirror/Core/CrashDiagnostics.swift),
      started in [`AttentionMirrorApp.swift`](../../AttentionMirror/App/AttentionMirrorApp.swift));
      keeps only a PII-free counts-and-version summary on device; sharing gated on
      consent.
- [x] Add the opt-in **"Attach crash diagnostics"** toggle + crash-summary row in
      the troubleshooter
      (`TroubleshooterView.swift` **(deleted in `6066e76`; the replacement is [`DiagnosticsView.swift`](../../AttentionMirror/Help/DiagnosticsView.swift) + [`BugReport.swift`](../../AttentionMirror/Help/BugReport.swift), 0051)**);
      `openIssue()` appends the crash line **only** when opted in, and the user
      reviews the full prefilled GitHub issue body before submitting.
- [x] Add [`AttentionMirror/PrivacyInfo.xcprivacy`](../../AttentionMirror/PrivacyInfo.xcprivacy)
      (auto-included by XcodeGen into the Resources phase — verified in the built
      bundle). Declares **no tracking** and **no automated data collection**
      (correct: the app transmits nothing on its own), plus the UserDefaults
      required-reason API (CA92.1). _If auto crash-reporting is ever added, declare
      Crash Data here then._
- [ ] **(manual)** Fill the App Store Connect privacy nutrition label. **Superseded
      by [0052](0052_[_]_ANONYMOUS_TELEMETRY_AND_THE_ATTENTION_CORPUS.md):** the
      honest answer is no longer "no data collected" — it is Crash Data,
      Performance Data, and Product Interaction, all **Not Linked to You**, with
      tracking off. See `AttentionMirror/PrivacyInfo.xcprivacy`.
- [x] ~~**(deferred)** Evaluate opt-in **Sentry Cocoa**~~ — **decided and shipped in
      [0052](0052_[_]_ANONYMOUS_TELEMETRY_AND_THE_ATTENTION_CORPUS.md)**, which
      lifted this doc's binding constraint (the absolute "no analytics" promise).
      Sentry Cocoa is pinned in `project.yml` and configured in
      `AttentionMirror/Core/CrashReporter.swift` with `sendDefaultPii = false`, no
      user identity, and **no session replay**. It is opt-**out** rather than
      opt-in, on a legitimate-interest basis — the one place 0052 departs from
      this doc's Tier 3 recommendation, because the promise it protected is gone.
      MetricKit is kept alongside it and now covers macOS too.

### Phase 4 — Cloud server (when built)
- [ ] Add **Sentry Node** with `instrument` imported first; EU DSN; `sendDefaultPii
      = false`; `beforeSend` strips user/cookies.
- [ ] For **customer hubs**: telemetry behind `AM_SHARE_DIAGNOSTICS` (default
      off); operator-facing opt-in UI; document that no end-user content leaves.
- [ ] Add a server `/health` + uptime check so "the server is down" is knowable
      independently of Sentry.

### Phase 5 — Consent (only if a consent-requiring feature ships)
- [ ] Pre-stage a **Klaro** config + a minimal first-layer banner (reject == accept,
      no pre-ticked boxes, granular).
- [ ] Wire it the day Session Replay / PostHog-cookies / marketing is adopted —
      not before.

## Validation Checklist
- [x] DevTools shows **zero cookies and zero localStorage/sessionStorage** set by
      us — verified locally via Playwright against the preview build
      (`document.cookie === ""`, both storages empty); production is identical by
      design (Plausible cookieless, Sentry errors-only).
- [ ] **(manual, needs account)** A deliberately thrown JS error appears in the
      Sentry **EU** project with **no IP, no email, no cookies** — config is
      verified in code (`replays*SampleRate: 0`, `sendDefaultPii: false`,
      `beforeSend` deletes `ip_address`/`email`); confirm against a live project.
- [ ] **(manual, needs account)** Analytics dashboard shows a test visit with
      country/referrer/page — and **no** individual user identifier.
- [x] The privacy policy is live and accurate **before** any beacon fires —
      guaranteed by deploy order: the policy ships in this PR while the beacons
      stay dormant until repo Variables are added (a post-merge step).
- [x] Fresh iOS install sends **nothing** over the network until the user opts in
      — verified: the app has **no** `URLSession`/network code at all; MetricKit
      stays on device; the crash line is attached only when the consent toggle is
      on, via a user-submitted GitHub issue.
- [x] "Send diagnostics" sends only the **exact** PII-free string — verified:
      `SetupDiagnosis.report(...)` is booleans + iOS version + app *count*, the
      crash line is counts + version only, and the user reviews the full prefilled
      GitHub issue body before submitting. No app names/reasons/attempts.
- [x] `PrivacyInfo.xcprivacy` validates (`plutil -lint` OK) and is bundled into
      the built `.app`; declares no collection, matching the honest nutrition-label
      answer ("no data collected"). _(Filling the label itself is manual.)_
- [ ] **(deferred)** (Server) A thrown error reaches Sentry with user/cookies
      stripped; a customer-hub instance with telemetry **off** sends nothing.
- [x] Re-read the three brand-copy locations — each is now **true**: Principles
      ("nothing that tracks you across the web"), FAQ ("the app… sends nothing on
      its own" + the new "Do you track me?" entry), and the split privacy policy.

## References

**Codebase**
- [`site/src/components/Principles.astro`](../../site/src/components/Principles.astro) — "no analytics" promise (UI)
- [`site/src/components/Faq.tsx`](../../site/src/components/Faq.tsx) — "no analytics" promise (FAQ)
- [`site/src/pages/privacy.md`](../../site/src/pages/privacy.md) — privacy policy + update commitment
- [`site/src/layouts/Base.astro`](../../site/src/layouts/Base.astro) — where site scripts would mount
- [`.github/workflows/deploy-site.yml`](../../.github/workflows/deploy-site.yml) — Pages deploy
- `AttentionMirror/Help/Diagnostics.swift` and `AttentionMirror/Help/TroubleshooterView.swift`
  — **both deleted in `6066e76`** (a scope trim), which is what left `reportLine()`
  dead and the privacy policy describing a button no user could find. Rebuilt by
  0051 as [`DiagnosticsView.swift`](../../AttentionMirror/Help/DiagnosticsView.swift)
  and [`BugReport.swift`](../../AttentionMirror/Help/BugReport.swift).
- `AttentionMirror/Core/Entitlements.swift` — also gone; the consent-flag pattern it
  modelled now lives in [`TelemetryConsent.swift`](../../AttentionMirror/Core/TelemetryConsent.swift).
- [`AttentionMirror/Core/AttemptsExport.swift`](../../AttentionMirror/Core/AttemptsExport.swift) — local-first, consent-driven export posture
- [`project.yml`](../../project.yml) — where `PrivacyInfo.xcprivacy` gets wired
- Related explorations: [0006 Monetization](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md) (entitlements server), [0007 Viral/Aggregation](0007_%5B_%5D_VIRAL_SOCIAL_DISTRIBUTION.md) (the only backend-needing piece), [0014 Setup Help](0014_%5B_%5D_SETUP_HELP_AND_TROUBLESHOOTING.md) (self-diagnosis)

**Analytics**
- Plausible — [cookieless analytics](https://plausible.io/cookieless-web-analytics), [GDPR legal assessment](https://plausible.io/blog/legal-assessment-gdpr-eprivacy), [do you need a banner?](https://plausible.io/blog/cookie-consent-banners), [data policy](https://plausible.io/data-policy)
- PostHog — [cookieless tracking](https://posthog.com/tutorials/cookieless-tracking), [GDPR compliance](https://posthog.com/docs/privacy/gdpr-compliance), [EU Cloud](https://posthog.com/blog/posthog-cloud-eu)
- Umami — [pricing](https://toolradar.com/tools/umami/pricing), [vs Plausible](https://eupick.com/blog/plausible-vs-umami/); GoatCounter — [site](https://www.goatcounter.com/), [on GitHub Pages](https://dev.to/iam_pbk/why-i-chose-goatcounter-for-my-github-pages-site-7k8)
- Cloudflare Web Analytics — [about](https://developers.cloudflare.com/web-analytics/about/), [adblocker note](https://community.cloudflare.com/t/cloudflare-web-analytics-blocked-by-ad-blockers/292362)
- [Script-size comparison (Nuxt Scripts)](https://scripts.nuxt.com/learn/privacy-first-analytics-compared)

**Error / crash tracking**
- Sentry JS — [data collected](https://docs.sentry.io/platforms/javascript/data-management/data-collected/), [options](https://docs.sentry.io/platforms/javascript/configuration/options/), [scrubbing](https://docs.sentry.io/platforms/javascript/data-management/sensitive-data/), [Session Replay privacy](https://docs.sentry.io/platforms/javascript/session-replay/privacy/)
- Sentry Apple — [data collected](https://docs.sentry.io/platforms/apple/data-management/data-collected/), [privacy manifest](https://docs.sentry.io/platforms/apple/guides/ios/data-management/apple-privacy-manifest/), [mobile privacy](https://docs.sentry.io/security-legal-pii/security/mobile-privacy/)
- Sentry — [Node guide](https://docs.sentry.io/platforms/javascript/guides/node/), [EU data residency](https://docs.sentry.io/organization/data-storage-location/), [pricing](https://sentry.io/pricing/), [GDPR best practices](https://sentry.io/trust/privacy/gdpr-best-practices/)
- GlitchTip — [6.1 release](https://glitchtip.com/blog/2026-03-23-glitchtip-6-1-released/), [self-host vs Sentry 2026](https://danubedata.ro/blog/self-host-sentry-glitchtip-error-tracking-2026)
- MetricKit — [Apple docs](https://developer.apple.com/documentation/MetricKit), [opt-in clarification (Apple forums)](https://developer.apple.com/forums/thread/733806), [in production (Medium)](https://medium.com/@mrhotfix/metrickit-in-production-what-apple-doesnt-document-and-why-you-still-need-crashlytics-sentry-2a3c9591ed05)

**GDPR / ePrivacy / consent**
- [EDPB Guidelines 2/2023 — technical scope of Art. 5(3)](https://www.edpb.europa.eu/our-work-tools/documents/public-consultations/2023/guidelines-22023-technical-scope-art-53-eprivacy_en)
- [EDPB Guidelines 05/2020 on consent (PDF)](https://www.edpb.europa.eu/sites/default/files/files/file1/edpb_guidelines_202005_consent_en.pdf), [Cookie Banner Taskforce report (PDF)](https://www.edpb.europa.eu/system/files/2023-01/edpb_20230118_report_cookie_banner_taskforce_en.pdf)
- [CNIL Sheet 16 — audience-measurement exemption](https://www.cnil.fr/en/sheet-ndeg16-use-analytics-your-websites-and-applications)
- [ICO — storage & access technologies guidance](https://ico.org.uk/for-organisations/direct-marketing-and-privacy-and-electronic-communications/guidance-on-the-use-of-storage-and-access-technologies/)
- [CJEU C-582/14 Breyer — IP as personal data](https://gdprhub.eu/index.php?title=CJEU_-_C-582/14_-_Patrick_Breyer)
- [EDPB Guidelines 1/2024 — legitimate interest (PDF)](https://www.edpb.europa.eu/system/files/2024-10/edpb_guidelines_202401_legitimateinterest_en.pdf)
- CMPs — [Klaro (MIT)](https://github.com/kiprotect/klaro), [Osano open-source CMP](https://developers.osano.com/cmp/)
- [Plausible discussion #1963 — nuance on "no banner needed"](https://github.com/plausible/analytics/discussions/1963)
