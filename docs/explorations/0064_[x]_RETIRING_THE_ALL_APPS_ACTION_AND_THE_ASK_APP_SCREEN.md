# Retiring The All-Apps Action And The Ask-App Screen

## Problem Statement

The app ships two Shortcuts actions: **"Reflect Before Opening (Per App)"**
(`ReflectBeforeOpeningIntent`, 0001/0013/0031) and **"Reflect Before Opening
(All Apps)"** (`ReflectAllAppsIntent`, 0031). The all-apps action exists so one
automation can cover many apps; the price is that the reflection cannot know
which app fired it, so it opens with a disambiguation screen (`AskAppView`,
"Which app did you open?") before the actual reflection can start.

Ananta wants to stop supporting the all-apps action and delete the
disambiguation screen. Backward compatibility explicitly does not matter:
there are no users, only the two development devices. This exploration maps
everything the all-apps action touches, thinks through the second-order
implications (the surface vocabulary, target-less reaches, the shared
any-window, the store schema, the tests, the copy), and lays out the removal.

## Executive Summary

Remove it completely, and take the wins that only exist because it is gone:

1. **Delete `ReflectAllAppsIntent`, `AskAppView`, the `.askApp` routing kind,
   and `beginAskApp`.** With no users there is nothing to migrate; an
   automation on a dev device that still references the action simply stops
   working in Shortcuts and should be deleted by hand.
2. **Delete `Surface.appIntentAllApps`.** The surface vocabulary is app-level
   (stored as a raw `String`), so this is *not* a SwiftData schema change: no
   `SchemaV3`, no migration stage. Any stray historical row degrades exactly
   the way `Reach.surfaceKind` was designed to degrade (an unknown string
   reads back as `nil` kind and still counts as a reach).
