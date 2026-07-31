# Per-Developer Signing Without A Shared Team

> **Update, July 2026 — the roles are flipped, the mechanism is unchanged.**
> Everything below still describes how signing works; only *whose values are
> committed* changed, plus one rename. Read every "Ananta"/"Chris" below as the
> *role* — shipping vs. overriding — not the person.
>
> - The ship identity is now **Chris**: team `K35FK5NBZB`, App Group
>   `group.app.attentionmirror`, and bundle id **`app.attentionmirror.app`**. Those
>   are the committed defaults in `Signing.xcconfig`.
> - **`BUNDLE_ID_PREFIX` is now `BUNDLE_ID_BASE`**, and the meaning changed with
>   the name: it is the app's *full* bundle id, with nothing appended. The
>   targets read `$(BUNDLE_ID_BASE)`, `$(BUNDLE_ID_BASE).Share`,
>   `$(BUNDLE_ID_BASE).WebExtension`, so the whole id is whatever the base says —
>   the `.app` tail is now part of the value rather than something the spec
>   appends. That is the point of a base over a prefix: each developer's ids keep
>   whatever shape they already registered, and changing the shape is a one-line
>   value edit with no structural change. `gen.sh` hard-fails on a local file
>   still setting the dead key rather than silently falling back to the ship
>   identity.
> - **Ananta** is now the one who copies `Signing.local.xcconfig.example`, which
>   ships with her team `3FKX973QVA`, group `group.com.attentionmirror.app`, and
>   base `com.attentionmirror.app` already filled in. That base deliberately
>   keeps its `.app` tail so it reproduces her existing App IDs
>   (`com.attentionmirror.app`, `.app.Share`, `.app.WebExtension`) exactly —
>   the base model lets each developer's ids keep whatever shape they already
>   registered.

## Problem Statement

Two people collaborate on Attention Mirror. Each has an **independent,
individual** Apple Developer account (no company / organization). Because Apple
scopes signing identity to a *team*, and scopes bundle IDs and App Group IDs
*globally*, the two developers cannot use the same values:

- **Certificates & provisioning profiles** are per-team. Each dev's Xcode
  auto-manages its own; the other's are useless.
- **Bundle IDs** (`com.attentionmirror.app`, `.Share`, `.WebExt`,
  `.HarnessWidget`) are globally unique. Whoever registered
  `com.attentionmirror.*` owns it; the other dev literally cannot build under
  those IDs.
- **App Group IDs** (`group.com.attentionmirror.shared`) are also globally
  unique. Same collision.

Today all three classes of value are **hardcoded in committed files**
(`project.yml`, four `*.entitlements` files, and two Swift constants). So every
time one dev opens the project, Xcode (or a hand-edit) rewrites the team /
bundle / group to their own values, they commit it, and the next dev has to
revert and re-enter theirs. The `DEVELOPMENT_TEAM: ""` churn in the git history
(`03442f4`, Chris) and the standing "App Group entitlements blocker" are exactly
this thrash.

**Goal:** a system where each developer's signing identity lives in a
git-ignored local file, is entered once, and is never overwritten by the other
person again — while the committed repo stays buildable and unambiguous.

## Decisions Locked

Three constraints are now settled, and they shape the design:

- **No Organization account.** A shared team (old Option D) is off the table
  permanently. Per-developer signing is the *permanent* model, not a stopgap.
- **Ananta is the sole ship identity** — team `3FKX973QVA`, bundle prefix
  `com.attentionmirror`. So the **committed defaults are the ship/release
  values**, Ananta needs **no local file at all** (a clean clone builds and
  ships as-is), and **Chris is the only one who adds a git-ignored override**.
  Asymmetric by design; the release path stays identical to today's.
