# Launch Scope Simplification: Apps Only, No Corpus, A Quieter Settings

> Directive (Ananta, 2026-08-06): for launch, keep the app simple and minimal.
> No Safari extension / website support. Don't run the research corpus. In
> Settings: drop the "Journal" section, make Export debug-only, same for the
> developer stuff.
>
> **Revision 2 (Ananta, same day).** Decisions in: web and the corpus are
> *deferred*, not dead — so the cut is **UI only**, no client-file deletion
> and no server work. The Journal settings section goes and the mirror
> becomes the only door, with the journal list scoped **per mirror**
> (verified below: today the mirror's link opens the *global* list). Users
> do not get export at all; the privacy copy is reworked to promise only
> what ships, and the reworked wording is drafted in this doc.
>
> **Revision 3 (Ananta, same day).** There are no TestFlight users, so the
> stored-consent concern is moot: default-off consent is enough. The corpus
> toggle is not deleted but moved behind the developer debug gate — release
> builds have no research UI at all, debug builds keep the full opt-in flow
> working. Revision 2's kill switch, key sweep, and test inversion are all
> dropped; the corpus code path stays byte-identical.

## Problem Statement

The app currently ships three surfaces (iOS app interception, Safari web
interception, a macOS app) plus an opt-in anonymous research corpus, and its
Settings sheet exposes all of it: Sites, Safari extension setup, a Journal
section, a user-facing Export, and a research-contribution toggle inside
Diagnostics & Data. For launch we want exactly one story: **an iOS app that
intercepts app opens and mirrors your reasons back to you.** Everything else
is deferred, and the launch build, the Settings sheet, and the public
privacy copy all need to say the same, smaller thing.

The question this exploration answers: for each cut, what is the smallest
change that makes the launch surface honest — no user-visible doors into
deferred features, no privacy-policy promises the shipped binary doesn't
keep — while leaving the deferred code parked in place for later?

## Executive Summary

Everything is a *park*, executed at the UI surface; nothing is purged:

1. **Web / Safari — don't ship it, don't show it.** Stop embedding the two
   iOS app extensions (`AttentionMirrorShare`, `AttentionMirrorWebExt`) in
   `project.yml` — the share-sheet entry and the Safari extension listing
   are user-visible surface, and un-embedding is the two-line UI-level cut
   that removes both. Delete the Sites and Safari-setup rows from Settings,
   and (small, defensive) the `webTarget` deep-link branch, the one
   remaining way a user could reach a web screen. All source, `WebTarget`,
   `Surface.safariExt`, the schema, and the Mac target stay exactly as they
   are. `WebTarget` is in the live SwiftData `SchemaV2`
   (`SchemaHistory.swift:181`), so a real deletion would be a migration
   event (`SchemaV3` + plan stage, ~30 files) — explicitly out of scope
   while web is deferred rather than dead.

2. **Corpus — one `#if DEBUG` around the toggle.** Wrap the Research
   section and its disclosure sheet (`DiagnosticsView.swift:74-88`,
   `:196-284`) in `#if DEBUG`. Release builds have no research UI, and
   since consent defaults off (`TelemetryConsent.swift:24`) and no
   existing install carries a stored opt-in (there are no TestFlight
   users), no release build can ever pass the consent guard — the upload
   call at the weekly-review close stays exactly where it is as a
   permanent no-op. Debug builds keep the complete opt-in flow working end
   to end, the best possible parking spot for a deferred feature: nothing
   deleted, nothing swept, every test untouched. The server is untouched
   too — retiring or reviving it is a later conversation with Chris.

3. **Settings — three trims, one verified fix.** (a) Delete the Journal
   section; the mirror becomes the only door. Verified: the mirror's "See
   all journal entries" link (`MirrorView.swift:297-306`) currently opens
   the **global** `JournalsListView` — every app's words. Per Ananta's
   call it becomes per-mirror: `JournalsListView` gains an optional
   `target` folded into its existing manual `FetchDescriptor` (it already
   avoids `@Query` for the nested-observer hang, so the change is one
   predicate). (b) Export is removed for users — `#if DEBUG` around the
   row, plus the reworked privacy copy drafted below. (c) The Developer
   section is **already** `#if DEBUG` (`SettingsView.swift:127-136`) —
   nothing to do.

Net result: the release Settings sheet shrinks to **Mirrors (Apps) · Pause ·
Privacy (Face ID lock + Diagnostics & Data)**, each mirror shows only its
own journal, the privacy policy describes only what the shipped binary
does, and the only thing that ever leaves the device is the paid
weekly-review call the user already sees disclosed.

## Current State In The Repository

### The web surface (what "don't support Safari / sites" touches)

There is no checked-in `project.pbxproj` — the project is generated by
XcodeGen from `project.yml` via `scripts/gen.sh` (`.gitignore:12`). All
target wiring lives in `project.yml`:

| Target | Type | Purpose | Web-only? |
|---|---|---|---|
| `AttentionMirror` (`project.yml:58`) | iOS app | embeds both appexes at `:69-72` | mixed |
| `AttentionMirrorShare` (`:211`) | iOS appex | share-sheet "track this site" capture; activation rule is web-URLs-only (`:243`) | 100% |
| `AttentionMirrorWebExt` (`:245`) | iOS appex | the Safari extension (interstitial + rules sync) | 100% |
| `AttentionMirrorMac` (`:293`) | macOS app | embeds `AttentionMirrorWebExtMac` at `:299-300` | mixed |
| `AttentionMirrorWebExtMac` (`:348`) | macOS appex | same JS, Mac-signed | 100% |

Shared plumbing is `AttentionMirror/Web/` (9 files) compiled into up to four
targets, plus `Reflection/WebReflectionView.swift`,
`Targets/TrackedSitesView.swift`, `Help/SafariSetupView.swift`. The
extension talks to the app through App Group `UserDefaults` keys
(`web.rules`, `web.passes`/`web.bounces`, `web.captureInbox`), interpreted
by `WebBridgeCore.swift`; the hand-off into the app is a deep link,
`attentionmirror://reflect?webTarget=<uuid>` (`App/DeepLinkRouter.swift:19-36`).

```mermaid
flowchart LR
    subgraph Ships["iOS Safari (currently ships)"]
        CJS[content.js interstitial]
        SH[SafariWebExtensionHandler]
    end
    subgraph AG["App Group UserDefaults"]
        R[web.rules]
        P[web.passes / bounces]
        CI[web.captureInbox]
    end
    subgraph App["iOS app"]
        WBC[WebBridgeCore.handle]
        WI[WebIngest.run]
        SD[(SwiftData: WebTarget, Reach.webTarget)]
        WRV[WebReflectionView]
    end
    CJS -->|sendNativeMessage| SH --> WBC
    WBC <--> R & P & CI
    CI --> WI --> SD
    CJS -->|"attentionmirror://reflect?webTarget="| WRV --> SD
```

Data model depth — the reason "delete it all" is not on the table while web
is merely deferred:

- `WebTarget` is in `SchemaV2.models` (`Model/SchemaHistory.swift:181`) and
  `Reach.webTarget` is a stored relationship (`Model/Reach.swift:27`).
  Per the 0054 discipline (and `SchemaHistory.swift`'s own header), any
  model change needs a new `VersionedSchema` plus a `MirrorMigrationPlan`
  stage, or existing stores crash instead of migrating.
- `Surface.safariExt` (`Reach.swift:66`) is matched exhaustively in
  `Core/ReflectionsExport.swift:85`; nine test files construct
  `Schema([Target.self, Reach.self, WebTarget.self])` directly.
- Web reaches are already excluded from the corpus
  (`Core/ResearchPayload.swift:357`) and were never time-measured (0054
  deleted `WebVisit`).

The Mac app is the *heaviest* web consumer (it additionally hosts a
Chromium WebSocket bridge, `AttentionMirrorMac/LocalBridgeServer.swift`),
but its own app interception is independent of web.

**Corrected in review:** the claim that the Mac was out of scope and "the park
touches neither" was wrong, and wrong in a way that shipped a broken screen.
`AttentionMirrorMac` compiles *all* of `AttentionMirror/` (`project.yml`
`sources`), so the Swift half of the park — the deleted `?webTarget=` branch in
`DeepLinkRouter`, the removed Sites and Safari-setup rows in `SettingsView` —
applied to macOS whether or not it was meant to, while the Mac target went on
embedding `AttentionMirrorWebExtMac`. A Mac user would have got a Safari
interstitial whose Reflect button activated the app and then did nothing, and
no screen anywhere to add a site. The Mac embed is now commented out too: the
park is both platforms. Nothing shares code across platforms without sharing
its consequences.

### The corpus (what "don't run the corpus" touches)

Client side, the corpus is three files plus one call site:

- `Core/ResearchPayload.swift` (409 lines) — `AppCode`/`CategoryCode`
  vocabularies and the `ResearchPayload` builder (`schema: 4` at `:281` —
  note `CLAUDE.md:42` still says wire schema 2; drift).
- `Core/ResearchContribution.swift` (121 lines) — the uploader; posts to
  `{CorpusBaseURL}/v1/contribute`, default host
  `attention-mirror-corpus.up.railway.app` (`:40`); week latch in
  `UserDefaults` key `research.contributedWeeks`.
- The consent surface: `TelemetryScope.research`
  (`Core/TelemetryConsent.swift:20`, `defaultsOn == false` at `:24`), the
  Research section in `Help/DiagnosticsView.swift:74-88`, and
  `ResearchDisclosureView` (`DiagnosticsView.swift:196-284`).
- The single trigger: `WeeklyReviewCoordinator.swift:121-122` calls
  `contributeIfConsented` (defined `:449-467`, consent guard `:455`) after
  a weekly review closes. There is no corpus background task of its own.

```mermaid
flowchart TD
    GID["generateIfDue (weekly review close)"] -->|":121-122 — stays"| CIC["contributeIfConsented :449"]
    CIC -->|"guard consent.isEnabled(.research)<br/>default OFF, no release UI can flip it"| RC["ResearchContribution.submitIfConsented"]
    RC -->|"POST /v1/contribute"| SRV["server — untouched, dormant"]
    TOG["DiagnosticsView Research toggle :74-88<br/>wrapped in #if DEBUG"] -.->|only opt-in path, debug builds only| CIC
    style RC stroke-dasharray: 5 5
    style SRV stroke-dasharray: 5 5
```

Server side, the corpus and the paid entitlement desk are one Hono app, one
Railway service, one Postgres (`server/README.md:1-10`), but ownership is
clean: the corpus is `server/src/corpus.ts`, the `/v1/contribute` route
(`index.ts:358-393` plus lines 16, 44, 47-49, 492-493, 510-511), tables
`contributions`/`cells`, the two publish views, and the `am_corpus` role.
Nothing in the paid path reads any of it — which is also why leaving it
deployed and dormant is safe.

Consent copy that must stay in lockstep (rule in `CLAUDE.md:40-50`):
`site/src/pages/privacy.md` §3 (lines 56-107, plus `:141`, `:165`, `:181`),
`ResearchDisclosureView`, `docs/RESEARCH_METHODOLOGY.md` — and the
secondary echoes: `site/src/components/Faq.tsx:14`,
`site/src/components/Principles.astro:6`, `server/README.md`,
`AttentionMirror/PrivacyInfo.xcprivacy:17-23,56-67`, the Settings Privacy
footer (`SettingsView.swift:119`). Onboarding deliberately never mentions
the corpus (`OnboardingFlow.swift:227-235`), so no onboarding change is
needed.

### The Settings sheet (what the trims touch)

One file: `AttentionMirror/Settings/SettingsView.swift` (158 lines),
presented from the home-screen gear (`Targets/TargetsListView.swift:77-80`).
Render order today:

| Section | Lines | Rows | Launch fate |
|---|---|---|---|
| Mirrors | 24-38 | Apps · **Sites** · **Safari extension setup** | keep Apps; the two web rows go with the web park |
| Pause | 41-57 | pause/resume | keep |
| **Journal** | 59-63 | "Your journal entries" → `JournalsListView` | **delete** |
| Privacy | 68-120 | Face ID lock toggle · Diagnostics & Data · **Export your reflections** | keep; Export → `#if DEBUG` |
| version footer | 122-125 | prototype v0 | keep (update label) |
| Developer | 127-136 | Review Lab · Pilot Desk | **already `#if DEBUG`** — no change |

### The journal, verified (Revision 2)

Ananta asked whether the mirror shows only that mirror's entries. **It does
not, today** — the two layers differ:

- The "Why you reach for X" card is per-target: `recentWords`
  (`MirrorView.swift:120`) is the last three of *that target's* reaches
  with words.
- The card's "See all journal entries" link (`MirrorView.swift:297-306`)
  pushes `JournalsListView()` with no argument, and that view fetches
  **every** reach carrying words, all apps and old web reaches alike
  (`JournalsListView.swift:74-77`:
  `#Predicate { $0.reflection != nil }`, newest first).

The fix is small and safe. `JournalsListView` deliberately uses a manual
one-shot `FetchDescriptor` instead of `@Query` — its own doc comment
(`JournalsListView.swift:8-11`) records the nested-`@Query` navigation hang
(0037) that makes the pushed-from-mirror case dangerous — so scoping is one
optional parameter folded into the existing predicate, no new observer, no
new hazard. `Target.id` is a plain unique `UUID` (`Target.swift:7`), which
`#Predicate` compares happily through the optional relationship.

Consequences worth naming:

- With the Settings row deleted and the list scoped, **there is no global
  journal view in release at all.** Each mirror shows its own words; words
  attached to old *web* reaches (which have `webTarget`, not `target`, and
  no mirror screen) become unreachable in UI. They stay in the store and in
  the debug export. Consistent with parking web; noted as a data-visibility
  regression for TestFlight users below.
- The link only renders when the card renders, i.e. when the target has at
  least one reflection with words (`MirrorView.swift:278`) — exactly when
  the scoped list is non-empty. The empty-state copy in
  `JournalsListView.swift:53-55` becomes dead-in-practice for the scoped
  path but harmless.
- Swipe-to-delete (clear words, keep the reach — `JournalsListView.swift:90-98`)
  is unaffected.

Other facts that shape the trims:

- **Export is a promise, not just a row.** `site/src/pages/privacy.md:16`
  ("Your reflections stay on your phone unless **you** export them") and
  `:172` frame export as the user's escape hatch; the Privacy footer
  (`SettingsView.swift:119`) and the `AppLock` doc comment
  (`Core/AppLock.swift:6-8`) both name it. The implementation is small:
  button `:103-115`, share sheet `:144-150`, `@State` `:12`, backed by
  `Core/ReflectionsExport.swift` (no tests reference it;
  `LegacyCleanup.swift:26` calls its `cleanup()` unconditionally at launch,
  so the file stays compiled in release).
- **Export is AppLock's fourth consumer** (`SettingsView.swift:107-110`).
  DEBUG-gating it means the release build's lock covers mirrors, journal,
  and weekly review — the footer and `AppLock.swift:6-8` wording must
  shrink to match.
- `SettingsView.swift:3-4`'s doc comment is already stale (promises a
  "replay the intro" help row that does not exist) — fix in passing.
- No deep links point into any Settings subsection, and onboarding copy
  references only "Settings → Diagnostics & Data"
  (`OnboardingFlow.swift:233`), which stays.

## External Research

- **Not embedding is the standard way to cut an extension from a build.**
  Removing an appex from the app target's dependencies/embed phases (what
  [Apple's forums](https://developer.apple.com/forums/thread/116374) and
  tools like [configure_extensions](https://github.com/radex/configure_extensions)
  automate for `.pbxproj` projects) ships an app without the extension while
  keeping the target buildable. Because this repo generates its project
  from `project.yml`, the same cut is a two-line declarative edit — cleaner
  than any of the prior art, and trivially reversible.
- **`#if DEBUG` is the right gate for developer-facing rows**, per common
  Swift practice ([conditional compilation](https://medium.com/@ipak.tulane/conditional-compilation-in-swift-with-if-debug-056a460ca686),
  [debug/release configurations](https://medium.com/geekculture/what-are-debug-and-release-modes-in-xcode-how-to-check-app-is-running-in-debug-mode-8dadad6a3428)).
  The repo already uses three `#if DEBUG` shapes; the export gate follows
  the inline shape the Developer section already uses twenty lines below
  it. TestFlight builds are Release, so debug rows disappear from
  TestFlight too.
- **Data-portability expectations.** GDPR-style portability norms treat
  "you can take your words out" as a real promise. Cutting user-facing
  export is defensible for a v1 with fully local data — there is no
  account, we hold nothing, and there is nothing to close — but the policy
  must stop *claiming* the export exists, which is exactly the rework
  drafted below. If review feedback or a user request pushes back,
  un-gating is a two-line revert.

## Key Findings

1. **The Developer ask is already done.** `SettingsView.swift:127-136` is
   inside `#if DEBUG`, and both destinations (`ModelLabView`,
   `PilotDeskView`) are whole-file DEBUG-guarded. Zero work.
2. **Default-off plus no opt-in UI equals off.** The research stream
   defaults off (`TelemetryConsent.swift:24`) and consent persists in
   `UserDefaults` — which would matter if any existing install carried an
   opt-in, but none do (no TestFlight users). With the toggle behind
   `#if DEBUG`, nothing in a release build can ever set
   `telemetry.research`, so the untouched upload guard
   (`WeeklyReviewCoordinator.swift:455`) is a permanent no-op in release.
3. **The mirror's journal link is global today** (`MirrorView.swift:297-306`
   → unscoped fetch at `JournalsListView.swift:74-77`); the per-target part
   is only the three-quote preview card. Scoping is one optional parameter
   because the view already uses a manual `FetchDescriptor` (the 0037
   nested-`@Query` hang made it so).
4. **`WebTarget` is schema-bound; the corpus is not.** The corpus payload is
   computed from `Reach` rows at send time, so even full deletion would
   touch no stored model — while web deletion would bump the SwiftData
   schema. Under Revision 2 both are parked anyway; this asymmetry is why
   the *future* purge costs differ so much.
5. **The share extension is 100% web** and its activation rule only fires on
   web URLs (`project.yml:243`) — its share-sheet entry is the most visible
   thing the park removes, which is why un-embedding counts as a UI cut.
6. **Export has no tests and two call sites**; the real cost of gating it is
   copy, not code.
7. **Known drift to fix while we're in there:** `CLAUDE.md:42` says wire
   "schema 2", code says 4; `SettingsView.swift:3-4` promises a help row
   that doesn't exist.

## Options And Tradeoffs

### Web / Safari

| | A. Hide in-app rows only | B. Park: un-embed + remove entry points (chosen) | C. Full purge |
|---|---|---|---|
| What ships | appexes still in the binary; share-sheet entry + Safari extension still visible | nothing web-shaped ships | nothing, and code/model gone |
| Edits | 2 Settings rows | 2 `project.yml` lines, 2 Settings rows, 1 deep-link branch | ~30 files, `SchemaV3` + migration stage, 9 test files, Mac surgery |
| Schema | untouched | untouched | new `SchemaV3`; every existing store must migrate |
| Honesty | poor — users can still reach features whose app UI is gone | good | best |
| Fits "deferred, UI only" | no (leaves user-visible surface) | **yes** | no (deletes code) |

A is not actually UI-only in effect: an embedded share extension keeps
"Track in Attention Mirror" in every share sheet, and Safari keeps listing
the extension — both are user-visible doors into a feature with no
management UI left. B is the faithful reading of "UI only": the *user
surface* goes (including the two embeds that project it outside the app),
the *code* stays. C stays documented here only as the future purge path if
web is ever declared dead; then the no-remnants policy applies and it gets
its own exploration.

Within B, the `DeepLinkRouter` web branch (`:19-36`) is the one code edit
beyond rows and embeds: without it, a crafted
`attentionmirror://reflect?webTarget=` link could still open a web
reflection screen. Everything else — `AttentionMirror/Web/`, the two
`WebIngest.run()` bootstrap calls (no-ops with an empty inbox), the DEBUG
preview args, `WebTrackingTests`/`WebContractTests` — stays untouched and
green.

### Corpus

| | A. `#if DEBUG` the toggle (chosen) | B. Delete the Research UI + kill switch | C. Delete client code |
|---|---|---|---|
| Edits | one `#if DEBUG` pair around the Section, one around the disclosure wiring | Section + sheet deleted; call deleted; keys swept | + delete 3 client files, consent case, corpus test halves |
| Release behavior | no research UI; consent can never turn on; upload guard a permanent no-op | same | same |
| Debug behavior | full opt-in flow still works end to end | gone | gone |
| Test churn | none | close-out integration test inverted | large (`TelemetryTests` surgery) |
| Re-enable cost | delete two lines | restore from git | restore from git + copy re-review |
| Fits "deferred, UI only" | **yes, best** | yes | no |

A is Revision 3's call, and it collapses Revision 2's machinery: with no
TestFlight users there is no stored opt-in to neutralize, so the kill
switch, the `LegacyCleanup` key sweep, and the inverted close-out test all
evaporate. The upload path stays byte-identical — `generateIfDue` still
calls `contributeIfConsented`, whose consent guard
(`WeeklyReviewCoordinator.swift:455`) can never pass in a release build
because nothing in a release build can set `telemetry.research`. Debug
builds keep the whole flow — toggle, disclosure, payload, POST — alive,
tested, and invisible. Mark the park with a short comment pointing here so
the next 0054-style audit doesn't reap it by mistake.

The server stays fully untouched — no route removal, no
`0007_drop_corpus.sql`, no alias retirement. All of that moves to the
future revive-or-retire conversation with Chris.

One relocation still needed: `ResearchDisclosureView`'s last group ("About
the weekly review key", `DiagnosticsView.swift:~268-272`) documents the
**pilot/entitlement** id — a flow that ships — so it moves out of the now
DEBUG-gated sheet into the release-visible Diagnostics screen.

### Settings trims

- **Journal**: delete the section (`SettingsView.swift:59-63`) *and* scope
  the list. `JournalsListView` gains `var target: Target?`; when set, the
  fetch predicate becomes
  `$0.reflection != nil && $0.target?.id == targetId`. `MirrorView` passes
  its target. The unscoped mode survives only for a possible future global
  entry point (and costs nothing).
- **Export**: `#if DEBUG` around the button (`:103-115`), the share sheet
  (`:144-150`), and the `@State` (`:12`). `ReflectionsExport.swift` stays
  compiled in release because `LegacyCleanup.swift:26` calls `cleanup()`
  unconditionally (correct: it deletes any stale export file from a
  previous debug build).
- **Developer**: already gated; verified no-op.

## Recommendation

Land it as **one client PR** and **one site/docs copy PR** (which can ride
together). No server PR — the server is explicitly out of scope for launch.

```mermaid
flowchart TD
    subgraph PR1["PR 1 — client (launch-blocking)"]
        W1["project.yml: comment out the two iOS embeds"]
        W2["SettingsView: drop Sites, Safari setup, Journal sections"]
        W3["DeepLinkRouter: drop webTarget branch"]
        J1["JournalsListView: optional target scope;<br/>MirrorView passes its target"]
        C1["DiagnosticsView: #if DEBUG around the Research<br/>section + disclosure sheet"]
        C2["Relocate the weekly-review-key note to the<br/>release-visible part of Diagnostics"]
        E1["#if DEBUG around Export row/sheet/state"]
        E2["Footer + AppLock comment rewrites"]
    end
    subgraph PR2["PR 2 — copy (rides with PR 1)"]
        S1["privacy.md: three-things intro becomes two;<br/>§3 replaced with a not-in-this-release note;<br/>export + website lines reworked"]
        S2["FeatureGrid: remove the Websites-too tile"]
        S3["Faq.tsx / Principles.astro research mentions"]
        S4["README + CLAUDE.md notes; RESEARCH_METHODOLOGY banner"]
    end
    PR1 --> PR2
```

Explicitly deferred, each with a named trigger:

- **Web purge (`SchemaV3`)** — only if web is declared dead rather than
  deferred; gets its own exploration.
- **Corpus client/server removal or revival** — with Chris, when the
  research program's fate is decided.
- **Mac target pruning** — out of launch scope, except for the one edge the
  review forced: its `AttentionMirrorWebExtMac` embed is commented out, because
  the Mac shares the app's Swift and could not keep a working web surface once
  the router and Settings rows went. `MacApp`'s rules publisher and the menu
  bar's "Copy browser pairing code" are now dormant in the same way the iOS web
  code is: compiled, reachable by no user. Pruning them is a later pass.
- **User-facing export's return** — when (if) it comes back, restore the
  privacy.md promise in the same PR.

## Example Code

The web park, in `project.yml` (the iOS app target's dependencies):

```yaml
    dependencies:
      # Launch scope (0066): web interception is parked, not dead. The Share
      # and Safari-extension targets still build; the shipping app embeds
      # neither. Restore these two edges to un-park.
      # - target: AttentionMirrorShare
      #   embed: true
      # - target: AttentionMirrorWebExt
      #   embed: true
```

The per-mirror journal (the only functional change in the set):

```swift
struct JournalsListView: View {
    /// When set, only this app's entries (0066: the mirror is the only door,
    /// and each mirror shows its own journal). Nil keeps the global list for
    /// a possible future entry point; nothing passes nil in release today.
    var target: Target? = nil
    ...
    private func reload() {
        var desc: FetchDescriptor<Reach>
        if let targetId = target?.id {
            desc = FetchDescriptor<Reach>(
                predicate: #Predicate { $0.reflection != nil && $0.target?.id == targetId },
                sortBy: [SortDescriptor(\.at, order: .reverse)])
        } else {
            desc = FetchDescriptor<Reach>(
                predicate: #Predicate { $0.reflection != nil },
                sortBy: [SortDescriptor(\.at, order: .reverse)])
        }
        entries = (try? ctx.fetch(desc)) ?? []
        loaded = true
    }
}

// MirrorView.swift:298 —
NavigationLink {
    JournalsListView(target: target)
} label: { ... }
```

The corpus gate, in `DiagnosticsView` (same shape as the Developer
section):

```swift
            #if DEBUG
                Section {
                    toggle(.research)
                    // "What exactly gets sent?" + "Stop contributing"
                    // (DiagnosticsView.swift:74-88, unchanged inside)
                }
            #endif
```

`WeeklyReviewCoordinator` is untouched: the close still calls
`contributeIfConsented`, whose consent guard (`:455`) can never pass in a
release build.

The reworked Privacy-section footer (no em dashes in app copy):

```swift
Text("Your reaches, reasons and times are stored on this device. Locking puts your mirrors, journal, and weekly review behind \(BiometricLock.uiName). Crash reports and usage counts are on, and you can turn them off below. When the AI writes your weekly review, that week's reasons go to the AI provider.")
```

### The reworked privacy copy (site/src/pages/privacy.md)

Intro (`:10-25`) — the export clause and the website mention go, and "three
separate things" becomes two:

> Attention Mirror stores everything you log — the apps you reflect on, the
> reasons you give in your own words, and your journal entries — **only on
> your device**. There is no account. **We never receive what you reflect
> on**: not your typed or spoken reasons, not your journal transcripts.
> Your reflections stay on your phone, with one exception we spell out
> below: when the AI writes your weekly review, that week's reasons go to
> the AI provider. Nothing else sends them anywhere.
>
> …
>
> What the app *does* send is described below. There are two separate
> things, each with its own switch in **Settings → Diagnostics & Data**.
> Neither ever includes a word you wrote.

§3 (`:56-107`) — replaced wholesale:

> ### 3. Research contributions — not in this release
>
> Earlier test builds offered an optional, anonymous weekly research tally.
> This release does not: there is no research switch, and the app sends no
> research data of any kind. If a future update brings it back, it will be
> off by default and opt-in only, and this policy will describe the exact
> payload before the switch exists.

Server section (`:141-143`) — the "receives the anonymous weekly tally"
bullet is deleted. Pilot-key section (`:165`) — "it is **never** sent with
the anonymous research tally, so the …" reduces to the plain
cannot-be-joined promise without the tally reference. Weekly-review section
(`:171-172`) — "That is the one time your own words leave your device
without you exporting them." becomes "That is the one time your own words
leave your device."

## Risks And Open Questions

- **The no-users assumption is load-bearing.** "Default-off is enough"
  holds because no existing install carries a research opt-in. If a build
  with the visible toggle ever did go to outside testers, revisit: a
  stored `telemetry.research = true` would make the untouched upload path
  live again. A debug build on Ananta's own device with the toggle on has
  the same property — worth knowing, not worth guarding.
- **Old words become less visible.** With no global journal anywhere in
  release, words on old *web* reaches (no mirror screen) are unreachable in
  UI, and each mirror shows only its own entries. Data is intact in the
  store and the debug export. Worth one sentence in TestFlight build notes.
- **No user export vs data portability.** We now hold the position "your
  data never leaves your phone, and the app gives you no bulk way to take
  it off either." Defensible (no account, we store nothing), and the
  reworked copy no longer promises otherwise — but if App Review or users
  push back, un-gating the row is a two-line revert plus restoring two
  sentences of copy.
- **`PrivacyInfo.xcprivacy`.** The Analytics purpose declaration
  (`:17-23,56-67`) was attributed to the research tally, but TelemetryDeck
  usage counts (stream 2, still shipping) may independently require a
  Product Interaction declaration. Verify against TelemetryDeck's manifest
  guidance; change only what the tally alone justified, or leave as-is —
  over-declaring is safe, under-declaring is not.
- **Dormant code vs the 0054 culture.** ~600 lines of corpus client code
  and the whole web plumbing stay compiled with no user surface. Mitigated
  by park comments pointing at this doc and by their tests staying green;
  the alternative (deletion) was explicitly declined as "deferred, UI
  only". A future audit should treat "parked per 0066" as protected.
- **The `#Predicate` on an optional relationship** (`$0.target?.id ==
  targetId`) is the one piece of new query surface — SwiftData compiles
  this shape, but verify on device with a store that has web reaches (nil
  `target`) mixed in, since predicate translation over optionals has bitten
  before (0037's hang was the reason this view is fetch-based at all).
- **Version footer** still says "prototype v0" (`SettingsView.swift:122-125`)
  — launch should show the real marketing version; small, but this PR
  touches the file.

## Implementation Checklist

### PR 1a — park web (UI only)

- [x] `project.yml`: comment out the `AttentionMirrorShare` and
      `AttentionMirrorWebExt` embed edges under the iOS app target
      (`:69-72`) with a pointer to this doc; leave all five targets defined
      so `gen.sh`, Mac CI, and the appex build jobs stay untouched.
- [x] `Settings/SettingsView.swift:28-33`: delete the Sites and Safari
      extension setup rows; reword the Mirrors section footer if it
      mentions sites.
- [x] `App/DeepLinkRouter.swift:19-36`: delete the `webTarget` branch.
- [x] Everything else web stays exactly as-is (`AttentionMirror/Web/`,
      `WebReflectionView`, `TrackedSitesView`, `SafariSetupView`,
      `Surface.safariExt`, `WebTarget`, both `WebIngest.run()` calls, the
      DEBUG preview args, `WebTrackingTests`, `WebContractTests`).

### PR 1b — debug-gate the corpus toggle

- [x] `Help/DiagnosticsView.swift`: wrap the Research section (`:74-88`)
      and the disclosure-sheet wiring (`:163`, `:196-284`) in `#if DEBUG`.
      The shared `toggle(_:)` helper (`:171-186`) stays as-is — streams
      1-2 use it.
- [x] `Help/DiagnosticsView.swift`: move the "About the weekly review key"
      group (`:~268-272`) out of the DEBUG-gated disclosure into the
      release-visible screen — it documents the pilot/entitlement id,
      which ships.
- [x] Park comments on `Core/ResearchPayload.swift` and
      `Core/ResearchContribution.swift` headers ("parked per 0066; the
      opt-in UI is DEBUG-only, so release never sends") so a future
      dead-code audit doesn't reap them blind.
- [x] Everything else corpus stays byte-identical: the
      `contributeIfConsented` call and method, `TelemetryScope.research`,
      `LegacyCleanup`, `FailureLog.contributeFailed`, `UsageAnalytics`
      events, `CORPUS_BASE_URL` wiring, every test, the entire server.

### PR 1c — settings trims + per-mirror journal

- [x] `SettingsView.swift:59-63`: delete the Journal section.
- [x] `Journal/JournalsListView.swift`: add `var target: Target? = nil`;
      scope the fetch predicate when set; update the type doc comment.
- [x] `Mirror/MirrorView.swift:297-306`: pass the target
      (`JournalsListView(target: target)`); consider relabeling the link
      "See all entries" since it is now per-app.
- [x] `SettingsView.swift`: wrap the export button (`:103-115`), sheet
      (`:144-150`), and `exportItem` state (`:12`) in `#if DEBUG`.
- [x] `SettingsView.swift:119`: the Privacy footer. *(Done differently: the
      2026-08-07 copy pass deleted it outright rather than reworking it. The
      data-flow sentence, including the AI-review disclosure, moved to the top
      of `DiagnosticsView` — the screen it is about. The reworked copy drafted
      in this doc's Example Code section was superseded and never shipped.)*
- [x] `Core/AppLock.swift:6-8`: drop "Export data" from the doc comment.
- [x] `SettingsView.swift:3-4`: fix the stale doc comment (no journal row,
      no replay-the-intro row).
- [x] Developer section: no gating change needed (verified already
      `#if DEBUG`). *(It did change later: the 2026-08-07 pass moved the
      export into this section and reordered it — build stamp first, export
      last.)*

### PR 2 — copy sync

- [x] `site/src/pages/privacy.md`: apply the reworked copy drafted above —
      intro (`:10-25`, two things not three, no export clause, no websites
      mention), §3 replaced with the not-in-this-release note, server
      bullet (`:141-143`) deleted, pilot-key sentence (`:165`) and
      weekly-review sentence (`:171-172`) trimmed, web mention at `:90`
      goes with §3.
- [x] `site/src/components/FeatureGrid.astro:9`: remove the "Websites too"
      tile.
- [x] `site/src/components/Faq.tsx:14`, `Principles.astro:6`: remove or
      reword research mentions.
- [x] `docs/RESEARCH_METHODOLOGY.md`: add a status banner (not running in
      the launch build; kept as design record).
- [x] `README.md` (`:33-34,82,90,124,172,251,294,300`): mark web rows as
      parked-for-launch rather than deleting the docs.
- [x] `CLAUDE.md`: note web + corpus parked per 0066 (client sends nothing;
      UI removed), fix the stale "schema 2".
- [x] `.github/ISSUE_TEMPLATE/bug_report.yml:53`: leave "Safari extension"
      (old builds still file bugs) or annotate.

## Validation Checklist

- [x] `scripts/gen.sh` succeeds; iOS and Mac schemes build; full test suite
      green on both (web tests and corpus payload tests included — they
      test parked code that must stay sound).
- [x] Release-config build on device: Settings shows exactly **Mirrors**
      (Add a Mirror, Pause Attention Mirror) · **Privacy** (Require Face ID
      to view your reflections, Diagnostics & Data) · **Feedback**
      (hello@attentionmirror.app) · the version line. No footers anywhere
      on the screen; no Sites, no Safari setup, no Journal section, no
      Export row, no Developer section.
- [x] Debug build still shows the Developer section, in order: Build stamp,
      Review Lab, Pilot Desk, Export your reflections. The export share
      sheet works behind Face ID. (The export moved into Developer on
      2026-08-07; it is no longer under Privacy in any configuration.)
- [x] Share sheet on a web page no longer offers "Track in Attention
      Mirror"; Safari Settings → Extensions no longer lists the app.
- [x] `attentionmirror://reflect?webTarget=<uuid>` deep link is ignored;
      app-target reflection deep links still work.
- [x] Per-mirror journal: on a store with words in two different apps plus
      an old web reach with words, each mirror's "See all" shows only its
      own app's entries; swipe-to-delete still clears words without
      touching reach counts; Face ID gate and relock still work on the
      pushed list.
- [x] Release build: Diagnostics & Data shows only the two surviving
      toggles (crash, usage) plus the relocated weekly-review-key note; no
      research section; a week close performs no request to the corpus
      host (proxy or `FailureLog` check). Debug build: the research toggle
      and disclosure sheet still work.
- [x] Weekly review + receipt path unaffected: `/v1/key`, `/v1/receipt`,
      pilot flow all green (`DeskContractTests`, `LiveDeskCanaryTests`).
- [x] Privacy site deploy shows the reworked policy; no remaining mention
      of export, websites, or the research tally as shipping features.
- [x] User has verified on device and said go before any merge to main.

## References

- `docs/explorations/0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md` — the
  purge discipline, SchemaHistory rules, the culture the parks must answer to
- `docs/explorations/0052_[_]_ANONYMOUS_TELEMETRY_AND_THE_ATTENTION_CORPUS.md`
  — the corpus design being parked
- `docs/explorations/0037_[_]_INSIGHTS_FROM_THE_DATA_WE_ALREADY_HAVE.md` —
  the nested-`@Query` hang that shaped `JournalsListView`'s fetch
- `docs/explorations/0033_[x]_SAFARI_EXTENSION_DOMAIN_TRACKING.md`,
  `0034_[x]_MACOS_APP_AND_DESKTOP_BROWSER_INTERCEPTION.md` — the web
  surface being parked
- `docs/explorations/0044_[_]_ENTITLEMENT_SERVER_ON_RAILWAY.md`,
  `0063_[x]_THE_DELIVERY_LEDGER_A_FINISH_PING_FOR_EVERY_PAID_WEEK.md` —
  the server features that must not be disturbed
- [configure_extensions](https://github.com/radex/configure_extensions) and
  [Apple Developer Forums on removing appexes per-configuration](https://developer.apple.com/forums/thread/116374)
- [Conditional compilation in Swift with #if DEBUG](https://medium.com/@ipak.tulane/conditional-compilation-in-swift-with-if-debug-056a460ca686);
  [Debug vs Release configurations in Xcode](https://medium.com/geekculture/what-are-debug-and-release-modes-in-xcode-how-to-check-app-is-running-in-debug-mode-8dadad6a3428)
