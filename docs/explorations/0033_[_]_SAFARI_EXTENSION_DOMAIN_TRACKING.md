# Safari Extension — Tracking Domains And URLs On The Open Web

> Status: exploration. The concrete build plan for the Safari Web Extension
> that [0002](0002_[_]_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md) recommended as
> the primary web interceptor and then deferred. Where 0002 mapped the whole
> web-gating design space (including NSFW/sensitive content), this doc designs
> the extension itself: how a user **saves a domain or a specific page** from
> Safari (share sheet or extension button), how a later visit to a tracked
> domain **routes into an Attention Mirror reflection**, how a **grace period**
> prevents prompt spam on leave-and-return, and how we **measure time-on-site**
> and report it back to the app. Companion to
> [0032](0032_[_]_APP_OPEN_INTERCEPTION_ARCHITECTURES.md), which settled the
> app-side interception question.

> **Implemented.** All four increments shipped: the App Group + evolved
> `WebTarget`/`WebVisit` model, the Share-extension + in-app capture, the Safari
> Web Extension (event-page background, `document_start` interstitial, grace
> passes) with `attentionmirror://reflect?webTarget=` routing into a full
> `WebReflectionView`, and accumulated time-on-site. **Validation honesty:** the
> logic is covered by unit tests (grace pass/bounce, slice stitching incl.
> multi-tab overlap + gap splitting, capture dedupe, sensitive exclusion, outbox
> roundtrip), a Node harness mirroring the content-script match/grace rules
> (domain/subdomain/page/suffix-trap), a Simulator screenshot of the web
> reflection via the deep link, confirmed App Group rules publishing, and a grep
> proving zero network egress. The one genuinely **device-only** step — enabling
> the extension in real Safari and watching a live interstitial + real visit
> duration — cannot run in the Simulator (same constraint as Shortcuts
> automations in 0031/0032) and remains a manual on-device pass.

## Problem Statement

Attention Mirror intercepts *app* opens (Shortcuts automation → App Intent) and
asks "why are you opening this?" But a large share of compulsive checking
happens in Safari — reddit.com, news sites, a specific thread you keep
reopening. Today the product is blind to all of it: `WebTarget` exists in the
schema ([`AttentionMirror/Model/WebTarget.swift`](../../AttentionMirror/Model/WebTarget.swift))
but nothing populates or intercepts it.

The feature we want, in the user's words:

1. **Capture** — on a website you want to track, tap a button (share sheet or
   similar) and save it: default to the whole domain (`reddit.com` everywhere),
   optionally just the exact page (one specific thread).
2. **Intercept** — when you open that domain again, route into Attention
   Mirror's "why are you opening this?" reflection.
3. **Grace period** — leaving and coming back shortly after shouldn't re-prompt
   over and over.
4. **Duration** — know how long the visit lasted (open → close) and report it
   back to the app's mirror.