- **The committed App Group must change.** An audit of the machine (see below)
  found the current default, `group.com.attentionmirror.shared`, is **not
  registered under Ananta's team** and was authored by Chris — so it is almost
  certainly registered under *Chris's* team, and since App Group IDs are
  globally unique, Ananta cannot re-register it. The new ship default is
  **`group.com.attentionmirror.app`** (Ananta's namespace, distinct from
  Chris's). Chris keeps `group.com.attentionmirror.shared` via his override.

### Signing audit (from the local machine + git history)

| Value | Owner | How we know |
|---|---|---|
| `DEVELOPMENT_TEAM 3FKX973QVA` | **Ananta** | Only team/identity on the machine: `Apple Development: Ananta Pandey`; profiles read `TeamName: Ananta Pandey`. Set by Ananta in `047fd9f`. |
| `com.attentionmirror.app` / `.Share` / `.HarnessWidget` | **Ananta** | Explicit App IDs exist under `3FKX973QVA`. |
| `group.com.attentionmirror.shared` | **Chris (assumed)** | Authored by Chris (`8ddd34d`, `018a1b8`); appears in **none** of Ananta's profiles (all show `groups=[]`). Ananta reports she cannot re-register it → globally owned elsewhere. This is the standing "App Group entitlements blocker." |
| `com.attentionmirror.app.WebExt` | mismatch | Ananta's registered App ID is `...app.WebExtension` (plus a stray `...adev.WebExt`); the committed `.WebExt` matches neither. Reconcile during implementation. |

Because App Groups are not always auto-created by Xcode's automatic signing,
the new `group.com.attentionmirror.app` may need a one-time manual add under
team `3FKX973QVA` (developer portal → Identifiers → App Groups) if the first
build doesn't register it.

## Executive Summary

The repository already generates its `.xcodeproj` from `project.yml` via
XcodeGen (the `.xcodeproj` is git-ignored). That is the leverage: **nothing
that Xcode auto-rewrites is committed** — only `project.yml` and the
entitlements are. So the fix is to remove the three per-developer values from
those committed files and source them from committed **ship defaults** plus a
**git-ignored local override** that a non-shipping collaborator fills in once.

**The plan (formerly "Option B"):** extract `DEVELOPMENT_TEAM`, a
`BUNDLE_ID_PREFIX`, and `APP_GROUP_ID` into a committed `Signing.xcconfig` (=
Ananta's ship values) that `#include?`s a git-ignored `Signing.local.xcconfig`
(Chris's override). `project.yml` wires that xcconfig in as a project base
config; bundle IDs become `$(BUNDLE_ID_PREFIX).app` etc.; the App Group flows
into the Swift code via an Info.plist key, and into the entitlements as a
concrete string rendered by a small `scripts/gen.sh` wrapper (sidestepping the
automatic-signing App Group bug, Radar 29984128). Cost: $0, ~an hour of
plumbing.

A shared Organization team would dissolve the problem entirely (one team ⇒ one
bundle ID ⇒ one App Group ⇒ nothing to parametrize), but it needs a D-U-N-S
number and $99/yr, and an *individual* paid account cannot add members — so it
is **ruled out** here. The parametrized scheme below is the permanent answer.

## Current State In The Repository

Generated project, hardcoded signing. The `.xcodeproj` is *not* committed:

```
# .gitignore
AttentionMirror.xcodeproj/          # XcodeGen output — regenerated per machine
AttentionMirror/Info.plist
HarnessWidget/Info.plist
```

So the churn is entirely in these committed files:

| Value | Where it's hardcoded today |
|---|---|
| `DEVELOPMENT_TEAM: 3FKX973QVA` | [`project.yml:16`](../../project.yml) (project base settings) |
| `PRODUCT_BUNDLE_IDENTIFIER: com.attentionmirror.app` (+ `.Share`, `.WebExt`, `.HarnessWidget`, `.tests`) | [`project.yml`](../../project.yml) — one per target |
| `group.com.attentionmirror.shared` | [`AttentionMirror/AttentionMirror.entitlements`](../../AttentionMirror/AttentionMirror.entitlements), [`AttentionMirrorShare/Share.entitlements`](../../AttentionMirrorShare/Share.entitlements), [`AttentionMirrorWebExt/WebExt.entitlements`](../../AttentionMirrorWebExt/WebExt.entitlements), [`AttentionMirrorMac/AttentionMirrorMac.entitlements`](../../AttentionMirrorMac/AttentionMirrorMac.entitlements) (and the Mac dev / WebExtMac variants) |
| `group.com.attentionmirror.shared` (again, in code) | [`AttentionMirror/Web/AppGroup.swift:12`](../../AttentionMirror/Web/AppGroup.swift) — `AppGroup.id` |
| `com.attentionmirror.app.WebExt` (again, in code) | [`AttentionMirrorMac/MacExtensionMessenger.swift:10`](../../AttentionMirrorMac/MacExtensionMessenger.swift) — `extensionBundleId` |

Two subtle couplings the fix must respect:

- **`bundleIdPrefix: com.attentionmirror`** is set in `project.yml` options
  (line 3) but the targets override `PRODUCT_BUNDLE_IDENTIFIER` explicitly, so
  the prefix option is mostly cosmetic — the literal IDs are what matter.
- **Code must stay in lockstep with the entitlement.** `AppGroup.id`
  (Swift) and the App Group string in the entitlement have to be identical or
  the shared `UserDefaults(suiteName:)` / container silently falls back to
  `.standard` (see the comment in `AppGroup.swift`) and the Share / WebExt
  extensions stop talking to the app. So a per-dev App Group can't just change
  the entitlement — it has to change the Swift constant too, from the same
  source of truth. Same for `MacExtensionMessenger.extensionBundleId`, which
  must track the per-dev bundle prefix.

```mermaid
flowchart TD
  subgraph committed["Committed (the churn surface)"]
    PY["project.yml<br/>team + bundle IDs"]
    ENT["*.entitlements ×6<br/>app group string"]
    SW["AppGroup.swift / MacExtensionMessenger.swift<br/>Swift constants"]
  end
  subgraph gen["Generated / git-ignored"]
    XP["AttentionMirror.xcodeproj"]
    IP["Info.plist"]
  end
  PY -->|xcodegen generate| XP
  ENT -->|referenced by| XP
  DevA["Dev A opens Xcode → auto-signing<br/>rewrites team/bundle to A's"]:::bad --> committed
  DevB["Dev B reverts, re-enters B's"]:::bad --> committed
  classDef bad fill:#fdd,stroke:#c00;
```

## External Research

**App Group IDs are globally unique but team-scoped underneath.** When you
register `group.com.attentionmirror.shared`, Apple prepends your 10-char Team ID
to form the real identifier, and no two teams may register the same
`group.`-suffix string. So two individual teams *cannot* share one App Group
string — each needs its own (e.g. `group.com.attentionmirror.shared` for one,
`group.com.<other>.shared` for the other). Confirmed via Apple's
[Register an app group](https://developer.apple.com/help/account/identifiers/register-an-app-group/)
and the
[App Groups Entitlement docs](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.application-groups).

**Bundle IDs are globally unique too** — same constraint, per Apple's
[App IDs and Bundle Identifiers](https://cocoacasts.com/what-are-app-ids-and-bundle-identifiers)
and [TN2311](https://developer.apple.com/library/archive/technotes/tn2311/_index.html).

**Individual vs Organization accounts.** Only Organization accounts (which
require a D-U-N-S number) support multiple team members with roles. Individual
accounts are single-user — you cannot add a collaborator to an individual paid
account. This is why "just add each other to one team" is not available without
org enrollment.

**XcodeGen supports the plumbing natively:**
- **Project-level config files:** `configFiles: { Debug: x.xcconfig, Release: x.xcconfig }` wires an xcconfig as the base for every target
  ([ProjectSpec](https://yonaskolb.github.io/XcodeGen/Docs/ProjectSpec.html)).
- **Optional includes:** `include:` entries accept `enable: ${ENV_VAR}` so a
  local spec file can be conditionally merged
  ([ProjectSpec.md](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md)).
- **Environment substitution:** `${VAR}` expands in the spec
  ([issue #713](https://github.com/yonaskolb/XcodeGen/issues/713)).

**xcconfig variables expand in entitlements and Info.plist.** A custom
`APP_GROUP_ID = group.…` in an xcconfig can be referenced as `$(APP_GROUP_ID)`
inside an entitlements plist and an Info.plist
([xcconfig guide](https://pewpewthespells.com/blog/xcconfig_guide.html),
[NSHipster](https://nshipster.com/xcconfig/)).

**The one sharp edge — automatic signing + variable App Groups.** There is a
long-standing Xcode bug where **automatic** provisioning reads the *literal*
`$(APP_GROUP_ID)` string from the entitlements file *before* build-variable
expansion and tries to register a group literally named `$(APP_GROUP_ID)`,
which fails
([Radar 29984128](https://github.com/Ashton-W/Radars/tree/master/29984128%20-%20Xcode%20Automatic%20Provisioning%20resolves%20App%20Groups%20entitlement%20incorrectly)).
Bundle-ID and `DEVELOPMENT_TEAM` variables are *not* affected — only the App
Group capability inside entitlements under automatic signing. This is almost
certainly the "App Group entitlements blocker" already noted on this branch, and
it shapes the recommendation below: **variable-substitute the team and bundle
freely, but materialize the App Group as a concrete string per developer rather
than leaning on `$(APP_GROUP_ID)` inside the entitlement.**

## Key Findings

1. **The committed churn surface is small and fully enumerable** — one team ID,
   five bundle IDs, one app-group string in the five entitlements wired via
   `CODE_SIGN_ENTITLEMENTS`, and two Swift constants. Everything Xcode
   auto-rewrites (`.xcodeproj`, `Info.plist`) is already git-ignored.
2. **XcodeGen is the ideal seam.** Because the project is generated, we can
   inject per-dev values at generate-time from a git-ignored file without
   anyone editing committed files by hand.
3. **Three values must vary per dev, not one.** It is tempting to think this is
   only about `DEVELOPMENT_TEAM`. It is not — the bundle prefix and App Group
   are globally unique and must differ between two individual teams.
4. **Code ↔ entitlement lockstep is a real failure mode.** The App Group must
   reach `AppGroup.swift` from the *same* source that feeds the entitlement, or
   the extensions silently degrade.
5. **Automatic signing dislikes `$(VAR)` App Groups.** Favor concrete,
   generated entitlements for the App Group specifically.
6. **A shared org team would dissolve the whole problem** but needs D-U-N-S +
   $99/yr and an individual account can't add members — **ruled out here**, so
   per-developer signing is permanent.
7. **The scheme is asymmetric by design.** Committed defaults = Ananta's ship
   values ⇒ Ananta needs no local file and the release path is unchanged; Chris
   is the only override. Fewer moving parts than a symmetric "everyone has a
   local file" setup.

## Options And Tradeoffs

```mermaid
flowchart LR
  A["Do nothing<br/>(manual revert)"]:::bad
  B["Git-ignored xcconfig<br/>+ generated entitlements"]:::good
  C["Env-var / local include yml"]:::ok
  D["Shared Organization team"]:::good
  E["Share one Apple ID login"]:::bad
  classDef good fill:#dfd,stroke:#0a0;
  classDef ok fill:#ffd,stroke:#aa0;
  classDef bad fill:#fdd,stroke:#c00;
```

### Option A — Status quo (manual revert every time)
- **Pros:** nothing to build.
- **Cons:** the current pain; guaranteed merge conflicts on `project.yml` and
  entitlements; the "blocker" recurs forever. **Reject.**

### Option B — Git-ignored `Signing.local.xcconfig` + generated entitlements (recommended)
Each dev has a git-ignored `Signing.local.xcconfig` with their three values.
`project.yml` wires a committed `Signing.xcconfig` (which `#include?`s the local
one) as the project base config, so `DEVELOPMENT_TEAM` and `BUNDLE_ID_PREFIX`
become build settings; bundle IDs become `$(BUNDLE_ID_PREFIX).app` etc. The App
Group is materialized as a concrete string into the entitlements + `Info.plist`
+ Swift by a tiny generate wrapper (sidestepping Radar 29984128), and
`AppGroup.swift` reads it from `Info.plist` at runtime.
- **Pros:** $0; each dev sets values once; committed files never carry a
  personal value again; robust against the automatic-signing App Group bug; the
  committed defaults keep CI and a fresh clone buildable.
- **Cons:** ~an hour of plumbing; a `scripts/gen.sh` wrapper becomes the way you
  regenerate (instead of bare `xcodegen generate`); slightly more moving parts.

### Option C — Environment variables + optional local `.yml` include
Same idea but values come from shell env (`DEVELOPMENT_TEAM=… xcodegen generate`)
and/or an `enable:`-gated local spec include.
- **Pros:** no new file format; native XcodeGen features.
- **Cons:** env vars are easy to forget and don't persist across shells; still
  needs the entitlement/Swift materialization; a git-ignored file (Option B) is
  more discoverable and less error-prone. Good as a *complement* for CI, weaker
  as the primary UX.

### Option D — Shared Organization Apple Developer team
One org account, both people as members; one team, one bundle ID, one App Group.
- **Pros:** deletes the problem at the root; required for shipping under a
  single listing anyway; committed values become correct for everyone.
- **Cons:** $99/yr; needs a D-U-N-S number and an entity/sole-proprietor name;
  one person is Account Holder; onboarding latency. Doesn't help *today*.

### Option E — Both log into one shared Apple ID
- **Pros:** technically shares a team with no org enrollment.
- **Cons:** against the spirit of the terms; 2FA on one person's device becomes
  a bottleneck; ties the app to one human's identity; credential-sharing
  hygiene. **Reject** except as a last resort.

| Option | Cost | Effort | Fixes churn | Ship-ready | Verdict |
|---|---|---|---|---|---|
| A status quo | $0 | 0 | ❌ | ❌ | reject |
| **B xcconfig + gen** | **$0** | **~1h** | **✅** | ✅ (Ananta ships) | **chosen** |
| C env / include | $0 | ~1h | ✅ | partial | CI complement |
| D org team | $99/yr | days | ✅ | ✅ | ruled out (no D-U-N-S) |
| E shared login | $0 | 0 | ✅ | ⚠️ | avoid |

## Recommendation

**Parametrize signing via a committed ship-default xcconfig + a git-ignored
local override, with the App Group rendered concretely by a generate wrapper.**

Concretely:

1. Commit `Signing.xcconfig` holding the **ship defaults** —
   `DEVELOPMENT_TEAM = 3FKX973QVA`, `BUNDLE_ID_PREFIX = com.attentionmirror`,
   `APP_GROUP_ID = group.com.attentionmirror.app` — ending with
   `#include? "Signing.local.xcconfig"`. The `?` makes the include optional, so
   **Ananta's clean clone builds with the ship identity and no local file**.
2. Add a committed `Signing.local.xcconfig.example`; **Chris** copies it to the
   git-ignored `Signing.local.xcconfig` and fills in his own three values. His
   override wins because `#include?` appends after the defaults.
3. Wire the xcconfig into `project.yml` as project-level `configFiles`, drop the
   literal `DEVELOPMENT_TEAM`, and rewrite the five hardcoded bundle IDs to
   `$(BUNDLE_ID_PREFIX)`-based values (safe under automatic signing).
4. Materialize the App Group as a concrete string (not `$(VAR)` in the
   entitlement, to dodge Radar 29984128): `scripts/gen.sh` reads `APP_GROUP_ID`,
   renders the five referenced `*.entitlements` from `.template` files, then
   runs `xcodegen generate`. Each target's Info.plist carries
   `AppGroupID = $(APP_GROUP_ID)` (safe) so Swift can read it.
5. Make `AppGroup.swift` read `AppGroupID` from `Bundle.main`, and derive
   `MacExtensionMessenger.extensionBundleId` from `Bundle.main.bundleIdentifier`
   — so both track the active identity with no literal to churn.
6. Document the one-time setup in `README.md`: Ananta runs `scripts/gen.sh`;
   Chris copies the example, fills three values, then runs `scripts/gen.sh`.

Because the committed defaults *are* the release values, the ship/TestFlight
path is byte-for-byte what it is today — this change only adds an override lane
for the non-shipping collaborator.

```mermaid
sequenceDiagram
  participant Ananta as Ananta (ships)
  participant Chris as Chris (override)
  participant Gen as scripts/gen.sh
  participant Xc as Xcode (automatic signing)
  Note over Ananta: no local file — committed defaults are his ship values
  Ananta->>Gen: ./scripts/gen.sh
  Gen->>Xc: render entitlements (com.attentionmirror) + xcodegen generate
  Xc-->>Ananta: builds/ships under 3FKX973QVA
  Note over Chris: fills Signing.local.xcconfig once (his team/bundle/group)
  Chris->>Gen: ./scripts/gen.sh
  Gen->>Xc: render entitlements (his group) + xcodegen generate
  Xc-->>Chris: builds under his identity — nothing committed either way
```

## Example Code

**`Signing.xcconfig`** (committed — defaults keep the repo buildable):

```
// Signing.xcconfig — committed defaults. Per-developer overrides go in the
// git-ignored Signing.local.xcconfig (copy Signing.local.xcconfig.example).
DEVELOPMENT_TEAM = 3FKX973QVA
BUNDLE_ID_PREFIX = com.attentionmirror
APP_GROUP_ID = group.com.attentionmirror.app   // Ananta's group (.shared is Chris's)

#include? "Signing.local.xcconfig"
```

**`Signing.local.xcconfig.example`** (committed template; real file git-ignored):

```
// Copy to Signing.local.xcconfig and fill in YOUR values, then run scripts/gen.sh.
// This file is git-ignored — it is never committed and never overwrites your collaborator.
// (Chris's known values shown; swap the team/prefix for whatever his account uses.)
DEVELOPMENT_TEAM = <CHRIS_TEAM_ID>
BUNDLE_ID_PREFIX = com.smothers.attentionmirror
APP_GROUP_ID = group.com.attentionmirror.shared   // the group Chris already owns
```

**`.gitignore`** additions:

```
Signing.local.xcconfig
# generated from *.entitlements.template by scripts/gen.sh (the 5 files wired
# via CODE_SIGN_ENTITLEMENTS in project.yml). AttentionMirrorMacDev.entitlements
# is an unreferenced manual dev-scheme override — leave it as-is.
AttentionMirror/AttentionMirror.entitlements
AttentionMirrorShare/Share.entitlements
AttentionMirrorWebExt/WebExt.entitlements
AttentionMirrorWebExt/WebExtMac.entitlements
AttentionMirrorMac/AttentionMirrorMac.entitlements
```

**`project.yml`** — wire the xcconfig and parametrize bundle IDs:

```yaml
configFiles:
  Debug: Signing.xcconfig
  Release: Signing.xcconfig
settings:
  base:
    # DEVELOPMENT_TEAM now comes from Signing.xcconfig; drop the literal here.
    TARGETED_DEVICE_FAMILY: "1"
# ... per target:
#   PRODUCT_BUNDLE_IDENTIFIER: $(BUNDLE_ID_PREFIX).app
#   PRODUCT_BUNDLE_IDENTIFIER: $(BUNDLE_ID_PREFIX).app.Share
#   PRODUCT_BUNDLE_IDENTIFIER: $(BUNDLE_ID_PREFIX).app.WebExt
#   PRODUCT_BUNDLE_IDENTIFIER: $(BUNDLE_ID_PREFIX).app.HarnessWidget
#   PRODUCT_BUNDLE_IDENTIFIER: $(BUNDLE_ID_PREFIX).tests
```

**`AttentionMirror/AttentionMirror.entitlements.template`** (committed; the
non-`.template` file is generated and git-ignored):

```xml
<key>com.apple.security.application-groups</key>
<array>
    <string>__APP_GROUP_ID__</string>
</array>
```

**`scripts/gen.sh`** — the one command devs run instead of bare `xcodegen`:

```sh
#!/usr/bin/env sh
set -eu
# Local override wins: read it first, fall back to committed ship defaults.
APP_GROUP_ID=$( { cat Signing.local.xcconfig 2>/dev/null; cat Signing.xcconfig; } \
  | grep -E '^[[:space:]]*APP_GROUP_ID[[:space:]]*=' | head -1 | sed 's/.*=[[:space:]]*//' )
# The 5 entitlements wired via CODE_SIGN_ENTITLEMENTS in project.yml:
for t in \
  AttentionMirror/AttentionMirror AttentionMirrorShare/Share \
  AttentionMirrorWebExt/WebExt AttentionMirrorWebExt/WebExtMac \
  AttentionMirrorMac/AttentionMirrorMac; do
  sed "s/__APP_GROUP_ID__/${APP_GROUP_ID}/g" "${t}.entitlements.template" > "${t}.entitlements"
done
# Bundle IDs + DEVELOPMENT_TEAM come from the xcconfig automatically. Info.plist
# carries AppGroupID = $(APP_GROUP_ID) via project.yml so Swift can read it.
xcodegen generate
```

**`AppGroup.swift`** — read from Info.plist, stay in lockstep:

```swift
enum AppGroup {
    /// Sourced from Info.plist (AppGroupID = $(APP_GROUP_ID)) so code and the
    /// entitlement can never drift, and each developer's build uses their own
    /// group without editing this file.
    static let id: String =
        Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String
        ?? "group.com.attentionmirror.app"   // fallback for tests
    // ...
}
```

**`MacExtensionMessenger.swift`** — derive from the running bundle, no literal:

```swift
// Was: static let extensionBundleId = "com.attentionmirror.app.WebExt"
// The Mac app's bundle is $(BUNDLE_ID_PREFIX).app, so the appex is that + ".WebExt".
// Tracks whichever identity built this copy — nothing to churn per developer.
static let extensionBundleId =
    (Bundle.main.bundleIdentifier ?? "com.attentionmirror.app") + ".WebExt"
```

## Risks And Open Questions

- **Radar 29984128 (automatic signing vs `$(VAR)` App Groups).** Mitigated by
  materializing the App Group as a concrete string in the entitlement (the
  `.template` + `sed` approach) rather than `$(APP_GROUP_ID)`. If we ever move
  to variable App Groups, verify on the target Xcode version first.
- **Two mechanisms (xcconfig vars + generated entitlements).** Slightly more to
  understand than one. Justified because bundle/team variables are
  automatic-signing-safe while App Groups are not — using the safe mechanism for
  each. Could collapse to "generate everything" if we prefer one path.
- **`scripts/gen.sh` becomes mandatory.** Bare `xcodegen generate` would leave
  stale/absent entitlements. Mitigate by documenting it and optionally failing
  the build if a generated entitlement is missing.
- **CFBundleURLName / URL scheme.** `attentionmirror` scheme and
  `CFBundleURLName: com.attentionmirror.app` are currently literal. The scheme
  can stay shared (harmless across two devices); the URL name can be
  parametrized later if desired — not required for signing.
- **HealthKit entitlement** on the iOS app requires the capability enabled on
  each dev's team/App ID. Automatic signing handles it, but each dev must have
  accepted the HealthKit capability once on their account.
- **Open question:** do the two devs ever need to install *each other's* build
  on the *same* device (App Group data sharing across the pair)? If yes, they'd
  need a shared team regardless — per-dev App Groups are isolated by design.
  (Ruled out here, so assumed no.)
- **The unreferenced `AttentionMirrorMacDev.entitlements`.** It's a manual
  dev-scheme override not wired in `project.yml`; leave it alone. If someone
  actually uses it, give it the same `__APP_GROUP_ID__` treatment.

## Implementation Checklist

- [x] Add `Signing.xcconfig` (committed) with the **ship defaults**
      (`3FKX973QVA` / `com.attentionmirror` / `group.com.attentionmirror.app`)
      + `#include? "Signing.local.xcconfig"`.
- [x] Add `Signing.local.xcconfig.example` (committed template, Chris fills it).
- [x] Add `Signing.local.xcconfig` and the **five** generated `*.entitlements`
      to `.gitignore`.
- [x] Convert the five referenced `*.entitlements` to `*.entitlements.template`
      with an `__APP_GROUP_ID__` placeholder; `git rm --cached` the concrete
      files.
- [x] In `project.yml`: add project-level `configFiles`, drop the literal
      `DEVELOPMENT_TEAM`, and change all five `PRODUCT_BUNDLE_IDENTIFIER` values
      to `$(BUNDLE_ID_PREFIX)`-based ones.
- [x] Add `AppGroupID: $(APP_GROUP_ID)` to each app/extension target's Info.plist
      `properties` in `project.yml`.
- [x] Write `scripts/gen.sh` (render entitlements from templates → `xcodegen
      generate`); `chmod +x`.
- [x] Update `AppGroup.swift` to read `AppGroupID` from `Bundle.main` with the
      test fallback.
- [x] Change `MacExtensionMessenger.extensionBundleId` to
      `(Bundle.main.bundleIdentifier ?? "com.attentionmirror.app") + ".WebExt"`.
- [x] Document setup in `README.md`: Ananta just runs `scripts/gen.sh`; Chris
      copies the example, fills three values, then runs `scripts/gen.sh`.
- [x] (Optional) make `gen.sh` the default `make` target / fail loudly if a
      template is missing, so nobody runs bare `xcodegen generate` by mistake.

## Validation Checklist

- [x] **Ananta:** fresh clone with **no** `Signing.local.xcconfig` →
      `scripts/gen.sh` → builds and signs under `3FKX973QVA` /
      `com.attentionmirror.*` (the release identity, unchanged).
- [ ] **Chris:** copies the example, fills his three values → `scripts/gen.sh` →
      Xcode automatic signing resolves his team, bundle IDs, and App Group with
      no manual capability fixes.
- [x] After either runs `scripts/gen.sh`, `git status` is **clean** — no
      committed file carries a personal value (entitlements are git-ignored).
- [x] **`group.com.attentionmirror.app` exists under team `3FKX973QVA`** —
      confirmed either by a clean automatic-signing build or by a one-time manual
      add in the portal (App Groups). The old blocker (`.shared`, Chris's) is
      gone from Ananta's entitlements.
- [ ] App ↔ Share ↔ WebExt IPC works on each dev's build (shared
      `UserDefaults(suiteName:)` and container resolve — i.e. `AppGroup.defaults`
      is *not* falling back to `.standard`).
- [ ] `git log -p` after a week shows no `DEVELOPMENT_TEAM` / bundle / app-group
      value flip-flops between the two authors.
- [ ] Mac target builds and the `MacExtensionMessenger` reaches the WebExt under
      the per-dev bundle prefix.
- [ ] TestFlight upload still validates for the designated release identity
      (version-string lockstep from `project.yml` is unaffected).

## References

- Apple — [Register an app group](https://developer.apple.com/help/account/identifiers/register-an-app-group/)
- Apple — [App Groups Entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.application-groups)
- Apple — [TN2311: Managing Multiple App ID Prefixes](https://developer.apple.com/library/archive/technotes/tn2311/_index.html)
- CocoaCasts — [What Are App IDs and Bundle Identifiers](https://cocoacasts.com/what-are-app-ids-and-bundle-identifiers)
- XcodeGen — [ProjectSpec](https://yonaskolb.github.io/XcodeGen/Docs/ProjectSpec.html) · [ProjectSpec.md](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md) · [env vars #713](https://github.com/yonaskolb/XcodeGen/issues/713)
- [The Unofficial Guide to xcconfig files](https://pewpewthespells.com/blog/xcconfig_guide.html) · NSHipster — [xcconfig](https://nshipster.com/xcconfig/)
- Radar — [29984128: Automatic Provisioning resolves App Groups entitlement incorrectly](https://github.com/Ashton-W/Radars/tree/master/29984128%20-%20Xcode%20Automatic%20Provisioning%20resolves%20App%20Groups%20entitlement%20incorrectly)
- In-repo: [`project.yml`](../../project.yml) · [`AttentionMirror/Web/AppGroup.swift`](../../AttentionMirror/Web/AppGroup.swift) · [`AttentionMirror/AttentionMirror.entitlements`](../../AttentionMirror/AttentionMirror.entitlements)
