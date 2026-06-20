# Attention Mirror

> Working title. An iOS app that interposes a moment of reflection between you
> and the apps you open on autopilot — and then mirrors your own attention back
> to you.

## What it is

When you go to open a "target" app (Instagram, X, YouTube, …), Attention Mirror
appears first and asks a short, introspective question:

> **Why do you want to open this?** _Bored · Looking something up · A few reasons_

You can stop there, or drill one layer deeper into *what kind* of bored / *why*.
Then you either **proceed** to the app or tap **never mind** — and Attention
Mirror records that decision.

It is **deliberately non-blocking**: no countdown timers, no lockouts, nothing
that delays you from doing what you want. The only intervention is the question.

The paid tier is the **mirror**: each reason button shows a sparkline of how
often you've opened each app for that reason over time, so you get real-time
feedback on your own attention — _"I usually open Instagram because I'm bored."_

## Status

🛠️ **Prototype v0 building.** A working SwiftUI + SwiftData iOS app implementing
the core loop (add target apps → reflect before opening → deep-link back → log →
mirror). Built to the spec in
**[docs/explorations/0009 — MVP Build Spec](docs/explorations/0009_%5B_%5D_MVP_BUILD_SPEC.md)**.
Deferred features (Family Controls, web/NSFW, custom paths, check-ins, paywall,
sharing, blog) have seams but no v0 implementation — see explorations 0001–0008.

## Build & run

The Xcode project is generated from [`project.yml`](project.yml) with
[XcodeGen](https://github.com/yonyz/XcodeGen) (so the `.xcodeproj` is gitignored):

```sh
brew install xcodegen      # if needed
xcodegen generate          # writes AttentionMirror.xcodeproj
open AttentionMirror.xcodeproj
# or build from the CLI:
xcodebuild -project AttentionMirror.xcodeproj -scheme AttentionMirror \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' build
```

iOS 17.0+. The full magic-moment loop (Shortcuts automation → open app →
`openURL` back) must be validated on a **physical device** — the Simulator can't
run the automation trigger or open third-party apps.

## How it works (planned)

iOS doesn't let an app freely "pop up before another app opens," so the
interception uses **Shortcuts automations + App Intents** — the same approach as
[one sec](https://one-sec.app):

1. A per-app Shortcuts automation (_"When Instagram opens"_) launches Attention
   Mirror via an App Intent.
2. Attention Mirror shows the reflection UI (full SwiftUI — questions, mood
   layers, and sparklines for Pro users).
3. On **proceed**, it deep-links you back to the target app (`instagram://`); on
   **dismiss**, it doesn't. Either way, the attempt is logged.

This was chosen over Apple's Screen Time / Family Controls shield because the
shield can only render a title, two buttons, and no charts — it can't host the
reflective experience that _is_ the product. See the exploration for the full
tradeoff analysis. The design is grounded in the
[PNAS study of one sec](https://www.pnas.org/doi/10.1073/pnas.2213114120), which
found ~57% fewer app opens — with the **dismiss option** and **self-monitoring**
doing the heavy lifting.

## Tech stack (planned)

- **SwiftUI** — reflection UI and dashboards
- **App Intents** — the Shortcuts-driven interception entry point
- **SwiftData** — on-device, local-first storage (no account, no server in v1)
- **Swift Charts** — the sparkline "mirror"
- **StoreKit 2** — freemium subscription (free = intervention; Pro = the mirror)
- iOS 17+

## Privacy

Local-first by design: in v1 your data stays on your device — no account, no
backend, no analytics leaving the phone. Export to JSON/CSV is planned.

## Repository layout

```
docs/explorations/   # design explorations (numbered, status-tracked)
.claude/             # Claude Code skills + config for this repo
```
