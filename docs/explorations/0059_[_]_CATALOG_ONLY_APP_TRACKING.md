# Catalog Only App Tracking

## Problem Statement

Adding a tracked app on iOS has two doors. One is the shipped catalog: 33 apps
in [`SchemeRegistry.known`](../../AttentionMirror/Core/SchemeRegistry.swift),
each one tap, each with a verified URL scheme and an SF Symbol. The other is
[`AddTargetView`](../../AttentionMirror/Targets/AddTargetView.swift): a form
where the user types a name, guesses a URL scheme, types an SF Symbol string,
and tests the result. Ananta:

> I want to delete support for creating custom apps.

The second door is the one being closed. Not the apps that came through it:

> Let's grandfather in existing custom apps / continue to support them on
> backend.

macOS ([`MacAppPicker`](../../AttentionMirrorMac/MacAppPicker.swift)) and
tracked sites ([`TrackedSitesView`](../../AttentionMirror/Targets/TrackedSitesView.swift))
are explicitly out of scope, both being products to deal with much later.

This reverses a decision 0031 made on purpose, and it should be reversed with
its eyes open. 0031's words:

> **every** added app — listed or custom — is a choice in the action's App-field
> picker, so the list no longer gates capability.

After this change the list gates capability again. That is the trade, stated
plainly.

## Executive Summary

The deletion itself is small: one file and two call sites. The work is in what
surrounds it.

| | |
|---|---|
| **Delete** | `AddTargetView.swift` (123 lines) and its two entry points |
| **Move, don't delete** | `UsageAnalytics.send(.firstTargetAdded)` — the deleted file is its **only** call site |
| **Goes dead** | `SchemeRegistry.suggestScheme`, the whole `SelfOpen` guard, and the app's `pendingSetup` sheet-staging dance |
| **Must NOT be deleted** | `AppCode.other` and its tests — grandfathered customs still flow through the corpus and their names must still collapse |
| **Free** | Grandfathering. Every path that serves a custom target is keyed on `Target`, not on the registry. Nothing needs writing |
| **Grows** | The catalog is now the ceiling. 33 entries, 6 declared query schemes |

Recommended: do the deletion as scoped (Option A), alone, with **no replacement
surface of any kind** — no request form, no missing-app row, no tap-count event.
The ceiling is deliberately silent for now; a more comprehensive solution comes
later (Ananta, this pass). Options B through D are recorded as considered and
declined, not as deferred work.

## Current State In The Repository

Two doors, one form:

```mermaid
flowchart TD
    subgraph today["Today"]
        OB["OnboardingFlow.PickAppStep<br/>OnboardingFlow.swift:188"]
        TA["TrackedAppsView<br/>TrackedAppsView.swift:52"]
        ATV["AddTargetView<br/>name + scheme + symbol"]
        CAT["SchemeRegistry.known<br/>33 entries, one tap each"]
        T[("Target")]

        OB -->|"Add a custom app"| ATV
        TA -->|"Add a custom app"| ATV
        OB -->|"pick(entry)"| CAT
        TA -->|"open(row)"| CAT
        ATV -->|"save()"| T
        CAT --> T
    end

    ATV -.->|"sole caller"| SS["SchemeRegistry.suggestScheme"]
    ATV -.->|"sole caller"| SO["SelfOpen.mark<br/>(Test return)"]
    ATV -.->|"sole caller"| FA["UsageAnalytics<br/>.firstTargetAdded"]
```

**The form.** [`AddTargetView.swift`](../../AttentionMirror/Targets/AddTargetView.swift)
is a `Form` with three text fields, a scheme suggestion section, a "Test return"
button, a live preview row, and a `save()` that inserts the `Target` and hands
it back so the caller can route into setup. `isValid` requires only a non-empty
name (0031 relaxed the scheme to optional, 0016 asked for it).

**Entry point one.** [`TrackedAppsView.swift:52-56`](../../AttentionMirror/Targets/TrackedAppsView.swift:52)
is the "Add a custom app" row, backed by `showingAdd` (:19), `pendingSetup`
(:23), and a `.sheet` with an `onDismiss` that stages the setup sheet for the
next tick (:63-68). That staging exists solely because presenting the add sheet
and the setup sheet in one tick makes SwiftUI drop the second — a problem the
catalog path does not have, since it never presents two sheets in a row.