3. **Target-less app reaches cease to exist by construction.** The one
   accepted trade of 0035 ("a paused all-apps open can't know which app, so
   its Reach has no target") dies with the action. `SilentOpen.record` can
   take a non-optional `targetId`, and every app reach now names its app.
4. **The per-app action sheds its disambiguator.** With only one action left,
   retitle it from "Reflect Before Opening (Per App)" to **"Reflect Before
   Opening"** (the title is safe to reword; the Swift type name, which is the
   action's persistent identity, must not change, 0055).
5. **`InterceptionGate.decideAnyApp()` loses its only caller and goes.** The
   shared any-window (`stampAny`/`shouldReflectAny`) survives with exactly one
   consumer: the incomplete-setup guard on the per-app action.
6. **Copy loses its cross-sells.** `AppSetupView` and `SetupIncompleteView`
   both advertise the all-apps action as the "prefer one automation?"
   alternative; both footers go.

Nothing in the corpus, the weekly review, or the export formats needs a
version bump: the research payload never carried `surface` and already
excluded nil-target reaches, and the reflections export renders surfaces as
strings with a graceful fallback.

## Current State In The Repository

### The action and its screen

| Piece | Where | What happens on removal |
| --- | --- | --- |
| The all-apps App Intent | `AttentionMirror/Intents/ReflectAllAppsIntent.swift` | Delete the file |
| The disambiguation screen | `AskAppView` in `AttentionMirror/Reflection/ReflectionContainer.swift:90` | Delete; also delete the `.askApp` branch at `:26`, and the `chosen`/`pick()` machinery (`:18`, `:66`) that exists only so the picked app can flow into the reflection |
| The routing kind | `PendingReflection.Kind.askApp` and `beginAskApp` in `AttentionMirror/Reflection/ReflectionRouter.swift:22-24,47` | Delete both |
| The preview affordance | `-previewAskApp` in `AttentionMirror/App/AttentionMirrorApp.swift:64,105-107` | Delete the arg and its branch |

`ReflectAllAppsIntent.perform()` is the **only** caller of
`InterceptionGate.decideAnyApp()` (`AttentionMirror/Core/InterceptionGate.swift:50`)
and the only writer of `SilentOpen.record(..., targetId: nil, ...)`
(`AttentionMirror/Core/SilentOpen.swift:13`). It is also the only producer of
`Surface.appIntentAllApps` rows (`AttentionMirror/Model/Reach.swift:65`) — both
directly (paused silent reaches, target-less) and indirectly (the surface
string is threaded through `beginAskApp` into the reflection the user finishes
after picking an app, so intercepted all-apps reaches carry it too).

### What stays, and why

- **`RetriggerGuard.stampAny`/`shouldReflectAny` and the any-window**
  (`AttentionMirror/Core/RetriggerGuard.swift:32-39`,
  `AttentionMirror/Core/StampWindow.swift:29-56`). The per-app action's
  incomplete-setup branch (`ReflectBeforeOpeningIntent.swift:73-80`) guards on
  the any-window so a re-fire of a misconfigured automation doesn't loop. That
  consumer survives, so the any-window survives — smaller, but load-bearing.
  `StampWindow.stamp`'s "also arm the any-window" behavior stays correct for
  the same reason.
- **`Reach.target` stays optional.** Web reaches (`webTarget` set, `target`
  nil) and reaches whose target was later deleted both need it. No model
  change, therefore **no new `VersionedSchema` and no migration stage** — the
  CLAUDE.md discipline is satisfied by not touching the schema at all.
- **`SetupIncompleteView`** stays: a per-app action with no App selected is
  still a real misconfiguration. Only its footer (the all-apps cross-sell at
  `ReflectionContainer.swift:176`) goes.
- **`TargetAppEntity` / `TargetAppQuery`** stay: they serve the per-app
  action's App field.
- **The corpus is untouched.** `ResearchPayload.build`
  (`AttentionMirror/Core/ResearchPayload.swift:356-358`) already excludes
  nil-target reaches, and `surface` has no field in the payload. Wire
  `schema: 4` is unaffected, so none of the three consent copies
  (`privacy.md` §3, `ResearchDisclosureView`, `RESEARCH_METHODOLOGY.md`)
  describes anything that changes here.

### Copy and docs that reference the action

| Site | Current text | Change |
| --- | --- | --- |
| `AttentionMirror/Help/AppSetupView.swift:27` | Footer: "Prefer one automation for all your apps? Use “Reflect Before Opening (All Apps)” instead…" | Delete the footer |
| `ReflectionContainer.swift:176` (`SetupIncompleteView`) | Same cross-sell as a footer | Delete the footer |
| `ReflectionContainer.swift:124` (`AskAppView` tip card) | "Set up an automation for each app individually…" | Dies with the screen |
| `ReflectBeforeOpeningIntent.swift:36` | Title "Reflect Before Opening (Per App)" | Retitle to "Reflect Before Opening" (title reword is safe; **do not** rename the type or `target`, 0055) |
| `ReflectBeforeOpeningIntent.swift:19-25` doc comment | Describes the sibling action | Rewrite |
| `AttentionMirror/Intents/PlatformContinuableIntent.swift:11` | "…and all-apps actions" | Reword |
| `InterceptionGate.swift:6` | "the four seams that intercept" | Now three seams |
| `AppSetupView.swift:22` | Names the "(Per App)" action | Follows the retitle |
| `README.md:124` | "Per-app and all-apps Shortcuts automations" | Reword |

### Tests

- `AttentionMirrorTests/StoredValueTests.swift:20` pins the raw value
  `"appIntentAllApps"`, and `:35` includes it in the counting-rule sweep. That
  file's whole point is that a vocabulary change "has to come here and be
  argued with" — this exploration is the argument. Both tests shrink by one
  surface.
- `AttentionMirrorTests/PauseTests.swift:90-119` asserts `decideAnyApp()`
  mirrors `decide(targetId:)` through the gate. The `decideAnyApp` assertions
  and the `stampAny` fixtures for them go; the per-app assertions stay.

### The flow, before and after

```mermaid
flowchart TD
    subgraph before ["Today: two actions, two flavors"]
        O[App opens] --> A{Which automation?}
        A -->|per-app| P["ReflectBeforeOpeningIntent<br/>(knows its app)"]
        A -->|all-apps| Q["ReflectAllAppsIntent<br/>(knows nothing)"]
        P --> G1{"gate.decide(targetId)"}
        Q --> G2{"gate.decideAnyApp()"}
        G1 -->|present| R[QuickReflectionView]
        G2 -->|present| ASK["AskAppView<br/>'Which app did you open?'"]
        ASK -->|pick| R
        G2 -->|paused| TL["Reach with NO target"]
        G1 -->|paused| TP[Reach with target]
    end

    style Q fill:#fdd,stroke:#c33
    style ASK fill:#fdd,stroke:#c33
    style G2 fill:#fdd,stroke:#c33
    style TL fill:#fdd,stroke:#c33
```

```mermaid
flowchart TD
    subgraph after ["After: one action, one path"]
        O[App opens] --> P["ReflectBeforeOpeningIntent<br/>'Reflect Before Opening'"]
        P -->|App set| G{"gate.decide(targetId)"}
        P -->|App unset| I["SetupIncompleteView<br/>(any-window guarded)"]
        G -->|present| R[QuickReflectionView]
        G -->|paused| TP["Reach, always with a target"]
        G -->|cooldown| S[silent, nothing recorded]
    end
```

And the routing enum, slimmed:

```mermaid
stateDiagram-v2
    state "PendingReflection.Kind (after)" as k
    [*] --> app : per-app intent / deep link / macOS
    [*] --> web : Safari extension
    [*] --> incompleteSetup : per-app intent, no App set
    note right of incompleteSetup
        askApp is gone: no pending kind
        ever needs to ask which app
    end note
```

## External Research

The identity semantics that make this deletion safe (and made renames unsafe,
0055) are inherent to App Intents: the framework has no separate identifier —
the Swift type name is the action's persistent id, and a parameter's property
name is its stored key. Deleting `ReflectAllAppsIntent` removes the action
from the Shortcuts "Add Action" gallery at the next install; an existing
automation that references it keeps existing in Shortcuts but its action shows
as unavailable and the automation errors when it fires. Apple's developer
forums confirm the general fragility of intent availability across app
updates but document no tombstoning mechanism — there is no way to ship a
"this action was retired" message *through* Shortcuts. The only clean exits
are keeping the type or deleting it; a tombstone would mean keeping the type
alive to show an in-app notice, which is more machinery than a userbase of
two dev devices justifies.

Prior art in this repo is the stronger guide: 0054's no-remnants policy
(deprecated concepts purge their artifacts, not archive them) and 0059's
precedent (the custom-app form was deleted outright once its only producer
had no consumer, taking the `SelfOpen` guard with it — see the note preserved
in `SilentOpen.swift:14-17`).

Sources: [App Intents — Apple Developer Forums](https://developer.apple.com/forums/tags/app-intents),
[App's shortcut actions not showing on iOS 18](https://developer.apple.com/forums/thread/764239).

## Key Findings

1. **This is an app-level deletion, not a data-model one.** `surface` is a
   stored `String`; `Surface` is a Swift enum over it. Removing a case
   changes no SwiftData schema, so the 0054 migration discipline (new
   `VersionedSchema` + plan stage for every model change) is satisfied
   vacuously. `MigrationTests` needs no new stage.
2. **Old rows degrade by design.** `Reach.surfaceKind` is optional exactly so
   "an old export or store may carry a string this build no longer writes,
   and that must degrade, not trap" (`Reach.swift:90-93`). A dev-device row
   with `"appIntentAllApps"`: still counts as a reach (`MirrorStats.reaches`
   filters only `manual`), renders its raw string in the export
   (`ReflectionsExport.triggerName` fallback), and is excluded from the
   corpus only if it is also target-less (which paused all-apps rows are).
   No purge sweep is needed; the no-remnants policy applies to *concept
   artifacts* (the action, the screen, the enum case, the copy), not to
   reaches, which remain honest data about a real moment.
3. **The all-apps action was the only source of target-less app reaches.**
   With it gone, `SilentOpen.record`'s `targetId` tightens to `UUID`, the
   0035 comment about the accepted trade dies, and every non-web reach names
   its app. Downstream readers that defend against nil targets on app reaches
   (`RealWeekDigest.swift:49`'s `"an app"` fallback, `ResearchPayload`'s
   exclusion (1)) keep their guards for web and deleted-target reaches, but
   the odd "reach for nothing in particular" row stops being mintable.
4. **The disambiguation screen was the product argument against the action
   all along.** 0031 already made per-app "the taught/recommended path"; the
   all-apps flavor traded setup effort for an in-the-moment question, which
   is exactly the wrong moment to ask anything (the interception should
   mirror, not quiz). Removing it makes the reflection unconditional: every
   interception lands directly on `QuickReflectionView`.
5. **One action means the disambiguating suffix is now noise.** "(Per App)"
   only ever existed to distinguish the two actions in the Shortcuts gallery.
   Retitling to "Reflect Before Opening" is free (0055: titles reword
   safely) and makes three copy sites read better.
6. **The any-window outlives its namesake.** It reads like all-apps
   machinery, but its second consumer is the incomplete-setup guard, which
   survives. Delete `decideAnyApp()` (sole caller gone), keep
   `stampAny`/`shouldReflectAny`, and reword `StampWindow`'s comments so the
   remaining purpose is stated rather than implied.

## Options And Tradeoffs

### A. Full removal (recommended)

Delete the intent, the screen, the routing kind, the surface case, the
cross-sell copy; retitle the survivor; tighten the seams that only bent to
accommodate the missing target.

- **Pro:** smallest honest codebase; no dead vocabulary for 0055-style
  remnant sweeps to trip on; target-less app reaches become unrepresentable;
  the Shortcuts gallery shows one obvious action.
- **Con:** dev-device automations built on the all-apps action break silently
  in Shortcuts (a hand-deletion each); any historical `"appIntentAllApps"`
  rows render as a raw string in exports.

### B. Soft-deprecate: keep the action, remove the marketing

Delete only the cross-sell copy and stop teaching it; the action and screen
stay shipped.

- **Pro:** nothing breaks anywhere.
- **Con:** violates the no-remnants policy outright — a shipped, reachable
  surface with no teaching is exactly the "deprecated concept kept as
  history" the policy forbids; `AskAppView`, `decideAnyApp`, target-less
  reaches, and the surface case all persist for nobody.

### C. Tombstone: keep the type, gut the behavior

Keep `ReflectAllAppsIntent` so existing automations resolve, but have
`perform()` foreground a "this action was retired, rebuild with the per-app
action" notice.

- **Pro:** the one migration path App Intents allows; kind to hypothetical
  users mid-upgrade.
- **Con:** we have no users. It keeps the type, a routing kind, and a screen
  alive to deliver one sentence to two people who are writing this doc. Wrong
  trade today; worth remembering as the pattern *if* a shipped action ever
  has to retire post-launch.

### Sub-decision: `Surface.appIntentAllApps` — delete vs. keep as historical vocabulary

Keeping the case "for old rows" would give historical rows a typed read-back
at the cost of a case with no writer — precisely what the 0055 remnant sweep
exists to flag, with a permanent "this is dead but load-bearing" annotation.
The optional `surfaceKind` already handles unknown strings. Delete the case.

### Sub-decision: purge historical all-apps rows vs. let them degrade

The no-remnants policy purges *artifacts of deprecated concepts* (0054 deleted
pre-era review JSONs). But a reach row is not an artifact of the all-apps
concept; it is a record of a real reach whose provenance label is retiring.
0054 itself chose migrate-in-place for the store and reserved deletion for
files whose *shape* embodied dead concepts. Rows keep their raw string and
degrade. No purge code, no test for it, nothing to maintain.

## Recommendation

Option A, both sub-decisions as argued: full removal, delete the enum case,
no row purge. Retitle the per-app action to "Reflect Before Opening" without
touching its type name or `target` property name. Tighten
`SilentOpen.record` to a non-optional `targetId`. Delete
`InterceptionGate.decideAnyApp()`; keep the any-window for the
incomplete-setup guard and update its comments. On both dev devices, delete
the all-apps automation by hand after the build lands.

## Example Code

The whole of `SilentOpen` after the tightening — the optionality and the
target lookup's `flatMap` were only ever for the all-apps caller:

```swift
enum SilentOpen {
    @MainActor
    static func record(_ reason: InterceptionGate.Reason, targetId: UUID, surface: String) {
        switch reason {
        case .cooldown:
            return
        case .paused:
            let ctx = AppDatabase.shared.context
            let reach = Reach(target: TargetStore.shared.target(id: targetId),
                              at: Date(), surface: surface,
                              intercepted: false)
            ctx.insert(reach)
            try? ctx.save()
        }
    }
}
```

`ReflectionContainer` with `.askApp` gone — `chosen` and `pick()` disappear,
and `resolvedTarget` loses its first branch:

```swift
struct ReflectionContainer: View {
    let kind: PendingReflection.Kind
    let startedAt: Date
    var surface: String = "appIntent"

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let target = resolvedTarget {
                QuickReflectionView(target: target, startedAt: startedAt, surface: surface) { finish() }
            } else {
                switch kind {
                case .incompleteSetup: SetupIncompleteView(onClose: finish)
                case .web(let id, let returnURL): /* unchanged */
                case .app: missing
                }
            }
        }
    }
    // resolvedTarget: fetch by id when kind is .app — no `chosen` fallback
}
```

## Risks And Open Questions

- **Dev-device automations break silently.** Shortcuts gives no signal beyond
  a failed automation run. Mitigation: a checklist item to delete the
  all-apps automation on both devices; the per-app automations are untouched.
- **`AutomationVerification` loses one confirmation path.** `AskAppView`'s
  `pick()` counted an all-apps fire toward a target's "✓ working" status
  (`ReflectionContainer.swift:69`). After removal only per-app fires confirm,
  which is the correct semantics — verification now verifies the automation
  that actually names the app.
- **Is the incomplete-setup screen next?** It survives this change, but with
  one action whose parameter summary shouts "must be selected ⚠️", the
  unset-App state may be rare enough to revisit. Out of scope here; the
  screen costs little and catches a real misconfiguration.
- **Onboarding pacing.** The deleted footer was also the only place onboarding
  acknowledged that per-app setup is per-app work (one automation each). If
  setup friction complaints ever arrive, the answer will need to be better
  setup help (0014's territory), not the all-apps action's return.

## Implementation Checklist

- [x] Delete `AttentionMirror/Intents/ReflectAllAppsIntent.swift`
- [x] `ReflectionContainer.swift`: delete `AskAppView`, the `.askApp` branch,
      `chosen`, and `pick()`; simplify `resolvedTarget`
- [x] `ReflectionRouter.swift`: delete `beginAskApp` and
      `PendingReflection.Kind.askApp`
- [x] `Reach.swift`: delete `Surface.appIntentAllApps`
- [x] `InterceptionGate.swift`: delete `decideAnyApp()`; update the "four
      seams" doc comment to three
- [x] `SilentOpen.swift`: tighten `targetId` to non-optional `UUID`
- [x] `StampWindow.swift` / `RetriggerGuard.swift`: reword any-window comments
      to name the incomplete-setup guard as the remaining consumer
- [x] `ReflectBeforeOpeningIntent.swift`: retitle to "Reflect Before Opening"
      (type name and `target` property name untouched); rewrite the sibling
      references in the doc comment
- [x] `PlatformContinuableIntent.swift`: drop "and all-apps" from the comment
- [x] `ReflectionsExport.swift:82`: drop `.appIntentAllApps` from the trigger
      label mapping
- [x] `AppSetupView.swift`: delete the all-apps footer; update the action name
      in the body text
- [x] `SetupIncompleteView` (`ReflectionContainer.swift`): delete the all-apps
      footer; update the action name in the body text
- [x] `AttentionMirrorApp.swift`: remove `-previewAskApp` from the preview
      args list and its branch
- [x] `StoredValueTests.swift`: remove the `appIntentAllApps` raw-value
      assertion and its entry in the counting-rule sweep
- [x] `PauseTests.swift`: remove the `decideAnyApp` assertions and their
      `stampAny` fixtures; keep the per-app gate tests
- [x] `README.md:124`: reword to per-app automations only
- [x] Build, run the full test suite
- [x] Delete the all-apps automation from the dev devices (manual, on-device;
      Ananta's done pre-merge, Chris's tracked for after the merge)

## Validation Checklist

- [x] `grep -ri "allApps\|all-apps\|all apps" AttentionMirror AttentionMirrorTests`
      returns no live references (surviving hits: `WeeklyDigest.swift`'s
      unrelated "24 buckets, all apps" aggregate comment, and the two 0064
      history notes in `ReflectBeforeOpeningIntent.swift` — the repo's
      0059-in-`SilentOpen` annotation convention)
- [x] `grep -rn "askApp\|decideAnyApp" AttentionMirror AttentionMirrorTests`
      returns nothing
- [x] Full test suite green, including `MigrationTests` (proving no schema
      stage was needed) and `StoredValueTests` (the argued vocabulary change)
- [x] Shortcuts "Add Action" gallery shows exactly one action, titled
      "Reflect Before Opening", with a settable App field (on-device check,
      Ananta)
- [x] A per-app automation still intercepts end to end on device; pause and
      cooldown branches behave (paused open records a reach with a target)
- [x] A historical `appIntentAllApps` row still counts in the mirror (pinned in
      `StoredValueTests` with the string kept as a legacy surface) and the
      export renders it via `triggerName`'s unknown-surface fallback
- [x] The incomplete-setup screen still appears for an unset App field and no
      longer advertises a second action

## References

- `docs/explorations/0013_[_]_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md` — where
  the all-apps action was conceived (superseded by this doc)
- `docs/explorations/0031_[x]_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md` — the
  two-action split and the AskApp/SetupIncomplete screens (all-apps half
  superseded by this doc)
- `docs/explorations/0035_[x]_GLOBAL_INTERCEPTION_PAUSE.md` — the target-less
  paused reach trade this removal deletes
- `docs/explorations/0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md` — the
  no-remnants policy and the degrade-not-trap surface design
- `docs/explorations/0055_[_]_FINDING_REMNANTS_BY_METHOD.md` — the App Intents
  identity audit (type name = action id)
- [App Intents — Apple Developer Forums](https://developer.apple.com/forums/tags/app-intents)
- [App's shortcut actions not showing on iOS 18](https://developer.apple.com/forums/thread/764239)
