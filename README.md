# Attention Mirror

> Working title. An iOS (and macOS) app that interposes a moment of reflection
> between you and the apps you open on autopilot — and then mirrors your own
> attention back to you.

## What it is

When you go to open a tracked app (Instagram, X, YouTube, …) or site, Attention
Mirror appears first and asks one question:

> **Why are you reaching for Instagram?**

You answer in your own words — type, or hold to speak (transcribed on-device,
audio deleted after) — or you skip. Then you carry on. It is **deliberately
non-blocking**: no countdown timers, no lockouts, nothing that delays you from
doing what you want. The only intervention is the question.

The **mirror** reflects your patterns back: reaches per day, the hours of the
day you reach most, and your own recent words. Once a week, a private
**wrapped-style review** deals a small deck of cards about your week — an
essay, your top app, your peak hour, one of your own quotes, and an archetype.

The data model is exactly three things: **reaches** (each distinct attempt to
use a tracked app), **reasons** (your words, free text, never categorized),
and **times**. Whether you went on to open the app, how long you stayed,
which "reason category" you fit — deliberately not measured (doc 0054).

## Status

**Prototype v0**, two developers, on-device first. The core loop works end to
end on a device: add target apps → a Shortcuts automation fires when one opens
→ reflect (or skip) → carry on → see your mirror. The Mac variant intercepts via
an activation observer with a floating panel. Safari site interception is built
and tested but **parked for launch** (0066): the targets still build, the
shipping app embeds neither of them.

**Needs a physical device**: the Shortcuts automation loop can't run in the
Simulator. Install on an iPhone, then for each app follow the in-app setup
screen (Shortcuts → Automation → *When [app] Is Opened* → run **Reflect Before
Opening** → *Ask Before Running* off). The screen flips to "✓ working" once it
fires.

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

**Shipping developer (Chris):** the committed defaults are already yours —
nothing to configure. Just `./scripts/gen.sh`. (A local file is still worth
keeping for the optional telemetry keys; those never go in git.)

**Everyone else — one-time setup:**

```sh
cp Signing.local.xcconfig.example Signing.local.xcconfig   # git-ignored
$EDITOR Signing.local.xcconfig    # set DEVELOPMENT_TEAM / BUNDLE_ID_BASE / APP_GROUP_ID
./scripts/gen.sh                  # confirms it now signs as YOUR team
```

The example file ships with **Ananta's** three values already filled in, so for
her the copy is the whole setup. Anyone else replaces them with their own.