**Entry point two.** [`OnboardingFlow.swift:188-197`](../../AttentionMirror/Onboarding/OnboardingFlow.swift:188)
is the same row inside `PickAppStep`, backed by `showingCustom` (:160).

**Where custom targets are already grandfathered.** [`TrackedAppsView.rows`](../../AttentionMirror/Targets/TrackedAppsView.swift:119)
builds its list in two steps: every registry entry, then "custom targets not
represented by a known entry" (:134-139). That second loop is exactly the
grandfathering clause, and it already exists. It iterates all targets
regardless of `isTracked`, so an untracked custom still renders with a plus and
can be re-tracked by tapping it — `open(_:)` reuses `row.target` when present.

**Why grandfathering costs nothing else.** Nothing downstream of `Target` knows
about the registry:

```mermaid
flowchart LR
    T[("Target<br/>(any origin)")]
    T --> TS["TargetStore.tracked()"]
    TS --> TAE["TargetAppQuery.suggestedEntities<br/>Shortcuts App-field picker"]
    T --> RC["ReflectionContainer<br/>resolves by UUID"]
    T --> MS["MirrorStats / digest"]
    T --> EX["ReflectionsExport"]
    T --> AC["AppCode(displayName:)"]
    AC -->|"off-registry name"| OTHER["collapses to .other"]

    style OTHER fill:#334,color:#fff
```

[`TargetAppQuery`](../../AttentionMirror/Intents/TargetAppEntity.swift:19)
resolves from `TargetStore.shared.all()` by id and suggests from `tracked()`.
Neither consults `SchemeRegistry`. So an automation already bound to a
grandfathered custom app keeps resolving, keeps firing, and keeps minting
reaches, with no code written.

**The privacy seam that must survive.** [`AppCode`](../../AttentionMirror/Core/ResearchPayload.swift:7)
exists because a user-typed app name must never reach the corpus:

> Unknown or user-typed names collapse to `.other`. The registry is the
> allowlist; anything off it is not a value we are willing to learn.

Post-change, `.other` on iOS means "a grandfathered custom app" almost by
definition. It is tempting to read a now-unreachable-looking branch as a
remnant. It is not one — see Key Findings.

## External Research

