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

Deferred features — Family Controls "firm mode", web/NSFW gating, custom reason
paths + marketplace, mid-session check-ins, the Liquid Glass heatmap, RevenueCat
paywall, Wrapped-style sharing, and the research blog — have **seams in the code
but no v0 implementation**. Each is specced in explorations 0001–0008.

## Build & run

The Xcode project is generated from [`project.yml`](project.yml) with
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (the `.xcodeproj` and generated
`Info.plist` are gitignored):

```sh
brew install xcodegen        # if needed
xcodegen generate            # writes AttentionMirror.xcodeproj
open AttentionMirror.xcodeproj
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

| Area | v0 | Deferred (exploration) |
|---|---|---|
| Interception | Shortcuts + App Intent | Family Controls shield (0001) |
| Surfaces | apps | websites / NSFW (0002) |
| Reasons | fixed seed set, flat | custom paths, packs, ML tags (0003) |
| Sampling | launch-time | mid-session check-ins (0004) |
| Visuals | two-zone + system materials, bar chart | Liquid Glass, heatmap, timers (0005) |
| Payments | none (free; `isPro` stub) | RevenueCat Free/Pro (0006) |
| Sharing / blog | none | Wrapped, archetypes, research (0007/0008) |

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

Local-first by design: your data stays on your device — no account, no backend,
no analytics leaving the phone. Export your attempts to JSON from the home
screen's **Export data** button.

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