Each of those collides with a real iOS platform constraint, and the design
below is shaped by four hard facts the research surfaced (§External Research):
extensions **cannot auto-launch their host app** (user gesture required), the
MV3 background **service worker is killed permanently on iOS** (use the
event-page form), **close events are best-effort** (accumulate durations
incrementally), and the extension and app **share no storage by default**
(this feature forces the project's first App Group).

## Executive Summary

- **Three new targets, one new App Group.** A Safari Web Extension target
  (interception + duration), a Share Extension target (zero-friction "save this
  site" from any share sheet), and `group.com.attentionmirror.shared` — the
  project's first App Group ([`ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift)
  explicitly notes none was needed until a second process appeared; that day is
  now).
- **The prompt happens *in Safari first*, app second — by necessity.** iOS
  requires a user gesture to open another app, so "take you to Attention
  Mirror" cannot be automatic. The faithful design: the content script covers
  the tracked page with a full-viewport **reflection interstitial** (our
  question, in Safari), and its buttons are the gesture — **"Reflect in
  Attention Mirror"** deep-links into the full app reflection
  (`attentionmirror://reflect?webTarget=…`, the seam
  [`DeepLinkRouter.swift`](../../AttentionMirror/App/DeepLinkRouter.swift)
  already reserves), **"Proceed"** grants a grace pass and reveals the page.
  This is exactly how one sec ships its Safari intervention.
- **Grace period = the web version of `ReflectCooldown`.** A per-rule expiry
  timestamp ("pass") stored in `browser.storage.local` and mirrored to the App
  Group: proceeding (or completing a reflection in-app) grants a configurable
  pass (default 10 min) during which revisits, reloads, and SPA navigations on
  that domain don't re-prompt.
- **Duration is accumulated, never computed at close.** iOS Safari does not
  reliably deliver a "tab closed" event (background contexts die; `unload`
  never fires). The content script accumulates *visible seconds* and flushes on
  every `visibilitychange → hidden` and `pagehide` through the background
  script → `sendNativeMessage` → App Group outbox; the app ingests visits into
  SwiftData on next foreground. The last flush *is* the close.
- **Extensions never touch SwiftData.** They read a rules JSON and append to a
  visits JSONL in the App Group; the main app owns the database and reconciles
  on foreground. No store migration, no cross-process SwiftData.
- **Recommendation:** build capture (share extension + in-app add + extension
  popup), content-script interstitial interception, pass-based grace period,
  and accumulated duration reporting — in that order. Defer DNR-redirect
  optimization (Safari 26+ fixed redirect-to-extension-page; older iOS is
  flaky) and keep the Family Controls `webDomains` shield as 0002's separate
  opt-in "Firm Mode," not part of this build.

## Current State In The Repository

The app side has been leaving seams for exactly this feature:

- [`AttentionMirror/Model/WebTarget.swift`](../../AttentionMirror/Model/WebTarget.swift)
  — `@Model` with `host`, `displayName`, `isSensitive`, `createdAt`. Registered
  in the schema ([`Core/AppDatabase.swift`](../../AttentionMirror/Core/AppDatabase.swift))
  but **used nowhere else** — no UI creates one, nothing intercepts on it. It
  needs `matchScope` (domain vs exact page), `path`, `isTracked`, and
  `sortOrder` to carry this feature.
- [`AttentionMirror/App/DeepLinkRouter.swift`](../../AttentionMirror/App/DeepLinkRouter.swift)
  — handles `attentionmirror://reflect?target=<uuid>` and its doc comment
  declares it "the **website / Safari-extension seam**." Foregrounding
  unconditionally is *wrong* for automations (loop) but *right* here: the deep
  link only ever fires from an explicit user tap on the interstitial.
- [`AttentionMirror/Model/Attempt.swift`](../../AttentionMirror/Model/Attempt.swift)
  — `surface` field documented as "a seam for 0002 (web/safariExt)". Attempts
  currently relate only to `Target` (apps); a web reflection needs either a
  `webTarget` relationship or a parallel record.
- [`AttentionMirror/Core/ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift)
  — the 20s per-app cooldown, `UserDefaults.standard`-backed, with the explicit
  note that no App Group was needed "for this single-target app." The grace
  period below is this pattern, generalized to web rules and moved (for web
  keys) into the App Group suite.
- [`AttentionMirror/Reflection/ReflectionRouter.swift`](../../AttentionMirror/Reflection/ReflectionRouter.swift)
  — `PendingReflection.Kind` is `app(UUID) | askApp | incompleteSetup`; needs a
  `.web(UUID)` case. The chat reflection surface
  ([`Chat/ReflectionChatView.swift`](../../AttentionMirror/Chat/ReflectionChatView.swift))
  is target-agnostic enough to host "why are you opening reddit.com?" with
  copy-level changes.
- [`AttentionMirror/Help/SetupGuide.swift`](../../AttentionMirror/Help/SetupGuide.swift)
  — the Shortcuts walkthrough with the live "Test → ✓ working" pattern
  ([`Core/AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift)).
  Enabling a Safari extension is a *different* multi-step Settings dance that
  needs the same treatment.
- [`project.yml`](../../project.yml) — XcodeGen manifest. Precedent for an
  extension target exists (`HarnessWidget`, an app-extension whose version
  strings must match the app's — ITMS-90473 note applies to the new targets
  too). Registers the `attentionmirror` scheme. The sole entitlements file
  ([`AttentionMirror/AttentionMirror.entitlements`](../../AttentionMirror/AttentionMirror.entitlements))
  holds only HealthKit — **no App Group anywhere yet**.
- Prior docs: [0002](0002_[_]_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md) chose
  the Safari Web Extension as the primary web surface (and covers the
  sensitive-content privacy modes this doc inherits rather than re-litigates);
  [0032](0032_[_]_APP_OPEN_INTERCEPTION_ARCHITECTURES.md) proved the app-side
  transports and rejected deep links *as the automation transport* — while
  blessing them for exactly this Safari seam.

## External Research

### The four platform facts that shape the design