**one sec** is the closest analogue in the market: same Shortcuts-automation
architecture, same interception-not-blocking thesis. It ships the same custom-app
form we are deleting, down to the details — the user supplies a name and a URL
scheme and taps a test button, and if nothing happens the scheme is wrong. Its
documentation treats scheme-hunting as a known support burden and publishes a
[dedicated article](https://tutorials.one-sec.app/en/articles/3378626) for apps
that register no scheme at all, whose workaround is to build a one-action
Shortcut ("Open app…") and point the custom app at
`shortcuts://run-shortcut?name=Open%20Yahoo%20Finance`. That the market leader
needed a second support article to make its first one work is evidence for
deleting the surface, not against it.

**Opal** takes the other path: pick from a curated set, no scheme knowledge
required, framed as the reason it is easier to live with than the
Shortcuts-driven tools. Comparison roundups consistently list one sec's
Shortcuts dependence as its limitation rather than its strength.

**Why we cannot silently validate a scheme.** `canOpenURL` requires the scheme
be pre-declared in `LSApplicationQueriesSchemes`, capped at **50 entries** since
iOS 15 to prevent app enumeration; one high-profile launcher app was permitted
to keep thousands of schemes but query only a handful up front. We declare
[six](../../project.yml:123). This is why 0031 built a *manual* "Test return"
button instead of validation, and it is why the form can never become
trustworthy: a typo'd scheme is indistinguishable from a correct one until the
user leaves the app and comes back.

## Key Findings

**1. `firstTargetAdded` dies unless it moves.** [`AddTargetView.swift:117`](../../AttentionMirror/Targets/AddTargetView.swift:117)
is the only call site in the codebase. Read closely, this is already a bug: the
onboarding funnel's key conversion event fires *only when the user's first app
happens to be a custom one*, which is the rare path. Neither
`TrackedAppsView.open` nor `OnboardingFlow.pick` fires it. Deleting the file
without moving the event turns a mostly-broken metric into a fully-dead one, and
the fix is the same either way.

**2. `SelfOpen` becomes unreachable in full.** `SelfOpen.mark()` has exactly one
caller: the "Test return" button. Nothing else in the app deliberately launches
another app. So [`SilentOpen.swift:35-47`](../../AttentionMirror/Core/SilentOpen.swift:35)
and its `consumeIfActive()` check at the top of `SilentOpen.record` (:16) both
become dead. This is the 0055 test in miniature — a guard with no live producer
is a remnant, and its `StampWindow(namespace: "selfOpen")` also leaves stamps in
defaults that `LegacyCleanup` should sweep.

**3. `suggestScheme` becomes unreachable.** [`SchemeRegistry.swift:88-94`](../../AttentionMirror/Core/SchemeRegistry.swift:88)
exists to solve "the hardest part of adding a custom app." With no custom app to
add, it solves nothing.

**4. `AppCode.other` is a trap for the next remnant pass.** After this change,
no iOS surface can *create* an off-registry name, so a future audit may read the
`.other` collapse and `testUnknownAndUserTypedAppNamesCollapseToOther`
([TelemetryTests.swift:90](../../AttentionMirrorTests/TelemetryTests.swift:90))
as dead. They are live: grandfathered targets persist, macOS creates
bundle-id-keyed targets with arbitrary names, and `AppCode(displayName: nil)`
handles a deleted target. The doc comment should say so explicitly so the
grep-and-delete instinct has something to read.

**5. Grandfathering requires no new code, only a decision not to purge.** The
no-remnants policy would normally say the deprecated concept takes its persisted
artifacts with it. It does not apply here: a custom target is not an artifact of
a dead *concept*, it is a user's app with the user's reflections attached.
Purging it would delete real reaches. Ananta's call is explicit, and it happens
to also be the zero-work option.

**6. The catalog becomes a hard ceiling with no pressure valve.** 33 entries,
last verified in the 0031 pass. An app that is missing, or a scheme that drifted
between app versions, is now unfixable by the user and unmeasurable by us. The
`.other` share of the corpus will slowly become the only signal that the ceiling
is binding, and it is a weak one — it cannot say *which* app.

## Options And Tradeoffs

| | Option | Cost | Ceiling | Support burden |
|---|---|---|---|---|
| **A** | Delete the form. Catalog only | ~1 day | Hard, silent | Lowest |
| **B** | A, plus a "Missing an app?" row that opens a prefilled GitHub issue | +2 hours | Hard, but audible to GitHub users only | Low, and the requests are the roadmap |
| **C** | Keep the form behind a debug or advanced gate | ~2 hours | Soft for insiders | Two code paths, one untested |
| **D** | Keep a form, drop free-text schemes, use `shortcuts://run-shortcut?name=` | ~2 days | Soft | High: a second Shortcut per app |

**A** is the literal ask and the cleanest diff. Its weakness is silence: we
learn nothing about what the ceiling excluded.

**B looks nearly free and is not.** [`BugReport`](../../AttentionMirror/Help/BugReport.swift)
already composes a prefilled GitHub issue that the user reads and submits
themselves, in their own browser, on their own account, so the app still
transmits nothing — a second entry point with a different title is a few lines.
The problem is the account. `github.com/<repo>/issues/new?…` renders the
prefilled form only for signed-in visitors; everyone else meets a sign-in wall.
That gate is defensible for the existing "Report it" button, whose users skew
technical, and it is the only contact channel `privacy.md` and `terms.md`
publish. It is not defensible for "please add TikTok Lite," where the requester
is an ordinary user who will bounce — which costs us exactly the signal B exists
to collect.

Two ways to unblock it, both bigger than "a few lines":

- **Count the tap, don't ask.** A row that fires an analytics event and says we
  add apps in updates. No account, no typing, no third party. But
  [`AnalyticsEvent`](../../AttentionMirror/Core/UsageAnalytics.swift:8) is a
  closed enum with no associated values *by design*, so it structurally cannot
  carry the app name. We would learn how often the ceiling binds, never which
  app is behind it.
- **A real form.** Either a published email address behind a `mailto:`, or a
  form on the site. Both mean choosing and monitoring a destination, and both
  mean amending `privacy.md` and `terms.md`, which currently name GitHub as the
  only way to reach us. A site form additionally puts a third party between the
  user and us, which the app's "we send nothing" posture has so far avoided.

**None of these ship.** Ananta, having seen the account gate and the two ways
around it:

> I don't want any of those. Just don't support custom for now. We will later
> create a more comprehensive solution.

So the ceiling is silent by choice. Every half-measure here buys a thin signal
at the cost of a permanent surface plus, in two of three cases, an amendment to
the published Contact copy. Better to carry the blindness openly for a release
than to spend a row and a privacy-policy edit on a signal that cannot name an
app.

**C** contradicts the point. A gated form is still a form to maintain, minus the
users who would have found its bugs.

**D** is the one sec workaround promoted to a feature. It removes scheme-guessing
in exchange for making every custom app a two-artifact setup (a Shortcut plus an
automation), which is more setup than the thing we are removing for being too
much setup.

```mermaid
stateDiagram-v2
    [*] --> Catalog: user wants an app
    Catalog --> Tracked: in the 33
    Catalog --> Blocked: not in the 33
    Blocked --> [*]: this branch, silent by choice
    Blocked --> Later: a comprehensive solution, unscoped
    Later --> CatalogGrows: someday
    CatalogGrows --> Tracked
```

## Superseded in part (0065)

**Ship Option A alone, with nothing in its place** stood for one release. The
request surface this doc weighed and declined — its Option B, and the "count the
tap" and "a real form" variants under it — shipped in
[0065](0065_%5B_%5D_REQUESTING_AN_APP_WE_DO_NOT_SUPPORT.md), at Ananta's
instruction.

What 0065 kept from the analysis below: the GitHub account gate is still why a
prefilled issue was not the answer, and the published Contact copy did still need
amending, though in the place this doc did not predict — `privacy.md` gained a
fourth thing the app can send rather than a new contact address.

What changed underneath the argument: [0061](0061_%5Bx%5D_RAISING_THE_CATALOG_CEILING.md)
took the catalog from 33 apps to 145 and left a ~76-app wishlist behind it. That
gives requests somewhere to land, which is what turns them from a thin signal
into a prioritisation queue.

Everything else here stands, including the deletion itself and the grandfathering
clause.

## Recommendation

**Ship Option A alone, with nothing in its place.**

The form goes: it asks users to know a URL scheme we cannot validate for them,
to type an SF Symbol name from memory, and to verify the result by leaving the
app. Every one of those is a place to fail silently, and the whole surface
exists to serve the tail of a 33-app catalog. Deleting it makes tracking an app
exactly one tap, always.

A alone leaves us blind to what the ceiling excludes, and that is accepted. The
half-measures that would restore a signal each cost a permanent surface, and the
two that work without a GitHub account also cost an amendment to the published
Contact copy. None is worth it for a signal that, in the cheapest case, cannot
even name the app. The blindness gets carried openly until the comprehensive
solution exists. Nothing here forecloses it: the row it would occupy is the one
the delete vacates, and the intent lives in a code comment there plus this doc.

Explicitly **not** doing: purging grandfathered targets, touching macOS,
touching sites, adding any replacement surface, or reducing `SchemeRegistry`
(the opposite — see the checklist's catalog item).

## Example Code

**Move the funnel event to the catalog path.** Both call sites, guarded on "no
targets yet" the same way the deleted line was:

```swift
// TrackedAppsView.open(_:) — replacing the create branch
} else {
    // First time tracking a known app: create its target.
    target = Target(displayName: row.name,
                    urlScheme: row.scheme,
                    sfSymbol: row.symbol,
                    sortOrder: targets.count)
    // 0059 — the funnel's key step, previously fired only from the deleted
    // custom-app form. Counted before the insert, and the event carries no
    // app name (see AnalyticsEvent).
    let isFirst = targets.isEmpty
    ctx.insert(target)
    if isFirst { UsageAnalytics.shared.send(.firstTargetAdded) }
}
```

**What is left of `TrackedAppsView`'s state** after the add sheet goes: no
`showingAdd`, no `pendingSetup`, no `onDismiss` staging — `setupTarget` alone,
set directly by `open(_:)`.

**The only thing left where the button was** is a comment, so the silence reads
as a decision rather than an oversight:

```swift
// 0059 — the "Add a custom app" form lived here. Tracking is the shipped
// catalog only now, which means an app we do not ship cannot be tracked and
// we get no signal about which one the user wanted. That is deliberate for
// this release: a request row (GitHub issue, mailto, site form) was weighed
// and declined, since each buys a thin signal for a permanent surface and,
// in two cases, an amendment to the published Contact copy. A more
// comprehensive answer comes later.
```

## Risks And Open Questions

- **Accepted, not deferred: we will not know which apps are missing.** No
  request form, no tap-count, no signal at all until the comprehensive solution
  lands. The risk is real and one-directional: a user whose app is not in the 33
  hits a dead end, and the only trace is a support message they may never send.
  Recorded here and in a code comment where the button was, so the next person
  finds a decision instead of a gap.
- **A grandfathered custom app with a broken scheme is now unfixable.** The
  form was the only place `urlScheme` could be edited. A user whose scheme
  drifted keeps reflecting (the reflection never needed the scheme) but loses
  auto-return permanently, with no in-app explanation. Smallest honest fix: the
  setup card ([`AppSetupView`](../../AttentionMirror/Help/AppSetupView.swift))
  says so for off-registry targets. Worth doing? Ananta's call.
- **Onboarding's step gets shorter.** `PickAppStep` becomes a pure list. Worth
  checking on device that the "Connect your first app" screen still reads as
  complete without the trailing section.
- **The catalog's schemes are unverified since 0031.** The registry's own doc
  comment warns they "can drift between app versions." With the escape hatch
  gone, a drifted scheme is now our bug rather than the user's workaround. A
  re-verification pass on device is the honest companion to this change.
- **Do we ever want the door back?** If the answer is plausibly yes, deleting
  is still right — the file is 123 lines and lives in git history. Nothing here
  is hard to resurrect.
- **`LSApplicationQueriesSchemes` still declares six schemes** while the catalog
  ships 33. Unrelated to this change and unchanged by it, but it is the same
  neglected seam and worth a look while the area is open.

## Implementation Checklist

- [x] Delete [`AttentionMirror/Targets/AddTargetView.swift`](../../AttentionMirror/Targets/AddTargetView.swift). `project.yml` globs the folder, so no project-file edit.
- [x] [`TrackedAppsView`](../../AttentionMirror/Targets/TrackedAppsView.swift): remove the "Add a custom app" section (:52-56), `showingAdd` (:19), `pendingSetup` (:21-23), and the add `.sheet` with its `onDismiss` staging (:63-68).
- [x] [`OnboardingFlow.PickAppStep`](../../AttentionMirror/Onboarding/OnboardingFlow.swift): remove the "Add a custom app" section (:187-191), `showingCustom` (:160), and the `.sheet` (:195-197).
- [x] Move `UsageAnalytics.shared.send(.firstTargetAdded)` into `TrackedAppsView.open(_:)` and `OnboardingFlow.pick(_:)`, gated on "no targets yet" in both.
- [x] Delete `SchemeRegistry.suggestScheme(forName:)` ([:87-94](../../AttentionMirror/Core/SchemeRegistry.swift:87)) and fix the enum's header comment, which still says users may enter a custom scheme.
- [x] Delete `SelfOpen` in full ([`SilentOpen.swift:32-47`](../../AttentionMirror/Core/SilentOpen.swift:32)) and its `consumeIfActive()` call at `SilentOpen.record` (:14-16).
- [x] Add the `selfOpen` `StampWindow` namespace keys to [`LegacyCleanup.run()`](../../AttentionMirror/Core/LegacyCleanup.swift) so its defaults do not linger.
- [x] Update the doc comment on `AppCode` ([`ResearchPayload.swift:19-23`](../../AttentionMirror/Core/ResearchPayload.swift:19)) to record why `.other` stays live post-0059: grandfathered targets, macOS bundle-id targets, deleted targets.
- [x] Leave the Example Code comment where the "Add a custom app" section was, recording that no replacement surface is intended for this release.
- [x] Keep `TrackedAppsView.rows` step 2 (:134-139) and comment it as the grandfathering clause, naming 0059 so it is not read as an accident.
- [x] Update `TrackedAppsView`'s header comment (:11-12), which points at `AddTargetView` for "anything else."
- [x] Update `OnboardingFlow.PickAppStep`'s header comment (:154-156), which says "pick from the known list or add a custom app."
- [x] Supersession notes: [0031](0031_%5Bx%5D_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md) items 5 and 6 (the custom-app helpers), and [0016](0016_%5B_%5D_CONFIGURABLE_TRACKED_APPS_AND_STATISTICS.md) items 5 and 6 (scheme-less apps, "Other → add").
- [ ] Re-verify the 33 catalog schemes on device, and consider growing the catalog in the same pass now that it is the ceiling.

## Validation Checklist

> **Merged 31 July 2026 with four boxes open.** Ananta tested on device — the
> custom-app UX is gone and existing custom apps still work — and chose to merge
> rather than run the rest. Outstanding: the grandfathered app's untrack/re-track
> cycle, whether its Shortcuts automation still fires and mints a `Reach`, whether
> it still appears in the action's App-field picker, and whether its reflections
> still reach the mirror, review, and export. All four are grandfathering checks,
> which is where this change's risk lives; none is blocked by anything in the code.

- [x] No *code* reference to `AddTargetView`, `suggestScheme`, or `SelfOpen` survives. `grep -rn "AddTargetView\|suggestScheme\|SelfOpen" --include="*.swift" .` is expected to return exactly four hits, all tombstone comments: `LegacyCleanup`'s header and its note on the swept `selfOpen.lastAny` key (whose name contains the string, so this can never grep clean), `SilentOpen`'s note where the guard was, and `PauseTests`' note where its test was. Any hit that is not a comment is a miss.
- [x] The full suite passes, including `ResearchVocabularyTests` and `TelemetryTests`. One test does go with the change — `PauseTests.testSelfOpenIsOneShot`, which pinned the deleted one-shot window — so any *other* failure means something moved that should not have.
- [x] `testUnknownAndUserTypedAppNamesCollapseToOther` still passes and is still justified by the updated `AppCode` comment.
- [x] `target.first_added` fires exactly once, on the first app, and not again on the second. **Not device-observable and not made so:** `TELEMETRYDECK_APP_ID` is empty in `Signing.xcconfig` with no local override, so `UsageAnalytics.send` returns before it signals *or* logs. Verified by inspection instead — both call sites read `isFirst` before the insert and send after the save, and `isFirst` is `targets.isEmpty` on an unfiltered `@Query`, matching the deleted `nextSortOrder == 0`.
- [x] Upgrade over a store containing a custom target: the app opens. Confirmed on device (`MigrationTests`' V1 to V2 path was untouched by this change).
- [ ] That grandfathered custom app still renders in "Apps you track", still shows its ✓ working status, and can be untracked and re-tracked.
- [ ] Its existing Shortcuts automation still fires and still mints a `Reach` — the App-field binding resolves by UUID, so it should be untouched.
- [ ] It still appears in the App-field picker when editing the action in Shortcuts.
- [ ] Its reflections still appear in the mirror, the weekly review, and the export.
- [x] A corpus contribution containing that app reports `.other` and no display name. Covered at unit level by `testUnknownAndUserTypedAppNamesCollapseToOther`; end-to-end would need research opt-in plus a k-anonymity-gated contribution, so it is not practically device-checkable.
- [x] No route into a custom-app form remains: onboarding, Settings → Apps you track, and the home row's add sheet all lead only to the catalog.

## References

- [0031 — Per-app automations and unique links](0031_%5Bx%5D_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md), items 5 and 6: the scheme-discovery helper and test-return button this doc removes, and the "the list no longer gates capability" claim it reverses.
- [0016 — Configurable tracked apps and statistics](0016_%5B_%5D_CONFIGURABLE_TRACKED_APPS_AND_STATISTICS.md), item 5: optional schemes, "track anyway."
- [0052 — Anonymous telemetry and the attention corpus](0052_%5B_%5D_ANONYMOUS_TELEMETRY_AND_THE_ATTENTION_CORPUS.md): why `AppCode.other` exists.
- [0054 — Dead data purge and honest names](0054_%5B_%5D_DEAD_DATA_PURGE_AND_HONEST_NAMES.md): the no-remnants policy, and why it does not extend to user data.
- [0055 — Finding remnants by method](0055_%5B_%5D_FINDING_REMNANTS_BY_METHOD.md): "no live producer" is the test that catches `SelfOpen` here.
- [one sec — Adding custom apps (iOS)](https://tutorials.one-sec.app/adding-custom-apps): the same form, shipped by the closest competitor.
- [one sec — What to do if an app does not register a URL scheme?](https://tutorials.one-sec.app/en/articles/3378626): the `shortcuts://run-shortcut` workaround (Option D).
- [Opal — Screen Time Control](https://apps.apple.com/us/app/opal-screen-time-control/id1497465230): the curated-picker alternative.
- [Explanation of canOpenURL changes in iOS 9](https://cromulentlabs.wordpress.com/2016/01/15/explanation-of-canopenurl-changes-in-ios-9/): the query-scheme cap that makes silent scheme validation impossible.
- [Best iPhone app blocker comparisons](https://www.digitalfengshuiguide.com/blog/iphone-app-blocker-guide): Shortcuts dependence read as a limitation.
