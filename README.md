# Impulse Mirror

Impulse Mirror is an iOS app that puts a moment of reflection
between you and the apps you open on autopilot. Answer in your own words,
speak, or skip. Your mirror shows when you reach for each app and what you
wrote, without timers or lockouts.

[Website](https://impulsemirror.com/) ·
[App Store](https://apps.apple.com/us/app/impulse-mirror/id6820470608) ·
[iOS source](https://github.com/crs48/impulse-mirror) ·
[Contributing](CONTRIBUTING.md) · [Governance](GOVERNANCE.md) ·
[Security](SECURITY.md) · [MIT license](LICENSE)

The [Android app](https://github.com/dasomji/ImpulseMirrorAndroid) is an independent community port.

## What ships

- Per-app reflection through Shortcuts on iPhone, and a cooldown that sets how
  often the reflection screen may open for one app.
- Mirrors you name yourself, for a console game, a book, or an app the list
  does not have.
- Per-app reach charts, recent reflections, a journal, and pause controls.
- An overview of one app or all of them, by day, week, month, year, or dates
  you pick.
- Optional app lock and a JSON export of your whole reach log, available in
  Settings → Export your data. The file explains itself, so you can hand it to
  an AI assistant, and says when each app was tracked. From the same screen you
  can send a shorter text version, with a question to start from, to Claude,
  ChatGPT, or another AI app you pick.
- On-device storage with versioned SwiftData migrations. There is no account
  or iCloud sync, and the app does not measure time spent in other apps.

The free Release configuration does **not** offer purchases or AI weekly
reviews. Weekly reviews remain an internal beta. Safari interception and
research contributions are parked features; their code is retained for future
work. Older design documents describe previous versions of the product.

## Build the iOS app

Use Xcode with the iOS 26 SDK or newer and
[XcodeGen](https://github.com/yonaskolb/XcodeGen). The app supports **iOS 17+**.
Newer UI APIs are guarded at runtime.

```sh
git clone https://github.com/crs48/impulse-mirror.git
cd impulse-mirror
brew install xcodegen
./scripts/gen.sh
open ImpulseMirror.xcodeproj
```

Choose the `ImpulseMirror` scheme in Xcode.
Use `scripts/gen.sh` whenever project or signing configuration changes: it
renders the App Group entitlements before running XcodeGen. The project,
most generated plists, and entitlements are not committed. The script also enables
the repository's local pre-commit hook, which runs checks for changed areas.

For an unsigned simulator build, no Apple Developer account or local signing
file is needed:

```sh
xcodebuild -project ImpulseMirror.xcodeproj -scheme ImpulseMirror \
  -configuration Release -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

Fresh installs start with the internal beta locked in both Debug and Release.
Desk, research, crash-reporting, and telemetry configuration are empty in a
clean checkout. Existing beta unlocks are preserved, but no desk or research
request is sent without an explicit endpoint. Debug launch arguments
`-proBetaUnlocked` and `-proBetaLocked` override the latch for that run without
changing its saved value. See [optional backend development](server/README.md#contributor-quickstart).

### Running on your own device

```sh
cp Signing.local.xcconfig.example Signing.local.xcconfig
# Edit DEVELOPMENT_TEAM, BUNDLE_ID_BASE, and APP_GROUP_ID for your own team.
./scripts/gen.sh
```

The committed signing identifiers describe the upstream release; they are not
credentials or identities a contributor can sign with. Replace the example's
placeholders with your Apple Team ID, a unique full bundle ID, and an App Group
registered under that team. Extensions append `.Share` and `.WebExtension` to
the base bundle ID. Keep `Signing.local.xcconfig` out of git.

The complete Shortcuts interception loop needs a physical iPhone. Follow the
in-app setup for each app: it walks through an automation that runs
**Reflect Before Opening** when that app opens, in the steps your version of iOS
uses. The simulator can exercise UI and tests, but cannot prove that device
automation loop.

## How it works

```mermaid
flowchart LR
    A[Open a tracked app] --> B[Shortcuts intent]
    B --> C[Reflect or skip]
    C --> D[Continue to the app or put it down]
    C --> E[(On-device SwiftData)]
    E --> F[Mirror and journal]
    E --> G[User-requested JSON export]
```

`Reach` records the time, trigger surface, and optional reflection for a
reach or journal event. `Target` and `WebTarget` describe tracked apps and
sites. Counting and migration rules are documented in [CLAUDE.md](CLAUDE.md):
read those before changing stored models or Shortcuts identifiers. Catalog
keys already saved in people's automations must remain stable.

## Privacy and optional services

The free Release app stores reflections on-device. Crash reporting and
anonymous usage counts are optional integrations with separate consent
switches; both are inert in a clean checkout because their configuration
values are empty. Configure your own Sentry DSN or TelemetryDeck app ID in the
ignored signing file only if you need them.

Internal beta reviews are different: they obtain a capped key from the desk
and send review input directly to OpenRouter. Debug research contributions
require an explicit corpus endpoint and consent. No upstream service is a default. Do not assume
the shipping app's [privacy policy](site/src/pages/privacy.md) describes every
experimental development mode. Use synthetic data for development and tests.

The review bench accepts a developer-provided OpenRouter key. Its offline
mode needs no key; read [lab/README.md](lab/README.md) before using real models.

## Other projects

All JavaScript projects use **pnpm 10.11.1** with committed lockfiles. CI uses
Node 24 for the bench and Node 22 for the server. The bench requires Node
23.6+ for native TypeScript execution; Node 24 can be used for local work
across all three projects.

| Directory | Purpose | Local workflow |
|---|---|---|
| `site/` | Astro marketing/support site | `pnpm -C site install --frozen-lockfile`, then `pnpm -C site dev` |
| `lab/` | Local review bench, offline provider, goldens | `pnpm -C lab install --frozen-lockfile`, then `pnpm -C lab dev` and open `http://localhost:8787/?fake=1` |
| `server/` | Optional key desk and parked research intake | Follow [server/README.md](server/README.md); needs Postgres and service configuration |

The core reflection app does not need a locally running server. The deployed
Railway hostnames still contain `attention-mirror`; changing a repository name
does not rename deployed service URLs. Historical prompts and design records
also retain the old product name intentionally.

## Verification

```sh
# Run from the repository root; select an installed iPhone simulator in Xcode.
xcodebuild -project ImpulseMirror.xcodeproj -scheme ImpulseMirror \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  CODE_SIGNING_ALLOWED=NO test

pnpm -C server typecheck
pnpm -C server test
pnpm -C lab typecheck
pnpm -C lab test
pnpm -C lab build
pnpm -C lab conformance
pnpm -C site build
```

`node lab/tools/conformance.ts` also runs without installing dependencies. It
checks the bench against the Swift-generated fixtures and request goldens.
Public PR CI uses disposable hosted runners. Full weekly-review E2E checks use
local fake services and are opt-in on PRs via the `run-e2e` label. The scheduled
live canary requires the upstream repository, `ENABLE_LIVE_CANARY=true`, an
explicit `AM_CANARY_DESK_URL`, and its separately configured credentials.

## Repository map

| Path | Contents |
|---|---|
| `ImpulseMirror/` | Shared SwiftUI app, models, reflection, charts, export, review pipeline |
| `ImpulseMirrorTests/` | Logic, migration, contract, and snapshot tests |
| `ImpulseMirrorShare/`, `ImpulseMirrorWebExt/` | Parked share/Safari targets |
| `project.yml`, `scripts/` | Generated-project definition and verification tools |
| `docs/explorations/`, `docs/design/` | Historical design work; status and assumptions vary by document |

## Governance and license

Christopher Smothers and Ananta Pandey share final authority over the official
project. [GOVERNANCE.md](GOVERNANCE.md) explains maintainer roles, how decisions
are made, and the option of foundation stewardship if the project grows.

Original project code is licensed under [MIT](LICENSE). Third-party software
and assets retain their own licenses. The
[readiness checklist](docs/OPEN_SOURCE_READINESS.md) tracks remaining work
before making the repository public.
