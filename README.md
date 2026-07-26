# Attention Mirror

> Working title. An iOS app that interposes a moment of reflection between you
> and the apps you open on autopilot — and then mirrors your own attention back
> to you.

## What it is

When you go to open a "target" app (Instagram, X, YouTube, …), Attention Mirror
appears first and asks a short, introspective question:

> **Why are you opening this?** _Bored · Looking something up · Just a habit · …_

Then you either **Open** the app or tap **Never mind** — and Attention Mirror
records that decision.

It is **deliberately non-blocking**: no countdown timers, no lockouts, nothing
that delays you from doing what you want. The only intervention is the question.

The **mirror** reflects your patterns back to you: per-app reason breakdowns and
opened-vs-backed-out counts, so you get honest feedback on your own attention —
_"I usually open Instagram because I'm bored."_

## Status

✅ **Prototype v0 built.** A working SwiftUI + SwiftData iOS app implementing the
core loop end to end: add target apps → reflect before opening → deep-link back →
log every attempt → see your mirror. Built to
**[docs/explorations/0009 — MVP Build Spec](docs/explorations/0009_%5Bx%5D_MVP_BUILD_SPEC.md)**;
compiles clean for the iOS Simulator, and the list / empty-state / reflection
screens are verified.

⏳ **One step needs a physical device.** The full magic-moment loop (a Shortcuts
automation firing when you open Instagram → our App Intent → `openURL` back) can't
run in the Simulator. Install on an iPhone, create the automation via the in-app
**Set up automation** screen, and confirm the loop.

Beyond the core loop, the app now also implements (on-device, no backend):
the **git-open-log heatmap + per-reason sparklines**, **inline custom reasons**
with on-device canonical tagging, **quick-mode multi-app setup** + a cooldown
loop-guard, the **"sit with it"** timer, a **paywall + Pro-lapse** scaffold,
**archetypes + an "Apps in Review" share carousel**, **sensitive apps** (Face ID +
wipe), an **in-app mindful browser** for websites, **mid-session check-ins**,
**audio + text journaling** with on-device transcription, **research consent +
surveys**, and **reason packs** (import/export). See each exploration's
"Implemented" banner for status.

Still **deferred** (need entitlements / backends / a device): Family Controls &
Safari/Network-Extension gating, RevenueCat billing, CloudKit aggregation, the
research blog backend, DeviceActivity usage-thresholds, HealthKit, and video
journaling.

## Build & run

The Xcode project is generated from [`project.yml`](project.yml) with
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (the `.xcodeproj` and generated
`Info.plist` are gitignored):

```sh
brew install xcodegen        # if needed
./scripts/gen.sh             # renders entitlements + writes AttentionMirror.xcodeproj
open AttentionMirror.xcodeproj
```

Use **`scripts/gen.sh`, not bare `xcodegen generate`** — it also renders the
`*.entitlements` (which are gitignored) with your resolved App Group.

### Signing (two developers, no shared team)

Team, bundle-ID prefix, and App Group come from `Signing.xcconfig`. These values
are globally unique per Apple team and **can't be shared** between two individual
Developer accounts, so each developer signs with their own. `scripts/gen.sh`
prints which identity it is about to use, so you always know where you stand.

**Shipping developer (Ananta):** the committed defaults are already yours —
nothing to configure. Just `./scripts/gen.sh`.

**Everyone else — one-time setup:**

```sh
cp Signing.local.xcconfig.example Signing.local.xcconfig   # git-ignored
$EDITOR Signing.local.xcconfig    # set DEVELOPMENT_TEAM / BUNDLE_ID_PREFIX / APP_GROUP_ID
./scripts/gen.sh                  # confirms it now signs as YOUR team
```

- **`DEVELOPMENT_TEAM`** — your 10-char Team ID (Xcode ▸ Settings ▸ Accounts).
- **`BUNDLE_ID_PREFIX`** — your own reverse-domain prefix (e.g.
  `com.you.attentionmirror`); it can't be `com.attentionmirror` (that's Ananta's).
- **`APP_GROUP_ID`** — an App Group under your team. Xcode ▸ target ▸ **Signing &
  Capabilities** with automatic signing usually creates it on **Try Again**; if
  not, register it at developer.apple.com ▸ Identifiers ▸ **App Groups**, then
  regenerate. The three App-Group targets (app, Share, WebExtension) pick it up
  automatically once it exists.

Nothing you build ever reaches git: `Signing.local.xcconfig` and the generated
`*.entitlements` are git-ignored, so you and your collaborator never overwrite
each other. Always regenerate with **`scripts/gen.sh`**, not bare
`xcodegen generate`. Full rationale:
[docs/explorations/0036](docs/explorations/0036_%5B_%5D_PER_DEVELOPER_SIGNING_WITHOUT_A_SHARED_TEAM.md).

**Reset to a clean state** (stale build errors, switching identities):