- **`DEVELOPMENT_TEAM`** — your 10-char Team ID (Xcode ▸ Settings ▸ Accounts).
- **`BUNDLE_ID_BASE`** — your app's **full** bundle id, not a prefix: the
  extensions hang off it as `.Share` and `.WebExtension`, and nothing is
  appended to the app itself. Yours must be globally unique, so it can't be
  `app.attentionmirror.app` (Chris's, the ship identity) or `com.attentionmirror.app`
  (Ananta's). If you already have registered App IDs, spell the base so it
  reproduces them exactly — that's why Ananta's keeps its `.app` tail.
- **`APP_GROUP_ID`** — an App Group under your team. Xcode ▸ target ▸ **Signing &
  Capabilities** with automatic signing usually creates it on **Try Again**; if
  not, register it at developer.apple.com ▸ Identifiers ▸ **App Groups**, then
  regenerate. The App-Group targets (app, Share, WebExtension) pick it up
  automatically once it exists.

Nothing you build ever reaches git: `Signing.local.xcconfig` and the generated
`*.entitlements` are git-ignored, so you and your collaborator never overwrite
each other. Full rationale:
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

- **iOS 17.0+ / macOS 14.0+.** Liquid Glass lights up on iOS 26; older versions
  fall back to system materials.
- **Debug:** launch with `-previewFirstReflection` to open the reflection screen
  directly in the Simulator (no automation needed).

## What's in v0

Three pillars, and nothing outside them (doc 0054):

| Pillar | What's there |
|---|---|
| **Interception** | Per-app Shortcuts automations → the audio-first reflection screen; macOS activation observer + floating panel; a global Pause; a 20-second cooldown so continuing to the app doesn't re-prompt. *(Parked for launch, 0066: the Safari interstitial for tracked sites and the share-sheet "Track in Attention Mirror".)* |
| **Reporting** | The home's day axis (0073): a dot per reach by hour, swipeable back through the last 14 days, with the sentence and the per-app counts following the day on screen; per-app mirrors (14-day bars, hour-of-day curve, your recent words); the journal, scoped to one app and reached from its mirror (browse/delete your reflections); the weekly wrapped review (five cards, written by the AI when a desk key is available and on-device otherwise, with background pre-warm and an unviewed dot on the home row); share-card PNG; JSON export (DEBUG only, 0066) |
| **Settings** | Add a Mirror; Pause; one flat privacy switch (**Require Face ID to view your reflections**, gating mirrors, journal, and review); Diagnostics & Data consent toggles; a Feedback mailto; bug reporting |

The paid AI review writer is **not** parked: `PaywallView` ships a real
StoreKit 2 purchase, opened from the home-screen invitation whenever
`entitlement.isSubscribed == false`, and the entitlement desk in `server/`
serves it. Deliberately parked: web/Safari interception and the research corpus
(both 0066, see `CLAUDE.md`), and onboarding (built, currently disabled at the
entry point).

## How it works

iOS doesn't let an app freely "pop up before another app opens," so the
interception uses **Shortcuts automations + App Intents** — the same approach as
[one sec](https://one-sec.app):

1. A per-app Shortcuts automation (_"When Instagram opens"_) runs the
   `ReflectBeforeOpeningIntent` App Intent, which foregrounds Attention Mirror.
2. Attention Mirror asks why, in your own words — type or speak, or skip.
3. On **Open**, it deep-links you back to the target app; on **put it down**, it
   doesn't. Either way the *reach* is logged on-device — what you did after is
   yours, not data.

This was chosen over Apple's Screen Time / Family Controls shield because the
shield can only render a title, two buttons, and no charts — it can't host the
reflective experience that _is_ the product. The design is grounded in the
[PNAS study of one sec](https://www.pnas.org/doi/10.1073/pnas.2213114120): the
**dismiss option** and **self-monitoring** did the heavy lifting there, and
those are the two things this app is built from.

## Data model

Three SwiftData models, one counting rule (see `CLAUDE.md` before touching):

- **`Reach`** — one row per distinct attempt to use a tracked app, bounded by
  the cooldown window. Carries `at` (time), `surface` (how it fired, a typed
  vocabulary), `intercepted`, `reflection` (your words), `inputMethod`.
- **`Target`** / **`WebTarget`** — a tracked app / site, with `trackedSince`.

Counting rule: every reach counts except `manual` ones — a reflection you
start yourself from the mirror is journaling, not a reach. Schema changes
migrate via the versioned plan in `Model/SchemaHistory.swift`; a pre-0054
store upgrades in place.

## Tech stack (v0)

- **SwiftUI** — reflection, targets, mirror, review, settings
- **SwiftData** — on-device, local-first storage (no account), versioned migrations
- **App Intents** — the Shortcuts-driven interception entry point
- **Swift Charts** — the mirror's reach charts
- **Safari Web Extension** — the site interstitial (shared JS with the Mac's Chromium bridge); parked for launch, still built and tested (0066)
- **XcodeGen** — project generated from `project.yml`
- iOS 17.0+ / macOS 14.0+ (Liquid Glass on 26 via a material-fallback `GlassControl`)

## Privacy

Local-first by design: **what you write stays on your device** — no account, and
no copy on our side. The one exception is the AI weekly review, which sends that
week's reasons to the provider; `privacy.md` spells that out and the app says it
at the top of **Settings → Diagnostics & Data**. The JSON export is DEBUG-only as
of 0066: users get no bulk export, and the privacy policy no longer offers one.

Two things the shipping app *can* send, each with its own switch in **Settings →
Diagnostics & Data** (0052):

| Stream | Default | What it sends |
|---|---|---|
| Crash and error reports | on | What broke and where, plus a fixed list of internal failure codes |
| Anonymous usage counts | on | Counts of fixed event names — never free text |
| ~~Research tally~~ | **parked (0066)** | Gated at the sender under `#if !DEBUG`, so a release build cannot contribute whatever the persisted consent says |

Neither shipping stream ever carries a word you wrote. Full detail is in
[`site/src/pages/privacy.md`](site/src/pages/privacy.md); the parked research
stream's methodology and publication gate are in
[`docs/RESEARCH_METHODOLOGY.md`](docs/RESEARCH_METHODOLOGY.md).

## Debugging and bug tracking

**Read the logs live.** Every seam logs through `Log` (`AttentionMirror/Core/Log.swift`)
over one subsystem, one category per seam:

```bash
log stream --predicate 'subsystem BEGINSWITH "app.attentionmirror"' --style compact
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
  App/           # @main, deep-link router
  Model/         # SwiftData: Reach, Target, WebTarget + SchemaHistory (migrations)
  Core/          # shared container, gate/guards, app lock, export, telemetry consent
  Intents/       # App Intents + entity/query (Shortcuts interception)
  Reflection/    # the intercept screens (app + web) + routers
  Targets/       # home list, tracked apps/sites (sites parked, 0066), pause
  Mirror/        # per-app charts + the counting rule (MirrorStats)
  Journal/       # reflections list, audio recorder, transcriber
  Review/        # weekly digest, template writer, card composer, lint, DEBUG lab
  Wrapped/       # the weekly review UI (cards, store, coordinator)
  Web/           # App Group bridge shared with the Safari extension
  Onboarding/    # built, currently disabled at the entry point
  Help/          # setup guides, diagnostics & consent
  DesignSystem/  # GlassControl (glass↔material), platform shims
AttentionMirrorMac/      # macOS entry point, activation observer, panel
AttentionMirrorShare/    # share-sheet "Track in Attention Mirror" (not embedded, 0066)
AttentionMirrorWebExt/   # Safari Web Extension (interstitial, rules sync; not embedded, 0066)
server/          # entitlement desk (parked) + research corpus intake (parked, 0066)
project.yml      # XcodeGen project definition
site/            # Astro landing page (deploys to GitHub Pages)
docs/explorations/   # numbered, status-tracked design explorations
.claude/             # Claude Code skills + config for this repo
```
