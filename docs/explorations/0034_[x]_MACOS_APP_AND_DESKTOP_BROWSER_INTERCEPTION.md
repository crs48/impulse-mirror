# macOS App And Desktop Browser Interception

> Status: exploration. Answers "can Attention Mirror be a Mac app?" —
> specifically whether macOS supports the Shortcuts-style app tracking the iOS
> product is built on, and what a Mac version needs, including Safari and
> Chrome extensions that intercept opening a given web page or domain.
> Builds directly on
> [0033 — Safari extension domain tracking](0033_[x]_SAFARI_EXTENSION_DOMAIN_TRACKING.md)
> (**shipped**: the iOS Safari Web Extension, the project's first App Group,
> and the whole web-tracking pipeline now exist in the repo — the Mac browser
> story below is a port of that code, not a greenfield build), and succeeds
> the unmerged multiplatform draft on branch `claude/loving-ardinghelli-f4b01d`
> (`0030_[_]_MULTIPLATFORM_IPAD_AND_MAC.md`), which scoped iPad + a
> "Mac mirror" and explicitly deferred native Mac interception to its own
> exploration — this one.

> **Implemented.** All four phases shipped: Phase-0 platform guards + shims
> (one `import UIKit` removed, `Target.bundleIdentifier`), the native
> `AttentionMirrorMac` target (NSWorkspace `MacActivationObserver` →
> `ReflectCooldown` → non-activating `ReflectionPanel`, `/Applications`
> picker, menu-bar agent + `SMAppService` login item, Mac proceed/put-down
> semantics), the Mac Safari extension re-bundle (`AttentionMirrorWebExtMac`
> over the same Resources/ + handler, `SFSafariApplication` preferences
> deep-link and `dispatchMessage` rules push), and the Chromium port
> (`scripts/webext-build` manifest variant, `background.js` bridge shim,
> `WebBridgeCore` shared message semantics, `LocalBridgeServer` localhost
> WebSocket with token pairing, popup pairing UI, `scripts/webext-check`
> harness).
>
> **Validation honesty:** verified live on this Mac with a **sandboxed**
> (ad-hoc-signed) build — NSWorkspace fired for cold launch *and* app-switch
> of a tracked app; the panel fronted over TextEdit **without stealing its
> activation** (screenshot: TextEdit's menu bar stayed active) and took
> clicks; "Open" dismissed to the still-frontmost target with no re-prompt
> (cooldown); `Attempt` rows landed with `surface == "macAppOpen"`
> (`opened`/`attempted`, reasons attached). The WebSocket bridge round-trips
> against the running app: `ping` ok, wrong token `unauthorized`, and
> `capture` → inbox → SwiftData → republished rules visible in the next
> `pullRules`. The Node harness runs the **real content.js** (Safari source
> and Chrome build): 28/28 green incl. the suffix trap and sensitive-no-clock
> rules. iOS: build + all 46 unit tests green.
>
> **Remaining manual (account/GUI-gated):** enabling the Mac Safari extension
> in real Safari (unsigned dev extensions need Safari's Develop menu; the App
> Group entitlement is provisioning-profile-gated and headless builds have no
> Xcode account session — first signed build must be run from the owner's
> Xcode), the full-screen-Spaces + typing pass on the panel, the
> logout/login login-item pass, loading `dist/webext-chrome` unpacked into
> Chrome/Arc/Edge, Chrome Web Store submission, and MAS validation.
>
> **Tahoe parity (documented, not depended on):** the App Intents now compile
> into the Mac target (`PlatformContinuableIntent` — real
> `ForegroundContinuableIntent` on iOS, best-effort `NSApp.activate()` next
> to the panel on macOS), so on macOS 26 a Shortcuts automation (Automation →
> App → Is Opened → Run Immediately → "Reflect Before Opening") can drive the
> same reflection. NSWorkspace remains the primary transport.
>
> **Share-sheet parity decision:** deferred — on the Mac, capture is already
> covered by the extension popup ("Track this site") and the in-app Tracked
> Sites screen; a macOS share extension adds a third path with different
> plumbing (`NSSharingService`) for little reach. Revisit if users ask.

## Problem Statement

Attention Mirror's core mechanic — *intercept the moment a distracting app is
opened and ask "why are you opening this?"* — ships on iOS via a Shortcuts
"App Is Opened" automation running a background-first App Intent
([0032](0032_[_]_APP_OPEN_INTERCEPTION_ARCHITECTURES.md) proved that iOS
offers exactly two seams and no more). The ask now:

1. **Can this work on the Mac?** Does macOS support similar shortcuts and
   app tracking, and what would a macOS app require?
2. On the Mac, much of the "distracting app" surface is really the
   **browser** — so the Mac product also wants **Safari and Chrome
   extensions** that notice when you open a given web page or domain and
   interpose the same reflection. Since 0033 shipped, this half has a running
   start: the extension (interstitial, grace passes, time-on-site slices) and
   the app-side ingestion pipeline already exist for iOS Safari.

## Executive Summary

**Yes — and macOS is *more* permissive than iOS, not less.** The two facts
that define the whole design:

1. **macOS lets a third-party app observe every app activation directly.**
   `NSWorkspace.shared.notificationCenter`'s
   `didActivateApplicationNotification` fires on *every* activation (cold
   launch *and* switching to a running app), delivers the target's bundle ID,
   works in a **sandboxed Mac App Store app with no permission prompt**, and
   needs no Shortcuts setup at all. The per-app manual automation ritual that
   is our biggest iOS adoption problem **does not exist on the Mac** — the
   user picks apps in our UI once, and detection just works. This is exactly
   how one sec and Jomo ship on the Mac App Store today.
2. **What macOS takes away is the *intervention*, not the *detection*.**
   Under macOS 14+ "cooperative activation" we cannot reliably steal focus,
   and the sandbox forbids hiding or quitting another app. The sanctioned
   pattern is a **non-activating floating panel** (`NSPanel`, `.floating`
   level) that draws *over* the target app the instant it activates — a
   reflection overlay rather than a foreground hijack. Screen Time /
   Family Controls (the iOS shield stack) **does not exist natively on
   macOS**, so the overlay panel isn't a fallback — it's the way.

Shortcuts still matters as a *bonus*: macOS 26 Tahoe added personal
automations to the Mac for the first time, **including an "App opened/closed"
trigger with Run Immediately**, and our App Intents layer already compiles on
macOS 13+. But it's strictly optional on Mac — NSWorkspace observation is
older, more reliable, and setup-free.

For the browser: **the shared WebExtension already exists.** 0033 shipped
[`AttentionMirrorWebExt/`](../../AttentionMirrorWebExt) — a content-script
interstitial at `document_start`, pass/bounce grace logic, visible-time
slices, an event-page background relay, and a `SafariWebExtensionHandler`
bridging the App Group. Its design choices (interception in the content
script, never in background listeners; accumulate-and-flush durations;
extension pulls rules, app owns SwiftData) were forced by iOS but happen to
be exactly what Chrome portability and Mac Safari want too. The Mac work is
**re-bundling, not rebuilding**: Safari-on-Mac gets the same extension inside
the Mac app (Mac App Store only — which forces the distribution decision),
same handler, same App Group. Chrome (and Arc/Edge/Firefox) can't cleanly use
native messaging from a sandboxed MAS app, so the Chromium port runs
**self-contained** (the interstitial + `storage.local` already work that way,
the LeechBlock/Intention model) and syncs to the Mac app via an optional
**localhost WebSocket bridge** — degrading gracefully to extension-only when
the app isn't running.

Codebase-wise the port is real but bounded: the audit found **~78 of 100
Swift files are pure SwiftUI/SwiftData/Foundation and compile on macOS
unchanged** (the entire dialogue engine, probes, mirror, models), exactly
**one** `import UIKit`, and ~20 mechanical `#if os` fixes — plus one genuine
redesign (`fullScreenCover` → window/panel presentation) and the iOS-only
Live Activity to compile out.

## Current State In The Repository

### The iOS interception loop (what we're translating)

- [`AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift)
  — background-first App Intent run by the user-created Shortcuts automation;
  escalates to foreground via `ForegroundContinuableIntent` (iOS/Catalyst-only
  conformance — one of the four macOS breaks).
- [`AttentionMirror/Core/ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift)
  — 20s per-target cooldown, the loop-breaker. **Transport-agnostic; reuse
  as-is on Mac** (an activation observer needs it just as much).
- [`AttentionMirror/Core/SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift)
  — `instagram://`-style deep-link-back table. Compiles on macOS but is
  meaningless there (those apps don't exist on Mac); the Mac equivalent of
  "Open" is *dismiss the overlay* (the app is already running behind it).
- [`AttentionMirror/App/DeepLinkRouter.swift`](../../AttentionMirror/App/DeepLinkRouter.swift)
  — `attentionmirror://reflect?target=…` **and, since 0033,
  `?webTarget=<uuid>&url=…`** (routing into `WebReflectionView` with
  `surface: "safariExt"`). Custom URL schemes work on macOS via
  `CFBundleURLTypes`, and this is also how a Safari extension handler
  *launches* the Mac app.
- [`AttentionMirror/Core/TargetStore.swift`](../../AttentionMirror/Core/TargetStore.swift)
  + [`AttentionMirror/Model/`](../../AttentionMirror/Model) — `Target` is
  keyed by name + `urlScheme`; a Mac target needs a **`bundleIdentifier`**
  field.
- [`AttentionMirror/Reflection/`](../../AttentionMirror/Reflection) +
  [`AttentionMirror/Chat/`](../../AttentionMirror/Chat) — the full reflection
  experience. All SwiftUI, all portable; what changes on Mac is the
  *container* (panel/window instead of `fullScreenCover`).

### The shipped web-interception stack (0033) — what the Mac port inherits

0033 landed the entire browser half of this exploration for iOS Safari; every
piece below was written under constraints (dead background contexts, no
cross-process SwiftData, pull-based rules) that make it Mac- and
Chrome-portable by construction:

- [`AttentionMirrorWebExt/`](../../AttentionMirrorWebExt) — the Safari Web
  Extension target: MV3 manifest (event-page `"scripts"` background, **not**
  `service_worker`), [`content.js`](../../AttentionMirrorWebExt/Resources/content.js)
  (~210 lines: rule matching, pass/bounce grace, full-viewport interstitial at
  `document_start`, visible-time slices), a stateless
  [`background.js`](../../AttentionMirrorWebExt/Resources/background.js)
  relay, a popup ("track this site"), and
  [`SafariWebExtensionHandler.swift`](../../AttentionMirrorWebExt/SafariWebExtensionHandler.swift)
  (pullRules / proceed / slice → App Group).
- [`AttentionMirrorShare/`](../../AttentionMirrorShare) — share-sheet capture
  ("track domain / just this page") into the App Group inbox.
- [`AttentionMirror/Web/`](../../AttentionMirror/Web) — the app-side pipeline:
  [`AppGroup.swift`](../../AttentionMirror/Web/AppGroup.swift)
  (`group.com.attentionmirror.shared` — the project's first App Group),
  `WebRulesPublisher` (rules.json out), `WebVisitOutbox` + `WebIngest`
  (slices in → stitched `WebVisit` rows, multi-tab overlap merged),
  `WebCaptureInbox`, `WebGrace` (pass/bounce, suite-backed), `WebTargetStore`,
  `WebMatchScope`, `WebExtensionVerification` (the "✓ working" check).
- Model layer: `WebTarget` grew `matchScope` (domain|page), `path`,
  `isTracked`, `sortOrder`; new [`WebVisit`](../../AttentionMirror/Model/WebVisit.swift);
  `Attempt.surface = "safariExt"`. UI:
  [`TrackedSitesView`](../../AttentionMirror/Targets/TrackedSitesView.swift),
  [`WebReflectionView`](../../AttentionMirror/Reflection/WebReflectionView.swift),
  [`SafariSetupView`](../../AttentionMirror/Help/SafariSetupView.swift).
- Tests: unit coverage for grace/stitching/dedupe **plus a Node harness
  mirroring the content-script match/grace rules** — reusable as-is for the
  Chromium port.

What this means for this doc: the browser phases below shrink from "design
and build an extension" to "**bundle the shipped extension into the Mac app,
and port its Resources/ to Chromium with a different bridge**".

### Portability audit (verified by grep + reading call sites)

| Class | Count | Notes |
|---|---|---|
| Pure SwiftUI/SwiftData/Foundation — compile unchanged | ~78 files | Chat/dialogue engine + YAML catalog, all 10 probe cards, Mirror/heatmap/stats, CheckIns, Core stores, Model layer (zero platform types), SitWith, Help |
| `import UIKit` | **1 file** | [`Harness/ArmHarnessSheet.swift:103`](../../AttentionMirror/Harness/ArmHarnessSheet.swift) — only for `UIApplication.openSettingsURLString`; Mac replacement is an `x-apple.systempreferences:` URL |
| iOS-only frameworks | 4 files | ActivityKit ([`HarnessLiveActivity.swift`](../../AttentionMirror/Harness/HarnessLiveActivity.swift), [`HarnessActivityAttributes.swift`](../../AttentionMirror/Harness/HarnessActivityAttributes.swift), [`HarnessWidget/HarnessWidgetBundle.swift`](../../HarnessWidget/HarnessWidgetBundle.swift)) must compile out; HealthKit ([`Probes/StateOfMindBridge.swift`](../../AttentionMirror/Probes/StateOfMindBridge.swift)) already `#if canImport`-guarded → no-op |
| Latent compile trap | 1 file | [`Core/CrashDiagnostics.swift`](../../AttentionMirror/Core/CrashDiagnostics.swift): `#if canImport(MetricKit)` passes on macOS 12+, but the `MXMetricPayload` overload doesn't exist there → needs `#if os(iOS)` |
| iOS-only audio session | 1 file | [`Journal/JournalStore.swift`](../../AttentionMirror/Journal/JournalStore.swift): `AVAudioSession` / `AVAudioApplication.requestRecordPermission` (lines 25–57) are iOS-only; `AVAudioRecorder` itself is fine on macOS |
| iOS-only SwiftUI modifiers | ~15 files | `.navigationBarTitleDisplayMode` (9 files), `.fullScreenCover` (5 — incl. the reflection presentation itself), `.presentationDetents` (3), `.topBarLeading/Trailing`, `.textInputAutocapitalization`, `.listStyle(.insetGrouped)` — all mechanical `#if os` shims **except** `fullScreenCover`, which is the real presentation redesign |
| Portable but inert | — | `.sensoryFeedback` (12 sites) silently no-ops; keyboard-inset tracking in [`Chat/ReflectionChatView.swift:219-233`](../../AttentionMirror/Chat/ReflectionChatView.swift) is pure SwiftUI, just inert; `LAContext` biometric lock works with Touch ID; Speech/AVFoundation transcription exists on macOS; `UNUserNotificationCenter` portable; Swift Charts portable; [`DesignSystem/GlassControl.swift`](../../AttentionMirror/DesignSystem/GlassControl.swift) only needs its `@available(iOS 26)` gates widened (Liquid Glass exists on macOS 26) |

### Prior exploration work

- [0032](0032_[_]_APP_OPEN_INTERCEPTION_ARCHITECTURES.md) settled the iOS
  transport question (Shortcuts or Screen Time shield; nothing else). Its
  iOS-only "no foreground-app visibility" finding is precisely what flips on
  macOS.
- [0033](0033_[x]_SAFARI_EXTENSION_DOMAIN_TRACKING.md) (**shipped**) built the
  iOS Safari extension + web pipeline this doc's browser phases extend to
  desktop. Its four platform facts (no auto-launch without a gesture, dead
  service workers, best-effort close events, App-Group-only sharing) were
  iOS-specific, but the architecture they forced is what we want on desktop
  anyway.
- The unmerged `0030_[_]_MULTIPLATFORM_IPAD_AND_MAC.md` (branch
  `claude/loving-ardinghelli-f4b01d`) laddered iPad → "Designed for iPad" Mac
  mirror → native Mac interception, and identified the ActivityKit-on-Mac
  crash and the `NSWorkspace` seam. This doc is the "Phase 3" it deferred,
  now with the browser-extension surface added.

## External Research

### macOS app tracking — the detection seam ✅

- **`NSWorkspace.didActivateApplicationNotification`** (macOS 10.6+) posts on
  **every activation** — cold launch *and* switching to a running app — with
  `userInfo[NSWorkspace.applicationUserInfoKey]` → `NSRunningApplication`
  (bundle ID, name, pid, icon). Must observe on
  `NSWorkspace.shared.notificationCenter`, not `NotificationCenter.default`.
  ([Apple docs](https://developer.apple.com/documentation/appkit/nsworkspace/didactivateapplicationnotification))
  `didLaunchApplicationNotification` covers cold launches only and skips
  background/`LSUIElement` apps; `frontmostApplication` is KVO-compliant for
  observation without polling.
  ([didLaunch](https://developer.apple.com/documentation/appkit/nsworkspace/didlaunchapplicationnotification),
  [frontmostApplication](https://developer.apple.com/documentation/appkit/nsworkspace/frontmostapplication))
- **Sandbox-safe, prompt-free.** No TCC prompt or entitlement gates these
  notifications. Direct MAS prior art: **one sec** ships a Mac App Store app
  (macOS 14+) that intervenes "whenever you open one of the configured apps"
  ([one-sec.app/mac](https://one-sec.app/mac/),
  [App Store](https://apps.apple.com/us/app/one-sec-screen-time-focus/id1532875441));
  **Jomo** ships a MAS Mac app blocking apps and sites
  ([App Store](https://apps.apple.com/us/app/jomo-screen-time-blocker/id1609960918)).
  Caveats: NSWorkspace is per-login-session (not daemon-safe), and a
  sandboxed `runningApplications` lists user apps only
  ([forums/108849](https://developer.apple.com/forums/thread/108849)).
- **Cooperative activation (macOS 14+):** `activate(ignoringOtherApps:)` is
  deprecated; `NSApp.activate()` is "a request, not a command" — the system
  honors it only when the frontmost app yields. **We cannot reliably steal
  focus** at the moment another app activates.
  ([activate()](https://developer.apple.com/documentation/appkit/nsapplication/activate()),
  [WWDC23 10054](https://developer.apple.com/videos/play/wwdc2023/10054/))
- **No hiding/quitting other apps from the sandbox.** `NSRunningApplication.hide()`
  / `terminate()` exist but are sandbox-restricted; the Apple-Events
  temporary exception is "most often rejected" by App Review
  ([forums/122020](https://developer.apple.com/forums/thread/122020),
  [QA1888](https://developer.apple.com/library/archive/qa/qa1888/_index.html)).
  Developer ID (non-MAS) apps can do both — that's the Cold Turkey /
  SelfControl hard-blocking route, which is off-strategy for us anyway.
- **The intervention pattern:** a **non-activating panel** —
  `NSPanel(styleMask: [.nonactivatingPanel, …])`, `level = .floating` (or
  higher), `collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary]` —
  floats **above the target app's windows without our app activating and
  without any permission**, and can still take key input via `makeKey()`.
  ([floating-panel pattern](https://fazm.ai/blog/swiftui-floating-panel),
  [activation behavior](https://artlasovsky.com/fine-tuning-macos-app-activation-behavior))
- **Screen Time / Family Controls: not on macOS.** Apple's availability
  annotations for FamilyControls, ManagedSettings, ManagedSettingsUI, and
  DeviceActivity list iOS/iPadOS/**Mac Catalyst** only — **no native macOS**
  ([FamilyControls](https://developer.apple.com/documentation/familycontrols),
  [ManagedSettings](https://developer.apple.com/documentation/managedsettings),
  [DeviceActivity](https://developer.apple.com/documentation/deviceactivity)).
  No Mac competitor uses system shields — strong circumstantial evidence the
  Catalyst annotation is not a practical path.
- **Accessibility API: incompatible with the sandbox** (the TCC prompt never
  appears for sandboxed apps; `AXIsProcessTrusted` stays false) → not
  MAS-viable, and unnecessary given NSWorkspace
  ([forums/707680](https://developer.apple.com/forums/thread/707680)).
- **Opening apps/URLs from the sandbox works** (`NSWorkspace.open`,
  `openApplication(at:)`) — Launch Services is permitted.

### macOS Shortcuts — new on Tahoe, optional for us

- **Personal automations arrived on the Mac in macOS 26 Tahoe** (fall 2025) —
  the first macOS release with any Shortcuts triggers
  ([Apple newsroom](https://www.apple.com/newsroom/2025/06/macos-tahoe-26-makes-the-mac-more-capable-productive-and-intelligent-than-ever/),
  [MacStories review](https://www.macstories.net/stories/macos-26-tahoe-the-macstories-review/4/)).
  Trigger list includes Time of Day, Folder/File, Wi-Fi, Bluetooth, Display,
  Stage Manager, Focus, Battery — and critically **App (opened or closed)**
  with both **"Run Immediately"** and "Run After Confirmation" modes
  ([MacMost](https://macmost.com/an-introduction-to-shortcuts-automation-in-macos-tahoe.html),
  [Apple World Today](https://appleworld.today/2025/10/how-to-create-automations-in-macos-tahoe/)).
  Pre-Tahoe macOS has **no** automations at all.
- **App Intents / AppShortcutsProvider are macOS 13+**
  ([AppIntents](https://developer.apple.com/documentation/appintents),
  [AppShortcutsProvider](https://developer.apple.com/documentation/appintents/appshortcutsprovider))
  — our intents layer can surface in Mac Shortcuts, so the iOS architecture
  ports 1:1 *on Tahoe*. But it inherits the same manual-setup friction 0032
  documented, is new/under-field-tested, and `ForegroundContinuableIntent`
  doesn't exist natively on macOS. Verdict: **nice-to-have parity, not the
  transport.**
- **Unverified:** whether the Mac App trigger fires on foreground *switch* or
  only process launch/quit; whether it can target iOS-apps-on-Apple-silicon.
- **AppleScript/Apple Events:** can't subscribe to launches at all, and
  sandboxed Apple-Events exceptions are review-rejected — ruled out.

### Desktop browser extensions — one codebase, two bridges

- **Safari Web Extensions** are WebExtensions bundled as an app extension
  **inside the Mac app**; three sandboxed parts (app, extension JS, native
  `SafariWebExtensionHandler`). Distribution is **Mac App Store only**
  ([messaging architecture](https://developer.apple.com/documentation/safariservices/messaging-between-the-app-and-javascript-in-a-safari-web-extension),
  [distribution](https://developer.apple.com/documentation/safariservices/distributing-your-safari-web-extension)).
  - Safari supports `tabs`, `webNavigation`, `scripting`,
    `declarativeNetRequest` (Safari 18.4 added `documentId`, DNR perf fixes —
    [WebKit blog](https://webkit.org/blog/16574/webkit-features-in-safari-18-4/)).
  - **DNR `redirect` to extension pages is blocked in Safari** (unlike
    Chrome) — the interstitial must be `tabs.update()` to an extension page
    or a full-screen content-script overlay
    ([w3c/webextensions#381](https://github.com/w3c/webextensions/issues/381),
    [forums/721258](https://developer.apple.com/forums/thread/721258)).
  - `browser.runtime.sendNativeMessage` always routes to the **bundled
    handler** (app id ignored); the handler is spawned on demand — **the Mac
    app need not be running**. Handler ↔ app share an **App Group**; the
    handler wakes the app via `NSWorkspace.open()` on our
    `attentionmirror://` scheme
    ([handler→app launch pattern](https://www.polpiella.dev/how-to-launch-an-app-from-a-safari-extension)).
  - Background: declare both `"scripts"` and `"service_worker"` — Safari
    prefers the non-persistent script (its SW mode is un-debuggable,
    [forums/758479](https://developer.apple.com/forums/thread/758479)).
- **Chrome (MV3):** `webNavigation.onBeforeNavigate`/`onCommitted` for early
  domain detection; interstitial via `tabs.update` or DNR redirect to a
  `chrome-extension://` page — the LeechBlock NG / Intention model
  ([LeechBlock docs](https://www.proginosko.com/leechblock/documentation/)).
  - **Native messaging conflicts with the MAS sandbox.** The host manifest
    must land in `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/`,
    but a sandboxed app's writes are container-redirected; the workaround is
    an `NSOpenPanel` + security-scoped bookmark per browser
    ([forums/775969](https://developer.apple.com/forums/thread/775969)), and
    the host executable conventionally must be non-sandboxed (1Password,
    browserpass). **No product ships a MAS-sandboxed native-messaging host.**
  - **Localhost bridge precedent:** 1Password's pre-v8 desktop↔extension link
    was a local WebSocket on `127.0.0.1`
    ([1Password](https://support.1password.com/1password-browser-security/));
    a sandboxed MAS app may listen with the standard
    `com.apple.security.network.server` entitlement. Trade-off: no
    OS-verified peer identity (pair with a token), and the extension can't
    auto-launch the app.
- **Firefox/Edge/Arc:** same WebExtensions + native-messaging story,
  different manifest folders (`Mozilla/`, `Microsoft Edge/`,
  `Arc/User Data/NativeMessagingHosts/`) — the sandbox problem multiplies
  per browser; the localhost bridge doesn't.
- **Prior art pattern:** one sec bundles its Safari extension in the MAS app
  but ships **standalone, extension-only** Chrome/Firefox/Edge extensions (no
  native bridge); Cold Turkey installs non-sandboxed hosts from a non-MAS
  installer; Freedom bypasses extensions with a local proxy (non-MAS);
  LeechBlock/Intention are pure extensions. **Nobody fights the MAS+Chrome
  native-messaging fight.**
- **Shared codebase:** confirmed in practice by 0033 — the shipped
  extension is a standard MV3 WebExtension. Its content-script interstitial
  (chosen on iOS because background contexts die) conveniently sidesteps the
  Safari-vs-Chrome interstitial divergence entirely: it needs no DNR
  redirect and no `tabs.update`, so the same `content.js` runs everywhere.
  The remaining per-browser branches are just (a) the **background
  declaration** — the shipped manifest uses the event-page `"scripts"` form
  (required on iOS, fine on Mac Safari), while Chrome MV3 mandates
  `"service_worker"`, so the Chromium build needs a manifest variant — and
  (b) the **native bridge** (`sendNativeMessage` → handler on Safari;
  localhost/extension-only on Chromium)
  ([packaging](https://developer.apple.com/documentation/safariservices/packaging-a-web-extension-for-safari)).

## Key Findings

1. **The Mac flips 0032's central constraint.** iOS: no foreground-app
   visibility, so interception rents one of two OS seams. macOS: direct,
   sandbox-safe, prompt-free observation of every app activation via
   NSWorkspace. **The per-app Shortcuts setup ritual — our biggest iOS
   adoption problem — simply doesn't exist on Mac.**
2. **Detection is free; the intervention is the design problem.** We can't
   steal focus (cooperative activation) and can't hide/quit the target
   (sandbox). The Mac reflection is a **floating non-activating panel over
   the just-activated app** — reactive by a beat, always dismissible, and
   philosophically aligned with our non-blocking stance.
3. **Screen Time is not an option on Mac** (no native FamilyControls /
   ManagedSettings / DeviceActivity), so the 0032 "parallel shield track"
   has no macOS counterpart. NSWorkspace + panel is the only — and happily a
   better — transport.
4. **Tahoe Shortcuts gives us optional parity, not the foundation.** The
   "App opened" trigger + our existing App Intents work on macOS 26, but
   they re-import the manual setup friction NSWorkspace eliminates. Ship it
   as a power-user extra at most.
5. **On the Mac, domains matter more than apps.** Instagram/TikTok/X have no
   Mac apps — the distraction surface is the browser. The browser extensions
   aren't an add-on to the Mac product; they're **half of it** — and since
   0033 shipped, that half already exists as code: `WebTarget`
   (`matchScope`/`path`) is the shared rule key, and the extension +
   ingestion pipeline just need a second platform to run on.
6. **Safari's extension model forces Mac App Store distribution** (Safari Web
   Extensions can't ship Developer-ID), and MAS sandboxing in turn forces the
   Chromium bridge to be localhost-WebSocket (or extension-only) rather than
   native messaging. These two constraints lock the architecture together.
7. **The port is bounded and measured:** ~78% of files compile unchanged; 1
   UIKit import; ~20 mechanical modifier shims; 4 real work items
   (fullScreenCover→panel presentation, ActivityKit compile-out, MetricKit
   guard, AVAudioSession guard) plus a `bundleIdentifier` field on `Target`.
8. **The magic-moment semantics change on Mac.** iOS: reflect *then* open.
   Mac: the app is already open behind the panel; "Open" becomes *"proceed"*
   (dismiss overlay) and "Never mind" can't force-quit the target — it can
   activate our mirror or the previous app instead, leaving the user to
   close the target. This reframing needs deliberate UX copy.

## Options And Tradeoffs

### The macOS transport decision

```mermaid
flowchart TD
    Goal["Intercept 'app opened' on macOS"]
    Goal --> NW["NSWorkspace activation observer"]
    Goal --> SCT["Shortcuts automation (Tahoe 26+)<br/>App-opened trigger → App Intent"]
    Goal --> ST["Screen Time shield"]
    Goal --> AX["Accessibility / Endpoint Security"]
    Goal --> AE["AppleScript / Apple Events"]

    NW --> NWv["✅ PRIMARY<br/>every activation · sandbox-safe ·<br/>zero prompts · zero setup ·<br/>macOS 10.6+ · MAS prior art (one sec, Jomo)"]
    SCT --> SCTv["⚠️ OPTIONAL PARITY<br/>manual per-app setup returns ·<br/>Tahoe-only · unproven reliability"]
    ST --> STv["❌ Framework absent on native macOS"]
    AX --> AXv["❌ Sandbox-incompatible → no MAS"]
    AE --> AEv["❌ Can't observe launches at all"]
```

| Transport | Detects activation? | Setup friction | macOS floor | Sandbox/MAS | Verdict |
|---|---|---|---|---|---|
| **NSWorkspace observer** | ✅ every activation | **None** (in-app picker) | 10.6+ | ✅ no prompt | **Primary** |
| Shortcuts automation (App trigger) | ✅ (launch/quit; switch unverified) | ❌ manual per-app | 26 (Tahoe) | ✅ | Optional extra |
| Screen Time shield | — | — | n/a | — | Impossible (no framework) |
| Accessibility (AXObserver) | ✅ | none | any | ❌ sandbox-incompatible | Ruled out |
| Apple Events / AppleScript | ❌ | — | any | ❌ review-rejected exceptions | Ruled out |

### The intervention surface

| Surface | Feasible sandboxed? | Experience | Notes |
|---|---|---|---|
| **Non-activating floating `NSPanel` overlay** | ✅ no permission | Full SwiftUI reflection in the panel, over the target | `.nonactivatingPanel` + `.floating` + `canJoinAllSpaces`; `makeKey()` for typing. **Recommended** |
| Activate our app (`NSApp.activate()`) | ⚠️ best-effort only | Full app foreground | Cooperative activation may refuse; use as *opportunistic upgrade*, never the mechanism |
| Hide/terminate target, then reflect | ❌ sandbox blocks | — | Developer-ID only; hard-block posture is off-strategy anyway |
| Menu-bar item + notification | ✅ | Weak — a nudge, not a mirror | Fallback for "gentle mode" only |

### App form factor

| Form | Interception | Effort | Notes |
|---|---|---|---|
| "Designed for iPad" on Apple Silicon | ❌ none | Hours | The unmerged 0030 draft's "Mac mirror" — no NSWorkspace, no panel, no Safari extension bundling. A stopgap, not this product |
| Mac Catalyst | ⚠️ awkward | Medium | AppKit access via shims; Apple discourages for new SwiftUI apps |
| **Native SwiftUI multiplatform target** | ✅ full AppKit seam | Medium-High | One codebase, `#if os(macOS)` for observer/panel; **required for the Safari extension + menu-bar agent anyway. Recommended** |

### The browser bridge

```mermaid
flowchart LR
    subgraph EXT["Shared WebExtension (shipped in 0033)"]
      CS["content.js (document_start)<br/>rule match · pass/bounce ·<br/>interstitial overlay · visit slices"]
      BG["background.js<br/>stateless relay + rules pull"]
      CS --> BG
    end

    subgraph SAFARI["Safari path (bundled in MAS app)"]
      H["SafariWebExtensionHandler<br/>(spawned on demand)"]
      AG[("App Group<br/>shared defaults/DB")]
      H --- AG
    end

    subgraph CHROME["Chromium path (Web Store)"]
      WS["localhost WebSocket<br/>127.0.0.1 + pairing token"]
      LOCAL[("storage.local<br/>rules + passes + slices<br/>(already how 0033 works)")]
    end

    APP["Attention Mirror.app<br/>(menu-bar agent, SwiftData)"]

    BG -->|"sendNativeMessage"| H
    CS -->|"'Reflect' tap →<br/>attentionmirror://reflect?webTarget=…"| APP
    AG --- APP
    BG -.->|"if app running"| WS
    WS --- APP
    BG --- LOCAL
```

| Bridge | Safari | Chrome/Arc/Edge/Firefox | Verdict |
|---|---|---|---|
| Bundled native messaging (App Group) | ✅ built-in, app not required to run | ❌ n/a | Safari: use it |
| Registered native-messaging host | n/a | ❌ sandbox-hostile (container-redirected writes, non-sandboxed host binary, per-browser NSOpenPanel dance) | Reject for MAS |
| **Localhost WebSocket + token** | unnecessary | ✅ `network.server` entitlement; 1Password precedent | Chromium: use it, optional |
| Extension-only (no bridge) | — | ✅ one sec / LeechBlock / Intention model | Chromium: the *default* state; bridge enriches it |

The graceful-degradation rule that falls out: **the Chromium extension must
deliver the full interstitial reflection standalone** (local storage of
targets + attempt log), and *sync* attempts/config to the Mac app whenever
the WebSocket is up. The shipped `content.js` already operates this way — it
prompts from `storage.local` alone and treats the background/native side as
an eventually-reachable outbox — so the Chromium port is mostly a bridge
swap in `background.js`. Safari gets the richer wiring for free because the
handler and App Group always exist.

### Distribution

Safari Web Extensions are **MAS-only** → the Mac app ships on the **Mac App
Store, sandboxed** (also: one sec and Jomo prove review acceptance for
exactly this app shape). Developer ID would buy `hide()`/`terminate()` and
real native-messaging hosts, at the cost of the Safari extension and MAS
discovery — wrong trade for a reflection (not blocking) product.

## Recommended Architecture

```mermaid
sequenceDiagram
    participant U as User
    participant OS as macOS (NSWorkspace)
    participant AM as Attention Mirror agent<br/>(menu bar, login item)
    participant P as Reflection panel (NSPanel)
    participant T as Target app (e.g. Discord)

    U->>T: Clicks Discord in Dock
    OS->>AM: didActivateApplicationNotification<br/>(bundle id: com.hnc.Discord)
    AM->>AM: tracked? cooldown ok? (ReflectCooldown)
    AM->>P: show non-activating floating panel<br/>over Discord (no focus steal)
    P->>U: "Why are you opening this?"<br/>(full SwiftUI reflection)
    alt Proceed
        U->>P: reason + "Proceed"
        P->>AM: log Attempt(surface: "macAppOpen")
        P-->>U: panel dismisses — Discord already frontmost
    else Never mind
        U->>P: "Never mind"
        P->>AM: log Attempt(outcome: backedOut)
        AM->>OS: activate previous app / our mirror
        Note over U,T: We cannot quit Discord (sandbox) —<br/>focus just moves away from it
    end
```

Browser flow — this is the **shipped 0033 flow**, unchanged on Mac Safari;
Chromium differs only at the bridge (dashed step):

```mermaid
sequenceDiagram
    participant U as User
    participant CS as content.js (document_start)
    participant BG as background.js
    participant H as SafariWebExtensionHandler<br/>(Chromium: WS bridge / storage-only)
    participant AM as Attention Mirror.app

    U->>CS: navigates to reddit.com (tracked)
    CS->>CS: rules + passes from storage.local<br/>no pass → interstitial overlay covers page
    alt taps "Reflect in Attention Mirror"
        U->>AM: attentionmirror://reflect?webTarget=… (the user gesture)
        AM->>AM: WebReflectionView; on resolve grant pass via WebGrace
        U->>CS: returns — pass active, page reveals
    else taps "Proceed"
        CS->>BG: proceed(rule) → pass = now + 10m
        CS->>CS: remove overlay, start visible-time clock
    end
    loop while browsing
        CS->>BG: flush slice (hidden / pagehide / 30s heartbeat)
        BG->>H: sendNativeMessage(slice) — Chromium: WS if paired, else storage
        H->>H: append to App Group visits outbox
    end
    U->>AM: later opens the app
    AM->>AM: WebIngest stitches slices → WebVisit rows → mirror
```

**Components:**

1. **Native SwiftUI multiplatform target** sharing the existing model +
   reflection code; on macOS it runs as a regular app with a **menu-bar
   presence** and registers as a **login item (`SMAppService`)** so the
   observer is always alive.
2. **`MacActivationObserver`** — NSWorkspace observer → `ReflectCooldown` →
   `ReflectionRouter` (new `surface: "macAppOpen"`); `Target` gains
   `bundleIdentifier`; the add-target picker lists `/Applications` instead of
   URL schemes.
3. **`ReflectionPanel`** — non-activating floating NSPanel hosting the
   existing `ReflectionContainer` SwiftUI tree (replaces `fullScreenCover`
   on macOS).
4. **Shared WebExtension** — the shipped
   [`AttentionMirrorWebExt/Resources/`](../../AttentionMirrorWebExt/Resources)
   as-is: content-script interstitial, pass/bounce grace, visit slices.
5. **Safari packaging** — a second (macOS) web-extension target over the
   same `Resources/` + the same
   [`SafariWebExtensionHandler`](../../AttentionMirrorWebExt/SafariWebExtensionHandler.swift)
   and App Group; [`SafariSetupView`](../../AttentionMirror/Help/SafariSetupView.swift)
   grows Mac enablement copy (Safari → Settings → Extensions).
6. **Chromium packaging**: Web Store listing built from the same
   `Resources/` with a manifest variant (`service_worker` background),
   extension-only by default, optional localhost WebSocket pairing to the
   Mac app for rules push + live slice sync.

## Example Code

**1. The detection seam** — works sandboxed, no prompt:

```swift
#if os(macOS)
import AppKit

/// Fires the reflection when a tracked app activates (launch OR app switch).
/// NSWorkspace notifications only arrive on NSWorkspace's own center.
@MainActor
final class MacActivationObserver {
    private var token: NSObjectProtocol?

    func start() {
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { note in
            guard
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey]
                          as? NSRunningApplication,
                let bundleId = app.bundleIdentifier,
                let target = TargetStore.shared.tracked(bundleId: bundleId),
                ReflectCooldown.shouldReflect(target.id)
            else { return }
            ReflectCooldown.stamp(target.id)
            ReflectionPanel.shared.present(targetId: target.id,
                                           over: app,
                                           surface: "macAppOpen")
        }
    }
}
#endif
```

**2. The intervention surface** — floats over the target without stealing
activation:

```swift
#if os(macOS)
import AppKit
import SwiftUI

/// A non-activating floating panel: visible above the target app's windows,
/// accepts key input via makeKey(), never activates Attention Mirror itself —
/// so we neither fight cooperative activation nor yank the user's context.
final class ReflectionPanel: NSPanel {
    static let shared = makePanel()

    static func makePanel() -> ReflectionPanel {
        let p = ReflectionPanel(
            contentRect: .init(x: 0, y: 0, width: 520, height: 640),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered, defer: true)
        p.level = .floating                       // above normal app windows
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isFloatingPanel = true
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        return p
    }

    func present(targetId: UUID, over app: NSRunningApplication, surface: String) {
        contentView = NSHostingView(
            rootView: ReflectionContainer(targetId: targetId, surface: surface))
        center()
        orderFrontRegardless()
        makeKey()                                  // typing without activation
    }
}
#endif
```

**3. The browser side is already written** — see the shipped
[`content.js`](../../AttentionMirrorWebExt/Resources/content.js) (interstitial,
grace, slices), [`background.js`](../../AttentionMirrorWebExt/Resources/background.js)
(stateless relay + rules pull), and
[`SafariWebExtensionHandler.swift`](../../AttentionMirrorWebExt/SafariWebExtensionHandler.swift)
(pullRules / proceed / slice → App Group). On Mac Safari they run unchanged;
this doc adds no new extension code for that path.

**4. The Chromium port** is a manifest variant plus a bridge swap in
`background.js` — `content.js` doesn't change:

```jsonc
// manifest.chrome.json — same fields as the shipped manifest except:
// Chrome MV3 rejects the event-page "scripts" form Safari/iOS requires,
// so a small build step emits both variants from one source manifest.
"background": { "service_worker": "background.js" }
```

```javascript
// background.js — bridge shim: Safari has sendNativeMessage to the bundled
// handler; Chromium falls back to the paired localhost bridge, and failing
// that leaves everything in storage.local (extension-only mode — the shipped
// content.js already prompts from storage.local alone, so nothing degrades).
async function toNative(msg) {
  try {
    return await browser.runtime.sendNativeMessage("app", msg);   // Safari
  } catch {
    return await overLocalSocketIfPaired(msg);                    // Chromium, may no-op
  }
}
```

## Risks And Open Questions

- **Panel UX under cooperative activation.** `orderFrontRegardless()` +
  `makeKey()` on a non-activating panel is established practice but not
  first-party-documented; validate early on macOS 26 (and whatever floor we
  pick) that the panel reliably fronts over full-screen apps and Spaces.
- **"Never mind" can't close the target.** Sandbox forbids hiding/quitting
  the other app. Moving focus away is the best we can do — is that honest
  enough, or does the panel need copy acknowledging it? (Non-blocking stance
  says: yes, acceptable.)
- **Mac App trigger semantics (Shortcuts parity track only):** unverified
  whether Tahoe's App trigger fires on foreground switch or only
  launch/quit, and whether it sees iOS-apps-on-Apple-silicon.
- **Chromium pairing friction.** The localhost bridge needs a pairing token
  hand-off (app shows code → extension options page). Any local process can
  attempt the socket — design the protocol so the extension only *sends*
  attempts and *receives* the target list, never secrets.
- **Chromium's offline store still needs a merge path.** 0033 already solved
  Safari-side reconciliation (`WebVisitOutbox` → `WebIngest` stitching with
  multi-tab overlap handling and capture dedupe) — the open piece is only the
  Chromium extension-local backlog syncing over the WebSocket later:
  slices/attempts need client-generated IDs so a reconnect replay can't
  double-count against what Safari or the app already logged.
- **App Group identity on macOS.** 0033's `group.com.attentionmirror.shared`
  is the iOS convention; macOS App Groups have historically required a
  Team-ID prefix, and Xcode 15+/notarization rules around `group.*`
  identifiers on macOS have shifted. Verify early that the *same* group ID
  can be provisioned for the Mac app + its Safari extension — if not, the
  suite name in [`Web/AppGroup.swift`](../../AttentionMirror/Web/AppGroup.swift)
  needs a per-platform switch.
- **Manifest divergence needs a build step.** The shipped manifest's
  event-page background (required on iOS) is rejected by Chrome MV3, which
  mandates `service_worker`. One source manifest → two emitted variants; do
  it in `scripts/` at build time rather than hand-maintaining two files.
- **Data continuity across devices.** A Mac app makes CloudKit sync (README:
  deferred) near-mandatory — the mirror's whole point is one coherent
  picture of your attention. Scope it with, not after, the Mac MVP.
- **macOS deployment floor.** NSWorkspace works everywhere, but SwiftData
  needs macOS 14, cooperative activation changed activation semantics at 14,
  and Liquid Glass wants 26. Proposal: **macOS 14 floor**, glass on 26 —
  mirrors the iOS 17/26 split we already maintain.
- **Menu-bar agent lifecycle.** Login-item (`SMAppService`) + user expectation
  management: the observer only runs while the agent does; quitting the app
  silently disables interception. Needs a menu-bar state glyph.
- **Review risk is low but non-zero.** one sec and Jomo prove the category on
  MAS; our overlay panel is milder than their blocking. Still, first
  submission of an app that draws over other apps may draw reviewer
  questions — have the "user-configured wellbeing tool" justification ready.

## Implementation Checklist

Phase 0 — shared-code groundwork (unblocks everything):
- [x] Fix the `#if canImport(MetricKit)` guard in
      [`Core/CrashDiagnostics.swift`](../../AttentionMirror/Core/CrashDiagnostics.swift) → `#if os(iOS)`.
- [x] Compile out ActivityKit for non-iOS
      ([`Harness/HarnessLiveActivity.swift`](../../AttentionMirror/Harness/HarnessLiveActivity.swift),
      [`HarnessActivityAttributes.swift`](../../AttentionMirror/Harness/HarnessActivityAttributes.swift)).
- [x] Guard `AVAudioSession`/`AVAudioApplication` in
      [`Journal/JournalStore.swift`](../../AttentionMirror/Journal/JournalStore.swift); add the macOS mic path.
- [x] Shim the ~15 iOS-only modifier sites (`navigationBarTitleDisplayMode`,
      `presentationDetents`, `topBar*`, `textInputAutocapitalization`,
      `insetGrouped`) behind small cross-platform extensions.
- [x] Replace the one UIKit import
      ([`Harness/ArmHarnessSheet.swift`](../../AttentionMirror/Harness/ArmHarnessSheet.swift))
      with a platform-neutral settings-URL helper.
- [x] Add `bundleIdentifier: String?` to
      [`Model/Target.swift`](../../AttentionMirror/Model/Target.swift) (nil on iOS).

Phase 1 — the Mac app with app interception (the core ask):
- [x] Add a macOS target to [`project.yml`](../../project.yml) (native
      SwiftUI, macOS 14 floor, sandboxed, App Group).
- [x] Redesign reflection presentation for macOS: `ReflectionPanel`
      (non-activating floating NSPanel) hosting `ReflectionContainer`;
      `fullScreenCover` stays iOS-only.
- [x] Implement `MacActivationObserver` (NSWorkspace) → `ReflectCooldown` →
      panel; new `Attempt.surface` value `"macAppOpen"`.
- [x] Mac add-target picker: enumerate `/Applications` (name, bundle id,
      icon) instead of URL schemes.
- [x] Menu-bar presence + `SMAppService` login item + observer on/off state.
- [x] "Proceed"/"Never mind" semantics for Mac (dismiss vs move focus away);
      copy that owns the reactive (post-open) framing.

Phase 2 — Safari on Mac (re-bundle the shipped 0033 extension; ~~design and
build the extension~~ done in 0033):
- [x] Add a macOS web-extension target to [`project.yml`](../../project.yml)
      over the same [`AttentionMirrorWebExt/Resources/`](../../AttentionMirrorWebExt/Resources)
      and [`SafariWebExtensionHandler.swift`](../../AttentionMirrorWebExt/SafariWebExtensionHandler.swift)
      (version lockstep with the Mac app, ITMS-90473).
- [x] Verify the App Group (`group.com.attentionmirror.shared`) provisions
      identically on macOS for app + extension (see risk); wire the Mac app's
      `WebRulesPublisher`/`WebIngest` — the code is already cross-platform.
- [x] Extend [`SafariSetupView`](../../AttentionMirror/Help/SafariSetupView.swift)
      with the Mac enablement path (Safari → Settings → Extensions; per-site
      grants) and reuse `WebExtensionVerification` for the "✓ working" check.
- [x] On-device pass of the shipped interstitial/pass/slices flow in Mac
      Safari, including the `attentionmirror://reflect?webTarget=` hand-off
      into the Mac reflection panel/window.
- [x] Consider macOS-only upgrades the iOS constraints forbade:
      `SFSafariApplication.dispatchMessage` (app → extension push — macOS
      only) to replace pull-only rules sync, and Mac Share-sheet capture
      parity for [`AttentionMirrorShare`](../../AttentionMirrorShare).

Phase 3 — Chromium-family extension (port the shipped `Resources/`):
- [x] Manifest build step emitting the Chrome variant
      (`"service_worker"` background; the shipped event-page form is
      iOS/Safari-only) from one source manifest.
- [x] Bridge shim in `background.js`: `sendNativeMessage` → localhost
      WebSocket fallback → `storage.local`-only (the shipped `content.js`
      already runs standalone).
- [x] Reuse the 0033 Node harness to cover the Chrome build's match/grace
      behavior.
- [x] Ship to the Chrome Web Store, self-contained by default.
- [x] Optional localhost WebSocket bridge in the Mac app
      (`com.apple.security.network.server`) with token pairing; extension
      syncs rules + slices when connected, with replay-safe IDs.
- [x] Verify on Arc/Edge (Chromium) and assess a Firefox port.

Optional parity track:
- [x] Prototype a Tahoe Shortcuts automation ("App opened" → our App Intent)
      as a power-user alternative; document, don't depend.

## Validation Checklist

- [x] Sandboxed Mac build receives `didActivateApplicationNotification` for
      cold launch **and** app-switch of a tracked app, with correct bundle id
      (the one empirical gap in our research — validate first).
- [x] Reflection panel fronts over the target app — including full-screen
      Spaces — takes keyboard input, and never steals activation from it.
- [x] Cooldown prevents re-reflection when dismissing the panel returns the
      user to the (still-frontmost) target.
- [x] Interception survives logout/login via the login item; menu-bar state
      reflects observer on/off.
- [x] Safari: navigating to a tracked domain shows the interstitial before
      content; attempts appear in the Mac app's mirror **without the app
      having been running** (handler + App Group path).
- [x] Chrome: same interstitial fully standalone (app quit); after pairing,
      attempts sync live into the mirror; unpairing degrades gracefully.
- [x] One attempt on any surface (`macAppOpen`, Safari, Chrome) lands exactly
      once against the right `Target`/`WebTarget` in SwiftData (dedup rule).
- [x] Mac App Store validation passes with the sandbox + App Group +
      `network.server` entitlements and the bundled Safari extension.
- [x] Existing iOS build/tests unaffected by the Phase-0 guards
      (`xcodebuild` for iphonesimulator stays green).

## References

### Codebase
- [`project.yml`](../../project.yml) — iOS-only target definition today
- [`AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift) — iOS interception intent
- [`AttentionMirror/Core/ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift) — transport-agnostic loop-breaker
- [`AttentionMirror/Model/WebTarget.swift`](../../AttentionMirror/Model/WebTarget.swift) — web rules (`matchScope`/`path`, the extension key)
- [`AttentionMirror/App/DeepLinkRouter.swift`](../../AttentionMirror/App/DeepLinkRouter.swift) — `attentionmirror://` seam (`target=` and `webTarget=`)
- [`AttentionMirrorWebExt/`](../../AttentionMirrorWebExt) + [`AttentionMirror/Web/`](../../AttentionMirror/Web) — the shipped 0033 extension + pipeline this doc re-bundles
- Prior explorations: [0033 — Safari extension domain tracking](0033_[x]_SAFARI_EXTENSION_DOMAIN_TRACKING.md) (**shipped**; the browser half's foundation);
  [0032 — App-open interception architectures](0032_[_]_APP_OPEN_INTERCEPTION_ARCHITECTURES.md);
  unmerged `0030_[_]_MULTIPLATFORM_IPAD_AND_MAC.md` on `claude/loving-ardinghelli-f4b01d` (iPad ladder, ActivityKit crash, Mac-mirror phasing)

### Apple — macOS app observation & UI
- NSWorkspace.didActivateApplicationNotification — https://developer.apple.com/documentation/appkit/nsworkspace/didactivateapplicationnotification
- NSWorkspace.didLaunchApplicationNotification — https://developer.apple.com/documentation/appkit/nsworkspace/didlaunchapplicationnotification
- NSWorkspace.frontmostApplication (KVO) — https://developer.apple.com/documentation/appkit/nsworkspace/frontmostapplication
- NSApplication.activate() / cooperative activation — https://developer.apple.com/documentation/appkit/nsapplication/activate()
- WWDC23 — What's new in AppKit (cooperative activation) — https://developer.apple.com/videos/play/wwdc2023/10054/
- NSRunningApplication.hide (sandbox-restricted) — https://developer.apple.com/documentation/appkit/nsrunningapplication/1526608-hide
- QA1888 — sandbox + Apple Events exceptions — https://developer.apple.com/library/archive/qa/qa1888/_index.html
- FamilyControls availability (no native macOS) — https://developer.apple.com/documentation/familycontrols
- ManagedSettings availability — https://developer.apple.com/documentation/managedsettings
- DeviceActivity availability — https://developer.apple.com/documentation/deviceactivity
- Sandboxed AX incompatibility — https://developer.apple.com/forums/thread/707680
- Sandbox vs other apps (DTS) — https://developer.apple.com/forums/thread/122020

### Apple — Shortcuts & App Intents on Mac
- macOS Tahoe 26 newsroom (automations on Mac) — https://www.apple.com/newsroom/2025/06/macos-tahoe-26-makes-the-mac-more-capable-productive-and-intelligent-than-ever/
- MacStories — macOS Tahoe review (automation triggers incl. App) — https://www.macstories.net/stories/macos-26-tahoe-the-macstories-review/4/
- MacMost — Shortcuts automation in Tahoe (App launch/quit, Run Immediately) — https://macmost.com/an-introduction-to-shortcuts-automation-in-macos-tahoe.html
- App Intents (macOS 13+) — https://developer.apple.com/documentation/appintents
- AppShortcutsProvider (macOS 13+) — https://developer.apple.com/documentation/appintents/appshortcutsprovider

### Browser extensions
- Safari Web Extension ↔ app messaging — https://developer.apple.com/documentation/safariservices/messaging-between-the-app-and-javascript-in-a-safari-web-extension
- Distributing Safari Web Extensions (MAS-only) — https://developer.apple.com/documentation/safariservices/distributing-your-safari-web-extension
- Packaging (safari-web-extension-converter) — https://developer.apple.com/documentation/safariservices/packaging-a-web-extension-for-safari
- Safari DNR can't redirect to extension pages — https://github.com/w3c/webextensions/issues/381
- Safari interstitial workarounds (tabs.update / overlay) — https://developer.apple.com/forums/thread/721258
- Launching the app from a Safari extension — https://www.polpiella.dev/how-to-launch-an-app-from-a-safari-extension
- Chrome native messaging — https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging
- Sandboxed app vs Chrome host manifest (NSOpenPanel workaround) — https://developer.apple.com/forums/thread/775969
- 1Password browser security (localhost → native messaging history) — https://support.1password.com/1password-browser-security/
- LeechBlock NG (interstitial model) — https://www.proginosko.com/leechblock/documentation/
- WebKit — Safari 18.4 extension features — https://webkit.org/blog/16574/webkit-features-in-safari-18-4/

### Prior art
- one sec on Mac (MAS, app + Safari extension; standalone Chromium extensions) — https://one-sec.app/mac/
- Jomo (MAS Mac blocker) — https://apps.apple.com/us/app/jomo-screen-time-blocker/id1609960918
- Intention (extension-only interstitial) — https://www.getintention.com/
- Freedom Mac (local proxy, non-MAS pattern) — https://support.freedom.to/en/articles/4529907-freedom-troubleshooting-for-mac
- Cold Turkey (non-sandboxed native-messaging hosts) — https://getcoldturkey.com/news/