```sh
# quit Xcode first
rm -rf ~/Library/Developer/Xcode/DerivedData/AttentionMirror-*
./scripts/gen.sh
```

Or build from the CLI:

```sh
xcodebuild -project AttentionMirror.xcodeproj -scheme AttentionMirror \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' build
```

- **iOS 17.0+.** Liquid Glass lights up on iOS 26; older versions fall back to
  system materials.
- **On device:** run on an iPhone, then for each app open the **Set up
  automation** screen and follow the steps (Shortcuts → Automation → _When [app]
  Is Opened_ → add the **Reflect Before Opening** action → set its app → _Ask
  Before Running_ off). The screen flips to "✓ working" once it fires.
- **Debug:** launch with `-previewFirstReflection` to open the reflection screen
  directly in the Simulator (no automation needed).

## What's in v0

| Area | Implemented (on-device) | Deferred (why) |
|---|---|---|
| Interception | Shortcuts + App Intent, quick-mode multi-app + cooldown | Family Controls shield (entitlement) |
| Surfaces | apps + **in-app mindful browser** for sites | Safari/Network-Extension gating (entitlement) |
| Reasons | inline custom reasons, on-device canonical tagging, **reason packs** (import/export) | branching-graph builder, CloudKit gallery |
| Sampling | launch-time + **mid-session check-ins** (notifications, skip, packs) | DeviceActivity thresholds, HealthKit (entitlement/device) |
| Visuals | two-zone, Liquid-Glass-aware controls, **heatmap + sparklines**, **"sit with it" timer** | — |
| Payments | **paywall + Pro gating + Pro-lapse** (local toggle) | RevenueCat billing (account) |
| Sharing | **archetypes + "Apps in Review" carousel** (ImageRenderer) | anonymous aggregation, App Clip (backend) |
| Privacy | **sensitive apps** (Face ID + wipe), local-first, no trackers | — |
| Journaling | **text + audio** with on-device transcription | video, theme extraction |
| Research | opt-in **consent + surveys** (de-identified) | blog/backend, telemetry |

## How it works