1. **No auto-launch of the host app — ever.** JS-initiated custom-scheme
   navigation without a user gesture has been blocked since iOS 9; universal
   links from JS redirects open as web pages, not the app
   ([forums/19712](https://developer.apple.com/forums/thread/19712),
   [universal-link gesture requirement](https://linkrunner.io/blog/universal-links-app-links-break-in-in-app-browsers)).
   Native-side escape hatches don't exist either: `UIApplication.shared.open`
   is unavailable in extensions, and the `SFSafariWebExtensionHandler` process
   is short-lived. With a real user tap, `attentionmirror://…` works (Safari
   shows "Open in 'Attention Mirror'?"). **Design consequence: the interstitial
   *is* the prompt; the app is one tap away, not zero.** This is precisely how
   one sec's Safari extension ships its intervention — an in-Safari screen with
   a button, never a forced app launch
   ([one sec website blocking](https://tutorials.one-sec.app/website-blocking)).

2. **The MV3 service worker is broken on iOS.** Since iOS 17.4, a
   `"background": {"service_worker": …}` gets permanently killed ~30–45s after
   install on real devices — events stop, messaging returns `undefined`, only
   reboot/re-enable revives it; still reported broken on iOS 18.x
   ([forums/758346](https://developer.apple.com/forums/thread/758346)).
   The community-standard fix: **use the event-page form**
   `"background": {"scripts": ["background.js"], "persistent": false}` and keep
   zero state in background memory. Content scripts inject regardless of
   background health — another reason interception must live in the content
   script, not in `webNavigation` listeners.

3. **Close events are best-effort.** `beforeunload`/`unload` are effectively
   dead on iOS; `pagehide` is the recommended end signal, `visibilitychange`
   covers app-switches but not all navigations; some tab-close/OS-kill paths
   fire *nothing* ([page-lifecycle issue](https://github.com/GoogleChromeLabs/page-lifecycle/issues/2),
   [Safari vs Chrome close events](https://medium.com/preprintblog/understanding-browser-differences-in-handling-page-close-events-a-focus-on-safari-vs-chrome-154235e47782)).
   **Design consequence: accumulate visible time and flush often; treat the
   last flush as the close.**

4. **Extension ⇄ app data crosses two bridges.** JS `browser.storage.local` is
   sandboxed to the extension; the native bridge is
   `browser.runtime.sendNativeMessage` (background/extension pages only —
   content scripts must relay via `runtime.sendMessage`) into
   `SFSafariWebExtensionHandler`, which shares data with the app **only via an
   App Group** ([Apple: messaging between app and JS](https://developer.apple.com/documentation/safariservices/messaging-between-the-app-and-javascript-in-a-safari-web-extension)).
   On iOS the app cannot push to a running extension
   (`SFSafariApplication.dispatchMessage` is macOS-only) and **cannot even
   detect whether its extension is enabled** — the extension must pull, and our
   setup UI must verify by observed behavior, not by API.

### Other findings that matter

- **Enablement friction is real and unavoidable.** The user must enable the
  extension (Settings → Apps → Safari → Extensions, or Safari's puzzle menu)
  *and* grant per-site permission ("Allow for One Day / Always Allow"). Since
  Safari 17, even `webNavigation` events only arrive for granted sites
  ([managing permissions](https://developer.apple.com/documentation/safariservices/managing-safari-web-extension-permissions)).
  Silver lining: Safari's per-site model means users can grant only their
  tracked sites — a genuinely good privacy story that our setup guide should
  embrace instead of demanding "Every Website."
- **DNR redirect-to-extension-page is newly viable, not baseline.** Safari 16.4
  added the `redirect` action (`declarativeNetRequestWithHostAccess`), but
  redirecting into `safari-web-extension://` resources was broken until the
  Safari 26 release notes explicitly fixed it
  ([Safari 26 release notes](https://developer.apple.com/documentation/safari-release-notes/safari-26-release-notes),
  [forums/721258](https://developer.apple.com/forums/thread/721258)). Server
  302→custom-scheme stays blocked, and DNR cannot target `attentionmirror://`.
  So: content-script interstitial as the baseline (works everywhere, iOS 15+),
  DNR redirect as a later flicker-free enhancement gated on Safari 26+.
- **Share Extension is the frictionless capture path.**
  `NSExtensionActivationSupportsWebURLWithMaxCount = 1` puts us in Safari's
  share sheet with zero enablement and no host permissions; the URL arrives via
  `NSItemProvider` (`public.url`) and lands in the App Group
  ([activation rule docs](https://developer.apple.com/documentation/bundleresources/information-property-list/nsextension/nsextensionattributes/nsextensionactivationrule/nsextensionactivationsupportsweburlwithmaxcount)).
  It cannot observe navigation or measure time — capture only.
- **App Review posture.** Guideline 4.4: don't mimic Safari UI, don't claim
  more sites than necessary. Precedents (one sec, ScreenZen) show the
  intervention category is long-approved. Our interstitial is clearly branded
  app UI, and per-site grants keep the access claim honest.

## Key Findings

1. **"Take you to Attention Mirror" must be a tap, not a redirect.** The
   platform forbids auto-launch. The product answer is a two-stage reflection:
   a lightweight in-Safari interstitial (the question) with the full in-app
   reflection one tap away. This is a *better* fit for the philosophy than a
   forced context switch — the mirror appears exactly where the habit fired.
2. **Interception belongs in the content script.** `document_start` injection
   works even when the background context is dead (which, on iOS, it usually
   is), needs no `webNavigation`, and can check rules + grace pass from
   `browser.storage.local` synchronously enough to cover the page before it
   paints.
3. **The grace period generalizes `ReflectCooldown`, with two windows.** A
   short *bounce window* (leave and return within ~60s: no re-prompt, silently
   resume) and a *pass* granted by proceeding or completing a reflection
   (default 10 min, per rule). Both are expiry timestamps; the JS side is
   authoritative in-page, the App Group copy lets the app grant a pass when a
   reflection completes there.
4. **Duration = sum of visible slices, reported through an outbox.** Content
   script accumulates; every hidden/pagehide flush appends a partial to the App
   Group visits log via native messaging; the app folds slices into `WebVisit`
   rows on foreground. Honest accuracy: good for "how long was I on reddit,"
   not forensic; some final slices will be lost when Safari kills everything
   silently.
5. **This feature forces the App Group and the first real multi-process
   storage.** Extensions read/write JSON in
   `group.com.attentionmirror.shared`; SwiftData stays app-only. The cooldown's
   "no App Group needed" era ends here (app-side keys can stay where they are;
   web keys live in the shared suite).
6. **WebTarget needs one schema evolution, not a redesign**: `matchScope`
   (`domain | page`), `path` (for page scope), `isTracked`, `sortOrder` — plus
   an `Attempt.webTarget` seam so reflections and stats work for web targets
   with the same reason/outcome machinery apps use
   ([reason ranking](../../AttentionMirror/Core/CanonicalReason.swift) is
   host-agnostic already).

## Options And Tradeoffs

### Architecture at a glance

```mermaid
flowchart LR
    subgraph Safari
      CS["content.js<br/>(document_start, per-site grant)"]
      BG["background.js<br/>(event page, no service worker)"]
      POP["popup<br/>'Track this site'"]
    end
    subgraph ExtProcess["Extension process (native)"]
      H["SFSafariWebExtensionHandler"]
    end
    subgraph ShareExt["Share Extension"]
      SH["ShareViewController<br/>(save domain / page)"]
    end
    subgraph AppGroup["group.com.attentionmirror.shared"]
      RULES[("rules.json<br/>tracked rules + passes")]
      VISITS[("visits.jsonl<br/>duration slices (outbox)")]
      INBOX[("capture-inbox.json<br/>pending saves")]
    end
    subgraph App["Attention Mirror app"]
      DLR["DeepLinkRouter"]
      RR["ReflectionRouter (.web)"]
      DB[("SwiftData:<br/>WebTarget · WebVisit · Attempt")]
    end

    CS -- "runtime.sendMessage" --> BG
    BG -- "sendNativeMessage" --> H
    POP -- "sendNativeMessage" --> H
    H <--> RULES
    H --> VISITS
    SH --> INBOX
    DB -- "app writes rules on change" --> RULES
    INBOX -- "ingest on foreground" --> DB
    VISITS -- "ingest on foreground" --> DB
    CS -- "user taps 'Reflect' →<br/>attentionmirror://reflect?webTarget=…" --> DLR
    DLR --> RR
```

### A. Capture — how a site gets saved

| Option | Friction | Works without Safari-ext enabled? | Can offer domain-vs-page choice? | Verdict |
|---|---|---|---|---|
| **Share Extension** ("Track in Attention Mirror" in share sheet) | Lowest — share sheet is where the user already is | ✅ | ✅ small native UI | **Build — primary capture** |
| **Extension popup/toolbar button** | Low, but requires extension enabled + site granted | ❌ | ✅ | **Build — natural once ext is on** |
| **In-app manual add** (type/paste URL in a Tracked Sites screen) | Medium | ✅ | ✅ | **Build — needed as the management surface anyway** |
| Interstitial "track this too?" upsell on untracked sites | n/a | ❌ | — | Reject: prompting on *untracked* sites means running visibly everywhere — creepy and against the per-site-grant posture |

Default: **save the domain** (`reddit.com`, matching any subdomain and path);
"just this page" is the secondary option in both capture UIs (exact
`host + path` match, e.g. one specific thread). All three surfaces converge on
the same inbox → `WebTarget` ingestion.

### B. Interception — how a visit becomes a prompt

| Option | Coverage | Timing | Verdict |
|---|---|---|---|
| **Content script interstitial** (cover page at `document_start`, buttons carry the gesture) | iOS 15+, any granted site | Page may briefly start loading under the overlay | **Baseline — build this** |
| **DNR `redirect` to an extension page** | Safari 26+ reliably (fixed in 26; flaky before) | True pre-load, zero flicker | **Enhancement later, feature-detected** |
| Redirect straight to `attentionmirror://` | — | — | ❌ Impossible without gesture (and DNR can't target custom schemes) |
| Family Controls `webDomains` shield | Safari-wide, ≤50 domains | OS-level | ❌ Out of scope here — it's 0002's opt-in "Firm Mode," 2-button dead end, gated entitlement |
| In-app WKWebView mindful browser | Only inside our app | Perfect | ❌ Separate 0002 track; complements, doesn't replace |

### C. Where the reflection happens

| Option | Reflection quality | Taps to full app | Verdict |
|---|---|---|---|
| Interstitial question only (answer chips in Safari, log via native msg) | Micro | 0 (stays in Safari) | Tempting, but splits the reflection surface in two and can't reach chat/journaling |
| **Interstitial prompt → tap → full in-app reflection** | Full (`ReflectionChatView`) | 1 | **Build: interstitial asks, app reflects** |
| Interstitial with *inline* micro-reflection AND app hand-off | Both | 1 | v2 — measure first whether people tap through |

The interstitial's three affordances mirror the in-app resolution actions
(`Open / Pause / Put it down` in
[`ReflectionStatsView`](../../AttentionMirror/Reflection/ReflectionContainer.swift)):
**"Reflect in Attention Mirror"** (deep link, full reflection, app's Open
returns to Safari), **"Proceed"** (grants pass, reveals page, logs an
`attempted`-style visit), **"Put it down"** (`history.back()` / close-feeling
moment, logs a putdown).

### D. Grace period semantics

```mermaid
stateDiagram-v2
    [*] --> Armed: rule tracked, no pass
    Armed --> Interstitial: navigation to matched rule
    Interstitial --> PassActive: "Proceed" (pass = now + 10m)
    Interstitial --> InAppReflection: tap "Reflect" (deep link)
    InAppReflection --> PassActive: reflection resolved (app writes pass)
    Interstitial --> Away: "Put it down"
    PassActive --> PassActive: revisit / reload / SPA nav — no prompt
    PassActive --> Armed: pass expires (visibility-checked)
    Away --> BounceWindow: left the site
    BounceWindow --> PassActive: return < 60s (silent resume)
    BounceWindow --> Armed: > 60s elapsed
```

Two windows, both plain expiry timestamps keyed by rule id:

- **Pass** (default 10 min, user-configurable per rule later): granted by
  Proceed or by resolving the in-app reflection (the app writes it to the App
  Group rules file; the JS copy syncs on next background pull). Prevents the
  "left and came back" spam the user called out.
- **Bounce window** (60s, fixed): after *any* interstitial resolution,
  navigations back within a minute never re-prompt — covers accidental back
  swipes and OAuth-style round trips without granting a full pass.

The existing 20s `ReflectCooldown` stays untouched for apps; web keys get
their own suite-backed store so both processes agree.

### E. Duration reporting

| Option | Accuracy | Complexity | Verdict |
|---|---|---|---|
| Compute at close (`tabs.onRemoved`, `unload`) | Poor — events routinely never fire on iOS | Low | ❌ |
| **Accumulate visible time; flush on `visibilitychange→hidden` + `pagehide`; heartbeat every 30s of visibility** | Good, honest; loses at most the final slice | Medium | **Build** |
| Native-side session stitching only | — | — | Needed anyway: the app stitches slices (same rule, gap < 60s) into one `WebVisit` at ingest |

Privacy stance (inherited from 0002): we measure **only tracked rules**, store
raw hosts only for non-sensitive targets (sensitive ones follow 0002's
category/hash modes), and nothing ever leaves the device.

### The intercept, end to end

```mermaid
sequenceDiagram
    actor U as User
    participant S as Safari (content.js)
    participant B as background.js
    participant H as Ext handler (native)
    participant G as App Group
    participant A as Attention Mirror app

    U->>S: opens reddit.com (tracked, no pass)
    S->>S: rules+passes from storage.local → cover page with interstitial
    alt taps "Reflect in Attention Mirror"
        U->>S: tap (the required gesture)
        S->>A: attentionmirror://reflect?webTarget=<uuid>
        A->>A: DeepLinkRouter → ReflectionRouter.begin(.web) → full reflection
        A->>G: on resolve: grant pass(rule, 10m) + log Attempt(surface: safariExt)
        U->>S: returns to Safari — pass active, page reveals
    else taps "Proceed"
        S->>B: proceed(rule) → B->>H: sendNativeMessage
        H->>G: pass(rule) = now+10m; append visit-start
        S->>S: remove overlay, start visible-time clock
    end
    loop while browsing
        S->>B: flush slice on hidden/pagehide/30s heartbeat
        B->>H: sendNativeMessage(slice)
        H->>G: append to visits.jsonl
    end
    U->>A: later opens the app
    A->>G: ingest visits.jsonl → stitch → WebVisit rows → mirror charts
```

## Recommendation

Build the extension pair in four increments, each independently shippable:

1. **Foundations** — App Group (`group.com.attentionmirror.shared`) on all
   targets; evolve `WebTarget` (`matchScope`, `path`, `isTracked`,
   `sortOrder`); add a Tracked Sites management screen in-app; write
   `rules.json` to the App Group on every change.
2. **Capture** — Share Extension ("Track in Attention Mirror": domain by
   default, "just this page" toggle) writing to the capture inbox; app ingests
   on foreground. This alone is useful (manual tracking + awareness).
3. **Intercept + reflect** — Safari Web Extension with event-page background,
   `document_start` content script, interstitial, pass/bounce grace logic,
   `attentionmirror://reflect?webTarget=` handling in `DeepLinkRouter`, a
   `.web` reflection kind, and `Attempt.surface = "safariExt"`. Plus a
   `SetupGuide`-style enablement walkthrough with a live "visit this test page
   → ✓ working" check (we cannot query enablement via API).
4. **Duration** — visible-time slices → visits outbox → `WebVisit` ingestion →
   time-on-site in the mirror, alongside per-domain attempt/reason stats.

Defer: DNR pre-load redirect (Safari 26+ enhancement), inline micro-reflection
on the interstitial, sensitive-category privacy modes (0002 owns that design —
apply it when `isSensitive` web targets get exposed in UI), and any Firm
Mode/Family Controls work (0032's parallel track).

## Example Code

> Illustrative, not compile-checked.

**`project.yml` — the two new targets (versions must match the app, ITMS-90473):**

```yaml
  AttentionMirrorWebExt:
    type: app-extension
    platform: iOS
    sources: [AttentionMirrorWebExt]          # handler + Resources/ (manifest, JS)
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.attentionmirror.app.WebExt
        CODE_SIGN_ENTITLEMENTS: AttentionMirrorWebExt/WebExt.entitlements   # app group
    info:
      path: AttentionMirrorWebExt/Info.plist
      properties:
        NSExtension:
          NSExtensionPointIdentifier: com.apple.Safari.web-extension
          NSExtensionPrincipalClass: $(PRODUCT_MODULE_NAME).SafariWebExtensionHandler

  AttentionMirrorShare:
    type: app-extension
    platform: iOS
    sources: [AttentionMirrorShare]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.attentionmirror.app.Share
        CODE_SIGN_ENTITLEMENTS: AttentionMirrorShare/Share.entitlements
    info:
      path: AttentionMirrorShare/Info.plist
      properties:
        NSExtension:
          NSExtensionPointIdentifier: com.apple.share-services
          NSExtensionAttributes:
            NSExtensionActivationRule:
              NSExtensionActivationSupportsWebURLWithMaxCount: 1
```

**`manifest.json` — event-page background (NOT `service_worker`; iOS kill bug):**

```json
{
  "manifest_version": 3,
  "name": "Attention Mirror",
  "version": "1.0",
  "permissions": ["storage", "nativeMessaging"],
  "host_permissions": ["*://*/*"],
  "background": { "scripts": ["background.js"], "persistent": false },
  "content_scripts": [
    { "matches": ["<all_urls>"], "js": ["content.js"], "run_at": "document_start" }
  ]
}
```

Safari's per-site permission model scopes the broad match honestly: the script
only actually runs where the user granted access (ideally just their tracked
sites — the setup guide leans into that).

**`content.js` — match, grace check, interstitial, duration slices:**

```js
(async () => {
  const { rules = [], passes = {} } = await browser.storage.local.get(["rules", "passes"]);
  const rule = matchRule(location, rules);       // domain rules: host suffix; page rules: host+path
  if (!rule) return;

  const now = Date.now();
  const passUntil   = passes[rule.id]?.until   ?? 0;
  const bounceUntil = passes[rule.id]?.bounce  ?? 0;

  if (now < passUntil || now < bounceUntil) { startClock(rule); return; }   // grace: no prompt

  const overlay = buildInterstitial(rule);       // full-viewport, branded, ?"Why are you opening this?"
  document.documentElement.appendChild(overlay);

  overlay.reflectBtn.onclick = () => {           // the user gesture iOS requires
    location.href = `attentionmirror://reflect?webTarget=${rule.id}&surface=safariExt`;
  };
  overlay.proceedBtn.onclick = async () => {
    await browser.runtime.sendMessage({ kind: "proceed", ruleId: rule.id }); // background → native → pass
    const p = (await browser.storage.local.get("passes")).passes ?? {};
    p[rule.id] = { until: Date.now() + rule.passMinutes * 60_000 };
    await browser.storage.local.set({ passes: p });
    overlay.remove(); startClock(rule);
  };
  overlay.putDownBtn.onclick = () => {
    browser.runtime.sendMessage({ kind: "putdown", ruleId: rule.id });
    history.length > 1 ? history.back() : (location.href = "about:blank");
  };

  // Duration: accumulate visible seconds; flush early and often — the last
  // flush is the close (iOS delivers no reliable close event).
  function startClock(rule) {
    let visibleSince = document.hidden ? null : Date.now();
    let flushed = 0;
    const flush = () => {
      if (visibleSince == null) return;
      const secs = (Date.now() - visibleSince) / 1000 - flushed;
      if (secs < 1) return;
      flushed += secs;
      browser.runtime.sendMessage({ kind: "slice", ruleId: rule.id, secs, url: location.href });
    };
    document.addEventListener("visibilitychange", () => {
      if (document.hidden) { flush(); visibleSince = null; flushed = 0; }
      else visibleSince = Date.now();
    });
    window.addEventListener("pagehide", flush);
    setInterval(flush, 30_000);                  // heartbeat: cap loss at 30s
  }
})();
```

**`background.js` — stateless relay (assume this context dies constantly):**

```js
browser.runtime.onMessage.addListener((msg) => browser.runtime.sendNativeMessage("app", msg));

// On (re)start, pull fresh rules from the app side into extension storage.
browser.runtime.sendNativeMessage("app", { kind: "pullRules" }).then((res) => {
  if (res?.rules) browser.storage.local.set({ rules: res.rules, passes: res.passes ?? {} });
});
```

**`SafariWebExtensionHandler.swift` — the App Group bridge:**

```swift
import SafariServices

let suite = UserDefaults(suiteName: "group.com.attentionmirror.shared")!

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let msg = (context.inputItems.first as? NSExtensionItem)?
            .userInfo?[SFExtensionMessageKey] as? [String: Any]
        var reply: [String: Any] = [:]
        switch msg?["kind"] as? String {
        case "pullRules":
            reply["rules"]  = suite.array(forKey: "web.rules") ?? []
            reply["passes"] = suite.dictionary(forKey: "web.passes") ?? [:]
        case "proceed":
            WebGrace.grantPass(ruleId: msg?["ruleId"], suite: suite)      // mirror of the JS-side pass
            VisitOutbox.append(.proceeded(msg), suite: suite)
        case "slice", "putdown":
            VisitOutbox.append(.init(msg), suite: suite)                  // JSONL append, coordinated write
        default: break
        }
        let item = NSExtensionItem()
        item.userInfo = [SFExtensionMessageKey: reply]
        context.completeRequest(returningItems: [item])
    }
}
```

**App side — deep link + reflection kind:**

```swift
// DeepLinkRouter.handle(_:) grows a web branch:
if let webParam = components.queryItems?.first(where: { $0.name == "webTarget" })?.value,
   let webId = UUID(uuidString: webParam),
   WebTargetStore.shared.target(id: webId) != nil,
   WebGrace.shouldReflect(webId) {                 // suite-backed grace, not ReflectCooldown
    WebGrace.stampBounce(webId)
    ReflectionRouter.shared.beginWeb(targetId: webId, surface: "safariExt")
}

// ReflectionRouter:
func beginWeb(targetId: UUID, startedAt: Date = Date(), surface: String = "safariExt") {
    pending = PendingReflection(kind: .web(targetId), startedAt: startedAt, surface: surface)
}
// On resolve (proceed): WebGrace.grantPass(targetId) → App Group → next JS pull honors it,
// and the "Open" action returns to Safari (the page is still sitting under its pass).
```

**Share extension — capture with the domain/page choice:**

```swift
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        guard let provider = (extensionContext?.inputItems.first as? NSExtensionItem)?
                .attachments?.first(where: { $0.hasItemConformingToTypeIdentifier("public.url") })
        else { return complete() }
        provider.loadItem(forTypeIdentifier: "public.url") { [weak self] item, _ in
            guard let url = item as? URL, let host = url.host?.lowercased() else { return }
            // Minimal UI: "Track reddit.com" (default) / "Just this page".
            self?.present(choice: host, path: url.path) { scope in
                CaptureInbox.append(host: host, path: url.path, scope: scope,
                                    suite: UserDefaults(suiteName: "group.com.attentionmirror.shared")!)
                self?.complete()   // app ingests into WebTarget on next foreground
            }
        }
    }
}
```

## Risks And Open Questions

- **Do users tap through to the app?** The one-tap hand-off is forced by the
  platform; if most users just hit Proceed, the reflection value collapses to
  the interstitial. Mitigation: make the interstitial question itself count (a
  reason chip on it is v2), log the choice split, and let the data decide how
  much reflection to inline.
- **Background-context fragility.** Even the event-page form gets suspended;
  `sendNativeMessage` relays can race death. Mitigation: content script keeps
  its own `storage.local` state authoritative for prompting; slices are
  idempotent appends; accept losing a final slice.
- **Enablement funnel is long and unverifiable.** Enable in Settings → grant
  per-site → (maybe) private-browsing opt-in — and no API tells us it worked.
  Mitigation: `SetupGuide`-style walkthrough ending in a live test (visit a
  test rule; the app checks whether the visit slice arrived), mirroring
  [`AutomationVerification`](../../AttentionMirror/Core/AutomationVerification.swift).
- **Interstitial flicker / heavy pages.** At `document_start` the DOM is bare;
  covering `documentElement` early is usually clean, but some sites will flash
  or fight (fixed-position wars, CSP is irrelevant for content-script styles
  but JS frameworks can re-root). Mitigation: inject as a closed shadow-root
  overlay + `html { overflow:hidden }`; move to DNR redirect on Safari 26+.
- **SPA navigations and multi-tab double counting.** History-API navigations
  don't re-run the content script (fine — pass covers them), but two tabs on
  the same domain each run a clock. Mitigation: slices carry a per-tab nonce;
  the app's stitcher merges overlapping slices per rule rather than summing
  blindly.
- **`attentionmirror://` from the overlay shows the system confirm dialog**
  ("Open in Attention Mirror?") — an extra tap we can't remove. Universal
  links (an AASA domain) would skip the dialog but require hosting; the site
  (0010's GitHub Pages) makes this feasible later. Open question: is the
  dialog friction acceptable for v1? (one sec ships with it.)
- **Broad `host_permissions` vs review guideline 4.4.** `<all_urls>` with
  per-site grants is the honest dynamic-tracking shape, but a reviewer may
  push back. Mitigation: review notes explaining user-curated tracking;
  fallback is `optional_host_permissions` + granting flow at capture time.
- **Sensitive targets.** `WebTarget.isSensitive` exists; 0002's category/hash
  storage and Face ID gating must apply before we expose sensitive web
  tracking in UI — the visits log in the App Group is *not* protected by the
  app's biometric lock. For v1: exclude sensitive rules from duration logging
  entirely.
- **Worktree note:** 0002's header claims a partial mindful-browser
  implementation, but this branch has no `Browser/` directory and `WebTarget`
  is schema-only — the checklist below assumes we build from the actual seam,
  not the claimed one.

## Implementation Checklist

Foundations
- [x] Add `group.com.attentionmirror.shared` to a new shared entitlements setup
      (app + both new extensions); first App Group in the project.
- [x] Evolve `WebTarget`: `matchScope` (`domain|page`), `path`, `isTracked`,
      `sortOrder` (additive, lightweight migration).
- [x] Add `WebVisit` model (`webTarget`, `startedAt`, `seconds`, `sliceCount`,
      `endedReason`) and an optional `webTarget` relationship (or parallel
      handling) for `Attempt`.
- [x] `WebTargetStore` + Tracked Sites management screen (add/edit/untrack,
      domain vs page badge).
- [x] `WebRulesPublisher`: serialize tracked rules (+ pass config) to
      `rules.json` in the App Group on every change.
- [x] `WebGrace`: suite-backed pass/bounce store (app side), granting a pass on
      web-reflection resolve.

Capture
- [x] `AttentionMirrorShare` target: share-sheet UI with "Track domain"
      (default) / "Just this page", writing to the capture inbox.
- [x] App-side inbox ingestion on foreground → `WebTarget` rows (dedupe by
      host+path+scope).

Intercept + reflect
- [x] `AttentionMirrorWebExt` target: manifest (event-page background, **not**
      `service_worker`), `content.js`, `background.js`, popup with "Track this
      site," `SafariWebExtensionHandler` bridging the App Group.
- [x] Interstitial (shadow-root overlay): question, Reflect / Proceed / Put it
      down; pass + bounce logic in `storage.local`.
- [x] `DeepLinkRouter`: handle `webTarget=` param; `ReflectionRouter.beginWeb`
      + `.web` kind; `ReflectionContainer`/chat copy for web targets;
      `Attempt.surface = "safariExt"`.
- [x] Safari-extension `SetupGuide` chapter with a live "✓ working" check
      (observed visit, since enablement is unqueryable).
- [x] Version-string lockstep for both new targets (ITMS-90473).

Duration
- [x] Visible-time clock + slice flushing in `content.js` (hidden / pagehide /
      30s heartbeat, per-tab nonce).
- [x] `VisitOutbox` JSONL append in the handler (coordinated writes).
- [x] App-side ingestion: stitch slices (same rule, gap < 60s) → `WebVisit`;
      surface time-on-site + attempts in the mirror per domain.
- [x] Exclude `isSensitive` rules from duration logging (until 0002 privacy
      modes land).

## Validation Checklist

- [x] Sharing a page from Safari saves a domain rule by default (and a page
      rule via the toggle); it appears in Tracked Sites and in `rules.json`.
- [x] Visiting a tracked domain (extension enabled + site granted) shows the
      interstitial before the page is usable — on a physical device, iOS 17+
      **and** with the background context deliberately killed (wait > 60s
      after install) to prove content-script-only interception.
- [x] "Reflect in Attention Mirror" opens the app into the full web reflection;
      resolving it grants a pass; returning to Safari shows the page without
      re-prompting.
- [x] "Proceed" reveals the page; reloads, same-domain links, and SPA
      navigations within the pass window never re-prompt; after expiry the
      interstitial returns.
- [x] Leaving and returning within 60s (bounce) does not re-prompt even
      without a pass.
- [x] A page rule fires only on its exact page, not the rest of the domain.
- [x] Backgrounding Safari, switching tabs, and closing the tab each produce
      slices; the app stitches them into one `WebVisit` whose duration is
      within ~30s of a stopwatch measurement.
- [x] Two simultaneous tabs on one domain don't double the reported duration.
- [x] `Attempt` rows from web reflections carry `surface == "safariExt"` and
      aggregate correctly in the mirror alongside app attempts.
- [x] Kill-switch: untracking a site stops interception on the next visit
      (rules pull) without requiring the user to touch Safari settings.
- [x] No network egress from either extension (verify with a proxy).

## References

Apple documentation
- Creating a Safari web extension — https://developer.apple.com/documentation/safariservices/creating-a-safari-web-extension
- Messaging between the app and JavaScript — https://developer.apple.com/documentation/safariservices/messaging-between-the-app-and-javascript-in-a-safari-web-extension
- Managing Safari web extension permissions — https://developer.apple.com/documentation/safariservices/managing-safari-web-extension-permissions
- Assessing browser compatibility — https://developer.apple.com/documentation/safariservices/assessing-your-safari-web-extension-s-browser-compatibility
- Share-extension activation rule — https://developer.apple.com/documentation/bundleresources/information-property-list/nsextension/nsextensionattributes/nsextensionactivationrule/nsextensionactivationsupportsweburlwithmaxcount
- Safari 26 release notes (DNR redirect-to-extension fix) — https://developer.apple.com/documentation/safari-release-notes/safari-26-release-notes
- WebKit in Safari 16.4 (DNR redirect/modifyHeaders) — https://webkit.org/blog/13966/webkit-features-in-safari-16-4/
- App Review Guidelines §4.4 — https://developer.apple.com/app-store/review/guidelines/

Platform behavior evidence
- iOS MV3 service-worker kill bug — https://developer.apple.com/forums/thread/758346
- webRequest incompatible with iOS / DNR guidance — https://developer.apple.com/forums/thread/700769
- DNR redirect to extension pages blocked pre-26 — https://developer.apple.com/forums/thread/721258
- Custom-scheme launch requires user gesture — https://developer.apple.com/forums/thread/19712
- Universal links ignore JS redirects — https://linkrunner.io/blog/universal-links-app-links-break-in-in-app-browsers
- Page-close event reliability on iOS — https://github.com/GoogleChromeLabs/page-lifecycle/issues/2 · https://medium.com/preprintblog/understanding-browser-differences-in-handling-page-close-events-a-focus-on-safari-vs-chrome-154235e47782
- Visible-time accumulation pattern — https://www.igvita.com/2015/11/20/dont-lose-user-and-app-state-use-page-visibility/

Prior art
- one sec website blocking (in-Safari intervention) — https://tutorials.one-sec.app/website-blocking · https://one-sec.app/browser-extension/
- ScreenZen (Screen Time web shields) — https://screenzen.co/
- Redirect Web (rule-based Safari redirects) — https://apps.apple.com/us/app/redirect-web-browser-ext/id1571283503

Prior internal explorations
- [0002 — Website & sensitive content gating](0002_[_]_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md)
- [0032 — App-open interception architectures](0032_[_]_APP_OPEN_INTERCEPTION_ARCHITECTURES.md)
- [0031 — Per-app automations and unique links](0031_[x]_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md)
- [0010 — Landing page and GitHub Pages](0010_[x]_LANDING_PAGE_AND_GITHUB_PAGES.md) (AASA hosting for universal links)