iOS doesn't let an app freely "pop up before another app opens," so the
interception uses **Shortcuts automations + App Intents** — the same approach as
[one sec](https://one-sec.app):

1. A per-app Shortcuts automation (_"When Instagram opens"_) runs the
   `ReflectBeforeOpeningIntent` App Intent, which foregrounds Attention Mirror.
2. Attention Mirror shows the two-zone reflection (glanceable trend on top,
   reason buttons + Open/Never-mind in the thumb zone).
3. On **Open**, it deep-links you back to the target app (`instagram://`); on
   **Never mind**, it doesn't. Either way the attempt is logged on-device.

This was chosen over Apple's Screen Time / Family Controls shield because the
shield can only render a title, two buttons, and no charts — it can't host the
reflective experience that _is_ the product. The design is grounded in the
[PNAS study of one sec](https://www.pnas.org/doi/10.1073/pnas.2213114120), which
found ~57% fewer app opens — with the **dismiss option** and **self-monitoring**
doing the heavy lifting.

## Tech stack (v0)

- **SwiftUI** — reflection, targets, mirror, onboarding
- **SwiftData** — on-device, local-first storage (no account, no server)
- **App Intents** — the Shortcuts-driven interception entry point
- **Swift Charts** — the mirror's reason breakdown
- **XcodeGen** — project generated from `project.yml`
- iOS 17.0+ (Liquid Glass on 26 via a material-fallback `GlassControl`)

The data models carry unused seam fields (`isSensitive`, `isPro`,
`Reason.parentReasonId`/`canonicalKey`, `Attempt.surface`) and an
`Entitlements.isPro` stub so the deferred features attach later without rebuilds.

## Privacy

Local-first by design: **what you write stays on your device** — no account, and
your reflections, reasons, and journal entries are never transmitted. Export your
attempts to JSON from the home screen's **Export data** button.

Three things the app *can* send, each with its own switch in **Settings →
Diagnostics & Data** (0052):

| Stream | Default | What it sends |
|---|---|---|
| Crash and error reports | on | What broke and where, plus a fixed list of internal failure codes |
| Anonymous usage counts | on | Counts of fixed event names — never free text |
| Research tally | **off** | One weekly tally: app code + reason code + hour, with **no identifier at all** |

None of them ever carries a word you wrote. Full detail — including what
withdrawing consent can and cannot do — is in
[`site/src/pages/privacy.md`](site/src/pages/privacy.md), and the research
stream's methodology and publication gate are in
[`docs/RESEARCH_METHODOLOGY.md`](docs/RESEARCH_METHODOLOGY.md).

## Debugging and bug tracking

**Read the logs live.** Every seam logs through `Log` (`AttentionMirror/Core/Log.swift`)
over one subsystem, one category per seam:

```bash
log stream --predicate 'subsystem BEGINSWITH "com.attentionmirror"' --style compact
```

Interpolated values default to **private** in `os.Logger` — so forgetting an
annotation redacts rather than leaks, which is the failure mode you want. Today
**no log line interpolates user content at all**: every interpolation in the app
is explicitly `.public` and carries only a count, a failure code, a version, an
ISO week, or an enum case. Keep it that way. If you ever do need to log something
of the user's, leave it unannotated so it renders as `<private>` on their device
and in full only under a debugger.

**Silent failures.** Anything that fails without crashing is recorded as a
`FailureCode` in a durable on-device ledger
(`AttentionMirror/Core/FailureLog.swift`), visible in **Settings → Diagnostics &
Data**. This exists because `OSLogStore` from a sandboxed app can only read the
*current* launch — a review that failed on Sunday is unreadable by Monday, so
anything that must survive a relaunch has to be written by us. Use
`ctx.saveRecordingFailure()` rather than `try? ctx.save()` on write paths that
matter.

**Connecting Sentry.** Both surfaces are wired and inert until a DSN exists.

- **App** — put `SENTRY_DSN` in the git-ignored `Signing.local.xcconfig` (see
  `Signing.local.xcconfig.example`), then `./scripts/gen.sh`. Use an **EU-region**
  project: `privacy.md` promises data stays in the EU.
- **Site** — `gh variable set PUBLIC_SENTRY_DSN --body "…"`. A variable, not a
  secret; a browser DSN is public by design.
- **Readable stack traces** — `brew install getsentry/tools/sentry-cli` and export
  a `SENTRY_AUTH_TOKEN` (in your shell profile or `~/.sentryclirc`, **never** in
  the xcconfig — those values reach build logs). `scripts/upload-dsyms.sh` runs as
  a post-build phase and no-ops without dSYMs, the CLI, or a token, so debug
  builds and fresh clones are unaffected. Override `SENTRY_ORG`/`SENTRY_PROJECT`
  if yours differ from `attention-mirror`/`apple-ios`.

Do **not** run `sentry-wizard` here. It edits `AttentionMirror.xcodeproj`, which
is git-ignored and regenerated by `scripts/gen.sh`, so its changes vanish — and it
injects a bare `SentrySDK.start(…)` that bypasses `CrashReporter.startIfConsented()`
and the consent `privacy.md` promises. Everything it would add is already here.

**The bug lifecycle** (0051):

```
signal → GitHub issue → reproduce → fix → regression test → app-ci.yml
```

- **Signal**: a crash report, a ledger entry, a user tapping *Report a problem*,
  or something you noticed.
- **Issue**: `.github/ISSUE_TEMPLATE/bug_report.yml`, labelled
  `severity:{crash,data-loss,broken,polish}` and `surface:{ios,macos,widget,share,webext,server,site}`.
  Issues are for **defects**; ideas go through `docs/explorations/`, which is a
  plan tracker with a different lifecycle.
- **Fix**: the commit says `Fixes #N`, so the defect and the change are linked.
- **Regression test**: in `AttentionMirrorTests/`, re-run forever by
  [`app-ci.yml`](.github/workflows/app-ci.yml) — which is also the only place the
  build gets verified with the Sentry/TelemetryDeck packages resolved.

## Landing page

A clean black-and-white marketing site lives in [`site/`](site) (Astro 5 +
Tailwind v4 + a Base UI island), auto-deployed to **GitHub Pages** on push to
`main` via [`.github/workflows/deploy-site.yml`](.github/workflows/deploy-site.yml).
Built spec: [docs/explorations/0010](docs/explorations/0010_%5Bx%5D_LANDING_PAGE_AND_GITHUB_PAGES.md).

```sh
cd site
npm install
npm run dev        # http://localhost:4321/attention-mirror/
npm run build      # → site/dist
npm run preview    # serve the build under the /attention-mirror/ base path
```

It's a **project page**, so it serves under `/attention-mirror/`
(`base` is set in [`site/astro.config.mjs`](site/astro.config.mjs)); the site
uses no analytics, trackers, or third-party CDNs (fonts are self-hosted).

> **One-time setup (can't be committed):** in the repo's **Settings → Pages**, set
> **Source = "GitHub Actions"**, or the workflow runs but nothing goes live.

## Repository layout

```
AttentionMirror/
  App/           # @main, deep-link router, reflection presentation
  Model/         # SwiftData: Target, Reason, Attempt, seed data
  Core/          # shared container, entitlements stub, scheme registry, export
  Intents/       # App Intent + entity/query (Shortcuts interception)
  Reflection/    # two-zone reflection screen + router
  Targets/       # targets list, add target, automation setup
  Mirror/        # Swift Charts dashboard + stats helpers
  DesignSystem/  # GlassControl (glass↔material), theme
project.yml      # XcodeGen project definition
site/            # Astro landing page (deploys to GitHub Pages)
.github/workflows/   # GitHub Pages deploy
docs/explorations/   # numbered, status-tracked design explorations
.claude/             # Claude Code skills + config for this repo
```
